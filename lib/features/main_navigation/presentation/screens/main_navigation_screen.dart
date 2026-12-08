import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/features/menu/presentation/screens/menu_page.dart';
import 'package:my_shop/features/orders/presentation/screens/orders_screen.dart';
import 'package:my_shop/features/chat/presentation/screens/chat_page.dart';

import 'package:my_shop/features/profile/presentation/screens/profile_page.dart';
import 'package:my_shop/features/reports/presentation/screens/report_page.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';
import 'package:my_shop/features/orders/presentation/widgets/new_order_dialog.dart';
import 'package:my_shop/features/orders/presentation/widgets/order_warning_dialog.dart';
import 'package:my_shop/features/orders/presentation/widgets/order_cancelled_dialog.dart';
import 'package:my_shop/features/orders/presentation/screens/order_detail_screen.dart';
import 'package:my_shop/features/orders/presentation/screens/order_focus_mode_screen.dart';
import 'package:my_shop/core/network/websocket_service.dart';
import 'package:my_shop/features/chat/data/services/chat_unread_controller.dart';
import 'package:my_shop/features/notifications/presentation/widgets/notification_badge_icon.dart';
import 'package:my_shop/features/orders/presentation/widgets/order_qr_scan_icon.dart';
import 'package:flutter/services.dart';
import 'package:my_shop/app.dart';
import 'package:my_shop/features/call/data/shop_call_session.dart';

import 'package:my_shop/features/call/presentation/active_call_screen.dart';
import 'package:my_shop/features/call/presentation/incoming_call_screen.dart';
import 'package:my_shop/core/presentation/widgets/app_bar_title_with_logo.dart';
import 'package:my_shop/core/utils/app_logger.dart';
import 'dart:async';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:vibration/vibration.dart';
import 'package:my_shop/core/notifications/notification_service.dart';
import 'package:my_shop/core/utils/order_alert_sound_manager.dart';
import 'package:my_shop/core/presentation/widgets/primary_gradient_button.dart';
import 'package:my_shop/core/data/services/storage_service.dart';
import 'package:my_shop/features/orders/data/services/order_service.dart';
import 'package:my_shop/core/presentation/widgets/phone_setup_guide_sheet.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:my_shop/features/profile/data/services/profile_service.dart';
import 'package:my_shop/features/profile/data/models/shop_profile_model.dart';

enum MainTab { order, menu, report, chat, profile }

