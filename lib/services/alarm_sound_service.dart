import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

class AlarmSoundService {
  static final AlarmSoundService instance = AlarmSoundService._init();

  AudioPlayer? _player;

  /// Bumped by every play and stop. A start that finds it changed after an
  /// await knows it was superseded and shuts its player down again.
  int _generation = 0;

  AlarmSoundService._init();

  bool get isPlaying => _player != null;

  /// Loops the alarm until [stopAlarm]. [customSoundPath] is a sound file the
  /// user picked; the bundled sound is used if it is missing or unplayable.
  Future<void> playAlarm({String? customSoundPath}) async {
    final generation = ++_generation;
    await _release();
    if (generation != _generation) return;

    final player = AudioPlayer();
    _player = player;
    try {
      await player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: false,
          audioMode: AndroidAudioMode.normal,
          stayAwake: true,
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.alarm,
          audioFocus: AndroidAudioFocus.gainTransientExclusive,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {AVAudioSessionOptions.mixWithOthers},
        ),
      ));
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(1.0);
      if (generation != _generation) return;

      var started = false;
      if (customSoundPath != null && File(customSoundPath).existsSync()) {
        try {
          await player.play(DeviceFileSource(customSoundPath));
          started = true;
        } catch (e) {
          debugPrint('[ALARM SOUND] Custom sound failed, using default: $e');
        }
      }
      if (!started) await player.play(AssetSource('sounds/alarm.mp3'));
    } catch (e) {
      debugPrint('[ALARM SOUND] Could not play alarm: $e');
    } finally {
      // Stopped (or restarted) while this one was still starting up.
      if (generation != _generation) await _dispose(player);
    }
  }

  Future<void> stopAlarm() async {
    _generation++;
    await _release();
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    if (player != null) await _dispose(player);
  }

  Future<void> _dispose(AudioPlayer player) async {
    if (identical(_player, player)) _player = null;
    try {
      await player.stop();
      await player.dispose();
    } catch (e) {
      debugPrint('[ALARM SOUND] Error stopping alarm: $e');
    }
  }
}
