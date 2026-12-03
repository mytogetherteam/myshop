import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/network/websocket_service.dart';
import 'package:my_shop/core/notifications/notification_service.dart';
import 'package:permission_handler/permission_handler.dart';

/// Manages a WebRTC voice call from the SHOP side.
/// Supports two directions:
///   - Answerer (user-to-shop): user calls shop, shop answers.
///   - Offerer (shop-to-user): shop calls user, user answers.
class ShopCallSession {
  ShopCallSession._() {
    _listenCallKitEvents();
    _listenToNativeCallChannel();
  }

  static final ShopCallSession _instance = ShopCallSession._();
  factory ShopCallSession() => _instance;

  static const List<Map<String, dynamic>> _defaultIceServers = [
    {'urls': 'stun:stun.relay.metered.ca:80'},
    {'urls': 'stun:stun.l.google.com:19302'},
    {
      'urls': 'turn:sg.relay.metered.ca:80',
      'username': '1d85318ad9c95e3aa7c2a929',
      'credential': 'NSOr459yCOf4CMap',
    },
    {
      'urls': 'turn:sg.relay.metered.ca:80?transport=tcp',
      'username': '1d85318ad9c95e3aa7c2a929',
      'credential': 'NSOr459yCOf4CMap',
    },
    {
      'urls': 'turn:sg.relay.metered.ca:443',
      'username': '1d85318ad9c95e3aa7c2a929',
      'credential': 'NSOr459yCOf4CMap',
    },
    {
      'urls': 'turns:sg.relay.metered.ca:443?transport=tcp',
      'username': '1d85318ad9c95e3aa7c2a929',
      'credential': 'NSOr459yCOf4CMap',
    },
  ];

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  StreamSubscription<Map<String, dynamic>>? _callSub;

  // Serialize incoming STOMP signaling events so OFFER/ANSWER complete before ICE adds
  Future<void> _signalChain = Future<void>.value();
  final List<RTCIceCandidate> _pendingRemoteCandidates = <RTCIceCandidate>[];
  bool _remoteDescriptionSet = false;
  String? _pendingRemoteOfferSdp;
  final Set<String> _ignoringCallKitEndIds = <String>{};

  // Notifiers for UI
  final ValueNotifier<ShopCallState> state = ValueNotifier(ShopCallState.idle);
  final ValueNotifier<bool> isMuted = ValueNotifier(false);
  final ValueNotifier<bool> isSpeakerOn = ValueNotifier(false);

  // Call info
  String? _currentCallId;
  String? _callerName;
  String? _callerImageUrl;
  String? _customerName;
  String? _customerImageUrl;
  String? _direction; // 'incoming' | 'outgoing'
  Timer? _ringTimeout;
  Timer? _reconnectTimer;
  bool _isAccepting = false;
  bool _isCleaningUp = false;

  DateTime? connectedAt;
  String? lastErrorMessage;

  String? _pendingOSNavCallId;
  String? _pendingOSNavCallerName;
  String? _pendingOSNavCallerImageUrl;
  void Function(String callId, String callerName, String? callerImageUrl)?
      _onCallAcceptedFromOS;

  set onCallAcceptedFromOS(
    void Function(String callId, String callerName, String? callerImageUrl)?
        handler,
  ) {
    _onCallAcceptedFromOS = handler;
    if (handler != null && _pendingOSNavCallId != null) {
      final callId = _pendingOSNavCallId!;
      final callerName = _pendingOSNavCallerName ?? _callerName ?? 'Customer';
      final imageUrl = _pendingOSNavCallerImageUrl ?? _callerImageUrl;
      _pendingOSNavCallId = null;
      _pendingOSNavCallerName = null;
      _pendingOSNavCallerImageUrl = null;
      handler(callId, callerName, imageUrl);
    }
  }

  void Function(String callId, String callerName, String? callerImageUrl)?
      get onCallAcceptedFromOS => _onCallAcceptedFromOS;

  void Function(String callId, String customerName, String? customerImageUrl)?
      onOutgoingCallAccepted;
  void Function()? onOutgoingCallEnded;
  void Function(String callId, String callerName, String? callerImageUrl)?
      onShowIncomingScreen;

