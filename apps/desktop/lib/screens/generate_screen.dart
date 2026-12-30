import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

const _languages = <String, String>{
  'en': 'English (US)',
  'en-GB': 'English (UK)',
  'hi': 'Hindi',
  'es': 'Spanish',
  'fr': 'French',
  'de': 'German',
  'it': 'Italian',
  'pt': 'Portuguese',
  'ja': 'Japanese',
  'ko': 'Korean',
  'zh': 'Chinese',
  'ar': 'Arabic',
  'ru': 'Russian',
  'nl': 'Dutch',
  'pl': 'Polish',
  'tr': 'Turkish',
  'vi': 'Vietnamese',
  'id': 'Indonesian',
  'th': 'Thai',
  'sv': 'Swedish',
  'da': 'Danish',
  'fi': 'Finnish',
  'no': 'Norwegian',
  'el': 'Greek',
  'he': 'Hebrew',
  'ms': 'Malay',
  'ta': 'Tamil',
  'te': 'Telugu',
  'bn': 'Bengali',
  'mr': 'Marathi',
  'gu': 'Gujarati',
  'kn': 'Kannada',
  'ml': 'Malayalam',
  'pa': 'Punjabi',
  'or': 'Odia',
  'as': 'Assamese',
  'my': 'Burmese',
  'km': 'Khmer',
  'lo': 'Lao',
  'sw': 'Swahili',
  'tl': 'Tagalog',
};

String languageLabel(String code) {
  final base = code.split('-').first.toLowerCase();
  return _languages[code] ?? _languages[base] ?? code.toUpperCase();
}

class GenerateScreen extends StatefulWidget {
  const GenerateScreen({super.key});

  @override
  State<GenerateScreen> createState() => _GenerateScreenState();
}

class _GenerateScreenState extends State<GenerateScreen> {
  final _scriptController = TextEditingController(
    text: 'When silence settles across the observatory dome, [pause 0.4s] every distant harmonic becomes unmistakably clear. Tonight, we listen closer than ever before.',
  );
  final _instructionController = TextEditingController();
  final _seedController = TextEditingController();
  final _scriptFocus = FocusNode();

  String? _voiceId;
  String _builtinVoice = '';
  String _language = 'en';
  String _emotion = 'calm';
  double _intensity = 0.7;
  double _pace = 1.0;
  bool _autoMaster = true;
  bool _trimSilence = true;

  bool _generating = false;
  double _progress = 0;
  String _progressMessage = '';
  String? _activeJobId;
  int _take = 0;

