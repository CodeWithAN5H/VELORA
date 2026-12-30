import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../services/api_client.dart';
import '../services/audio_service.dart';
import '../utils/format.dart';

class ToastItem {
  ToastItem({required this.title, this.description = '', this.type = 'info', this.id = 0});
  final String title;
  final String description;
  final String type;
  final int id;
}

class InitStep {
  InitStep(this.label, this.done, [this.failed = false]);
  final String label;
  final bool done;
  final bool failed;
}

/// Global application state: backend connection, library caches, navigation, toasts.
class AppState extends ChangeNotifier {
  AppState({ApiClient? api}) : api = api ?? ApiClient() {
    audio = AudioService(
      this.api,
      onError: (msg) => toast(msg, type: 'error'),
    );
  }

  final ApiClient api;
  late final AudioService audio;

  // --- backend -------------------------------------------------------------
  String backendState = 'connecting'; // connecting | online | offline
  Map<String, dynamic>? health;
  Map<String, dynamic>? status;
  Map<String, dynamic>? developer;
  Map<String, dynamic> prefs = {};
  Map<String, dynamic> storageLocations = {};
  List<Map<String, dynamic>> models = [];
  List<Map<String, dynamic>> voices = [];
  List<Map<String, dynamic>> history = [];
  List<Map<String, dynamic>> emotions = [];
  List<Map<String, dynamic>> jobs = [];

  // --- launch --------------------------------------------------------------
  String initStep = 'Loading configuration…';
  double? initProgress;
  String? initError;
  List<InitStep> initSteps = [];
  bool safeMode = false;
  bool booted = false;

  // --- shell ---------------------------------------------------------------
  int screenIndex = 0;
  bool sidebarCollapsed = false;
  int pendingVoiceId = 0;
  String? selectedVoiceId;
  String? selectedModelId;
  List<ToastItem> toasts = [];
  List<Map<String, dynamic>> notifications = [];
  int _toastSeq = 0;

  Timer? _pollTimer;
  Timer? _wsReconnectTimer;
  WebSocket? _ws;
  StreamSubscription<dynamic>? _wsSub;
  bool _wsConnected = false;
  DateTime? _lastWsDownloadEvent;
  bool _disposed = false;
  final Map<String, Map<String, dynamic>> _liveJobs = {};

  bool get reducedMotion => asMap(prefs['appearance'])['reduced_motion'] == true;
  Map<String, dynamic>? get loadedModel {
    final m = asMap(status?['models']?['loaded_model']);
    return m.isEmpty ? null : m;
  }

  String get loadedModelId => loadedModel?['id']?.toString() ?? '';
  Map<String, dynamic>? get gpuInfo {
    final gpu = status?['models']?['gpu'];
    return gpu is Map<String, dynamic> && gpu['available'] == true ? gpu : null;
  }

  List<Map<String, dynamic>> get installedModels => models.where((m) => m['installed'] == true).toList();
  Map<String, dynamic>? modelById(String? id) {
    if (id == null) return null;
    for (final m in models) {
      if (m['id'] == id) return m;
    }
    return null;
  }

  Map<String, dynamic>? voiceById(String? id) {
    if (id == null) return null;
    for (final v in voices) {
      if (v['id'] == id) return v;
    }
    return null;
  }

  List<Map<String, dynamic>> get usableVoices => voices.where((v) => v['kind'] == 'reference' || v['kind'] == 'cloned' || v['kind'] == 'trained').toList();

  String get activeModelId {
    if (selectedModelId != null && installedModels.any((m) => m['id'] == selectedModelId)) return selectedModelId!;
    if (loadedModelId.isNotEmpty) return loadedModelId;
    final installed = installedModels.where((m) => m['environment_ready'] == true).toList();
    if (installed.isNotEmpty) {
      final defaults = installed.where((m) => m['default'] == true).toList();
      return ((defaults.isNotEmpty ? defaults : installed).first['id'] ?? '').toString();
    }
    return '';
  }