  final Dio _dio = ApiClient().dio;

  static const MethodChannel _activeCallChannel =
      MethodChannel('com.mytogether/active_call');

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _listenToNativeCallChannel() {
    if (!_isAndroid) return;
    _activeCallChannel.setMethodCallHandler((call) async {
      if (call.method == 'endCallFromNotification') {
        await endCall();
      }
    });
  }

  void _startActiveCallNotification(String displayName) {
    if (!_isAndroid) return;
    unawaited(
      _activeCallChannel.invokeMethod('start', {
        'callerName': displayName,
        'baseTime': 0,
      }).catchError((e) {
        debugPrint('[ShopCallSession] ActiveCallService start ignored: $e');
      }),
    );
  }

  void _stopActiveCallNotification() {
    if (!_isAndroid) return;
    unawaited(
      _activeCallChannel.invokeMethod('stop').catchError((e) {
        debugPrint('[ShopCallSession] ActiveCallService stop ignored: $e');
      }),
    );
  }

  void _triggerOSNavigation(
    String callId,
    String callerName,
    String? callerImageUrl,
  ) {
    final handler = _onCallAcceptedFromOS;
    if (handler != null) {
      handler(callId, callerName, callerImageUrl);
    } else {
      _pendingOSNavCallId = callId;
      _pendingOSNavCallerName = callerName;
      _pendingOSNavCallerImageUrl = callerImageUrl;
    }
  }

  /// Call this once when the shop app starts to listen for call events.
  void startListening() {
    _callSub?.cancel();
    _callSub = WebSocketService().callUpdates.listen((event) {
      _signalChain = _signalChain
          .then((_) => _handleCallEvent(event))
          .catchError((e) {
        debugPrint('[ShopCallSession] Signal handling error: $e');
      });
    });
  }

  void stopListening() {
    _callSub?.cancel();
    _callSub = null;
  }

  /// Checks whether CallKit already has an accepted or ringing call from a cold start.
  Future<void> checkAndRestoreActiveCall() async {
    if (kIsWeb) return;
    if (_currentCallId != null || state.value != ShopCallState.idle) return;
    try {
      final activeCalls = await FlutterCallkitIncoming.activeCalls();
      if (activeCalls.isEmpty) return;

      final CallKitParams callParams = activeCalls.first;
      final extra = callParams.extra ?? const <String, dynamic>{};
      final rawExtraId = extra['callId']?.toString();
      final callId = (rawExtraId != null && rawExtraId.isNotEmpty)
          ? rawExtraId
          : callParams.id;
      if (callId.isEmpty) return;

      final callerName = (callParams.nameCaller?.isNotEmpty == true)
          ? callParams.nameCaller!
          : (extra['callerName']?.toString() ?? 'Customer');
      final callerImageUrl = extra['callerImageUrl']?.toString();
      final isAccepted = callParams.isAccepted;

      prepareIncomingFromPush(
        callId: callId,
        callerName: callerName,
        callerImageUrl: callerImageUrl,
      );

      if (isAccepted) {
        await acceptCall(fromCallKit: true);
        _triggerOSNavigation(callId, callerName, callerImageUrl);
      } else {
        onShowIncomingScreen?.call(callId, callerName, callerImageUrl);
      }
    } catch (e) {
      debugPrint('[ShopCallSession] checkAndRestoreActiveCall error: $e');
    }
  }

  /// Prepares session state when incoming call comes via push notification click or foreground fallback.
  void prepareIncomingFromPush({
    required String callId,
    required String callerName,
    String? callerImageUrl,
  }) {
    if (_currentCallId == callId) return;
    if (state.value != ShopCallState.idle) return;
    _currentCallId = callId;
    _callerName = callerName;
    _callerImageUrl = callerImageUrl;
    _direction = 'incoming';
    state.value = ShopCallState.ringing;
    if (!WebSocketService().isConnected) {
      unawaited(WebSocketService().connect());
    }
    startListening();
    _ringTimeout?.cancel();
    _ringTimeout = Timer(const Duration(seconds: 62), () {
      if (state.value == ShopCallState.ringing) {
        _cleanup();
      }
    });
  }

