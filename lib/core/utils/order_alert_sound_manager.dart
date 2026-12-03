import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';
import 'package:my_shop/core/notifications/notification_service.dart';

class OrderAlertSoundManager {
  static final OrderAlertSoundManager instance = OrderAlertSoundManager._internal();
  OrderAlertSoundManager._internal();

  AudioPlayer? _player;
  Timer? _vibrationTimer;

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  Future<void> init() async {}

  /// Plays the default persistent incoming-order alert (looping alert.mp3 + vibration)
  /// until stopped by acknowledging or closing the order dialog.
  Future<void> playNewOrderAlert() async {
    if (NotificationService.justClickedNotification) return;

    _stopAll();
    _isPlaying = true;

    try {
      _player = AudioPlayer();
      await _player?.setVolume(1.0);
      await _player?.setReleaseMode(ReleaseMode.loop);
      await _player?.play(AssetSource('alert/alert.mp3'));
      _startVibrationLoop();
    } catch (e) {
      debugPrint('[OrderAlertSoundManager] Audio play error: $e');
    }
  }

  /// Short alert when an order is cancelled.
  Future<void> playOrderCancelledAlert() async {
    _stopAll();
    HapticFeedback.heavyImpact();

    try {
      _player = AudioPlayer();
      await _player?.setVolume(1.0);
      await _player?.play(AssetSource('alert/warning.mp3'));
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 800);
      }
    } catch (_) {}
  }

  /// 2-minute urgent warning alert.
  Future<void> playWarningAlert() async {
    _stopAll();
    HapticFeedback.vibrate();

    try {
      _player = AudioPlayer();
      await _player?.setVolume(1.0);
      await _player?.play(AssetSource('alert/warning.mp3'));
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(pattern: [0, 400, 200, 400]);
      }
    } catch (_) {}
  }

  /// Immediately silences audio, cancels vibration loops, and dismisses background persistent noti.
  void stopAlert() {
    _stopAll();
    NotificationService().cancelNotification(99999);
  }

  void _stopAll() {
    _isPlaying = false;

    _vibrationTimer?.cancel();
    _vibrationTimer = null;
    Vibration.cancel();

    try {
      _player?.stop();
      _player?.dispose();
    } catch (_) {}
    _player = null;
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
