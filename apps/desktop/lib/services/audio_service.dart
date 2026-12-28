import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// Single shared audio player for the whole studio. Plays real audio files and
/// exposes live position/duration for waveform playheads.
class AudioService extends ChangeNotifier {
  AudioService(this.api) {
    _wire();
  }

  final ApiClient api;
  final AudioPlayer _player = AudioPlayer();
  final Map<String, File> _cache = {};

  String? currentKey;
  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? error;

  void _wire() {
    _player.onPositionChanged.listen((p) {
      position = p;
      notifyListeners();
    });
    _player.onDurationChanged.listen((d) {
      duration = d;
      notifyListeners();
    });
    _player.onPlayerStateChanged.listen((state) {
      playing = state == PlayerState.playing;
      if (state == PlayerState.completed) {
        position = Duration.zero;
        playing = false;
      }
      notifyListeners();
    });
    _player.onPlayerComplete.listen((_) {
      playing = false;
      position = Duration.zero;
      notifyListeners();
    });
  }

  Future<void> _playFile(String key, File file) async {
    error = null;
    try {
      await _player.stop();
      currentKey = key;
      position = Duration.zero;
      await _player.play(DeviceFileSource(file.path));
      notifyListeners();
    } catch (e) {
      error = 'Playback failed: $e';
      playing = false;
      notifyListeners();
    }
  }

  Future<File> _tempFile(String key, String name, Future<Uint8List> Function() bytes) async {
    final existing = _cache[key];
    if (existing != null && existing.existsSync()) return existing;
    final data = await bytes();
    final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(data, flush: true);
    _cache[key] = file;
    return file;
  }

  /// Play an audio asset stored in VELORA. [assetId] is the stable key.
  Future<void> playAsset(String assetId, {String? filename}) async {
    final key = 'asset:$assetId';
    if (currentKey == key && playing) {
      await toggle();
      return;
    }
    try {
      final file = await _tempFile(key, 'velora_asset_$assetId${_extOf(filename ?? '.wav')}', () => api.assetBytes(assetId));
      await _playFile(key, file);
    } on ApiException catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  /// Play a voice reference recording.
  Future<void> playVoiceReference(String voiceId) async {
    final key = 'voice:$voiceId';
    if (currentKey == key && playing) {
      await toggle();
      return;
    }
    try {
      final file = await _tempFile(key, 'velora_voice_$voiceId.wav', () => api.voiceAudio(voiceId));
      await _playFile(key, file);
    } on ApiException catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  String _extOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return '.wav';
    final ext = name.substring(dot).toLowerCase();
    return RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext) ? ext : '.wav';
  }

  Future<void> toggle() async {
    if (currentKey == null) return;
    if (playing) {
      await _player.pause();
    } else {
      await _player.resume();
    }
  }

  Future<void> seek(Duration target) async {
    if (currentKey == null) return;
    final maxMs = duration.inMilliseconds;
    final ms = maxMs > 0 ? target.inMilliseconds.clamp(0, maxMs) : target.inMilliseconds.clamp(0, 1 << 30);
    await _player.seek(Duration(milliseconds: ms));
    position = Duration(milliseconds: ms);
    notifyListeners();
  }

  Future<void> stop() async {
    await _player.stop();
    currentKey = null;
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    notifyListeners();
  }

  bool isPlayingKey(String key) => currentKey == key && playing;

  double progressFor(String key) {
    if (currentKey != key || duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}