/// Lets deep order/pickup flows return to the Orders tab after completion.
class OrdersTabNavigation {
  static void Function(String status)? returnToOrdersTab;
}

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  const MainNavigationScreen({super.key, this.initialIndex = 0});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  late final Map<MainTab, Widget> _pageInstances;
  bool _isOperationAdmin = false;
  
  List<MainTab> get _activeTabs {
    return [
      MainTab.menu,
      MainTab.order,
      MainTab.chat,
      MainTab.profile,
    ];
  }
  StreamSubscription? _socketSubscription;
  StreamSubscription? _notificationSubscription;
  StreamSubscription? _shopAutoPausedSubscription;
  AudioPlayer? _alertAudioPlayer;
  Timer? _vibrationTimer;
  Timer? _fgHeartbeatTimer;
  late final AppLifecycleListener _lifecycleListener;

  final GlobalKey<OrderFocusModeScreenState> _ordersKey =
      GlobalKey<OrderFocusModeScreenState>();
  final GlobalKey<MenuPageState> _menuKey = GlobalKey<MenuPageState>();
  final GlobalKey<ChatPageState> _chatKey = GlobalKey<ChatPageState>();
  final GlobalKey<ProfilePageState> _profileKey = GlobalKey<ProfilePageState>();
  final List<bool> _visited = [false, false, false, false];
  bool _isIncomingOrderDialogOpen = false;
  String? _activeIncomingOrderId;


  @override
  void initState() {
    super.initState();
    OrderAlertSoundManager.instance.init();
    _currentIndex = widget.initialIndex;
    while (_visited.length < _activeTabs.length) {
      _visited.add(false);
    }
    if (_currentIndex < _visited.length) {
      _visited[_currentIndex] = true;
    }
    _pageInstances = {
      MainTab.order: OrderFocusModeScreen(key: _ordersKey, isEmbedded: true),
      MainTab.menu: MenuPage(key: _menuKey),
      MainTab.chat: ChatPage(key: _chatKey),
      MainTab.profile: ProfilePage(key: _profileKey),
    };
    
    _loadUserInfo();

    // IMPORTANT: Register listener FIRST so we never miss events fired during
    // the very first WebSocket connection/subscription handshake.
    _setupWebSocketListener();
    ChatUnreadController.instance.start();
    OrdersTabNavigation.returnToOrdersTab = _returnToOrdersTab;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      PhoneSetupGuideSheet.showIfNeeded(context);
    });

    // Connect AFTER listener is ready (post-frame ensures widget is mounted
    // and the stream listener is active before any events can arrive).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WebSocketService().connect();
      final callSession = ShopCallSession();
      callSession.startListening();
      callSession.onCallAcceptedFromOS = (callId, callerName, callerImageUrl) {
        if (ActiveCallScreen.isVisibleNotifier.value) return;
        final currentContext = App.navigatorKey.currentContext;
        if (currentContext != null) {
          Navigator.of(currentContext).push(
            MaterialPageRoute(
              builder: (_) => ActiveCallScreen(
                callerName: callerName,
                callerImageUrl: callerImageUrl,
              ),
            ),
          );
        }
      };
      callSession.onShowIncomingScreen = (callId, callerName, callerImageUrl) {
        final currentContext = App.navigatorKey.currentContext;
        if (currentContext != null) {
          Navigator.of(currentContext).push(
            MaterialPageRoute(
              builder: (_) => IncomingCallScreen(
                callId: callId,
                callerName: callerName,
                callerImageUrl: callerImageUrl,
              ),
            ),
          );
        }
      };
      callSession.checkAndRestoreActiveCall();
      _checkMissedOrders();
    });

    // Reconnect WS + refresh orders whenever app comes back from background.
    _lifecycleListener = AppLifecycleListener(
      onResume: _onAppResumed,
    );
    OrderAlertSoundManager.setAppInForeground(true);
    _fgHeartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        OrderAlertSoundManager.setAppInForeground(true);
      }
    });

    _shopAutoPausedSubscription = NotificationService.shopAutoPausedStream.stream.listen((_) {
      _showAutoPausedDialog();
    });
  }

  ShopProfileModel? _shopProfile;

  Future<void> _loadUserInfo() async {
    final userInfo = await StorageService.instance.getUserInfo();
    final profile = await ProfileService().getShopProfile();
    if (mounted) {
      setState(() {
        _shopProfile = profile;
        if (userInfo != null && userInfo.role == 'OperationAdmin') {
          _isOperationAdmin = true;
          // If we somehow were on an out-of-bounds index, reset to 0
          if (_currentIndex >= _activeTabs.length) {
            _currentIndex = 0;
            _visited[_currentIndex] = true;
          }
        }
      });
    }
  }

  /// Called when the app returns from background (minimize, screen-off, etc.).
  /// Re-establishes the WebSocket and does a full re-sync, without tearing down
  /// an already-connected socket while a voice call is in progress.
  Future<void> _onAppResumed() async {
    AppLogger.realtime('[Lifecycle] App resumed — reconnecting WS & syncing orders');
    if (ShopCallSession().state.value == ShopCallState.idle ||
        !WebSocketService().isConnected) {
      await WebSocketService().connect(force: true);
    }
    if (mounted) {
      _loadUserInfo();
      _ordersKey.currentState?.refresh();
      _ordersKey.currentState?.syncCounts();
      // Check for any missed/auto-cancelled orders since last session
      _checkMissedOrders();
    }
  }

  void _returnToOrdersTab(String status) {
    final orderIdx = _activeTabs.indexOf(MainTab.order);
    if (orderIdx != -1) {
      setState(() {
        _currentIndex = orderIdx;
        if (orderIdx < _visited.length) {
          _visited[orderIdx] = true;
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ordersKey.currentState?.refresh();
      final trimmed = status.trim().toUpperCase();
      if (trimmed.isNotEmpty && trimmed != 'DASHBOARD') {
        _ordersKey.currentState?.switchToStatus(status);
      }
    });
  }

  Future<void> _checkMissedOrders() async {
    if (!mounted) return;
    final data = await OrderService().getMissedRevenueToday();
    if (!mounted || data == null) return;

    final missedCount = data['missedCount'] as int? ?? 0;
    if (missedCount == 0) return;

    final rawOrders = data['orders'] as List<dynamic>? ?? [];
    List<dynamic> newMissedOrders = [];

    if (NotificationService.pendingMissedOrderCheck) {
      // User tapped the canceled order notification. Show all missed orders today.
      newMissedOrders = rawOrders;
      NotificationService.pendingMissedOrderCheck = false; // Reset the flag
    } else {
      // Only show warning for orders canceled AFTER the last time the user saw this dialog
      final lastCheckMs = await StorageService.instance.getLastMissedOrderCheckMs();
      newMissedOrders = rawOrders.where((o) {
        final canceledAt = DateTime.tryParse(o['canceledAt']?.toString() ?? o['updatedAt']?.toString() ?? '');
        if (canceledAt == null) return false;
        return canceledAt.millisecondsSinceEpoch > lastCheckMs;
      }).toList();
    }

    if (!mounted || newMissedOrders.isEmpty) return;

    final lostRevenue = newMissedOrders.fold<num>(
      0, (sum, o) => sum + ((o['totalAmount'] as num?) ?? 0),
    );

    _showMissedOrderWarningModal(newMissedOrders.length, lostRevenue.toInt());
  }

  void _showMissedOrderWarningModal(int count, int lostRevenue) {
    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 32,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Red warning header
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFE11D48), Color(0xFFFF4D6D)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24),
                  ),
                ),
                child: Column(
                  children: [
                    const Text('⚠️', style: TextStyle(fontSize: 40)),
                    const SizedBox(height: 8),
                    Text(
                      'Order လွတ်သွားပြီ!',
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'App ကို ကြည့်မနေတဲ့အချိန် Order $count ခု Cancel ဖြစ်သွားပါသည်',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              // Body
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    // Revenue lost chip
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFFCDD2)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('💸', style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ဆုံးရှုံးသွားသော ငွေ',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  color: const Color(0xFF9F1239),
                                ),
                              ),
                              Text(
                                '${lostRevenue.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',')} MMK',
                                style: GoogleFonts.poppins(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFFE11D48),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '📱 App ကို အမြဲဖွင့်ထားပြီး Notification Sound ကြည့်ပါ။ Order ဝင်လာတာနဲ့ ချက်ချင်း Response ပေးပါ!',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Theme.of(context).textTheme.bodyMedium?.color?.withValues(alpha: 0.7),
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          await StorageService.instance.setLastMissedOrderCheckMs(
                            DateTime.now().millisecondsSinceEpoch,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE11D48),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: Text(
                          'သိပါပြီ — ဆက်လက် ကြိုးစားမည်',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAutoPausedDialog() {
    if (!mounted) return;
    Vibration.vibrate(duration: 1000);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Text('🚨', style: TextStyle(fontSize: 28)),
            const SizedBox(width: 8),
            Text(
              'Shop Auto-Paused',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          'You missed 3 orders today and your shop was automatically taken offline to protect users.\n\nPlease turn your shop back online if you are ready to receive orders.',
          style: GoogleFonts.poppins(fontSize: 14, height: 1.5),
        ),
        actions: [
          PrimaryGradientButton(
            text: 'I am ready',
            onPressed: () {
              Navigator.pop(context);
              // Jump to Profile to toggle status, or handle directly here
              setState(() => _currentIndex = _activeTabs.indexOf(MainTab.profile));
            },
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    if (OrdersTabNavigation.returnToOrdersTab == _returnToOrdersTab) {
      OrdersTabNavigation.returnToOrdersTab = null;
    }
    _socketSubscription?.cancel();
    _notificationSubscription?.cancel();
    _shopAutoPausedSubscription?.cancel();
    _alertAudioPlayer?.dispose();
    _vibrationTimer?.cancel();
    _fgHeartbeatTimer?.cancel();
    OrderAlertSoundManager.setAppInForeground(false);
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _playAlertSoundIfNotViewing(String orderId) async {
    final routeName = 'order_detail_$orderId';
    bool isAlreadyOnThisOrder = false;
    Navigator.popUntil(context, (route) {
      if (route.settings.name == routeName) {
        isAlreadyOnThisOrder = true;
      }
      return true; // Don't actually pop anything
    });

    if (!isAlreadyOnThisOrder &&
        OrderAlertSoundManager.activeViewingOrderId != orderId) {
      if (NotificationService.justClickedNotification) {
        return; // User just clicked notification, skip duplicate sound
      }

      await NotificationService().cancelNotification(99999);
      await OrderAlertSoundManager.instance.playNewOrderAlert();
    }
  }

  void _stopAlertSound() {
    OrderAlertSoundManager.instance.stopAlert();
  }

  void _setupWebSocketListener() {
    AppLogger.realtime('MainNavigation: setting up listener');
    
    _notificationSubscription = NotificationService.orderAcknowledgedStream.stream.listen((_) {
      AppLogger.realtime('MainNavigation: Order acknowledged via FCM push. Stopping alerts.');
      _stopAlertSound();
      if (!mounted) return;
      if (_isIncomingOrderDialogOpen && Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    });

    _socketSubscription = WebSocketService().orderUpdates.listen((event) async {
      AppLogger.realtime(
        'MainNavigation event: ${event['type']}, msg: ${event['message']}',
      );

      final dynamic rawOrder = event['order'];
      final dynamic rawMsg = event['message'];
      final String? msg = rawMsg?.toString();

      final String? type = event['type']?.toString();

      if (type == 'ORDER_ACKNOWLEDGED') {
        AppLogger.realtime('MainNavigation: Order acknowledged by another admin. Stopping alerts.');
        _stopAlertSound();
        if (!mounted) return;
        if (_isIncomingOrderDialogOpen && Navigator.canPop(context)) {
          Navigator.pop(context); // Close NewOrderDialog if open
        }
        return;
      }

      if (rawOrder != null) {
        final orderData = OrderModel.fromJson(rawOrder);

        if (mounted) {
          final String status = orderData.status.toUpperCase();
          final String? lowerMsg = msg?.toLowerCase();
          final bool isTwoMinWarning =
              lowerMsg != null &&
              (lowerMsg.contains('2 min') || lowerMsg.contains('2 မိနစ်'));

          AppLogger.realtime(
            'MainNavigation logic check -> status: $status, isTwoMin: $isTwoMinWarning',
          );

          if (isTwoMinWarning) {
            AppLogger.realtime('MainNavigation: triggering OrderWarningDialog (2-min)');
            OrderAlertSoundManager.instance.playWarningAlert();
            await showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => OrderWarningDialog(
                message: msg!,
                order: orderData,
                onTakeAction: () {
                  Navigator.pop(context);
                  _navigateToOrderDetail(orderData);
                },
              ),
            );
            _stopAlertSound();
          } else if (status == 'PENDING' ||
              status == 'NEW' ||
              event['type'] == 'NEW_ORDER') {
            final orderIdStr = orderData.id.toString();
            if (_isIncomingOrderDialogOpen && _activeIncomingOrderId == orderIdStr) {
              AppLogger.realtime(
                'MainNavigation: NewOrderDialog already open for order $orderIdStr; ensuring alert sound without stacking dialog',
              );
              _playAlertSoundIfNotViewing(orderIdStr);
              return;
            }
            AppLogger.realtime('MainNavigation: triggering NewOrderDialog (Fullscreen)');
            HapticFeedback.heavyImpact();
            _playAlertSoundIfNotViewing(orderIdStr);
            _isIncomingOrderDialogOpen = true;
            _activeIncomingOrderId = orderIdStr;
            await showGeneralDialog(
              context: context,
              barrierDismissible: false,
              barrierLabel: 'NewOrderDialog',
              transitionDuration: const Duration(milliseconds: 280),
              pageBuilder: (dialogContext, anim1, anim2) => NewOrderDialog(
                order: orderData,
                onViewOrder: () {
                  Navigator.pop(dialogContext);
                  _navigateToOrderDetail(orderData);
                },
              ),
              transitionBuilder: (context, anim1, anim2, child) {
                return SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.08),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic)),
                  child: FadeTransition(opacity: anim1, child: child),
                );
              },
            );
            _isIncomingOrderDialogOpen = false;
            _activeIncomingOrderId = null;
            _stopAlertSound();
          } else if (status == 'CANCELED') {
            AppLogger.realtime('MainNavigation: triggering OrderCancelledDialog (Fullscreen)');
            _stopAlertSound();
            OrderAlertSoundManager.instance.playOrderCancelledAlert();
            // Close any currently open dialog (e.g. NewOrderDialog)
            if (_isIncomingOrderDialogOpen && Navigator.canPop(context)) {
              Navigator.pop(context);
            }
            await showGeneralDialog(
              context: context,
              barrierDismissible: false,
              barrierLabel: 'OrderCancelledDialog',
              transitionDuration: const Duration(milliseconds: 280),
              pageBuilder: (dialogContext, anim1, anim2) => OrderCancelledDialog(
                order: orderData,
                onViewOrder: () {
                  Navigator.pop(dialogContext);
                  _navigateToOrderDetail(orderData);
                },
              ),
              transitionBuilder: (context, anim1, anim2, child) {
                return SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.08),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOutCubic)),
                  child: FadeTransition(opacity: anim1, child: child),
                );
              },
            );
          } else if (msg != null && msg.trim().isNotEmpty) {
            // Generic warning for other status updates with messages
            AppLogger.realtime('MainNavigation: triggering OrderWarningDialog (generic)');
            HapticFeedback.vibrate();
            _playAlertSoundIfNotViewing(orderData.id.toString());
            await showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => OrderWarningDialog(
                message: msg,
                order: orderData,
                onTakeAction: () {
                  Navigator.pop(context);
                  _navigateToOrderDetail(orderData);
                },
              ),
            );
            _stopAlertSound();
          } else if (status != 'PENDING' && status != 'NEW') {
            _stopAlertSound();
          }
        }
      }
    });
  }

  Future<void> _navigateToOrderDetail(OrderModel order) async {
    final routeName = 'order_detail_${order.id}';

    // Check if we are already viewing this order
    bool isAlreadyOnThisOrder = false;
    Navigator.popUntil(context, (route) {
      if (route.settings.name == routeName) {
        isAlreadyOnThisOrder = true;
      }
      return true; // Don't actually pop anything
    });

    if (isAlreadyOnThisOrder) {
      AppLogger.realtime('Already viewing order ${order.id}, skipping navigation.');
      return;
    }

    final result = await Navigator.push(
      context,
      PageRouteBuilder(
        settings: RouteSettings(name: routeName),
        pageBuilder: (context, animation, secondaryAnimation) =>
            OrderDetailScreen(order: order),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          const curve = Curves.easeOut;
          var tween = Tween(
            begin: begin,
            end: end,
          ).chain(CurveTween(curve: curve));
          return SlideTransition(
            position: animation.drive(tween),
            child: child,
          );
        },
        reverseTransitionDuration: Duration.zero,
      ),
    );

    if (result != null && result is String) {
      final orderIdx = _activeTabs.indexOf(MainTab.order);
      if (orderIdx != -1) {
        setState(() {
          _currentIndex = orderIdx;
          if (orderIdx < _visited.length) {
            _visited[orderIdx] = true;
          }
        });
      }
      // Wait for build if we just switched tab
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ordersKey.currentState?.refresh();
        _ordersKey.currentState?.switchToStatus(result);
      });
    }
  }



  Widget _buildGradientItem(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ShaderMask(
        shaderCallback: (Rect bounds) {
          return AppColors.primaryGradient.createShader(bounds);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PhosphorIcon(icon, size: 28, color: Colors.white),
            SizedBox(height: 2),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInactiveItem(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(icon, size: 28, color: Theme.of(context).textTheme.bodySmall?.color),
          SizedBox(height: 2),
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileImageItem(String? logoUrl, String label, {required bool isActive}) {
    final inactiveColor = Theme.of(context).textTheme.bodySmall?.color?.withValues(alpha: 0.3) ?? Colors.grey;
    final bgColor = Theme.of(context).bottomNavigationBarTheme.backgroundColor
        ?? Theme.of(context).cardColor;

    // Build the avatar image separately (no color tinting)
    Widget avatarInner = ClipOval(
      child: (logoUrl != null && logoUrl.isNotEmpty)
          ? CachedNetworkImage(
              imageUrl: logoUrl,
              width: 24,
              height: 24,
              fit: BoxFit.cover,
              placeholder: (context, url) => _buildInitialPlaceholder(isActive),
              errorWidget: (context, url, error) => _buildInitialPlaceholder(isActive),
            )
          : SizedBox(width: 24, height: 24, child: _buildInitialPlaceholder(isActive)),
    );

    Widget ring;
    if (isActive) {
      // Stack: gradient filled outer circle → opaque background inner circle → avatar
      // This creates a gradient ring WITHOUT coloring the image
      ring = SizedBox(
        width: 34,
        height: 34,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 1. Gradient outer circle (the ring)
            Container(
              width: 34,
              height: 34,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [AppColors.primary, Color(0xFFFB923C)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            // 2. Solid background inner circle (cuts out the center, leaving only the ring)
            Container(
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: bgColor,
              ),
            ),
            // 3. Avatar image (sits on top, unaffected by gradient)
            SizedBox(width: 25, height: 25, child: avatarInner),
          ],
        ),
      );
    } else {
      ring = SizedBox(
        width: 34,
        height: 34,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: inactiveColor, width: 1.5),
              ),
            ),
            SizedBox(width: 25, height: 25, child: avatarInner),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ring,
          const SizedBox(height: 2),
          if (isActive)
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [AppColors.primary, Color(0xFFFB923C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ).createShader(bounds),
              child: Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            )
          else
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).textTheme.bodySmall?.color,
              ),
            ),
        ],
      ),
    );
  }


  Widget _buildInitialPlaceholder(bool isActive) {
    return Center(
      child: Text(
        _shopProfile?.displayName.isNotEmpty == true
            ? _shopProfile!.displayName[0].toUpperCase()
            : 'S',
        style: GoogleFonts.poppins(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isActive ? AppColors.primary : Theme.of(context).textTheme.bodySmall?.color,
        ),
      ),
    );
  }



  /// Overlays the live unread-chat count on top of the Chat tab icon.
  Widget _withChatBadge(Widget child) {
    return ValueListenableBuilder<int>(
      valueListenable: ChatUnreadController.instance.unread,
      builder: (context, count, _) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            child,
            if (count > 0)
              Positioned(
                right: -2,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Color(0xFFED3973),
                    shape: BoxShape.circle,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String _getTabTitle(MainTab tab, AppLocalizations? t) {
    switch (tab) {
      case MainTab.order: return t?.translate('order') ?? 'Order';
      case MainTab.menu: return t?.translate('home') ?? 'Home';
      case MainTab.report: return t?.translate('report') ?? 'Report';
      case MainTab.chat: return t?.translate('chat') ?? 'Chat';
      case MainTab.profile: return t?.translate('profile') ?? 'Profile';
    }
  }

  String _getAppBarTitle(MainTab tab, AppLocalizations? t) {
    switch (tab) {
      case MainTab.order: return t?.translate('order') ?? 'Order';
      case MainTab.menu: return t?.translate('home') ?? 'Home';
      case MainTab.report: return t?.translate('report') ?? 'Report';
      case MainTab.chat: return t?.translate('chat') ?? 'Chat';
      case MainTab.profile: return t?.translate('profile') ?? 'Profile';
    }
  }

  BottomNavigationBarItem _buildNavItem(MainTab tab, AppLocalizations? t) {
    final title = _getTabTitle(tab, t);
    switch (tab) {
      case MainTab.order:
        return BottomNavigationBarItem(
          icon: _buildInactiveItem(PhosphorIconsRegular.cookingPot, title),
          activeIcon: _buildGradientItem(PhosphorIconsFill.cookingPot, title),
          label: title,
        );
      case MainTab.menu:
        return BottomNavigationBarItem(
          icon: _buildInactiveItem(PhosphorIconsRegular.houseLine, title),
          activeIcon: _buildGradientItem(PhosphorIconsFill.houseLine, title),
          label: title,
        );
      case MainTab.report:
        return BottomNavigationBarItem(
          icon: _buildInactiveItem(PhosphorIconsRegular.listHeart, title),
          activeIcon: _buildGradientItem(PhosphorIconsFill.listHeart, title),
          label: title,
        );
      case MainTab.chat:
        return BottomNavigationBarItem(
          icon: _withChatBadge(_buildInactiveItem(PhosphorIconsRegular.chatCircle, title)),
          activeIcon: _withChatBadge(_buildGradientItem(PhosphorIconsFill.chatCircle, title)),
          label: title,
        );
      case MainTab.profile:
        return BottomNavigationBarItem(
          icon: _buildProfileImageItem(_shopProfile?.logoUrl, title, isActive: false),
          activeIcon: _buildProfileImageItem(_shopProfile?.logoUrl, title, isActive: true),
          label: title,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final activeTabs = _activeTabs;
    final currentTab = activeTabs[_currentIndex];
    final isNoAppBar = currentTab == MainTab.menu || currentTab == MainTab.order;
    
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: isNoAppBar
          ? null
          : AppBar(
              backgroundColor: Theme.of(context).appBarTheme.backgroundColor,
              elevation: 0,
              scrolledUnderElevation: 0,
              centerTitle: false,
              titleSpacing: 12,
              title: AppBarTitleWithLogo(
                title: _getAppBarTitle(currentTab, t),
                fontSize: 17,
              ),
              actions: const [
                NotificationBadgeIcon(),
                SizedBox(width: 8),
              ],
            ),
      body: IndexedStack(
        index: _currentIndex.clamp(0, activeTabs.length - 1),
        children: activeTabs.asMap().entries.map((entry) {
          final int idx = entry.key;
          final MainTab tab = entry.value;
          final bool isCurrent = idx == _currentIndex;
          if (isCurrent && idx < _visited.length) {
            _visited[idx] = true;
          }
          final bool shouldRender = (idx < _visited.length && _visited[idx]) || isCurrent;
          return shouldRender ? _pageInstances[tab]! : const SizedBox.shrink();
        }).toList(),
      ),

      bottomNavigationBar: Theme(
        data: Theme.of(context).copyWith(
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
        onTap: (index) {
          HapticFeedback.lightImpact();
          if (_currentIndex == index) {
            final tab = activeTabs[index];
            switch (tab) {
              case MainTab.order:
                _ordersKey.currentState?.refresh();
                break;
              case MainTab.menu:
                _menuKey.currentState?.refresh();
                break;
              case MainTab.report:
                break;
              case MainTab.chat:
                _chatKey.currentState?.refresh();
                break;
              case MainTab.profile:
                _profileKey.currentState?.refresh();
                break;
            }
          }
          setState(() {
            _currentIndex = index;
            _visited[index] = true;
          });
        },
        backgroundColor: Theme.of(context).cardColor,
        selectedItemColor: const Color(0xFFED3973),
        unselectedItemColor: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
        showSelectedLabels: false,
        showUnselectedLabels: false,
        selectedFontSize: 0,
        unselectedFontSize: 0,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
        items: activeTabs.map((tab) => _buildNavItem(tab, t)).toList(),
      ),
      ),
    );
  }

  /*
  Widget _buildAnalyticsButton() {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const AnalyticsPage()),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          gradient: AppColors.primaryGradient,
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.all(1.2),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PhosphorIcon(
                PhosphorIconsFill.chartPieSlice,
                size: 14,
                color: Color(0xFFED3973),
              ),
              SizedBox(width: 4),
              Text(
                "Analytics",
                style: GoogleFonts.poppins(
                  color: const Color(0xFFED3973),
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  */
}
