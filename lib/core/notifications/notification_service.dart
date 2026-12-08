import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';


import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:my_shop/app.dart';
import 'package:my_shop/core/data/services/storage_service.dart';
import '../../features/call/presentation/incoming_call_screen.dart';
import '../../features/call/data/shop_call_session.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/network/api_helper.dart';
import 'package:my_shop/features/notifications/data/repositories/notification_repository.dart';
import 'package:my_shop/features/orders/data/services/order_service.dart';
import 'package:my_shop/features/main_navigation/presentation/screens/main_navigation_screen.dart';
import 'package:my_shop/features/orders/presentation/screens/order_detail_screen.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:my_shop/core/utils/order_alert_sound_manager.dart';
import 'package:my_shop/features/chat/data/services/chat_unread_controller.dart';
import 'package:my_shop/core/network/websocket_service.dart';
import 'package:my_shop/features/announcements/data/models/announcement_model.dart';
import 'package:my_shop/features/announcements/presentation/announcement_presenter.dart';
import 'package:my_shop/features/orders/presentation/widgets/lalamove_delivery_top_banner.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static AudioPlayer? globalAlertAudioPlayer;
  static bool justClickedNotification = false;
  /// Set to true when user taps a CANCELED_ORDER notification.
  /// MainNavigationScreen reads and clears this flag to show the missed-orders modal.
  static bool pendingMissedOrderCheck = false;

  static void stopGlobalAlert() {
    globalAlertAudioPlayer?.stop();
    globalAlertAudioPlayer?.dispose();
    globalAlertAudioPlayer = null;
  }

  // Resolved lazily so constructing the singleton on web (where Firebase is
  // not initialized) does not throw. All usages are guarded by `kIsWeb`.
  FirebaseMessaging get _fcm => FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const String _deviceTokensPath = '/api/admin/device-tokens';

  bool _isInitialized = false;
  bool _isBgInitialized = false;
  String? _registeredToken;
  String? _registeredVoipToken;

  static final StreamController<String> orderAcknowledgedStream = StreamController<String>.broadcast();
  static final StreamController<String> shopAutoPausedStream = StreamController<String>.broadcast();

  /// Lightweight headless setup for the FCM background isolate: initializes
  /// local notifications & Android channels without UI permission requests or
  /// FCM token network calls.
  Future<void> initializeForBackground() async {
    if (_isInitialized || _isBgInitialized || kIsWeb) return;
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@drawable/ic_notification');
    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings();
    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );
    await _localNotifications.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (details) {
        _handleLocalNotificationPayload(details.payload);
      },
    );
    await _createNotificationChannels();
    _isBgInitialized = true;
  }

  Future<void> _createNotificationChannels() async {
    // Create high importance channel for Android (New Orders)
    final AndroidNotificationChannel orderChannel = AndroidNotificationChannel(
      'shop_order_alerts_channel_v11',
      'Shop Important Notifications',
      description: 'This channel is used for shop orders and alerts.',
      importance: Importance.max,
      sound: RawResourceAndroidNotificationSound('alert'),
      playSound: true,
      enableVibration: true,
      vibrationPattern: Int64List.fromList(<int>[0, 1000, 1000]),
      audioAttributesUsage: AudioAttributesUsage.alarm,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(orderChannel);

    // Create a normal importance channel for Android (Other Updates)
    const AndroidNotificationChannel normalChannel = AndroidNotificationChannel(
      'shop_normal_alerts_channel_v1',
      'Shop Normal Notifications',
      description: 'This channel is used for normal shop updates.',
      importance: Importance.max,
      sound: RawResourceAndroidNotificationSound('normal_noti'),
      playSound: true,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(normalChannel);

    // Create call channel for Android
    const AndroidNotificationChannel callChannel = AndroidNotificationChannel(
      'shop_call_channel_v1',
      'Incoming Calls',
      description: 'This channel is used for incoming calls.',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('ringtone'),
      enableVibration: true,
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(callChannel);
  }

  Future<void> initialize() async {
    if (_isInitialized || kIsWeb) return;

    if (!kIsWeb && Platform.isAndroid) {
      try {
        bool isGranted = await Permission.ignoreBatteryOptimizations.isGranted;
        if (!isGranted) {
          await Permission.ignoreBatteryOptimizations.request();
        }
      } catch (e) {
        debugPrint('Failed to request battery optimization ignore: $e');
      }
    }

    // Initialize local notifications
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@drawable/ic_notification');
    const DarwinInitializationSettings initializationSettingsIOS = DarwinInitializationSettings();
    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );
    await _localNotifications.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (details) {
        _handleLocalNotificationPayload(details.payload);
      },
    );

    await _createNotificationChannels();

    // Handle foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final String? type = message.data['type'];
      final String? subType = message.data['subType'];

      if (type == 'BROADCAST') {
        final announcement = _announcementFromMessage(message);
        if (announcement != null) {
          AnnouncementPresenter.present(announcement);
        }
        return;
      }

      // Background silent data pushes
      if (type == 'ORDER_ACKNOWLEDGED') {
        cancelNotification(99999);
        orderAcknowledgedStream.add('ACK');
        return;
      }

      final bool isNewOrder =
          type == 'NEW_ORDER' ||
          subType == 'PENDING_ORDER' ||
          subType == 'NEW_ORDER';

      if (isNewOrder) {
        NotificationRepository().incrementCount();
        final orderId =
            (message.data['orderId'] ?? message.data['order_id'] ?? '')
                .toString()
                .trim();
        // Option B: Silence alerts on this device while inspecting that order's detail screen.
        if (orderId.isNotEmpty &&
            OrderAlertSoundManager.activeViewingOrderId == orderId) {
          return;
        }
        if (WebSocketService().isConnected) {
          // PendingOrderNotifierService 30s reminders are FCM-only: re-ring in foreground
          // if the merchant dismissed/backed out without accepting or cancelling.
          cancelNotification(99999);
          if (!OrderAlertSoundManager.instance.isPlaying) {
            OrderAlertSoundManager.instance.playNewOrderAlert();
          }
          return;
        }
        // WebSocket is offline — show the loud local notification as fallback.
        showLocalNotification(message);
        return;
      }

      if (type == 'CHAT_MESSAGE') {
        final conversationIdStr = message.data['conversationId']?.toString() ?? message.data['conversation_id']?.toString();
        if (conversationIdStr != null) {
          final int convId = int.tryParse(conversationIdStr) ?? -1;
          if (ChatUnreadController.instance.activeConversationId == convId) {
            // User is actively looking at this conversation! Do NOT show push notification!
            return;
          }
        }
      }

      if (type == 'LALAMOVE_DELIVERY_STEP') {
        NotificationRepository().incrementCount();
        LalamoveDeliveryBannerController.instance.handlePushData(message.data);
        return;
      }

      if (type == 'CALL_INCOMING') {
        if (!WebSocketService().isConnected) {
          unawaited(ShopCallSession().handleIncomingFromPush(message.data));
        }
        return;
      }
      if (type == 'CALL_END' ||
          type == 'CALL_TIMEOUT' ||
          type == 'CALL_ANSWERED_ELSEWHERE') {
        return;
      }

      if (message.notification != null) {
        NotificationRepository().incrementCount();
        showLocalNotification(message);
      } else if (message.data.isNotEmpty) {
        NotificationRepository().getUnreadCount();
        showLocalNotification(message);
      }
    });

    // Handle background message clicks
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleNotificationClick(message);
    });

    // Check if the app was opened from a terminated state via a notification
    try {
      RemoteMessage? initialMessage = await _fcm.getInitialMessage().timeout(
        const Duration(seconds: 2),
      );
      if (initialMessage != null) {
        _handleNotificationClick(initialMessage);
      }
    } catch (_) {}

    // Register token if already logged in
    if (await _isLoggedIn) {
      await registerDevice();
    }

    // Listen for token refreshes
    _fcm.onTokenRefresh.listen((newToken) async {
      if (!await _isLoggedIn) return;
      final previous = _registeredToken;
      if (previous != null && previous != newToken) {
        await _unregisterToken(previous);
      }
      await _sendTokenToServer(newToken);
    });

    _isInitialized = true;
  }

  Future<void> requestSystemPermission() async {
    if (kIsWeb) {
      await StorageService.instance.setNotificationHandled(true);
      return;
    }
    await _fcm.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );
    await StorageService.instance.setNotificationHandled(true);
    if (await _isLoggedIn) {
      await registerDevice();
    }
  }

  Future<void> registerDevice() async {
    if (kIsWeb) return;
    try {
      String? token = await _fcm.getToken().timeout(const Duration(seconds: 5));
      if (token != null) {
        await _sendTokenToServer(token);
      }
    } catch (e) {
      debugPrint('Error getting FCM token: $e');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      await registerVoipToken();
    }
  }

  /// Registers the iOS PushKit VoIP token (`platform: 'ios_voip'`) so the backend
  /// can wake the shop app directly into CallKit when terminated.
  Future<void> registerVoipToken([String? tokenOverride]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    if (!await _isLoggedIn) return;
    try {
      final raw = tokenOverride ??
          (await FlutterCallkitIncoming.getDevicePushTokenVoIP())?.toString();
      final voipToken = raw?.trim() ?? '';
      if (voipToken.isEmpty) return;

      final response = await ApiClient().dio.post(
        _deviceTokensPath,
        data: {
          'token': voipToken,
          'platform': 'ios_voip',
        },
      );
      final ok = response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300;
      if (ok) {
        _registeredVoipToken = voipToken;
        debugPrint('[NotificationService] iOS PushKit VoIP token registered');
      }
    } catch (e) {
      debugPrint('[NotificationService] VoIP token register ignored: $e');
    }
  }

  /// Remove this device's FCM and iOS PushKit VoIP tokens from the backend (call on logout).
  Future<void> unregisterDevice() async {
    if (kIsWeb) return;

    String? token = _registeredToken;
    if (token == null || token.isEmpty) {
      try {
        token = await _fcm.getToken().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    if (token != null && token.isNotEmpty) {
      await _unregisterToken(token);
      _registeredToken = null;
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final voipToken = _registeredVoipToken ??
            (await FlutterCallkitIncoming.getDevicePushTokenVoIP())
                ?.toString()
                .trim();
        if (voipToken != null && voipToken.isNotEmpty) {
          await _unregisterToken(voipToken);
          _registeredVoipToken = null;
        }
      } catch (_) {}
    }
  }

  Future<bool> _sendTokenToServer(String token) async {
    try {
      final response = await ApiClient().dio.post(
        _deviceTokensPath,
        data: {
          'token': token,
          if (_platform != null) 'platform': _platform,
        },
      );

      final ok = response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300;
      if (ok) {
        _registeredToken = token;
        debugPrint('[NotificationService] FCM token registered');
      }
      return ok;
    } on DioException catch (e) {
      ApiHelper.handleError(e, context: 'NotificationService.registerToken');
      return false;
    } catch (e) {
      ApiHelper.handleError(e, context: 'NotificationService.registerToken');
      return false;
    }
  }

  Future<void> _unregisterToken(String token) async {
    try {
      await ApiClient().dio.delete(
        _deviceTokensPath,
        data: {'token': token},
      );
      debugPrint('[NotificationService] FCM token unregistered');
    } on DioException catch (e) {
      ApiHelper.handleError(e, context: 'NotificationService.unregisterToken');
    } catch (e) {
      ApiHelper.handleError(e, context: 'NotificationService.unregisterToken');
    }
  }

  Future<bool> get _isLoggedIn async {
    final token = await StorageService.instance.getToken();
    return token != null && token.isNotEmpty;
  }

  String? get _platform {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return null;
  }

  Future<void> showLocalNotification(RemoteMessage message) async {
    final String? type = message.data['type'];
    final String? subType = message.data['subType'];
    final bool isNewOrder =
        type == 'NEW_ORDER' ||
        subType == 'PENDING_ORDER' ||
        subType == 'NEW_ORDER';
    final bool isLalamoveStep = type == 'LALAMOVE_DELIVERY_STEP';

    String title = message.notification?.title ?? message.data['title'] ?? 'New Notification';
    String body = message.notification?.body ?? message.data['body'] ?? 'You have a new update';
    String? payload;

    if (isLalamoveStep) {
      // Security: never display shop delivery notifications if device is already logged out
      if (!await _isLoggedIn) return;
      final lang = await StorageService.instance.getLanguage();
      final orderId = (message.data['orderId'] ?? message.data['order_id'] ?? '').toString().trim();
      final shopId = message.data['shopId']?.toString().trim();
      final step = (message.data['deliveryStep'] ?? '').toString().toUpperCase();
      final orderRef = LalamoveDeliveryText.formatShortOrderRef(
        message.data['orderRef']?.toString(),
        orderId,
      );
      final localized = LalamoveDeliveryText.resolve(
        step: step,
        orderRef: orderRef,
        langCode: lang,
        driverName: message.data['driverName']?.toString(),
        pushData: message.data,
      );
      title = localized.title;
      body = localized.body;
      payload = jsonEncode({
        'type': 'LALAMOVE_DELIVERY_STEP',
        'orderId': orderId,
        if (shopId != null && shopId.isNotEmpty) 'shopId': shopId,
        'step': step,
      });
    } else if (message.data['orderId'] != null || message.data['order_id'] != null) {
      payload = jsonEncode({
        'type': type ?? 'ORDER',
        'orderId': (message.data['orderId'] ?? message.data['order_id']).toString(),
      });
    }

    // Int32List.fromList([4]) sets FLAG_INSISTENT, which loops the sound until dismissed
    final AndroidNotificationDetails androidPlatformChannelSpecifics = AndroidNotificationDetails(
      isNewOrder ? 'shop_order_alerts_channel_v11' : 'shop_normal_alerts_channel_v1',
      isNewOrder ? 'Shop Important Notifications' : 'Shop Normal Notifications',
      channelDescription: isNewOrder ? 'This channel is used for shop orders and alerts.' : 'This channel is used for normal shop updates.',
      importance: Importance.max,
      priority: Priority.high,
      sound: RawResourceAndroidNotificationSound(isNewOrder ? 'alert' : 'normal_noti'),
      playSound: true,
      onlyAlertOnce: false, // Ensure that if the notification is updated, the ringing restarts and doesn't get suppressed
      additionalFlags: isNewOrder ? Int32List.fromList([4]) : null,
      fullScreenIntent: isNewOrder,
      category: isNewOrder ? AndroidNotificationCategory.call : AndroidNotificationCategory.status,
      enableVibration: true,
      vibrationPattern: isNewOrder ? Int64List.fromList(<int>[0, 1000, 1000]) : null,
      audioAttributesUsage: isNewOrder ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
    );
    final DarwinNotificationDetails iosPlatformChannelSpecifics = DarwinNotificationDetails(
      sound: isNewOrder ? 'alert.mp3' : 'normal_noti.mp3',
      presentSound: true,
      interruptionLevel: isNewOrder ? InterruptionLevel.timeSensitive : InterruptionLevel.active,
    );
    final NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: iosPlatformChannelSpecifics,
    );
    
    // Group all new orders under a single ID; group Lalamove steps per orderId so
    // the notification cleanly updates through each step without cluttering the tray.
    int notiId;
    if (isNewOrder) {
      notiId = 99999;
    } else if (isLalamoveStep) {
      final parsedId = int.tryParse(
        (message.data['orderId'] ?? message.data['order_id'] ?? '').toString(),
      );
      notiId = parsedId != null ? (200000 + (parsedId % 100000)) : message.hashCode;
    } else {
      notiId = message.hashCode;
    }

    await _localNotifications.show(
      notiId,
      title,
      body,
      platformChannelSpecifics,
      payload: payload,
    );
  }

  void _handleLocalNotificationPayload(String? rawPayload) {
    if (rawPayload == null || rawPayload.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(rawPayload);
      if (decoded is Map) {
        final type = decoded['type']?.toString();
        final orderId = decoded['orderId']?.toString().trim();
        final shopId = decoded['shopId']?.toString().trim();
        if (LalamoveDeliveryBannerController.isValidNumericId(orderId)) {
          if (type == 'LALAMOVE_DELIVERY_STEP') {
            _openLiveDeliveryMap(orderId!, shopId: shopId);
            return;
          }
          _processOrderNotification(orderId!);
          return;
        }
      }
    } catch (_) {
      // Fallback for plain numeric orderId payload from background_service.dart
      final plainOrderId = rawPayload.trim();
      if (LalamoveDeliveryBannerController.isValidNumericId(plainOrderId)) {
        _processOrderNotification(plainOrderId);
      }
    }
  }

  void _openLiveDeliveryMap(String orderIdStr, {String? shopId}) {
    if (!LalamoveDeliveryBannerController.isValidNumericId(orderIdStr)) return;
    final context = App.navigatorKey.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        LalamoveDeliveryBannerController.instance
            .openLiveMap(orderIdStr, shopId: shopId);
      });
    } else {
      LalamoveDeliveryBannerController.instance
          .openLiveMap(orderIdStr, shopId: shopId);
    }
  }

  Future<void> cancelNotification(int id) async {
    await _localNotifications.cancel(id);
  }

  void _handleNotificationClick(RemoteMessage? message) async {
    if (message == null) return;

    final String? mainType = message.data['mainType'];
    final String? type = message.data['type'];
    final String? subType = message.data['subType'];

    if (type == 'BROADCAST') {
      final announcement = _announcementFromMessage(message);
      if (announcement != null) {
        AnnouncementPresenter.present(announcement, isNewArrival: false);
      }
      return;
    }
    
    if (type == 'LALAMOVE_DELIVERY_STEP') {
      final String? orderIdStr =
          (message.data['orderId'] ?? message.data['order_id'])?.toString().trim();
      final String? shopIdStr = message.data['shopId']?.toString().trim();
      if (LalamoveDeliveryBannerController.isValidNumericId(orderIdStr)) {
        _openLiveDeliveryMap(orderIdStr!, shopId: shopIdStr);
      }
      return;
    }

    final bool isCancelledOrder = subType == 'CANCELED_ORDER' || type == 'CANCELED_ORDER';
    final bool isNewOrder =
        type == 'NEW_ORDER' ||
        subType == 'PENDING_ORDER' ||
        subType == 'NEW_ORDER';
    final bool isOrderAction = mainType == 'ORDER' || isNewOrder || isCancelledOrder;

    if (isCancelledOrder) {
      // For canceled orders: just flag that we need to show the missed-orders modal.
      // MainNavigationScreen will pick this up in initState / onResume.
      pendingMissedOrderCheck = true;
      return;
    }

    if (isOrderAction) {
      OrderAlertSoundManager.instance.stopAlert();
      if (isNewOrder) {
        cancelNotification(99999);
      }
      justClickedNotification = true;
      Future.delayed(const Duration(seconds: 4), () {
        justClickedNotification = false;
      });

      final String? orderIdStr = message.data['orderId']?.toString() ?? message.data['order_id']?.toString();
      if (orderIdStr != null) {
        // Wait until navigator context is available using post-frame callback
        BuildContext? context = App.navigatorKey.currentContext;
        
        if (context == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _processOrderNotification(orderIdStr);
          });
        } else {
          _processOrderNotification(orderIdStr);
        }
      }
    } else if (type == 'CALL_INCOMING') {
      final String? callId = message.data['callId']?.toString();
      final String? callerName = message.data['callerName']?.toString();
      final String? callerImageUrl = message.data['callerImageUrl']?.toString();
      if (callId != null && callerName != null) {
        // Wait until navigator context is available
        BuildContext? context = App.navigatorKey.currentContext;
        if (context == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _showIncomingCallScreen(callId, callerName, callerImageUrl);
          });
        } else {
          _showIncomingCallScreen(callId, callerName, callerImageUrl);
        }
      }
    } else if (type == 'CALL_END' ||
        type == 'CALL_TIMEOUT' ||
        type == 'CALL_ANSWERED_ELSEWHERE') {
      return;
    } else {
      // Default: Navigate to notifications screen
      App.navigatorKey.currentState?.pushNamed('/notifications');
    }
  }

  void _showIncomingCallScreen(String callId, String callerName, String? callerImageUrl) {
    final context = App.navigatorKey.currentContext;
    if (context == null) return;

    ShopCallSession().prepareIncomingFromPush(
      callId: callId,
      callerName: callerName,
      callerImageUrl: callerImageUrl,
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => IncomingCallScreen(
          callId: callId,
          callerName: callerName,
          callerImageUrl: callerImageUrl,
        ),
      ),
    );
  }

  void _processOrderNotification(String orderIdStr) async {
    OrderAlertSoundManager.setActiveViewingOrderId(orderIdStr);
    OrderAlertSoundManager.instance.stopAlert();
    cancelNotification(99999);
    justClickedNotification = true;
    Future.delayed(const Duration(seconds: 4), () {
      justClickedNotification = false;
    });

    // Switch back to the main Orders tab immediately so slow/failed detail fetches never strand the user.
    App.navigatorKey.currentState?.popUntil((route) => route.isFirst);
    OrdersTabNavigation.returnToOrdersTab?.call('NEW');

    final context = App.navigatorKey.currentContext;
    if (context == null) {
      OrderAlertSoundManager.setActiveViewingOrderId(null);
      return;
    }

    try {
      final orderData = await OrderService().getOrderDetail(orderIdStr);
      if (orderData != null) {
        final navContext = App.navigatorKey.currentContext;
        if (navContext == null) {
          OrderAlertSoundManager.setActiveViewingOrderId(null);
          return;
        }
        Navigator.push(
          navContext,
          PageRouteBuilder(
            settings: RouteSettings(name: 'order_detail_$orderIdStr'),
            pageBuilder: (context, animation, secondaryAnimation) =>
                OrderDetailScreen(order: orderData),
            transitionsBuilder: (context, animation, secondaryAnimation, child) {
              const begin = Offset(1.0, 0.0);
              const end = Offset.zero;
              const curve = Curves.easeOut;
              var tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
              return SlideTransition(position: animation.drive(tween), child: child);
            },
          ),
        );
      } else {
        OrderAlertSoundManager.setActiveViewingOrderId(null);
      }
    } catch (e) {
      OrderAlertSoundManager.setActiveViewingOrderId(null);
      debugPrint('Failed to load order from notification: $e');
    }
  }

  AnnouncementModel? _announcementFromMessage(RemoteMessage message) {
    final id = int.tryParse(message.data['broadcastId']?.toString() ?? '');
    if (id == null) return null;
    final String title =
        message.notification?.title ?? message.data['title']?.toString() ?? '';
    final String body = message.notification?.body ??
        message.data['message']?.toString() ??
        message.data['body']?.toString() ??
        '';
    final String? imageUrl = message.data['imageUrl']?.toString();
    return AnnouncementModel(
      id: id,
      title: title,
      message: body,
      imageUrl: (imageUrl != null && imageUrl.isNotEmpty) ? imageUrl : null,
      audience: message.data['audience']?.toString(),
      createdAt: DateTime.now(),
      isRead: false,
    );
  }
}
