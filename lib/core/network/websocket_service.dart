import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';
import 'package:my_shop/features/auth/data/services/auth_service.dart';
import 'package:my_shop/core/auth/jwt_utils.dart';
import 'package:my_shop/core/config/env_config.dart';
import 'package:my_shop/core/data/services/storage_service.dart';
import 'package:my_shop/core/utils/app_logger.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/features/printer/data/services/printer_storage_service.dart';
import 'package:my_shop/core/network/websocket_visibility_helper.dart'
    if (dart.library.html) 'package:my_shop/core/network/websocket_visibility_helper_web.dart';

class WebSocketService {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  StompClient? _stompClient;
  bool get isConnected => _stompClient?.connected ?? false;

  final ValueNotifier<bool> connectionStatus = ValueNotifier<bool>(false);

  final StreamController<Map<String, dynamic>> _orderUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get orderUpdates =>
      _orderUpdateController.stream;

  final StreamController<Map<String, dynamic>> _chatUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Realtime chat events for the current shop: `CHAT_MESSAGE`,
  /// `CHAT_MESSAGE_EDIT`, `CHAT_MESSAGE_DELETE`.
  Stream<Map<String, dynamic>> get chatUpdates =>
      _chatUpdateController.stream;

  final StreamController<Map<String, dynamic>> _menuUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Public menu structure / availability / publish updates for shops.
  Stream<Map<String, dynamic>> get menuUpdates =>
      _menuUpdateController.stream;

  final StreamController<Map<String, dynamic>> _broadcastUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Realtime broadcast events (system announcements, USERS/ALL, SINGLE_SHOP)
  Stream<Map<String, dynamic>> get broadcastUpdates =>
      _broadcastUpdateController.stream;

  final StreamController<Map<String, dynamic>> _callUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Incoming call signaling events on `/topic/shop/{shopId}/call`.
  /// Emits CALL_INCOMING, CALL_OFFER, CALL_ICE, CALL_END events.
  Stream<Map<String, dynamic>> get callUpdates => _callUpdateController.stream;

  bool _isConnecting = false;
  bool _shouldReconnect = true;
  int _reconnectAttempts = 0;
  // No hard cap — always keep trying with a max 60-second delay ceiling.
  Timer? _reconnectTimer;
  int? _subscribedShopId;
  bool _visibilityListenerSetUp = false;

