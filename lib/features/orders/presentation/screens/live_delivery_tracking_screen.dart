import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../data/models/order_model.dart';
import '../../data/services/lalamove_webview_cache.dart';
import '../../data/services/order_service.dart';
import '../../../../core/utils/app_colors.dart';
import '../../../../core/utils/file_url_util.dart';
import '../../../../core/presentation/widgets/app_dialog.dart';
import '../../../../core/presentation/widgets/primary_gradient_button.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../main_navigation/presentation/screens/main_navigation_screen.dart';
import '../../../../core/network/websocket_service.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/config/env_config.dart';
import '../../../profile/data/services/profile_service.dart';
import '../../../profile/presentation/screens/delivery_rules_policy_page.dart';
import 'order_detail_screen.dart';

enum LalamoveLifecycleState {
  searching, // ASSIGNING_DRIVER - Finding rider
  accepted,  // ON_GOING - Rider found, heading to store
  arrived,   // ARRIVED_AT_STORE - Rider arrived at store
  pickedUp,  // PICKED_UP - Out for delivery to customer
  delivered, // COMPLETED - Delivered to customer
  rejected,  // REJECTED / CANCELLED - Rider rejected/cancelled
}

class LiveDeliveryTrackingScreen extends StatefulWidget {
  /// Tracks which order's live Lalamove map is currently open on screen, so
  /// the global top floating delivery banner only appears OUTSIDE this screen.
  static final ValueNotifier<String?> activeOrderIdNotifier =
      ValueNotifier<String?>(null);

  final OrderModel order;
  final bool? isSandbox;
  final double? shopLatitude;
  final double? shopLongitude;

  const LiveDeliveryTrackingScreen({
    super.key,
    required this.order,
    this.isSandbox,
    this.shopLatitude,
    this.shopLongitude,
  });

  @override
  State<LiveDeliveryTrackingScreen> createState() => _LiveDeliveryTrackingScreenState();
}

class _LiveDeliveryTrackingScreenState extends State<LiveDeliveryTrackingScreen> {
  late OrderModel _currentOrder;
  WebViewController? _webViewController;
  bool _isWebViewLoading = true;
  bool _usingLalamoveShareLink = false;
  String? _loadedShareLinkUrl;
  String? _failedShareLinkUrl;

  String? get _resolvedLalamoveShareLink {
    final raw =
        (_currentOrder.deliveryTrackingUrl ?? _currentOrder.trackingUrl ?? '')
            .trim();
    final lower = raw.toLowerCase();
    if (raw.isNotEmpty &&
        (lower.startsWith('https://') || lower.startsWith('http://')) &&
        (lower.contains('lalamove') ||
            lower.contains('lala.mv') ||
            lower.contains('llm.to'))) {
      return raw;
    }
    return null;
  }

  /// Option A: Show branded Pink Radar Leaflet map while Searching / Rejected,
  /// and switch to Lalamove Official Share Link WebView once a driver is assigned
  /// (On The Way to store / Arrived / Picked Up) and a valid Lalamove share link exists.
  bool get _shouldUseLalamoveShareLink {
    final shareLink = _resolvedLalamoveShareLink;
    return shareLink != null &&
        shareLink != _failedShareLinkUrl &&
        (_lifecycleState == LalamoveLifecycleState.accepted ||
            _lifecycleState == LalamoveLifecycleState.arrived ||
            _lifecycleState == LalamoveLifecycleState.pickedUp);
  }

  bool get _isSandbox =>
      widget.isSandbox ??
      (((_currentOrder.deliveryTrackingUrl ?? widget.order.deliveryTrackingUrl)?.toLowerCase().contains('sandbox') ?? false) ||
          ((_currentOrder.lalamoveOrderId ?? widget.order.lalamoveOrderId)?.startsWith('LLM_') ?? false) ||
          !EnvConfig.isProduction);

  LalamoveLifecycleState _lifecycleState = LalamoveLifecycleState.searching;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  // Real-time searching elapsed timer & polling timer
  Timer? _searchTimer;
  Timer? _pollTimer;
  Timer? _arrivedWaitTimer;
  int _searchSeconds = 0;
  int _arrivedWaitSeconds = 0;
  bool _isRefreshing = false;
  bool _isPollingHttp = false;
  int _stateRevision = 0;
  bool _userCancelledSearch = false;
  String? _cancelledLalamoveOrderId;
  DateTime? _lastReassignToastAt;
  bool _isAddingTip = false;
  int _addedTipTotal = 0;
  static const int _boostRevealSeconds = 120;
  final bool _showBoostDriverMatchingCard = false;

  // Dynamic Lalamove Waiting Policy & Shop Penalty State (from Admin Panel)
  int _riderWaitWarnMinutes = 7;
  int _riderWaitFineMinutes = 10;
  int _riderWaitFineThb = 40;
  int _maxUnpaidPenaltyStrikes = 3;
  int _unpaidStrikesCount = 0;
  int _unpaidFineTotalThb = 0;
  bool _isLalamoveDispatchLocked = false;
  bool _hasShownWaitWarnModalForOrder = false;
  bool _isWaitWarningModalOpen = false;
  bool _isWaitPenaltyModalOpen = false;

  // Food Handover Verification Checklist state
  bool _handoverItemsChecked = false;
  bool _handoverOrderNoChecked = false;

  // Real-time Driver Information
  String? _driverName;
  String? _driverPhone;
  String? _driverPlate;
  String? _driverAvatar;
  String _deliveryBikeDataUri = '';

  // Real Shop Info
  String _shopName = 'Your Shop';
  String? _shopLogo;

  // Real Coordinates
  double _shopLat = 13.7563;
  double _shopLng = 100.5018;
  double _custLat = 13.7763;
  double _custLng = 100.5218;
  double? _driverLat;
  double? _driverLng;

  @override
  void initState() {
    super.initState();
    _currentOrder = widget.order;
    LiveDeliveryTrackingScreen.activeOrderIdNotifier.value =
        _currentOrder.id.toString();
    final isSearching = _currentOrder.lalamoveStatus?.toUpperCase() == 'ASSIGNING_DRIVER';
    _driverName = isSearching ? null : _currentOrder.riderName;
    _driverPhone = isSearching ? null : _currentOrder.riderPhone;
    _driverPlate = isSearching ? null : _currentOrder.vehicleNo;
    _driverLat = _currentOrder.driverLat;
    _driverLng = _currentOrder.driverLon;
    _driverAvatar = _resolveDriverAvatar();
    _resolveShopInfo();
    _resolveCoordinates();
    _resolveInitialState();
    if (_lifecycleState == LalamoveLifecycleState.searching) {
      final elapsed = DateTime.now().difference(_currentOrder.updatedAt).inSeconds;
      if (elapsed > 0 && elapsed < 3600) {
        _searchSeconds = elapsed;
      }
    }

    _initRealMapWebView();
    _subscribeToOrderUpdates();
    _startSearchTimerIfNeeded();
    _startPolling();
    _ensureDispatchedAndPoll();
    _loadLiveDeliveryPolicy();
  }

