import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_client.dart';
import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

const _styleOptions = <String, String>{
  'cinematic_narration': 'Cinematic Narration',
  'conversational_studio': 'Conversational Studio',
  'crisp_technical': 'Crisp Technical',
  'hushed_close_mic': 'Hushed Close-Mic',
};

class ExpressionLabScreen extends StatefulWidget {
  const ExpressionLabScreen({super.key});

  @override
  State<ExpressionLabScreen> createState() => _ExpressionLabScreenState();
}

class _ExpressionLabScreenState extends State<ExpressionLabScreen> {
  final _scriptController = TextEditingController(
    text: 'When silence settles across the observatory dome, every distant harmonic becomes unmistakably clear. Tonight, we listen closer than ever before.',
  );
  final _instructionController = TextEditingController();
  String? _voiceId;
  String _emotion = 'calm';
  double _intensity = 72;
  double _pace = 0.94;
  double _pauseMs = 420;
  String _style = 'cinematic_narration';
  bool _busy = false;
  String _busyMessage = '';
  double _progress = 0;

  Map<String, dynamic>? _takeA;
  Map<String, dynamic>? _takeB;
  List<double> _peaksA = const [];
  List<double> _peaksB = const [];
  String _activeTake = 'B';
  bool _loadedPrefs = false;

