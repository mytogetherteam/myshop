import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:my_shop/core/data/services/storage_service.dart';

// ─── Channel IDs (must match NotificationService) ───────────────────────────
const String _kOrderChannelId = 'shop_order_alerts_channel_v11';
const String _kFgChannelId    = 'shop_foreground_service';
const int    _kOrderNotiId    = 99999;
const int    _kFgNotiId       = 888;

// ─── Keys stored in SharedPreferences ────────────────────────────────────────
const String _kPrefToken      = 'auth_token';    // adjust if your key differs
const String _kPrefBaseUrl    = 'base_url';      // optional: set at login time
const String _kBgViewingKey   = 'bg_viewing_order_id';
const String _kBgFgKey        = 'bg_app_in_foreground';
const String _kBgHeartbeatKey = 'bg_fg_heartbeat_ms';

// ─── Default API base — override via SharedPreferences['base_url'] ───────────
const String _kDefaultBase = 'https://api.mytogether.org';

Future<void> initializeBackgroundService() async {
  if (!Platform.isAndroid) return;

  final service = FlutterBackgroundService();

  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();

  // Foreground-service status bar channel (silent)
  await plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        _kFgChannelId,
        'Foreground Service',
        description: 'Keeps the app alive to listen for orders',
        importance: Importance.low,
      ));

  // Order alert channel (loud + looping) — mirrors NotificationService
  await plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(AndroidNotificationChannel(
        _kOrderChannelId,
        'Shop Important Notifications',
        description: 'New order alerts',
        importance: Importance.max,
        sound: const RawResourceAndroidNotificationSound('alert'),
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 1000, 1000]),
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ));

  // Call channel
  await plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        'shop_call_channel_v1',
        'Incoming Calls',
        description: 'This channel is used for incoming calls.',
        importance: Importance.max,
        sound: RawResourceAndroidNotificationSound('ringtone'),
        playSound: true,
        enableVibration: true,
      ));

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: false,
      isForegroundMode: true,
      notificationChannelId: _kFgChannelId,
      initialNotificationTitle: 'My Shop',
      initialNotificationContent: '🟢 Listening for orders...',
      foregroundServiceNotificationId: _kFgNotiId,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: onStart,
      onBackground: onIosBackground,
    ),
  );
}

// ─── Background isolate entry point ──────────────────────────────────────────
@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  service.on('stopService').listen((_) => service.stopSelf());

  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((_) => service.setAsForegroundService());
    service.on('setAsBackground').listen((_) => service.setAsBackgroundService());
  }

  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  await plugin.initialize(const InitializationSettings(
    android: AndroidInitializationSettings('@drawable/ic_notification'),
  ));

  // ── Heartbeat: update status-bar notification every minute ────────────────
  Timer.periodic(const Duration(minutes: 1), (_) async {
    if (service is AndroidServiceInstance &&
        await service.isForegroundService()) {
      service.setForegroundNotificationInfo(
        title: 'My Shop',
        content: '🟢 Online – ${_timestamp()}',
      );
    }
  });

  // ── Polling: check pending orders every 30 seconds ────────────────────────
  // This is the SAFETY NET when FCM is killed by battery optimisation on
  // Xiaomi / OPPO / Vivo / Samsung phones.
  Timer.periodic(const Duration(seconds: 30), (_) async {
    await _pollPendingOrders(plugin, service);
  });
}

