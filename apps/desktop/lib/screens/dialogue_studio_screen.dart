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

class DialogueStudioScreen extends StatefulWidget {
  const DialogueStudioScreen({super.key});

  @override
  State<DialogueStudioScreen> createState() => _DialogueStudioScreenState();
}

class _DialogueStudioScreenState extends State<DialogueStudioScreen> {
  List<Map<String, dynamic>> _projects = [];
  String? _projectId;
  Map<String, dynamic>? _project;
  String? _sceneId;
  Map<String, dynamic>? _scene;
  List<Map<String, dynamic>> _lines = [];
  String? _selectedLineId;
  bool _loading = false;
  bool _busy = false;
  String _busyMessage = '';
  double _progress = 0;
  double _gapMs = 350;
  List<double> _linePeaks = const [];
  String? _lastPreviewAssetId;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, Timer> _debounce = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reloadProjects());
  }

  @override
  void dispose() {
    for (final t in _debounce.values) {
      t.cancel();
    }
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _reloadProjects({String? selectId}) async {
    final app = context.read<AppState>();
    if (app.backendState != 'online') return;
    setState(() => _loading = true);
    try {
      _projects = await app.api.projects(kind: 'dialogue');
      final targetId = selectId ?? _projectId ?? (_projects.isNotEmpty ? _projects.first['id']?.toString() : null);
      if (targetId != null && _projects.any((p) => p['id'] == targetId)) {
        _projectId = targetId;
        await _loadProject(app);
      } else {
        _projectId = null;
        _project = null;
        _sceneId = null;
        _scene = null;
        _lines = [];
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadProject(AppState app, {String? selectSceneId}) async {
    if (_projectId == null) return;
    final project = await app.api.project(_projectId!);
    final scenes = asMapList(project['scenes']);
    _project = project;
    final targetScene = selectSceneId ?? _sceneId ?? (scenes.isNotEmpty ? scenes.first['id']?.toString() : null);
    if (targetScene != null && scenes.any((s) => s['id'] == targetScene)) {
      _sceneId = targetScene;
      await _loadScene(app);
    } else {
      _sceneId = scenes.isNotEmpty ? scenes.first['id']?.toString() : null;
      _scene = null;
      _lines = [];
      if (_sceneId != null) await _loadScene(app);
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadScene(AppState app, {String? selectLineId}) async {
    if (_sceneId == null) return;
    final scene = await app.api.scene(_sceneId!);
    _scene = scene;
    _lines = asMapList(scene['lines']);
    final activeIds = _lines.map((l) => l['id'].toString()).toSet();
    for (final staleId in _controllers.keys.where((k) => !activeIds.contains(k)).toList()) {
      _debounce.remove(staleId)?.cancel();
      _controllers.remove(staleId)?.dispose();
    }
    for (final line in _lines) {
      final id = line['id'].toString();
      final existing = _controllers[id];
      if (existing == null) {
        _controllers[id] = TextEditingController(text: (line['text'] ?? '').toString());
      } else if (existing.text != (line['text'] ?? '').toString() && !_debounce.containsKey(id)) {
        existing.text = (line['text'] ?? '').toString();
      }
    }
    final target = selectLineId ?? _selectedLineId;
    if (target != null && _lines.any((l) => l['id'] == target)) {
      _selectedLineId = target;
    } else {
      _selectedLineId = _lines.isNotEmpty ? _lines.first['id']?.toString() : null;
    }
    if (_selectedLineId != null) await _loadLinePeaks(app, _selectedLineId!);
    if (mounted) setState(() {});
  }

  Future<void> _loadLinePeaks(AppState app, String lineId) async {
    final line = _lines.where((l) => l['id'] == lineId).toList();
    if (line.isEmpty) return;
    final assetId = line.first['audio_asset_id']?.toString();
    if (assetId == null || assetId.isEmpty) {
      if (mounted) setState(() => _linePeaks = const []);
      return;
    }
    try {
      final peaks = await app.api.assetWaveform(assetId);
      if (mounted && _selectedLineId == lineId) setState(() => _linePeaks = peaks);
    } catch (_) {
      if (mounted) setState(() => _linePeaks = const []);
    }
  }

  Map<String, dynamic>? get _selectedLine {
    if (_selectedLineId == null) return null;
    final matches = _lines.where((l) => l['id'] == _selectedLineId).toList();
    return matches.isEmpty ? null : matches.first;
  }

  Future<void> _createProject() async {
    final app = context.read<AppState>();
    final controller = TextEditingController();
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'New Dialogue Project',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const FieldLabel('Project name'),
          const SizedBox(height: 6),
          VeloraInput(controller: controller, hint: 'e.g. Echoes of Atacama'),
        ],
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Create Project', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(controller.text.trim().isNotEmpty)),
      ],
    );
    if (ok != true) return;
    try {
      final project = await app.api.createProject(controller.text.trim(), kind: 'dialogue');
      _selectedLineId = null;
      await _reloadProjects(selectId: project['id'].toString());
      app.toast('Project created', description: '${project['name']} · Scene 01 ready', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _addScene() async {
    final app = context.read<AppState>();
    if (_project == null) return;
    final controller = TextEditingController(text: 'Scene ${(asMapList(_project!['scenes']).length + 1).toString().padLeft(2, '0')}');
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'New Scene',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const FieldLabel('Scene title'),
          const SizedBox(height: 6),
          VeloraInput(controller: controller),
        ],
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Create Scene', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true || controller.text.trim().isEmpty) return;
    try {
      final scene = await app.api.createScene(_projectId!, controller.text.trim());
      _sceneId = scene['id']?.toString();
      await _loadProject(app, selectSceneId: _sceneId);
      app.toast('Scene created', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _addCharacter() async {
    final app = context.read<AppState>();
    if (_project == null) return;
    final nameController = TextEditingController();
    String? voiceId = app.usableVoices.isNotEmpty ? app.usableVoices.first['id']?.toString() : null;
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Add Character',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Character name'),
            const SizedBox(height: 6),
            VeloraInput(controller: nameController, hint: 'e.g. Elena'),
            const SizedBox(height: 12),
            const FieldLabel('Assigned voice'),
            const SizedBox(height: 6),
            if (app.usableVoices.isEmpty)
              Text('No voice profiles yet. Import one in Voice Lab first.', style: veloraText(size: 12, color: VeloraColors.warning))
            else
              VeloraSelect<String>(
                value: voiceId ?? app.usableVoices.first['id'].toString(),
                items: app.usableVoices.map((v) => (value: v['id'].toString(), label: v['name'].toString())).toList(),
                onChanged: (v) => setDialogState(() => voiceId = v),
              ),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Add Character', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(nameController.text.trim().isNotEmpty)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.createCharacter(_projectId!, nameController.text.trim(), voiceId: voiceId);
      await _loadProject(app);
      app.toast('Character added', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _addLine() async {
    final app = context.read<AppState>();
    if (_sceneId == null) {
      app.toast('Create a scene first', type: 'warning');
      return;
    }
    final characters = asMapList(_project?['characters']);
    try {
      final line = await app.api.addLine(_sceneId!, text: '', characterId: characters.isNotEmpty ? characters.first['id']?.toString() : null, voiceId: characters.isEmpty && app.usableVoices.isNotEmpty ? app.usableVoices.first['id']?.toString() : null);
      await _loadScene(app, selectLineId: line['id']?.toString());
      await _loadProject(app);
    } catch (e) {
      app.toastError(e);
    }
  }

  void _onLineTextChanged(String lineId, String value) {
    _debounce[lineId]?.cancel();
    _debounce[lineId] = Timer(const Duration(milliseconds: 700), () async {
      _debounce.remove(lineId);
      final app = context.read<AppState>();
      try {
        await app.api.updateLine(lineId, {'text': value});
        final idx = _lines.indexWhere((l) => l['id'] == lineId);
        if (idx >= 0) _lines[idx]['text'] = value;
      } catch (e) {
        app.toastError(e);
      }
    });
  }

  Future<void> _selectLine(String lineId) async {
    setState(() => _selectedLineId = lineId);
    await _loadLinePeaks(context.read<AppState>(), lineId);
  }

  Future<void> _generateLine(Map<String, dynamic> line) async {
    if (_busy) return;
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _busyMessage = 'Generating line…';
      _progress = 0;
    });
    try {
      final job = await app.api.generateLine(line['id'].toString(), modelId: app.activeModelId.isEmpty ? null : app.activeModelId);
      final result = await app.waitJob(job['id'].toString(), onUpdate: (j) {
        if (!mounted) return;
        setState(() {
          _progress = toDouble(j['progress']);
          _busyMessage = (j['message'] ?? '').toString();
        });
      });
      if (result['status'] != 'completed') {
        final err = asMap(result['error']);
        throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? 'Generation failed.').toString(), hint: err['hint']?.toString());
      }
      await _loadScene(app, selectLineId: line['id']?.toString());
      app.toast('Line regenerated', description: '${line['character_name'] ?? 'Line'} ready', type: 'success');
    } catch (e) {
      app.toastError(e);
      await _loadScene(app);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = 0;
        });
      }
    }
  }

  Future<void> _batchGenerate() async {
    if (_busy || _sceneId == null) return;
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _busyMessage = 'Batch generating scene…';
      _progress = 0;
    });
    try {
      final job = await app.api.generateScene(_sceneId!, modelId: app.activeModelId.isEmpty ? null : app.activeModelId);
      final result = await app.waitJob(job['id'].toString(), timeout: const Duration(minutes: 40), onUpdate: (j) {
        if (!mounted) return;
        setState(() {
          _progress = toDouble(j['progress']);
          _busyMessage = (j['message'] ?? '').toString();
        });
      });
      await _loadScene(app);
      if (result['status'] != 'completed') {
        final err = asMap(result['error']);
        throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? 'Batch failed.').toString(), hint: err['hint']?.toString());
      }
      final res = asMap(result['result']);
      final generated = asMapList(res['generated']).length;
      final errors = asMapList(res['errors']);
      app.notifyInfo('Batch dialogue finished', '$generated lines rendered${errors.isEmpty ? '' : ', ${errors.length} failed'}');
      if (errors.isEmpty) {
        app.toast('Scene generated', description: '$generated lines rendered', type: 'success');
      } else {
        app.toast('Scene generated with errors', description: errors.map((e) => e['error']).take(2).join(' · '), type: 'warning');
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = 0;
        });
      }
    }
  }

  Future<void> _playScene() async {
    final app = context.read<AppState>();
    if (_sceneId == null || _busy) return;
    try {
      setState(() => _busy = true);
      final asset = await app.api.exportScene(_sceneId!, gapMs: _gapMs);
      final newId = asset['id'].toString();
      final prevId = _lastPreviewAssetId;
      _lastPreviewAssetId = newId;
      if (prevId != null && prevId != newId) {
        try {
          app.audio.evictAsset(prevId);
          await app.api.deleteAsset(prevId);
        } catch (_) {}
      }
      await app.audio.playAsset(newId, filename: 'scene.wav');
      app.toast('Playing stitched scene', description: '${toDouble(asset['duration']).toStringAsFixed(1)} s', type: 'info');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportScene() async {
    final app = context.read<AppState>();
    if (_sceneId == null) return;
    try {
      final asset = await app.api.exportScene(_sceneId!, gapMs: _gapMs);
      final filename = '${(_scene?['title'] ?? 'scene').toString().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.wav';
      final location = await getSaveLocation(suggestedName: filename, acceptedTypeGroups: const [XTypeGroup(label: 'WAV', extensions: ['wav'])]);
      if (location == null) return;
      final bytes = await app.api.assetBytes(asset['id'].toString());
      await XFile.fromData(Uint8List.fromList(bytes)).saveTo(location.path);
      app.toast('Scene exported', description: location.path, type: 'success');
      app.notifyInfo('Scene exported', '$filename · ${toDouble(asset['duration']).toStringAsFixed(1)} s WAV');
    } catch (e) {
      app.toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.backendState != 'online') {
      return const EmptyState(iconSvg: 'nav-dialogue-studio', title: 'Backend offline', description: 'Reconnect to the local VELORA API to edit dialogue projects.');
    }
    if (!_loading && _projects.isEmpty) {
      return EmptyState(
        iconSvg: 'nav-dialogue-studio',
        title: 'No dialogue projects yet',
        description: 'Create a project, add scenes and characters, assign voices and generate multi-speaker dialogue locally.',
        actionLabel: 'New Project',
        actionIcon: 'nav-dialogue-studio',
        onAction: _createProject,
      );
    }
    final characters = asMapList(_project?['characters']);
    final scenes = asMapList(_project?['scenes']);
    final selectedLine = _selectedLine;
    final totalDuration = _lines.fold<double>(0, (sum, l) => sum + toDouble(l['duration']));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 240,
          decoration: const BoxDecoration(color: VeloraColors.sidebar, border: Border(right: BorderSide(color: VeloraColors.borderSubtle))),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(child: Overline('Project')),
                    VeloraIconButton(iconSvg: 'folder', tooltip: 'New project', size: 24, iconSize: 12, onPressed: _createProject),
                  ],
                ),
                const SizedBox(height: 6),
                VeloraSelect<String>(
                  value: _projectId ?? '',
                  items: _projects.map((p) => (value: p['id'].toString(), label: p['name'].toString())).toList(),
                  onChanged: (v) async {
                    _projectId = v;
                    _sceneId = null;
                    _selectedLineId = null;
                    await _loadProject(context.read<AppState>());
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(child: Overline('Scenes')),
                    VeloraIconButton(iconSvg: 'upload', tooltip: 'New scene', size: 24, iconSize: 12, onPressed: _addScene),
                  ],
                ),
                const SizedBox(height: 6),
                ...scenes.map((s) {
                  final active = s['id'] == _sceneId;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () async {
                          _sceneId = s['id']?.toString();
                          _selectedLineId = null;
                          await _loadScene(context.read<AppState>());
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: active ? VeloraColors.accentSoft : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: active ? VeloraColors.borderAccent : Colors.transparent),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: Text(s['title']?.toString() ?? 'Scene', maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12.5, weight: active ? FontWeight.w600 : FontWeight.w400, color: active ? VeloraColors.accentText : VeloraColors.textSecondary))),
                              Text(formatTime(toDouble(s['duration'])), style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(child: Overline('Cast & Voice Map')),
                    VeloraIconButton(iconSvg: 'record', tooltip: 'Add character', size: 24, iconSize: 12, onPressed: _addCharacter),
                  ],
                ),
                const SizedBox(height: 6),
                if (characters.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text('No characters yet. Add one to assign a voice.', style: veloraText(size: 12, color: VeloraColors.textMuted)),
                  )
                else
                  ...characters.map((c) {
                    final voice = app.voiceById(c['voice_id']?.toString());
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(99), border: Border.all(color: VeloraColors.borderDefault)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(width: 7, height: 7, decoration: BoxDecoration(color: _parseColor(c['color']?.toString()), shape: BoxShape.circle)),
                                const SizedBox(width: 5),
                                Text(c['name']?.toString() ?? '', style: veloraText(size: 11.5, weight: FontWeight.w500)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              voice != null ? voice['name'].toString().split('—').first.trim() : 'No voice',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: veloraText(size: 11, color: voice != null ? VeloraColors.textMuted : VeloraColors.warning),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: _scene == null
                    ? EmptyState(
                        iconSvg: 'nav-dialogue-studio',
                        title: 'No scenes in this project',
                        description: 'Create a scene and assign voices to characters to start writing multi-speaker dialogue.',
                        actionLabel: 'New Scene',
                        onAction: _addScene,
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (app.activeModelId.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: VeloraBanner(type: 'info', text: 'No model installed. Download a model in Settings → Models before generating dialogue.'),
                              ),
                            ..._lines.map((line) => _buildLineCard(app, line, line['id'] == _selectedLineId)),
                            const SizedBox(height: 4),
                            VeloraButton(label: '+ Add Dialogue Line', size: VeloraButtonSize.sm, onPressed: _addLine),
                          ],
                        ),
                      ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(color: VeloraColors.sidebar, border: Border(top: BorderSide(color: VeloraColors.borderSubtle))),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            '${_lines.length} lines · Total ${formatTime(totalDuration + (_lines.length > 1 ? _gapMs * (_lines.length - 1) / 1000 : 0))} · Gap ${_gapMs.toStringAsFixed(0)} ms',
                            style: veloraText(size: 11.5, color: VeloraColors.textSecondary, mono: true),
                          ),
                          if (_busy) ...[
                            const SizedBox(width: 12),
                            SizedBox(width: 120, child: VeloraProgress(value: _progress > 0 ? _progress : null, height: 4)),
                            const SizedBox(width: 8),
                            Flexible(child: Text(_busyMessage, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11, color: VeloraColors.textMuted))),
                          ],
                        ],
                      ),
                    ),
                    VeloraButton(label: 'Play Scene', size: VeloraButtonSize.sm, iconSvg: 'play', onPressed: _busy || _lines.isEmpty ? null : _playScene),
                    const SizedBox(width: 6),
                    VeloraButton(label: 'Export Stems…', size: VeloraButtonSize.sm, onPressed: _busy || _lines.isEmpty ? null : _exportScene),
                    const SizedBox(width: 6),
                    VeloraButton(label: 'Batch Generate', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, onPressed: _busy || _lines.isEmpty || app.activeModelId.isEmpty ? null : _batchGenerate),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 280,
          decoration: const BoxDecoration(color: VeloraColors.panel, border: Border(left: BorderSide(color: VeloraColors.borderSubtle))),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Overline('Line Inspector · #${selectedLine == null ? '--' : ((_lines.indexWhere((l) => l['id'] == selectedLine['id']) + 1).toString().padLeft(2, '0'))}'),
                const SizedBox(height: 12),
                if (selectedLine == null)
                  Text('Select a dialogue line to inspect its voice, emotion and generated take.', style: veloraText(size: 12.5, color: VeloraColors.textMuted, height: 1.5))
                else ...[
                  const FieldLabel('Line Voice Override'),
                  const SizedBox(height: 6),
                  if (app.usableVoices.isEmpty)
                    Text('Import a voice in Voice Lab first.', style: veloraText(size: 12, color: VeloraColors.warning))
                  else
                    VeloraSelect<String>(
                      value: () {
                        final lineVoice = selectedLine['voice_id']?.toString();
                        if (lineVoice != null && lineVoice.isNotEmpty) return lineVoice;
                        final char = asMapList(_project?['characters']).where((c) => c['id'] == selectedLine['character_id']).toList();
                        final charVoice = char.isNotEmpty ? char.first['voice_id']?.toString() : null;
                        if (charVoice != null && charVoice.isNotEmpty) return charVoice;
                        return '';
                      }(),
                      items: [
                        (value: '', label: 'Character / model default'),
                        ...app.usableVoices.map((v) => (value: v['id'].toString(), label: v['name'].toString())),
                      ],
                      onChanged: (v) async {
                        try {
                          // Update only this line's voice override; never overwrite global character voice mapping.
                          await app.api.updateLine(selectedLine['id'].toString(), {'voice_id': v.isEmpty ? null : v});
                          await _loadScene(app, selectLineId: selectedLine['id']?.toString());
                        } catch (e) {
                          app.toastError(e);
                        }
                      },
                    ),
                  const SizedBox(height: 12),
                  const FieldLabel('Emotion'),
                  const SizedBox(height: 6),
                  VeloraSelect<String>(
                    value: (selectedLine['emotion'] ?? 'neutral').toString(),
                    items: (app.emotions.isNotEmpty ? app.emotions : const [{'id': 'neutral', 'name': 'Neutral'}]).map((e) => (value: e['id'].toString(), label: e['name'].toString())).toList(),
                    onChanged: (v) async {
                      try {
                        await app.api.updateLine(selectedLine['id'].toString(), {'emotion': v});
                        await _loadScene(app, selectLineId: selectedLine['id']?.toString());
                      } catch (e) {
                        app.toastError(e);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  const FieldLabel('Scene Gap'),
                  const SizedBox(height: 4),
                  VeloraSlider(
                    label: 'Gap between lines',
                    value: _gapMs,
                    min: 0,
                    max: 1500,
                    valueLabel: '${_gapMs.toStringAsFixed(0)} ms',
                    onChanged: (v) => setState(() => _gapMs = v),
                  ),
                  const SizedBox(height: 6),
                  const VeloraDivider(),
                  const SizedBox(height: 12),
                  const Overline('Line Take Preview'),
                  const SizedBox(height: 10),
                  if (selectedLine['audio_asset_id'] != null)
                    PlayerStrip(
                      audioKey: 'asset:${selectedLine['audio_asset_id']}',
                      peaks: _linePeaks,
                      durationSeconds: toDouble(selectedLine['duration']),
                      compact: true,
                      height: 34,
                      onPlayToggle: () => app.audio.playAsset(selectedLine['audio_asset_id'].toString()),
                    )
                  else
                    Container(
                      height: 54,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(10), border: Border.all(color: VeloraColors.borderSubtle)),
                      child: Text('No take yet. Press generate on this line.', textAlign: TextAlign.center, style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: VeloraButton(label: 'Regenerate', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, iconSvg: 'refresh', onPressed: _busy ? null : () => _generateLine(selectedLine))),
                      const SizedBox(width: 6),
                      VeloraButton(
                        label: 'Delete',
                        size: VeloraButtonSize.sm,
                        variant: VeloraButtonVariant.danger,
                        onPressed: _busy
                            ? null
                            : () async {
                                try {
                                  await app.api.deleteLine(selectedLine['id'].toString());
                                  _controllers.remove(selectedLine['id'].toString())?.dispose();
                                  _selectedLineId = null;
                                  await _loadScene(app);
                                  await _loadProject(app);
                                } catch (e) {
                                  app.toastError(e);
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLineCard(AppState app, Map<String, dynamic> line, bool active) {
    final id = line['id'].toString();
    final controller = _controllers.putIfAbsent(id, () => TextEditingController(text: (line['text'] ?? '').toString()));
    final color = _parseColor(line['character_color']?.toString());
    final hasTake = line['audio_asset_id'] != null;
    final character = asMapList(_project?['characters']).where((c) => c['id'] == line['character_id']).toList();
    final voiceName = line['voice_name']?.toString();
    final charName = (line['character_name'] ?? 'Unassigned').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _selectLine(id),
          child: AnimatedContainer(
            duration: VeloraMotion.micro,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: active ? const Color(0xFF151827) : VeloraColors.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: active ? const Color(0x667B6CF6) : VeloraColors.borderSubtle),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 108,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(99), border: Border.all(color: VeloraColors.borderDefault)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Flexible(child: Text(charName, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11.5, weight: FontWeight.w500))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      VeloraBadge((line['emotion'] ?? 'neutral').toString().isEmpty ? 'Neutral' : '${(line['emotion'] ?? 'neutral').toString()[0].toUpperCase()}${(line['emotion'] ?? 'neutral').toString().substring(1)}', height: 19, fontSize: 10),
                      if (voiceName == null && character.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text('No voice assigned', style: veloraText(size: 10.5, color: VeloraColors.warning)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: VeloraTextarea(
                    controller: controller,
                    minLines: 1,
                    hint: 'Type ${charName.toLowerCase()}\'s line…',
                    onChanged: (v) => _onLineTextChanged(id, v),
                    style: veloraText(size: 13.5, height: 1.5),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 86,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(hasTake ? formatTime(toDouble(line['duration'])) : '—', style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true)),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          VeloraIconButton(iconSvg: 'play', tooltip: 'Play line', size: 26, iconSize: 12, onPressed: hasTake ? () => app.audio.playAsset(line['audio_asset_id'].toString()) : null),
                          const SizedBox(width: 4),
                          VeloraIconButton(iconSvg: 'refresh', tooltip: 'Regenerate line', size: 26, iconSize: 12, onPressed: _busy ? null : () => _generateLine(line)),
                        ],
                      ),
                      if (line['status'] == 'failed') Padding(padding: const EdgeInsets.only(top: 2), child: Text('Failed', style: veloraText(size: 10, color: VeloraColors.error))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Color _parseColor(String? value) {
  if (value == null) return VeloraColors.speakers.first;
  final hex = value.replaceAll('#', '');
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null || hex.length != 6) return VeloraColors.speakers.first;
  return Color(0xFF000000 | parsed);
}