  // --- initialization ------------------------------------------------------
  Future<void> initialize({bool useSafeMode = false}) async {
    if (useSafeMode) {
      safeMode = true;
      backendState = 'offline';
      initError = null;
      booted = true;
      initStep = 'Safe mode';
      notifyListeners();
      return;
    }
    initError = null;
    safeMode = false;
    backendState = 'connecting';
    initSteps = [];
    notifyListeners();
    try {
      initStep = 'Loading configuration…';
      initSteps.add(InitStep(initStep, false));
      notifyListeners();
      final settings = await api.settings();
      prefs = asMap(settings['prefs']);
      storageLocations = asMap(settings['storage']);
      sidebarCollapsed = asMap(prefs['appearance'])['sidebar_collapsed'] == true;

      initStep = 'Connecting local API…';
      initSteps.add(InitStep(initStep, false));
      notifyListeners();
      health = await api.health();

      initStep = 'Connecting model manager…';
      initSteps.add(InitStep(initStep, false));
      notifyListeners();
      models = await api.models();

      initStep = 'Verifying storage paths…';
      initSteps.add(InitStep(initStep, false));
      notifyListeners();
      storageLocations = asMap((await api.storageLocations())['locations']);

      initStep = 'Indexing voice library…';
      initSteps.add(InitStep(initStep, false));
      notifyListeners();
      voices = await api.voices();

      initStep = 'Studio ready';
      initSteps = initSteps.map((s) => InitStep(s.label, true)).toList();
      notifyListeners();
      await refreshStatus();
      await refreshHistory();
      emotions = await api.emotions();
      developer = await api.developerInfo();
      backendState = 'online';
      booted = true;
      _connectWebSocket();
      _startPolling();
      notifyListeners();
    } on ApiException catch (e) {
      initError = e.hint == null ? e.message : '${e.message}\n${e.hint}';
      initSteps = [
        ...initSteps.take(initSteps.length - 1),
        InitStep(initStep, false, true),
      ];
      backendState = 'offline';
      notifyListeners();
    } catch (e) {
      initError = '$e';
      backendState = 'offline';
      notifyListeners();
    }
  }

  Future<void> retryConnection() async {
    backendState = 'connecting';
    notifyListeners();
    await initialize();
  }

  Uri _wsUri() {
    final base = Uri.parse(api.baseUrl.replaceAll(RegExp(r'/$'), ''));
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    final query = <String, String>{
      if (api.apiKey != null && api.apiKey!.isNotEmpty) 'api_key': api.apiKey!,
    };
    return base.replace(scheme: scheme, path: '${base.path}/v1/ws', queryParameters: query.isEmpty ? null : query);
  }