  /// Normalises a STOMP frame body: strips the `\0` terminator and trims, so
  /// `json.decode` never chokes on the trailing null some brokers append.
  String? _frameBody(StompFrame frame) {
    final raw = frame.body;
    if (raw == null || raw.isEmpty) return null;
    final cleaned = raw.replaceAll('\u0000', '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  /// Set up a one-time web visibility listener so the socket reconnects
  /// automatically whenever the user switches back to the PWA tab.
  void _setupVisibilityListenerOnce() {
    if (!kIsWeb || _visibilityListenerSetUp) return;
    _visibilityListenerSetUp = true;
    WebSocketVisibilityHelper.registerVisibilityListener(() {
      AppLogger.realtime('[WS] Tab became visible — reconnecting');
      _reconnectAttempts = 0; // Reset so we get the full retry budget.
      connect(force: true);
    });
  }

  Future<void> connect({bool force = false}) async {
    if (_isConnecting) return; // Already connecting, ignore concurrent requests
    if (isConnected && !force) return;

    // We've decided to (re)connect — re-enable auto-reconnect and cancel any
    // pending retry so a stale timer can't tear down the fresh connection.
    _shouldReconnect = true;
    _reconnectTimer?.cancel();

    if (_stompClient != null) {
      if (force || !isConnected) {
        try {
          _stompClient?.deactivate();
        } catch (_) {}
        _stompClient = null;
        _subscribedShopId = null;
        // deactivate() above may have fired onDisconnect → _scheduleReconnect;
        // drop that timer since we're about to connect immediately.
        _reconnectTimer?.cancel();
      } else {
        _stompClient?.activate();
        return;
      }
    }

    _isConnecting = true;
    AppLogger.realtime('[WS] Connecting to ${EnvConfig.wsUrl}');

    String? token = await AuthService.instance.getAccessToken();
    final connectShopId = await StorageService.instance.getSelectedShopId();
    if (token == null || token.isEmpty) {
      _isConnecting = false;
      _reconnectAttempts = 0;
      AppLogger.realtime('[WS] Connection aborted: no access token');
      return;
    }

    // Proactively refresh if the token is expired or about to expire
    if (JwtUtils.isExpired(token, offsetSeconds: 30)) {
      AppLogger.realtime('[WS] Token expired — refreshing before connect');
      await AuthService.instance.performRefresh(ApiClient().dio);
      // performRefresh handles logout + storage clear if refresh also fails
      final fresh = await AuthService.instance.getAccessToken();
      if (fresh == null || fresh.isEmpty) {
        _isConnecting = false;
        _reconnectAttempts = 0;
        AppLogger.realtime('[WS] Connection aborted: token refresh failed');
        return;
      }
      token = fresh;
    }

    _stompClient = StompClient(
      config: StompConfig(
        url: EnvConfig.wsUrl,
        onConnect: onConnect,
        beforeConnect: () async {},
        onWebSocketError: (dynamic error) {
          _isConnecting = false;
          connectionStatus.value = false;
          AppLogger.realtime('[WS] WebSocket error: $error');
          _scheduleReconnect();
        },
        onWebSocketDone: () {
          _isConnecting = false;
          connectionStatus.value = false;
          AppLogger.realtime('[WS] WebSocket connection closed');
          _scheduleReconnect();
        },
        onDebugMessage: (String message) {
          if (kDebugMode) {
            AppLogger.realtime('[WS] $message');
          }
        },
        stompConnectHeaders: {
          'Authorization': 'Bearer $token',
          if (connectShopId != null) 'X-Shop-Id': connectShopId.toString(),
        },
        onStompError: (frame) =>
            AppLogger.realtime('[WS] STOMP error: ${frame.body}'),
        onDisconnect: (frame) {
          connectionStatus.value = false;
          AppLogger.realtime('[WS] Disconnected');
          _scheduleReconnect();
        },
        heartbeatOutgoing: const Duration(milliseconds: 10000),
        heartbeatIncoming: const Duration(milliseconds: 10000),
        reconnectDelay: const Duration(seconds: 3),
      ),
    );

    _stompClient?.activate();
  }

  void _scheduleReconnect() {
    if (!_shouldReconnect) return;
    if (_isConnecting) return; // Already trying to connect

    _reconnectAttempts++;
    // Cap delay at 60 seconds so the app never waits too long on mobile.
    final baseSeconds = _reconnectAttempts < 10 ? _reconnectAttempts * 2 : 60;
    final jitterSeconds = Random().nextInt(4); // 0–3 s random jitter
    final delay = Duration(seconds: baseSeconds + jitterSeconds);

    AppLogger.realtime(
      '[WS] Scheduling reconnection in ${delay.inSeconds}s '
      '(attempt $_reconnectAttempts — unlimited retries)',
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (_shouldReconnect && !_isConnecting) {
        connect(force: true);
      }
    });
  }

  Future<void> onConnect(dynamic frame) async {
    _isConnecting = false;
    _reconnectAttempts = 0;
    connectionStatus.value = true;
    _setupVisibilityListenerOnce(); // Register web tab-visible → reconnect (once only).
    AppLogger.realtime('[WS] Connected successfully');

    final token = await AuthService.instance.getAccessToken();
    final shopId = await StorageService.instance.getSelectedShopId();
    final headers = {
      if (token != null) 'Authorization': 'Bearer $token',
      if (shopId != null) 'X-Shop-Id': shopId.toString(),
    };

    _stompClient?.subscribe(
      destination: '/topic/shop-menu-updates',
      headers: {...headers, 'receipt': 'rcpt-shop-menu-updates'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          final String type = raw['type'] ?? 'UNKNOWN';
          if (type != 'MENU_UPDATE') return;

          AppLogger.realtime(
            '[WS] MENU_UPDATE shopId=${raw['shopId']} '
            'reason=${raw['reason']} item=${raw['menuItemId']}',
          );
          _menuUpdateController.add(raw);
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing menu update: $e');
        }
      },
    );
    AppLogger.realtime('[WS] Subscribed to /topic/shop-menu-updates');

    if (shopId == null) {
      AppLogger.realtime('[WS] No shop selected — skipping shop topic subscriptions');
      return;
    }

    _subscribedShopId = shopId;
    final orderDestination = '/topic/shop/$shopId/orders';

    _stompClient?.subscribe(
      destination: orderDestination,
      headers: {...headers, 'receipt': 'rcpt-shop-orders'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          final String type = raw['type'] ?? 'UNKNOWN';

          if (type == 'PRINTER_CONFIG_UPDATED') {
            AppLogger.realtime('[WS] PRINTER_CONFIG_UPDATED received from backend');
            final bool isFeatureEnabled = raw['isFeatureEnabled'] != false;
            final List rawPrinters = raw['printers'] as List? ?? [];
            PrinterStorageService.instance.updateFromWebSocket(
              isFeatureEnabled: isFeatureEnabled,
              rawPrinters: rawPrinters,
            );
            return;
          }

          if (type == 'NEW_ORDER' ||
              type == 'ORDER_UPDATE' ||
              type == 'ORDER_STATUS' ||
              type == 'ORDER_CANCELED' ||
              type == 'ORDER_CANCELLED' ||
              type == 'ORDER_ACKNOWLEDGED' ||
              type == 'PAYMENT_REMINDER') {
            final String orderId = raw['orderId']?.toString() ?? 'unknown';
            final String status =
                raw['order']?['status'] ?? raw['status'] ?? 'unknown';

            AppLogger.realtime('[WS] $type | order=$orderId | status=$status');
            _orderUpdateController.add(raw);
          }
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing order update: $e');
        }
      },
    );