  @override
  void initState() {
    super.initState();
    _scriptController.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedPrefs) return;
    _loadedPrefs = true;
    final prefs = context.read<AppState>().prefs;
    final saved = asMap(prefs['expression']);
    if (saved.isNotEmpty) {
      _emotion = (saved['emotion'] ?? _emotion).toString();
      _intensity = toDouble(saved['intensity'], _intensity);
      _pace = toDouble(saved['pace'], _pace);
      _pauseMs = toDouble(saved['pause_ms'], _pauseMs);
      _style = (saved['style'] ?? _style).toString();
      _instructionController.text = (saved['instruction'] ?? '').toString();
      _activeTake = (saved['active_take'] ?? _activeTake).toString();
    }
  }

  @override
  void dispose() {
    _scriptController.dispose();
    _instructionController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _params(AppState app, {required bool takeB, String? instructionOverride}) {
    final model = app.modelById(app.activeModelId);
    final caps = asMap(model?['capabilities']);
    final fallbackVoice = app.usableVoices.isNotEmpty ? app.usableVoices.first['id']?.toString() : null;
    final cloneVoice = (_voiceId != null && app.usableVoices.any((v) => v['id']?.toString() == _voiceId)) ? _voiceId : fallbackVoice;
    final supportsEmotion = caps['supports_emotion_control'] == true || caps['supports_style_instructions'] == true;
    final builtin = (caps['builtin_voices'] as List? ?? const []).isNotEmpty ? (caps['builtin_voices'] as List).first.toString() : null;
    return {
      'text': _scriptController.text,
      'model_id': app.activeModelId.isEmpty ? null : app.activeModelId,
      'voice_id': caps['supports_zero_shot_cloning'] == true ? cloneVoice : null,
      'builtin_voice': caps['supports_zero_shot_cloning'] == true ? null : builtin,
      'language': 'en',
      'emotion': takeB && supportsEmotion ? _emotion : 'neutral',
      'intensity': takeB && supportsEmotion ? _intensity / 100 : 0.0,
      'pace': takeB ? _pace : 1.0,
      'pause_ms': takeB ? _pauseMs.round() : 350,
      'style': takeB && caps['supports_style_instructions'] == true ? _style : null,
      'instruction': takeB && caps['supports_style_instructions'] == true && instructionOverride != null && instructionOverride.trim().isNotEmpty ? instructionOverride.trim() : null,
      'auto_master': true,
      'trim_silence': true,
    };
  }

  Future<Map<String, dynamic>> _runTake(AppState app, bool takeB) async {
    final job = await app.api.submitSpeech(_params(app, takeB: takeB, instructionOverride: _instructionController.text));
    final result = await app.waitJob(job['id'].toString(), onUpdate: (j) {
      if (!mounted) return;
      setState(() {
        _progress = toDouble(j['progress']);
        _busyMessage = (j['message'] ?? '').toString();
      });
    });
    if (result['status'] != 'completed') {
      final err = asMap(result['error']);
      throw ApiException(0, (err['code'] ?? 'job_failed').toString(), (err['message'] ?? 'Generation failed').toString(), hint: err['hint']?.toString());
    }
    return asMap(result['result']);
  }

  Future<void> _generateComparison() async {
    if (_busy) return;
    final app = context.read<AppState>();
    if (_scriptController.text.trim().isEmpty) {
      app.toast('Write a script first', type: 'warning');
      return;
    }
    if (app.activeModelId.isEmpty) {
      app.toast('No model installed', description: 'Download a model in Settings → Models.', type: 'warning');
      return;
    }
    setState(() {
      _busy = true;
      _busyMessage = 'Generating Take A (neutral baseline)…';
      _progress = 0;
    });
    try {
      final a = await _runTake(app, false);
      final caps = asMap(app.modelById(app.activeModelId)?['capabilities']);
      final emotionSupported = caps['supports_emotion_control'] == true || caps['supports_style_instructions'] == true;
      if (mounted) setState(() => _busyMessage = emotionSupported ? 'Generating Take B ($_emotion)…' : 'Generating Take B (neutral; emotion is locked on this model)…');
      final b = await _runTake(app, true);
      final peaksA = await app.api.assetWaveform(a['id'].toString());
      final peaksB = await app.api.assetWaveform(b['id'].toString());
      await app.refreshHistory();
      if (!mounted) return;
      setState(() {
        _takeA = a;
        _takeB = b;
        _peaksA = peaksA;
        _peaksB = peaksB;
        _activeTake = 'B';
      });
      app.toast('Comparison ready', description: 'Take A ${toDouble(a['duration']).toStringAsFixed(1)} s · Take B ${toDouble(b['duration']).toStringAsFixed(1)} s', type: 'success');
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

  Future<void> _keepTake(AppState app, String take, Map<String, dynamic> asset) async {
    setState(() => _activeTake = take);
    try {
      await app.updatePrefs({
        'expression': {
          'emotion': _emotion,
          'intensity': _intensity,
          'pace': _pace,
          'pause_ms': _pauseMs,
          'style': _style,
          'instruction': _instructionController.text,
          'active_take': take,
          'kept_asset': asset['id'],
          'kept_at': DateTime.now().toIso8601String(),
        },
      });
      app.toast('Take $take kept as the active expression preset', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _savePreset(AppState app) async {
    try {
      await app.updatePrefs({
        'expression': {
          'emotion': _emotion,
          'intensity': _intensity,
          'pace': _pace,
          'pause_ms': _pauseMs,
          'style': _style,
          'instruction': _instructionController.text,
          'active_take': _activeTake,
        },
      });
      app.toast('Expression preset saved', description: '${_emotion[0].toUpperCase()}${_emotion.substring(1)} · ${_intensity.toStringAsFixed(0)}% · ${_pace.toStringAsFixed(2)}×', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final model = app.modelById(app.activeModelId);
    final caps = asMap(model?['capabilities']);
    final supportsStyle = caps['supports_style_instructions'] == true;
    final supportsEmotion = caps['supports_emotion_control'] == true || supportsStyle;
    final supportsPace = caps['supports_pace_control'] == true;
    final supportsEmphasis = caps['supports_emphasis'] == true;
    final emotions = app.emotions.isNotEmpty
        ? app.emotions
        : const [
            {'id': 'neutral', 'name': 'Neutral', 'description': 'Balanced natural delivery'},
            {'id': 'calm', 'name': 'Calm', 'description': 'Grounded, unhurried breath'},
          ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final inspectorWidth = constraints.maxWidth < 1080 ? 264.0 : VeloraLayout.inspectorWidth;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (model != null && (!supportsEmotion || !supportsStyle))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: VeloraBanner(
                          type: 'info',
                          text: 'Model capability notice: ${model['name']} ${
                            !supportsEmotion && !supportsStyle
                                ? 'does not support emotion presets or delivery instructions. Those controls are locked. Load VoxCPM2 for full expressive control.'
                                : (!supportsStyle ? 'supports emotion presets but not free-form style prompts.' : 'supports style prompts but not discrete emotion presets.')
                          }',
                        ),
                      ),
                    SectionHeader(
                      'Emotion Presets',
                      subtitle: 'Select an expressive target to shape prosody, pitch contour and breath cadence.',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Model', style: veloraText(size: 12, color: VeloraColors.textMuted)),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 200,
                            child: () {
                              final readyModels = app.installedModels.where((m) => m['environment_ready'] == true).toList();
                              if (readyModels.isEmpty) {
                                return Text('No ready models', style: veloraText(size: 12, color: VeloraColors.warning));
                              }
                              final value = readyModels.any((m) => m['id']?.toString() == app.activeModelId)
                                  ? app.activeModelId
                                  : readyModels.first['id'].toString();
                              return VeloraSelect<String>(
                                value: value,
                                items: readyModels.map((m) => (value: m['id'].toString(), label: m['name'].toString())).toList(),
                                onChanged: (v) => app.selectModel(v),
                              );
                            }(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, gridConstraints) {
                        final columns = gridConstraints.maxWidth >= 1080 ? 6 : (gridConstraints.maxWidth >= 780 ? 4 : 3);
                        final width = (gridConstraints.maxWidth - (columns - 1) * 10) / columns;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: emotions.map((em) {
                            final id = em['id'].toString();
                            final active = _emotion == id && supportsEmotion;
                            return _EmotionTile(
                              width: width,
                              name: em['name']?.toString() ?? id,
                              description: (em['description'] ?? '').toString(),
                              active: active,
                              enabled: supportsEmotion,
                              onTap: supportsEmotion ? () => setState(() => _emotion = id) : null,
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    VeloraCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(
                            'Script',
                            trailing: Text('${_scriptController.text.length} chars', style: veloraText(size: 11.5, color: VeloraColors.textMuted, mono: true)),
                          ),
                          const SizedBox(height: 8),
                          VeloraTextarea(controller: _scriptController, minLines: 2, hint: 'Text used for both A and B takes…'),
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
                              const Expanded(child: Text('Delivery Instruction / Prompt', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
                              supportsStyle
                                  ? VeloraBadge.success('Supported by ${model?['name'] ?? 'model'}', iconSvg: 'check-circle', height: 20, fontSize: 10.5)
                                  : VeloraBadge.warning('Not supported by this model', iconSvg: 'alert-triangle', height: 20, fontSize: 10.5),
                            ],
                          ),
                          const SizedBox(height: 10),
                          VeloraTextarea(
                            controller: _instructionController,
                            enabled: supportsStyle,
                            minLines: 2,
                            hint: supportsStyle ? 'Describe pacing, breathiness and intent…' : 'Delivery instructions need a style-capable model (e.g. VoxCPM2).',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Expanded(child: Text('A / B Take Comparison', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                        if (_busy) ...[
                          SizedBox(width: 160, child: VeloraProgress(value: _progress > 0 ? _progress : null, height: 4)),
                          const SizedBox(width: 10),
                        ],
                        VeloraButton(
                          label: _busy ? 'Generating…' : 'Generate Comparison',
                          size: VeloraButtonSize.sm,
                          variant: VeloraButtonVariant.primary,
                          onPressed: _busy || app.backendState != 'online' || app.activeModelId.isEmpty ? null : _generateComparison,
                        ),
                      ],
                    ),
                    if (_busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(_busyMessage, style: veloraText(size: 12, color: VeloraColors.textMuted)),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildTakeCard(app, 'A', 'Take A · Neutral Baseline', _takeA, _peaksA, false)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildTakeCard(
                            app,
                            'B',
                            supportsEmotion
                                ? 'Take B · ${_emotion[0].toUpperCase()}${_emotion.substring(1)} (${_intensity.toStringAsFixed(0)}%)'
                                : 'Take B · Neutral (emotion locked on this model)',
                            _takeB,
                            _peaksB,
                            true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Container(
              width: inspectorWidth,
              decoration: const BoxDecoration(color: VeloraColors.panel, border: Border(left: BorderSide(color: VeloraColors.borderSubtle))),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Overline('Prosody Controls'),
                    const SizedBox(height: 12),
                    if (caps['supports_zero_shot_cloning'] == true) ...[
                      const FieldLabel('Voice Profile'),
                      const SizedBox(height: 6),
                      if (app.usableVoices.isEmpty)
                        Text('Import a voice in Voice Lab first.', style: veloraText(size: 11.5, color: VeloraColors.warning))
                      else
                        VeloraSelect<String>(
                          value: (_voiceId != null && app.usableVoices.any((v) => v['id']?.toString() == _voiceId))
                              ? _voiceId!
                              : app.usableVoices.first['id'].toString(),
                          items: app.usableVoices.map((v) => (value: v['id'].toString(), label: v['name'].toString())).toList(),
                          onChanged: (v) => setState(() => _voiceId = v),
                        ),
                      const SizedBox(height: 12),
                    ],
                    VeloraSlider(
                      label: 'Emotion Intensity',
                      value: _intensity,
                      min: 0,
                      max: 100,
                      valueLabel: '${_intensity.toStringAsFixed(0)}%',
                      enabled: supportsEmotion,
                      onChanged: (v) => setState(() => _intensity = v),
                    ),
                    const SizedBox(height: 6),
                    VeloraSlider(
                      label: 'Speaking Pace',
                      value: _pace,
                      min: 0.65,
                      max: 1.4,
                      valueLabel: '${_pace.toStringAsFixed(2)}×',
                      enabled: supportsPace,
                      onChanged: (v) => setState(() => _pace = v),
                    ),
                    const SizedBox(height: 6),
                    VeloraSlider(
                      label: 'Pause Between Segments',
                      value: _pauseMs,
                      min: 100,
                      max: 1200,
                      valueLabel: '${_pauseMs.toStringAsFixed(0)} ms',
                      enabled: true,
                      onChanged: (v) => setState(() => _pauseMs = v),
                    ),
                    const SizedBox(height: 6),
                    VeloraSlider(
                      label: 'Emphasis Weight',
                      value: 64,
                      min: 0,
                      max: 100,
                      valueLabel: 'Locked',
                      enabled: false,
                      onChanged: null,
                    ),
                    if (!supportsEmphasis)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('No installed model supports emphasis spans yet. [emphasis] cues are rejected by the engine.', style: veloraText(size: 11, color: VeloraColors.textMuted, height: 1.45)),
                      ),
                    const SizedBox(height: 14),
                    const VeloraDivider(),
                    const SizedBox(height: 14),
                    const Overline('Delivery Style'),
                    const SizedBox(height: 10),
                    VeloraSelect<String>(
                      value: _style,
                      items: _styleOptions.entries.map((e) => (value: e.key, label: e.value)).toList(),
                      enabled: supportsStyle,
                      onChanged: (v) => setState(() => _style = v),
                    ),
                    const SizedBox(height: 10),
                    VeloraButton(label: 'Save Preset…', expand: true, onPressed: app.backendState == 'online' ? () => _savePreset(app) : null),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTakeCard(AppState app, String take, String title, Map<String, dynamic>? asset, List<double> peaks, bool highlight) {
    final active = _activeTake == take && asset != null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: VeloraColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: active ? const Color(0x8038BDF8) : VeloraColors.borderSubtle),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13, weight: FontWeight.w600))),
              if (asset != null)
                VeloraBadge(formatTime(toDouble(asset['duration'])), height: 20, fontSize: 10.5, fg: active ? VeloraColors.cyanText : VeloraColors.textSecondary, bg: active ? VeloraColors.cyanSoft : VeloraColors.hover, border: active ? const Color(0x4738BDF8) : VeloraColors.borderSubtle, iconSvg: active ? 'check-circle' : null)
              else
                const VeloraBadge('Not generated', height: 20, fontSize: 10.5),
            ],
          ),
          const SizedBox(height: 10),
          if (asset != null)
            PlayerStrip(
              audioKey: 'asset:${asset['id']}',
              peaks: peaks,
              durationSeconds: toDouble(asset['duration']),
              compact: true,
              height: 34,
              onPlayToggle: () => app.audio.playAsset(asset['id'].toString()),
              onSeekFraction: (f) => app.audio.seek(Duration(milliseconds: (f * toDouble(asset['duration']) * 1000).round())),
            )
          else
            Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(10), border: Border.all(color: VeloraColors.borderSubtle)),
              child: Text('Run Generate Comparison to create this take.', style: veloraText(size: 12, color: VeloraColors.textMuted)),
            ),
          const SizedBox(height: 10),
          VeloraButton(
            label: 'Keep Take $take',
            expand: true,
            size: VeloraButtonSize.sm,
            variant: highlight ? VeloraButtonVariant.primary : VeloraButtonVariant.secondary,
            onPressed: asset == null ? null : () => _keepTake(app, take, asset),
          ),
        ],
      ),
    );
  }
}

class _EmotionTile extends StatefulWidget {
  const _EmotionTile({required this.width, required this.name, required this.description, required this.active, required this.enabled, this.onTap});
  final double width;
  final String name;
  final String description;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  State<_EmotionTile> createState() => _EmotionTileState();
}

class _EmotionTileState extends State<_EmotionTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Opacity(
          opacity: widget.enabled ? 1 : 0.5,
          child: AnimatedContainer(
            duration: VeloraMotion.control,
            curve: VeloraMotion.decelerate,
            width: widget.width,
            height: 72,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: widget.active ? const Color(0xFF1B1B33) : (_hover && widget.enabled ? VeloraColors.hover : VeloraColors.panel),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: widget.active ? const Color(0x997B6CF6) : (_hover && widget.enabled ? VeloraColors.borderStrong : VeloraColors.borderSubtle)),
              boxShadow: widget.active ? [BoxShadow(color: VeloraColors.accent.withValues(alpha: 0.22), blurRadius: 16)] : const [],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13, weight: FontWeight.w600))),
                    if (widget.active) const StatusDot(color: VeloraColors.accent, size: 6),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Text(
                    widget.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: veloraText(size: 11, color: VeloraColors.textMuted, height: 1.35),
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