  Future<void> handleIncomingFromPush(
    Map<String, dynamic> data, {
    bool openScreen = false,
  }) async {
    final callId = data['callId']?.toString();
    if (callId == null || callId.isEmpty) return;
    final callerName = data['callerName']?.toString() ?? 'Customer';
    final callerImageUrl = data['callerImageUrl']?.toString();

    if (_currentCallId == callId) {
      if (openScreen) {
        onShowIncomingScreen?.call(callId, callerName, callerImageUrl);
      }
      return;
    }
    if (state.value != ShopCallState.idle) return;

    prepareIncomingFromPush(
      callId: callId,
      callerName: callerName,
      callerImageUrl: callerImageUrl,
    );
    if (openScreen) {
      onShowIncomingScreen?.call(callId, callerName, callerImageUrl);
    } else {
      await showIncomingCallUI(callId: callId, callerName: callerName);
    }
  }

  // ──────────────────────────────────────────────
  // SHOP ANSWERS (user-to-shop)
  // ──────────────────────────────────────────────

  /// Shop accepts the incoming call.
  /// IMPORTANT: Requests mic permission and initializes WebRTC BEFORE notifying backend
  /// so incoming CALL_OFFER from user is never dropped.
  Future<bool> acceptCall({bool fromCallKit = false}) async {
    if (_currentCallId == null) return false;
    if (_isAccepting || state.value == ShopCallState.connected) return true;
    _isAccepting = true;
    final activeCallId = _currentCallId!;

    try {
      _ringTimeout?.cancel();
      lastErrorMessage = null;

      var micStatus = await Permission.microphone.status;
      if (!micStatus.isGranted) {
        micStatus = await Permission.microphone.request();
        if (!micStatus.isGranted) {
          lastErrorMessage = 'Microphone permission is required for voice calls.';
          await rejectCall(fromCallKit: fromCallKit);
          return false;
        }
      }

      if (!fromCallKit) {
        _dismissCallKitSafely(activeCallId);
      }

      state.value = ShopCallState.connected;
      connectedAt ??= DateTime.now();
      _startActiveCallNotification(_callerName ?? 'Customer');

      await _ensureWebSocketConnectedAndReady();

      final ready = await _setupPeerConnection();
      if (!ready || _currentCallId != activeCallId) {
        await endCall();
        return false;
      }

      try {
        await _dio.post(
          '/api/call/accept/$activeCallId',
          options: Options(extra: {'skipRetry': true}),
        );
      } catch (e) {
        debugPrint('[ShopCallSession] acceptCall error: $e');
        lastErrorMessage = 'Could not accept call. It may have ended.';
        await endCall();
        return false;
      }

      if (_pendingRemoteOfferSdp != null) {
        final sdp = _pendingRemoteOfferSdp!;
        _pendingRemoteOfferSdp = null;
        await _handleOffer(sdp);
      }

      return true;
    } finally {
      _isAccepting = false;
    }
  }

  /// Shop rejects the incoming call.
  Future<void> rejectCall({bool fromCallKit = false}) async {
    final callId = _currentCallId;
    if (callId == null) return;
    if (!fromCallKit) {
      _dismissCallKitSafely(callId);
    }
    try {
      await _dio.post(
        '/api/call/reject/$callId',
        options: Options(extra: {'skipRetry': true}),
      );
    } catch (_) {}
    _cleanup();
  }

  // ──────────────────────────────────────────────
  // SHOP CALLS OUT (shop-to-user)
  // ──────────────────────────────────────────────

