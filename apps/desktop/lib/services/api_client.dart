import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../utils/format.dart';

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, {this.hint, this.details});
  final int status;
  final String code;
  final String message;
  final String? hint;
  final dynamic details;

  @override
  String toString() => hint == null || hint!.isEmpty ? message : '$message ($hint)';
}

class ApiClient {
  ApiClient({String? baseUrl, String? apiKey})
      : baseUrl = baseUrl ?? Platform.environment['VELORA_API_URL'] ?? 'http://127.0.0.1:8765',
        apiKey = apiKey ?? Platform.environment['VELORA_API_KEY'];

  String baseUrl;
  String? apiKey;
  final http.Client _http = http.Client();

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}/v1$path');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: {...base.queryParameters, ...query});
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (apiKey != null && apiKey!.isNotEmpty) 'X-API-Key': apiKey!,
      };

  Future<dynamic> _decode(http.Response response) async {
    dynamic body;
    final text = response.body;
    if (text.isNotEmpty) {
      try {
        body = jsonDecode(text);
      } catch (_) {
        body = text;
      }
    }
    if (response.statusCode >= 400) {
      final err = body is Map ? (body['error'] as Map?) : null;
      throw ApiException(
        response.statusCode,
        (err?['code'] ?? 'api_error').toString(),
        (err?['message'] ?? 'Request failed (${response.statusCode})').toString(),
        hint: err?['hint']?.toString(),
        details: err?['details'],
      );
    }
    return body;
  }

  Future<dynamic> _json(String method, String path, {Map<String, String>? query, Object? body}) async {
    late http.Response response;
    try {
      final uri = _uri(path, query);
      switch (method) {
        case 'GET':
          response = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 60));
        case 'POST':
          response = await _http.post(uri, headers: {..._headers, 'Content-Type': 'application/json'}, body: body == null ? null : jsonEncode(body)).timeout(const Duration(seconds: 300));
        case 'PUT':
          response = await _http.put(uri, headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(body)).timeout(const Duration(seconds: 120));
        case 'PATCH':
          response = await _http.patch(uri, headers: {..._headers, 'Content-Type': 'application/json'}, body: jsonEncode(body)).timeout(const Duration(seconds: 120));
        case 'DELETE':
          response = await _http.delete(uri, headers: _headers).timeout(const Duration(seconds: 60));
        default:
          throw UnsupportedError(method);
      }
    } on SocketException catch (e) {
      throw ApiException(0, 'offline', 'Cannot reach the VELORA backend at $baseUrl. ${e.message}');
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The VELORA backend did not respond in time.');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'offline', 'Cannot reach the VELORA backend at $baseUrl. ${e.message}');
    }
    return _decode(response);
  }

  Future<Map<String, dynamic>> _multipart(String path, {required String fileField, required List<int> bytes, required String filename, Map<String, String> fields = const {}}) async {
    try {
      final request = http.MultipartRequest('POST', _uri(path));
      request.headers.addAll(_headers);
      fields.forEach((k, v) {
        if (v.isNotEmpty) request.fields[k] = v;
      });
      request.files.add(http.MultipartFile.fromBytes(fileField, bytes, filename: filename));
      final streamed = await request.send().timeout(const Duration(seconds: 900));
      final response = await http.Response.fromStream(streamed);
      return asMap(await _decode(response));
    } on SocketException catch (e) {
      throw ApiException(0, 'offline', 'Cannot reach the VELORA backend. ${e.message}');
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The upload timed out before finishing.');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'offline', 'Upload failed. ${e.message}');
    }
  }

  Future<Uint8List> _bytes(String path, {Map<String, String>? query}) async {
    try {
      final response = await _http.get(_uri(path, query), headers: _headers).timeout(const Duration(seconds: 120));
      if (response.statusCode >= 400) {
        await _decode(response);
      }
      return response.bodyBytes;
    } on SocketException catch (e) {
      throw ApiException(0, 'offline', 'Cannot reach the VELORA backend. ${e.message}');
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The audio download timed out.');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'offline', 'Download failed. ${e.message}');
    }
  }

  /// Stream an audio/binary endpoint straight to [target] without buffering
  /// the entire file into memory. Writes to a temporary sibling first.
  Future<int> downloadToFile(String path, File target, {Map<String, String>? query}) async {
    final part = File('${target.path}.part');
    IOSink? sink;
    try {
      final request = http.Request('GET', _uri(path, query))..headers.addAll(_headers);
      final streamed = await _http.send(request).timeout(const Duration(seconds: 120));
      if (streamed.statusCode >= 400) {
        final response = await http.Response.fromStream(streamed);
        await _decode(response);
      }
      await target.parent.create(recursive: true);
      sink = part.openWrite();
      var total = 0;
      await for (final chunk in streamed.stream.timeout(const Duration(seconds: 120))) {
        sink.add(chunk);
        total += chunk.length;
      }
      await sink.close();
      sink = null;
      if (await target.exists()) {
        await target.delete();
      }
      await part.rename(target.path);
      return total;
    } on SocketException catch (e) {
      throw ApiException(0, 'offline', 'Cannot reach the VELORA backend. ${e.message}');
    } on TimeoutException {
      throw ApiException(0, 'timeout', 'The audio download timed out.');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'offline', 'Download failed. ${e.message}');
    } finally {
      if (sink != null) {
        await sink.close();
      }
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
    }
  }

  // --- system -------------------------------------------------------------
  Future<Map<String, dynamic>> health() async => asMap(await _json('GET', '/health'));
  Future<Map<String, dynamic>> status() async => asMap(await _json('GET', '/status'));
  Future<Map<String, dynamic>> gpu() async => asMap(await _json('GET', '/gpu'));
  Future<Map<String, dynamic>> settings() async => asMap(await _json('GET', '/settings'));
  Future<Map<String, dynamic>> updateSettings({Map<String, dynamic>? prefs, Map<String, dynamic>? storage}) async =>
      asMap(await _json('PUT', '/settings', body: {if (prefs != null) 'prefs': prefs, if (storage != null) 'storage': storage}));
  Future<Map<String, dynamic>> storageLocations() async => asMap(await _json('GET', '/storage'));
  Future<List<Map<String, dynamic>>> backups() async => asMapList(await _json('GET', '/backups'));
  Future<Map<String, dynamic>> createBackup({String label = 'manual', bool includeGenerated = false}) async =>
      asMap(await _json('POST', '/backups?label=$label&include_generated=$includeGenerated'));
  Future<Map<String, dynamic>> restoreBackup(String filename) async => asMap(await _json('POST', '/backups/${Uri.encodeComponent(filename)}/restore'));
  Future<List<Map<String, dynamic>>> emotions() async => asMapList(await _json('GET', '/emotions'));
  Future<Map<String, dynamic>> expressionControls(String? modelId) async =>
      asMap(await _json('GET', '/expression/controls', query: {if (modelId != null) 'model_id': modelId}));

  // --- models -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> models() async => asMapList(await _json('GET', '/models'));
  Future<Map<String, dynamic>> modelStatus() async => asMap(await _json('GET', '/models/status'));
  Future<Map<String, dynamic>> loadModel(String modelId, {String device = 'auto'}) async =>
      asMap(await _json('POST', '/models/load', body: {'model_id': modelId, 'device': device}));
  Future<Map<String, dynamic>> unloadModel() async => asMap(await _json('POST', '/models/unload'));
  Future<Map<String, dynamic>> downloadModel(String modelId) async => asMap(await _json('POST', '/models/download/$modelId'));
  Future<Map<String, dynamic>> cancelDownload(String modelId) async => asMap(await _json('POST', '/models/download/$modelId/cancel'));
  Future<Map<String, dynamic>> deleteModel(String modelId) async => asMap(await _json('DELETE', '/models/$modelId'));
  Future<Map<String, dynamic>> trainingRequirements(String modelId) async => asMap(await _json('GET', '/models/$modelId/training-requirements'));

  // --- voices -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> voices({String? kind, String? query}) async => asMapList(await _json('GET', '/voices', query: {
        if (kind != null && kind != 'All') 'kind': kind.toLowerCase(),
        if (query != null && query.isNotEmpty) 'q': query,
      }));
  Future<Map<String, dynamic>> importVoice({required List<int> bytes, required String filename, required String name, String kind = 'cloned', String language = 'en', String description = ''}) async =>
      _multipart(kind == 'cloned' ? '/voices/clone' : '/voices', fileField: 'file', bytes: bytes, filename: filename, fields: {'name': name, 'kind': kind, 'language': language, 'description': description});
  Future<Map<String, dynamic>> updateVoice(String id, Map<String, dynamic> fields) async => asMap(await _json('PUT', '/voices/$id', body: fields));
  Future<void> deleteVoice(String id) async => await _json('DELETE', '/voices/$id');
  Future<Uint8List> voiceAudio(String id) => _bytes('/voices/$id/audio');
  Future<int> downloadVoiceAudio(String id, File target) => downloadToFile('/voices/$id/audio', target);
  Future<List<double>> voiceWaveform(String id) async {
    final data = asMap(await _json('GET', '/voices/$id/waveform'));
    return (data['peaks'] as List? ?? const []).map((e) => toDouble(e)).toList();
  }
  Future<Map<String, dynamic>> previewVoice(String id, {String text = '', String? modelId}) async =>
      asMap(await _json('POST', '/voices/$id/preview', body: {'text': text, 'model_id': modelId}));

  // --- speech / jobs / assets ---------------------------------------------
  Future<Map<String, dynamic>> submitSpeech(Map<String, dynamic> params) async => asMap(await _json('POST', '/jobs', body: {'kind': 'speech', 'params': params}));
  Future<Map<String, dynamic>> job(String id) async => asMap(await _json('GET', '/jobs/$id'));
  Future<List<Map<String, dynamic>>> jobs({String? kind}) async => asMapList(await _json('GET', '/jobs', query: {if (kind != null) 'kind': kind}));
  Future<Map<String, dynamic>> cancelJob(String id) async => asMap(await _json('POST', '/jobs/$id/cancel'));
  Future<Uint8List> assetBytes(String id) => _bytes('/assets/$id');
  Future<int> downloadAssetToFile(String id, File target) => downloadToFile('/assets/$id', target);
  Future<Map<String, dynamic>> assetInfo(String id) async => asMap(await _json('GET', '/assets/$id/info'));
  Future<List<double>> assetWaveform(String id) async {
    final data = asMap(await _json('GET', '/assets/$id/waveform'));
    return (data['peaks'] as List? ?? const []).map((e) => toDouble(e)).toList();
  }
  Future<Map<String, dynamic>> exportAsset(String id, {String format = 'wav', int? sampleRate, double? normalizeLufs, String? filename}) async =>
      asMap(await _json('POST', '/assets/$id/export', body: {
        'format': format,
        if (sampleRate != null) 'sample_rate': sampleRate,
        if (normalizeLufs != null) 'normalize_lufs': normalizeLufs,
        if (filename != null) 'filename': filename,
      }));
  Future<void> deleteAsset(String id) async => await _json('DELETE', '/assets/$id');
  Future<List<Map<String, dynamic>>> history() async => asMapList(await _json('GET', '/history'));

  // --- dialogue projects ---------------------------------------------------
  Future<List<Map<String, dynamic>>> projects({String? kind}) async => asMapList(await _json('GET', '/projects', query: {if (kind != null) 'kind': kind}));
  Future<Map<String, dynamic>> createProject(String name, {String kind = 'dialogue'}) async => asMap(await _json('POST', '/projects', body: {'name': name, 'kind': kind}));
  Future<Map<String, dynamic>> project(String id) async => asMap(await _json('GET', '/projects/$id'));
  Future<void> deleteProject(String id) async => await _json('DELETE', '/projects/$id');
  Future<Map<String, dynamic>> createScene(String projectId, String title) async => asMap(await _json('POST', '/projects/$projectId/scenes', body: {'title': title}));
  Future<Map<String, dynamic>> scene(String id) async => asMap(await _json('GET', '/scenes/$id'));
  Future<Map<String, dynamic>> createCharacter(String projectId, String name, {String? voiceId}) async =>
      asMap(await _json('POST', '/projects/$projectId/characters', body: {'name': name, 'voice_id': voiceId}));
  Future<Map<String, dynamic>> updateCharacter(String id, Map<String, dynamic> fields) async => asMap(await _json('PATCH', '/characters/$id', body: fields));
  Future<Map<String, dynamic>> addLine(String sceneId, {String text = '', String? characterId, String? voiceId, String emotion = 'neutral'}) async =>
      asMap(await _json('POST', '/scenes/$sceneId/lines', body: {'text': text, 'character_id': characterId, 'voice_id': voiceId, 'emotion': emotion}));
  Future<Map<String, dynamic>> updateLine(String id, Map<String, dynamic> fields) async => asMap(await _json('PATCH', '/lines/$id', body: fields));
  Future<void> deleteLine(String id) async => await _json('DELETE', '/lines/$id');
  Future<Map<String, dynamic>> generateLine(String id, {String? modelId}) async =>
      asMap(await _json('POST', '/lines/$id/generate', query: {if (modelId != null) 'model_id': modelId}));
  Future<Map<String, dynamic>> generateScene(String sceneId, {String? modelId}) async =>
      asMap(await _json('POST', '/scenes/$sceneId/generate', query: {if (modelId != null) 'model_id': modelId}));
  Future<Map<String, dynamic>> exportScene(String sceneId, {double gapMs = 350}) async =>
      asMap(await _json('POST', '/scenes/$sceneId/export', query: {'gap_ms': '$gapMs'}));

  // --- dubbing -------------------------------------------------------------
  Future<List<Map<String, dynamic>>> dubbingJobs() async => asMapList(await _json('GET', '/dubbing/jobs'));
  Future<Map<String, dynamic>> importDubbing({required List<int> bytes, required String filename, String targetLanguage = 'es'}) async =>
      _multipart('/dubbing/jobs', fileField: 'file', bytes: bytes, filename: filename, fields: {'target_language': targetLanguage});
  Future<Map<String, dynamic>> dubbingJob(String id) async => asMap(await _json('GET', '/dubbing/jobs/$id'));
  Future<void> deleteDubbingJob(String id) async => await _json('DELETE', '/dubbing/jobs/$id');
  Future<Uint8List> dubbingPreview(String id) => _bytes('/dubbing/jobs/$id/preview');
  Future<Map<String, dynamic>> extractDubbingAudio(String id) async => asMap(await _json('POST', '/dubbing/jobs/$id/extract'));
  Future<Map<String, dynamic>> transcribeDubbing(String id, {String? language, String modelSize = 'small'}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$id/transcribe', body: {'language': language, 'model_size': modelSize}));
  Future<Map<String, dynamic>> diarizeDubbing(String id) async => asMap(await _json('POST', '/dubbing/jobs/$id/diarize', body: {}));
  Future<Map<String, dynamic>> translateDubbing(String id, String targetLanguage, {String? provider}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$id/translate', body: {'target_language': targetLanguage, 'provider': provider}));
  Future<Map<String, dynamic>> assignDubbingVoice(String id, String speaker, String? voiceId, {String? characterName}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$id/assign-voice', body: {'speaker': speaker, 'voice_id': voiceId, 'character_name': characterName}));
  Future<Map<String, dynamic>> updateDubbingSegment(String id, Map<String, dynamic> fields) async => asMap(await _json('PATCH', '/dubbing/segments/$id', body: fields));
  Future<Map<String, dynamic>> deleteDubbingSegment(String id) async => asMap(await _json('DELETE', '/dubbing/segments/$id'));
  Future<Map<String, dynamic>> addDubbingSegment(String dubbingId, {required double start, required double end, required String text, String speaker = 'Speaker 1'}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$dubbingId/segments', body: {'start': start, 'end': end, 'text': text, 'speaker': speaker}));
  Future<Map<String, dynamic>> generateDubbingSegment(String id, {String? modelId, bool autoFit = false}) async =>
      asMap(await _json('POST', '/dubbing/segments/$id/generate', query: {'auto_fit': '$autoFit', if (modelId != null) 'model_id': modelId}));
  Future<Map<String, dynamic>> generateDubbingAll(String dubbingId, {String? modelId, bool autoFit = false}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$dubbingId/generate', body: {'model_id': modelId, 'auto_fit': autoFit}));
  Future<String> dubbingSubtitles(String id, {String fmt = 'srt'}) async {
    final bytes = await _bytes('/dubbing/jobs/$id/subtitles', query: {'fmt': fmt});
    return utf8.decode(bytes, allowMalformed: true);
  }
  Future<Map<String, dynamic>> saveDubbingSubtitles(String id, String content, {String fmt = 'srt'}) async =>
      asMap(await _json('PUT', '/dubbing/jobs/$id/subtitles', body: {'content': content, 'fmt': fmt}));
  Future<Map<String, dynamic>> exportDubbing(String id, {double? originalGainDb = -12.0, bool includeSubtitles = true, String? filename}) async =>
      asMap(await _json('POST', '/dubbing/jobs/$id/export', body: {
        'original_gain_db': originalGainDb,
        'include_subtitles': includeSubtitles,
        if (filename != null && filename.trim().isNotEmpty) 'filename': filename.trim(),
      }));

  // --- audio workshop ------------------------------------------------------
  Future<List<Map<String, dynamic>>> workshopClips() async => asMapList(await _json('GET', '/workshop'));
  Future<Map<String, dynamic>> workshopImport({required List<int> bytes, required String filename}) async =>
      _multipart('/workshop/import', fileField: 'file', bytes: bytes, filename: filename);
  Future<Map<String, dynamic>> workshopDetails(String assetId) async => asMap(await _json('GET', '/workshop/$assetId'));
  Future<Map<String, dynamic>> workshopProcess(String assetId, Map<String, dynamic> options) async =>
      asMap(await _json('POST', '/workshop/$assetId/process', body: options));
  Future<Map<String, dynamic>> workshopStitch(List<String> assetIds, {double gapMs = 0, String outputFormat = 'wav'}) async =>
      asMap(await _json('POST', '/workshop/stitch', body: {'asset_ids': assetIds, 'gap_ms': gapMs, 'output_format': outputFormat}));
  Future<List<Map<String, dynamic>>> workshopBatch(List<String> assetIds, Map<String, dynamic> options) async =>
      asMapList(await _json('POST', '/workshop/batch', body: {'asset_ids': assetIds, 'options': options}));

  // --- developer hub -------------------------------------------------------
  Future<Map<String, dynamic>> developerInfo() async => asMap(await _json('GET', '/developer'));
  Future<List<Map<String, dynamic>>> apiKeys() async => asMapList(await _json('GET', '/keys'));
  Future<Map<String, dynamic>> createApiKey(String name) async => asMap(await _json('POST', '/keys', body: {'name': name}));
  Future<Map<String, dynamic>> revokeApiKey(String id) async => asMap(await _json('POST', '/keys/$id/revoke'));
  Future<List<Map<String, dynamic>>> requestLogs() async => asMapList(await _json('GET', '/logs'));
  Future<void> clearLogs() async => await _json('DELETE', '/logs');

  // --- training ------------------------------------------------------------
  Future<List<Map<String, dynamic>>> trainingDatasets() async => asMapList(await _json('GET', '/training/datasets'));
  Future<Map<String, dynamic>> createTrainingDataset(List<({String name, List<int> bytes})> files) async {
    final request = http.MultipartRequest('POST', _uri('/training/datasets'));
    request.headers.addAll(_headers);
    for (final f in files) {
      request.files.add(http.MultipartFile.fromBytes('files', f.bytes, filename: f.name));
    }
    final streamed = await request.send().timeout(const Duration(seconds: 600));
    final response = await http.Response.fromStream(streamed);
    return asMap(await _decode(response));
  }
  Future<Map<String, dynamic>> startTraining(Map<String, dynamic> body) async => asMap(await _json('POST', '/training/start', body: body));

  // --- static helpers ------------------------------------------------------
  Future<Uint8List> fetchUrl(String url) async {
    final response = await _http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
    return response.bodyBytes;
  }

  Future<({int status, String? version})> checkLatestRelease() async {
    try {
      final uri = Uri.parse('https://api.github.com/repos/CodeWithAN5H/VELORA/releases/latest');
      final response = await _http.get(uri, headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) return (status: 404, version: null);
      if (response.statusCode != 200) return (status: response.statusCode, version: null);
      final data = asMap(jsonDecode(response.body));
      return (status: 200, version: data['tag_name']?.toString());
    } catch (_) {
      return (status: 0, version: null);
    }
  }

  void close() => _http.close();
}
