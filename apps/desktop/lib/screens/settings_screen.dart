import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

const _storageLabels = <String, String>{
  'database': 'Database',
  'models': 'Model weights',
  'voices': 'Voice library',
  'projects': 'Projects',
  'generated': 'Generated audio',
  'cache': 'Working cache',
  'logs': 'Logs',
  'backups': 'Backups',
  'media': 'Imported media',
};

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _tab = 0;
  List<Map<String, dynamic>> _backups = [];
  bool _loadingBackups = false;
  String? _updateMessage;
  bool _checkingUpdate = false;
  double? _draftWaveformBars;
  double? _draftIdleUnload;
  double? _draftMaxQueue;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBackups());
  }

  Future<void> _loadBackups() async {
    final app = context.read<AppState>();
    if (app.backendState != 'online') return;
    setState(() => _loadingBackups = true);
    try {
      _backups = await app.api.backups();
    } catch (_) {
      // Backups list is non-critical; errors are shown when an action is attempted.
    } finally {
      if (mounted) setState(() => _loadingBackups = false);
    }
  }

  Future<void> _savePrefs(String section, Map<String, dynamic> values, {String? toastText}) async {
    final app = context.read<AppState>();
    try {
      await app.updatePrefs({section: values});
      if (toastText != null) app.toast(toastText, type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _loadModel(String modelId) async {
    final app = context.read<AppState>();
    final device = (asMap(app.prefs['gpu'])['device'] ?? 'auto').toString();
    setState(() => _updateMessage = null);
    try {
      app.toast('Loading model…', description: '$modelId · device $device', type: 'info');
      final loaded = await app.api.loadModel(modelId, device: device);
      await app.refreshStatus();
      await app.refreshModels();
      app.selectModel(modelId);
      app.toast('Model loaded', description: '${loaded['name'] ?? modelId}${loaded['load_seconds'] != null ? ' · ${toDouble(loaded['load_seconds']).toStringAsFixed(2)} s' : ''}', type: 'success');
      app.notifyInfo('Model loaded', '${loaded['name'] ?? modelId} on ${loaded['device'] ?? device}');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _unloadModel() async {
    final app = context.read<AppState>();
    try {
      await app.api.unloadModel();
      await app.refreshStatus();
      app.toast('Model unloaded', description: 'Memory released.', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _downloadModel(String modelId) async {
    final app = context.read<AppState>();
    try {
      await app.api.downloadModel(modelId);
      await app.refreshModels();
      app.toast('Download started', description: 'The model manager downloads in the background.', type: 'info');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _cancelDownload(String modelId) async {
    final app = context.read<AppState>();
    try {
      await app.api.cancelDownload(modelId);
      await app.refreshModels();
      app.toast('Download cancelled', type: 'info');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _deleteModel(Map<String, dynamic> model) async {
    final app = context.read<AppState>();
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Delete model files',
      width: 420,
      content: Text('Delete the local weights for ${model['name']}? You can download them again later.', style: veloraText(size: 13, color: VeloraColors.textSecondary)),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Delete', variant: VeloraButtonVariant.danger, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.deleteModel(model['id'].toString());
      await app.refreshModels();
      await app.refreshStatus();
      app.toast('Model deleted', description: model['name'].toString(), type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _changeLocation(String category, String current) async {
    final app = context.read<AppState>();
    final controller = TextEditingController(text: current);
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Change ${_storageLabels[category] ?? category} Location',
      width: 520,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const FieldLabel('Folder path'),
          const SizedBox(height: 6),
          VeloraInput(controller: controller, mono: true, hint: current),
          const SizedBox(height: 8),
          Text('Must be a writable folder on this computer. Leave the field empty to reset to the default location inside the VELORA home folder. Existing files are not moved automatically.', style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
        ],
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Save Location', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.updateSettings(storage: {category: controller.text.trim()});
      await app.refreshPrefs();
      app.toast('Storage location updated', description: '${_storageLabels[category] ?? category}: ${controller.text.trim().isEmpty ? 'default' : controller.text.trim()}', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _createBackup() async {
    final app = context.read<AppState>();
    final labelController = TextEditingController(text: 'manual');
    bool includeGenerated = false;
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Create Backup',
      content: StatefulBuilder(
        builder: (context, setDialogState) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FieldLabel('Backup label'),
            const SizedBox(height: 6),
            VeloraInput(controller: labelController, hint: 'manual'),
            const SizedBox(height: 8),
            VeloraSwitchRow(
              title: 'Include generated audio and voice files',
              description: 'Database and settings are always included',
              value: includeGenerated,
              onChanged: (v) => setDialogState(() => includeGenerated = v),
            ),
          ],
        ),
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Create Backup', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      final created = await app.api.createBackup(label: labelController.text.trim().isEmpty ? 'manual' : labelController.text.trim(), includeGenerated: includeGenerated);
      await _loadBackups();
      app.toast('Backup created', description: '${created['filename']} · ${humanBytes(created['size_bytes'])}', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _restoreBackup(Map<String, dynamic> backup) async {
    final app = context.read<AppState>();
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Restore Backup',
      width: 440,
      content: Text('Restore ${backup['filename']}? The current database and settings are replaced. This cannot be undone.', style: veloraText(size: 13, color: VeloraColors.textSecondary, height: 1.5)),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Restore', variant: VeloraButtonVariant.danger, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.restoreBackup(backup['filename'].toString());
      await app.refreshPrefs();
      await app.refreshModels();
      await app.refreshVoices();
      await app.refreshHistory();
      await _loadBackups();
      app.toast('Backup restored', description: 'Restart the backend if the loaded model or jobs look stale.', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _checkUpdates() async {
    final app = context.read<AppState>();
    setState(() {
      _checkingUpdate = true;
      _updateMessage = 'Checking GitHub releases…';
    });
    final result = await app.api.checkLatestRelease();
    if (!mounted) return;
    final current = (app.health?['version'] ?? '').toString();
    setState(() {
      _checkingUpdate = false;
      _updateMessage = switch (result.status) {
        200 => result.version == current ? 'You are on the latest published release ($current).' : 'Latest published release: ${result.version}. Installed version: $current.',
        404 => 'No public release is published on GitHub yet. Installed version: $current.',
        _ => 'Could not reach GitHub to check for updates (network or rate limit). Installed version: $current.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.backendState != 'online') {
      return EmptyState(
        iconSvg: 'nav-settings',
        title: 'Backend offline',
        description: 'Settings need the local VELORA backend. Start it with “velora-api” or reconnect.',
        actionLabel: 'Reconnect',
        actionIcon: 'refresh',
        onAction: app.retryConnection,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settings', style: veloraText(size: 18, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('Preferences are stored in the local database. Nothing is sent to the cloud.', style: veloraText(size: 12, color: VeloraColors.textMuted)),
                  ],
                ),
              ),
              VeloraBadge('v${app.health?['version'] ?? '--'}', height: 22),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UnderlineTabs(
            labels: const ['General', 'Appearance', 'Models', 'Generation', 'Storage & Backup', 'Privacy', 'About'],
            selected: _tab,
            onChanged: (i) {
              setState(() => _tab = i);
              if (i == 4) _loadBackups();
            },
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: switch (_tab) {
                0 => _buildGeneral(app),
                1 => _buildAppearance(app),
                2 => _buildModels(app),
                3 => _buildGeneration(app),
                4 => _buildStorage(app),
                5 => _buildPrivacy(app),
                _ => _buildAbout(app),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _card({required String title, String? subtitle, required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: VeloraCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title, subtitle: subtitle),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _kv(String label, String value, {bool copy = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 170, child: Text(label, style: veloraText(size: 12.5, color: VeloraColors.textSecondary))),
          Expanded(child: SelectableText(value, style: veloraText(size: 12.5, mono: true, color: VeloraColors.textPrimary, height: 1.45))),
          if (copy) CopyButton(text: value, label: 'Copy'),
        ],
      ),
    );
  }

  Widget _buildGeneral(AppState app) {
    final launch = asMap(app.status?['settings']);
    final modelsStatus = asMap(app.status?['models']);
    final gpu = asMap(modelsStatus['gpu']);
    final cuda = asMap(modelsStatus['cuda']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'Local Engine',
          subtitle: 'The Flutter desktop shell talks to this FastAPI process on your computer.',
          children: [
            _kv('API base URL', '${app.api.baseUrl}/v1', copy: true),
            _kv('Version', '${app.health?['version'] ?? '--'}'),
            _kv('Home folder', '${app.status?['home'] ?? '--'}', copy: true),
            _kv('FFmpeg', app.status?['ffmpeg_available'] == true ? 'Available on PATH' : 'Not found on PATH'),
            _kv('GPU', gpu['available'] == true ? '${gpu['name'] ?? 'GPU'} (${gpu['vram_total_mb'] ?? gpu['memory_total_mb'] ?? '--'} MB)' : 'No NVIDIA GPU detected'),
            _kv(
              'CUDA runtime',
              cuda['cuda_available'] == true
                  ? 'Available (CUDA ${cuda['cuda_version'] ?? '?'} · torch ${cuda['torch_version'] ?? '?'})'
                  : (cuda['reason'] ?? (cuda['torch_installed'] == true ? 'Not available (CPU mode only)' : 'Not available (CPU mode only)')).toString(),
            ),
            _kv('Auth', app.status?['auth_required'] == true ? 'API key required' : 'Open on localhost (no key needed)'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                VeloraButton(label: 'Reconnect', size: VeloraButtonSize.sm, iconSvg: 'refresh', onPressed: app.retryConnection),
                CopyButton(text: '${app.api.baseUrl}/docs', label: 'Copy API docs URL'),
              ],
            ),
          ],
        ),
        _card(
          title: 'Launch Configuration',
          subtitle: 'Read from environment variables at startup. Change them and restart velora-api to apply.',
          children: [
            _kv('Host', '${launch['host'] ?? '--'}'),
            _kv('Port', '${launch['port'] ?? '--'}'),
            _kv('Auth mode', '${launch['auth_mode'] ?? '--'}'),
            const SizedBox(height: 6),
            Text(
              'VELORA_HOME sets the storage root. VELORA_HOST and VELORA_PORT set the bind address. VELORA_AUTH_MODE can be auto, required or off. The server binds to 127.0.0.1 by default and is not exposed to the network.',
              style: veloraText(size: 12, color: VeloraColors.textMuted, height: 1.5),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppearance(AppState app) {
    final appearance = asMap(app.prefs['appearance']);
    final bars = toDouble(appearance['waveform_bars'], 140);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'Interface',
          subtitle: 'Motion and layout preferences for the desktop shell.',
          children: [
            VeloraSwitchRow(
              title: 'Reduce motion',
              description: 'Shorten or disable non-essential transitions',
              value: appearance['reduced_motion'] == true,
              onChanged: (v) => _savePrefs('appearance', {'reduced_motion': v}),
            ),
            const VeloraDivider(),
            VeloraSwitchRow(
              title: 'Collapse sidebar',
              description: 'Show icons only to give more room to the studio',
              value: app.sidebarCollapsed,
              onChanged: (_) => app.toggleSidebar(),
            ),
            const VeloraDivider(),
            const SizedBox(height: 8),
            VeloraSlider(
              label: 'Waveform Detail',
              value: _draftWaveformBars ?? bars,
              min: 60,
              max: 240,
              divisions: 12,
              valueLabel: '${(_draftWaveformBars ?? bars).toStringAsFixed(0)} bars',
              onChanged: (v) => setState(() => _draftWaveformBars = v),
              onChangedEnd: (v) async {
                setState(() => _draftWaveformBars = null);
                await _savePrefs('appearance', {'waveform_bars': v.round()});
              },
            ),
            Text('Used when new waveforms are fetched for previews.', style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
          ],
        ),
      ],
    );
  }

  Widget _buildModels(AppState app) {
    final loadedId = app.loadedModelId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (app.models.isEmpty)
          VeloraCard(child: Text('No models reported by the backend.', style: veloraText(size: 12.5, color: VeloraColors.textMuted)))
        else
          ...app.models.map((m) {
            final id = m['id'].toString();
            final status = (m['status'] ?? 'not_installed').toString();
            final installed = m['installed'] == true;
            final envReady = m['environment_ready'] == true;
            final loaded = loadedId == id;
            final caps = asMap(m['capabilities']);
            final download = asMap(m['download']);
            final downloading = status == 'downloading';
            final progressPct = toDouble(download['percent'], toDouble(download['progress']) * 100).clamp(0.0, 100.0);
            final size = installed ? toDouble(m['installed_size_bytes']) : toDouble(m['size_bytes']);
            final languages = (caps['supported_languages'] as List? ?? m['languages'] as List? ?? const []);
            final badges = <Widget>[
              if (loaded) VeloraBadge.cyan('Loaded', iconSvg: 'check-circle', height: 20, fontSize: 10.5),
              if (status == 'installed') VeloraBadge.success('Installed', height: 20, fontSize: 10.5),
              if (status == 'not_installed') const VeloraBadge('Not downloaded', height: 20, fontSize: 10.5),
              if (status == 'downloading') VeloraBadge.info('Downloading ${progressPct.toStringAsFixed(0)}%', height: 20, fontSize: 10.5),
              if (status == 'error') VeloraBadge.error('Error', iconSvg: 'x-circle', height: 20, fontSize: 10.5),
              if (status == 'unavailable') VeloraBadge.warning('Unavailable here', iconSvg: 'alert-triangle', height: 20, fontSize: 10.5),
            ];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: VeloraCard(
                padding: const EdgeInsets.all(16),
                highlighted: loaded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(m['name']?.toString() ?? id, style: veloraText(size: 14, weight: FontWeight.w600)),
                                  ...badges,
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text('$id · ${m['license'] ?? '--'} · ${languages.isEmpty ? 'language-agnostic' : '${languages.length} language${languages.length == 1 ? '' : 's'}'} · ${status == 'not_installed' ? 'about ${humanBytes(size)}' : humanBytes(size)}', style: veloraText(size: 11.5, color: VeloraColors.textMuted, mono: true)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if ((m['description'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(m['description'].toString(), style: veloraText(size: 12.5, color: VeloraColors.textSecondary, height: 1.5)),
                    ],
                    if (!envReady && (m['environment_reason'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      VeloraBanner(type: 'warning', text: m['environment_reason'].toString()),
                    ],
                    if (downloading) ...[
                      const SizedBox(height: 10),
                      VeloraProgress(value: progressPct > 0 ? progressPct : null, height: 5),
                      const SizedBox(height: 4),
                      Text(
                        '${humanBytes(toDouble(download['downloaded_bytes']))} / ${humanBytes(toDouble(download['total_bytes']))}${download['speed_bps'] != null ? ' · ${humanBytes(toDouble(download['speed_bps']))}/s' : ''}',
                        style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true),
                      ),
                    ],
                    if (status == 'error' && m['last_error'] != null) ...[
                      const SizedBox(height: 8),
                      VeloraBanner(type: 'error', text: m['last_error'].toString()),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (caps['supports_zero_shot_cloning'] == true) const VeloraBadge('Voice cloning', height: 20, fontSize: 10.5),
                        if (caps['supports_emotion_control'] == true || caps['supports_style_instructions'] == true) const VeloraBadge('Expression control', height: 20, fontSize: 10.5),
                        if (caps['supports_voice_design'] == true) const VeloraBadge('Voice design', height: 20, fontSize: 10.5),
                        if (caps['supports_streaming'] == true) const VeloraBadge('Streaming', height: 20, fontSize: 10.5),
                        if (caps['supports_lora_finetuning'] == true || caps['supports_fine_tuning'] == true) const VeloraBadge('Fine-tuning', height: 20, fontSize: 10.5),
                        if (caps['supports_text_to_speech'] != true) VeloraBadge.warning('No text-to-speech', height: 20, fontSize: 10.5),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (loaded) VeloraButton(label: 'Unload', size: VeloraButtonSize.sm, onPressed: _unloadModel),
                        if (!loaded && installed && envReady) ...[
                          VeloraButton(label: 'Load Model', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, onPressed: () => _loadModel(id)),
                          if (app.activeModelId != id) VeloraButton(label: 'Use for Generation', size: VeloraButtonSize.sm, onPressed: () => app.selectModel(id)),
                        ],
                        if (!installed && !downloading && envReady && m['downloadable'] != false) VeloraButton(label: 'Download ${humanBytes(size)}', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, iconSvg: 'download', onPressed: () => _downloadModel(id)),
                        if (downloading) VeloraButton(label: 'Cancel Download', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.danger, onPressed: () => _cancelDownload(id)),
                        if (installed && !loaded) VeloraButton(label: 'Delete Files', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.danger, onPressed: () => _deleteModel(m)),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        Text(
          'One heavyweight model stays loaded at a time to protect memory. Piper runs on CPU. VoxCPM2 and Maya 2 Native need Python packages (torch) and model weights; their environment check is shown above.',
          style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.5),
        ),
      ],
    );
  }

  Widget _buildGeneration(AppState app) {
    final gen = asMap(app.prefs['generation']);
    final gpu = asMap(app.prefs['gpu']);
    final emotions = app.emotions.isNotEmpty ? app.emotions : const [{'id': 'neutral', 'name': 'Neutral'}];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'Default Output',
          subtitle: 'Initial values for new speech generations.',
          children: [
            VeloraSwitchRow(
              title: 'Auto-master output',
              description: 'Loudness normalize to −16 LUFS and resample to 48 kHz after synthesis',
              value: gen['auto_master'] != false,
              onChanged: (v) => _savePrefs('generation', {'auto_master': v}),
            ),
            const VeloraDivider(),
            VeloraSwitchRow(
              title: 'Trim silence',
              description: 'Remove leading and trailing silence from each take',
              value: gen['trim_silence'] != false,
              onChanged: (v) => _savePrefs('generation', {'trim_silence': v}),
            ),
            const VeloraDivider(),
            const SizedBox(height: 10),
            const FieldLabel('Default emotion preset'),
            const SizedBox(height: 6),
            VeloraSelect<String>(
              value: (gen['default_emotion'] ?? 'calm').toString(),
              items: emotions.map((e) => (value: e['id'].toString(), label: e['name'].toString())).toList(),
              onChanged: (v) => _savePrefs('generation', {'default_emotion': v}),
            ),
            const SizedBox(height: 8),
            VeloraSlider(
              label: 'Default speaking pace',
              value: toDouble(gen['default_pace'], 1.0),
              min: 0.65,
              max: 1.4,
              valueLabel: '${toDouble(gen['default_pace'], 1.0).toStringAsFixed(2)}×',
              onChanged: (v) => _savePrefs('generation', {'default_pace': double.parse(v.toStringAsFixed(2))}),
            ),
          ],
        ),
        _card(
          title: 'Compute & Queue',
          subtitle: 'Applies on the next restart for the queue limit.',
          children: [
            const FieldLabel('Preferred device'),
            const SizedBox(height: 6),
            VeloraSelect<String>(
              value: (gpu['device'] ?? 'auto').toString(),
              items: const [(value: 'auto', label: 'Auto (CUDA if available, else CPU)'), (value: 'cuda', label: 'CUDA GPU'), (value: 'cpu', label: 'CPU only')],
              onChanged: (v) => _savePrefs('gpu', {'device': v}),
            ),
            const SizedBox(height: 10),
            VeloraSlider(
              label: 'Unload model after idle',
              value: _draftIdleUnload ?? toDouble(gpu['unload_after_idle_seconds'], 0),
              min: 0,
              max: 900,
              divisions: 30,
              valueLabel: (_draftIdleUnload ?? toDouble(gpu['unload_after_idle_seconds'], 0)) == 0 ? 'Off' : '${(_draftIdleUnload ?? toDouble(gpu['unload_after_idle_seconds'])).toStringAsFixed(0)} s',
              onChanged: (v) => setState(() => _draftIdleUnload = v),
              onChangedEnd: (v) async {
                setState(() => _draftIdleUnload = null);
                await _savePrefs('gpu', {'unload_after_idle_seconds': v.round()});
              },
            ),
            VeloraSlider(
              label: 'Max queued jobs',
              value: _draftMaxQueue ?? toDouble(gpu['max_queue_size'], 4),
              min: 1,
              max: 16,
              divisions: 15,
              valueLabel: '${(_draftMaxQueue ?? toDouble(gpu['max_queue_size'], 4)).toStringAsFixed(0)} jobs',
              onChanged: (v) => setState(() => _draftMaxQueue = v),
              onChangedEnd: (v) async {
                setState(() => _draftMaxQueue = null);
                await _savePrefs('gpu', {'max_queue_size': v.round()});
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStorage(AppState app) {
    final locations = app.storageLocations.isNotEmpty ? app.storageLocations : asMap(app.status?['storage']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'Storage Locations',
          subtitle: 'Where models, voices, projects, generated audio and backups live on this computer.',
          children: [
            ...locations.entries.map((e) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(width: 130, child: Text(_storageLabels[e.key] ?? e.key, style: veloraText(size: 12.5, weight: FontWeight.w500, color: VeloraColors.textSecondary))),
                      Expanded(child: SelectableText(e.value.toString(), style: veloraText(size: 12, mono: true, color: VeloraColors.textSecondary))),
                      const SizedBox(width: 8),
                      VeloraButton(label: 'Change…', size: VeloraButtonSize.sm, onPressed: () => _changeLocation(e.key, e.value.toString())),
                    ],
                  ),
                )),
          ],
        ),
        _card(
          title: 'Backups',
          subtitle: 'Backups zip the SQLite database, your settings and (optionally) generated audio and voice files.',
          children: [
            Row(
              children: [
                VeloraButton(label: 'Create Backup', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.primary, iconSvg: 'download', onPressed: _createBackup),
                const SizedBox(width: 8),
                VeloraButton(label: 'Refresh', size: VeloraButtonSize.sm, iconSvg: 'refresh', onPressed: _loadingBackups ? null : _loadBackups),
              ],
            ),
            const SizedBox(height: 10),
            if (_backups.isEmpty)
              Text(_loadingBackups ? 'Loading backups…' : 'No backups yet.', style: veloraText(size: 12.5, color: VeloraColors.textMuted))
            else
              ..._backups.map((b) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
                    child: Row(
                      children: [
                        const VeloraIcon('folder', size: 15, color: VeloraColors.textSecondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b['filename']?.toString() ?? 'backup', maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12.5, weight: FontWeight.w500, mono: true)),
                              const SizedBox(height: 2),
                              Text('${formatDate(b['created_at']?.toString())} · ${humanBytes(b['size_bytes'])}', style: veloraText(size: 11, color: VeloraColors.textMuted)),
                            ],
                          ),
                        ),
                        VeloraButton(label: 'Restore', size: VeloraButtonSize.sm, onPressed: () => _restoreBackup(b)),
                      ],
                    ),
                  )),
          ],
        ),
      ],
    );
  }

  Widget _buildPrivacy(AppState app) {
    final privacy = asMap(app.prefs['privacy']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'Privacy',
          subtitle: 'VELORA is local-first: generation, cloning, dubbing and storage run on this computer.',
          children: [
            VeloraSwitchRow(
              title: 'Anonymous telemetry',
              description: 'VELORA has no telemetry endpoint. This flag is kept off and has no effect.',
              value: privacy['telemetry'] == true,
              enabled: false,
              onChanged: null,
            ),
            const VeloraDivider(),
            VeloraSwitchRow(
              title: 'Keep generation history',
              description: 'Store generated takes in the History list and on disk',
              value: privacy['keep_history'] != false,
              onChanged: (v) => _savePrefs('privacy', {'keep_history': v}),
            ),
            const VeloraDivider(),
            VeloraSwitchRow(
              title: 'Redact text in request logs',
              description: 'Hide prompt text from the Developer Hub request log',
              value: privacy['redact_text_in_logs'] != false,
              onChanged: (v) => _savePrefs('privacy', {'redact_text_in_logs': v}),
            ),
          ],
        ),
        VeloraBanner(
          type: 'info',
          text: 'Network access happens only when you choose: model downloads from Hugging Face, the optional update check, and the development servers for the local LLM or translation provider you configure yourself.',
        ),
      ],
    );
  }

  Widget _buildAbout(AppState app) {
    final updates = asMap(app.prefs['updates']);
    final dev = app.developer ?? const <String, dynamic>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          title: 'VELORA',
          subtitle: 'Local-first AI voice and dubbing studio.',
          children: [
            _kv('Version', '${app.health?['version'] ?? '--'}'),
            _kv('Engine', 'Python ${dev['python'] ?? '--'} · FastAPI · SQLite'),
            _kv('Desktop shell', 'Flutter (Windows)'),
            _kv('Repository', 'https://github.com/CodeWithAN5H/VELORA', copy: true),
            const SizedBox(height: 6),
            Text(
              'VELORA links to third-party model weights and tools under their own licenses (for example Piper voices, VoxCPM2, Maya 2 Native, faster-whisper, FFmpeg). See THIRD_PARTY_LICENSES.md and MODEL_LICENSES.md in the repository.',
              style: veloraText(size: 12, color: VeloraColors.textMuted, height: 1.5),
            ),
          ],
        ),
        _card(
          title: 'Updates',
          subtitle: 'Checks the public GitHub releases page when you press the button.',
          children: [
            VeloraSwitchRow(
              title: 'Check for updates when the app starts',
              description: 'Off by default. No background network calls.',
              value: updates['check_on_start'] == true,
              onChanged: (v) => _savePrefs('updates', {'check_on_start': v}),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                VeloraButton(label: _checkingUpdate ? 'Checking…' : 'Check for Updates', size: VeloraButtonSize.sm, iconSvg: 'refresh', onPressed: _checkingUpdate ? null : _checkUpdates),
              ],
            ),
            if (_updateMessage != null) ...[
              const SizedBox(height: 10),
              VeloraBanner(type: 'info', text: _updateMessage!),
            ],
          ],
        ),
      ],
    );
  }
}
