import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import 'package:my_shop/app.dart';
import 'package:my_shop/core/data/services/storage_service.dart';
import 'package:my_shop/core/localization/app_localizations.dart';
import 'package:my_shop/core/network/websocket_service.dart';
import 'package:my_shop/core/utils/app_colors.dart';
import 'package:my_shop/features/call/data/shop_call_session.dart';
import 'package:my_shop/features/orders/data/models/order_model.dart';
import 'package:my_shop/features/orders/data/services/order_service.dart';
import 'package:my_shop/features/orders/presentation/screens/live_delivery_tracking_screen.dart';
import 'package:my_shop/features/profile/data/models/shop_profile_model.dart';
import 'package:my_shop/features/profile/data/services/profile_service.dart';

/// Resolved localized title + body pair for a Lalamove delivery milestone.
class LocalizedDeliveryCopy {
  final String title;
  final String body;
  final String actionLabel;

  const LocalizedDeliveryCopy({
    required this.title,
    required this.body,
    required this.actionLabel,
  });
}

/// Pure, context-free EN / MY / TH copy resolver for Lalamove driver milestones.
/// Safe to invoke from both foreground UI widgets AND the background FCM isolate.
class LalamoveDeliveryText {
  static const Set<String> cancelledStatuses = {
    'REJECTED',
    'CANCELLED',
    'CANCELED',
    'EXPIRED',
  };

  static const Set<String> activeDriverStatuses = {
    'ON_GOING',
    'ASSIGNED',
    'ACCEPTED',
  };

  static String formatShortOrderRef(String? rawRef, String orderId) {
    final cleaned = (rawRef ?? '').trim();
    if (cleaned.isEmpty) return '#$orderId';
    final parts = cleaned.split('-');
    final tail = parts.last.trim();
    if (tail.isNotEmpty) {
      return tail.startsWith('#') ? tail : '#$tail';
    }
    return cleaned.startsWith('#') ? cleaned : '#$cleaned';
  }

  static LocalizedDeliveryCopy resolve({
    required String step,
    required String orderRef,
    required String langCode,
    String? driverName,
    Map<String, dynamic>? pushData,
  }) {
    final lang = langCode.toLowerCase();
    final ref = orderRef.startsWith('#') ? orderRef : '#$orderRef';
    final driver = (driverName ?? '').trim();

    // Action CTA label
    final String actionLabel;
    if (step == 'DRIVER_DELIVERED') {
      actionLabel = lang == 'my'
          ? 'ကြည့်မည်'
          : lang == 'th'
              ? 'ดูรายละเอียด'
              : 'View';
    } else if (step == 'DRIVER_REJECTED') {
      actionLabel = lang == 'my'
          ? 'ပြန်ရှာမည်'
          : lang == 'th'
              ? 'ค้นหาใหม่'
              : 'Retry';
    } else {
      actionLabel = lang == 'my'
          ? 'မြေပုံ'
          : lang == 'th'
              ? 'ดูแผนที่'
              : 'Map';
    }

    // Prefer exact server-supplied localized strings when present in push data
    if (pushData != null) {
      final suffix = lang == 'my'
          ? 'My'
          : lang == 'th'
              ? 'Th'
              : 'En';
      final serverTitle = pushData['title$suffix']?.toString().trim();
      final serverBody = pushData['body$suffix']?.toString().trim();
      if (serverTitle != null &&
          serverTitle.isNotEmpty &&
          serverBody != null &&
          serverBody.isNotEmpty) {
        return LocalizedDeliveryCopy(
          title: serverTitle,
          body: serverBody,
          actionLabel: actionLabel,
        );
      }
    }

    final dEn = driver.isNotEmpty ? driver : 'Lalamove Driver';
    final dMy = driver.isNotEmpty ? driver : 'Lalamove Driver';
    final dTh = driver.isNotEmpty ? driver : 'คนขับ Lalamove';

    switch (step) {
      case 'DRIVER_ACCEPTED':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'Driver လက်ခံလိုက်ပါပြီ • $ref',
            body: '$dMy သည် အော်ဒါလာယူရန် ဆိုင်သို့ လာနေပါသည်။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'คนขับรับงานแล้ว • $ref',
            body: '$dTh กำลังเดินทางมารับออเดอร์ที่ร้านของคุณ',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Driver Accepted • $ref',
          body: '$dEn is heading to your store to pick up the order.',
          actionLabel: actionLabel,
        );

      case 'DRIVER_SEARCHING_NEW':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'Driver အသစ် ပြန်ရှာနေပါသည် • $ref',
            body: 'အရင် Driver ပယ်ဖျက်သွားပါသည်။ Driver အသစ် ပြန်ရှာပေးနေပါသည်။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'กำลังค้นหาคนขับใหม่ • $ref',
            body: 'คนขับก่อนหน้ายกเลิกงาน กำลังค้นหาคนขับใหม่ให้คุณ...',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Finding New Driver • $ref',
          body: 'Previous driver cancelled. Lalamove is finding a new driver...',
          actionLabel: actionLabel,
        );

