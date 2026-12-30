import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

class VoiceLabScreen extends StatefulWidget {
  const VoiceLabScreen({super.key});

  @override
  State<VoiceLabScreen> createState() => _VoiceLabScreenState();
}

class _VoiceLabScreenState extends State<VoiceLabScreen> {
  final _searchController = TextEditingController();
  String _filter = 'All';
  String? _selectedId;
  List<double> _peaks = const [];
  bool _loadingPeaks = false;
  bool _previewing = false;
  String _trainingModelId = 'voxcpm2';
  Map<String, dynamic>? _requirements;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _selected(AppState app) {
    final list = _filtered(app);
    if (list.isEmpty) return null;
    final byId = list.where((v) => v['id'] == _selectedId).toList();
    return byId.isNotEmpty ? byId.first : list.first;
  }

  List<Map<String, dynamic>> _filtered(AppState app) {
    final q = _searchController.text.trim().toLowerCase();
    return app.voices.where((v) {
      final kindOk = _filter == 'All' || (v['kind'] ?? '').toString().toLowerCase() == _filter.toLowerCase();
      final qOk = q.isEmpty || (v['name'] ?? '').toString().toLowerCase().contains(q) || (v['language'] ?? '').toString().toLowerCase().contains(q);
      return kindOk && qOk;
    }).toList();
  }

  Future<void> _loadPeaks(AppState app, String voiceId) async {
    setState(() => _loadingPeaks = true);
    try {
      final peaks = await app.api.voiceWaveform(voiceId);
      if (!mounted || _selected(app)?['id'] != voiceId) return;
      setState(() => _peaks = peaks);
    } catch (_) {
      if (mounted) setState(() => _peaks = const []);
    } finally {
      if (mounted) setState(() => _loadingPeaks = false);
    }
  }