    AppLogger.realtime('[WS] Subscribed to $orderDestination');

    // ──────────────────────────────────────────
    // Broadcasts Setup
    // ──────────────────────────────────────────

    _stompClient?.subscribe(
      destination: '/topic/broadcasts/shop-admins',
      headers: {...headers, 'receipt': 'rcpt-shop-admins-broadcasts'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          if (raw['type'] == 'BROADCAST') {
            AppLogger.realtime('[WS] BROADCAST shop-admins | ${raw['id']}');
            _broadcastUpdateController.add(raw);
          }
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing broadcast update: $e');
        }
      },
    );
    AppLogger.realtime('[WS] Subscribed to /topic/broadcasts/shop-admins');

    final broadcastDestination = '/topic/shop/$shopId/broadcasts';
    _stompClient?.subscribe(
      destination: broadcastDestination,
      headers: {...headers, 'receipt': 'rcpt-shop-broadcasts'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          if (raw['type'] == 'BROADCAST') {
            AppLogger.realtime('[WS] BROADCAST single-shop | ${raw['id']}');
            _broadcastUpdateController.add(raw);
          }
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing broadcast update: $e');
        }
      },
    );
    AppLogger.realtime('[WS] Subscribed to $broadcastDestination');

    final chatDestination = '/topic/shop/$shopId/chat';

    _stompClient?.subscribe(
      destination: chatDestination,
      headers: {...headers, 'receipt': 'rcpt-shop-chat'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          final String type = raw['type'] ?? 'UNKNOWN';

          if (type == 'CHAT_MESSAGE' ||
              type == 'CHAT_MESSAGE_EDIT' ||
              type == 'CHAT_MESSAGE_DELETE' ||
              type == 'CONVERSATION_READ') {
            AppLogger.realtime(
              '[WS] $type | conversation=${raw['conversationId']}',
            );
            _chatUpdateController.add(raw);
          }
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing chat update: $e');
        }
      },
    );

    AppLogger.realtime('[WS] Subscribed to $chatDestination');

    // ──────────────────────────────────────────
    // Call Signaling Setup
    // ──────────────────────────────────────────
    final callDestination = '/topic/shop/$shopId/call';
    _stompClient?.subscribe(
      destination: callDestination,
      headers: {...headers, 'receipt': 'rcpt-shop-call'},
      callback: (StompFrame frame) {
        final body = _frameBody(frame);
        if (body == null) return;
        try {
          final Map<String, dynamic> raw = json.decode(body);
          AppLogger.realtime('[WS] CALL event: ${raw['type']}');
          _callUpdateController.add(raw);
        } catch (e) {
          AppLogger.realtime('[WS] Error parsing call event: $e');
        }
      },
    );
    AppLogger.realtime('[WS] Subscribed to $callDestination');
  }

  /// Re-subscribe when the user switches shops.
  Future<void> resubscribeForShop() async {
    if (!isConnected) {
      await connect(force: true);
      return;
    }
    final shopId = await StorageService.instance.getSelectedShopId();
    if (shopId != null && shopId != _subscribedShopId) {
      disconnect();
      await Future.delayed(const Duration(milliseconds: 300));
      // FIX: await the reconnect so callers know when subscriptions are live.
      await connect(force: true);
    }
  }

  void disconnect() {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _stompClient?.deactivate();
    _stompClient = null;
    _subscribedShopId = null;
    connectionStatus.value = false;
  }

  void enableReconnect() {
    _shouldReconnect = true;
  }
}