      case 'DRIVER_REJECTED':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'Driver ရှာဖွေမှု ပယ်ဖျက်ခံရသည် • $ref',
            body: 'Driver ပယ်ဖျက်သွားပါသည်။ Driver အသစ် ပြန်ခေါ်ရန် နှိပ်ပါ။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'ยกเลิกการค้นหาคนขับ • $ref',
            body: 'คนขับยกเลิกหรือปฏิเสธงาน แตะเพื่อค้นหาคนขับใหม่',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Driver Search Cancelled • $ref',
          body: 'Driver cancelled or rejected the job. Tap to find a new driver.',
          actionLabel: actionLabel,
        );

      case 'DRIVER_ARRIVED':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'Driver ဆိုင်ရှေ့ရောက်ပါပြီ • $ref',
            body: '$dMy ဆိုင်ရှေ့တွင် စောင့်နေပါသည်။ အော်ဒါပေးအပ်ပေးပါ။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'คนขับมาถึงร้านแล้ว • $ref',
            body: '$dTh รออยู่ที่หน้าร้านแล้ว กรุณาส่งมอบออเดอร์',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Driver Arrived at Store • $ref',
          body: '$dEn is waiting at your store. Please hand over the order.',
          actionLabel: actionLabel,
        );

      case 'DRIVER_PICKED_UP':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'အော်ဒါ ယူဆောင်သွားပါပြီ • $ref',
            body: '$dMy အော်ဒါယူသွားပြီး ဝယ်ယူသူထံ ပို့ဆောင်နေပါသည်။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'รับออเดอร์แล้ว • $ref',
            body: '$dTh รับออเดอร์แล้วและกำลังเดินทางไปส่งลูกค้า',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Order Picked Up • $ref',
          body: '$dEn picked up the order and is heading to the customer.',
          actionLabel: actionLabel,
        );

      case 'DRIVER_DELIVERED':
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'အော်ဒါ ပို့ဆောင်ပြီးပါပြီ • $ref',
            body: 'အော်ဒါ $ref ကို ဝယ်ယူသူထံ အောင်မြင်စွာ ပို့ဆောင်ပြီးပါပြီ!',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'จัดส่งสำเร็จแล้ว • $ref',
            body: 'ออเดอร์ $ref จัดส่งถึงลูกค้าเรียบร้อยแล้ว!',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Order Delivered • $ref',
          body: 'Order $ref has been safely delivered to the customer!',
          actionLabel: actionLabel,
        );

      default:
        if (lang == 'my') {
          return LocalizedDeliveryCopy(
            title: 'ပို့ဆောင်မှု အခြေအနေ • $ref',
            body: 'Lalamove ပို့ဆောင်မှု အခြေအနေ အသစ်ရှိပါသည်။',
            actionLabel: actionLabel,
          );
        } else if (lang == 'th') {
          return LocalizedDeliveryCopy(
            title: 'อัปเดตการจัดส่ง • $ref',
            body: 'มีอัปเดตสถานะคนขับ Lalamove สำหรับออเดอร์ของคุณ',
            actionLabel: actionLabel,
          );
        }
        return LocalizedDeliveryCopy(
          title: 'Delivery Update • $ref',
          body: 'New Lalamove delivery status update for your order.',
          actionLabel: actionLabel,
        );
    }
  }
}