  Future<void> _connectWebSocket() async {
    if (_disposed || safeMode || backendState != 'online') return;
    _wsReconnectTimer?.cancel();
    await _closeWebSocket();
    try {
      final socket = await WebSocket.connect(_wsUri().toString()).timeout(const Duration(seconds: 6));
      if (_disposed) {
        await socket.close();
        return;
      }
      _ws = socket;
      _wsConnected = true;
      _wsSub = socket.listen(
        _handleWsMessage,
        onError: (_) => _scheduleWsReconnect(),
        onDone: () => _scheduleWsReconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _wsConnected = false;
      _scheduleWsReconnect();
    }
  }

  void _handleWsMessage(dynamic raw) {
    if (_disposed || raw is! String) return;
    try {
      final msg = asMap(jsonDecode(raw));
      final event = (msg['event'] ?? '').toString();
      final data = asMap(msg['data']);
      if (event == 'ping') return;
      if (event == 'status') {
        final currentModels = asMap(status?['models']);
        status = {
          ...?status,
          'models': {
            ...currentModels,
            if (data.containsKey('loaded_model_id')) 'loaded_model_id': data['loaded_model_id'],
            if (data.containsKey('gpu')) 'gpu': data['gpu'],
          },
          if (data.containsKey('active_jobs')) 'active_jobs': data['active_jobs'],
        };
        notifyListeners();
        return;
      }
      if (event.startsWith('model.download.')) {
        _lastWsDownloadEvent = DateTime.now();
        final modelId = data['model_id']?.toString();
        if (modelId != null && modelId.isNotEmpty) {
          models = models.map((m) {
            if (m['id']?.toString() != modelId) return m;
            final next = Map<String, dynamic>.from(m);
            next['download'] = data;
            if (event == 'model.download.completed') {
              next['status'] = 'installed';
              next['installed'] = true;
            } else if (event == 'model.download.cancelled') {
              next['status'] = 'not_installed';
            } else if (event == 'model.download.error') {
              next['status'] = 'error';
            } else {
              next['status'] = 'downloading';
            }
            return next;
          }).toList();
          notifyListeners();
          if (event == 'model.download.completed') {
            refreshModels().catchError((_) {});
          }
        }
        return;
      }
      if (event.startsWith('job.')) {
        final jobId = data['id']?.toString();
        if (jobId != null && jobId.isNotEmpty) {
          _liveJobs[jobId] = data;
        }
      }
    } catch (_) {}
  }

  void _scheduleWsReconnect() {
    _wsConnected = false;
    _wsSub?.cancel();
    _wsSub = null;
    _ws = null;
    if (_disposed || safeMode || backendState != 'online') return;
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(const Duration(seconds: 8), () {
      _connectWebSocket();
    });
  }

  Future<void> _closeWebSocket() async {
    _wsConnected = false;
    final sub = _wsSub;
    _wsSub = null;
    await sub?.cancel();
    final socket = _ws;
    _ws = null;
    try {
      await socket?.close();
    } catch (_) {}
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (backendState != 'online' || safeMode) return;
      try {
        await refreshStatus(notify: true);
        if (!_wsConnected) {
          _connectWebSocket();
        }
        // Keep polling models during active downloads if WS progress hasn't arrived recently.
        final hasDownload = models.any((m) => m['status'] == 'downloading');
        final wsDownloadStale = _lastWsDownloadEvent == null || DateTime.now().difference(_lastWsDownloadEvent!).inSeconds >= 3;
        if (hasDownload && (!_wsConnected || wsDownloadStale)) {
          models = await api.models();
          notifyListeners();
        }
      } catch (_) {
        // A single failed poll does not flip the UI to offline; explicit actions report errors.
      }
    });
  }

  Future<void> refreshStatus({bool notify = true}) async {
    status = await api.status();
    if (notify) notifyListeners();
  }

  Future<void> refreshModels() async {
    models = await api.models();
    notifyListeners();
  }

  Future<void> refreshVoices() async {
    voices = await api.voices();
    notifyListeners();
  }

  Future<void> refreshHistory() async {
    history = await api.history();
    notifyListeners();
  }

  Future<void> refreshJobs() async {
    jobs = await api.jobs();
    notifyListeners();
  }

  Future<void> refreshDeveloper() async {
    developer = await api.developerInfo();
    notifyListeners();
  }

  Future<void> refreshPrefs() async {
    final settings = await api.settings();
    prefs = asMap(settings['prefs']);
    storageLocations = asMap(settings['storage']);
    notifyListeners();
  }

  Future<void> updatePrefs(Map<String, dynamic> patch) async {
    final result = await api.updateSettings(prefs: patch);
    prefs = asMap(result['prefs']);
    storageLocations = asMap(result['storage']);
    notifyListeners();
  }

  /// Wait for a job until it reaches a terminal state, preferring live
  /// WebSocket events when connected and falling back to light polling.
  Future<Map<String, dynamic>> waitJob(String jobId, {void Function(Map<String, dynamic>)? onUpdate, Duration timeout = const Duration(minutes: 20)}) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final live = _liveJobs[jobId];
      Map<String, dynamic> job;
      if (live != null && _wsConnected) {
        job = live;
        final state = job['status']?.toString();
        if (state == 'completed' || state == 'failed' || state == 'cancelled') {
          _liveJobs.remove(jobId);
          // Fetch full canonical job record once at completion.
          job = await api.job(jobId);
          onUpdate?.call(job);
          return job;
        }
        onUpdate?.call(job);
      } else {
        job = await api.job(jobId);
        onUpdate?.call(job);
        final state = job['status']?.toString();
        if (state == 'completed' || state == 'failed' || state == 'cancelled') {
          _liveJobs.remove(jobId);
          return job;
        }
      }
      if (DateTime.now().isAfter(deadline)) {
        throw ApiException(0, 'timeout', 'The job did not finish in time.');
      }
      await Future.delayed(Duration(milliseconds: _wsConnected ? 500 : 400));
    }
  }

  // --- shell ---------------------------------------------------------------
  void navigate(int index) {
    if (screenIndex == index) return;
    screenIndex = index;
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarCollapsed = !sidebarCollapsed;
    notifyListeners();
    updatePrefs({
      'appearance': {'sidebar_collapsed': sidebarCollapsed},
    }).catchError((_) {});
  }

  void useVoiceInGenerate(String voiceId) {
    selectedVoiceId = voiceId;
    pendingVoiceId++;
    screenIndex = 0;
    notifyListeners();
  }

  void selectModel(String modelId) {
    selectedModelId = modelId;
    notifyListeners();
  }

  // --- toasts & notifications ----------------------------------------------
  void toast(String title, {String description = '', String type = 'info'}) {
    final item = ToastItem(title: title, description: description, type: type, id: ++_toastSeq);
    toasts = [...toasts, item];
    notifyListeners();
    Timer(const Duration(milliseconds: 3200), () {
      toasts = toasts.where((t) => t.id != item.id).toList();
      notifyListeners();
    });
  }

  void toastError(Object error) {
    if (error is ApiException) {
      toast(error.message, description: error.hint ?? (error.code == 'offline' ? '' : 'Code: ${error.code}'), type: 'error');
    } else {
      toast('Operation failed', description: '$error', type: 'error');
    }
  }

  void notifyInfo(String title, String description) {
    notifications = [
      {'title': title, 'description': description, 'time': DateTime.now().toIso8601String()},
      ...notifications,
    ].take(20).toList();
    notifyListeners();
  }

  void clearNotifications() {
    notifications = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    _wsReconnectTimer?.cancel();
    _wsSub?.cancel();
    _ws?.close();
    audio.dispose();
    api.close();
    super.dispose();
  }
}