  Map<String, dynamic>? _asset;
  List<double> _peaks = const [];
  int _handledPendingVoice = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initDefaults());
  }

  void _initDefaults() {
    final app = context.read<AppState>();
    if (_voiceId == null && app.voices.isNotEmpty) {
      final cloned = app.voices.where((v) => v['kind'] == 'cloned').toList();
      _voiceId = (cloned.isNotEmpty ? cloned.first : app.voices.first)['id']?.toString();
    }
    final gen = asMap(app.prefs['generation']);
    _autoMaster = gen['auto_master'] != false;
    _trimSilence = gen['trim_silence'] != false;
    _emotion = (gen['default_emotion'] ?? 'calm').toString();
    _pace = toDouble(gen['default_pace'], 1.0);
    _loadLatestHistory(app);
    setState(() {});
  }

  Future<void> _loadLatestHistory(AppState app) async {
    if (app.history.isEmpty) return;
    final item = app.history.firstWhere((h) => h['meta']?['emotion'] != null || true, orElse: () => app.history.first);
    await _selectAsset(item);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.watch<AppState>();
    if (app.pendingVoiceId != _handledPendingVoice) {
      _handledPendingVoice = app.pendingVoiceId;
      if (app.selectedVoiceId != null) {
        _voiceId = app.selectedVoiceId;
        _scriptFocus.requestFocus();
      }
    }
  }

  Future<void> _selectAsset(Map<String, dynamic> item) async {
    final app = context.read<AppState>();
    try {
      final peaks = await app.api.assetWaveform(item['id'].toString());
      if (!mounted) return;
      setState(() {
        _asset = item;
        _peaks = peaks;
      });
      final meta = asMap(item['meta']);
      if (meta['text'] != null && (_scriptController.text.trim().isEmpty || _take == 0)) {
        // Keep the user's editor text; history click only changes the preview.
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _asset = item;
          _peaks = const [];
        });
      }
    }
  }

  void _insertCue(String cue) {
    final text = _scriptController.text;
    final selection = _scriptController.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final insert = text.isEmpty || text.substring(0, start).endsWith(' ') ? '$cue ' : ' $cue ';
    final updated = text.replaceRange(start, end, insert);
    _scriptController.value = TextEditingValue(text: updated, selection: TextSelection.collapsed(offset: start + insert.length));
    _scriptFocus.requestFocus();
  }

  double get _estimatedSeconds {
    final words = _scriptController.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    return words / 2.6 / _pace;
  }

  Map<String, dynamic> _requestParams(AppState app, {String? emotionOverride, double? paceOverride}) {
    final model = app.modelById(app.activeModelId);
    final caps = asMap(model?['capabilities']);
    final supportsCloning = caps['supports_zero_shot_cloning'] == true;
    final supportsStyle = caps['supports_style_instructions'] == true;
    final supportsEmotion = caps['supports_emotion_control'] == true || supportsStyle;
    final supportsPace = caps['supports_pace_control'] != false;
    final supportsBuiltin = (caps['builtin_voices'] as List? ?? const []).isNotEmpty;
    return {
      'text': _scriptController.text,
      'model_id': app.activeModelId.isEmpty ? null : app.activeModelId,
      'voice_id': supportsCloning ? _voiceId : null,
      'builtin_voice': supportsBuiltin && _builtinVoice.isNotEmpty ? _builtinVoice : null,
      'language': _language,
      // Non-cloning models such as Piper have no emotion or pace control: send neutral
      // defaults instead of a control the backend will reject.
      'emotion': supportsEmotion ? (emotionOverride ?? _emotion) : 'neutral',
      'intensity': supportsEmotion ? _intensity : 0.0,
      'pace': supportsPace ? (paceOverride ?? _pace) : 1.0,
      'instruction': supportsStyle && _instructionController.text.trim().isNotEmpty ? _instructionController.text.trim() : null,
      'seed': int.tryParse(_seedController.text.trim()),
      'auto_master': _autoMaster,
      'trim_silence': _trimSilence,
    };
  }

  Future<void> _generate({bool regenerate = false}) async {
    if (_generating) return;
    final app = context.read<AppState>();
    if (_scriptController.text.trim().isEmpty) {
      app.toast('Write a script first', description: 'Type or paste speech text into the editor.', type: 'warning');
      return;
    }
    if (app.activeModelId.isEmpty) {
      app.toast('No model installed', description: 'Download Piper English or another model in Settings → Models.', type: 'warning');
      return;
    }
    setState(() {
      _generating = true;
      _progress = 0;
      _progressMessage = 'Submitting job…';
    });
    try {
      final job = await app.api.submitSpeech(_requestParams(app));
      _activeJobId = job['id']?.toString();
      final result = await app.waitJob(_activeJobId!, onUpdate: (j) {
        if (!mounted) return;
        setState(() {
          _progress = toDouble(j['progress']);
          _progressMessage = (j['message'] ?? '').toString();
        });
      });
      if (result['status'] != 'completed') {
        final err = asMap(result['error']);
        throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? 'Generation did not finish (${result['status']}).').toString(), hint: err['hint']?.toString());
      }
      final assetResult = asMap(result['result']);
      await app.refreshHistory();
      await _selectAsset(assetResult);
      if (!mounted) return;
      setState(() {
        _take++;
      });
      final rawWarnings = assetResult['warnings'] ?? asMap(assetResult['meta'])['warnings'];
      if (rawWarnings is List && rawWarnings.isNotEmpty) {
        app.toast(
          'Generated with warnings',
          description: rawWarnings.map((w) => w.toString()).join(' '),
          type: 'warning',
        );
      } else {
        app.toast(regenerate ? 'New take ready' : 'Speech generated', description: '${(toDouble(assetResult['duration'])).toStringAsFixed(2)} s · ${assetResult['sample_rate']} Hz · RTF ${assetResult['rtf']}', type: 'success');
      }
      app.notifyInfo('Speech generated', '${(toDouble(assetResult['duration'])).toStringAsFixed(1)} s · ${assetResult['sample_rate']} Hz WAV');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
          _activeJobId = null;
        });
      }
    }
  }

  Future<void> _cancel() async {
    final app = context.read<AppState>();
    final id = _activeJobId;
    if (id == null) return;
    try {
      await app.api.cancelJob(id);
      app.toast('Cancelling job…', type: 'info');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _openExportDialog() async {
    final app = context.read<AppState>();
    final asset = _asset;
    if (asset == null) return;
    final assetId = asset['id'].toString();
    final nameController = TextEditingController(text: (app.modelById(_asset?['meta']?['model_id']?.toString())?['id'] ?? 'velora_speech').toString().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_'));
    String format = 'WAV (Uncompressed)';
    String sampleRateLabel = 'Native (${asset['sample_rate']} Hz)';
    bool normalize = true;
    final saved = await showVeloraDialog<bool>(
      context: context,
      title: 'Export Audio',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Filename'),
            const SizedBox(height: 6),
            VeloraInput(controller: nameController, mono: true),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Format'),
                      const SizedBox(height: 6),
                      VeloraSelect<String>(
                        value: format,
                        items: const [
                          (value: 'WAV (Uncompressed)', label: 'WAV (Uncompressed)'),
                          (value: 'FLAC (Lossless)', label: 'FLAC (Lossless)'),
                          (value: 'MP3 (320 kbps)', label: 'MP3 (320 kbps)'),
                        ],
                        onChanged: (v) => setDialogState(() => format = v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Sample Rate'),
                      const SizedBox(height: 6),
                      VeloraSelect<String>(
                        value: sampleRateLabel,
                        items: [
                          (value: 'Native (${asset['sample_rate']} Hz)', label: 'Native (${asset['sample_rate']} Hz)'),
                          (value: '48000 Hz', label: '48 kHz'),
                          (value: '44100 Hz', label: '44.1 kHz'),
                          (value: '24000 Hz', label: '24 kHz'),
                        ],
                        onChanged: (v) => setDialogState(() => sampleRateLabel = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            VeloraSwitchRow(
              title: 'Normalize loudness (−16 LUFS)',
              description: 'Broadcast-ready mastering pass with FFmpeg loudnorm',
              value: normalize,
              onChanged: (v) => setDialogState(() => normalize = v),
            ),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Export File', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (saved != true || !mounted) return;
    final fmt = format.startsWith('WAV') ? 'wav' : (format.startsWith('FLAC') ? 'flac' : 'mp3');
    final sr = int.tryParse(sampleRateLabel.replaceAll(RegExp(r'[^0-9]'), ''));
    final filename = '${nameController.text.trim().isEmpty ? 'velora_speech' : nameController.text.trim()}.$fmt';
    try {
      final exported = await app.api.exportAsset(assetId, format: fmt, sampleRate: sr, normalizeLufs: normalize ? -16.0 : null, filename: filename);
      final bytes = await app.api.assetBytes(exported['id'].toString());
      final location = await getSaveLocation(suggestedName: filename, acceptedTypeGroups: [XTypeGroup(label: fmt.toUpperCase(), extensions: [fmt])]);
      if (location == null) {
        await app.api.deleteAsset(exported['id'].toString());
        return;
      }
      await _writeFile(location.path, bytes);
      await app.api.deleteAsset(exported['id'].toString());
      app.toast('Exported $filename', description: location.path, type: 'success');
      app.notifyInfo('Audio exported', '$filename · ${humanBytes(bytes.length)}');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _writeFile(String path, List<int> bytes) async {
    final file = XFile.fromData(Uint8List.fromList(bytes));
    await file.saveTo(path);
  }

  @override
  void dispose() {
    _scriptController.dispose();
    _instructionController.dispose();
    _seedController.dispose();
    _scriptFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final model = app.modelById(app.activeModelId);
    final caps = asMap(model?['capabilities']);
    final supportsCloning = caps['supports_zero_shot_cloning'] == true;
    final supportsStyle = caps['supports_style_instructions'] == true;
    final supportsEmotion = caps['supports_emotion_control'] == true || supportsStyle;
    final supportsPace = caps['supports_pace_control'] == true;
    final builtinVoices = (caps['builtin_voices'] as List? ?? const []).map((e) => e.toString()).toList();
    final supportedLanguages = (caps['supported_languages'] as List? ?? const ['en']).map((e) => e.toString()).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final inspectorWidth = constraints.maxWidth < 1080 ? 264.0 : VeloraLayout.inspectorWidth;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _buildMain(app, model, caps, supportsCloning, supportsEmotion, supportsStyle)),
            Container(
              width: inspectorWidth,
              decoration: const BoxDecoration(color: VeloraColors.panel, border: Border(left: BorderSide(color: VeloraColors.borderSubtle))),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: _buildInspector(app, model, caps, supportsCloning, supportsStyle, supportsEmotion, supportsPace, builtinVoices, supportedLanguages),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMain(AppState app, Map<String, dynamic>? model, Map<String, dynamic> caps, bool supportsCloning, bool supportsEmotion, bool supportsStyle) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        children: [
          if (app.backendState != 'online')
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VeloraBanner(type: 'warning', text: 'The backend is offline. Generation is disabled until the local API is running.'),
            )
          else if (app.installedModels.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VeloraBanner(
                type: 'info',
                text: 'No voice model is installed yet. Download Piper English (Lessac, ~63 MB) in Settings → Models to generate speech locally.',
                action: VeloraButton(label: 'Open Models', size: VeloraButtonSize.sm, onPressed: () => app.navigate(7)),
              ),
            )
          else if (model != null && !supportsCloning)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VeloraBanner(
                type: 'info',
                text: '${model['name']} uses its own built-in voice. Voice cloning, emotions and delivery instructions appear when a model that supports them (for example VoxCPM2) is loaded.',
              ),
            ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: VeloraColors.panel,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: VeloraColors.borderSubtle),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 4))],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VeloraColors.borderSubtle))),
                    child: Row(
                      children: [
                        const Overline('Insert cue'),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _cueChip('[pause 0.4s]'),
                                _cueChip('[calm]'),
                                _cueChip('[emphasis]'),
                                _cueChip('[breath]'),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _scriptController,
                          builder: (_, value, __) {
                            final chars = value.text.length;
                            final estSec = _estimatedSeconds;
                            return VeloraBadge('$chars chars · ~${estSec.toStringAsFixed(0)}s', height: 21, fontSize: 10.5);
                          },
                        ),
                        const SizedBox(width: 4),
                        VeloraButton(
                          label: 'Clear',
                          size: VeloraButtonSize.sm,
                          variant: VeloraButtonVariant.ghost,
                          onPressed: () => _scriptController.clear(),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      child: TextField(
                        controller: _scriptController,
                        focusNode: _scriptFocus,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        style: veloraText(size: 15.5, height: 1.7),
                        cursorColor: VeloraColors.accent,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Type or paste your script here… Use [pause 0.4s], [calm], [emphasis] or [breath] cues.',
                          hintStyle: veloraText(size: 15.5, color: VeloraColors.textMuted, height: 1.7),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: VeloraColors.borderSubtle))),
                    child: Row(
                      children: [
                        StatusDot(color: _generating ? VeloraColors.cyan : (app.loadedModel != null ? VeloraColors.success : VeloraColors.textMuted)),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _generating
                                ? '$_progressMessage ${_progress.toStringAsFixed(0)}%'
                                : (app.loadedModel != null
                                    ? 'Local model ready · ${(app.loadedModel!['device'] ?? 'cpu').toString().toUpperCase()}'
                                    : (model != null ? 'Model loads on generate · ${model['name']}' : 'Select a model')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: veloraText(size: 12, color: VeloraColors.textMuted),
                          ),
                        ),
                        if (_generating) ...[
                          SizedBox(width: 120, child: VeloraProgress(value: _progress > 0 ? _progress : null)),
                          const SizedBox(width: 8),
                          VeloraButton(label: 'Cancel', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.ghost, onPressed: _cancel),
                        ] else ...[
                          const VeloraKbd('Ctrl+Enter'),
                          const SizedBox(width: 10),
                          VeloraButton(
                            label: 'Generate Speech',
                            variant: VeloraButtonVariant.primary,
                            iconSvg: 'nav-generate',
                            onPressed: app.backendState == 'online' && app.activeModelId.isNotEmpty ? () => _generate() : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildOutputDock(app),
        ],
      ),
    );
  }

  Widget _cueChip(String cue) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _insertCue(cue),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(99), border: Border.all(color: VeloraColors.borderDefault)),
            child: Text(cue, style: veloraText(size: 11.5, color: VeloraColors.textSecondary, mono: true)),
          ),
        ),
      ),
    );
  }

  Widget _buildOutputDock(AppState app) {
    final asset = _asset;
    final meta = asMap(asset?['meta']);
    final hasAsset = asset != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: VeloraColors.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: VeloraColors.borderSubtle),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        hasAsset ? '${_take > 0 && _asset == app.history.firstOrNull ? 'Take #${_take.toString().padLeft(2, '0')} · ' : ''}${meta['voice_name'] ?? meta['model_name'] ?? app.loadedModel?['name'] ?? 'Speech'}' : 'Generated output',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: veloraText(size: 13, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (hasAsset)
                      meta['truncated_warning'] == true
                          ? VeloraBadge.warning('Check ending', iconSvg: 'alert-triangle', height: 20, fontSize: 10.5)
                          : VeloraBadge.success(meta['lufs'] != null ? 'Mastered' : 'Ready', iconSvg: 'check-circle', height: 20, fontSize: 10.5),
                    const SizedBox(width: 8),
                    if (hasAsset)
                      Flexible(
                        child: Text(
                          '${asset['sample_rate']} Hz · ${toDouble(asset['duration']).toStringAsFixed(1)}s ${(asset['format'] ?? 'wav').toString().toUpperCase()}${meta['lufs'] != null ? ' · ${toDouble(meta['lufs']).toStringAsFixed(1)} LUFS' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true),
                        ),
                      ),
                  ],
                ),
              ),
              VeloraButton(label: 'Regenerate', size: VeloraButtonSize.sm, onPressed: _generating || !hasAsset ? null : () => _generate(regenerate: true)),
              const SizedBox(width: 6),
              VeloraButton(label: 'Export…', size: VeloraButtonSize.sm, onPressed: _generating || !hasAsset ? null : _openExportDialog),
            ],
          ),
          const SizedBox(height: 10),
          if (hasAsset)
            PlayerStrip(
              audioKey: 'asset:${asset['id']}',
              peaks: _peaks,
              durationSeconds: toDouble(asset['duration']),
              onPlayToggle: () => app.audio.playAsset(asset['id'].toString(), filename: meta['filename']?.toString() ?? 'audio.wav'),
              onSeekFraction: (f) => app.audio.seek(Duration(milliseconds: (f * toDouble(asset['duration']) * 1000).round())),
              height: 44,
            )
          else
            Container(
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(10), border: Border.all(color: VeloraColors.borderSubtle)),
              child: Text(
                app.backendState == 'online' ? 'Press Generate Speech to render audio locally. The waveform appears here.' : 'Connect the local backend to generate audio.',
                style: veloraText(size: 12.5, color: VeloraColors.textMuted),
              ),
            ),
          if (app.history.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: app.history.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final h = app.history[i];
                  final hMeta = asMap(h['meta']);
                  final selected = _asset != null && _asset!['id'] == h['id'];
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => _selectAsset(h),
                      child: Container(
                        width: 230,
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected ? VeloraColors.accentSoft : VeloraColors.elevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: selected ? VeloraColors.borderAccent : VeloraColors.borderDefault),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text((hMeta['text'] ?? h['filename'] ?? 'Generated speech').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12, weight: FontWeight.w500)),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Expanded(child: Text((hMeta['voice_name'] ?? hMeta['model_name'] ?? 'Local model').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 10.5, color: VeloraColors.textMuted))),
                                Text('${toDouble(h['duration']).toStringAsFixed(1)}s · ${timeAgo(h['created_at']?.toString())}', style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInspector(
    AppState app,
    Map<String, dynamic>? model,
    Map<String, dynamic> caps,
    bool supportsCloning,
    bool supportsStyle,
    bool supportsEmotion,
    bool supportsPace,
    List<String> builtinVoices,
    List<String> supportedLanguages,
  ) {
    final usable = app.voices;
    final voiceItems = usable.map((v) => (value: v['id'].toString(), label: v['name'].toString())).toList();
    if (_voiceId != null && !voiceItems.any((v) => v.value == _voiceId)) {
      _voiceId = voiceItems.isNotEmpty ? voiceItems.first.value : null;
    }
    final languageItems = supportedLanguages.map((code) => (value: code, label: languageLabel(code))).toList();
    if (!languageItems.any((l) => l.value == _language)) {
      _language = languageItems.isNotEmpty ? languageItems.first.value : 'en';
    }
    final installed = app.installedModels.where((m) => m['environment_ready'] == true).toList();
    final emotionOptions = app.emotions.isNotEmpty
        ? app.emotions
        : const [
            {'id': 'neutral', 'name': 'Neutral'},
            {'id': 'calm', 'name': 'Calm'},
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Overline('Voice & Language'),
        const SizedBox(height: 10),
        if (supportsCloning) ...[
          const FieldLabel('Voice Profile'),
          const SizedBox(height: 6),
          if (voiceItems.isEmpty)
            VeloraButton(
              label: 'Import a reference voice',
              expand: true,
              size: VeloraButtonSize.sm,
              iconSvg: 'upload',
              onPressed: () => app.navigate(1),
              tooltip: 'Open Voice Lab to import clean reference audio',
            )
          else
            VeloraSelect<String>(
              value: _voiceId ?? voiceItems.first.value,
              items: voiceItems,
              onChanged: (v) => setState(() => _voiceId = v),
            ),
          const SizedBox(height: 10),
        ],
        if (builtinVoices.isNotEmpty) ...[
          const FieldLabel('Built-in Voice'),
          const SizedBox(height: 6),
          VeloraSelect<String>(
            value: _builtinVoice.isEmpty ? builtinVoices.first : _builtinVoice,
            items: builtinVoices.map((v) => (value: v, label: v)).toList(),
            onChanged: (v) => setState(() => _builtinVoice = v),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FieldLabel('Language'),
                  const SizedBox(height: 6),
                  VeloraSelect<String>(
                    value: _language,
                    items: languageItems,
                    onChanged: (v) => setState(() => _language = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const FieldLabel('Engine'),
        const SizedBox(height: 6),
        if (installed.isEmpty)
          Text('No installed models. Open Settings → Models to download one.', style: veloraText(size: 12, color: VeloraColors.warning, height: 1.4))
        else
          VeloraSelect<String>(
            value: app.activeModelId,
            items: installed.map((m) => (value: m['id'].toString(), label: m['name'].toString())).toList(),
            onChanged: (v) => app.selectModel(v),
          ),
        if (model != null) ...[
          const SizedBox(height: 6),
          Text(
            'Supports: ${[
              if (supportsCloning) 'zero-shot cloning',
              if (supportsStyle) 'style instructions',
              if (supportsEmotion) 'emotion',
              if (supportsPace) 'pace',
            ].join(', ').ifEmpty('basic TTS')}',
            style: veloraText(size: 11, color: VeloraColors.textMuted),
          ),
        ],
        const SizedBox(height: 14),
        const VeloraDivider(),
        const SizedBox(height: 14),
        const Overline('Delivery & Expression'),
        const SizedBox(height: 10),
        const FieldLabel('Emotion Preset'),
        const SizedBox(height: 6),
        VeloraSelect<String>(
          value: supportsEmotion ? _emotion : 'neutral',
          items: emotionOptions.map((e) => (value: e['id'].toString(), label: e['name'].toString())).toList(),
          enabled: supportsEmotion,
          onChanged: (v) => setState(() => _emotion = v),
        ),
        const SizedBox(height: 10),
        VeloraSlider(
          label: 'Emotion Intensity',
          value: _intensity * 100,
          min: 0,
          max: 100,
          valueLabel: '${(_intensity * 100).toStringAsFixed(0)}%',
          enabled: supportsEmotion,
          onChanged: (v) => setState(() => _intensity = v / 100),
        ),
        const SizedBox(height: 4),
        VeloraSlider(
          label: 'Speaking Pace',
          value: _pace,
          min: 0.7,
          max: 1.4,
          valueLabel: '${_pace.toStringAsFixed(2)}×',
          enabled: supportsPace,
          onChanged: (v) => setState(() => _pace = v),
        ),
        const SizedBox(height: 8),
        const FieldLabel('Delivery Instruction'),
        const SizedBox(height: 6),
        VeloraTextarea(
          controller: _instructionController,
          hint: supportsStyle ? 'Describe pacing, breathiness and intent…' : 'Not supported by the selected model',
          enabled: supportsStyle,
          minLines: 2,
        ),
        const SizedBox(height: 14),
        const VeloraDivider(),
        const SizedBox(height: 14),
        const Overline('Output & Determinism'),
        const SizedBox(height: 10),
        const FieldLabel('Seed', trailing: Text('(blank = random)', style: TextStyle(fontSize: 10.5, color: VeloraColors.textMuted))),
        const SizedBox(height: 6),
        VeloraInput(controller: _seedController, mono: true, hint: 'e.g. 849204'),
        const SizedBox(height: 6),
        VeloraSwitchRow(
          title: 'Auto-master (−16 LUFS)',
          description: 'Apply FFmpeg loudness normalization',
          value: _autoMaster,
          onChanged: (v) => setState(() => _autoMaster = v),
        ),
        VeloraSwitchRow(
          title: 'Trim edge silence',
          description: 'Remove lead/tail room noise',
          value: _trimSilence,
          onChanged: (v) => setState(() => _trimSilence = v),
        ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