class LalamoveBannerAlert {
  final String orderId;
  final String? shopId;
  final String orderRef;
  final String step;
  final String? driverName;
  final Map<String, dynamic>? pushData;
  final DateTime createdAt;

  LalamoveBannerAlert({
    required this.orderId,
    this.shopId,
    required this.orderRef,
    required this.step,
    this.driverName,
    this.pushData,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();
}

/// Global controller that listens to real-time Lalamove delivery milestones
/// (via WebSocket and foreground FCM) and surfaces a top floating notification
/// widget whenever the shop owner is OUTSIDE the Lalamove Map tracking screen.
class LalamoveDeliveryBannerController {
  LalamoveDeliveryBannerController._();
  static final LalamoveDeliveryBannerController instance =
      LalamoveDeliveryBannerController._();

  static final RegExp _numericIdRegex = RegExp(r'^\d+$');
  static const int _maxTrackedOrders = 200;

  final ValueNotifier<LalamoveBannerAlert?> currentAlert =
      ValueNotifier<LalamoveBannerAlert?>(null);

  StreamSubscription<Map<String, dynamic>>? _wsSub;
  Timer? _autoDismissTimer;
  bool _started = false;
  bool _isOpeningMap = false;

  final Map<String, String> _lastStatusByOrder = {};
  final Map<String, String?> _lastDriverByOrder = {};
  final Map<String, DateTime> _recentDedupe = {};

  static const Duration _dedupeWindow = Duration(seconds: 15);
  static const Duration _bannerDisplayDuration = Duration(seconds: 8);

  static bool isValidNumericId(String? value) {
    if (value == null) return false;
    return _numericIdRegex.hasMatch(value.trim());
  }

  /// Clears all in-memory state and dismisses any visible banner.
  /// Must be called on logout, account deletion, or token expiry so no
  /// previous-account banner or cached state ever leaks across sessions.
  void reset() {
    dismiss();
    _lastStatusByOrder.clear();
    _lastDriverByOrder.clear();
    _recentDedupe.clear();
  }

  void _recordOrderState(String orderId, {String? status, String? driver, bool clearDriver = false}) {
    if (status != null && status.isNotEmpty) {
      // Re-insert so Dart's LinkedHashMap keeps most recently active orders at the tail (LRU)
      _lastStatusByOrder.remove(orderId);
      _lastStatusByOrder[orderId] = status;
      while (_lastStatusByOrder.length > _maxTrackedOrders) {
        final oldest = _lastStatusByOrder.keys.first;
        _lastStatusByOrder.remove(oldest);
        _lastDriverByOrder.remove(oldest);
      }
    }
    if (clearDriver) {
      _lastDriverByOrder.remove(orderId);
    } else if (driver != null) {
      _lastDriverByOrder.remove(orderId);
      _lastDriverByOrder[orderId] = driver;
      while (_lastDriverByOrder.length > _maxTrackedOrders) {
        _lastDriverByOrder.remove(_lastDriverByOrder.keys.first);
      }
    }
  }

  void start() {
    if (_started) return;
    _started = true;

    _wsSub = WebSocketService().orderUpdates.listen(_handleWebSocketEvent);

    // Automatically dismiss the top banner if the user navigates into the map screen
    LiveDeliveryTrackingScreen.activeOrderIdNotifier.addListener(() {
      final activeMapId = LiveDeliveryTrackingScreen.activeOrderIdNotifier.value;
      final showing = currentAlert.value;
      if (activeMapId != null && showing != null && showing.orderId == activeMapId) {
        dismiss();
      }
    });
  }

  /// Called by [NotificationService] when a foreground FCM push arrives with
  /// `type == 'LALAMOVE_DELIVERY_STEP'`.
  void handlePushData(Map<String, dynamic> data) {
    final orderId = (data['orderId'] ?? data['order_id'] ?? data['id'])
        ?.toString()
        .trim();
    final step = data['deliveryStep']?.toString().trim().toUpperCase();
    if (!isValidNumericId(orderId) || step == null || step.isEmpty) {
      return;
    }

    final rawShopId = data['shopId']?.toString().trim();
    final shopId = isValidNumericId(rawShopId) ? rawShopId : null;
    final llmStatus = data['lalamoveStatus']?.toString().trim().toUpperCase();
    final driverName = data['driverName']?.toString().trim();
    final normalizedDriver =
        (driverName != null && driverName.isNotEmpty) ? driverName : null;

    _recordOrderState(
      orderId!,
      status: llmStatus,
      driver: normalizedDriver,
      clearDriver: normalizedDriver == null,
    );

    final orderRef = LalamoveDeliveryText.formatShortOrderRef(
      data['orderRef']?.toString(),
      orderId,
    );

    unawaited(
      _presentIfOutsideMap(
        LalamoveBannerAlert(
          orderId: orderId,
          shopId: shopId,
          orderRef: orderRef,
          step: step,
          driverName: normalizedDriver,
          pushData: data,
        ),
      ),
    );
  }

  void _handleWebSocketEvent(Map<String, dynamic> raw) {
    final Map<String, dynamic> data = (raw['order'] is Map<String, dynamic>)
        ? raw['order'] as Map<String, dynamic>
        : (raw['order'] is Map)
            ? Map<String, dynamic>.from(raw['order'] as Map)
            : raw;

    final orderId = (data['id'] ?? data['orderId'] ?? raw['orderId'] ?? raw['id'])
        ?.toString()
        .trim();
    if (!isValidNumericId(orderId)) return;

    final rawShopId = (data['shopId'] ?? raw['shopId'])?.toString().trim();
    final shopId = isValidNumericId(rawShopId) ? rawShopId : null;

    final llmStatus = (data['lalamoveStatus'] ?? raw['lalamoveStatus'])
        ?.toString()
        .trim()
        .toUpperCase();
    final explicitStep = (data['deliveryStep'] ?? raw['deliveryStep'])
        ?.toString()
        .trim()
        .toUpperCase();
    final isDriverCancelled =
        data['isDriverCancelled'] == true || raw['isDriverCancelled'] == true;
    final hasLalamoveId = (data['lalamoveOrderId'] ?? raw['lalamoveOrderId'])
            ?.toString()
            .trim()
            .isNotEmpty ==
        true;
    final isLalamove =
        data['isLalamove'] == true ||
        raw['isLalamove'] == true ||
        hasLalamoveId ||
        (llmStatus != null && llmStatus.isNotEmpty) ||
        (explicitStep != null && explicitStep.isNotEmpty);

    if (!isLalamove) return;

    final rawDriver = data['driverName'] ??
        data['deliveryRiderName'] ??
        (data['driver'] is Map ? (data['driver'] as Map)['name'] : null);
    final driverName = rawDriver?.toString().trim();
    final normalizedDriver =
        (driverName != null && driverName.isNotEmpty && driverName != 'Assigning Rider...')
            ? driverName
            : null;

    final prevStatus = _lastStatusByOrder[orderId!] ?? '';
    final prevDriver = _lastDriverByOrder[orderId];

    // ANTI-FLICKER: Never let stale out-of-order WS events regress terminal/post-pickup states
    final isStaleRegression =
        ((prevStatus == 'COMPLETED' || prevStatus == 'DELIVERED') &&
            llmStatus != 'COMPLETED' &&
            llmStatus != 'DELIVERED') ||
        (prevStatus == 'PICKED_UP' &&
            !isDriverCancelled &&
            (llmStatus == 'ASSIGNING_DRIVER' ||
                llmStatus == 'ON_GOING' ||
                llmStatus == 'ARRIVED_AT_STORE'));
    if (isStaleRegression) return;

    // Resolve step either from explicit backend tag or status transition diff
    String? step = (explicitStep != null && explicitStep.isNotEmpty)
        ? explicitStep
        : _inferStepFromTransition(
            prevStatus: prevStatus,
            nextStatus: llmStatus ?? '',
            prevDriver: prevDriver,
            nextDriver: normalizedDriver,
            isDriverCancelled: isDriverCancelled,
          );

    final clearDriver = llmStatus == 'ASSIGNING_DRIVER' ||
        isDriverCancelled ||
        LalamoveDeliveryText.cancelledStatuses.contains(llmStatus);
    _recordOrderState(
      orderId,
      status: llmStatus,
      driver: normalizedDriver,
      clearDriver: clearDriver,
    );

    if (step == null) return;

    final orderRef = LalamoveDeliveryText.formatShortOrderRef(
      (data['lastOrderNo'] ?? raw['lastOrderNo'])?.toString(),
      orderId,
    );

    unawaited(
      _presentIfOutsideMap(
        LalamoveBannerAlert(
          orderId: orderId,
          shopId: shopId,
          orderRef: orderRef,
          step: step,
          driverName: normalizedDriver,
        ),
      ),
    );
  }

  String? _inferStepFromTransition({
    required String prevStatus,
    required String nextStatus,
    required String? prevDriver,
    required String? nextDriver,
    required bool isDriverCancelled,
  }) {
    if (nextStatus.isEmpty) return null;

    if (nextStatus == 'COMPLETED' || nextStatus == 'DELIVERED') {
      if (prevStatus == 'COMPLETED' || prevStatus == 'DELIVERED') return null;
      return 'DRIVER_DELIVERED';
    }
    if (nextStatus == 'PICKED_UP') {
      if (prevStatus == 'PICKED_UP' ||
          prevStatus == 'COMPLETED' ||
          prevStatus == 'DELIVERED') {
        return null;
      }
      return 'DRIVER_PICKED_UP';
    }
    if (nextStatus == 'ARRIVED_AT_STORE') {
      if (prevStatus == 'ARRIVED_AT_STORE') return null;
      return 'DRIVER_ARRIVED';
    }
    if (isDriverCancelled || LalamoveDeliveryText.cancelledStatuses.contains(nextStatus)) {
      if (LalamoveDeliveryText.cancelledStatuses.contains(prevStatus)) return null;
      return 'DRIVER_REJECTED';
    }
    if (nextStatus == 'ASSIGNING_DRIVER') {
      final wasActiveOrCancelled =
          LalamoveDeliveryText.activeDriverStatuses.contains(prevStatus) ||
          prevStatus == 'ARRIVED_AT_STORE' ||
          LalamoveDeliveryText.cancelledStatuses.contains(prevStatus);
      return wasActiveOrCancelled ? 'DRIVER_SEARCHING_NEW' : null;
    }
    if (LalamoveDeliveryText.activeDriverStatuses.contains(nextStatus)) {
      if (prevStatus == 'COMPLETED' ||
          prevStatus == 'DELIVERED' ||
          prevStatus == 'PICKED_UP') {
        return null;
      }
      final isFresh = !LalamoveDeliveryText.activeDriverStatuses.contains(prevStatus) &&
          prevStatus != 'ARRIVED_AT_STORE';
      final isSwapped =
          nextDriver != null && prevDriver != null && nextDriver != prevDriver;
      if (isFresh || isSwapped) {
        return 'DRIVER_ACCEPTED';
      }
    }
    return null;
  }

  Future<void> _presentIfOutsideMap(LalamoveBannerAlert alert) async {
    // Only display in-app floating widget while app is active in foreground
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return;
    }

    // Security: never show shop order banners when logged out or on another shop's workspace
    if (!await StorageService.instance.hasToken()) {
      return;
    }
    if (alert.shopId != null) {
      final selectedShopId = await StorageService.instance.getSelectedShopId();
      if (selectedShopId != null && selectedShopId.toString() != alert.shopId) {
        return;
      }
    }

    // Do NOT interrupt when the merchant is already inside the Lalamove Map page for this order
    if (LiveDeliveryTrackingScreen.activeOrderIdNotifier.value == alert.orderId) {
      return;
    }

    // Deduplicate WebSocket + foreground FCM races for the same step
    final driverKey =
        (alert.step == 'DRIVER_SEARCHING_NEW' || alert.step == 'DRIVER_REJECTED')
            ? ''
            : (alert.driverName ?? '').toLowerCase();
    final dedupeKey = '${alert.orderId}:${alert.step}:$driverKey';
    final now = DateTime.now();
    _recentDedupe.removeWhere((_, ts) => now.difference(ts) > _dedupeWindow);
    while (_recentDedupe.length > _maxTrackedOrders) {
      _recentDedupe.remove(_recentDedupe.keys.first);
    }
    final lastShown = _recentDedupe[dedupeKey];
    if (lastShown != null && now.difference(lastShown) < _dedupeWindow) {
      return;
    }
    _recentDedupe[dedupeKey] = now;

    HapticFeedback.mediumImpact();
    currentAlert.value = alert;

    _autoDismissTimer?.cancel();
    _autoDismissTimer = Timer(_bannerDisplayDuration, () {
      if (currentAlert.value?.createdAt == alert.createdAt) {
        currentAlert.value = null;
      }
    });
  }

  void dismiss() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    currentAlert.value = null;
  }