  /// Shop initiates a call to [userId]. Returns false if call fails to start.
  Future<bool> initiateCallToUser({
    required int userId,
    required String customerName,
    String? customerImageUrl,
    int? orderId,
  }) async {
    lastErrorMessage = null;
    if (state.value != ShopCallState.idle) {
      lastErrorMessage = 'You are already on a call';
      return false;
    }

    var micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) {
        lastErrorMessage = 'Microphone permission is required to make calls.';
        return false;
      }
    }

    if (!WebSocketService().isConnected) {
      unawaited(WebSocketService().connect());
    }
    startListening();

    _customerName = customerName;
    _customerImageUrl = customerImageUrl;
    _direction = 'outgoing';
    state.value = ShopCallState.calling;

    try {
      final resp = await _dio.post(
        '/api/call/initiate-to-user/$userId',
        data: orderId != null ? {'orderId': orderId} : null,
        options: Options(extra: {'skipRetry': true}),
      );
      _currentCallId = resp.data['data']['callId'] as String?;
      if (_currentCallId == null) {
        lastErrorMessage = 'Could not start the call';
        state.value = ShopCallState.idle;
        _direction = null;
        return false;
      }

      // Slightly longer than backend 60s ring timeout so server CALL_TIMEOUT arrives first
      _ringTimeout?.cancel();
      _ringTimeout = Timer(const Duration(seconds: 62), () {
        if (state.value == ShopCallState.calling) {
          onOutgoingCallEnded?.call();
          unawaited(endCall());
        }
      });

      return true;
    } on DioException catch (e) {
      debugPrint('[ShopCallSession] initiateCallToUser error: $e');
      final msg = e.response?.data is Map
          ? e.response?.data['message']?.toString()
          : null;
      lastErrorMessage =
          (msg != null && msg.isNotEmpty) ? msg : 'Could not start the call';
      state.value = ShopCallState.idle;
      _direction = null;
      _customerName = null;
      _customerImageUrl = null;
      return false;
    } catch (e) {
      debugPrint('[ShopCallSession] initiateCallToUser error: $e');
      lastErrorMessage = 'Could not start the call';
      state.value = ShopCallState.idle;
      _direction = null;
      _customerName = null;
      _customerImageUrl = null;
      return false;
    }
  }

  // ──────────────────────────────────────────────
  // Shared
  // ──────────────────────────────────────────────

  /// Shop ends the active call.
  Future<void> endCall() async {
    final callId = _currentCallId;
    if (callId == null || _isCleaningUp) {
      if (state.value != ShopCallState.idle) {
        _cleanup();
      }
      return;
    }
    _cleanup();
    try {
      await _dio.post(
        '/api/call/end/$callId',
        options: Options(extra: {'skipRetry': true}),
      );
    } catch (_) {}
  }

  void toggleMute() {
    final audioTracks = _localStream?.getAudioTracks() ?? [];
    for (final track in audioTracks) {
      track.enabled = !track.enabled;
    }
    isMuted.value = !isMuted.value;
  }

  void toggleSpeaker() {
    isSpeakerOn.value = !isSpeakerOn.value;
    if (!kIsWeb) {
      unawaited(Helper.setSpeakerphoneOn(isSpeakerOn.value).catchError((_) {}));
    }
  }

  Future<void> _ensureWebSocketConnectedAndReady() async {
    if (WebSocketService().isConnected) return;
    unawaited(WebSocketService().connect());
    final completer = Completer<void>();
    late VoidCallback listener;
    listener = () {
      if (WebSocketService().isConnected && !completer.isCompleted) {
        WebSocketService().connectionStatus.removeListener(listener);
        completer.complete();
      }
    };
    WebSocketService().connectionStatus.addListener(listener);
    await completer.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        WebSocketService().connectionStatus.removeListener(listener);
      },
    );
  }

  Future<void> _handleCallEvent(Map<String, dynamic> event) async {
    final type = event['type'] as String?;
    final callId = event['callId'] as String?;

    switch (type) {
      // ── Incoming call from user ──
      case 'CALL_INCOMING':
        if (callId == null || state.value != ShopCallState.idle) return;
        _currentCallId = callId;
        _callerName = event['callerName'] as String? ?? 'Customer';
        _callerImageUrl = event['callerImageUrl'] as String?;
        _direction = 'incoming';
        state.value = ShopCallState.ringing;
        _ringTimeout?.cancel();
        _ringTimeout = Timer(const Duration(seconds: 62), () {
          if (state.value == ShopCallState.ringing) {
            _cleanup();
          }
        });
        unawaited(
          showIncomingCallUI(callId: callId, callerName: _callerName!),
        );
        break;

      // ── User accepted shop's call (shop-to-user) ──
      case 'CALL_ACCEPTED':
        if (callId != _currentCallId || _direction != 'outgoing') return;
        _ringTimeout?.cancel();
        state.value = ShopCallState.connected;
        connectedAt ??= DateTime.now();
        _startActiveCallNotification(_customerName ?? 'Customer');
        // Navigate to ActiveCallScreen immediately so OutgoingCallScreen stops ringing tone before mic capture
        onOutgoingCallAccepted?.call(
          _currentCallId!,
          _customerName ?? 'Customer',
          _customerImageUrl,
        );
        await _startWebRTCAsOfferer();
        break;

      // ── Another shop device answered or rejected this incoming call ──
      case 'CALL_ANSWERED_ELSEWHERE':
        if (callId != _currentCallId) return;
        if (state.value == ShopCallState.ringing) {
          _cleanup();
        }
        break;

      // ── User rejected shop's call ──
      case 'CALL_REJECTED':
        if (callId != _currentCallId) return;
        _ringTimeout?.cancel();
        lastErrorMessage = 'Call declined';
        if (_direction == 'outgoing') {
          onOutgoingCallEnded?.call();
        }
        _cleanup();
        break;

      // ── Timeout (no answer) ──
      case 'CALL_TIMEOUT':
        if (callId != _currentCallId) return;
        _ringTimeout?.cancel();
        lastErrorMessage = 'No answer';
        if (_direction == 'outgoing') {
          onOutgoingCallEnded?.call();
        }
        _cleanup();
        break;

      // ── SDP Offer from user (user-to-shop, shop is answerer) ──
      case 'CALL_OFFER':
        if (callId != _currentCallId) return;
        final sdp = event['sdp'] as String?;
        if (sdp == null || sdp.isEmpty) return;
        if (_peerConnection == null) {
          _pendingRemoteOfferSdp = sdp;
          return;
        }
        await _handleOffer(sdp);
        break;

      // ── SDP Answer from user (shop-to-user, shop is offerer) ──
      case 'CALL_ANSWER':
        if (callId != _currentCallId) return;
        final sdp = event['sdp'] as String?;
        if (sdp != null && sdp.isNotEmpty && _peerConnection != null) {
          await _peerConnection!.setRemoteDescription(
            RTCSessionDescription(sdp, 'answer'),
          );
          _remoteDescriptionSet = true;
          await _flushPendingIceCandidates();
        }
        break;

      // ── ICE candidate from either side ──
      case 'CALL_ICE':
        if (callId != _currentCallId) return;
        final candidateJson = event['candidate'] as String?;
        if (candidateJson != null && candidateJson.isNotEmpty) {
          final c = json.decode(candidateJson) as Map<String, dynamic>;
          final ice = RTCIceCandidate(
            c['candidate'] as String?,
            c['sdpMid'] as String?,
            (c['sdpMLineIndex'] as num?)?.toInt(),
          );
          if (_peerConnection == null || !_remoteDescriptionSet) {
            _pendingRemoteCandidates.add(ice);
          } else {
            try {
              await _peerConnection!.addCandidate(ice);
            } catch (e) {
              debugPrint('[ShopCallSession] addCandidate ignored: $e');
            }
          }
        }
        break;

      // ── Either side ended call ──
      case 'CALL_END':
        if (callId != _currentCallId) return;
        _ringTimeout?.cancel();
        if (_direction == 'outgoing') {
          onOutgoingCallEnded?.call();
        }
        _cleanup();
        break;
    }
  }

  Future<void> showIncomingCallUI({
    required String callId,
    required String callerName,
    String? callerImageUrl,
  }) async {
    final callKitParams = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'My Shop',
      avatar: callerImageUrl ?? '',
      handle: 'Incoming Call',
      type: 0,
      duration: 60000,
      missedCallNotification: const NotificationParams(
        showNotification: true,
        isShowCallback: false,
        subtitle: 'Missed call from customer',
        callbackText: 'Call back',
      ),
      extra: <String, dynamic>{
        'callId': callId,
        'callerName': callerName,
        if (callerImageUrl != null) 'callerImageUrl': callerImageUrl,
        'direction': 'incoming',
      },
      headers: <String, dynamic>{},
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: false,
        ringtonePath: 'system_ringtone_default',
        backgroundColor: '#ED3973',
        actionColor: '#22C55E',
        textColor: '#ffffff',
        incomingCallNotificationChannelName: 'Incoming Call',
        missedCallNotificationChannelName: 'Missed Call',
      ),
      ios: const IOSParams(
        iconName: 'AppIcon',
        handleType: '',
        supportsVideo: false,
        maximumCallGroups: 2,
        maximumCallsPerCallGroup: 1,
        audioSessionMode: 'voiceChat',
        audioSessionActive: true,
        audioSessionPreferredSampleRate: 44100.0,
        audioSessionPreferredIOBufferDuration: 0.005,
        supportsDTMF: true,
        supportsHolding: true,
        supportsGrouping: false,
        supportsUngrouping: false,
        ringtonePath: 'system_ringtone_default',
      ),
    );
    await FlutterCallkitIncoming.showCallkitIncoming(callKitParams);
  }

  void _listenCallKitEvents() {
    FlutterCallkitIncoming.onEvent.listen((CallEvent? event) {
      if (event == null) return;
      switch (event) {
        case CallEventActionDidUpdateDevicePushTokenVoip():
          unawaited(NotificationService().registerVoipToken());
          break;
        case CallEventActionCallIncoming():
          final rawExtraId = event.callKitParams.extra?['callId']?.toString();
          final id = (rawExtraId != null && rawExtraId.isNotEmpty)
              ? rawExtraId
              : event.callKitParams.id;
          if (id.isEmpty) return;
          final extraName = event.callKitParams.extra?['callerName']?.toString();
          final extraImg =
              event.callKitParams.extra?['callerImageUrl']?.toString();
          final callerName = (event.callKitParams.nameCaller?.isNotEmpty == true)
              ? event.callKitParams.nameCaller!
              : (extraName ?? _callerName ?? 'Customer');
          if (_currentCallId == null && state.value == ShopCallState.idle) {
            prepareIncomingFromPush(
              callId: id,
              callerName: callerName,
              callerImageUrl: extraImg,
            );
          }
          break;
        case CallEventActionCallAccept():
          final rawExtraId = event.callKitParams.extra?['callId']?.toString();
          final id = (rawExtraId != null && rawExtraId.isNotEmpty)
              ? rawExtraId
              : event.callKitParams.id;
          if (id.isEmpty) return;
          final extraName = event.callKitParams.extra?['callerName']?.toString();
          final extraImg =
              event.callKitParams.extra?['callerImageUrl']?.toString();
          final callerName = (event.callKitParams.nameCaller?.isNotEmpty == true)
              ? event.callKitParams.nameCaller!
              : (extraName ?? _callerName ?? 'Customer');

          if (_currentCallId == null && state.value == ShopCallState.idle) {
            prepareIncomingFromPush(
              callId: id,
              callerName: callerName,
              callerImageUrl: extraImg,
            );
          }

          if (id == _currentCallId) {
            unawaited(acceptCall(fromCallKit: true));
            _triggerOSNavigation(
              id,
              _callerName ?? callerName,
              _callerImageUrl ?? extraImg,
            );
          }
          break;
        case CallEventActionCallDecline():
          final rawExtraId = event.callKitParams.extra?['callId']?.toString();
          final id = (rawExtraId != null && rawExtraId.isNotEmpty)
              ? rawExtraId
              : event.callKitParams.id;
          if (id.isEmpty) return;
          if (_currentCallId == null) {
            unawaited(
              _dio
                  .post('/api/call/reject/$id',
                      options: Options(extra: {'skipRetry': true}))
                  .catchError((_) => Response(requestOptions: RequestOptions())),
            );
            return;
          }
          if (id == _currentCallId) {
            if (state.value == ShopCallState.ringing) {
              unawaited(rejectCall(fromCallKit: true));
            } else {
              unawaited(endCall());
            }
          }
          break;
        case CallEventActionCallEnded():
          final rawExtraId = event.callKitParams.extra?['callId']?.toString();
          final id = (rawExtraId != null && rawExtraId.isNotEmpty)
              ? rawExtraId
              : event.callKitParams.id;
          if (_ignoringCallKitEndIds.remove(id) ||
              _ignoringCallKitEndIds.remove(event.callKitParams.id)) {
            return;
          }
          if (_currentCallId != null &&
              (id == _currentCallId ||
                  event.callKitParams.id == _currentCallId)) {
            unawaited(endCall());
          }
          break;
        case CallEventActionCallToggleMute():
          if (_currentCallId != null &&
              (event.id == _currentCallId || event.id.isNotEmpty)) {
            isMuted.value = event.isMuted;
            _localStream?.getAudioTracks().forEach((track) {
              track.enabled = !event.isMuted;
            });
          }
          break;
        case CallEventActionCallCallback():
          final id = event.id;
          if (_currentCallId != null && id == _currentCallId) {
            onShowIncomingScreen?.call(
              _currentCallId!,
              _callerName ?? 'Customer',
              _callerImageUrl,
            );
          }
          break;
        default:
          break;
      }
    });
  }

  Future<List<Map<String, dynamic>>> _fetchIceServers() async {
    try {
      final resp = await _dio.get(
        '/api/call/ice-servers',
        options: Options(
          sendTimeout: const Duration(seconds: 2),
          receiveTimeout: const Duration(seconds: 2),
          extra: {'skipRetry': true},
        ),
      );
      final raw = resp.data?['data']?['iceServers'] ?? resp.data?['iceServers'];
      if (raw is List && raw.isNotEmpty) {
        final list = raw
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        final hasTurn = list.any(
          (s) => (s['urls']?.toString() ?? '').startsWith('turn'),
        );
        if (hasTurn) return list;
      }
    } catch (e) {
      debugPrint('[ShopCallSession] getIceServers fallback used: $e');
    }
    return _defaultIceServers;
  }

  /// Shared PeerConnection + local mic setup for both Offerer and Answerer.
  Future<bool> _setupPeerConnection() async {
    final iceServers = await _fetchIceServers();
    final pc = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _peerConnection = pc;
    _remoteDescriptionSet = false;

    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });
    } catch (e) {
      lastErrorMessage = 'Microphone access failed.';
      debugPrint('[ShopCallSession] getUserMedia failed: $e');
      return false;
    }

    for (final track in _localStream!.getTracks()) {
      await pc.addTrack(track, _localStream!);
    }

    pc.onTrack = (RTCTrackEvent event) {
      if (event.track.kind == 'audio' && event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
      }
    };

    pc.onIceCandidate = (RTCIceCandidate candidate) async {
      final callId = _currentCallId;
      if (callId == null ||
          candidate.candidate == null ||
          candidate.candidate!.isEmpty) {
        return;
      }
      try {
        await _dio.post(
          '/api/call/ice/$callId',
          data: {
            'candidate': json.encode({
              'candidate': candidate.candidate,
              'sdpMid': candidate.sdpMid,
              'sdpMLineIndex': candidate.sdpMLineIndex,
            }),
          },
          options: Options(extra: {'skipRetry': true}),
        );
      } catch (_) {}
    };

    pc.onIceConnectionState = (RTCIceConnectionState iceState) {
      if (_currentCallId == null) return;
      if (iceState == RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        state.value = ShopCallState.reconnecting;
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(const Duration(seconds: 30), () {
          if (state.value == ShopCallState.reconnecting) {
            unawaited(endCall());
          }
        });
      } else if (iceState ==
              RTCIceConnectionState.RTCIceConnectionStateConnected ||
          iceState == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _reconnectTimer?.cancel();
        connectedAt ??= DateTime.now();
        state.value = ShopCallState.connected;
      } else if (iceState ==
              RTCIceConnectionState.RTCIceConnectionStateFailed ||
          iceState == RTCIceConnectionState.RTCIceConnectionStateClosed) {
        _reconnectTimer?.cancel();
        unawaited(endCall());
      }
    };

    return true;
  }

  /// Shop is Offerer (shop-to-user): creates SDP offer and sends to user.
  Future<void> _startWebRTCAsOfferer() async {
    final activeCallId = _currentCallId;
    if (activeCallId == null) return;

    final ready = await _setupPeerConnection();
    if (!ready || _currentCallId != activeCallId || _peerConnection == null) {
      await endCall();
      return;
    }

    final offer = await _peerConnection!.createOffer({
      'offerToReceiveAudio': true,
    });
    await _peerConnection!.setLocalDescription(offer);

    try {
      await _dio.post(
        '/api/call/offer/$activeCallId',
        data: {'sdp': offer.sdp},
        options: Options(extra: {'skipRetry': true}),
      );
    } catch (e) {
      debugPrint('[ShopCallSession] offer error: $e');
      await endCall();
    }
  }

  Future<void> _handleOffer(String sdp) async {
    final pc = _peerConnection;
    final activeCallId = _currentCallId;
    if (pc == null || activeCallId == null) return;

    await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
    _remoteDescriptionSet = true;
    await _flushPendingIceCandidates();

    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);

    try {
      await _dio.post(
        '/api/call/answer/$activeCallId',
        data: {'sdp': answer.sdp},
        options: Options(extra: {'skipRetry': true}),
      );
    } catch (e) {
      debugPrint('[ShopCallSession] answer error: $e');
    }
  }

  Future<void> _flushPendingIceCandidates() async {
    final pc = _peerConnection;
    if (pc == null || !_remoteDescriptionSet) return;
    final pending = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final ice in pending) {
      try {
        await pc.addCandidate(ice);
      } catch (e) {
        debugPrint('[ShopCallSession] flush addCandidate ignored: $e');
      }
    }
  }

  void _dismissCallKitSafely(String callId) {
    if (kIsWeb) return;
    _ignoringCallKitEndIds.add(callId);
    unawaited(
      FlutterCallkitIncoming.endCall(callId).catchError((_) {}),
    );
  }

  void _cleanup() {
    if (_isCleaningUp) return;
    _isCleaningUp = true;
    try {
      _stopActiveCallNotification();
      final callId = _currentCallId;
      if (callId != null) {
        _dismissCallKitSafely(callId);
      }

      _ringTimeout?.cancel();
      _ringTimeout = null;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;

      _peerConnection?.close();
      _peerConnection?.dispose();
      _peerConnection = null;

      _localStream?.getTracks().forEach((t) => t.stop());
      _localStream?.dispose();
      _localStream = null;

      _remoteStream?.getTracks().forEach((t) => t.stop());
      _remoteStream?.dispose();
      _remoteStream = null;

      _pendingRemoteCandidates.clear();
      _remoteDescriptionSet = false;
      _pendingRemoteOfferSdp = null;
      _isAccepting = false;

      _currentCallId = null;
      _callerName = null;
      _callerImageUrl = null;
      _customerName = null;
      _customerImageUrl = null;
      _direction = null;
      connectedAt = null;
      isMuted.value = false;
      final wasSpeakerOn = isSpeakerOn.value;
      isSpeakerOn.value = false;
      if (!kIsWeb && wasSpeakerOn) {
        unawaited(Helper.setSpeakerphoneOn(false).catchError((_) {}));
      }

      state.value = ShopCallState.idle;
      startListening();
    } finally {
      _isCleaningUp = false;
    }
  }

  String? get currentCallerName => _callerName;
  String? get currentCallerImageUrl => _callerImageUrl;
  String? get currentCustomerName => _customerName;
  String? get currentCustomerImageUrl => _customerImageUrl;
  String? get currentDisplayName =>
      _direction == 'outgoing' ? _customerName : _callerName;
  String? get currentDisplayImageUrl =>
      _direction == 'outgoing' ? _customerImageUrl : _callerImageUrl;
  String? get currentCallId => _currentCallId;
  bool get isOutgoing => _direction == 'outgoing';
}

enum ShopCallState { idle, ringing, calling, connected, reconnecting }