  Future<void> _importVoice({bool clone = true}) async {
    final app = context.read<AppState>();
    final file = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'Audio', extensions: ['wav', 'mp3', 'flac', 'ogg', 'm4a'])]);
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    final nameController = TextEditingController(text: file.name.split('.').first);
    final descController = TextEditingController();
    String language = 'en';
    String kind = clone ? 'cloned' : 'reference';
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'New Voice Profile',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Name'),
            const SizedBox(height: 6),
            VeloraInput(controller: nameController, hint: 'e.g. Elena — Documentary'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Type'),
                      const SizedBox(height: 6),
                      VeloraSelect<String>(
                        value: kind,
                        items: const [
                          (value: 'cloned', label: 'Cloned (zero-shot usable)'),
                          (value: 'reference', label: 'Reference recording'),
                          (value: 'trained', label: 'Trained profile'),
                        ],
                        onChanged: (v) => setDialogState(() => kind = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 130,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Language'),
                      const SizedBox(height: 6),
                      VeloraSelect<String>(
                        value: language,
                        items: const [
                          (value: 'en', label: 'English'),
                          (value: 'hi', label: 'Hindi'),
                          (value: 'es', label: 'Spanish'),
                          (value: 'fr', label: 'French'),
                          (value: 'de', label: 'German'),
                          (value: 'ja', label: 'Japanese'),
                          (value: 'zh', label: 'Chinese'),
                          (value: 'ar', label: 'Arabic'),
                        ],
                        onChanged: (v) => setDialogState(() => language = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const FieldLabel('Description / notes'),
            const SizedBox(height: 6),
            VeloraInput(controller: descController, hint: 'Tone, recording chain, use case…'),
            const SizedBox(height: 10),
            Text('File: ${file.name} · ${humanBytes(bytes.length)} · the backend validates duration, noise and clipping.', style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(
          label: 'Create Profile',
          variant: VeloraButtonVariant.primary,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (ok != true) return;
    try {
      final voice = await app.api.importVoice(bytes: bytes, filename: file.name, name: nameController.text.trim(), kind: kind, language: language, description: descController.text.trim());
      await app.refreshVoices();
      setState(() {
        _selectedId = voice['id']?.toString();
        _filter = 'All';
      });
      final status = voice['validation_status'] == 'verified';
      app.toast(status ? 'Voice profile created' : 'Voice profile created with warnings', description: (voice['validation_message'] ?? '').toString(), type: status ? 'success' : 'warning');
      app.notifyInfo('Voice profile added', voice['name']?.toString() ?? '');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _recordVoice() async {
    final app = context.read<AppState>();
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        app.toast('Microphone permission denied', description: 'Allow microphone access in Windows Settings, or import a file instead.', type: 'warning');
        return;
      }
      final dir = Directory.systemTemp.createTempSync('velora_rec');
      final path = '${dir.path}${Platform.pathSeparator}recording.wav';
      await recorder.start(const RecordConfig(encoder: AudioEncoder.wav), path: path);
      if (!mounted) return;
      await showVeloraDialog<void>(
        context: context,
        title: 'Record Reference Audio',
        width: 420,
        content: _RecordingDialog(
          onStop: () => Navigator.of(context).pop(),
        ),
      );
      final savedPath = await recorder.stop();
      await recorder.dispose();
      final usePath = savedPath ?? path;
      final recorded = File(usePath);
      if (!recorded.existsSync() || recorded.lengthSync() < 2000) {
        app.toast('Recording was too short', type: 'warning');
        return;
      }
      final bytes = await recorded.readAsBytes();
      final voice = await app.api.importVoice(bytes: bytes, filename: 'recording.wav', name: 'Mic Take ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}', kind: 'cloned', language: 'en');
      await app.refreshVoices();
      setState(() {
        _selectedId = voice['id']?.toString();
        _filter = 'All';
      });
      app.toast('Recording saved as voice profile', description: (voice['validation_message'] ?? '').toString(), type: voice['validation_status'] == 'verified' ? 'success' : 'warning');
    } catch (e) {
      try {
        await recorder.dispose();
      } catch (_) {}
      app.toastError(e);
    }
  }

  Future<void> _previewVoice(AppState app, Map<String, dynamic> voice) async {
    if (_previewing) return;
    setState(() => _previewing = true);
    try {
      final job = await app.api.previewVoice(voice['id'].toString(), modelId: app.activeModelId.isEmpty ? null : app.activeModelId);
      final result = await app.waitJob(job['id'].toString());
      if (result['status'] != 'completed') {
        final err = asMap(result['error']);
        throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? 'Preview failed').toString(), hint: err['hint']?.toString());
      }
      final asset = asMap(result['result']);
      await app.audio.playAsset(asset['id'].toString());
      app.toast('Preview generated', description: '${(toDouble(asset['duration'])).toStringAsFixed(1)} s · ${asset['sample_rate']} Hz', type: 'success');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Future<void> _renameVoice(AppState app, Map<String, dynamic> voice) async {
    final nameController = TextEditingController(text: voice['name']?.toString() ?? '');
    final descController = TextEditingController(text: voice['description']?.toString() ?? '');
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Edit Voice Profile',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FieldLabel('Name'),
          const SizedBox(height: 6),
          VeloraInput(controller: nameController),
          const SizedBox(height: 12),
          const FieldLabel('Description / notes'),
          const SizedBox(height: 6),
          VeloraTextarea(controller: descController, minLines: 2),
        ],
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Save', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.updateVoice(voice['id'].toString(), {'name': nameController.text.trim(), 'description': descController.text.trim()});
      await app.refreshVoices();
      app.toast('Voice profile updated', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _deleteVoice(AppState app, Map<String, dynamic> voice) async {
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Delete Voice Profile',
      width: 420,
      content: Text('Delete "${voice['name']}"? Its reference recording is removed from local storage. Generated audio is not affected.', style: veloraText(size: 13, color: VeloraColors.textSecondary, height: 1.5)),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Delete Voice', variant: VeloraButtonVariant.danger, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.deleteVoice(voice['id'].toString());
      await app.refreshVoices();
      if (_selectedId == voice['id']) _selectedId = null;
      app.toast('Voice profile deleted', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _loadRequirements(AppState app, String modelId) async {
    try {
      final req = await app.api.trainingRequirements(modelId);
      if (mounted) setState(() => _requirements = req);
    } catch (_) {}
  }

  Future<void> _openTrainingDialog(AppState app) async {
    final modelIds = app.models.map((m) => m['id'].toString()).toList();
    if (!modelIds.contains(_trainingModelId) && modelIds.isNotEmpty) {
      _trainingModelId = modelIds.contains('voxcpm2') ? 'voxcpm2' : modelIds.first;
    }
    setState(() => _requirements = null);
    await _loadRequirements(app, _trainingModelId);
    if (!mounted) return;
    await showVeloraDialog<void>(
      context: context,
      title: 'Optional Fine-Tuning',
      width: 520,
      content: StatefulBuilder(
        builder: (context, setDialogState) {
          final req = _requirements;
          final canTrain = req?['can_train_on_this_machine'] == true;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const FieldLabel('Target model'),
              const SizedBox(height: 6),
              VeloraSelect<String>(
                value: _trainingModelId,
                items: modelIds.map((id) => (value: id, label: app.modelById(id)?['name']?.toString() ?? id)).toList(),
                onChanged: (v) async {
                  setDialogState(() => _trainingModelId = v);
                  final loaded = await app.api.trainingRequirements(v);
                  setState(() => _requirements = loaded);
                  setDialogState(() {});
                },
              ),
              const SizedBox(height: 12),
              if (req == null)
                const Padding(padding: EdgeInsets.all(12), child: Center(child: VeloraSpinner()))
              else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderDefault)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          VeloraBadge(
                            canTrain ? 'Available on this machine' : 'Not available on this machine',
                            fg: canTrain ? VeloraColors.success : VeloraColors.warning,
                            bg: canTrain ? VeloraColors.successSoft : VeloraColors.warningSoft,
                            border: canTrain ? const Color(0x4734D399) : const Color(0x47F5B041),
                            height: 20,
                            fontSize: 10.5,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('Model support: ${req['supported_by_model'] == true ? 'fine-tuning declared' : 'no fine-tuning'}', style: veloraText(size: 12.5)),
                      Text('Upstream requirement: ${req['required_vram_gb']} GB VRAM · this GPU: ${req['gpu_vram_gb']} GB', style: veloraText(size: 12.5, color: VeloraColors.textSecondary)),
                      if ((req['reasons'] as List? ?? const []).isNotEmpty) ...[
                        const SizedBox(height: 6),
                        ...(req['reasons'] as List).map((r) => Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $r', style: veloraText(size: 12, color: VeloraColors.warning)))),
                      ],
                      const SizedBox(height: 6),
                      Text((req['note'] ?? '').toString(), style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                VeloraButton(
                  label: 'Validate a Training Dataset…',
                  iconSvg: 'upload',
                  expand: true,
                  onPressed: () => _validateDataset(app),
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        VeloraButton(label: 'Close', onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }

  Future<void> _validateDataset(AppState app) async {
    final files = await openFiles(acceptedTypeGroups: const [XTypeGroup(label: 'Audio', extensions: ['wav', 'flac', 'mp3'])]);
    if (files.isEmpty) return;
    final payload = <({String name, List<int> bytes})>[];
    for (final f in files) {
      payload.add((name: f.name, bytes: await f.readAsBytes()));
    }
    try {
      final report = await app.api.createTrainingDataset(payload);
      final clips = asListOfMaps(report['clips']);
      app.notifyInfo('Dataset validated', '${report['valid_clips']}/${report['total_clips']} clips · ${report['total_minutes']} min');
      if (!mounted) return;
      await showVeloraDialog<void>(
        context: context,
        title: 'Dataset Report',
        width: 520,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                VeloraBadge(report['ready'] == true ? 'Ready' : 'Needs more audio', fg: report['ready'] == true ? VeloraColors.success : VeloraColors.warning, bg: report['ready'] == true ? VeloraColors.successSoft : VeloraColors.warningSoft, border: VeloraColors.borderDefault, height: 20, fontSize: 10.5),
                const SizedBox(width: 8),
                Text('${report['valid_clips']}/${report['total_clips']} valid · ${report['total_minutes']} min', style: veloraText(size: 12.5, mono: true)),
              ],
            ),
            const SizedBox(height: 8),
            Text((report['recommendation'] ?? '').toString(), style: veloraText(size: 12.5, color: VeloraColors.textSecondary, height: 1.5)),
            const SizedBox(height: 10),
            ...clips.map((c) {
              final ok = c['ok'] == true;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    VeloraIcon(ok ? 'check-circle' : 'alert-triangle', size: 13, color: ok ? VeloraColors.success : VeloraColors.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${c['file']} · ${toDouble(c['duration']).toStringAsFixed(1)} s', style: veloraText(size: 12, mono: true)),
                          if (c['issues'] is List && (c['issues'] as List).isNotEmpty) Text((c['issues'] as List).join(' '), style: veloraText(size: 11.5, color: VeloraColors.warning)),
                          if (c['warnings'] is List && (c['warnings'] as List).isNotEmpty) Text((c['warnings'] as List).join(' '), style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 8),
            Text('Dataset ID: ${report['dataset_id']}', style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true)),
          ],
        ),
        actions: [
          VeloraButton(label: 'Close', onPressed: () => Navigator.of(context).pop()),
          VeloraButton(
            label: 'Start Training',
            variant: VeloraButtonVariant.primary,
            onPressed: () async {
              Navigator.of(context).pop();
              try {
                await app.api.startTraining({'model_id': _trainingModelId, 'dataset_id': report['dataset_id'], 'voice_name': 'New Trained Voice'});
                app.toast('Training started', type: 'success');
              } catch (e) {
                app.toastError(e);
              }
            },
          ),
        ],
      );
    } catch (e) {
      app.toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final selected = _selected(app);
    if (selected != null && _selectedId != selected['id']) {
      _selectedId = selected['id']?.toString();
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPeaks(app, _selectedId!));
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 300,
          decoration: const BoxDecoration(color: VeloraColors.sidebar, border: Border(right: BorderSide(color: VeloraColors.borderSubtle))),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                child: VeloraInput(controller: _searchController, hint: 'Search voice library…', prefixIcon: 'search'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SegmentedTabs(
                  labels: const ['All', 'Reference', 'Cloned', 'Trained'],
                  selected: const ['All', 'Reference', 'Cloned', 'Trained'].indexOf(_filter),
                  expand: true,
                  onChanged: (i) => setState(() => _filter = const ['All', 'Reference', 'Cloned', 'Trained'][i]),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _filtered(app).isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          app.voices.isEmpty ? 'No voice profiles yet. Import a clean 10–30 s recording to build your library.' : 'No voices match this filter.',
                          style: veloraText(size: 12.5, color: VeloraColors.textMuted, height: 1.5),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        itemCount: _filtered(app).length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final v = _filtered(app)[i];
                          final active = selected != null && selected['id'] == v['id'];
                          return _VoiceCard(voice: v, active: active, onTap: () => setState(() => _selectedId = v['id']?.toString()));
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: VeloraButton(label: '+ New Voice Profile', variant: VeloraButtonVariant.primary, expand: true, onPressed: () => _importVoice(clone: true)),
              ),
            ],
          ),
        ),
        Expanded(
          child: selected == null
              ? EmptyState(
                  iconSvg: 'nav-voice-lab',
                  title: 'Your voice library is empty',
                  description: 'Import a clean 10–30 second reference recording or capture directly with your microphone to create a zero-shot voice profile.',
                  actionLabel: 'Import Reference Audio',
                  actionIcon: 'upload',
                  onAction: () => _importVoice(clone: true),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(app, selected),
                      const SizedBox(height: 10),
                      if ((selected['description'] ?? '').toString().isNotEmpty)
                        Text(selected['description'].toString(), style: veloraText(size: 13, color: VeloraColors.textSecondary)),
                      if (selected['validation_status'] == 'needs_review') ...[
                        const SizedBox(height: 12),
                        VeloraBanner(type: 'warning', text: 'Reference clip warning: ${selected['validation_message'] ?? 'Review the recording quality.'}'),
                      ],
                      const SizedBox(height: 14),
                      VeloraCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(child: Text('Reference Audio Preview', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                                Text(
                                  '${(selected['reference_path']?.toString().split('/').last ?? 'no reference')} · ${formatTime(toDouble(selected['reference_duration']))}',
                                  style: veloraText(size: 11.5, color: VeloraColors.textMuted, mono: true),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            PlayerStrip(
                              audioKey: 'voice:${selected['id']}',
                              peaks: _loadingPeaks ? const [] : _peaks,
                              durationSeconds: toDouble(selected['reference_duration']),
                              onPlayToggle: () => app.audio.playVoiceReference(selected['id'].toString()),
                              height: 44,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: MetricTile(label: 'Signal-to-Noise', value: '${toDouble(selected['snr_db']).toStringAsFixed(1)} dB', color: selected['validation_status'] == 'verified' ? VeloraColors.success : VeloraColors.warning, mono: true)),
                                const SizedBox(width: 8),
                                Expanded(child: MetricTile(label: 'Sample Rate', value: '${toDouble(selected['sample_rate']).toStringAsFixed(0)} Hz', mono: true)),
                                const SizedBox(width: 8),
                                Expanded(child: MetricTile(label: 'Loudness', value: '${toDouble(selected['loudness_lufs']).toStringAsFixed(1)} LUFS', mono: true)),
                                const SizedBox(width: 8),
                                Expanded(child: MetricTile(label: 'Clipping', value: '${toDouble(selected['clipping_pct']).toStringAsFixed(2)}%', mono: true)),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0x8C12151D),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: VeloraColors.borderDefault),
                        ),
                        child: Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Zero-Shot Cloning & Capture', style: veloraText(size: 13.5, weight: FontWeight.w600)),
                                const SizedBox(height: 3),
                                Text('Drop WAV, FLAC or MP3 (10–60 s clean speech) or record directly from your studio microphone.', style: veloraText(size: 12.5, color: VeloraColors.textSecondary)),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                VeloraButton(label: 'Record Audio', size: VeloraButtonSize.sm, iconSvg: 'record', onPressed: _recordVoice),
                                const SizedBox(width: 8),
                                VeloraButton(label: 'Import File…', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, iconSvg: 'upload', onPressed: () => _importVoice(clone: true)),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      VeloraCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Expanded(child: Text('Optional Fine-Tuning', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                                const VeloraBadge('LoRA · Local GPU', height: 20, fontSize: 10.5),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('For long-form projects with 5–15 minutes of clean studio audio, train a dedicated adapter stored privately in your local storage. Fine-tuning is separate from zero-shot cloning.', style: veloraText(size: 12.5, color: VeloraColors.textSecondary, height: 1.55)),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Requirements are checked against your real GPU before any training starts.',
                                    style: veloraText(size: 11.5, color: VeloraColors.textMuted, mono: true),
                                  ),
                                ),
                                VeloraButton(label: 'Configure Training…', size: VeloraButtonSize.sm, onPressed: () => _openTrainingDialog(app)),
                              ],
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
  }

  Widget _buildHeader(AppState app, Map<String, dynamic> v) {
    final kind = (v['kind'] ?? 'reference').toString();
    final verified = v['validation_status'] == 'verified';
    final avatarColor = switch (kind) {
      'cloned' => VeloraColors.accentSolid,
      'trained' => const Color(0xFF0284C7),
      _ => const Color(0xFFB45309),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(colors: [avatarColor, VeloraColors.hover], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Text(initialsOf(v['name']?.toString() ?? 'V'), style: veloraText(size: 16, weight: FontWeight.w600, color: Colors.white)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v['name']?.toString() ?? 'Voice', style: veloraText(size: 20, weight: FontWeight.w600, height: 1.2)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  VeloraBadge('${kind[0].toUpperCase()}${kind.substring(1)} Voice', fg: kind == 'cloned' ? VeloraColors.accentText : (kind == 'trained' ? VeloraColors.cyanText : VeloraColors.textSecondary), bg: kind == 'cloned' ? VeloraColors.accentSoft : (kind == 'trained' ? VeloraColors.cyanSoft : VeloraColors.hover), border: kind == 'cloned' ? const Color(0x477B6CF6) : (kind == 'trained' ? const Color(0x4738BDF8) : VeloraColors.borderSubtle)),
                  verified ? VeloraBadge.success('Validation Passed', iconSvg: 'check-circle') : VeloraBadge.warning('Review Reference', iconSvg: 'alert-triangle'),
                  Text((v['language'] ?? 'en').toString().toUpperCase(), style: veloraText(size: 12, color: VeloraColors.textMuted)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        VeloraIconButton(iconSvg: 'refresh', tooltip: 'Rename / edit profile', size: 30, onPressed: () => _renameVoice(app, v)),
        const SizedBox(width: 4),
        VeloraIconButton(iconSvg: 'x-circle', tooltip: 'Delete voice profile', size: 30, onPressed: () => _deleteVoice(app, v)),
        const SizedBox(width: 8),
        VeloraButton(label: 'Preview Voice', size: VeloraButtonSize.sm, iconSvg: _previewing ? 'stop' : 'play', onPressed: _previewing || app.backendState != 'online' ? null : () => _previewVoice(app, v)),
        const SizedBox(width: 8),
        VeloraButton(label: 'Use in Generate', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, onPressed: () => app.useVoiceInGenerate(v['id'].toString())),
      ],
    );
  }
}

class _VoiceCard extends StatefulWidget {
  const _VoiceCard({required this.voice, required this.active, required this.onTap});
  final Map<String, dynamic> voice;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_VoiceCard> createState() => _VoiceCardState();
}

class _VoiceCardState extends State<_VoiceCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.voice;
    final kind = (v['kind'] ?? 'reference').toString();
    final avatarColor = switch (kind) {
      'cloned' => VeloraColors.accentSolid,
      'trained' => const Color(0xFF0284C7),
      _ => const Color(0xFFB45309),
    };
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: VeloraMotion.micro,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: widget.active ? VeloraColors.accentSoft : (_hover ? VeloraColors.hover : VeloraColors.panel),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: widget.active ? const Color(0x667B6CF6) : (_hover ? VeloraColors.borderDefault : VeloraColors.borderSubtle)),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(colors: [avatarColor, VeloraColors.hover], begin: Alignment.topLeft, end: Alignment.bottomRight),
                ),
                child: Text(initialsOf(v['name']?.toString() ?? 'V'), style: veloraText(size: 12, weight: FontWeight.w600, color: Colors.white)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(v['name']?.toString() ?? 'Voice', maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12.5, weight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        VeloraBadge(
                          '${kind[0].toUpperCase()}${kind.substring(1)}',
                          height: 19,
                          fontSize: 10,
                          fg: kind == 'cloned' ? VeloraColors.accentText : (kind == 'trained' ? VeloraColors.cyanText : VeloraColors.textSecondary),
                          bg: kind == 'cloned' ? VeloraColors.accentSoft : (kind == 'trained' ? VeloraColors.cyanSoft : VeloraColors.hover),
                          border: kind == 'cloned' ? const Color(0x477B6CF6) : (kind == 'trained' ? const Color(0x4738BDF8) : VeloraColors.borderSubtle),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${(v['language'] ?? 'en').toString().toUpperCase()} · ${formatTime(toDouble(v['reference_duration']))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<Map<String, dynamic>> asListOfMaps(dynamic value) {
  if (value is List) return value.map((e) => asMap(e)).toList();
  return [];
}

class _RecordingDialog extends StatefulWidget {
  const _RecordingDialog({required this.onStop});
  final VoidCallback onStop;

  @override
  State<_RecordingDialog> createState() => _RecordingDialogState();
}

class _RecordingDialogState extends State<_RecordingDialog> {
  final DateTime _started = DateTime.now();
  Timer? _timer;
  String _elapsed = '00:00';

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final d = DateTime.now().difference(_started);
      setState(() => _elapsed = formatTime(d.inMilliseconds / 1000));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(color: VeloraColors.errorSoft, shape: BoxShape.circle, border: Border.all(color: VeloraColors.error.withValues(alpha: 0.4))),
          child: const Center(child: VeloraIcon('record', size: 28, color: VeloraColors.error)),
        ),
        const SizedBox(height: 14),
        Text('Recording… $_elapsed', style: veloraText(size: 14, weight: FontWeight.w600, mono: true)),
        const SizedBox(height: 6),
        Text('Read 10–30 seconds of clean speech. Keep the microphone steady.', textAlign: TextAlign.center, style: veloraText(size: 12, color: VeloraColors.textSecondary)),
        const SizedBox(height: 14),
        VeloraButton(
          label: 'Stop Recording',
          variant: VeloraButtonVariant.danger,
          iconSvg: 'stop',
          onPressed: () {
            _timer?.cancel();
            widget.onStop();
          },
        ),
      ],
    );
  }
}
