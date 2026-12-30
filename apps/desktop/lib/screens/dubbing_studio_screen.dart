import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

const _targetLanguages = <String, String>{
  'es': 'Spanish (ES)',
  'en': 'English',
  'fr': 'French',
  'de': 'German',
  'hi': 'Hindi',
  'it': 'Italian',
  'pt': 'Portuguese',
  'ja': 'Japanese',
  'zh': 'Chinese',
  'ar': 'Arabic',
  'ko': 'Korean',
  'ru': 'Russian',
};

class DubbingStudioScreen extends StatefulWidget {
  const DubbingStudioScreen({super.key});

  @override
  State<DubbingStudioScreen> createState() => _DubbingStudioScreenState();
}

class _DubbingStudioScreenState extends State<DubbingStudioScreen> {
  List<Map<String, dynamic>> _jobs = [];
  String? _jobId;
  Map<String, dynamic>? _job;
  List<Map<String, dynamic>> _segments = [];
  String? _selectedSegmentId;
  Uint8List? _previewBytes;
  List<double> _peaks = const [];
  bool _loading = false;
  bool _busy = false;
  String _busyMessage = '';
  double _progress = 0;
  double _bgGainDb = -12;
  bool _keepOriginal = false;
  bool _autoFit = false;
  bool _includeSubtitles = true;