  /// Opens [LiveDeliveryTrackingScreen] directly for [orderId].
  /// Used when tapping either the in-app top floating widget OR an outside-app
  /// push notification.
  Future<void> openLiveMap(String orderId, {String? shopId}) async {
    final trimmedOrderId = orderId.trim();
    if (_isOpeningMap || !isValidNumericId(trimmedOrderId)) return;
    dismiss();

    // Security: ignore stale notification taps when logged out
    if (!await StorageService.instance.hasToken()) {
      return;
    }

    // Multi-shop safety: avoid cross-shop 404 when admin currently has another shop active
    if (isValidNumericId(shopId)) {
      final selectedShopId = await StorageService.instance.getSelectedShopId();
      if (selectedShopId != null && selectedShopId.toString() != shopId!.trim()) {
        debugPrint(
          '[LalamoveBanner] Skipping live map open for shop #$shopId while shop #$selectedShopId is active',
        );
        return;
      }
    }

    // Already viewing this exact order's live map
    if (LiveDeliveryTrackingScreen.activeOrderIdNotifier.value == trimmedOrderId) {
      return;
    }

    _isOpeningMap = true;
    try {
      final OrderModel? order = await OrderService().getOrderDetail(trimmedOrderId);
      if (order == null) return;

      final ShopProfileModel? profile = await ProfileService()
          .getShopProfile()
          .catchError((_) => null);

      final nav = App.navigatorKey.currentState;
      if (nav == null) return;

      nav.push(
        MaterialPageRoute(
          settings: RouteSettings(name: 'live_delivery_tracking_$trimmedOrderId'),
          builder: (_) => LiveDeliveryTrackingScreen(
            order: order,
            shopLatitude: profile?.latitude,
            shopLongitude: profile?.longitude,
          ),
        ),
      );
    } catch (e) {
      debugPrint('[LalamoveBanner] Failed to open live map for order $trimmedOrderId: $e');
    } finally {
      _isOpeningMap = false;
    }
  }
}

