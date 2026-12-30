import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';

class _CachedAudio {
  _CachedAudio(this.file, this.bytes);
  final File file;
  final int bytes;
}

/// Single shared audio player for the whole studio. Plays real audio files and
/// exposes live position/duration for waveform playheads via its own
/// ChangeNotifier so high-frequency ticks never rebuild unrelated screens.
class AudioService extends ChangeNotifier {
  AudioService(this.api, {this.onError, this.maxCacheEntries = 24, this.maxCacheBytes = 256 * 1024 * 1024}) {
    _wire();
  }

  final ApiClient api;
  final void Function(String message)? onError;
  final int maxCacheEntries;
  final int maxCacheBytes;

  final AudioPlayer _player = AudioPlayer();
  final Map<String, _CachedAudio> _cache = {};
  final List<StreamSubscription<dynamic>> _subs = [];
  int _cacheBytes = 0;
  bool _disposed = false;

  String? currentKey;
  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? error;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _setError(String message) {
    error = message;
    playing = false;
    onError?.call(message);
    _notify();
  }

  void _wire() {
    _subs.add(_player.onPositionChanged.listen((p) {
      if (_disposed) return;
      position = p;
      _notify();
    }));
    _subs.add(_player.onDurationChanged.listen((d) {
      if (_disposed) return;
      duration = d;
      _notify();
    }));
    _subs.add(_player.onPlayerStateChanged.listen((state) {
      if (_disposed) return;
      playing = state == PlayerState.playing;
      if (state == PlayerState.completed) {
        position = Duration.zero;
        playing = false;
      }
      _notify();
    }));
    _subs.add(_player.onPlayerComplete.listen((_) {
      if (_disposed) return;
      playing = false;
      position = Duration.zero;
      _notify();
    }));
  }

  Future<void> _playFile(String key, File file) async {
    error = null;
    try {
      await _player.stop();
      currentKey = key;
      position = Duration.zero;
      await _player.play(DeviceFileSource(file.path));
      _notify();
    } catch (e) {
      _setError('Playback failed: $e');
    }
  }

  Future<File> _tempFile(String key, String name, Future<int> Function(File target) download) async {
    final existing = _cache.remove(key);
    if (existing != null && existing.file.existsSync()) {
      // Touch entry to mark it most-recently used.
      _cache[key] = existing;
      return existing.file;
    } else if (existing != null) {
      _cacheBytes -= existing.bytes;
    }
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}velora_audio_cache');
    await dir.create(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    final bytes = await download(file);
    _cache[key] = _CachedAudio(file, bytes);
    _cacheBytes += bytes;
    _evictIfNeeded(protectKey: key);
    return file;
  }

  void _evictIfNeeded({String? protectKey}) {
    while ((_cache.length > maxCacheEntries || _cacheBytes > maxCacheBytes) && _cache.isNotEmpty) {
      final oldestKey = _cache.keys.firstWhere((k) => k != protectKey && k != currentKey, orElse: () => '');
      if (oldestKey.isEmpty) break;
      evictKey(oldestKey);
    }
  }

  void evictKey(String key) {
    final entry = _cache.remove(key);
    if (entry == null) return;
    _cacheBytes -= entry.bytes;
    if (_cacheBytes < 0) _cacheBytes = 0;
    try {
      if (entry.file.existsSync()) entry.file.deleteSync();
    } catch (_) {}
  }

  void evictAsset(String assetId) => evictKey('asset:$assetId');

  /// Play or resume an audio asset stored in VELORA. [assetId] is the stable key.
  Future<void> playAsset(String assetId, {String? filename}) async {
    final key = 'asset:$assetId';
    if (currentKey == key && error == null) {
      await toggle();
      return;
    }
    try {
      final file = await _tempFile(
        key,
        'velora_asset_$assetId${_extOf(filename ?? '.wav')}',
        (target) => api.downloadAssetToFile(assetId, target),
      );
      await _playFile(key, file);
    } on ApiException catch (e) {
      _setError(e.toString());
    } catch (e) {
      _setError('Could not load audio: $e');
    }
  }

  /// Play or resume a voice reference recording.
  Future<void> playVoiceReference(String voiceId) async {
    final key = 'voice:$voiceId';
    if (currentKey == key && error == null) {
      await toggle();
      return;
    }
    try {
      final file = await _tempFile(
        key,
        'velora_voice_$voiceId.wav',
        (target) => api.downloadVoiceAudio(voiceId, target),
      );
      await _playFile(key, file);
    } on ApiException catch (e) {
      _setError(e.toString());
    } catch (e) {
      _setError('Could not load voice reference: $e');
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
    try {
      if (playing) {
        await _player.pause();
      } else {
        await _player.resume();
      }
    } catch (e) {
      _setError('Playback toggle failed: $e');
    }
  }

  Future<void> seek(Duration target) async {
    if (currentKey == null) return;
    final maxMs = duration.inMilliseconds;
    final ms = maxMs > 0 ? target.inMilliseconds.clamp(0, maxMs) : target.inMilliseconds.clamp(0, 1 << 30);
    await _player.seek(Duration(milliseconds: ms));
    position = Duration(milliseconds: ms);
    _notify();
  }

  Future<void> stop() async {
    await _player.stop();
    currentKey = null;
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    error = null;
    _notify();
  }

  bool isPlayingKey(String key) => currentKey == key && playing;

  double progressFor(String key) {
    if (currentKey != key || duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _disposed = true;
    for (final sub in _subs) {
      sub.cancel();
    }
    _subs.clear();
    for (final key in _cache.keys.toList()) {
      evictKey(key);
    }
    _player.dispose();
    super.dispose();
  }
}