  Future<void> _loadLiveDeliveryPolicy() async {
    try {
      final res = await ApiClient().dio.get('/api/shop/orders/delivery-policy');
      final data = res.data is Map
          ? (res.data['data'] is Map ? res.data['data'] : res.data)
          : null;
      if (data is Map && mounted) {
        setState(() {
          _unpaidStrikesCount =
              int.tryParse(data['unpaidStrikesCount']?.toString() ?? '0') ?? 0;
          _unpaidFineTotalThb =
              int.tryParse(data['unpaidFineTotalThb']?.toString() ?? '0') ?? 0;
          _isLalamoveDispatchLocked = data['isLalamoveDispatchLocked'] == true;
          if (data['policy'] is Map) {
            final p = data['policy'] as Map;
            _riderWaitWarnMinutes =
                int.tryParse(p['riderWaitWarnMinutes']?.toString() ?? '7') ?? 7;
            _riderWaitFineMinutes =
                int.tryParse(p['riderWaitFineMinutes']?.toString() ?? '10') ?? 10;
            _riderWaitFineThb =
                int.tryParse(p['riderWaitFineThb']?.toString() ?? '40') ?? 40;
            _maxUnpaidPenaltyStrikes =
                int.tryParse(p['maxUnpaidPenaltyStrikes']?.toString() ?? '3') ?? 3;
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _ensureDispatchedAndPoll() async {
    if (_userCancelledSearch) return;
    final hasLalamoveId = _currentOrder.lalamoveOrderId != null &&
        _currentOrder.lalamoveOrderId!.trim().isNotEmpty;
    final hasLalamoveStatus = _currentOrder.lalamoveStatus != null &&
        _currentOrder.lalamoveStatus!.trim().isNotEmpty;

    if (_lifecycleState == LalamoveLifecycleState.searching &&
        _currentOrder.isDeliveryFulfillment &&
        !hasLalamoveId &&
        !hasLalamoveStatus) {
      try {
        await OrderService().dispatchWithProvider(
          _currentOrder.id.toString(),
          provider: 'LALAMOVE',
        );
        // If user clicked Stop Search while this initial dispatch was in flight,
        // immediately cancel that dispatch too and never revert UI back to searching.
        if (_userCancelledSearch) {
          try {
            await OrderService().cancelDelivery(_currentOrder.id.toString());
          } catch (_) {}
          return;
        }
      } catch (_) {}
    }

    if (mounted && !_userCancelledSearch) {
      await _pollOrderDetails(silent: true);
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    // Lightweight DB-only safety sync every 15s (WebSocket + Lalamove Webhooks drive live updates;
    // backend does NOT poll Lalamove REST API on order detail fetches).
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) _pollOrderDetails(silent: true);
    });
  }

  Future<void> _pollOrderDetails({bool silent = true}) async {
    if (_isRefreshing || _isPollingHttp) return;
    _isPollingHttp = true;
    final pollStartRevision = _stateRevision;
    if (!silent && mounted) setState(() => _isRefreshing = true);
    try {
      final updated = await OrderService().getOrderDetail(_currentOrder.id.toString());
      if (updated != null && mounted) {
        // ANTI-FLICKER: If a newer WebSocket event arrived while this HTTP poll was in flight,
        // discard the stale HTTP snapshot so it never flashes an older state or fires wrong toasts!
        if (silent && _stateRevision != pollStartRevision) {
          return;
        }
        final prevState = _lifecycleState;
        final prevHadRealDriver = _driverName != null &&
            _driverName!.trim().isNotEmpty &&
            _driverName != 'Assigning Rider...';
        bool driverReassignedToSearching = false;
        setState(() {
          final incomingUpperLlm = updated.lalamoveStatus?.toUpperCase();
          final incomingUpperStatus = updated.status.toUpperCase();
          // Guard against stale HTTP response regressing terminal delivered, pickedUp,
          // or user-cancelled search state back into searching radar UI.
          final incomingOrderLlmId = updated.lalamoveOrderId?.trim();
          final isStaleCancelledSearchPoll = _userCancelledSearch &&
              _lifecycleState == LalamoveLifecycleState.rejected &&
              (incomingUpperLlm == null ||
                  incomingUpperLlm.isEmpty ||
                  incomingUpperLlm == 'ASSIGNING_DRIVER') &&
              (incomingOrderLlmId == null ||
                  incomingOrderLlmId.isEmpty ||
                  _cancelledLalamoveOrderId == null ||
                  incomingOrderLlmId == _cancelledLalamoveOrderId);
          final isStaleHttpRegression =
              isStaleCancelledSearchPoll ||
              (_lifecycleState == LalamoveLifecycleState.delivered &&
                  incomingUpperStatus != 'DELIVERED' &&
                  incomingUpperLlm != 'COMPLETED') ||
              (_lifecycleState == LalamoveLifecycleState.pickedUp &&
                  incomingUpperStatus != 'DELIVERED' &&
                  incomingUpperLlm != 'COMPLETED' &&
                  incomingUpperLlm != 'PICKED_UP' &&
                  incomingUpperStatus != 'ON_THE_WAY' &&
                  incomingUpperLlm != 'REJECTED' &&
                  incomingUpperLlm != 'CANCELLED' &&
                  incomingUpperLlm != 'CANCELED');
          if (isStaleHttpRegression) {
            return;
          }

          _currentOrder = updated;
          final upperLlm = incomingUpperLlm;
          final isSearching = upperLlm == 'ASSIGNING_DRIVER' ||
              upperLlm == 'REJECTED' ||
              upperLlm == 'CANCELLED' ||
              upperLlm == 'CANCELED' ||
              upperLlm == 'EXPIRED';
          if (isSearching) {
            _driverName = null;
            _driverPhone = null;
            _driverPlate = null;
            _driverLat = null;
            _driverLng = null;
          } else {
            if (updated.riderName != null &&
                updated.riderName!.trim().isNotEmpty &&
                updated.riderName != 'Assigning Rider...') {
              _driverName = updated.riderName!.trim();
            }
            if (updated.riderPhone != null && updated.riderPhone!.trim().isNotEmpty) {
              _driverPhone = updated.riderPhone!.trim();
            }
            if (updated.vehicleNo != null && updated.vehicleNo!.trim().isNotEmpty) {
              _driverPlate = updated.vehicleNo!.trim();
            }
            if (updated.driverLat != null && updated.driverLon != null) {
              _driverLat = updated.driverLat;
              _driverLng = updated.driverLon;
            }
          }

          _driverAvatar = _resolveDriverAvatar();
          _updateLifecycleFromOrder(updated);

          if ((prevState == LalamoveLifecycleState.accepted ||
                  prevState == LalamoveLifecycleState.arrived) &&
              prevHadRealDriver &&
              _lifecycleState == LalamoveLifecycleState.searching) {
            driverReassignedToSearching = true;
            _searchSeconds = 0;
            _addedTipTotal = 0;
            _arrivedWaitSeconds = 0;
          }
        });
        _startSearchTimerIfNeeded();
        _syncMapStateToWebView();
        _syncRiderAvatarToWebView();
        _syncCustomerInfoToWebView();
        if (driverReassignedToSearching && mounted) {
          _showReassignSearchingToastOnce();
        } else if (!silent && mounted) {
          AppDialog.showToast(context, 'Delivery status refreshed', isError: false);
        }
      }
    } catch (_) {
    } finally {
      _isPollingHttp = false;
      if (!silent && mounted) setState(() => _isRefreshing = false);
    }
  }

  void _showReassignSearchingToastOnce() {
    final now = DateTime.now();
    if (_lastReassignToastAt != null &&
        now.difference(_lastReassignToastAt!) < const Duration(seconds: 12)) {
      return;
    }
    _lastReassignToastAt = now;
    AppDialog.showToast(
      context,
      _safeTranslate(
        'previous_driver_cancelled_retrying',
        'Previous driver cancelled — finding a new driver...',
      ),
      isError: false,
    );
  }

  void _resolveShopInfo() {
    if (_currentOrder.shopName.trim().isNotEmpty) {
      _shopName = _currentOrder.shopName.trim();
    }
    if (_currentOrder.shopLogo != null && _currentOrder.shopLogo!.trim().isNotEmpty) {
      _shopLogo = _currentOrder.shopLogo!.trim();
    }
    _fetchShopProfile();
  }

  Future<void> _fetchShopProfile() async {
    try {
      final profile = await ProfileService().getShopProfile();
      if (profile != null && mounted) {
        setState(() {
          if (profile.displayName.trim().isNotEmpty) {
            _shopName = profile.displayName.trim();
          }
          final resolvedLogo = FileUrlUtil.resolve(profile.logoUrl);
          if (resolvedLogo != null && resolvedLogo.trim().isNotEmpty) {
            _shopLogo = resolvedLogo.trim();
          }
          if (widget.shopLatitude == null && profile.latitude != null) {
            _shopLat = profile.latitude!;
          }
          if (widget.shopLongitude == null && profile.longitude != null) {
            _shopLng = profile.longitude!;
          }
        });
        _syncShopInfoToWebView();
      }
    } catch (_) {}
  }

  void _syncShopInfoToWebView() {
    if (_webViewController == null || _usingLalamoveShareLink) return;
    final safeName = _escapeJs(_shopName);
    final safeLogo = _escapeJs(_shopLogo ?? '');
    _webViewController?.runJavaScript(
      "if (window.updateStoreInfo) { window.updateStoreInfo('$safeName', '$safeLogo'); } if (window.updateShopCoordinates) { window.updateShopCoordinates($_shopLat, $_shopLng); }",
    );
  }

  String? _resolveDriverAvatar() {
    // 1. Direct rider avatar from the order (real Lalamove photo when provided, or shop driver photo)
    if (_currentOrder.riderAvatar != null && _currentOrder.riderAvatar!.trim().isNotEmpty) {
      return _currentOrder.riderAvatar!.trim();
    }

    final isLalamove = _currentOrder.isLalamoveDelivery ||
        (_currentOrder.lalamoveStatus != null && _currentOrder.lalamoveStatus!.trim().isNotEmpty);
    if (isLalamove) {
      return null;
    }

    // 2. Assigned driver from shop delivery drivers
    if (_currentOrder.driverId != null && _currentOrder.shopDeliveryDrivers.isNotEmpty) {
      for (final d in _currentOrder.shopDeliveryDrivers) {
        if (d.id == _currentOrder.driverId && d.profileUrl != null && d.profileUrl!.trim().isNotEmpty) {
          return d.profileUrl!.trim();
        }
      }
    }

    return null;
  }

  void _syncRiderAvatarToWebView() {
    if (_webViewController == null || _usingLalamoveShareLink) return;
    final safeAvatar = _escapeJs(_driverAvatar ?? '');
    _webViewController?.runJavaScript(
      "if (window.updateRiderAvatar) { window.updateRiderAvatar('$safeAvatar'); }",
    );
  }

  void _syncCustomerInfoToWebView() {
    if (_webViewController == null || _usingLalamoveShareLink) return;
    final safeName = _escapeJs(_currentOrder.customerName.isNotEmpty ? _currentOrder.customerName : 'Customer');
    final safeAvatar = _escapeJs(_currentOrder.customerAvatar ?? '');
    _webViewController?.runJavaScript(
      "if (window.updateCustomerInfo) { window.updateCustomerInfo('$safeName', '$safeAvatar'); }",
    );
  }

  String _escapeJs(String text) {
    return text
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll('"', r'\"')
        .replaceAll('\n', r' ')
        .replaceAll('\r', '');
  }

  void _resolveCoordinates() {
    final sLat = widget.shopLatitude;
    final sLng = widget.shopLongitude;
    if (sLat != null && sLng != null && sLat >= 12.0 && sLat <= 16.0 && sLng >= 99.0 && sLng <= 102.0) {
      _shopLat = sLat;
      _shopLng = sLng;
    } else {
      _shopLat = 13.7563;
      _shopLng = 100.5018;
    }

    final cLat = _currentOrder.lat ?? _currentOrder.deliveryAddress?.latitude;
    final cLng = _currentOrder.lon ?? _currentOrder.deliveryAddress?.longitude;
    if (cLat != null && cLng != null && cLat >= 12.0 && cLat <= 16.0 && cLng >= 99.0 && cLng <= 102.0) {
      _custLat = cLat;
      _custLng = cLng;
    } else {
      _custLat = _shopLat + 0.022;
      _custLng = _shopLng + 0.018;
    }
  }

  void _resolveInitialState() {
    final status = _currentOrder.status.toUpperCase();
    final llmStatus = _currentOrder.lalamoveStatus?.toUpperCase();
    final effectiveDriver = _driverName ?? _currentOrder.riderName;
    final isDriverAssigned = effectiveDriver != null &&
        effectiveDriver.trim().isNotEmpty &&
        effectiveDriver != 'Assigning Rider...';

    if (status == 'DELIVERED' || llmStatus == 'COMPLETED') {
      _lifecycleState = LalamoveLifecycleState.delivered;
    } else if (status == 'PICKED_UP' ||
        llmStatus == 'PICKED_UP' ||
        (status == 'ON_THE_WAY' && llmStatus != 'ASSIGNING_DRIVER' && llmStatus != 'REJECTED')) {
      _lifecycleState = LalamoveLifecycleState.pickedUp;
    } else if (llmStatus == 'ARRIVED_AT_STORE') {
      _lifecycleState = LalamoveLifecycleState.arrived;
    } else if (llmStatus == 'REJECTED' ||
        llmStatus == 'CANCELLED' ||
        llmStatus == 'CANCELED' ||
        llmStatus == 'EXPIRED') {
      _lifecycleState = LalamoveLifecycleState.rejected;
    } else if (llmStatus == 'ASSIGNING_DRIVER') {
      _lifecycleState = LalamoveLifecycleState.searching;
    } else if (llmStatus == 'ON_GOING' ||
        llmStatus == 'ASSIGNED' ||
        llmStatus == 'ACCEPTED' ||
        (isDriverAssigned && llmStatus != 'ASSIGNING_DRIVER')) {
      _lifecycleState = LalamoveLifecycleState.accepted;
    } else {
      _lifecycleState = LalamoveLifecycleState.searching;
    }
  }

  void _updateLifecycleFromOrder(OrderModel order) {
    final llmStatus = order.lalamoveStatus?.toUpperCase();
    final effectiveDriver = _driverName ?? order.riderName;
    final isDriverAssigned = effectiveDriver != null &&
        effectiveDriver.trim().isNotEmpty &&
        effectiveDriver != 'Assigning Rider...';
    final status = order.status.toUpperCase();

    // Never regress once delivered
    if (_lifecycleState == LalamoveLifecycleState.delivered) {
      return;
    }

    if (status == 'DELIVERED' || llmStatus == 'COMPLETED') {
      _lifecycleState = LalamoveLifecycleState.delivered;
    } else if (llmStatus == 'PICKED_UP' ||
        status == 'PICKED_UP' ||
        (status == 'ON_THE_WAY' && llmStatus != 'ASSIGNING_DRIVER' && llmStatus != 'REJECTED')) {
      _lifecycleState = LalamoveLifecycleState.pickedUp;
    } else if (llmStatus == 'REJECTED' ||
        llmStatus == 'CANCELLED' ||
        llmStatus == 'CANCELED' ||
        llmStatus == 'EXPIRED') {
      _lifecycleState = LalamoveLifecycleState.rejected;
    } else if (_lifecycleState == LalamoveLifecycleState.pickedUp) {
      // Once food is picked up, never regress backward to arrived / accepted / searching
      return;
    } else if (llmStatus == 'ARRIVED_AT_STORE') {
      _lifecycleState = LalamoveLifecycleState.arrived;
    } else if (llmStatus == 'ASSIGNING_DRIVER') {
      _lifecycleState = LalamoveLifecycleState.searching;
    } else if (llmStatus == 'ON_GOING' ||
        llmStatus == 'ASSIGNED' ||
        llmStatus == 'ACCEPTED' ||
        (isDriverAssigned && llmStatus != 'ASSIGNING_DRIVER')) {
      _lifecycleState = LalamoveLifecycleState.accepted;
    } else if (llmStatus == null &&
        (_lifecycleState == LalamoveLifecycleState.accepted ||
            _lifecycleState == LalamoveLifecycleState.arrived ||
            _lifecycleState == LalamoveLifecycleState.pickedUp ||
            _lifecycleState == LalamoveLifecycleState.rejected)) {
      // Retain active delivery or user-cancelled state; do not revert to searching
    } else {
      _lifecycleState = LalamoveLifecycleState.searching;
    }
  }

  void _startSearchTimerIfNeeded() {
    if (_lifecycleState == LalamoveLifecycleState.searching) {
      _searchTimer?.cancel();
      _searchTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() => _searchSeconds++);
      });
    } else {
      _searchTimer?.cancel();
    }
    _startArrivedWaitTimerIfNeeded();
  }

  void _startArrivedWaitTimerIfNeeded() {
    if (_lifecycleState == LalamoveLifecycleState.arrived) {
      if (_arrivedWaitTimer != null && _arrivedWaitTimer!.isActive) return;
      _arrivedWaitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() => _arrivedWaitSeconds++);
        final warnThresholdSec = _riderWaitWarnMinutes * 60;
        if (_arrivedWaitSeconds >= warnThresholdSec &&
            !_hasShownWaitWarnModalForOrder) {
          _hasShownWaitWarnModalForOrder = true;
          HapticFeedback.heavyImpact();
          _showRiderWaitingWarningModal();
        }
      });
    } else {
      _arrivedWaitTimer?.cancel();
      _arrivedWaitTimer = null;
      if (_lifecycleState == LalamoveLifecycleState.pickedUp ||
          _lifecycleState == LalamoveLifecycleState.delivered) {
        _arrivedWaitSeconds = 0;
      }
    }
  }

  void _prewarmShareLinkIfReady() {
    final shareLink = _resolvedLalamoveShareLink;
    if (shareLink != null && shareLink != _failedShareLinkUrl) {
      LalamoveWebViewCache.instance.prewarm(
        orderId: _currentOrder.id.toString(),
        trackingUrl: shareLink,
      );
    }
  }

  WebViewController _buildConfiguredLeafletController() {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE5E3DF))
      ..setOnConsoleMessage((message) {
        debugPrint('[TrackingWebView] ${message.level.name}: ${message.message}');
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {},
          onProgress: (progress) {
            if (progress >= 80 && _isWebViewLoading && mounted) {
              setState(() => _isWebViewLoading = false);
            }
          },
          onPageFinished: (_) {
            if (mounted && _isWebViewLoading) {
              setState(() => _isWebViewLoading = false);
            }
            if (_usingLalamoveShareLink) return;
            _syncMapStateToWebView();
            _syncShopInfoToWebView();
            _syncRiderAvatarToWebView();
            _syncCustomerInfoToWebView();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true) return;
            if (mounted) {
              setState(() => _isWebViewLoading = false);
            }
          },
          onNavigationRequest: (request) {
            final targetUri = Uri.tryParse(request.url);
            if (targetUri == null) return NavigationDecision.prevent;
            if (targetUri.scheme == 'http' ||
                targetUri.scheme == 'https' ||
                targetUri.scheme == 'about' ||
                targetUri.scheme == 'data') {
              return NavigationDecision.navigate;
            }
            if (targetUri.scheme == 'tel') {
              launchUrl(targetUri, mode: LaunchMode.externalApplication)
                  .catchError((_) => false);
            }
            return NavigationDecision.prevent;
          },
        ),
      );
  }

  LalamoveWebViewLease _acquireShareLinkLease(String shareLink) {
    final orderKey = _currentOrder.id.toString();
    return LalamoveWebViewCache.instance.acquire(
      orderId: orderKey,
      trackingUrl: shareLink,
      onPageStarted: () {
        if (mounted && _usingLalamoveShareLink) {
          setState(() => _isWebViewLoading = true);
        }
      },
      onProgress: (progress) {
        if (progress >= 80 && _isWebViewLoading && mounted) {
          setState(() => _isWebViewLoading = false);
        }
      },
      onPageFinished: () {
        if (mounted && _isWebViewLoading) {
          setState(() => _isWebViewLoading = false);
        }
      },
      onMainFrameError: () {
        if (!mounted || !_usingLalamoveShareLink) return;
        _failedShareLinkUrl = _loadedShareLinkUrl;
        _usingLalamoveShareLink = false;
        _loadedShareLinkUrl = null;
        final leaflet = _buildConfiguredLeafletController()
          ..loadHtmlString(_buildLeafletHtml());
        setState(() {
          _webViewController = leaflet;
          _isWebViewLoading = false;
        });
      },
    );
  }

  void _syncShareLinkMode() {
    _prewarmShareLinkIfReady();
    if (_webViewController == null) return;
    if (_shouldUseLalamoveShareLink) {
      final shareLink = _resolvedLalamoveShareLink!;
      if (_usingLalamoveShareLink && _loadedShareLinkUrl == shareLink) return;
      final lease = _acquireShareLinkLease(shareLink);
      _usingLalamoveShareLink = true;
      _loadedShareLinkUrl = shareLink;
      if (mounted) {
        setState(() {
          _webViewController = lease.controller;
          _isWebViewLoading = !lease.isReady;
        });
      }
    } else if (_usingLalamoveShareLink) {
      // Transitioned back to Searching (e.g. driver cancelled / reassigned) or Rejected:
      // evict cached share view if rejected/cancelled, otherwise keep or restore Leaflet radar.
      if (_lifecycleState == LalamoveLifecycleState.delivered ||
          _lifecycleState == LalamoveLifecycleState.rejected) {
        LalamoveWebViewCache.instance.evict(_currentOrder.id.toString());
      } else {
        LalamoveWebViewCache.instance.detach(_currentOrder.id.toString());
      }
      _usingLalamoveShareLink = false;
      _loadedShareLinkUrl = null;
      final leaflet = _buildConfiguredLeafletController()
        ..loadHtmlString(_buildLeafletHtml());
      if (mounted) {
        setState(() {
          _webViewController = leaflet;
          _isWebViewLoading = true;
        });
      }
    }
  }

  Future<void> _initRealMapWebView() async {
    LalamoveWebViewCache.instance.warmNetworkOnce();
    _prewarmShareLinkIfReady();
    _deliveryBikeDataUri =
        await LalamoveWebViewCache.instance.getDeliveryBikeDataUri();
    if (!mounted) return;

    if (_shouldUseLalamoveShareLink) {
      final shareLink = _resolvedLalamoveShareLink!;
      final lease = _acquireShareLinkLease(shareLink);
      _usingLalamoveShareLink = true;
      _loadedShareLinkUrl = shareLink;
      if (mounted) {
        setState(() {
          _webViewController = lease.controller;
          _isWebViewLoading = !lease.isReady;
        });
      }
      return;
    }

    _usingLalamoveShareLink = false;
    _loadedShareLinkUrl = null;
    final controller = _buildConfiguredLeafletController();
    final html = _buildLeafletHtml();
    controller.loadHtmlString(html);
    if (mounted) {
      setState(() => _webViewController = controller);
    }
  }

  void _syncMapStateToWebView() {
    _syncShareLinkMode();
    if (_webViewController == null || _usingLalamoveShareLink) return;
    double rLat;
    double rLng;
    final hasRealGps =
        _driverLat != null &&
        _driverLng != null &&
        _driverLat! >= 5.5 &&
        _driverLat! <= 20.5 &&
        _driverLng! >= 97.0 &&
        _driverLng! <= 106.5;

    if (hasRealGps) {
      rLat = _driverLat!;
      rLng = _driverLng!;
    } else {
      switch (_lifecycleState) {
        case LalamoveLifecycleState.searching:
        case LalamoveLifecycleState.rejected:
          rLat = _shopLat;
          rLng = _shopLng;
          break;
        case LalamoveLifecycleState.accepted:
          rLat = _shopLat - 0.007;
          rLng = _shopLng - 0.005;
          break;
        case LalamoveLifecycleState.arrived:
          rLat = _shopLat;
          rLng = _shopLng;
          break;
        case LalamoveLifecycleState.pickedUp:
          rLat = (_shopLat + _custLat) / 2;
          rLng = (_shopLng + _custLng) / 2;
          break;
        case LalamoveLifecycleState.delivered:
          rLat = _custLat;
          rLng = _custLng;
          break;
      }
    }

    final isSandboxDemo = _isSandbox;
    final script = "if (window.updateDeliveryState) { window.updateDeliveryState('${_lifecycleState.name}', $rLat, $rLng, $hasRealGps, $isSandboxDemo); }";
    _webViewController?.runJavaScript(script);
  }

  String _buildLeafletHtml() {
    final safeShopName = _escapeJs(_shopName);
    final safeShopLogo = _escapeJs(_shopLogo ?? '');
    final safeDriverAvatar = _escapeJs(_driverAvatar ?? '');
    final safeDeliveryBikeUri = _escapeJs(_deliveryBikeDataUri);
    final safeCustName = _escapeJs(_currentOrder.customerName.isNotEmpty ? _currentOrder.customerName : 'Customer');
    final safeCustAvatar = _escapeJs(_currentOrder.customerAvatar ?? '');
    final initHasRealGps =
        _driverLat != null &&
        _driverLng != null &&
        _driverLat! >= 5.5 &&
        _driverLat! <= 20.5 &&
        _driverLng! >= 97.0 &&
        _driverLng! <= 106.5;
    final initRiderLat = initHasRealGps ? _driverLat! : (_shopLat - 0.007);
    final initRiderLng = initHasRealGps ? _driverLng! : (_shopLng - 0.005);
    final initIsSandbox = _isSandbox;
    final initialLifecycle = _lifecycleState.name;

    return '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<style>
  html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #E5E3DF; overflow: hidden; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }

  /* Modern Multi-ring Concentric Radar Pulse for Courier Searching */
  .radar-container {
    position: relative;
    width: 240px;
    height: 240px;
    pointer-events: none;
  }
  .pulse-radar-1, .pulse-radar-2, .pulse-radar-3 {
    position: absolute;
    top: 50%; left: 50%;
    transform: translate(-50%, -50%);
    border-radius: 50%;
    background: rgba(237, 57, 115, 0.12);
    border: 2px solid rgba(237, 57, 115, 0.55);
    box-sizing: border-box;
    pointer-events: none;
  }
  .pulse-radar-1 {
    width: 70px; height: 70px;
    animation: radarPulse 2.4s ease-out infinite;
  }
  .pulse-radar-2 {
    width: 140px; height: 140px;
    animation: radarPulse 2.4s ease-out infinite 0.8s;
  }
  .pulse-radar-3 {
    width: 210px; height: 210px;
    animation: radarPulse 2.4s ease-out infinite 1.6s;
  }
  @keyframes radarPulse {
    0% { transform: translate(-50%, -50%) scale(0.2); opacity: 1; }
    75% { opacity: 0.6; }
    100% { transform: translate(-50%, -50%) scale(1.4); opacity: 0; }
  }

  .pin-badge {
    padding: 4px 10px; border-radius: 20px; font-size: 11px; font-weight: 700;
    white-space: nowrap; box-shadow: 0 4px 12px rgba(0,0,0,0.18);
    display: inline-flex; align-items: center; gap: 4px; border: 2px solid white;
  }
  .store-pin-wrapper {
    position: relative;
    width: 200px;
    height: 52px;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: flex-end;
    margin: 0;
    padding: 0;
    box-sizing: border-box;
    pointer-events: none;
  }
  .store-pin-card {
    background: #FFFFFF;
    color: #0F172A;
    padding: 3px 9px 3px 5px;
    border-radius: 20px;
    font-size: 11.5px;
    font-weight: 700;
    white-space: nowrap;
    box-shadow: 0 4px 14px rgba(237, 57, 115, 0.22), 0 2px 6px rgba(0,0,0,0.15);
    display: inline-flex;
    align-items: center;
    gap: 6px;
    border: 2px solid #ED3973;
    max-width: 190px;
    margin-bottom: 2px;
    pointer-events: auto;
  }
  .store-pin-logo {
    width: 22px;
    height: 22px;
    border-radius: 50%;
    object-fit: cover;
    border: 1px solid #E2E8F0;
    flex-shrink: 0;
    display: block;
    background: #F8FAFC;
  }
  .store-pin-fallback {
    width: 22px;
    height: 22px;
    border-radius: 50%;
    background: #ED3973;
    color: white;
    font-size: 11px;
    display: flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
  }
  .store-pin-name {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    max-width: 150px;
    color: #0F172A;
  }
  .store-dot {
    width: 12px;
    height: 12px;
    background: #ED3973;
    border: 2px solid white;
    border-radius: 50%;
    margin: 0 auto;
    box-shadow: 0 2px 6px rgba(0,0,0,0.3);
    flex-shrink: 0;
  }

  /* Customer Dropoff Pin with Real Circular Avatar & Dropoff Badge */
  .cust-pin-wrapper {
    position: relative;
    width: 160px;
    height: 88px;
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: flex-end;
    margin: 0;
    padding: 0;
    box-sizing: border-box;
    pointer-events: none;
  }
  .cust-pin-badge {
    background: #FFFFFF;
    color: #0F172A;
    padding: 3px 8px;
    border-radius: 12px;
    font-size: 11px;
    font-weight: 700;
    white-space: nowrap;
    box-shadow: 0 3px 10px rgba(16, 185, 129, 0.25), 0 1px 4px rgba(0,0,0,0.12);
    display: inline-flex;
    align-items: center;
    gap: 4px;
    border: 1.5px solid #10B981;
    margin-bottom: 3px;
    max-width: 150px;
    position: relative;
    z-index: 3;
    flex-shrink: 0;
    pointer-events: auto;
  }
  .cust-pin-badge span {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .cust-pulse-halo {
    position: absolute;
    width: 52px;
    height: 52px;
    top: 50%;
    left: 50%;
    transform: translate(-50%, -50%);
    border-radius: 50%;
    background: rgba(16, 185, 129, 0.28);
    animation: custPulse 2s ease-out infinite;
    pointer-events: none;
  }
  @keyframes custPulse {
    0% { transform: translate(-50%, -50%) scale(0.7); opacity: 0.9; }
    100% { transform: translate(-50%, -50%) scale(1.4); opacity: 0; }
  }
  .cust-marker-circle {
    width: 44px;
    height: 44px;
    border-radius: 50%;
    background: #10B981;
    box-shadow: 0 4px 14px rgba(16, 185, 129, 0.45), 0 2px 6px rgba(0,0,0,0.15);
    border: 3px solid #FFFFFF;
    display: flex;
    align-items: center;
    justify-content: center;
    position: relative;
    z-index: 2;
    overflow: hidden;
    box-sizing: border-box;
    flex-shrink: 0;
  }
  .cust-avatar-img {
    width: 100%;
    height: 100%;
    border-radius: 50%;
    object-fit: cover;
    display: block;
  }
  .cust-fallback-icon {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 100%;
    height: 100%;
    background: linear-gradient(135deg, #10B981 0%, #059669 100%);
    color: white;
    font-size: 20px;
    line-height: 1;
  }
  .cust-dot {
    width: 12px;
    height: 12px;
    background: #10B981;
    border: 2px solid white;
    border-radius: 50%;
    margin-top: 2px;
    box-shadow: 0 2px 5px rgba(0,0,0,0.35);
    position: relative;
    z-index: 2;
    flex-shrink: 0;
  }

  /* Animated Top-Down Delivery Bike Marker with Pulsing Beacon & 360° Road Rotation */
  .rider-pin-wrapper {
    position: relative;
    width: 56px;
    height: 56px;
    display: flex;
    align-items: center;
    justify-content: center;
  }
  .rider-pulse-halo {
    position: absolute;
    width: 44px;
    height: 44px;
    border-radius: 50%;
    background: rgba(237, 57, 115, 0.22);
    animation: riderPulse 1.8s ease-out infinite;
  }
  @keyframes riderPulse {
    0% { transform: scale(0.55); opacity: 0.9; }
    100% { transform: scale(1.38); opacity: 0; }
  }
  .rider-bike-img {
    width: 48px;
    height: 48px;
    object-fit: contain;
    position: relative;
    z-index: 2;
    display: block;
    transform-origin: center center;
    filter: drop-shadow(0 4px 6px rgba(15, 23, 42, 0.28));
    transition: transform 0.28s ease-out;
    user-select: none;
    pointer-events: none;
  }
  .rider-marker-circle {
    width: 44px;
    height: 44px;
    border-radius: 50%;
    background: linear-gradient(135deg, #ED3973 0%, #EFA240 100%);
    box-shadow: 0 6px 18px rgba(237, 57, 115, 0.45);
    border: 3px solid #FFFFFF;
    display: flex;
    align-items: center;
    justify-content: center;
    position: relative;
    z-index: 2;
    overflow: hidden;
    box-sizing: border-box;
  }
  .rider-avatar-img {
    width: 100%;
    height: 100%;
    border-radius: 50%;
    object-fit: cover;
    display: block;
  }
  .rider-scooter-icon {
    display: flex;
    align-items: center;
    justify-content: center;
    width: 100%;
    height: 100%;
    font-size: 22px;
    line-height: 1;
    transform: translateY(-1px);
    user-select: none;
  }

  /* Primary Gradient Route Styling */
  .route-primary-line {
    stroke: url(#routePrimaryGradient) !important;
  }
  .route-primary-glow {
    stroke: rgba(237, 57, 115, 0.28) !important;
  }
</style>
</head>
<body>
<svg style="position: absolute; width: 0; height: 0; pointer-events: none;" aria-hidden="true">
  <defs>
    <linearGradient id="routePrimaryGradient" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#ED3973" />
      <stop offset="50%" stop-color="#F43F5E" />
      <stop offset="100%" stop-color="#EFA240" />
    </linearGradient>
  </defs>
</svg>
<div id="map"></div>
<script>
  var shop = [$_shopLat, $_shopLng];
  var cust = [$_custLat, $_custLng];
  // Offset latitude southwards so store pin & radar wave sit higher UP on visible map
  var shopCenterOffset = [shop[0] - 0.0095, shop[1]];
  var initialState = '$initialLifecycle';
  var initRiderPos = [$initRiderLat, $initRiderLng];
  var initHasRealGps = $initHasRealGps;
  var initIsSandbox = $initIsSandbox;

  // Initialize map with appropriate view based on initial state
  var map = L.map('map', { zoomControl: false, attributionControl: false });
  if (initialState === 'accepted') {
    map.fitBounds(L.latLngBounds([initRiderPos, shop]), {
      paddingTopLeft: [50, 100],
      paddingBottomRight: [50, 420],
      maxZoom: 16
    });
  } else if (initialState === 'pickedUp') {
    map.fitBounds(L.latLngBounds([shop, cust]), {
      paddingTopLeft: [50, 100],
      paddingBottomRight: [50, 420]
    });
  } else if (initialState === 'delivered') {
    map.setView(cust, 15);
  } else {
    map.setView(shopCenterOffset, 15);
  }

  // Google Maps Official Standard Roadmap Tiles (Method A: 100% Free, Zero Billing, No API Key Required)
  L.tileLayer('https://mt{s}.google.com/vt/lyrs=m&x={x}&y={y}&z={z}', {
    subdomains: ['0', '1', '2', '3'],
    maxZoom: 21,
    attribution: ''
  }).addTo(map);

  // Store Marker with Real Shop Logo & Name
  var currentShopName = '$safeShopName';
  var currentShopLogo = '$safeShopLogo';

  function hideStoreLogo(img) {
    if (img && img.parentNode) {
      img.outerHTML = '<div class="store-pin-fallback">🏬</div>';
    }
  }

  var deliveryBikeIconSrc = '$safeDeliveryBikeUri';
  var currentBikeAngle = 0;

  function hideRiderAvatar(img) {
    if (img && img.parentNode) {
      if (deliveryBikeIconSrc && deliveryBikeIconSrc.length > 20) {
        var wrapper = img.closest ? img.closest('.rider-pin-wrapper') : null;
        if (wrapper) {
          wrapper.innerHTML = '<div class="rider-pulse-halo"></div><img id="rider-bike-img" src="' + deliveryBikeIconSrc + '" class="rider-bike-img" style="transform:rotate(' + currentBikeAngle.toFixed(1) + 'deg)" />';
          return;
        }
      }
      img.outerHTML = '<div class="rider-scooter-icon">🛵</div>';
    }
  }

  function hideCustAvatar(img) {
    if (img && img.parentNode) {
      img.outerHTML = '<div class="cust-fallback-icon">👤</div>';
    }
  }

  function fetchRealDrivingRoute(start, end, cb) {
    if (!start || !end) {
      if (cb) cb(null);
      return;
    }
    var url = 'https://router.project-osrm.org/route/v1/driving/' +
              start[1] + ',' + start[0] + ';' + end[1] + ',' + end[0] +
              '?overview=full&geometries=geojson&continue_straight=true';
    fetch(url)
      .then(function(res) { return res.json(); })
      .then(function(data) {
        if (data && data.routes && data.routes[0] && data.routes[0].geometry) {
          var pts = data.routes[0].geometry.coordinates.map(function(c) {
            return [c[1], c[0]];
          });
          if (pts && pts.length > 1) {
            cb(pts);
            return;
          }
        }
        cb(null);
      })
      .catch(function(e) {
        cb(null);
      });
  }

  function buildStoreMarkerHtml(name, logoUrl) {
    var logoHtml = '';
    if (logoUrl && logoUrl.length > 5) {
      logoHtml = '<img src="' + encodeURI(logoUrl) + '" class="store-pin-logo" onerror="hideStoreLogo(this)" />';
    } else {
      logoHtml = '<div class="store-pin-fallback">🏬</div>';
    }
    return '<div class="store-pin-wrapper">' +
             '<div class="store-pin-card">' +
               logoHtml +
               '<span class="store-pin-name">' + (name || 'Store') + '</span>' +
             '</div>' +
             '<div class="store-dot"></div>' +
           '</div>';
  }

  var storeIcon = L.divIcon({
    className: '',
    html: buildStoreMarkerHtml(currentShopName, currentShopLogo),
    iconSize: [200, 52],
    iconAnchor: [100, 52]
  });
  var storeMarker = L.marker(shop, { icon: storeIcon, zIndexOffset: 500 }).addTo(map);

  window.updateStoreInfo = function(name, logoUrl) {
    currentShopName = name;
    currentShopLogo = logoUrl;
    var updatedIcon = L.divIcon({
      className: '',
      html: buildStoreMarkerHtml(name, logoUrl),
      iconSize: [200, 52],
      iconAnchor: [100, 52]
    });
    storeMarker.setIcon(updatedIcon);
  };

  window.updateShopCoordinates = function(lat, lng) {
    if (lat && lng && (shop[0] !== lat || shop[1] !== lng)) {
      shop = [lat, lng];
      shopCenterOffset = [lat - 0.0095, lng];
      storeMarker.setLatLng(shop);
      radarMarker.setLatLng(shop);
      fetchRealDrivingRoute(shop, cust, function(realPts) {
        if (!realPts || realPts.length < 2) return;
        deliveryRoutePoints = realPts;
        routeGlow.setLatLngs(realPts);
        routeLine.setLatLngs(realPts);
      });
    }
  };

  // Radar Pulsing Marker (Around Store during Searching)
  var radarIcon = L.divIcon({
    className: '',
    html: '<div class="radar-container"><div class="pulse-radar-1"></div><div class="pulse-radar-2"></div><div class="pulse-radar-3"></div></div>',
    iconSize: [240, 240],
    iconAnchor: [120, 120]
  });
  var radarMarker = L.marker(shop, { icon: radarIcon, zIndexOffset: 100 });

  // Customer Marker (Shown during pickedUp and delivered) with Real Circular Avatar & Dropoff Badge
  var currentCustName = '$safeCustName';
  var currentCustAvatar = '$safeCustAvatar';

  function buildCustMarkerHtml(name, avatarUrl) {
    var avatarHtml = '';
    if (avatarUrl && avatarUrl.length > 5) {
      avatarHtml = '<img src="' + encodeURI(avatarUrl) + '" class="cust-avatar-img" onerror="hideCustAvatar(this)" />';
    } else {
      avatarHtml = '<div class="cust-fallback-icon">👤</div>';
    }
    var displayName = (name && name.length > 0) ? name : 'Customer';
    return '<div class="cust-pin-wrapper">' +
             '<div class="cust-pin-badge"><span>📍 ' + displayName + '</span></div>' +
             '<div style="position: relative; width: 44px; height: 44px;">' +
               '<div class="cust-pulse-halo"></div>' +
               '<div class="cust-marker-circle">' + avatarHtml + '</div>' +
             '</div>' +
             '<div class="cust-dot"></div>' +
           '</div>';
  }

  var custIcon = L.divIcon({
    className: '',
    html: buildCustMarkerHtml(currentCustName, currentCustAvatar),
    iconSize: [160, 88],
    iconAnchor: [80, 88]
  });
  var custMarker = L.marker(cust, { icon: custIcon, zIndexOffset: 500 });

  window.updateCustomerInfo = function(name, avatarUrl) {
    currentCustName = name;
    currentCustAvatar = avatarUrl;
    var updatedIcon = L.divIcon({
      className: '',
      html: buildCustMarkerHtml(name, avatarUrl),
      iconSize: [160, 88],
      iconAnchor: [80, 88]
    });
    custMarker.setIcon(updatedIcon);
  };

  function buildRiderMarkerHtml(avatarUrl) {
    if (avatarUrl && avatarUrl.length > 5) {
      return '<div class="rider-pin-wrapper"><div class="rider-pulse-halo"></div><div class="rider-marker-circle"><img src="' + encodeURI(avatarUrl) + '" class="rider-avatar-img" onerror="hideRiderAvatar(this)" /></div></div>';
    }
    if (deliveryBikeIconSrc && deliveryBikeIconSrc.length > 20) {
      return '<div class="rider-pin-wrapper"><div class="rider-pulse-halo"></div><img id="rider-bike-img" src="' + deliveryBikeIconSrc + '" class="rider-bike-img" style="transform:rotate(' + currentBikeAngle.toFixed(1) + 'deg)" /></div>';
    }
    return '<div class="rider-pin-wrapper"><div class="rider-pulse-halo"></div><div class="rider-marker-circle"><div class="rider-scooter-icon">🛵</div></div></div>';
  }

  // Driver Marker with Pulsing Beacon & Top-Down 3D delivery_bike_top.png Icon
  var riderIcon = L.divIcon({
    className: '',
    html: buildRiderMarkerHtml('$safeDriverAvatar'),
    iconSize: [56, 56],
    iconAnchor: [28, 28]
  });
  var riderMarker = L.marker(shop, { icon: riderIcon, zIndexOffset: 1000 });

  window.updateRiderAvatar = function(avatarUrl) {
    var updatedIcon = L.divIcon({
      className: '',
      html: buildRiderMarkerHtml(avatarUrl),
      iconSize: [56, 56],
      iconAnchor: [28, 28]
    });
    riderMarker.setIcon(updatedIcon);
  };

  // Route: Store -> Customer (for pickedUp / delivery phase)
  var mid1 = [shop[0] * 0.7 + cust[0] * 0.3, shop[1] * 0.6 + cust[1] * 0.4 + 0.004];
  var mid2 = [shop[0] * 0.3 + cust[0] * 0.7, shop[1] * 0.4 + cust[1] * 0.6 - 0.003];
  var deliveryRoutePoints = [shop, mid1, mid2, cust];

  var routeGlow = L.polyline(deliveryRoutePoints, { color: 'rgba(237, 57, 115, 0.28)', weight: 12, lineCap: 'round', lineJoin: 'round', className: 'route-primary-glow' });
  var routeLine = L.polyline(deliveryRoutePoints, { color: '#ED3973', weight: 5, lineCap: 'round', lineJoin: 'round', className: 'route-primary-line' });

  // Distance-weighted interpolation along a polyline so the scooter moves at a
  // constant, smooth speed instead of speeding up on long road segments.
  function getPointAlongPointsByDistance(pts, progress) {
    if (!pts || pts.length === 0) return shop;
    if (pts.length === 1) return pts[0];
    var clamped = Math.max(0, Math.min(1, progress));
    var totalDist = 0;
    var segDists = [];
    for (var i = 0; i < pts.length - 1; i++) {
      var d = getDistanceMeters(pts[i], pts[i + 1]);
      segDists.push(d);
      totalDist += d;
    }
    if (totalDist <= 0.01) return pts[0];
    var targetDist = clamped * totalDist;
    var accum = 0;
    for (var j = 0; j < segDists.length; j++) {
      var segLen = segDists[j];
      if (accum + segLen >= targetDist || j === segDists.length - 1) {
        var frac = segLen > 0 ? Math.max(0, Math.min(1, (targetDist - accum) / segLen)) : 0;
        var lat = pts[j][0] + (pts[j + 1][0] - pts[j][0]) * frac;
        var lng = pts[j][1] + (pts[j + 1][1] - pts[j][1]) * frac;
        return [lat, lng];
      }
      accum += segLen;
    }
    return pts[pts.length - 1];
  }

  function getPointAlongRoute(progress) {
    return getPointAlongPointsByDistance(deliveryRoutePoints, progress);
  }

  // Smooth Slow Demo Movement (STRICTLY Sandbox/Debug mode only — NEVER runs in Production!)
  var simProgress = 0.08;
  var acceptedSimProgress = 0.08;
  var simTimer = null;

  function stopRouteSimulation() {
    if (simTimer) {
      clearInterval(simTimer);
      simTimer = null;
    }
    if (riderAnimId) {
      cancelAnimationFrame(riderAnimId);
      riderAnimId = null;
    }
  }

  function runRouteSimulation() {
    // Hard guard: NEVER run demo simulation in Production or when real driver GPS is present
    if (!window.isSandboxMode || window.hasRealDriverGps) {
      stopRouteSimulation();
      return;
    }
    // Keep existing timer running cleanly (do NOT reset on 4-second poll refreshes!)
    if (simTimer) return;

    simTimer = setInterval(function() {
      if (!window.isSandboxMode || window.hasRealDriverGps) {
        stopRouteSimulation();
        return;
      }
      if (window.currentDeliveryState === 'accepted') {
        if (!currentRiderRoute || currentRiderRoute.length < 2) return;
        acceptedSimProgress += 0.018;
        if (acceptedSimProgress > 0.94) acceptedSimProgress = 0.08;
        var ptStore = getPointAlongPointsByDistance(currentRiderRoute, acceptedSimProgress);
        smoothMoveRider(ptStore[0], ptStore[1], 1150, null, true);
      } else if (window.currentDeliveryState === 'pickedUp') {
        if (!deliveryRoutePoints || deliveryRoutePoints.length < 2) return;
        simProgress += 0.014;
        if (simProgress > 0.95) simProgress = 0.08;
        var ptCust = getPointAlongRoute(simProgress);
        smoothMoveRider(ptCust[0], ptCust[1], 1150, null, true);
      } else {
        stopRouteSimulation();
      }
    }, 1200);
  }

  // Fetch real street road driving route from Store to Customer
  fetchRealDrivingRoute(shop, cust, function(realPts) {
    if (!realPts || realPts.length < 2) return;
    deliveryRoutePoints = realPts;
    if (!window.hasRealDriverGps || window.currentDeliveryState !== 'pickedUp') {
      routeGlow.setLatLngs(realPts);
      routeLine.setLatLngs(realPts);
    }
    if (window.isSandboxMode && !window.hasRealDriverGps && window.currentDeliveryState === 'pickedUp') {
      var startPt = getPointAlongRoute(simProgress);
      smoothMoveRider(startPt[0], startPt[1], 800, null, true);
      runRouteSimulation();
    }
  });

  // Route: Rider -> Store (for accepted / heading to store phase - Primary Gradient!)
  var riderToStoreGlow = L.polyline([], { color: 'rgba(237, 57, 115, 0.28)', weight: 12, lineCap: 'round', lineJoin: 'round', className: 'route-primary-glow' });
  var riderToStoreLine = L.polyline([], { color: '#ED3973', weight: 5, lineCap: 'round', lineJoin: 'round', dashArray: '8, 8', className: 'route-primary-line' });

  // Persistent road route caching to eliminate flickering
  var currentRiderRoute = null;
  var lastRoutedRiderPos = null;
  var isFetchingRiderRoute = false;
  var lastRoutedDeliveryPos = null;
  var isFetchingDeliveryRoute = false;
  window.lastFittedState = initialState;

  function getDistanceMeters(p1, p2) {
    if (!p1 || !p2) return 999999;
    var lat1 = p1[0] * Math.PI / 180;
    var lat2 = p2[0] * Math.PI / 180;
    var dLat = (p2[0] - p1[0]) * Math.PI / 180;
    var dLon = (p2[1] - p1[1]) * Math.PI / 180;
    var a = Math.sin(dLat/2) * Math.sin(dLat/2) +
            Math.cos(lat1) * Math.cos(lat2) *
            Math.sin(dLon/2) * Math.sin(dLon/2);
    var c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1-a));
    return 6371000 * c;
  }

  function removeLayerSafe(l) {
    if (map.hasLayer(l)) map.removeLayer(l);
  }
  function addLayerSafe(l) {
    if (!map.hasLayer(l)) map.addLayer(l);
  }

  // Smooth Interpolation and Bearing Rotation for Rider
  var currentRiderLatLng = null;
  var riderAnimId = null;

  function calculateBearing(lat1, lon1, lat2, lon2) {
    var dLon = (lon2 - lon1) * Math.PI / 180;
    var y = Math.sin(dLon) * Math.cos(lat2 * Math.PI / 180);
    var x = Math.cos(lat1 * Math.PI / 180) * Math.sin(lat2 * Math.PI / 180) -
            Math.sin(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) * Math.cos(dLon);
    var brng = (Math.atan2(y, x) * 180 / Math.PI + 360) % 360;
    return brng;
  }

  function smoothMoveRider(targetLat, targetLng, duration, onComplete, linear) {
    if (!currentRiderLatLng) {
      currentRiderLatLng = [targetLat, targetLng];
      riderMarker.setLatLng(currentRiderLatLng);
      if (onComplete) onComplete();
      return;
    }
    var startLat = currentRiderLatLng[0];
    var startLng = currentRiderLatLng[1];
    var deltaLat = targetLat - startLat;
    var deltaLng = targetLng - startLng;

    if (Math.abs(deltaLat) < 0.000005 && Math.abs(deltaLng) < 0.000005) {
      currentRiderLatLng = [targetLat, targetLng];
      riderMarker.setLatLng(currentRiderLatLng);
      if (onComplete) onComplete();
      return;
    }

    var bearing = calculateBearing(startLat, startLng, targetLat, targetLng);
    var iconEl = document.getElementById('rider-vehicle-icon');
    if (iconEl) {
      iconEl.style.transform = 'rotate(' + (bearing - 45) + 'deg)';
    }
    var bikeEl = document.getElementById('rider-bike-img');
    if (bikeEl) {
      // Shortest-path unwrapped 360° bearing rotation so top-down bike smoothly faces the route
      var diff = ((bearing - currentBikeAngle + 540) % 360) - 180;
      currentBikeAngle += diff;
      bikeEl.style.transform = 'rotate(' + currentBikeAngle.toFixed(1) + 'deg)';
    }

    if (riderAnimId) cancelAnimationFrame(riderAnimId);
    var startTime = null;
    var dur = duration || 1400;

    function step(timestamp) {
      if (!startTime) startTime = timestamp;
      var elapsed = timestamp - startTime;
      var progress = Math.min(elapsed / dur, 1.0);
      var ease = linear
        ? progress
        : (progress < 0.5 ? 4 * progress * progress * progress : 1 - Math.pow(-2 * progress + 2, 3) / 2);
      var curLat = startLat + deltaLat * ease;
      var curLng = startLng + deltaLng * ease;
      currentRiderLatLng = [curLat, curLng];
      riderMarker.setLatLng(currentRiderLatLng);

      if (progress < 1.0) {
        riderAnimId = requestAnimationFrame(step);
      } else {
        if (onComplete) onComplete();
      }
    }
    riderAnimId = requestAnimationFrame(step);
  }

  window.currentDeliveryState = initialState;
  window.lastRiderLat = initRiderPos[0];
  window.lastRiderLng = initRiderPos[1];
  window.hasRealDriverGps = initHasRealGps;
  window.isSandboxMode = initIsSandbox;

  // Immediate Initial Layer Mount based on Resolved State
  if (initialState === 'searching') {
    radarMarker.addTo(map);
  } else if (initialState === 'accepted') {
    riderMarker.setLatLng(initRiderPos).addTo(map);
    currentRiderLatLng = initRiderPos;
    riderToStoreGlow.addTo(map);
    riderToStoreLine.addTo(map);
    isFetchingRiderRoute = true;
    lastRoutedRiderPos = [initRiderPos[0], initRiderPos[1]];
    fetchRealDrivingRoute(initRiderPos, shop, function(realPts) {
      isFetchingRiderRoute = false;
      if (realPts && realPts.length > 1) {
        currentRiderRoute = realPts;
        riderToStoreLine.setLatLngs(realPts);
        riderToStoreGlow.setLatLngs(realPts);
        if (window.isSandboxMode && !window.hasRealDriverGps) {
          acceptedSimProgress = 0.08;
          var startPt = getPointAlongPointsByDistance(currentRiderRoute, acceptedSimProgress);
          currentRiderLatLng = startPt;
          riderMarker.setLatLng(startPt);
          runRouteSimulation();
        }
      }
    });
  } else if (initialState === 'pickedUp') {
    custMarker.addTo(map);
    routeGlow.addTo(map);
    routeLine.addTo(map);
    riderMarker.setLatLng(initHasRealGps ? initRiderPos : shop).addTo(map);
    currentRiderLatLng = initHasRealGps ? initRiderPos : shop;
  } else if (initialState === 'delivered') {
    custMarker.addTo(map);
    riderMarker.setLatLng(cust).addTo(map);
  }

  window.recenterMap = function() {
    if (window.currentDeliveryState === 'accepted' && (currentRiderLatLng || (window.lastRiderLat && window.lastRiderLng))) {
      var pos = currentRiderLatLng || [window.lastRiderLat, window.lastRiderLng];
      map.fitBounds(L.latLngBounds([pos, shop]), {
        paddingTopLeft: [50, 100],
        paddingBottomRight: [50, 420],
        maxZoom: 16
      });
    } else if (window.currentDeliveryState === 'pickedUp') {
      map.fitBounds(L.latLngBounds(deliveryRoutePoints), {
        paddingTopLeft: [50, 100],
        paddingBottomRight: [50, 420]
      });
    } else if (window.currentDeliveryState === 'delivered') {
      map.setView(cust, 15, { animate: true });
    } else {
      map.setView(shopCenterOffset, 15, { animate: true });
    }
  };

  window.updateDeliveryState = function(state, rLat, rLng, hasRealGps, isSandbox) {
    var prevState = window.currentDeliveryState;
    var stateChanged = prevState !== state;
    window.currentDeliveryState = state;
    window.lastRiderLat = rLat;
    window.lastRiderLng = rLng;
    window.hasRealDriverGps = !!hasRealGps;
    if (typeof isSandbox === 'boolean') {
      window.isSandboxMode = isSandbox;
    }

    var shouldRunDemo = window.isSandboxMode && !window.hasRealDriverGps;
    if (!shouldRunDemo || (state !== 'pickedUp' && state !== 'accepted')) {
      stopRouteSimulation();
    }
    addLayerSafe(storeMarker);

    if (state === 'searching') {
      // 🔍 SEARCHING: ONLY STORE PIN + PULSING RADAR WAVE
      window.lastFittedState = 'searching';
      currentRiderRoute = null;
      lastRoutedRiderPos = null;
      lastRoutedDeliveryPos = null;
      addLayerSafe(radarMarker);
      removeLayerSafe(custMarker);
      removeLayerSafe(riderMarker);
      removeLayerSafe(routeLine);
      removeLayerSafe(routeGlow);
      removeLayerSafe(riderToStoreLine);
      removeLayerSafe(riderToStoreGlow);
      currentRiderLatLng = null;
      map.setView(shopCenterOffset, 15, { animate: true });

    } else if (state === 'accepted') {
      // 🛵 ACCEPTED: Rider heading to Store
      removeLayerSafe(radarMarker);
      removeLayerSafe(custMarker);
      removeLayerSafe(routeLine);
      removeLayerSafe(routeGlow);

      var riderPos = [rLat, rLng];
      addLayerSafe(riderMarker);
      addLayerSafe(riderToStoreGlow);
      addLayerSafe(riderToStoreLine);

      if (shouldRunDemo) {
        // SANDBOX DEMO MODE: Fetch real street route ONCE and glide slowly along it.
        // Never yank the rider back to start on 4-second polling refreshes!
        if (stateChanged || !currentRiderRoute || currentRiderRoute.length < 2) {
          acceptedSimProgress = 0.08;
          if (!currentRiderRoute || currentRiderRoute.length < 2) {
            var midRider = [(riderPos[0] + shop[0]) / 2, (riderPos[1] + shop[1]) / 2];
            riderToStoreLine.setLatLngs([riderPos, midRider, shop]);
            riderToStoreGlow.setLatLngs([riderPos, midRider, shop]);
          }
          if (!isFetchingRiderRoute && (!lastRoutedRiderPos || !currentRiderRoute || currentRiderRoute.length < 2)) {
            isFetchingRiderRoute = true;
            lastRoutedRiderPos = [riderPos[0], riderPos[1]];
            fetchRealDrivingRoute(riderPos, shop, function(realRiderPts) {
              isFetchingRiderRoute = false;
              if (realRiderPts && realRiderPts.length > 1) {
                currentRiderRoute = realRiderPts;
                riderToStoreLine.setLatLngs(realRiderPts);
                riderToStoreGlow.setLatLngs(realRiderPts);
                var startPt = getPointAlongPointsByDistance(currentRiderRoute, acceptedSimProgress);
                currentRiderLatLng = startPt;
                riderMarker.setLatLng(startPt);
                runRouteSimulation();
              }
            });
          } else if (currentRiderRoute && currentRiderRoute.length > 1) {
            var sp = getPointAlongPointsByDistance(currentRiderRoute, acceptedSimProgress);
            currentRiderLatLng = sp;
            riderMarker.setLatLng(sp);
            runRouteSimulation();
          }
        } else {
          // Already gliding smoothly in sandbox demo — just ensure timer is active
          runRouteSimulation();
        }
      } else {
        // PRODUCTION / REAL GPS MODE: Show real driver position & live street route to store
        if (!currentRiderRoute || currentRiderRoute.length < 2) {
          var midReal = [(riderPos[0] + shop[0]) / 2, (riderPos[1] + shop[1]) / 2];
          riderToStoreLine.setLatLngs([riderPos, midReal, shop]);
          riderToStoreGlow.setLatLngs([riderPos, midReal, shop]);
        } else {
          currentRiderRoute[0] = riderPos;
          riderToStoreLine.setLatLngs(currentRiderRoute);
          riderToStoreGlow.setLatLngs(currentRiderRoute);
        }

        var distMoved = lastRoutedRiderPos ? getDistanceMeters(lastRoutedRiderPos, riderPos) : 999999;
        if ((!lastRoutedRiderPos || distMoved > 50) && !isFetchingRiderRoute) {
          isFetchingRiderRoute = true;
          lastRoutedRiderPos = [riderPos[0], riderPos[1]];
          fetchRealDrivingRoute(riderPos, shop, function(realRiderPts) {
            isFetchingRiderRoute = false;
            if (realRiderPts && realRiderPts.length > 1) {
              currentRiderRoute = realRiderPts;
              riderToStoreLine.setLatLngs(realRiderPts);
              riderToStoreGlow.setLatLngs(realRiderPts);
            }
          });
        }

        smoothMoveRider(rLat, rLng, 1400);
      }

      // Fit map view bounds only once upon entering accepted state
      if (window.lastFittedState !== 'accepted') {
        window.lastFittedState = 'accepted';
        map.fitBounds(L.latLngBounds([riderPos, shop]), {
          paddingTopLeft: [50, 100],
          paddingBottomRight: [50, 420],
          maxZoom: 16
        });
      }

    } else if (state === 'arrived') {
      // 📍 ARRIVED: Rider docked at Store
      window.lastFittedState = 'arrived';
      currentRiderRoute = null;
      lastRoutedRiderPos = null;
      lastRoutedDeliveryPos = null;
      removeLayerSafe(radarMarker);
      removeLayerSafe(custMarker);
      removeLayerSafe(routeLine);
      removeLayerSafe(routeGlow);
      removeLayerSafe(riderToStoreLine);
      removeLayerSafe(riderToStoreGlow);

      addLayerSafe(riderMarker);
      smoothMoveRider(shop[0], shop[1], 1000);
      map.setView(shopCenterOffset, 16, { animate: true });

    } else if (state === 'pickedUp') {
      // 📦 PICKED UP: Store -> Customer Route with Rider en route
      removeLayerSafe(radarMarker);
      removeLayerSafe(riderToStoreLine);
      removeLayerSafe(riderToStoreGlow);

      addLayerSafe(custMarker);
      addLayerSafe(routeGlow);
      addLayerSafe(routeLine);
      addLayerSafe(riderMarker);

      var riderPos = [rLat, rLng];

      if (shouldRunDemo) {
        // SANDBOX DEMO MODE: Slowly glide along Store -> Customer road polyline
        if (stateChanged) {
          simProgress = 0.08;
          if (deliveryRoutePoints && deliveryRoutePoints.length > 1) {
            var startDeliv = getPointAlongRoute(simProgress);
            currentRiderLatLng = startDeliv;
            riderMarker.setLatLng(startDeliv);
          }
        }
        runRouteSimulation();
      } else {
        // PRODUCTION / REAL GPS MODE: Move scooter to exact real-time GPS & update live route to customer
        smoothMoveRider(riderPos[0], riderPos[1], 1400);
        if (window.hasRealDriverGps) {
          var delivDistMoved = lastRoutedDeliveryPos ? getDistanceMeters(lastRoutedDeliveryPos, riderPos) : 999999;
          if ((!lastRoutedDeliveryPos || delivDistMoved > 50) && !isFetchingDeliveryRoute) {
            isFetchingDeliveryRoute = true;
            lastRoutedDeliveryPos = [riderPos[0], riderPos[1]];
            fetchRealDrivingRoute(riderPos, cust, function(liveDelivPts) {
              isFetchingDeliveryRoute = false;
              if (liveDelivPts && liveDelivPts.length > 1) {
                deliveryRoutePoints = liveDelivPts;
                routeGlow.setLatLngs(liveDelivPts);
                routeLine.setLatLngs(liveDelivPts);
              }
            });
          }
        }
      }

      if (window.lastFittedState !== 'pickedUp') {
        window.lastFittedState = 'pickedUp';
        map.fitBounds(L.latLngBounds(deliveryRoutePoints), {
          paddingTopLeft: [50, 100],
          paddingBottomRight: [50, 420]
        });
      }

    } else if (state === 'delivered') {
      // ✅ DELIVERED: Rider at Customer
      window.lastFittedState = 'delivered';
      removeLayerSafe(radarMarker);
      removeLayerSafe(riderToStoreLine);
      removeLayerSafe(riderToStoreGlow);

      addLayerSafe(custMarker);
      addLayerSafe(routeGlow);
      addLayerSafe(routeLine);
      addLayerSafe(riderMarker);

      smoothMoveRider(cust[0], cust[1], 1200);
      map.setView(cust, 15, { animate: true });

    } else if (state === 'rejected') {
      // ❌ REJECTED / CANCELLED
      window.lastFittedState = 'rejected';
      currentRiderRoute = null;
      lastRoutedRiderPos = null;
      removeLayerSafe(radarMarker);
      removeLayerSafe(riderMarker);
      removeLayerSafe(custMarker);
      removeLayerSafe(routeLine);
      removeLayerSafe(routeGlow);
      removeLayerSafe(riderToStoreLine);
      removeLayerSafe(riderToStoreGlow);
      currentRiderLatLng = null;
      map.setView(shopCenterOffset, 15, { animate: true });
    }
  };
</script>
</body>
</html>''';
  }

  void _subscribeToOrderUpdates() {
    _wsSub = WebSocketService().orderUpdates.listen((raw) {
      if (!mounted) return;

      // Extract order payload whether wrapped under 'order' or top-level
      final Map<String, dynamic> data = (raw['order'] is Map<String, dynamic>)
          ? raw['order'] as Map<String, dynamic>
          : (raw['order'] is Map)
              ? Map<String, dynamic>.from(raw['order'] as Map)
              : raw;

      final incomingId = data['id']?.toString() ??
          data['orderId']?.toString() ??
          raw['orderId']?.toString() ??
          raw['id']?.toString();

      if (incomingId == _currentOrder.id.toString()) {
        final prevState = _lifecycleState;
        final prevHadRealDriver = _driverName != null &&
            _driverName!.trim().isNotEmpty &&
            _driverName != 'Assigning Rider...';
        bool driverReassignedToSearching = false;
        final incomingLlmStatus =
            (data['lalamoveStatus'] ?? raw['lalamoveStatus'])?.toString().toUpperCase();
        final incomingStatus =
            (data['status'] ?? raw['status'])?.toString().toUpperCase();
        final incomingCancelled =
            data['isDriverCancelled'] == true ||
            raw['isDriverCancelled'] == true ||
            incomingLlmStatus == 'REJECTED' ||
            incomingLlmStatus == 'CANCELLED' ||
            incomingLlmStatus == 'CANCELED' ||
            incomingLlmStatus == 'EXPIRED';

        // ANTI-FLICKER: Drop stale out-of-order WS payloads that would regress delivered,
        // pickedUp, or an explicitly cancelled driver search back into searching radar UI.
        final wsLlmId = (data['lalamoveOrderId'] ?? raw['lalamoveOrderId'])?.toString().trim();
        if (_userCancelledSearch &&
            _lifecycleState == LalamoveLifecycleState.rejected &&
            !incomingCancelled &&
            (incomingLlmStatus == null ||
                incomingLlmStatus.isEmpty ||
                incomingLlmStatus == 'ASSIGNING_DRIVER') &&
            (wsLlmId == null ||
                wsLlmId.isEmpty ||
                _cancelledLalamoveOrderId == null ||
                wsLlmId == _cancelledLalamoveOrderId)) {
          return;
        }
        if (_lifecycleState == LalamoveLifecycleState.delivered &&
            incomingStatus != 'DELIVERED' &&
            incomingLlmStatus != 'COMPLETED') {
          return;
        }
        if (_lifecycleState == LalamoveLifecycleState.pickedUp &&
            !incomingCancelled &&
            incomingStatus != 'DELIVERED' &&
            incomingLlmStatus != 'COMPLETED' &&
            incomingLlmStatus != 'PICKED_UP' &&
            incomingStatus != 'ON_THE_WAY' &&
            (incomingLlmStatus == 'ASSIGNING_DRIVER' ||
                incomingLlmStatus == 'ON_GOING' ||
                incomingLlmStatus == 'ARRIVED_AT_STORE')) {
          return;
        }

        _stateRevision++;
        setState(() {
          if (data['items'] != null ||
              data['totalAmount'] != null ||
              data['lalamoveStatus'] != null ||
              data['status'] != null ||
              data['driverName'] != null ||
              data['isDriverCancelled'] != null ||
              data['deliveryTrackingUrl'] != null ||
              data['trackingUrl'] != null ||
              data['shareLink'] != null) {
            try {
              _currentOrder = _currentOrder.mergeFromJson(data);
            } catch (_) {}
          }

          final lalamoveStatus = incomingLlmStatus;
          final status = incomingStatus;

          final isCancelledOrRejected = incomingCancelled;
          final isSearching = lalamoveStatus == 'ASSIGNING_DRIVER';
          final isClearingDriver = isSearching || isCancelledOrRejected;

          // Real-time Driver Information update
          if (isClearingDriver) {
            _driverName = null;
            _driverPhone = null;
            _driverPlate = null;
            _driverLat = null;
            _driverLng = null;
          } else {
            final dName = data['driverName'] ??
                data['deliveryRiderName'] ??
                (data['driver'] is Map ? data['driver']['name'] : null);
            if (dName != null && dName.toString().trim().isNotEmpty) {
              _driverName = dName.toString().trim();
            }

            final dPhone = data['driverPhone'] ??
                data['riderPhone'] ??
                data['deliveryPhoneNo'] ??
                (data['driver'] is Map ? data['driver']['phone'] : null);
            if (dPhone != null && dPhone.toString().trim().isNotEmpty) {
              _driverPhone = dPhone.toString().trim();
            }

            final dPlate = data['driverVehiclePlate'] ??
                data['riderVehicleNumber'] ??
                (data['driver'] is Map ? data['driver']['vehicleNo'] : null);
            if (dPlate != null && dPlate.toString().trim().isNotEmpty) {
              _driverPlate = dPlate.toString().trim();
            }
          }

          if (isClearingDriver) {
            _driverAvatar = null;
          } else {
            final dAvatar = data['lalamoveDriverAvatar'] ??
                data['driverAvatar'] ??
                data['riderAvatar'] ??
                data['deliveryRiderAvatar'] ??
                data['riderProfileUrl'] ??
                data['driverPhoto'] ??
                (data['driver'] is Map
                    ? (data['driver']['profileUrl'] ??
                        data['driver']['photo'] ??
                        data['driver']['avatar'])
                    : null);
            if (dAvatar != null && dAvatar.toString().trim().isNotEmpty) {
              _driverAvatar = dAvatar.toString().trim();
            } else {
              _driverAvatar = _resolveDriverAvatar();
            }
          }

          final effectiveDriver = _driverName ?? _currentOrder.riderName;
          final isDriverAssigned = !isClearingDriver &&
              effectiveDriver != null &&
              effectiveDriver.trim().isNotEmpty &&
              effectiveDriver != 'Assigning Rider...';

          if (isCancelledOrRejected) {
            _lifecycleState = LalamoveLifecycleState.rejected;
          } else if (isSearching) {
            _lifecycleState = LalamoveLifecycleState.searching;
          } else if (lalamoveStatus == 'COMPLETED' || status == 'DELIVERED') {
            _lifecycleState = LalamoveLifecycleState.delivered;
          } else if (lalamoveStatus == 'PICKED_UP' ||
              status == 'PICKED_UP' ||
              status == 'ON_THE_WAY') {
            _lifecycleState = LalamoveLifecycleState.pickedUp;
          } else if (lalamoveStatus == 'ARRIVED_AT_STORE') {
            _lifecycleState = LalamoveLifecycleState.arrived;
          } else if (lalamoveStatus == 'ON_GOING' ||
              lalamoveStatus == 'ASSIGNED' ||
              lalamoveStatus == 'ACCEPTED' ||
              (isDriverAssigned && lalamoveStatus != 'ASSIGNING_DRIVER')) {
            _lifecycleState = LalamoveLifecycleState.accepted;
          } else {
            // Retain active lifecycle state
          }

          if (!isClearingDriver) {
            if (data['driverLat'] != null && data['driverLon'] != null) {
              _driverLat = double.tryParse(data['driverLat'].toString());
              _driverLng = double.tryParse(data['driverLon'].toString());
            } else if (data['riderLocation'] is Map) {
              final loc = data['riderLocation'] as Map;
              _driverLat = double.tryParse(loc['lat']?.toString() ?? '');
              _driverLng = double.tryParse(loc['lng']?.toString() ?? '');
            } else if (data['driverLocation'] is Map) {
              final loc = data['driverLocation'] as Map;
              _driverLat = double.tryParse(loc['lat']?.toString() ?? '');
              _driverLng = double.tryParse(loc['lng']?.toString() ?? '');
            }
          }

          if ((prevState == LalamoveLifecycleState.accepted ||
                  prevState == LalamoveLifecycleState.arrived) &&
              prevHadRealDriver &&
              _lifecycleState == LalamoveLifecycleState.searching) {
            driverReassignedToSearching = true;
            _searchSeconds = 0;
            _addedTipTotal = 0;
            _arrivedWaitSeconds = 0;
          }

          if (data['waitingMetrics'] is Map) {
            final wm = data['waitingMetrics'] as Map;
            final sec = int.tryParse(wm['waitingSeconds']?.toString() ?? '');
            if (sec != null && sec > _arrivedWaitSeconds) {
              _arrivedWaitSeconds = sec;
            }
            final warnM = int.tryParse(wm['riderWaitWarnMinutes']?.toString() ?? '');
            final fineM = int.tryParse(wm['riderWaitFineMinutes']?.toString() ?? '');
            final fineThb = int.tryParse(wm['riderWaitFineThb']?.toString() ?? '');
            if (warnM != null) _riderWaitWarnMinutes = warnM;
            if (fineM != null) _riderWaitFineMinutes = fineM;
            if (fineThb != null) _riderWaitFineThb = fineThb;
          }

          if (data['shopPenaltySummary'] is Map) {
            final sps = data['shopPenaltySummary'] as Map;
            _unpaidStrikesCount =
                int.tryParse(sps['unpaidStrikesCount']?.toString() ?? '0') ??
                    _unpaidStrikesCount;
            _unpaidFineTotalThb =
                int.tryParse(sps['unpaidFineTotalThb']?.toString() ?? '0') ??
                    _unpaidFineTotalThb;
            _isLalamoveDispatchLocked = sps['isLalamoveDispatchLocked'] == true;
          }
        });

        final evtType = (data['eventType'] ?? raw['eventType'])?.toString();
        final showWarnModal =
            data['shouldShowWaitWarningModal'] == true ||
            evtType == 'RIDER_WAITING_WARNING';
        final showPenaltyModal =
            data['shouldShowWaitPenaltyModal'] == true ||
            data['penaltyIssued'] == true ||
            evtType == 'SHOP_WAITING_PENALTY_ISSUED';

        if (showWarnModal && mounted) {
          _hasShownWaitWarnModalForOrder = true;
          HapticFeedback.heavyImpact();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showRiderWaitingWarningModal();
          });
        } else if (showPenaltyModal && mounted) {
          final waitedMins =
              int.tryParse(data['waitingMinutes']?.toString() ?? '') ??
                  (_riderWaitFineMinutes + 1);
          HapticFeedback.heavyImpact();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _showRiderWaitingPenaltyModal(waitedMinutes: waitedMins);
            }
          });
        }

        _startSearchTimerIfNeeded();
        _syncMapStateToWebView();
        _syncRiderAvatarToWebView();
        _syncCustomerInfoToWebView();
        if (driverReassignedToSearching && mounted) {
          _showReassignSearchingToastOnce();
        }
      }
    });
  }

  @override
  void dispose() {
    final orderKey = _currentOrder.id.toString();
    if (_lifecycleState == LalamoveLifecycleState.delivered ||
        _lifecycleState == LalamoveLifecycleState.rejected) {
      LalamoveWebViewCache.instance.evict(orderKey);
    } else {
      LalamoveWebViewCache.instance.detach(orderKey);
    }
    if (LiveDeliveryTrackingScreen.activeOrderIdNotifier.value == orderKey) {
      LiveDeliveryTrackingScreen.activeOrderIdNotifier.value = null;
    }
    _searchTimer?.cancel();
    _arrivedWaitTimer?.cancel();
    _pollTimer?.cancel();
    _wsSub?.cancel();
    super.dispose();
  }

  Future<void> _callRider(String? phone) async {
    final raw = phone?.trim();
    if (raw == null || raw.isEmpty) {
      AppDialog.showToast(context, 'No phone number available', isError: true);
      return;
    }
    final cleanPhone = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) AppDialog.showToast(context, 'Could not open phone dialer', isError: true);
    }
  }

  void _recenterMap() {
    if (_usingLalamoveShareLink) {
      _webViewController?.reload();
      return;
    }
    _webViewController?.runJavaScript("if (window.recenterMap) { window.recenterMap(); }");
  }

  Widget _buildFallbackCustomerAvatar({double size = 32}) {
    return Container(
      width: size,
      height: size,
      color: AppColors.primary.withValues(alpha: 0.12),
      child: Center(
        child: Icon(PhosphorIconsFill.user, size: size * 0.5, color: AppColors.primary),
      ),
    );
  }

  Widget _buildPoweredByLalamoveBadge(
    bool isDark, {
    double logoHeight = 19,
    double fontSize = 11.5,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Powered by',
          style: GoogleFonts.poppins(
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.white60 : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(width: 6),
        Image.asset(
          'assets/images/lalamove_logo.png',
          height: logoHeight,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => Text(
            'Lalamove',
            style: GoogleFonts.poppins(
              fontSize: fontSize + 0.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFFFF671D),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFallbackDriverIcon(bool isDark) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.primary.withValues(alpha: 0.18)
            : AppColors.primary.withValues(alpha: 0.10),
        shape: BoxShape.circle,
      ),
      child: const Center(
        child: Icon(
          PhosphorIconsFill.moped,
          color: AppColors.primary,
          size: 24,
        ),
      ),
    );
  }

  Widget _buildGrabDriverCard({
    required bool isDark,
    required String driverName,
    required String? driverPhone,
  }) {
    final cleanName = driverName.replaceAll('🛵', '').trim();
    final fallbackDriverLabel = _safeTranslate('lalamove_driver', 'Lalamove Driver');
    final displayName = cleanName.isNotEmpty ? cleanName : fallbackDriverLabel;
    final plate = _resolvedVehiclePlate;
    final hasPhone = driverPhone != null && driverPhone.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.primary.withValues(alpha: 0.18)
                      : AppColors.primary.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: ClipOval(
                  child: (_driverAvatar != null && _driverAvatar!.trim().isNotEmpty)
                      ? Image.network(
                          _driverAvatar!,
                          width: 46,
                          height: 46,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _buildFallbackDriverIcon(isDark),
                        )
                      : _buildFallbackDriverIcon(isDark),
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        displayName,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      PhosphorIconsFill.sealCheck,
                      color: Color(0xFF0EA5E9),
                      size: 15,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (plate.isNotEmpty) _buildVehiclePlateBadge(isDark, plate),
                    _buildPoweredByLalamoveBadge(
                      isDark,
                      logoHeight: 16,
                      fontSize: 11,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _callRider(driverPhone),
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: hasPhone ? AppColors.primaryGradient : null,
                color: hasPhone
                    ? null
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                shape: BoxShape.circle,
                boxShadow: hasPhone
                    ? [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.30),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: const Center(
                child: Icon(PhosphorIconsFill.phoneCall, color: Colors.white, size: 17),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVehiclePlateBadge(bool isDark, String plate) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        plate,
        style: GoogleFonts.poppins(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
          color: Colors.white,
        ),
      ),
    );
  }

  String _formatTimer(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // ── In Delivered State: Full-Screen Animated Celebratory View (No Map View) ──
    if (_lifecycleState == LalamoveLifecycleState.delivered) {
      return _buildDeliveredFullScreenView(isDark);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      resizeToAvoidBottomInset: false,
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFE5E3DF),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Layer 1: REAL Map View (Edge-to-Edge Full Screen Behind Status Bar) ──
          Positioned.fill(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              removeBottom: true,
              removeLeft: true,
              removeRight: true,
              child: _webViewController != null
                  ? WebViewWidget(
                      key: ValueKey(
                        'tracking_webview_${_usingLalamoveShareLink ? "share_${_currentOrder.id}_$_loadedShareLinkUrl" : "leaflet_${_currentOrder.id}"}',
                      ),
                      controller: _webViewController!,
                    )
                  : const Center(child: CircularProgressIndicator(color: AppColors.primary)),
            ),
          ),

          if (_isWebViewLoading)
            const Positioned(
              top: 100,
              left: 0,
              right: 0,
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            ),

          // ── Layer 2: Top Floating Navigation Bar (Minimize + Order Details) ──
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: Icon(
                      PhosphorIconsBold.caretDown,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                      size: 22,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings: RouteSettings(name: 'order_detail_${_currentOrder.id}'),
                        builder: (_) => OrderDetailScreen(
                          order: _currentOrder,
                          openedFromLiveTracking: true,
                        ),
                      ),
                    );
                    if (mounted && !_userCancelledSearch) {
                      _pollOrderDetails(silent: true);
                    }
                  },
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          PhosphorIconsFill.receipt,
                          color: AppColors.primary,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _safeTranslate('order_details', 'Order Details'),
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── Layer 3: Floating Controls & Grab-Style Bottom Sheet ──
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Floating Re-Center Map Action Button (Top-right above Bottom Sheet)
                Padding(
                  padding: const EdgeInsets.only(right: 16, bottom: 12),
                  child: GestureDetector(
                    onTap: _recenterMap,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(PhosphorIconsBold.crosshair, color: AppColors.primary, size: 21),
                      ),
                    ),
                  ),
                ),
                _buildGrabStyleBottomSheet(isDark),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildGrabStyleBottomSheet(bool isDark) {
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.62;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        MediaQuery.paddingOf(context).bottom + 16,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxSheetHeight),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Grab Drag Handle ──
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              if (_lifecycleState == LalamoveLifecycleState.searching) ...[
                _DualSegmentProgressBar(
                  state: _lifecycleState,
                  isDark: isDark,
                ),
                const SizedBox(height: 12),
              ],

              // ── Grab Ride Clean State View (No Bulky Stepper) ──
              if (_lifecycleState == LalamoveLifecycleState.searching)
                _buildGrabSearchingView(isDark)
              else if (_lifecycleState == LalamoveLifecycleState.accepted ||
                  _lifecycleState == LalamoveLifecycleState.arrived)
                _buildGrabAssignedView(isDark)
              else if (_lifecycleState == LalamoveLifecycleState.pickedUp)
                _buildGrabDeliveringView(isDark)
              else if (_lifecycleState == LalamoveLifecycleState.delivered)
                const SizedBox.shrink()
              else
                _buildRejectedStateCard(),
            ],
          ),
        ),
      ),
    );
  }

  String _formatShortOrderNo(String fullCode) {
    if (fullCode.isEmpty) return '';
    if (fullCode.contains('-')) {
      final parts = fullCode.split('-');
      if (parts.isNotEmpty && parts.last.isNotEmpty) {
        return '#${parts.last}';
      }
    }
    if (fullCode.startsWith('#')) return fullCode;
    return '#$fullCode';
  }

  Widget _buildStoreLogoWidget() {
    if (_shopLogo != null && _shopLogo!.trim().isNotEmpty) {
      return Container(
        width: 32,
        height: 32,
        margin: const EdgeInsets.only(top: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: const Color(0xFFED3973).withValues(alpha: 0.35),
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.network(
            _shopLogo!,
            width: 32,
            height: 32,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _buildFallbackLogo(),
          ),
        ),
      );
    }
    return _buildFallbackLogo();
  }

  Widget _buildFallbackLogo() {
    return Container(
      width: 32,
      height: 32,
      margin: const EdgeInsets.only(top: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFED3973).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Center(
        child: Icon(PhosphorIconsFill.storefront, size: 16, color: Color(0xFFED3973)),
      ),
    );
  }

  Widget _buildGrabRouteCard(bool isDark, String pickupCode, String custAddress) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          // ── Pickup Store Row with Real Shop Logo & Name (No order badge) ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildStoreLogoWidget(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _safeTranslate('pickup_store', 'Pickup Store'),
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _shopName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _safeTranslate(
                        'order_prepared_ready_pickup',
                        'Order Prepared • Ready for pickup',
                      ),
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // ── Timeline Connector Line (Primary Gradient) ──
          Row(
            children: [
              const SizedBox(width: 15),
              Container(
                width: 2,
                height: 18,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      const Color(0xFFED3973).withValues(alpha: 0.65),
                      const Color(0xFFF97316).withValues(alpha: 0.65),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // ── Destination Dropoff Row (Primary Gradient Pin) ──
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                margin: const EdgeInsets.only(top: 1),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                      Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                    ),
                    child: const Icon(
                      PhosphorIconsFill.mapPin,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _safeTranslate('destination_dropoff', 'Destination Dropoff'),
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      custAddress,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String get _pickupCode => _currentOrder.lastOrderNo.trim().isNotEmpty
      ? _currentOrder.lastOrderNo
      : '#${_currentOrder.id}';

  String get _resolvedVehiclePlate =>
      (_driverPlate ?? _currentOrder.vehicleNo ?? '').trim();

  String get _formattedPickupCode {
    final raw = _pickupCode.replaceAll('#', '').trim();
    if (raw.toUpperCase().startsWith('MT-')) return raw;
    if (raw.contains('-')) {
      final parts = raw.split('-');
      if (parts.isNotEmpty && parts.last.trim().isNotEmpty) {
        return 'MT-${parts.last.trim()}';
      }
    }
    return 'MT-$raw';
  }

  Widget _buildDeliveryThemeHeader({
    required bool isDark,
    required String title,
    required String subtitle,
    required String badgeLabel,
    bool highlightTitle = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (highlightTitle)
                ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                    Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                  ),
                  child: Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(PhosphorIconsFill.clock, size: 13, color: AppColors.primary),
                  const SizedBox(width: 5),
                  Flexible(
                    child: ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                        Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                      ),
                      child: Text(
                        subtitle,
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5.5),
          decoration: BoxDecoration(
            gradient: AppColors.primaryGradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.30),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            badgeLabel,
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOrderSummaryAndHandoverCard({
    required bool isDark,
    required bool isDelivering,
    required bool isArrived,
  }) {
    final formattedOrderNo = _formattedPickupCode;
    final handoverPin = _currentOrder.effectiveHandoverPin;
    final customerName = _currentOrder.customerName.isNotEmpty
        ? _currentOrder.customerName
        : 'Customer';
    final customerAvatar = _currentOrder.customerAvatar;
    final custAddress = _currentOrder.deliveryAddressDetail.isNotEmpty
        ? _currentOrder.deliveryAddressDetail
        : (_currentOrder.customerAddress ?? '');
    final totalText = _currentOrder.checkoutTotal > 0
        ? '฿${_currentOrder.checkoutTotal.toStringAsFixed(0)}'
        : '';

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isArrived
              ? AppColors.primary.withValues(alpha: 0.45)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: formattedOrderNo));
                      AppDialog.showToast(context, 'Order No copied: $formattedOrderNo');
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ORDER NO',
                          style: GoogleFonts.poppins(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: isDark ? Colors.white54 : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formattedOrderNo,
                              style: GoogleFonts.poppins(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              PhosphorIconsRegular.copy,
                              size: 15,
                              color: AppColors.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFF59E0B), width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(PhosphorIconsBold.key, size: 13, color: Color(0xFFB45309)),
                      const SizedBox(width: 5),
                      Text(
                        'PIN $handoverPin',
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFFB45309),
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.8,
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primary.withValues(alpha: 0.10),
                  ),
                  child: ClipOval(
                    child: (customerAvatar != null && customerAvatar.trim().isNotEmpty)
                        ? Image.network(
                            customerAvatar,
                            width: 36,
                            height: 36,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _buildFallbackCustomerAvatar(size: 36),
                          )
                        : _buildFallbackCustomerAvatar(size: 36),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (isDelivering) ...[
                            const Icon(PhosphorIconsFill.mapPin, color: AppColors.primary, size: 14),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              customerName,
                              style: GoogleFonts.poppins(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (totalText.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              totalText,
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (custAddress.isNotEmpty)
                        Text(
                          custAddress,
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.white70 : const Color(0xFF64748B),
                            height: 1.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrabSearchingView(bool isDark) {
    final pickupCode = _pickupCode;
    final custAddress = _currentOrder.deliveryAddressDetail.isNotEmpty
        ? _currentOrder.deliveryAddressDetail
        : (_currentOrder.customerAddress ?? 'Customer Destination');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Grab Header: Status Title + Elapsed Time (Primary Gradient Dot)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _safeTranslate('finding_nearby_courier', 'Finding nearby driver...'),
              style: GoogleFonts.poppins(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _safeTranslate(
                    'elapsed_est_label',
                    'Elapsed: {time} • Est: ~2 mins',
                  ).replaceAll('{time}', _formatTimer(_searchSeconds)),
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            if ((_currentOrder.lalamoveOrderId ?? '').startsWith('LLM_')) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      PhosphorIconsFill.warningCircle,
                      size: 15,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Simulated fallback (${_currentOrder.lalamoveOrderId}) — server Lalamove API keys not active in Partner Portal.',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),

        // 2. Grab-Style Route Timeline (No background container box)
        _buildGrabRouteCard(isDark, pickupCode, custAddress),

        // Subtle divider separating route from vehicle & fare
        Divider(
          height: 20,
          thickness: 0.7,
          color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        ),

        // 3. Vehicle & Fee Row with Powered by Lalamove Branding
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  PhosphorIconsFill.moped,
                  size: 18,
                  color: isDark ? Colors.white70 : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _safeTranslate('motorcycle_express', 'Motorcycle Express'),
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    _buildPoweredByLalamoveBadge(
                      isDark,
                      logoHeight: 17,
                      fontSize: 11,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '฿${_currentOrder.deliveryFee.toStringAsFixed(2)}',
                style: GoogleFonts.poppins(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),

        // 4. Option X: Strict 2-Minute Boost Rider Matching Card (hidden for now via _showBoostDriverMatchingCard)
        if (_showBoostDriverMatchingCard)
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: (_searchSeconds >= _boostRevealSeconds || _addedTipTotal > 0)
                ? Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _buildSearchingBoostCard(isDark),
                  )
                : const SizedBox.shrink(),
          ),
        const SizedBox(height: 16),

        // 5. Cancel Search Button (Clean text button without icon)
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: () => _confirmCancelSearch(),
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFF1F5F9),
              foregroundColor: const Color(0xFFEF4444),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isDark ? const Color(0xFF475569) : const Color(0xFFE2E8F0),
                  width: 0.9,
                ),
              ),
            ),
            child: Text(
              _safeTranslate('cancel_courier_search', 'Cancel Driver Search'),
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFEF4444),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchingBoostCard(bool isDark) {
    final isBoosted = _addedTipTotal > 0;
    final title = isBoosted
        ? _safeTranslate(
            'boost_rider_active_title',
            'High Priority: +฿$_addedTipTotal Tip Added!',
          ).replaceAll('{amount}', '$_addedTipTotal')
        : _safeTranslate(
            'boost_rider_title',
            'Taking longer? Boost Driver Matching',
          );
    final desc = isBoosted
        ? _safeTranslate(
            'boost_rider_active_desc',
            'Order is broadcasted with higher driver fare for faster matching.',
          )
        : _safeTranslate(
            'boost_rider_desc',
            'Add an optional tip to attract nearby drivers faster.',
          );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                  Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                ),
                child: const Icon(
                  PhosphorIconsFill.lightning,
                  size: 17,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            desc,
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: isDark ? Colors.white70 : const Color(0xFF64748B),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          if (_isAddingTip)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.primary,
                  ),
                ),
              ),
            )
          else
            Row(
              children: [20, 30, 50].map((amount) {
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: amount == 50 ? 0 : 8),
                    child: InkWell(
                      onTap: () => _handleAddSearchBoostTip(amount),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.45),
                            width: 1.1,
                          ),
                        ),
                        child: Center(
                          child: ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (bounds) =>
                                AppColors.primaryGradient.createShader(
                              Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                            ),
                            child: Text(
                              '+ ฿$amount',
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Future<void> _handleAddSearchBoostTip(int tipAmount) async {
    if (_isAddingTip) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogTitle = _safeTranslate(
      'boost_dialog_title',
      'Boost Driver Matching (+Tip)',
    );
    final dialogMsg = _safeTranslate(
      'boost_dialog_body',
      'Add ฿{amount} priority tip for Lalamove Driver?\n\n• Speeds up matching during rain, peak hours, or high demand\n• Broadcasted with high priority to nearby drivers\n• Deducted from daily merchant settlement: ฿{amount}',
    ).replaceAll('{amount}', '$tipAmount');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                Rect.fromLTWH(0, 0, bounds.width, bounds.height),
              ),
              child: const Icon(
                PhosphorIconsFill.lightning,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                dialogTitle,
                style: GoogleFonts.poppins(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          dialogMsg,
          style: GoogleFonts.poppins(
            fontSize: 12.5,
            height: 1.5,
            color: isDark ? Colors.white70 : const Color(0xFF475569),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              _safeTranslate('cancel', 'Cancel'),
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : const Color(0xFF64748B),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFED3973).withValues(alpha: 0.32),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.pop(ctx, true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  child: Text(
                    '+ ฿$tipAmount',
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isAddingTip = true);
    try {
      final res = await OrderService().addDeliveryTip(
        _currentOrder.id.toString(),
        tipAmount,
      );
      if (res['success'] == true && mounted) {
        setState(() {
          _addedTipTotal += tipAmount;
          if (res['order'] is Map) {
            try {
              _currentOrder = _currentOrder.mergeFromJson(
                Map<String, dynamic>.from(res['order'] as Map),
              );
            } catch (_) {}
          }
        });
        final successMsg = _safeTranslate(
          'boost_tip_success',
          '฿{amount} priority tip added! Driver matching boosted.',
        ).replaceAll('{amount}', '$tipAmount');
        AppDialog.showToast(context, '⚡ $successMsg', isError: false);
        await _pollOrderDetails(silent: true);
      } else if (mounted) {
        final errorMsg =
            res['message']?.toString() ?? 'Failed to add priority tip.';
        AppDialog.showToast(context, errorMsg, isError: true);
      }
    } catch (e) {
      if (mounted) {
        AppDialog.showToast(context, 'Error: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isAddingTip = false);
    }
  }

  Widget _buildGrabAssignedView(bool isDark) {
    final isArrived = _lifecycleState == LalamoveLifecycleState.arrived;
    final driverName = _driverName ??
        _currentOrder.riderName ??
        _safeTranslate('lalamove_driver', 'Lalamove Driver');
    final driverPhone = _driverPhone ?? _currentOrder.riderPhone;
    final shortOrderNo = _formatShortOrderNo(_pickupCode);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildDeliveryThemeHeader(
          isDark: isDark,
          title: isArrived
              ? _safeTranslate('courier_has_arrived', 'Driver has arrived!')
              : _safeTranslate('courier_heading_to_store', 'Driver is heading to store'),
          subtitle: isArrived
              ? _safeTranslate('waiting_at_store_pickup', 'Waiting at store pickup point')
              : _safeTranslate('arriving_in_est', 'Arriving in ~3 minutes'),
          badgeLabel: isArrived
              ? _safeTranslate('status_at_store', 'At Store')
              : _safeTranslate('status_on_the_way', 'On The Way'),
          highlightTitle: isArrived,
        ),
        const SizedBox(height: 12),
        _buildGrabDriverCard(
          isDark: isDark,
          driverName: driverName,
          driverPhone: driverPhone,
        ),
        const SizedBox(height: 10),
        if (isArrived) ...[
          _buildRiderWaitingCountdownBanner(isDark),
          const SizedBox(height: 10),
          _buildFoodHandoverChecklistCard(isDark, shortOrderNo),
          const SizedBox(height: 10),
        ],
        _buildOrderSummaryAndHandoverCard(
          isDark: isDark,
          isDelivering: false,
          isArrived: isArrived,
        ),
      ],
    );
  }

  Widget _buildRiderWaitingCountdownBanner(bool isDark) {
    final maxSec = _riderWaitFineMinutes * 60;
    final warnSec = _riderWaitWarnMinutes * 60;
    final isOvertime = _arrivedWaitSeconds >= maxSec;
    final isWarn = !isOvertime && _arrivedWaitSeconds >= warnSec;

    final Color bgColor = isOvertime
        ? const Color(0xFFFEF2F2)
        : isWarn
            ? const Color(0xFFFFFBEB)
            : const Color(0xFFFFF5F7);
    final Color borderColor = isOvertime
        ? const Color(0xFFFCA5A5)
        : isWarn
            ? const Color(0xFFFCD34D)
            : AppColors.primary.withValues(alpha: 0.35);
    final Color accentColor = isOvertime
        ? const Color(0xFFDC2626)
        : isWarn
            ? const Color(0xFFD97706)
            : AppColors.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isOvertime
                    ? PhosphorIconsFill.warningOctagon
                    : isWarn
                        ? PhosphorIconsFill.warning
                        : PhosphorIconsFill.timer,
                size: 18,
                color: accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isOvertime
                      ? 'စောင့်ဆိုင်းချိန် $_riderWaitFineMinutes မိနစ် ကျော်လွန်နေပါပြီ! (ဒဏ်ကြေး ฿$_riderWaitFineThb သတိပြုပါ)'
                      : isWarn
                          ? 'သတိပေးချက်: Rider စောင့်ဆိုင်းချိန် $_riderWaitWarnMinutes မိနစ်ကျော်ပါပြီ!'
                          : 'Rider ဆိုင်ရှေ့ရောက်ရှိနေပါပြီ (အခမဲ့စောင့်ဆိုင်းချိန် $_riderWaitFineMinutes မိနစ်)',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : accentColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_formatTimer(_arrivedWaitSeconds)} / $_riderWaitFineMinutes:00',
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  '$_riderWaitFineMinutes မိနစ်ကျော်၍ Rider ပယ်ဖျက်သွားပါက ဒဏ်ကြေး ฿$_riderWaitFineThb သတ်မှတ်ခံရပါမည်။',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DeliveryRulesPolicyPage(),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Rules & Policy',
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFoodHandoverChecklistCard(bool isDark, String shortOrderNo) {
    final allChecked = _handoverItemsChecked && _handoverOrderNoChecked;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: allChecked
              ? AppColors.primary
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                PhosphorIconsFill.clipboardText,
                size: 16,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Rider လက်ထဲမအပ်မီ စစ်ဆေးရန် (Handover Checklist)',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (allChecked)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Ready',
                    style: GoogleFonts.poppins(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _handoverItemsChecked = !_handoverItemsChecked);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    _handoverItemsChecked
                        ? PhosphorIconsFill.checkSquare
                        : PhosphorIconsRegular.square,
                    size: 18,
                    color: _handoverItemsChecked
                        ? AppColors.primary
                        : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ဟင်းပွဲအရေအတွက် နှင့် အဖုံးများ သေချာစွာ ပိတ်ထားပါသည်',
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        color: isDark ? Colors.white70 : const Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _handoverOrderNoChecked = !_handoverOrderNoChecked);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    _handoverOrderNoChecked
                        ? PhosphorIconsFill.checkSquare
                        : PhosphorIconsRegular.square,
                    size: 18,
                    color: _handoverOrderNoChecked
                        ? AppColors.primary
                        : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'အော်ဒါနံပါတ် ($shortOrderNo) ကို Rider နှင့် တိုက်ဆိုင်စစ်ဆေးပြီးပါပြီ',
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        color: isDark ? Colors.white70 : const Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRiderWaitingWarningModal() {
    if (_isWaitWarningModalOpen || !mounted) return;
    _isWaitWarningModalOpen = true;
    final driverPhone = _driverPhone ?? _currentOrder.riderPhone;
    final remainingMins =
        (_riderWaitFineMinutes - (_arrivedWaitSeconds ~/ 60)).clamp(1, _riderWaitFineMinutes);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Rider Waiting Warning',
      barrierColor: const Color(0xFF0F172A).withValues(alpha: 0.76),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogCtx, a1, a2) {
        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.28),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Primary Gradient Top Header
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                        decoration: const BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(26),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '⏳ RIDER WAITING AT STORE • ${_formatTimer(_arrivedWaitSeconds)}',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'ပို့ဆောင်သူ ဆိုင်ရှေ့တွင် စောင့်ဆိုင်းနေသည်မှာ $_riderWaitWarnMinutes မိနစ် ရှိပါပြီ!',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'ကျန်ရှိသော အခမဲ့စောင့်ဆိုင်းချိန်: ~$remainingMins မိနစ်သာ လိုပါတော့သည်',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                            ),
                          ],
                        ),
                      ),

                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFFECACA),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    PhosphorIconsFill.warningCircle,
                                    color: Color(0xFFDC2626),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'Lalamove စည်းကမ်းချက်အရ စောင့်ဆိုင်းချိန် $_riderWaitFineMinutes မိနစ်ကျော်လွန်၍ Rider မှ အော်ဒါပယ်ဖျက် (Cancel) သွားပါက ဆိုင်ရှင်ဘက်မှ ဒဏ်ကြေး ฿$_riderWaitFineThb သတ်မှတ်ခံရမည် ဖြစ်ပါသည်။',
                                      style: GoogleFonts.poppins(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF991B1B),
                                        height: 1.45,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () {
                                  Navigator.of(dialogCtx).pop();
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const DeliveryRulesPolicyPage(),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  PhosphorIconsRegular.scales,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                label: Text(
                                  'စည်းကမ်းချက် နှင့် ဒဏ်ကြေးမူဝါဒ ကြည့်ရန်',
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                if (driverPhone != null &&
                                    driverPhone.trim().isNotEmpty) ...[
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () => _callRider(driverPhone),
                                      icon: const Icon(
                                        PhosphorIconsFill.phoneCall,
                                        size: 16,
                                        color: AppColors.primary,
                                      ),
                                      label: Text(
                                        'Call Rider',
                                        style: GoogleFonts.poppins(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        side: const BorderSide(
                                          color: AppColors.primary,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  flex: 2,
                                  child: PrimaryGradientButton(
                                    onPressed: () =>
                                        Navigator.of(dialogCtx).pop(),
                                    borderRadius: 14,
                                    gradient: AppColors.primaryGradient,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      child: Center(
                                        child: Text(
                                          'အစားအသောက် ပေးအပ်နေပါပြီ',
                                          style: GoogleFonts.poppins(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ).whenComplete(() {
      _isWaitWarningModalOpen = false;
    });
  }

  void _showRiderWaitingPenaltyModal({required int waitedMinutes}) {
    if (_isWaitPenaltyModalOpen || !mounted) return;
    _isWaitPenaltyModalOpen = true;
    _loadLiveDeliveryPolicy();

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Rider Waiting Penalty Issued',
      barrierColor: const Color(0xFF0F172A).withValues(alpha: 0.8),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogCtx, a1, a2) {
        return SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.3),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                        decoration: const BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(26),
                          ),
                        ),
                        child: Column(
                          children: [
                            const Icon(
                              PhosphorIconsFill.gavel,
                              color: Colors.white,
                              size: 32,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'စောင့်ဆိုင်းချိန်ကျော်လွန်၍ Rider အော်ဒါပယ်ဖျက်သွားပါသည်',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'စုစုပေါင်း စောင့်ဆိုင်းခဲ့သည့်အချိန်: $waitedMinutes မိနစ် (သတ်မှတ်ချက်: $_riderWaitFineMinutes မိနစ်)',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        child: Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 16,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFFFCA5A5),
                                  width: 1.4,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'သတ်မှတ်ခံရသည့် ဒဏ်ကြေးပမာဏ (Late Pickup Fine)',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF991B1B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '฿$_riderWaitFineThb',
                                    style: GoogleFonts.poppins(
                                      fontSize: 36,
                                      fontWeight: FontWeight.w900,
                                      color: const Color(0xFFDC2626),
                                      height: 1.1,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'ဒဏ်ကြေးအကြိမ်ရေ (Strikes): ${_unpaidStrikesCount > 0 ? _unpaidStrikesCount : 1} / $_maxUnpaidPenaltyStrikes',
                                    style: GoogleFonts.poppins(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFB91C1C),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _isLalamoveDispatchLocked
                                  ? 'မပေးချေရသေးသော ဒဏ်ကြေး $_maxUnpaidPenaltyStrikes ကြိမ် ပြည့်သွားပါသဖြင့် Lalamove ခေါ်ယူခွင့် ယာယီပိတ်ထားပါသည်။ Admin ထံ ဆက်သွယ်ပါ သို့မဟုတ် ဆိုင်ပိုင် Rider ဖြင့် ပို့ဆောင်ပါ။'
                                  : 'နောက်အော်ဒါများတွင် အစားအသောက် ချက်ပြုတ်ပြီးစီးမှသာ Lalamove ခေါ်ယူပေးပါရန်။ ($_maxUnpaidPenaltyStrikes ကြိမ်ပြည့်ပါက Lalamove ခေါ်ယူခွင့် ယာယီပိတ်သိမ်းခံရပါမည်)',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.poppins(
                                fontSize: 11.5,
                                color: const Color(0xFF475569),
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextButton.icon(
                              onPressed: () {
                                Navigator.of(dialogCtx).pop();
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const DeliveryRulesPolicyPage(),
                                  ),
                                );
                              },
                              icon: const Icon(
                                PhosphorIconsRegular.scales,
                                size: 16,
                                color: AppColors.primary,
                              ),
                              label: Text(
                                'ဒဏ်ကြေးမှတ်တမ်း နှင့် စည်းကမ်းချက်များ ကြည့်ရန်',
                                style: GoogleFonts.poppins(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: PrimaryGradientButton(
                                onPressed: () => Navigator.of(dialogCtx).pop(),
                                borderRadius: 14,
                                gradient: AppColors.primaryGradient,
                                child: Center(
                                  child: Text(
                                    'သိရှိပါပြီ (OK, Understood)',
                                    style: GoogleFonts.poppins(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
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
            ),
          ),
        );
      },
    ).whenComplete(() {
      _isWaitPenaltyModalOpen = false;
    });
  }

  Widget _buildGrabDeliveringView(bool isDark) {
    final driverName = _driverName ??
        _currentOrder.riderName ??
        _safeTranslate('lalamove_driver', 'Lalamove Driver');
    final driverPhone = _driverPhone ?? _currentOrder.riderPhone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildDeliveryThemeHeader(
          isDark: isDark,
          title: _safeTranslate('order_out_for_delivery', 'Order Out for Delivery'),
          subtitle: _safeTranslate('courier_en_route_customer', 'Driver is en route to customer'),
          badgeLabel: _safeTranslate('status_delivering', 'Delivering'),
        ),
        const SizedBox(height: 12),
        _buildGrabDriverCard(
          isDark: isDark,
          driverName: driverName,
          driverPhone: driverPhone,
        ),
        const SizedBox(height: 10),
        _buildOrderSummaryAndHandoverCard(
          isDark: isDark,
          isDelivering: true,
          isArrived: false,
        ),
      ],
    );
  }

  void _confirmCancelSearch() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(PhosphorIconsFill.warningCircle, color: Color(0xFFEF4444), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _safeTranslate('stop_searching_title', 'Stop Searching?'),
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          _safeTranslate(
            'stop_searching_desc',
            'Are you sure you want to stop searching for a Lalamove driver? The driver search will be cancelled.',
          ),
          style: GoogleFonts.poppins(
            fontSize: 13,
            color: isDark ? Colors.white70 : const Color(0xFF64748B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              _safeTranslate('keep_searching', 'Keep Searching'),
              style: GoogleFonts.poppins(
                color: isDark ? Colors.white70 : const Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _handleCancelSearch();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            child: Text(
              _safeTranslate('stop_search', 'Stop Search'),
              style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleCancelSearch() async {
    _searchTimer?.cancel();
    _stateRevision++;
    _userCancelledSearch = true;
    _cancelledLalamoveOrderId = _currentOrder.lalamoveOrderId?.trim();
    setState(() {
      _lifecycleState = LalamoveLifecycleState.rejected;
      _driverName = null;
      _driverPhone = null;
      _driverPlate = null;
      _driverLat = null;
      _driverLng = null;
    });

    _syncMapStateToWebView();

    try {
      // 1. Cancel real Lalamove order on server / real Lalamove API
      final res = await OrderService().cancelDelivery(_currentOrder.id.toString());
      if (res['success'] == true && res['order'] is Map && mounted) {
        try {
          setState(() {
            _currentOrder = _currentOrder.mergeFromJson(
              Map<String, dynamic>.from(res['order'] as Map),
            );
            _cancelledLalamoveOrderId =
                _currentOrder.lalamoveOrderId?.trim() ?? _cancelledLalamoveOrderId;
            _lifecycleState = LalamoveLifecycleState.rejected;
          });
          _syncMapStateToWebView();
        } catch (_) {}
      } else if (res['success'] != true && _isSandbox) {
        // Fallback simulation webhook only when running in sandbox/simulation
        await ApiClient().dio.post(
          '/webhooks/lalamove/simulate',
          data: {
            'orderId': _currentOrder.id,
            'status': 'REJECTED',
          },
        );
      }
    } catch (_) {
      if (_isSandbox) {
        try {
          await ApiClient().dio.post(
            '/webhooks/lalamove/simulate',
            data: {
              'orderId': _currentOrder.id,
              'status': 'REJECTED',
            },
          );
        } catch (_) {}
      }
    }

    if (mounted) {
      AppDialog.showToast(
        context,
        _safeTranslate('driver_search_cancelled_toast', 'Driver search cancelled with Lalamove'),
        isError: false,
      );
    }
  }

  Future<void> _handleFindNewCourier() async {
    if (_isLalamoveDispatchLocked) {
      _showRiderWaitingPenaltyModal(waitedMinutes: _riderWaitFineMinutes + 1);
      return;
    }
    _stateRevision++;
    _userCancelledSearch = false;
    _cancelledLalamoveOrderId = null;
    setState(() {
      _lifecycleState = LalamoveLifecycleState.searching;
      _driverName = null;
      _driverPhone = null;
      _driverPlate = null;
      _driverLat = null;
      _driverLng = null;
      _searchSeconds = 0;
      _addedTipTotal = 0;
    });
    _startSearchTimerIfNeeded();
    _syncMapStateToWebView();

    try {
      final res = await OrderService().dispatchWithProvider(_currentOrder.id.toString(), provider: 'LALAMOVE');
      if (res['success'] == true) {
        if (res['order'] is Map && mounted) {
          try {
            setState(() {
              _currentOrder = _currentOrder.mergeFromJson(
                Map<String, dynamic>.from(res['order'] as Map),
              );
            });
          } catch (_) {}
        }
        if (mounted) {
          AppDialog.showToast(
            context,
            _safeTranslate('searching_lalamove_driver', 'Searching for Lalamove driver...'),
            isError: false,
          );
          await _pollOrderDetails(silent: true);
        }
      } else if (mounted) {
        setState(() {
          _lifecycleState = LalamoveLifecycleState.rejected;
        });
        _syncMapStateToWebView();
        AppDialog.showToast(
          context,
          res['message']?.toString() ??
              _safeTranslate('failed_dispatch_driver', 'Failed to dispatch Lalamove driver'),
          isError: true,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _lifecycleState = LalamoveLifecycleState.rejected;
        });
        _syncMapStateToWebView();
        AppDialog.showToast(
          context,
          'Could not connect to Lalamove service. Please try again.',
          isError: true,
        );
      }
    }
  }

  String _safeTranslate(String key, String fallback) {
    final t = AppLocalizations.of(context);
    final val = t?.translate(key);
    if (val != null && val.isNotEmpty && val != key) {
      return val;
    }
    final lang = LocalizationService.instance.localeNotifier.value.languageCode;
    if (lang == 'my') {
      switch (key) {
        case 'go_to_orders_tab':
        case 'go_to_order_dashboard':
          return 'အော်ဒါ Dashboard သို့ သွားမည်';
        case 'delivered':
          return 'ပို့ဆောင်ပြီး';
        case 'order_delivered_successfully':
          return 'အော်ဒါ အောင်မြင်စွာ ပို့ဆောင်ပြီးပါပြီ!';
        case 'package_safely_delivered':
          return 'ဝယ်ယူသူထံ ပစ္စည်း အောင်မြင်စွာ ပို့ဆောင်ပြီးပါပြီ။';
        case 'delivered_just_now':
          return 'ယခုလေးတင် ပို့ဆောင်ပြီးစီးခဲ့သည်';
        case 'order_number':
          return 'အော်ဒါ နံပါတ်';
        case 'delivery_fee':
          return 'ပို့ဆောင်ခ';
        case 'delivered_to':
          return 'လက်ခံသူ -';
        case 'finding_nearby_courier':
          return 'အနီးအနားရှိ Driver ကို ရှာဖွေနေသည်...';
        case 'courier_heading_to_store':
          return 'Driver ဆိုင်သို့ လာနေပါသည်';
        case 'courier_has_arrived':
          return 'Driver ဆိုင်ရှေ့ရောက်ရှိနေပါပြီ!';
        case 'waiting_at_store_pickup':
          return 'ဆိုင်အဝင်ပေါက်တွင် စောင့်ဆိုင်းနေပါသည်';
        case 'arriving_in_est':
          return 'ခန့်မှန်းခြေ ~၃ မိနစ်အတွင်း ရောက်ပါမည်';
        case 'order_out_for_delivery':
          return 'အော်ဒါ ပို့ဆောင်နေပါပြီ';
        case 'courier_en_route_customer':
          return 'Driver ဝယ်ယူသူထံ သွားနေပါသည်';
        case 'pickup_store':
          return 'ပစ္စည်းယူမည့်ဆိုင်';
        case 'order_prepared_ready_pickup':
          return 'အော်ဒါပြင်ဆင်ပြီး • ယူဆောင်ရန် အသင့်';
        case 'destination_dropoff':
          return 'ပို့ဆောင်ရမည့်လိပ်စာ';
        case 'motorcycle_express':
          return 'ဆိုင်ကယ် အမြန်ပို့ဆောင်မှု';
        case 'cancel_courier_search':
          return 'Driver ရှာဖွေမှု ရပ်တန့်မည်';
        case 'status_on_the_way':
          return 'လမ်းပေါ်တွင်';
        case 'status_at_store':
          return 'ဆိုင်ရောက်ပြီ';
        case 'status_delivering':
          return 'ပို့ဆောင်နေဆဲ';
        case 'elapsed_est_label':
          return 'စောင့်ဆိုင်းချိန်: {time} • ခန့်မှန်း: ~၂ မိနစ်';
        case 'stop_searching_title':
          return 'ရှာဖွေမှု ရပ်တန့်မည်လား?';
        case 'stop_searching_desc':
          return 'Lalamove Driver ရှာဖွေမှုကို ရပ်တန့်မည်မှာ သေချာပါသလား? Driver ရှာဖွေမှု ပယ်ဖျက်ခံရပါမည်။';
        case 'keep_searching':
          return 'ဆက်လက်ရှာဖွေမည်';
        case 'stop_search':
          return 'ရှာဖွေမှု ရပ်မည်';
        case 'driver_search_cancelled_toast':
          return 'Lalamove Driver ရှာဖွေမှု ပယ်ဖျက်ပြီးပါပြီ';
        case 'searching_lalamove_driver':
          return 'Lalamove Driver ရှာဖွေနေပါသည်...';
        case 'failed_dispatch_driver':
          return 'Lalamove Driver ခေါ်ယူမှု မအောင်မြင်ပါ';
        case 'driver_search_cancelled_title':
          return 'Driver ရှာဖွေမှု ပယ်ဖျက်ပြီးပါပြီ';
        case 'driver_search_cancelled_desc':
          return 'ရှာဖွေမှု ရပ်တန့်ပြီးပါပြီ။ Driver အသစ် ပြန်ရှာနိုင်သည် သို့မဟုတ် ဆိုင်ဝန်ထမ်းဖြင့် ပို့ဆောင်နိုင်ပါသည်။';
        case 'find_new_driver':
          return 'Driver အသစ်ရှာမည်';
        case 'shop_driver':
          return 'ဆိုင်ဝန်ထမ်း';
        case 'lalamove_driver':
          return 'Lalamove Driver';
        case 'order_no_label':
          return 'အော်ဒါနံပါတ်: ';
        case 'customer_label':
          return 'ဝယ်ယူသူ: ';
        case 'dropoff_label':
          return 'ပို့ဆောင်ရန်: ';
        case 'boost_rider_title':
          return 'စောင့်ရကြာနေပါသလား? Driver အမြန်ရအောင် Tip ထည့်ပါ';
        case 'boost_rider_desc':
          return 'အနီးအနားရှိ Driver များ အမြန်လက်ခံစေရန် အပိုဆုကြေး ထည့်နိုင်ပါသည်။';
        case 'boost_rider_active_title':
          return 'ဦးစားပေးအဆင့် - +฿{amount} အပိုဆုကြေး ထည့်ပြီးပါပြီ!';
        case 'boost_rider_active_desc':
          return 'ပို့ဆောင်ခ ပိုမိုမြှင့်တင်ပေးထားပြီး အနီးနားရှိ Driver များထံ ဦးစားပေး အချက်ပြထားပါသည်။';
        case 'boost_dialog_title':
          return 'Driver အပိုဆုကြေး (Tip) ထည့်မည်';
        case 'boost_dialog_body':
          return 'Lalamove Driver ထံသို့ ฿{amount} အပိုဆုကြေးပေးမည် သေချာပါသလား?\n\n• မိုးရွာချိန် သို့မဟုတ် ရုံးဆင်းချိန်များတွင် Driver အမြန်ဆုံး ရရှိစေပါသည်\n• အနီးနားရှိ Driver များထံ ဦးစားပေး အချက်ပြပါသည်\n• နေ့စဉ်ရောင်းရငွေ စာရင်းရှင်းတမ်းမှ နုတ်ယူရှင်းတမ်းထုတ်ပါမည်: ฿{amount}';
        case 'boost_tip_success':
          return 'Driver အပိုဆုကြေး ฿{amount} ထည့်ပြီးပါပြီ! (High Priority Matching)';
        case 'previous_driver_cancelled_retrying':
          return 'အရင် Driver ပယ်ဖျက်သွားပါသည် — Driver အသစ် ပြန်ရှာပေးနေပါသည်...';
        case 'cancel':
          return 'မလုပ်တော့ပါ';
      }
    } else if (lang == 'th') {
      switch (key) {
        case 'go_to_orders_tab':
        case 'go_to_order_dashboard':
          return 'ไปที่แดชบอร์ดออเดอร์';
        case 'delivered':
          return 'จัดส่งแล้ว';
        case 'order_delivered_successfully':
          return 'จัดส่งออเดอร์เรียบร้อยแล้ว!';
        case 'package_safely_delivered':
          return 'จัดส่งพัสดุถึงลูกค้าอย่างปลอดภัยแล้ว';
        case 'delivered_just_now':
          return 'เพิ่งจัดส่งสำเร็จเมื่อสักครู่';
        case 'order_number':
          return 'หมายเลขคำสั่งซื้อ';
        case 'delivery_fee':
          return 'ค่าจัดส่ง';
        case 'delivered_to':
          return 'จัดส่งถึง';
        case 'finding_nearby_courier':
          return 'กำลังค้นหาคนขับใกล้เคียง...';
        case 'courier_heading_to_store':
          return 'คนขับกำลังเดินทางมาที่ร้าน';
        case 'courier_has_arrived':
          return 'คนขับมาถึงร้านแล้ว!';
        case 'waiting_at_store_pickup':
          return 'กำลังรอรับออเดอร์ที่หน้าร้าน';
        case 'arriving_in_est':
          return 'จะถึงใน ~3 นาที';
        case 'order_out_for_delivery':
          return 'ออเดอร์กำลังถูกจัดส่ง';
        case 'courier_en_route_customer':
          return 'คนขับกำลังเดินทางไปส่งลูกค้า';
        case 'pickup_store':
          return 'จุดรับสินค้า';
        case 'order_prepared_ready_pickup':
          return 'เตรียมออเดอร์เสร็จแล้ว • พร้อมรับสินค้า';
        case 'destination_dropoff':
          return 'จุดส่งสินค้า';
        case 'motorcycle_express':
          return 'มอเตอร์ไซค์ส่งด่วน';
        case 'cancel_courier_search':
          return 'ยกเลิกการค้นหาคนขับ';
        case 'status_on_the_way':
          return 'กำลังมา';
        case 'status_at_store':
          return 'ถึงร้านแล้ว';
        case 'status_delivering':
          return 'กำลังจัดส่ง';
        case 'elapsed_est_label':
          return 'ผ่านไปแล้ว: {time} • ประมาณ: ~2 นาที';
        case 'stop_searching_title':
          return 'หยุดการค้นหาหรือไม่?';
        case 'stop_searching_desc':
          return 'คุณแน่ใจหรือไม่ว่าต้องการหยุดค้นหาคนขับ Lalamove? ระบบจะยกเลิกการค้นหาคนขับ';
        case 'keep_searching':
          return 'ค้นหาต่อไป';
        case 'stop_search':
          return 'หยุดค้นหา';
        case 'driver_search_cancelled_toast':
          return 'ยกเลิกการค้นหาคนขับกับ Lalamove แล้ว';
        case 'searching_lalamove_driver':
          return 'กำลังค้นหาคนขับ Lalamove...';
        case 'failed_dispatch_driver':
          return 'เรียกคนขับ Lalamove ไม่สำเร็จ';
        case 'driver_search_cancelled_title':
          return 'ยกเลิกการค้นหาคนขับแล้ว';
        case 'driver_search_cancelled_desc':
          return 'หยุดการค้นหาแล้ว คุณสามารถค้นหาคนขับใหม่หรือส่งด้วยคนขับของร้านได้';
        case 'find_new_driver':
          return 'ค้นหาคนขับใหม่';
        case 'shop_driver':
          return 'คนขับของร้าน';
        case 'lalamove_driver':
          return 'คนขับ Lalamove';
        case 'order_no_label':
          return 'หมายเลขออเดอร์: ';
        case 'customer_label':
          return 'ลูกค้า: ';
        case 'dropoff_label':
          return 'จุดส่ง: ';
        case 'boost_rider_title':
          return 'รอนานกว่าปกติ? เพิ่มทิปเร่งหาคนขับ';
        case 'boost_rider_desc':
          return 'เพิ่มทิปพิเศษเพื่อดึงดูดคนขับใกล้เคียงให้รับงานเร็วขึ้น';
        case 'boost_rider_active_title':
          return 'งานด่วนพิเศษ: เพิ่มทิป +฿{amount} แล้ว!';
        case 'boost_rider_active_desc':
          return 'ระบบกำลังกระจายงานพร้อมค่าตอบแทนพิเศษให้คนขับใกล้เคียง';
        case 'boost_dialog_title':
          return 'เพิ่มทิปคนขับ (เร่งหาคนขับ)';
        case 'boost_dialog_body':
          return 'ต้องการเพิ่มทิป ฿{amount} ให้คนขับ Lalamove หรือไม่?\n\n• ช่วยให้คนขับรับงานทันทีในช่วงฝนตกหรือชั่วโมงเร่งด่วน\n• ระบบจะแจ้งเตือนงานด่วนพิเศษไปยังคนขับบริเวณใกล้เคียง\n• หักออกจากยอดตัดจ่ายประจำวันของร้านค้า: ฿{amount}';
        case 'boost_tip_success':
          return 'เพิ่มทิป ฿{amount} สำเร็จ! เร่งค้นหาคนขับเป็นพิเศษ';
        case 'previous_driver_cancelled_retrying':
          return 'คนขับก่อนหน้ายกเลิกงาน — กำลังค้นหาคนขับใหม่...';
        case 'cancel':
          return 'ยกเลิก';
      }
    }
    return fallback;
  }

  void _finishAndReturnToOrdersTab() {
    HapticFeedback.lightImpact();
    Navigator.of(context).popUntil((route) => route.isFirst);
    OrdersTabNavigation.returnToOrdersTab?.call('DASHBOARD');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // FULL-SCREEN CELEBRATORY DELIVERED VIEW (NO MAP VIEW, PRIMARY GRADIENT THEME)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildDeliveredFullScreenView(bool isDark) {
    final pickupCode = _pickupCode;
    final shortOrderNo = _formatShortOrderNo(pickupCode);
    final customerName = _currentOrder.customerName.isNotEmpty
        ? _currentOrder.customerName
        : 'Customer';
    final customerAvatar = _currentOrder.customerAvatar;
    final custAddress = _currentOrder.deliveryAddressDetail.isNotEmpty
        ? _currentOrder.deliveryAddressDetail
        : (_currentOrder.customerAddress ?? '');
    final driverName = _driverName ??
        _currentOrder.riderName ??
        _safeTranslate('lalamove_driver', 'Lalamove Driver');
    final cleanDriverName = driverName.replaceAll('🛵', '').trim();
    final vehiclePlate = _driverPlate ?? ((_currentOrder.vehicleNo != null && _currentOrder.vehicleNo!.trim().isNotEmpty)
        ? _currentOrder.vehicleNo!.trim()
        : 'Express');
    final deliveryFee = _currentOrder.deliveryFee.toStringAsFixed(2);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _finishAndReturnToOrdersTab();
      },
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        body: SafeArea(
          child: Column(
            children: [
              // Top Minimalist App Bar with Close Button
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _finishAndReturnToOrdersTab,
                      child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        PhosphorIconsBold.x,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        size: 20,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFED3973).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0xFFED3973).withValues(alpha: 0.25),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFFED3973),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _safeTranslate('delivered', 'Delivered'),
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFED3973),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Content
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: Column(
                  children: [
                    const SizedBox(height: 10),

                    // 1. Beautiful Animated Success Hero Icon in Primary Gradient Theme
                    const _AnimatedDeliverySuccessIcon(),

                    const SizedBox(height: 22),

                    // 2. Headline & Subtitle with Primary Gradient Accent
                    ShaderMask(
                      blendMode: BlendMode.srcIn,
                      shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                        Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                      ),
                      child: Text(
                        _safeTranslate('order_delivered_successfully', 'Order Delivered Successfully!'),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _safeTranslate('package_safely_delivered', 'Package was safely delivered to customer.'),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.white70 : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Delivery Verified Timestamp Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            PhosphorIconsRegular.checkCircle,
                            size: 15,
                            color: Color(0xFFED3973),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _safeTranslate('delivered_just_now', 'Delivered Just Now'),
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    // 3. Receipt & Delivery Verification Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Order Header Row
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFED3973).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  PhosphorIconsFill.receipt,
                                  color: Color(0xFFED3973),
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _safeTranslate('order_number', 'Order Number'),
                                    style: GoogleFonts.poppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Text(
                                        shortOrderNo,
                                        style: GoogleFonts.poppins(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      GestureDetector(
                                        onTap: () {
                                          Clipboard.setData(ClipboardData(text: pickupCode));
                                          AppDialog.showToast(context, 'Order No copied: $pickupCode');
                                        },
                                        child: const Icon(
                                          PhosphorIconsRegular.copy,
                                          size: 15,
                                          color: Color(0xFFED3973),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Spacer(),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    _safeTranslate('delivery_fee', 'Delivery Fee'),
                                    style: GoogleFonts.poppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                  ShaderMask(
                                    blendMode: BlendMode.srcIn,
                                    shaderCallback: (bounds) => AppColors.primaryGradient.createShader(
                                      Rect.fromLTWH(0, 0, bounds.width, bounds.height),
                                    ),
                                    child: Text(
                                      '฿$deliveryFee',
                                      style: GoogleFonts.poppins(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),

                          Divider(
                            height: 24,
                            thickness: 0.7,
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),

                          // Customer Destination Row
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFED3973).withValues(alpha: 0.12),
                                ),
                                child: ClipOval(
                                  child: (customerAvatar != null && customerAvatar.trim().isNotEmpty)
                                      ? Image.network(
                                          customerAvatar,
                                          width: 38,
                                          height: 38,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Center(
                                            child: Icon(
                                              PhosphorIconsFill.user,
                                              size: 18,
                                              color: Color(0xFFED3973),
                                            ),
                                          ),
                                        )
                                      : const Center(
                                          child: Icon(
                                            PhosphorIconsFill.user,
                                            size: 18,
                                            color: Color(0xFFED3973),
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          PhosphorIconsFill.mapPin,
                                          color: Color(0xFFED3973),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${_safeTranslate('delivered_to', 'Delivered to')} $customerName',
                                          style: GoogleFonts.poppins(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      custAddress.isNotEmpty ? custAddress : 'Destination address verified',
                                      style: GoogleFonts.poppins(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w400,
                                        height: 1.35,
                                        color: isDark ? Colors.white60 : const Color(0xFF64748B),
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          Divider(
                            height: 24,
                            thickness: 0.7,
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),

                          // Courier Row with Pink Moped Courier Avatar & Powered by Lalamove Branding
                          Row(
                            children: [
                              _buildFallbackDriverIcon(isDark),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            cleanDriverName.isNotEmpty
                                                ? '$cleanDriverName 🛵'
                                                : '${_safeTranslate('lalamove_driver', 'Lalamove Driver')} 🛵',
                                            style: GoogleFonts.poppins(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (vehiclePlate.isNotEmpty && vehiclePlate != 'Express') ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              vehiclePlate,
                                              style: GoogleFonts.poppins(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: isDark ? Colors.white70 : const Color(0xFF475569),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    _buildPoweredByLalamoveBadge(
                                      isDark,
                                      logoHeight: 18,
                                      fontSize: 11.5,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),

            // Pinned Bottom Action Button with Adjusted Modern UI
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                MediaQuery.of(context).padding.bottom + 16,
              ),
              child: _buildAdjustedDoneButton(context),
            ),
          ],
        ),
      ),
    ),
  );
  }

  // ── ADJUSTED GO TO ORDERS TAB BUTTON UI ──
  Widget _buildAdjustedDoneButton(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 54,
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFED3973).withValues(alpha: 0.38),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _finishAndReturnToOrdersTab,
          borderRadius: BorderRadius.circular(18),
          splashColor: Colors.white24,
          highlightColor: Colors.white10,
          child: Center(
            child: Text(
              _safeTranslate('go_to_order_dashboard', 'Go to Order Dashboard'),
              style: GoogleFonts.poppins(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRejectedStateCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFEE2E2)),
          ),
          child: Row(
            children: [
              const Icon(PhosphorIconsFill.xCircle, color: Color(0xFFEF4444), size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _safeTranslate('driver_search_cancelled_title', 'Driver search cancelled'),
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _safeTranslate(
                        'driver_search_cancelled_desc',
                        'Search stopped. You can find a new driver or deliver via shop driver.',
                      ),
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: const Color(0xFFB91C1C),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _handleFindNewCourier(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Center(
                        child: Text(
                          _safeTranslate('find_new_driver', 'Find New Driver'),
                          style: GoogleFonts.poppins(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  side: BorderSide(color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: Text(
                  _safeTranslate('shop_driver', 'Shop Driver'),
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════
// ANIMATED SUCCESS ICON IN PRIMARY GRADIENT THEME (NO GREEN THEME)
// ══════════════════════════════════════════════════════════════════════════
class _AnimatedDeliverySuccessIcon extends StatefulWidget {
  const _AnimatedDeliverySuccessIcon();

  @override
  State<_AnimatedDeliverySuccessIcon> createState() => _AnimatedDeliverySuccessIconState();
}

class _AnimatedDeliverySuccessIconState extends State<_AnimatedDeliverySuccessIcon>
    with TickerProviderStateMixin {
  late AnimationController _entranceController;
  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _pulseAnimation;
  late Animation<double> _ripple1Animation;
  late Animation<double> _ripple2Animation;

  @override
  void initState() {
    super.initState();
    // 1. Spring-like bounce entrance
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _scaleAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Curves.elasticOut,
      ),
    );

    // 2. Continuous breathing & radiating ripple
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _pulseAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: Curves.easeInOut,
      ),
    );

    _ripple1Animation = Tween<double>(begin: 0.7, end: 1.45).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: const Interval(0.0, 0.85, curve: Curves.easeOut),
      ),
    );

    _ripple2Animation = Tween<double>(begin: 0.7, end: 1.6).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: const Interval(0.2, 1.0, curve: Curves.easeOut),
      ),
    );

    _entranceController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 180,
      height: 180,
      child: AnimatedBuilder(
        animation: Listenable.merge([_entranceController, _pulseController]),
        builder: (context, child) {
          final entranceScale = _scaleAnimation.value;
          final pulse = _pulseAnimation.value;
          final ripple1Progress = _ripple1Animation.value;
          final ripple2Progress = _ripple2Animation.value;
          final ripple1Opacity = ((1.45 - ripple1Progress) / (1.45 - 0.7)).clamp(0.0, 1.0) * 0.45;
          final ripple2Opacity = ((1.6 - ripple2Progress) / (1.6 - 0.7)).clamp(0.0, 1.0) * 0.30;

          return Stack(
            alignment: Alignment.center,
            children: [
              // Outer Ripple 2 (Primary Gradient Hue)
              Transform.scale(
                scale: entranceScale * ripple2Progress,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFED3973).withValues(alpha: ripple2Opacity * 0.4),
                    border: Border.all(
                      color: const Color(0xFFED3973).withValues(alpha: ripple2Opacity),
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              // Outer Ripple 1 (Amber / Gold Accent Hue)
              Transform.scale(
                scale: entranceScale * ripple1Progress,
                child: Container(
                  width: 95,
                  height: 95,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFED3973).withValues(alpha: ripple1Opacity * 0.5),
                    border: Border.all(
                      color: const Color(0xFFEFA240).withValues(alpha: ripple1Opacity),
                      width: 2,
                    ),
                  ),
                ),
              ),

              // Soft Glow Backdrop
              Transform.scale(
                scale: entranceScale * pulse,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFED3973).withValues(alpha: 0.18),
                  ),
                ),
              ),

              // Floating Sparkle Chips (Primary Gradient Accent)
              Positioned(
                top: 18,
                right: 32,
                child: Transform.scale(
                  scale: entranceScale * (pulse * 0.9),
                  child: const Icon(
                    PhosphorIconsFill.sparkle,
                    color: Color(0xFFEFA240),
                    size: 20,
                  ),
                ),
              ),
              Positioned(
                bottom: 24,
                left: 28,
                child: Transform.scale(
                  scale: entranceScale * (1.1 / pulse),
                  child: const Icon(
                    PhosphorIconsFill.sparkle,
                    color: Color(0xFFED3973),
                    size: 16,
                  ),
                ),
              ),
              Positioned(
                top: 36,
                left: 36,
                child: Transform.scale(
                  scale: entranceScale,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEFA240),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 32,
                right: 36,
                child: Transform.scale(
                  scale: entranceScale,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFED3973),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),

              // Center Primary Gradient Success Checkmark Circle
              Transform.scale(
                scale: entranceScale * pulse,
                child: Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.primaryGradient,
                    border: Border.all(
                      color: Colors.white,
                      width: 4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFED3973).withValues(alpha: 0.48),
                        blurRadius: 26,
                        spreadRadius: 2,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      PhosphorIconsBold.check,
                      color: Colors.white,
                      size: 42,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════
// 2-SEGMENT ANIMATED PRIMARY GRADIENT PROGRESS BAR (PICKUP -> DELIVERING)
// ══════════════════════════════════════════════════════════════════════════
class _DualSegmentProgressBar extends StatefulWidget {
  final LalamoveLifecycleState state;
  final bool isDark;

  const _DualSegmentProgressBar({
    required this.state,
    required this.isDark,
  });

  @override
  State<_DualSegmentProgressBar> createState() => _DualSegmentProgressBarState();
}

class _DualSegmentProgressBarState extends State<_DualSegmentProgressBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildSegment({
    required bool filled,
    required bool animating,
    required double phaseStart,
    required double phaseEnd,
  }) {
    final trackColor = widget.isDark
        ? const Color(0xFF334155)
        : const Color(0xFFFCE7F3);

    return Expanded(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Container(
          height: 4,
          color: trackColor,
          child: filled
              ? Container(
                  decoration: const BoxDecoration(
                    gradient: AppColors.primaryGradient,
                  ),
                )
              : animating
                  ? LayoutBuilder(
                      builder: (context, constraints) {
                        final totalW = constraints.maxWidth;
                        final pulseW = totalW * 0.62;
                        return AnimatedBuilder(
                          animation: _controller,
                          builder: (_, __) {
                            final raw = _controller.value;
                            final span = phaseEnd - phaseStart;
                            final normalized = span > 0
                                ? ((raw - phaseStart) / span)
                                : raw;
                            if (normalized <= 0.0 || normalized >= 1.0) {
                              return const SizedBox.shrink();
                            }
                            final t = Curves.easeInOut.transform(normalized);
                            final left = -pulseW + (totalW + pulseW) * t;
                            return Stack(
                              children: [
                                Positioned(
                                  left: left,
                                  top: 0,
                                  bottom: 0,
                                  width: pulseW,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: AppColors.primaryGradient,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    )
                  : const SizedBox.shrink(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool step1Filled =
        widget.state == LalamoveLifecycleState.pickedUp ||
        widget.state == LalamoveLifecycleState.delivered;
    final bool step1Animating =
        widget.state == LalamoveLifecycleState.searching ||
        widget.state == LalamoveLifecycleState.accepted ||
        widget.state == LalamoveLifecycleState.arrived;
    final bool step2Filled = widget.state == LalamoveLifecycleState.delivered;
    final bool step2Animating =
        widget.state == LalamoveLifecycleState.searching ||
        widget.state == LalamoveLifecycleState.accepted ||
        widget.state == LalamoveLifecycleState.arrived ||
        widget.state == LalamoveLifecycleState.pickedUp;
    final bool isDualRelay = step1Animating && step2Animating;

    return Row(
      children: [
        _buildSegment(
          filled: step1Filled,
          animating: step1Animating,
          phaseStart: 0.0,
          phaseEnd: isDualRelay ? 0.65 : 1.0,
        ),
        const SizedBox(width: 6),
        _buildSegment(
          filled: step2Filled,
          animating: step2Animating,
          phaseStart: isDualRelay ? 0.35 : 0.0,
          phaseEnd: 1.0,
        ),
      ],
    );
  }
}