// ─── Poll the API for un-acknowledged PENDING orders ─────────────────────────
Future<void> _pollPendingOrders(FlutterLocalNotificationsPlugin plugin, ServiceInstance service) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    // Background isolate caches prefs in memory; reload so token/shop/ack updates from main isolate are visible.
    await prefs.reload();
    String? token = prefs.getString(_kPrefToken);
    if (token == null || token.isEmpty) {
      token = await StorageService.instance.getToken();
    }
    if (token == null || token.isEmpty) return; // not logged in

    final base = prefs.getString(_kPrefBaseUrl) ?? _kDefaultBase;
    final shopId = prefs.getInt('bg_shop_id') ?? prefs.getInt('selected_shop_id');
    final shopIdStr = shopId?.toString() ?? '';
    
    // First, verify if the shop is still open/online
    final profileUri = Uri.parse('$base/api/shop/shop-profile');
    final profileRes = await http.get(profileUri, headers: {
      'Authorization': 'Bearer $token',
      if (shopIdStr.isNotEmpty) 'x-shop-id': shopIdStr,
    }).timeout(const Duration(seconds: 5));

    if (profileRes.statusCode == 200) {
      final profileBody = jsonDecode(profileRes.body);
      if (profileBody['success'] == true && profileBody['data'] != null) {
        final bool isOpen = profileBody['data']['isOpen'] == true;
        if (!isOpen) {
          // Shop has been auto-paused (or manually paused). Stop the background service!
          service.stopSelf();
          return;
        }
      }
    }

    final uri  = Uri.parse('$base/api/shop/orders?status=PENDING&size=5&page=1');

    final res = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      if (shopIdStr.isNotEmpty) 'x-shop-id': shopIdStr,
    }).timeout(const Duration(seconds: 10));


    if (res.statusCode != 200) return;

    final body = jsonDecode(res.body);
    // Support List, { data: [...] }, { data: { orders: [...] } }, and { content: [...] }
    final dynamic rawData = body is List
        ? body
        : (body is Map
            ? (body['data'] is List
                ? body['data']
                : (body['data'] is Map && body['data']['orders'] is List
                    ? body['data']['orders']
                    : (body['content'] ?? const [])))
            : const []);
    final List<dynamic> orders = rawData is List ? rawData : const [];

    if (orders.isEmpty) return;

    // Reload right before checking foreground & active viewing state so
    // background notifications never double-ring while the foreground app is already open.
    await prefs.reload();
    final isForeground = prefs.getBool(_kBgFgKey) ?? false;
    final fgHeartbeatMs = prefs.getInt(_kBgHeartbeatKey) ?? 0;
    final fgFresh = isForeground &&
        (DateTime.now().millisecondsSinceEpoch - fgHeartbeatMs) < 45000;
    if (fgFresh) return;

    final viewingOrderId = prefs.getString(_kBgViewingKey)?.trim();

    for (final order in orders) {
      final String id = order['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      if (viewingOrderId != null && viewingOrderId == id) continue;

      // Still PENDING and not currently being inspected — keep ringing the alert!
      await _showOrderAlert(plugin, id, order);
      break; // Single shared noti ID 99999: ring once per poll cycle for oldest pending order
    }
  } catch (_) {
    // Silently ignore — network may be unavailable
  }
}

// ─── Show the loud looping order-alert notification ──────────────────────────
Future<void> _showOrderAlert(
  FlutterLocalNotificationsPlugin plugin,
  String orderId,
  Map<String, dynamic> order,
) async {
  final shopMap = order['shop'] is Map ? order['shop'] as Map : null;
  final shopName = (shopMap?['nameEn'] ??
          shopMap?['nameMm'] ??
          order['shopName'] ??
          order['shop_name'] ??
          'New Order')
      .toString();
  final orderRef = (order['lastOrderNo'] ?? '').toString().trim();
  final rawTotal =
      order['totalAmount'] ?? order['totalPrice'] ?? order['total_price'];
  final totalNum = num.tryParse(rawTotal?.toString() ?? '');
  final totalStr = totalNum != null
      ? '฿${totalNum.toStringAsFixed(0)}'
      : (rawTotal?.toString() ?? '');
  final title = orderRef.isNotEmpty ? '🔔 New Order #$orderRef' : '🔔 $shopName';
  final body = totalStr.isNotEmpty ? '$shopName • $totalStr' : 'Tap to view';

  final details = AndroidNotificationDetails(
    _kOrderChannelId,
    'Shop Important Notifications',
    channelDescription: 'New order alerts',
    importance: Importance.max,
    priority: Priority.high,
    sound: const RawResourceAndroidNotificationSound('alert'),
    playSound: true,
    enableVibration: true,
    vibrationPattern: Int64List.fromList([0, 1000, 1000]),
    additionalFlags: Int32List.fromList([4]), // FLAG_INSISTENT = loops sound
    fullScreenIntent: true,
    category: AndroidNotificationCategory.call,
    onlyAlertOnce: false,
    audioAttributesUsage: AudioAttributesUsage.alarm,
  );

  await plugin.show(
    _kOrderNotiId,
    title,
    body,
    NotificationDetails(android: details),
    payload: orderId,
  );
}

String _timestamp() {
  final now = DateTime.now();
  return '${now.hour.toString().padLeft(2, '0')}:'
      '${now.minute.toString().padLeft(2, '0')}';
}

@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  return true;
}


