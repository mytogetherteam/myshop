import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vibration/vibration.dart';
import 'package:my_shop/core/notifications/notification_service.dart';

class OrderAlertSoundManager {
  static final OrderAlertSoundManager instance = OrderAlertSoundManager._internal();
  OrderAlertSoundManager._internal();

  static const String _kMutePrefKey = 'focus_mode_sound_enabled';
  static const String _kBgViewingOrderKey = 'bg_viewing_order_id';
  static const String _kBgForegroundKey = 'bg_app_in_foreground';
  static const String _kBgHeartbeatMsKey = 'bg_fg_heartbeat_ms';

  static String? _activeViewingOrderId;
  static String? get activeViewingOrderId => _activeViewingOrderId;

  static Future<void> setAppInForeground(bool inForeground) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kBgForegroundKey, inForeground);
      await prefs.setInt(
        _kBgHeartbeatMsKey,
        inForeground ? DateTime.now().millisecondsSinceEpoch : 0,
      );
    } catch (_) {}
  }

  static Future<void> setActiveViewingOrderId(String? orderId) async {
    final normalized = orderId?.trim();
    _activeViewingOrderId =
        (normalized == null || normalized.isEmpty) ? null : normalized;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_activeViewingOrderId == null) {
        await prefs.remove(_kBgViewingOrderKey);
      } else {
        await prefs.setString(_kBgViewingOrderKey, _activeViewingOrderId!);
      }
    } catch (_) {}
  }

  /// Resumes the incoming-order alarm immediately (e.g. when merchant backs out
  /// of OrderDetailScreen without accepting or cancelling a still-PENDING order).
  Future<void> resumePendingOrderAlert() async {
    NotificationService.justClickedNotification = false;
    await playNewOrderAlert();
  }

  static const MethodChannel _audioChannel =
      MethodChannel('com.mytogether/alert_audio');

  AudioPlayer? _player;
  Timer? _vibrationTimer;
  int? _previousAlarmVol;
  int? _sessionGen;
  int _playSeq = 0;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  bool _isMuted = false;
  bool _muteLoaded = false;
  bool get isMuted => _isMuted;

  bool get _useAndroidNativeAudio =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init() async {
    await _ensureMuteLoaded();
  }

  Future<void> _ensureMuteLoaded() async {
    if (_muteLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(_kMutePrefKey) ?? true;
      _isMuted = !enabled;
      _muteLoaded = true;
    } catch (_) {}
  }

  Future<void> setMuted(bool muted) async {
    _isMuted = muted;
    _muteLoaded = true;
    if (muted) {
      stopAlert();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kMutePrefKey, !muted);
    } catch (_) {}
  }

  /// Ensures the Android alarm stream is unmuted & loud before playing, and
  /// returns stream diagnostic info (empty map on non-Android platforms).
  static Future<Map<String, dynamic>> ensureAudibleAlarm({
    double minFraction = 0.85,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const {};
    }
    try {
      final raw = await _audioChannel.invokeMethod<Map<Object?, Object?>>(
        'ensureAudibleAlarm',
        {'minFraction': minFraction},
      );
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k.toString(), v));
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] ensureAudibleAlarm error: $e');
      return const {};
    }
  }

  static Future<void> restoreAlarmVolume(
    int? previousAlarmVol, {
    int? sessionGen,
  }) async {
    if (previousAlarmVol == null ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await _audioChannel.invokeMethod<bool>(
        'restoreAlarmVolume',
        {
          'previousAlarmVol': previousAlarmVol,
          if (sessionGen != null) 'sessionGen': sessionGen,
        },
      );
    } catch (_) {}
  }

  /// Ensures order alerts play loudly via the alarm stream on Android
  /// (falling back to media stream if alarm stream is locked at 0) and bypass
  /// the iOS silent switch.
  static AudioContext buildAlertAudioContext({bool useMediaFallback = false}) {
    return AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: false,
        audioMode: AndroidAudioMode.normal,
        stayAwake: true,
        contentType: AndroidContentType.sonification,
        usageType:
            useMediaFallback ? AndroidUsageType.media : AndroidUsageType.alarm,
        audioFocus: AndroidAudioFocus.gainTransient,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.playback,
        options: const {AVAudioSessionOptions.mixWithOthers},
      ),
    );
  }

  Future<void> _configureAlertPlayer(
    AudioPlayer player, {
    bool loop = false,
  }) async {
    final audioInfo = await ensureAudibleAlarm();
    final prev = audioInfo['previousAlarmVol'];
    if (prev is int && _previousAlarmVol == null) {
      _previousAlarmVol = prev;
    }
    final gen = audioInfo['sessionGen'];
    if (gen is int) {
      _sessionGen = gen;
    }
    final alarmVol = audioInfo['alarmVol'];
    final useMediaFallback = alarmVol is int && alarmVol == 0;
    try {
      await player.setAudioContext(
        buildAlertAudioContext(useMediaFallback: useMediaFallback),
      );
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] setAudioContext error: $e');
    }
    await player.setVolume(1.0);
    await player.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.release);
  }

  Future<Map<String, dynamic>?> _playViaAndroidNative({
    required String rawName,
    String? assetPath,
    required bool loop,
  }) async {
    if (!_useAndroidNativeAudio) return null;
    try {
      final raw = await _audioChannel.invokeMethod<Map<Object?, Object?>>(
        'playAlertSound',
        {
          'rawName': rawName,
          if (assetPath != null) 'assetPath': assetPath,
          'loop': loop,
          'minFraction': 0.85,
        },
      );
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k.toString(), v));
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] native playAlertSound error ($rawName): $e');
      return null;
    }
  }

  Future<void> _stopAndroidNative() async {
    if (!_useAndroidNativeAudio) return;
    try {
      await _audioChannel.invokeMethod<bool>('stopAlertSound');
    } catch (_) {}
  }

  Future<void> _disposeDartPlayer() async {
    final p = _player;
    _player = null;
    if (p != null) {
      try {
        await p.stop();
      } catch (_) {}
      try {
        await p.dispose();
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>?> _playAssetAlert({
    required int seq,
    required String rawName,
    required String dartAsset,
    required bool loop,
  }) async {
    if (_useAndroidNativeAudio) {
      final nativeInfo = await _playViaAndroidNative(
        rawName: rawName,
        assetPath: rawName == 'alert' ? null : 'assets/$dartAsset',
        loop: loop,
      );
      if (seq != _playSeq) {
        await _stopAndroidNative();
        return null;
      }
      if (nativeInfo != null && nativeInfo['started'] == true) {
        return nativeInfo;
      }
    }

    final player = AudioPlayer();
    _player = player;
    await _configureAlertPlayer(player, loop: loop);
    if (seq != _playSeq) {
      if (identical(_player, player)) _player = null;
      try {
        await player.dispose();
      } catch (_) {}
      return null;
    }
    await player.play(AssetSource(dartAsset));
    if (seq != _playSeq) {
      if (identical(_player, player)) _player = null;
      try {
        await player.stop();
        await player.dispose();
      } catch (_) {}
      return null;
    }
    return const {'started': true, 'useMediaFallback': false};
  }

  /// Plays the test alert loop (ignoring mute so the user can always verify sound)
  /// and returns diagnostic info for the Test Alert Sound dialog.
  Future<Map<String, dynamic>> playTestAlert() async {
    final seq = ++_playSeq;
    await _stopAllAsync(cancelSeq: false);
    if (seq != _playSeq) return const {'cancelled': true};

    final info = await _playAssetAlert(
      seq: seq,
      rawName: 'alert',
      dartAsset: 'alert/alert.mp3',
      loop: true,
    );
    if (info == null || seq != _playSeq) {
      return const {'cancelled': true};
    }
    _isPlaying = true;
    return info;
  }

  /// Plays the default persistent incoming-order alert (looping alert.mp3 + vibration)
  /// until stopped by acknowledging or closing the order dialog.
  Future<void> playNewOrderAlert({bool forceRestart = false}) async {
    if (_isPlaying && !forceRestart) {
      // Already actively ringing the incoming-order alarm; avoid restarting or overlapping.
      return;
    }
    final seq = ++_playSeq;
    await _ensureMuteLoaded();
    if (seq != _playSeq || _isMuted || NotificationService.justClickedNotification) {
      return;
    }

    await _stopAllAsync(cancelSeq: false);
    if (seq != _playSeq) return;
    _isPlaying = true;

    try {
      final info = await _playAssetAlert(
        seq: seq,
        rawName: 'alert',
        dartAsset: 'alert/alert.mp3',
        loop: true,
      );
      if (info == null || seq != _playSeq) {
        _isPlaying = false;
        return;
      }
      _startVibrationLoop();
    } catch (e) {
      _isPlaying = false;
      debugPrint('[OrderAlertSoundManager] Audio play error: $e');
    }
  }

  /// Short alert when an order is cancelled.
  Future<void> playOrderCancelledAlert() async {
    final seq = ++_playSeq;
    await _ensureMuteLoaded();
    if (seq != _playSeq || _isMuted) return;

    await _stopAllAsync(cancelSeq: false);
    if (seq != _playSeq) return;
    HapticFeedback.heavyImpact();

    try {
      final info = await _playAssetAlert(
        seq: seq,
        rawName: 'normal_noti',
        dartAsset: 'alert/warning.mp3',
        loop: false,
      );
      if (info == null || seq != _playSeq) return;
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 800);
      }
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] Cancelled alert error: $e');
    }
  }

  /// 2-minute urgent warning alert.
  Future<void> playWarningAlert() async {
    final seq = ++_playSeq;
    await _ensureMuteLoaded();
    if (seq != _playSeq || _isMuted) return;

    await _stopAllAsync(cancelSeq: false);
    if (seq != _playSeq) return;
    HapticFeedback.vibrate();

    try {
      final info = await _playAssetAlert(
        seq: seq,
        rawName: 'normal_noti',
        dartAsset: 'alert/warning.mp3',
        loop: false,
      );
      if (info == null || seq != _playSeq) return;
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(pattern: [0, 400, 200, 400]);
      }
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] Warning alert error: $e');
    }
  }

  /// Immediately silences audio, cancels vibration loops, and dismisses background persistent noti.
  void stopAlert() {
    _stopAll();
    NotificationService().cancelNotification(99999);
  }

  Future<void> stopAlertAsync() async {
    await _stopAllAsync(cancelSeq: true);
    await NotificationService().cancelNotification(99999);
  }

  void _stopAll() {
    unawaited(_stopAllAsync(cancelSeq: true));
  }

  Future<void> _stopAllAsync({required bool cancelSeq}) async {
    if (cancelSeq) {
      _playSeq++;
    }
    _isPlaying = false;

    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    try {
      await Vibration.cancel();
    } catch (_) {}

    await _stopAndroidNative();
    await _disposeDartPlayer();

    final prev = _previousAlarmVol;
    final gen = _sessionGen;
    _previousAlarmVol = null;
    _sessionGen = null;
    if (prev != null) {
      await restoreAlarmVolume(prev, sessionGen: gen);
    }
  }

  void _startVibrationLoop() {
    _vibrationTimer?.cancel();
    _vibrationTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!_isPlaying) return;
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 1000);
      }
    });
  }
}