/// Sleek frosted-glass top floating notification banner mounted globally above
/// all app routes (outside the Lalamove Map screen).
class LalamoveDeliveryTopBanner extends StatelessWidget {
  const LalamoveDeliveryTopBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = LalamoveDeliveryBannerController.instance;
    return ValueListenableBuilder<LalamoveBannerAlert?>(
      valueListenable: controller.currentAlert,
      builder: (context, alert, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: LiveDeliveryTrackingScreen.activeOrderIdNotifier,
          builder: (context, activeMapOrderId, _) {
            final bool shouldShow =
                alert != null && activeMapOrderId != alert.orderId;

            return ValueListenableBuilder<ShopCallState>(
              valueListenable: ShopCallSession().state,
              builder: (context, callState, _) {
                final bool hasCallBanner =
                    callState == ShopCallState.connected ||
                    callState == ShopCallState.reconnecting;
                final topPadding = MediaQuery.of(context).padding.top +
                    (hasCallBanner ? 54.0 : 8.0);

                return IgnorePointer(
                  ignoring: !shouldShow,
                  child: AnimatedSlide(
                    duration: const Duration(milliseconds: 340),
                    curve: shouldShow ? Curves.easeOutBack : Curves.easeInCubic,
                    offset: shouldShow ? Offset.zero : const Offset(0, -1.35),
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 240),
                      opacity: shouldShow ? 1.0 : 0.0,
                      child: alert == null
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: EdgeInsets.fromLTRB(12, topPadding, 12, 0),
                              child: _LalamoveBannerCard(
                                key: ValueKey(
                                  '${alert.orderId}_${alert.step}_${alert.createdAt.millisecondsSinceEpoch}',
                                ),
                                alert: alert,
                              ),
                            ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

class _LalamoveBannerCard extends StatelessWidget {
  final LalamoveBannerAlert alert;

  const _LalamoveBannerCard({
    super.key,
    required this.alert,
  });

  Color _accentColorForStep(String step) {
    switch (step) {
      case 'DRIVER_DELIVERED':
        return const Color(0xFF10B981);
      case 'DRIVER_SEARCHING_NEW':
        return const Color(0xFFF59E0B);
      case 'DRIVER_REJECTED':
        return const Color(0xFFEF4444);
      case 'DRIVER_ARRIVED':
      case 'DRIVER_ACCEPTED':
      case 'DRIVER_PICKED_UP':
      default:
        return AppColors.primary;
    }
  }

  Widget _buildStepLeadingBadge(Color accent) {
    final bool useBikeImage =
        alert.step == 'DRIVER_ACCEPTED' || alert.step == 'DRIVER_PICKED_UP';

    IconData stepIcon;
    switch (alert.step) {
      case 'DRIVER_SEARCHING_NEW':
        stepIcon = PhosphorIconsBold.arrowsClockwise;
        break;
      case 'DRIVER_REJECTED':
        stepIcon = PhosphorIconsFill.warningCircle;
        break;
      case 'DRIVER_ARRIVED':
        stepIcon = PhosphorIconsFill.storefront;
        break;
      case 'DRIVER_DELIVERED':
        stepIcon = PhosphorIconsFill.checkCircle;
        break;
      default:
        stepIcon = PhosphorIconsFill.moped;
    }

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent.withValues(alpha: 0.12),
        border: Border.all(
          color: accent.withValues(alpha: 0.28),
          width: 1.4,
        ),
      ),
      child: Center(
        child: useBikeImage
            ? Padding(
                padding: const EdgeInsets.all(6),
                child: Image.asset(
                  'assets/images/delivery_bike_top.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Icon(stepIcon, color: accent, size: 22),
                ),
              )
            : Icon(stepIcon, color: accent, size: 22),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _accentColorForStep(alert.step);

    return ValueListenableBuilder<Locale>(
      valueListenable: LocalizationService.instance.localeNotifier,
      builder: (context, locale, _) {
        final copy = LalamoveDeliveryText.resolve(
          step: alert.step,
          orderRef: alert.orderRef,
          langCode: locale.languageCode,
          driverName: alert.driverName,
          pushData: alert.pushData,
        );

        return Dismissible(
          key: ValueKey('dismiss_${alert.createdAt.millisecondsSinceEpoch}'),
          direction: DismissDirection.up,
          onDismissed: (_) =>
              LalamoveDeliveryBannerController.instance.dismiss(),
          child: RepaintBoundary(
            child: Material(
              color: Colors.transparent,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => LalamoveDeliveryBannerController.instance
                        .openLiveMap(alert.orderId, shopId: alert.shopId),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B).withValues(alpha: 0.92)
                          : Colors.white.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.35 : 0.22),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildStepLeadingBadge(accent),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Image.asset(
                                    'assets/images/lalamove_icon.png',
                                    width: 13,
                                    height: 13,
                                    errorBuilder: (_, __, ___) => Icon(
                                      PhosphorIconsFill.moped,
                                      size: 13,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Lalamove',
                                    style: GoogleFonts.poppins(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      alert.orderRef,
                                      style: GoogleFonts.poppins(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2.5),
                              Text(
                                copy.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                copy.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFF475569),
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => LalamoveDeliveryBannerController
                                  .instance
                                  .dismiss(),
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Icon(
                                  PhosphorIconsBold.x,
                                  size: 15,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                gradient: AppColors.primaryGradient,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(alpha: 0.25),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Text(
                                copy.actionLabel,
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}
