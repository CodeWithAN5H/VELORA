import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

class AudioWorkshopScreen extends StatefulWidget {
  const AudioWorkshopScreen({super.key});

  @override
  State<AudioWorkshopScreen> createState() => _AudioWorkshopScreenState();
}

class _AudioWorkshopScreenState extends State<AudioWorkshopScreen> {
  List<Map<String, dynamic>> _clips = [];
  final Set<String> _checked = {};
  String? _selectedId;
  Map<String, dynamic>? _details;
  bool _loading = false;
  bool _busy = false;
  String _busyMessage = '';

  // process options
  final _trimStart = TextEditingController();
  final _trimEnd = TextEditingController();
  bool _removeSilence = false;
  double _silenceThreshold = -44;
  double _minSilenceMs = 250;
  String _normalizeMode = 'none'; // none | lufs | peak
  double _targetLufs = -16;
  double _peakDb = -1;
  double _fadeInMs = 0;
  double _fadeOutMs = 0;
  String _outputFormat = 'wav';
  String _sampleRate = 'keep';
  String _channels = 'keep';

  // inspector options
  String _exportFormat = 'wav';
  String _exportRate = 'keep';
  final _exportFilename = TextEditingController();
  double _stitchGapMs = 120;
  String _stitchFormat = 'wav';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reloadClips());
  }

  @override
  void dispose() {
    _trimStart.dispose();
    _trimEnd.dispose();
    _exportFilename.dispose();
    super.dispose();
  }

  Future<void> _reloadClips({String? selectId}) async {
    final app = context.read<AppState>();
    if (app.backendState != 'online') return;
    setState(() => _loading = true);
    try {
      _clips = await app.api.workshopClips();
      final target = selectId ?? _selectedId;
      if (target != null && _clips.any((c) => c['id'] == target)) {
        await _loadDetails(target);
      } else if (_clips.isNotEmpty) {
        await _loadDetails(_clips.first['id'].toString());
      } else {
        _selectedId = null;
        _details = null;
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadDetails(String assetId) async {
    final app = context.read<AppState>();
    try {
      final details = await app.api.workshopDetails(assetId);
      if (!mounted) return;
      setState(() {
        _selectedId = assetId;
        _details = details;
        final asset = asMap(details['asset']);
        _exportFilename.text = '${(asset['filename'] ?? 'clip').toString().split('.').first}_processed';
      });
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _importClip() async {
    final app = context.read<AppState>();
    final file = await openFile(acceptedTypeGroups: const [XTypeGroup(label: 'Audio', extensions: ['wav', 'mp3', 'flac', 'ogg', 'm4a', 'aac', 'opus'])]);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _busy = true;
      _busyMessage = 'Importing clip…';
    });
    try {
      final details = await app.api.workshopImport(bytes: bytes, filename: file.name);
      final asset = asMap(details['asset']);
      await _reloadClips(selectId: asset['id'].toString());
      app.toast('Clip imported', description: '${file.name} · ${formatTime(toDouble(asMap(details['metrics'])['duration']))}', type: 'success');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _processOptions({bool includeTrim = true}) {
    double? start = includeTrim ? double.tryParse(_trimStart.text.trim()) : null;
    double? end = includeTrim ? double.tryParse(_trimEnd.text.trim()) : null;
    return {
      if (start != null) 'trim_start': start,
      if (end != null) 'trim_end': end,
      'remove_silence': _removeSilence,
      'silence_threshold_db': _silenceThreshold,
      'min_silence_ms': _minSilenceMs,
      if (_normalizeMode == 'lufs') 'target_lufs': _targetLufs,
      if (_normalizeMode == 'peak') 'normalize_peak_db': _peakDb,
      'fade_in_ms': _fadeInMs,
      'fade_out_ms': _fadeOutMs,
      'output_format': _outputFormat,
      if (_sampleRate != 'keep') 'sample_rate': int.parse(_sampleRate),
      if (_channels != 'keep') 'channels': int.parse(_channels),
      if (includeTrim && _exportFilename.text.trim().isNotEmpty) 'filename': _exportFilename.text.trim(),
    };
  }

  Future<void> _process() async {
    final app = context.read<AppState>();
    if (_selectedId == null || _busy) return;
    setState(() {
      _busy = true;
      _busyMessage = 'Processing clip…';
    });
    try {
      final details = await app.api.workshopProcess(_selectedId!, _processOptions());
      final asset = asMap(details['asset']);
      await _reloadClips(selectId: asset['id'].toString());
      final ops = asMap(asMap(asset['meta'])['operations']);
      final parts = <String>[
        if (ops['trim_start'] != null || ops['trim_end'] != null) 'trimmed',
        if (ops['remove_silence'] == true) '${ops['removed_gaps'] ?? 0} gaps removed',
        if (ops['target_lufs'] != null) '${ops['target_lufs']} LUFS',
        if (ops['normalize_peak_db'] != null) 'peak ${ops['normalize_peak_db']} dB',
        if (toDouble(ops['fade_in_ms']) > 0 || toDouble(ops['fade_out_ms']) > 0) 'faded',
      ];
      app.toast('Processed clip created', description: parts.isEmpty ? 'Format conversion only' : parts.join(' · '), type: 'success');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batch() async {
    final app = context.read<AppState>();
    if (_checked.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _busyMessage = 'Batch processing ${_checked.length} clips…';
    });
    try {
      final results = await app.api.workshopBatch(_checked.toList(), _processOptions(includeTrim: false));
      final ok = results.where((r) => r['ok'] == true).length;
      final failed = results.length - ok;
      await _reloadClips();
      app.toast('Batch finished', description: '$ok processed${failed > 0 ? ', $failed failed' : ''}', type: failed == 0 ? 'success' : 'warning');
      if (failed > 0 && mounted) {
        final first = results.firstWhere((r) => r['ok'] != true);
        app.notifyInfo('Batch process errors', '${first['asset_id']}: ${first['error']}');
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stitch() async {
    final app = context.read<AppState>();
    if (_checked.length < 2 || _busy) return;
    setState(() {
      _busy = true;
      _busyMessage = 'Stitching ${_checked.length} clips…';
    });
    try {
      final ordered = _clips.map((c) => c['id'].toString()).where(_checked.contains).toList();
      final details = await app.api.workshopStitch(ordered, gapMs: _stitchGapMs, outputFormat: _stitchFormat);
      final asset = asMap(details['asset']);
      await _reloadClips(selectId: asset['id'].toString());
      _checked.clear();
      app.toast('Clips stitched', description: '${formatTime(toDouble(asMap(details['metrics'])['duration']))} · gap ${_stitchGapMs.toStringAsFixed(0)} ms', type: 'success');
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportSelected() async {
    final app = context.read<AppState>();
    if (_selectedId == null || _busy) return;
    setState(() {
      _busy = true;
      _busyMessage = 'Exporting…';
    });
    try {
      double? lufs;
      if (_normalizeMode == 'lufs') lufs = _targetLufs;
      final asset = await app.api.exportAsset(
        _selectedId!,
        format: _exportFormat,
        sampleRate: _exportRate == 'keep' ? null : int.parse(_exportRate),
        normalizeLufs: lufs,
        filename: _exportFilename.text.trim().isNotEmpty ? '${_exportFilename.text.trim()}.$_exportFormat' : null,
      );
      final tempAssetId = asset['id'].toString();
      try {
        final suggested = asMap(asset['meta'])['filename']?.toString() ?? 'export.$_exportFormat';
        final location = await getSaveLocation(suggestedName: suggested, acceptedTypeGroups: [XTypeGroup(label: _exportFormat.toUpperCase(), extensions: [_exportFormat])]);
        if (location == null) return;
        final bytes = await app.api.assetBytes(tempAssetId);
        await XFile.fromData(Uint8List.fromList(bytes)).saveTo(location.path);
        app.toast('Clip exported', description: location.path, type: 'success');
      } finally {
        try {
          await app.api.deleteAsset(tempAssetId);
        } catch (_) {}
      }
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.backendState != 'online') {
      return const EmptyState(iconSvg: 'nav-audio-workshop', title: 'Backend offline', description: 'Reconnect to the local VELORA API to clean and process audio.');
    }
    final metrics = asMap(_details?['metrics']);
    final asset = asMap(_details?['asset']);
    final peaks = (_details?['waveform'] as List? ?? const []).map((e) => toDouble(e)).toList();
    final gaps = asMapList(metrics['silence_gaps']);
    final outFormat = _outputFormat;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 240,
          decoration: const BoxDecoration(color: VeloraColors.sidebar, border: Border(right: BorderSide(color: VeloraColors.borderSubtle))),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                child: Row(
                  children: [
                    const Expanded(child: Overline('Clip Library')),
                    VeloraIconButton(iconSvg: 'refresh', tooltip: 'Refresh', size: 26, iconSize: 13, onPressed: _busy ? null : () => _reloadClips()),
                    const SizedBox(width: 4),
                    VeloraButton(label: 'Import', size: VeloraButtonSize.sm, iconSvg: 'upload', onPressed: _busy ? null : _importClip),
                  ],
                ),
              ),
              Expanded(
                child: _clips.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text('No clips yet. Import WAV, MP3, FLAC or OGG audio to analyze, clean, trim and convert it.', style: veloraText(size: 12, color: VeloraColors.textMuted, height: 1.5)),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                        itemCount: _clips.length,
                        itemBuilder: (context, i) {
                          final clip = _clips[i];
                          final id = clip['id'].toString();
                          final selected = id == _selectedId;
                          final meta = asMap(clip['meta']);
                          final ops = asMap(meta['operations']);
                          final label = (clip['filename'] ?? id).toString();
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Container(
                              decoration: BoxDecoration(
                                color: selected ? VeloraColors.accentSoft : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: selected ? VeloraColors.borderAccent : Colors.transparent),
                              ),
                              child: Row(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(left: 6),
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: Checkbox(
                                        value: _checked.contains(id),
                                        onChanged: _busy
                                            ? null
                                            : (v) => setState(() {
                                                  if (v == true) {
                                                    _checked.add(id);
                                                  } else {
                                                    _checked.remove(id);
                                                  }
                                                }),
                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        visualDensity: VisualDensity.compact,
                                        activeColor: VeloraColors.accentSolid,
                                        side: const BorderSide(color: VeloraColors.borderAccessible),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: InkWell(
                                      onTap: () => _loadDetails(id),
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(6, 7, 8, 7),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ops.isNotEmpty ? '↳ $label' : label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: veloraText(size: 12.5, weight: selected ? FontWeight.w600 : FontWeight.w400, color: selected ? VeloraColors.accentText : VeloraColors.textPrimary),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${formatTime(toDouble(clip['duration']))} · ${clip['sample_rate'] ?? '--'} Hz · ${(clip['format'] ?? 'wav').toString().toUpperCase()}${ops.isNotEmpty ? ' · processed' : ''}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (_checked.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  child: Row(
                    children: [
                      Expanded(child: Text('${_checked.length} selected', style: veloraText(size: 11.5, color: VeloraColors.textSecondary))),
                      VeloraButton(label: 'Clear', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.ghost, onPressed: () => setState(_checked.clear)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _details == null
              ? EmptyState(
                  iconSvg: 'nav-audio-workshop',
                  title: _loading ? 'Loading clips…' : 'Audio Workshop is empty',
                  description: 'Import an audio clip to see its waveform, loudness, silence gaps and cleaning tools. Nothing leaves this computer.',
                  actionLabel: 'Import Audio',
                  actionIcon: 'upload',
                  onAction: _busy ? null : _importClip,
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              (asset['filename'] ?? 'Clip').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: veloraText(size: 14, weight: FontWeight.w600),
                            ),
                          ),
                          VeloraBadge((asset['format'] ?? 'wav').toString().toUpperCase(), height: 20, fontSize: 10.5),
                          const SizedBox(width: 6),
                          VeloraBadge('${formatTime(toDouble(metrics['duration']))}', height: 20, fontSize: 10.5),
                        ],
                      ),
                      const SizedBox(height: 10),
                      PlayerStrip(
                        audioKey: 'asset:${asset['id']}',
                        peaks: peaks,
                        durationSeconds: toDouble(metrics['duration']),
                        onPlayToggle: () => app.audio.playAsset(asset['id'].toString()),
                        onSeekFraction: (f) => app.audio.seek(Duration(milliseconds: (f * toDouble(metrics['duration']) * 1000).round())),
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth >= 760 ? 6 : 3;
                          final w = (c.maxWidth - (cols - 1) * 8) / cols;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              SizedBox(width: w, child: MetricTile(label: 'Duration', value: formatTime(toDouble(metrics['duration'])), mono: true)),
                              SizedBox(width: w, child: MetricTile(label: 'Loudness', value: '${toDouble(metrics['lufs']).toStringAsFixed(1)} LUFS', mono: true, color: VeloraColors.cyanText)),
                              SizedBox(width: w, child: MetricTile(label: 'Peak', value: '${toDouble(metrics['peak_db']).toStringAsFixed(1)} dB', mono: true)),
                              SizedBox(width: w, child: MetricTile(label: 'RMS', value: '${toDouble(metrics['rms_db']).toStringAsFixed(1)} dB', mono: true)),
                              SizedBox(width: w, child: MetricTile(label: 'Sample rate', value: '${metrics['sample_rate'] ?? '--'} Hz', mono: true)),
                              SizedBox(width: w, child: MetricTile(label: 'Clipping', value: '${toDouble(metrics['clipping_pct']).toStringAsFixed(2)}%', mono: true, color: toDouble(metrics['clipping_pct']) > 0.1 ? VeloraColors.warning : VeloraColors.textPrimary)),
                            ],
                          );
                        },
                      ),
                      if (gaps.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        VeloraBanner(type: 'info', text: '${gaps.length} silence gap${gaps.length == 1 ? '' : 's'} detected below ${_silenceThreshold.toStringAsFixed(0)} dB (first: ${gaps.first['start']} s → ${gaps.first['end']} s). Use “Remove Silence Gaps” to tighten the clip.'),
                      ],
                      const SizedBox(height: 16),
                      VeloraCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SectionHeader('Clean & Process', subtitle: 'All processing is non-destructive: VELORA creates a new clip and keeps the source.'),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_label('Trim start (s)'), VeloraInput(controller: _trimStart, hint: '0.00', mono: true)])),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_label('Trim end (s)'), VeloraInput(controller: _trimEnd, hint: '${toDouble(metrics['duration']).toStringAsFixed(2)}', mono: true)])),
                              ],
                            ),
                            const SizedBox(height: 6),
                            VeloraSwitchRow(
                              title: 'Remove Silence Gaps',
                              description: 'Delete silent regions longer than the threshold below',
                              value: _removeSilence,
                              onChanged: (v) => setState(() => _removeSilence = v),
                            ),
                            if (_removeSilence) ...[
                              VeloraSlider(label: 'Silence Threshold', value: _silenceThreshold, min: -60, max: -24, valueLabel: '${_silenceThreshold.toStringAsFixed(0)} dB', onChanged: (v) => setState(() => _silenceThreshold = v)),
                              VeloraSlider(label: 'Minimum Silence Length', value: _minSilenceMs, min: 100, max: 800, valueLabel: '${_minSilenceMs.toStringAsFixed(0)} ms', onChanged: (v) => setState(() => _minSilenceMs = v)),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('Normalize'),
                                      VeloraSelect<String>(
                                        value: _normalizeMode,
                                        items: const [
                                          (value: 'none', label: 'No loudness change'),
                                          (value: 'lufs', label: 'EBU R128 loudness (LUFS)'),
                                          (value: 'peak', label: 'Peak normalize (dBFS)'),
                                        ],
                                        onChanged: (v) => setState(() => _normalizeMode = v),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                if (_normalizeMode == 'lufs')
                                  SizedBox(
                                    width: 120,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _label('Target LUFS'),
                                        VeloraSelect<String>(
                                          value: _targetLufs.toStringAsFixed(0),
                                          items: const [(value: '-14', label: '-14 LUFS'), (value: '-16', label: '-16 LUFS'), (value: '-18', label: '-18 LUFS'), (value: '-23', label: '-23 LUFS')],
                                          onChanged: (v) => setState(() => _targetLufs = double.parse(v)),
                                        ),
                                      ],
                                    ),
                                  )
                                else if (_normalizeMode == 'peak')
                                  SizedBox(
                                    width: 120,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _label('Peak dBFS'),
                                        VeloraSelect<String>(
                                          value: _peakDb.toStringAsFixed(0),
                                          items: const [(value: '-1', label: '-1 dBFS'), (value: '-3', label: '-3 dBFS'), (value: '-6', label: '-6 dBFS')],
                                          onChanged: (v) => setState(() => _peakDb = double.parse(v)),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            VeloraSlider(label: 'Fade In', value: _fadeInMs, min: 0, max: 1000, valueLabel: '${_fadeInMs.toStringAsFixed(0)} ms', onChanged: (v) => setState(() => _fadeInMs = v)),
                            VeloraSlider(label: 'Fade Out', value: _fadeOutMs, min: 0, max: 2000, valueLabel: '${_fadeOutMs.toStringAsFixed(0)} ms', onChanged: (v) => setState(() => _fadeOutMs = v)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('Output format'),
                                      VeloraSelect<String>(
                                        value: outFormat,
                                        items: const [(value: 'wav', label: 'WAV'), (value: 'mp3', label: 'MP3 (via FFmpeg)'), (value: 'flac', label: 'FLAC (via FFmpeg)'), (value: 'ogg', label: 'OGG (via FFmpeg)')],
                                        onChanged: (v) => setState(() => _outputFormat = v),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('Sample rate'),
                                      VeloraSelect<String>(
                                        value: _sampleRate,
                                        items: const [(value: 'keep', label: 'Keep source'), (value: '48000', label: '48 000 Hz'), (value: '44100', label: '44 100 Hz'), (value: '24000', label: '24 000 Hz'), (value: '22050', label: '22 050 Hz')],
                                        onChanged: (v) => setState(() => _sampleRate = v),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _label('Channels'),
                                      VeloraSelect<String>(
                                        value: _channels,
                                        items: const [(value: 'keep', label: 'Keep source'), (value: '1', label: 'Mono'), (value: '2', label: 'Stereo')],
                                        onChanged: (v) => setState(() => _channels = v),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                VeloraButton(label: _busy ? _busyMessage : 'Process Clip', variant: VeloraButtonVariant.primary, onPressed: _busy ? null : _process),
                                const SizedBox(width: 8),
                                VeloraButton(label: 'Batch Process Selected${_checked.isEmpty ? '' : ' (${_checked.length})'}', onPressed: _busy || _checked.isEmpty ? null : _batch),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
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
                const Overline('Export & Stitch'),
                const SizedBox(height: 12),
                const FieldLabel('Export selected clip'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: VeloraSelect<String>(
                        value: _exportFormat,
                        items: const [(value: 'wav', label: 'WAV'), (value: 'mp3', label: 'MP3'), (value: 'flac', label: 'FLAC'), (value: 'ogg', label: 'OGG')],
                        onChanged: (v) => setState(() => _exportFormat = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: VeloraSelect<String>(
                        value: _exportRate,
                        items: const [(value: 'keep', label: 'Keep rate'), (value: '48000', label: '48 kHz'), (value: '44100', label: '44.1 kHz'), (value: '22050', label: '22.05 kHz')],
                        onChanged: (v) => setState(() => _exportRate = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                VeloraInput(controller: _exportFilename, hint: 'filename', mono: true),
                const SizedBox(height: 8),
                VeloraButton(label: 'Export Clip…', expand: true, iconSvg: 'download', onPressed: _busy || _selectedId == null ? null : _exportSelected),
                const SizedBox(height: 16),
                const VeloraDivider(),
                const SizedBox(height: 14),
                const Overline('Stitch Selected Clips'),
                const SizedBox(height: 8),
                Text(
                  _checked.length < 2 ? 'Tick at least two clips in the library to join them in library order.' : '${_checked.length} clips will be joined in library order.',
                  style: veloraText(size: 11.5, color: _checked.length < 2 ? VeloraColors.textMuted : VeloraColors.textSecondary, height: 1.45),
                ),
                const SizedBox(height: 6),
                VeloraSlider(label: 'Gap Between Clips', value: _stitchGapMs, min: 0, max: 1500, valueLabel: '${_stitchGapMs.toStringAsFixed(0)} ms', onChanged: (v) => setState(() => _stitchGapMs = v)),
                VeloraSelect<String>(
                  value: _stitchFormat,
                  items: const [(value: 'wav', label: 'WAV output'), (value: 'mp3', label: 'MP3 output')],
                  onChanged: (v) => setState(() => _stitchFormat = v),
                ),
                const SizedBox(height: 8),
                VeloraButton(label: 'Stitch Clips', expand: true, variant: VeloraButtonVariant.primary, onPressed: _busy || _checked.length < 2 ? null : _stitch),
                const SizedBox(height: 16),
                const VeloraDivider(),
                const SizedBox(height: 14),
                const Overline('Processing Notes'),
                const SizedBox(height: 8),
                Text(
                  'Trim, silence removal, fades and peak normalize run locally in Python. LUFS loudness and non-WAV formats use FFmpeg on PATH. The source clip is never changed.',
                  style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(text, style: veloraText(size: 12, weight: FontWeight.w500, color: VeloraColors.textSecondary)),
      );
}