  // Persistent inspector controllers (prevent rebuild cursor reset & leaks).
  final _sourceController = TextEditingController();
  final _translatedController = TextEditingController();
  final _sourceFocus = FocusNode();
  final _translatedFocus = FocusNode();
  String? _boundSegmentId;
  Timer? _saveDebounce;
  String? _pendingSaveSegId;
  String? _pendingSource;
  String? _pendingTranslated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _flushPendingSave();
    _saveDebounce?.cancel();
    _sourceController.dispose();
    _translatedController.dispose();
    _sourceFocus.dispose();
    _translatedFocus.dispose();
    super.dispose();
  }

  void _syncInspectorControllers(Map<String, dynamic>? seg) {
    final nextId = seg?['id']?.toString();
    if (nextId != _boundSegmentId) {
      _flushPendingSave();
      _boundSegmentId = nextId;
      _sourceController.text = (seg?['source_text'] ?? '').toString();
      _translatedController.text = (seg?['translated_text'] ?? '').toString();
    } else if (seg != null) {
      if (!_sourceFocus.hasFocus && _pendingSource == null) {
        final remote = (seg['source_text'] ?? '').toString();
        if (_sourceController.text != remote) _sourceController.text = remote;
      }
      if (!_translatedFocus.hasFocus && _pendingTranslated == null) {
        final remote = (seg['translated_text'] ?? '').toString();
        if (_translatedController.text != remote) _translatedController.text = remote;
      }
    }
  }

  Future<void> _reload({String? selectId}) async {
    final app = context.read<AppState>();
    if (app.backendState != 'online') return;
    setState(() => _loading = true);
    try {
      _jobs = await app.api.dubbingJobs();
      final target = selectId ?? _jobId ?? (_jobs.isNotEmpty ? _jobs.first['id']?.toString() : null);
      if (target != null && _jobs.any((j) => j['id'] == target)) {
        _jobId = target;
        await _loadJob(app);
      } else {
        _jobId = null;
        _job = null;
        _segments = [];
        _previewBytes = null;
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadJob(AppState app, {String? selectSegmentId}) async {
    if (_jobId == null) return;
    final job = await app.api.dubbingJob(_jobId!);
    _job = job;
    _segments = asMapList(job['segments']);
    final target = selectSegmentId ?? _selectedSegmentId;
    if (target != null && _segments.any((s) => s['id'] == target)) {
      _selectedSegmentId = target;
    } else {
      _selectedSegmentId = _segments.isNotEmpty ? _segments.first['id']?.toString() : null;
    }
    final meta = asMap(job['meta']);
    if (meta['preview'] != null) {
      try {
        _previewBytes = await app.api.dubbingPreview(_jobId!);
      } catch (_) {
        _previewBytes = null;
      }
    } else {
      _previewBytes = null;
    }
    await _loadPeaks(app);
    if (mounted) setState(() {});
  }

  Map<String, dynamic>? get _selectedSegment {
    if (_selectedSegmentId == null) return null;
    final m = _segments.where((s) => s['id'] == _selectedSegmentId).toList();
    return m.isEmpty ? null : m.first;
  }

  Future<void> _loadPeaks(AppState app) async {
    final seg = _selectedSegment;
    final assetId = seg?['audio_asset_id']?.toString();
    if (assetId == null || assetId.isEmpty) {
      _peaks = const [];
      return;
    }
    try {
      _peaks = await app.api.assetWaveform(assetId);
    } catch (_) {
      _peaks = const [];
    }
  }

  Future<Map<String, dynamic>?> _runJob(AppState app, Future<Map<String, dynamic>> Function() starter, String label, {Duration timeout = const Duration(minutes: 40)}) async {
    setState(() {
      _busy = true;
      _busyMessage = label;
      _progress = 0;
    });
    try {
      final job = await starter();
      final result = await app.waitJob(job['id'].toString(), timeout: timeout, onUpdate: (j) {
        if (!mounted) return;
        setState(() {
          _progress = toDouble(j['progress']);
          _busyMessage = (j['message'] ?? label).toString();
        });
      });
      if (result['status'] != 'completed') {
        final err = asMap(result['error']);
        throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? '$label failed.').toString(), hint: err['hint']?.toString());
      }
      return asMap(result['result']);
    } catch (e) {
      app.toastError(e);
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = 0;
        });
      }
    }
  }

  Future<void> _importVideo() async {
    final app = context.read<AppState>();
    final file = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'Video / Audio', extensions: ['mp4', 'mkv', 'mov', 'avi', 'webm', 'm4v', 'wav', 'mp3', 'flac', 'm4a'])]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    String language = 'es';
    final titleController = TextEditingController(text: file.name.split('.').first);
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Import Media for Dubbing',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Project title'),
            const SizedBox(height: 6),
            VeloraInput(controller: titleController),
            const SizedBox(height: 12),
            const FieldLabel('Target language'),
            const SizedBox(height: 6),
            VeloraSelect<String>(
              value: language,
              items: _targetLanguages.entries.map((e) => (value: e.key, label: e.value)).toList(),
              onChanged: (v) => setDialogState(() => language = v),
            ),
            const SizedBox(height: 10),
            Text('${file.name} · ${humanBytes(bytes.length)}. FFmpeg extracts the audio; transcription uses faster-whisper when installed.', style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Import', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      setState(() => _busy = true);
      final job = await app.api.importDubbing(bytes: bytes, filename: file.name, targetLanguage: language);
      _selectedSegmentId = null;
      await _reload(selectId: job['id']?.toString());
      app.toast('Media imported', description: '${job['title']} · ${formatTime(toDouble(asMap(job['meta'])['media']?['duration']))} · ${_targetLanguages[language] ?? language}', type: 'success');
      app.notifyInfo('Video imported for dubbing', '${job['title']} · target ${(_targetLanguages[language] ?? language)}');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transcribe() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    final result = await _runJob(app, () => app.api.transcribeDubbing(id, modelSize: 'small'), 'Transcribing speech');
    await _loadJob(app);
    if (result != null) {
      app.toast('Transcription ready', description: '${asMapList(result['segments']).length} segments · language ${result['language'] ?? 'auto'}', type: 'success');
    }
  }

  Future<void> _diarize() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      final result = await app.api.diarizeDubbing(id);
      await _loadJob(app);
      final speakers = (result['speakers'] as List? ?? const []).map((e) => e.toString()).toList();
      app.toast('Speaker detection finished', description: speakers.isEmpty ? 'Assign speakers manually.' : '${speakers.length} speaker(s): ${speakers.join(', ')}', type: 'success');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _translate() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    String language = (_job?['target_language'] ?? 'es').toString();
    String provider = 'auto';
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Translate Dialogue',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Target language'),
            const SizedBox(height: 6),
            VeloraSelect<String>(
              value: language,
              items: _targetLanguages.entries.map((e) => (value: e.key, label: e.value)).toList(),
              onChanged: (v) => setDialogState(() => language = v),
            ),
            const SizedBox(height: 12),
            const FieldLabel('Translation provider'),
            const SizedBox(height: 6),
            VeloraSelect<String>(
              value: provider,
              items: const [
                (value: 'auto', label: 'Auto (local LLM → Argos → manual)'),
                (value: 'local-llm', label: 'Local LLM server (OpenAI-compatible)'),
                (value: 'argos', label: 'Argos Translate (offline package)'),
                (value: 'manual', label: 'Manual (keep source text, edit lines)'),
              ],
              onChanged: (v) => setDialogState(() => provider = v),
            ),
            const SizedBox(height: 10),
            Text('Translation adapts meaning and tone instead of literal wording. "Auto" falls back to manual when no local provider is configured.', style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Translate', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    final result = await _runJob(app, () => app.api.translateDubbing(id, language, provider: provider == 'auto' ? null : provider), 'Translating dialogue');
    await _loadJob(app);
    if (result != null) {
      final adapter = result['provider'] ?? 'manual';
      app.toast('Translation finished', description: adapter == 'manual' ? 'Source text copied. Edit the adapted lines manually.' : 'Provider: $adapter', type: adapter == 'manual' ? 'warning' : 'success');
    }
  }

  Future<void> _generateAll() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    final result = await _runJob(app, () => app.api.generateDubbingAll(id, modelId: app.activeModelId.isEmpty ? null : app.activeModelId, autoFit: _autoFit), 'Generating dubbed dialogue');
    await _loadJob(app);
    if (result != null) {
      final done = asMapList(result['generated']).length;
      final errors = asMapList(result['errors']);
      app.notifyInfo('Dubbing generation finished', '$done segments rendered${errors.isEmpty ? '' : ', ${errors.length} failed'}');
      app.toast(errors.isEmpty ? 'Dubbed segments generated' : 'Some segments failed', description: errors.isEmpty ? '$done segments ready' : errors.map((e) => e['error']).take(2).join(' · '), type: errors.isEmpty ? 'success' : 'warning');
    }
  }

  Future<void> _regenerateSegment() async {
    final app = context.read<AppState>();
    final seg = _selectedSegment;
    if (seg == null) return;
    final result = await _runJob(app, () => app.api.generateDubbingSegment(seg['id'].toString(), modelId: app.activeModelId.isEmpty ? null : app.activeModelId, autoFit: _autoFit), 'Re-synthesizing segment');
    await _loadJob(app, selectSegmentId: seg['id']?.toString());
    if (result != null) {
      final timing = asMap(asMap(result['meta'])['timing']);
      app.toast('Segment regenerated', description: 'Drift ${toDouble(timing['drift']).toStringAsFixed(2)} s${timing['tempo'] != null && toDouble(timing['tempo']) != 1 ? ' · tempo ${timing['tempo']}×' : ''}', type: timing['on_sync'] == true ? 'success' : 'warning');
    }
  }

  Future<void> _exportVideo() async {
    final app = context.read<AppState>();
    final id = _jobId;
    final job = _job;
    if (id == null || job == null) return;
    bool subtitles = _includeSubtitles;
    String filenameControllerText = '${job['title']}_dub_${job['target_language']}';
    final filenameController = TextEditingController(text: filenameControllerText);
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Export Dubbed Video',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Filename'),
            const SizedBox(height: 6),
            VeloraInput(controller: filenameController, mono: true),
            const SizedBox(height: 10),
            VeloraSwitchRow(title: 'Embed subtitles (mov_text)', description: 'Uses edited subtitles or generates SRT from segments', value: subtitles, onChanged: (v) => setDialogState(() => subtitles = v)),
            const SizedBox(height: 6),
            Text(_keepOriginal ? 'Original audio is mixed at ${_bgGainDb.toStringAsFixed(0)} dB under the dubbed dialogue. Video copy keeps the original picture untouched.' : 'Original audio is muted. The export keeps the dubbed dialogue and copies the original picture untouched.', style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Export', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final asset = await app.api.exportDubbing(
        id,
        originalGainDb: _keepOriginal ? _bgGainDb : null,
        includeSubtitles: subtitles,
        filename: filenameController.text.trim().isEmpty ? null : filenameController.text.trim(),
      );
      final filename = asMap(asset['meta'])['filename']?.toString() ?? 'dubbed.mp4';
      final location = await getSaveLocation(suggestedName: filename);
      if (location == null) {
        await app.api.deleteAsset(asset['id'].toString());
        return;
      }
      final bytes = await app.api.assetBytes(asset['id'].toString());
      await XFile.fromData(Uint8List.fromList(bytes)).saveTo(location.path);
      app.toast('Dub exported', description: location.path, type: 'success');
      app.notifyInfo('Dubbed video exported', '$filename · ${humanBytes(bytes.length)}');
      await _loadJob(app);
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editSubtitles() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    try {
      final srt = await app.api.dubbingSubtitles(id);
      if (!mounted) return;
      final controller = TextEditingController(text: srt);
      final ok = await showVeloraDialog<bool>(
        context: context,
        title: 'Subtitles (SRT)',
        width: 560,
        content: VeloraTextarea(controller: controller, minLines: 12, hint: '1\\n00:00:00,000 --> 00:00:03,000\\nSubtitle text'),
        actions: [
          VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
          VeloraButton(label: 'Save Subtitles', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
        ],
      );
      if (ok != true) return;
      await app.api.saveDubbingSubtitles(id, controller.text, fmt: 'srt');
      app.toast('Subtitles saved', description: 'Used for the next video export.', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _deleteJob() async {
    final app = context.read<AppState>();
    final id = _jobId;
    if (id == null) return;
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Delete Dubbing Job',
      width: 420,
      content: Text('Delete this dubbing job and its working files? Generated audio assets stay in history.', style: veloraText(size: 13, color: VeloraColors.textSecondary)),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Delete', variant: VeloraButtonVariant.danger, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.deleteDubbingJob(id);
      _jobId = null;
      _job = null;
      _segments = [];
      await _reload();
      app.toast('Dubbing job deleted', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  void _scheduleTranscriptSave(Map<String, dynamic> seg, {String? source, String? translated}) {
    final segId = seg['id'].toString();
    if (_pendingSaveSegId != null && _pendingSaveSegId != segId) {
      _flushPendingSave();
    }
    _pendingSaveSegId = segId;
    if (source != null) {
      _pendingSource = source;
      seg['source_text'] = source;
    }
    if (translated != null) {
      _pendingTranslated = translated;
      seg['translated_text'] = translated;
    }
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _flushPendingSave);
  }

  Future<void> _flushPendingSave() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    final segId = _pendingSaveSegId;
    final source = _pendingSource;
    final translated = _pendingTranslated;
    _pendingSaveSegId = null;
    _pendingSource = null;
    _pendingTranslated = null;
    if (segId == null || (source == null && translated == null)) return;
    if (!mounted) return;
    final app = context.read<AppState>();
    try {
      await app.api.updateDubbingSegment(segId, {
        if (source != null) 'source_text': source,
        if (translated != null) 'translated_text': translated,
      });
    } catch (e) {
      if (mounted) app.toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.backendState != 'online') {
      return const EmptyState(iconSvg: 'nav-dubbing-studio', title: 'Backend offline', description: 'Reconnect to the local VELORA API to dub video.');
    }
    if (!_loading && _jobs.isEmpty) {
      return EmptyState(
        iconSvg: 'nav-dubbing-studio',
        title: 'No video loaded',
        description: 'Import an MP4, MOV, MKV or other FFmpeg-compatible file to extract audio, transcribe speakers, adapt dialogue and synchronize localized dubbing.',
        actionLabel: 'Import Video',
        actionIcon: 'upload',
        onAction: _importVideo,
      );
    }
    final job = _job;
    final seg = _selectedSegment;
    final meta = asMap(job?['meta']);
    final media = asMap(meta['media']);
    final duration = toDouble(media['duration'], 1.0);
    final targetLang = (job?['target_language'] ?? 'es').toString();
    final hasSegments = _segments.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      const VeloraIcon('nav-dubbing-studio', size: 15, color: VeloraColors.textSecondary),
                                      const SizedBox(width: 7),
                                      Flexible(child: Text('${job?['title'] ?? 'Dubbing'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13.5, weight: FontWeight.w600))),
                                      const SizedBox(width: 8),
                                      if (job != null) VeloraBadge(_statusLabel(job['status']?.toString() ?? ''), fg: _statusColor(job['status']?.toString() ?? ''), bg: VeloraColors.hover, border: VeloraColors.borderSubtle, height: 20, fontSize: 10.5),
                                    ],
                                  ),
                                ),
                                VeloraButton(label: 'Subtitles', size: VeloraButtonSize.sm, onPressed: _busy || !hasSegments ? null : _editSubtitles),
                                const SizedBox(width: 6),
                                VeloraButton(label: 'New Import', size: VeloraButtonSize.sm, iconSvg: 'upload', onPressed: _busy ? null : _importVideo),
                                const SizedBox(width: 4),
                                VeloraIconButton(iconSvg: 'x-circle', tooltip: 'Delete job', size: 28, onPressed: _busy ? null : _deleteJob),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (job != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: VeloraBanner(
                                  type: 'info',
                                  text: _pipelineHint(job, hasSegments),
                                  action: hasSegments
                                      ? null
                                      : VeloraButton(label: 'Transcribe', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, onPressed: _busy ? null : _transcribe),
                                ),
                              ),
                            if (_busy)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  children: [
                                    SizedBox(width: 160, child: VeloraProgress(value: _progress > 0 ? _progress : null, height: 4)),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text('$_busyMessage ${_progress > 0 ? '${_progress.toStringAsFixed(0)}%' : ''}', style: veloraText(size: 12, color: VeloraColors.textMuted))),
                                  ],
                                ),
                              ),
                            Container(
                              decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(12), border: Border.all(color: VeloraColors.borderSubtle)),
                              clipBehavior: Clip.antiAlias,
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (_previewBytes != null)
                                      Image.memory(_previewBytes!, fit: BoxFit.cover, gaplessPlayback: true)
                                    else
                                      Image.asset('assets/illustrations/dubbing-video-frame.png', fit: BoxFit.cover),
                                    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, const Color(0xCC07080C)], stops: const [0.55, 1.0]))),
                                    if (seg != null)
                                      Positioned(
                                        left: 16,
                                        right: 16,
                                        bottom: 14,
                                        child: Text(
                                          ((seg['translated_text'] ?? '').toString().trim().isNotEmpty ? seg['translated_text'] : seg['source_text'] ?? '').toString(),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: veloraText(size: 14, weight: FontWeight.w500, color: Colors.white, height: 1.4),
                                        ),
                                      ),
                                    Positioned(
                                      top: 10,
                                      left: 10,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(color: const Color(0xB30B0D12), borderRadius: BorderRadius.circular(6), border: Border.all(color: VeloraColors.borderSubtle)),
                                        child: Text(
                                          '${media['width'] ?? '--'}×${media['height'] ?? '--'} · ${toDouble(media['fps']).toStringAsFixed(0)} fps · ${formatTime(duration)}',
                                          style: veloraText(size: 10.5, color: VeloraColors.textSecondary, mono: true),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                VeloraButton(
                                  label: 'Play Segment',
                                  size: VeloraButtonSize.sm,
                                  variant: VeloraButtonVariant.primary,
                                  iconSvg: 'play',
                                  onPressed: seg?['audio_asset_id'] == null ? null : () => app.audio.playAsset(seg!['audio_asset_id'].toString()),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  seg == null ? 'No segment selected' : '${formatTime(toDouble(seg['start']))} → ${formatTime(toDouble(seg['end']))}',
                                  style: veloraText(size: 12, color: VeloraColors.textSecondary, mono: true),
                                ),
                                const Spacer(),
                                VeloraBadge.cyan('${targetLang.toUpperCase()} Dub', height: 21, fontSize: 10.5),
                                const SizedBox(width: 6),
                                VeloraButton(label: 'Export MP4…', size: VeloraButtonSize.sm, onPressed: _busy || !_segments.any((s) => s['audio_asset_id'] != null) ? null : _exportVideo),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      width: 288,
                      decoration: const BoxDecoration(color: VeloraColors.panel, border: Border(left: BorderSide(color: VeloraColors.borderSubtle))),
                      child: _buildInspector(app, seg, targetLang),
                    ),
                  ],
                ),
              ),
              _buildTimeline(app, duration, targetLang),
            ],
          ),
        ),
      ],
    );
  }

  String _statusLabel(String status) {
    return switch (status) {
      'imported' => 'Imported',
      'audio_extracted' => 'Audio extracted',
      'transcribing' => 'Transcribing…',
      'transcribed' => 'Transcribed',
      'diarized' => 'Speakers mapped',
      'translated' => 'Translated',
      'generating' => 'Generating…',
      'generated' => 'Dubbed',
      'partially_generated' => 'Partly dubbed',
      'mixed' => 'Mixed',
      'exported' => 'Exported',
      'error' => 'Error',
      _ => status,
    };
  }

  Color _statusColor(String status) {
    return switch (status) {
      'exported' || 'generated' => VeloraColors.success,
      'error' => VeloraColors.error,
      'partially_generated' => VeloraColors.warning,
      'transcribed' || 'diarized' || 'translated' => VeloraColors.cyanText,
      _ => VeloraColors.textSecondary,
    };
  }

  String _pipelineHint(Map<String, dynamic> job, bool hasSegments) {
    if (!hasSegments) {
      return 'Step 1: transcribe the extracted audio with faster-whisper. Each segment becomes editable with timestamps.';
    }
    final translated = _segments.any((s) => (s['translated_text'] ?? '').toString().trim().isNotEmpty);
    // A segment with no voice profile is generated with the model's default voice.
    final voiced = _segments.any((s) => s['voice_id'] != null || s['audio_asset_id'] != null);
    final generated = _segments.any((s) => s['audio_asset_id'] != null);
    if (!voiced) return 'Step 2: correct speakers and assign a voice profile to each speaker, or use the model default voice; then translate and generate.';
    if (!translated) return 'Step 3: translate or edit adapted dialogue lines, then generate all segments.';
    if (!generated) return 'Step 4: generate dubbed clips for each segment. Use Auto-Fit Sync only when you accept mild time-stretch.';
    return 'Step 5: review timing and sync, choose whether to keep the original audio, then export the dubbed video with subtitles.';
  }

  Widget _buildInspector(AppState app, Map<String, dynamic>? seg, String targetLang) {
    if (seg == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Text('No segments yet. Transcribe the audio to create editable dialogue segments.', style: veloraText(size: 12.5, color: VeloraColors.textMuted, height: 1.5)),
      );
    }
    final meta = asMap(seg['meta']);
    final timing = asMap(meta['timing']);
    final syncOk = timing['on_sync'] == true;
    final speakers = _segments.map((s) => (s['speaker'] ?? 'Speaker 1').toString()).toSet().toList()..sort();
    final voices = app.usableVoices;
    _syncInspectorControllers(seg);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Overline('Segment Inspector')),
              if (timing.isNotEmpty)
                VeloraBadge(
                  syncOk ? 'On sync (${toDouble(timing['drift']) >= 0 ? '+' : ''}${toDouble(timing['drift']).toStringAsFixed(2)} s)' : '${toDouble(timing['drift']) > 0 ? '+' : ''}${toDouble(timing['drift']).toStringAsFixed(2)} s ${toDouble(timing['drift']) > 0 ? 'long' : 'short'}',
                  fg: syncOk ? VeloraColors.success : VeloraColors.warning,
                  bg: syncOk ? VeloraColors.successSoft : VeloraColors.warningSoft,
                  border: syncOk ? const Color(0x4734D399) : const Color(0x47F5B041),
                  height: 20,
                  fontSize: 10.5,
                  iconSvg: syncOk ? 'check-circle' : 'alert-triangle',
                )
              else
                const VeloraBadge('Not generated', height: 20, fontSize: 10.5),
            ],
          ),
          const SizedBox(height: 10),
          const FieldLabel('Mapped Speaker & Voice'),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: VeloraSelect<String>(
                  value: (seg['speaker'] ?? 'Speaker 1').toString(),
                  items: speakers.map((s) => (value: s, label: s)).toList(),
                  onChanged: (v) async {
                    try {
                      await app.api.updateDubbingSegment(seg['id'].toString(), {'speaker': v});
                      await _loadJob(app, selectSegmentId: seg['id']?.toString());
                    } catch (e) {
                      app.toastError(e);
                    }
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: VeloraSelect<String>(
                  value: seg['voice_id']?.toString() ?? '',
                  items: [
                    (value: '', label: 'Model default voice'),
                    ...voices.map((v) => (value: v['id'].toString(), label: v['name'].toString())),
                  ],
                  onChanged: (v) async {
                    final speaker = (seg['speaker'] ?? 'Speaker 1').toString();
                    try {
                      await app.api.assignDubbingVoice(_jobId!, speaker, v.isEmpty ? null : v);
                      await _loadJob(app, selectSegmentId: seg['id']?.toString());
                      app.toast(v.isEmpty ? 'Default voice set for $speaker' : 'Voice assigned to $speaker', type: 'success');
                    } catch (e) {
                      app.toastError(e);
                    }
                  },
                ),
              ),
            ],
          ),
          if (voices.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('No voice profiles yet. Import a reference voice in Voice Lab first.', style: veloraText(size: 11.5, color: VeloraColors.warning)),
            ),
          const SizedBox(height: 10),
          const FieldLabel('Source Transcript'),
          const SizedBox(height: 6),
          VeloraTextarea(
            controller: _sourceController,
            focusNode: _sourceFocus,
            minLines: 2,
            onChanged: (v) => _scheduleTranscriptSave(seg, source: v),
          ),
          const SizedBox(height: 10),
          FieldLabel('Adapted Dubbing Line (${targetLang.toUpperCase()})'),
          const SizedBox(height: 6),
          VeloraTextarea(
            controller: _translatedController,
            focusNode: _translatedFocus,
            minLines: 2,
            hint: 'Translate or edit the spoken line…',
            onChanged: (v) => _scheduleTranscriptSave(seg, translated: v),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: VeloraButton(
                  label: _autoFit ? 'Auto-Fit: On' : 'Auto-Fit: Off',
                  size: VeloraButtonSize.sm,
                  variant: _autoFit ? VeloraButtonVariant.primary : VeloraButtonVariant.secondary,
                  tooltip: 'When on, mild tempo fitting (0.75×–1.35×) matches the original duration. Pitch is preserved.',
                  onPressed: () => setState(() => _autoFit = !_autoFit),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: VeloraButton(
                  label: 'Regenerate Clip',
                  size: VeloraButtonSize.sm,
                  variant: VeloraButtonVariant.primary,
                  onPressed: _busy ? null : _regenerateSegment,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (seg['audio_asset_id'] != null)
            PlayerStrip(
              audioKey: 'asset:${seg['audio_asset_id']}',
              peaks: _peaks,
              durationSeconds: toDouble(seg['generated_duration'] ?? 0) > 0 ? toDouble(seg['generated_duration']) : toDouble(seg['end']) - toDouble(seg['start']),
              compact: true,
              height: 34,
              onPlayToggle: () => app.audio.playAsset(seg['audio_asset_id'].toString()),
            )
          else
            Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
              child: Text('No generated clip yet', style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
            ),
          const SizedBox(height: 10),
          const VeloraDivider(),
          const SizedBox(height: 10),
          VeloraSwitchRow(
            title: 'Keep original audio',
            description: 'Off exports the dubbed voice only. On mixes the original audio under the dub.',
            value: _keepOriginal,
            onChanged: (v) => setState(() => _keepOriginal = v),
          ),
          VeloraSlider(
            label: 'Original Audio Under Dub',
            value: _bgGainDb,
            min: -36,
            max: 0,
            enabled: _keepOriginal,
            valueLabel: '${_bgGainDb.toStringAsFixed(0)} dB',
            onChanged: (v) => setState(() => _bgGainDb = v),
          ),
          Text('The original audio includes the original voice. Stem separation is not available in this build, so keep this off to export the dubbed voice only.', style: veloraText(size: 11, color: VeloraColors.textMuted, height: 1.45)),
          const SizedBox(height: 10),
          VeloraButton(label: 'Generate All Segments', expand: true, variant: VeloraButtonVariant.primary, iconSvg: 'nav-generate', onPressed: _busy || app.activeModelId.isEmpty ? null : _generateAll),
          const SizedBox(height: 6),
          VeloraButton(label: 'Detect Speakers', expand: true, size: VeloraButtonSize.sm, onPressed: _busy ? null : _diarize),
          const SizedBox(height: 6),
          VeloraButton(label: 'Translate Dialogue…', expand: true, size: VeloraButtonSize.sm, onPressed: _busy ? null : _translate),
        ],
      ),
    );
  }

  Widget _buildTimeline(AppState app, double duration, String targetLang) {
    final safeDuration = duration <= 0.1 ? 1.0 : duration;
    final speakers = _segments.map((s) => (s['speaker'] ?? 'Speaker 1').toString()).toSet().toList()..sort();
    Color speakerColor(String speaker) {
      final idx = speakers.indexOf(speaker);
      return VeloraColors.speakers[(idx < 0 ? 0 : idx) % VeloraColors.speakers.length];
    }

    return Container(
      height: 250,
      decoration: const BoxDecoration(color: VeloraColors.panel, border: Border(top: BorderSide(color: VeloraColors.borderSubtle))),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VeloraColors.borderSubtle))),
            child: Row(
              children: [
                const Overline('Timeline Tracks'),
                const SizedBox(width: 10),
                Text('Click a clip to edit · playhead follows the selected segment', style: veloraText(size: 11, color: VeloraColors.textMuted)),
                const Spacer(),
                VeloraBadge('${_segments.length} segments', height: 20, fontSize: 10.5),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const headerWidth = 132.0;
                final trackWidth = constraints.maxWidth - headerWidth - 16;
                return Row(
                  children: [
                    SizedBox(
                      width: headerWidth,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(padding: EdgeInsets.only(left: 14), child: Overline('Time', size: 9.5)),
                          _trackHeader('Video / Picture'),
                          _trackHeader('Original Audio'),
                          _trackHeader('Dialogue · $targetLang'.toUpperCase()),
                          _trackHeader('Subtitles'),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 6, 12, 6),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 16,
                              child: Stack(
                                children: List.generate(6, (i) {
                                  final frac = i / 5;
                                  return Positioned(
                                    left: frac * trackWidth - (i == 5 ? 30 : 0),
                                    child: Text(formatTime(frac * safeDuration), style: veloraText(size: 10, color: VeloraColors.textMuted, mono: true)),
                                  );
                                }),
                              ),
                            ),
                            Expanded(
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  // lanes
                                  Column(
                                    children: [
                                      _lane(trackWidth),
                                      _lane(trackWidth),
                                      _lane(trackWidth),
                                      _lane(trackWidth, last: true),
                                    ],
                                  ),
                                  // video lane
                                  _clip(left: 0, width: trackWidth, top: 0, height: 38, color: const Color(0xFF2A2F42), text: '${_job?['title'] ?? ''} · original picture (copy)', textColor: VeloraColors.textSecondary),
                                  // original audio lane
                                  _clip(left: 0, width: trackWidth, top: 42, height: 38, color: const Color(0xFF3A2F22), text: _keepOriginal ? 'original audio · ducked ${_bgGainDb.toStringAsFixed(0)} dB' : 'original audio · muted', textColor: const Color(0xFFF8CA78)),
                                  // dialogue clips
                                  ..._segments.map((s) {
                                    final startFrac = (toDouble(s['start']) / safeDuration).clamp(0.0, 1.0);
                                    final endFrac = (toDouble(s['end']) / safeDuration).clamp(0.0, 1.0);
                                    final timing = asMap(asMap(s['meta'])['timing']);
                                    final outOfSync = timing.isNotEmpty && timing['on_sync'] != true;
                                    final color = speakerColor((s['speaker'] ?? 'Speaker 1').toString());
                                    final selected = s['id'] == _selectedSegmentId;
                                    final text = ((s['translated_text'] ?? '').toString().trim().isNotEmpty ? s['translated_text'] : s['source_text'] ?? '').toString();
                                    return _clip(
                                      left: startFrac * trackWidth,
                                      width: ((endFrac - startFrac) * trackWidth).clamp(16.0, trackWidth),
                                      top: 84,
                                      height: 38,
                                      color: color.withValues(alpha: selected ? 0.85 : 0.55),
                                      border: selected ? Colors.white : null,
                                      text: '${outOfSync ? '⚠ ' : ''}${text.isEmpty ? (s['speaker'] ?? 'Segment') : text}',
                                      textColor: Colors.white,
                                      onTap: () async {
                                        setState(() => _selectedSegmentId = s['id']?.toString());
                                        await _loadPeaks(app);
                                      },
                                    );
                                  }),
                                  // subtitle clips
                                  ..._segments.where((s) => ((s['translated_text'] ?? '').toString().trim().isNotEmpty || (s['source_text'] ?? '').toString().trim().isNotEmpty)).map((s) {
                                    final startFrac = (toDouble(s['start']) / safeDuration).clamp(0.0, 1.0);
                                    final endFrac = (toDouble(s['end']) / safeDuration).clamp(0.0, 1.0);
                                    final idx = _segments.indexOf(s) + 1;
                                    return _clip(
                                      left: startFrac * trackWidth,
                                      width: ((endFrac - startFrac) * trackWidth).clamp(16.0, trackWidth),
                                      top: 126,
                                      height: 38,
                                      color: const Color(0xFF263246),
                                      text: 'Subtitle ${idx.toString().padLeft(2, '0')}',
                                      textColor: const Color(0xFF9EC5FF),
                                    );
                                  }),
                                  // playhead
                                  if (_selectedSegment != null)
                                    Positioned(
                                      left: (toDouble(_selectedSegment!['start']) / safeDuration).clamp(0.0, 1.0) * trackWidth,
                                      top: 0,
                                      bottom: 0,
                                      child: Container(width: 1.5, color: VeloraColors.cyan),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _trackHeader(String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 14, right: 6),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11, weight: FontWeight.w500, color: VeloraColors.textSecondary)),
    );
  }

  Widget _lane(double width, {bool last = false}) {
    return Container(
      height: 42,
      width: width,
      decoration: BoxDecoration(
        color: VeloraColors.recessed,
        border: Border(bottom: BorderSide(color: last ? Colors.transparent : VeloraColors.borderSubtle)),
      ),
    );
  }

  Widget _clip({required double left, required double width, required double top, required double height, required Color color, required String text, required Color textColor, VoidCallback? onTap, Color? border}) {
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: border ?? const Color(0x1FFFFFFF), width: border != null ? 1.5 : 1),
            ),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11, weight: FontWeight.w500, color: textColor)),
          ),
        ),
      ),
    );
  }
}
