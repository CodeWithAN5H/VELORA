import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';

class DeveloperHubScreen extends StatefulWidget {
  const DeveloperHubScreen({super.key});

  @override
  State<DeveloperHubScreen> createState() => _DeveloperHubScreenState();
}

class _DeveloperHubScreenState extends State<DeveloperHubScreen> {
  int _tab = 0;
  List<Map<String, dynamic>> _keys = [];
  List<Map<String, dynamic>> _logs = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final app = context.read<AppState>();
    if (app.backendState != 'online') return;
    setState(() => _loading = true);
    try {
      final results = await Future.wait([app.api.apiKeys(), app.api.requestLogs(), app.api.developerInfo()]);
      _keys = asMapList(results[0]);
      _logs = asMapList(results[1]);
      app.developer = asMap(results[2]);
    } catch (e) {
      app.toastError(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createKey() async {
    final app = context.read<AppState>();
    final controller = TextEditingController(text: 'Desktop client');
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Create API Key',
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const FieldLabel('Key name'),
          const SizedBox(height: 6),
          VeloraInput(controller: controller, hint: 'e.g. ComfyUI pipeline'),
          const SizedBox(height: 8),
          Text('The full secret is shown once after creation. VELORA stores only a salted hash.', style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.45)),
        ],
      ),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Create Key', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop(controller.text.trim().isNotEmpty)),
      ],
    );
    if (ok != true) return;
    try {
      final created = await app.api.createApiKey(controller.text.trim());
      final secret = (created['secret'] ?? created['key'] ?? '').toString();
      // Keep the desktop client authenticated in auto mode when the first key is created.
      if (secret.isNotEmpty && (app.api.apiKey == null || app.api.apiKey!.isEmpty)) {
        app.api.apiKey = secret;
      }
      await _refresh();
      app.notifyInfo('API key created', '${created['name']} · ${created['prefix']}…');
      if (!mounted) return;
      await showVeloraDialog<void>(
        context: context,
        title: 'Copy Your API Key Now',
        width: 520,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const VeloraBanner(type: 'warning', text: 'This secret is shown only once. It has been attached to this desktop session so you are not locked out.'),
            const SizedBox(height: 12),
            const FieldLabel('Secret key'),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderAccessible)),
              child: SelectableText(secret, style: veloraText(size: 12.5, mono: true, color: VeloraColors.cyanText)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                CopyButton(text: secret, label: 'Copy key'),
                const SizedBox(width: 8),
                Text('Send it as the X-API-Key header.', style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
              ],
            ),
          ],
        ),
        actions: [VeloraButton(label: 'I stored it', variant: VeloraButtonVariant.primary, onPressed: () => Navigator.of(context).pop())],
      );
    } catch (e) {
      app.toastError(e);
    } finally {
      controller.dispose();
    }
  }

  Future<void> _revoke(Map<String, dynamic> key) async {
    final app = context.read<AppState>();
    try {
      await app.api.revokeApiKey(key['id'].toString());
      await _refresh();
      app.toast('Key revoked', description: '${key['name']} can no longer call the API.', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  Future<void> _clearLogs() async {
    final app = context.read<AppState>();
    final ok = await showVeloraDialog<bool>(
      context: context,
      title: 'Clear Request Logs',
      width: 420,
      content: Text('Remove all logged API requests? This cannot be undone.', style: veloraText(size: 13, color: VeloraColors.textSecondary)),
      actions: [
        VeloraButton(label: 'Cancel', onPressed: () => Navigator.of(context).pop(false)),
        VeloraButton(label: 'Clear Logs', variant: VeloraButtonVariant.danger, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (ok != true) return;
    try {
      await app.api.clearLogs();
      await _refresh();
      app.toast('Request logs cleared', type: 'success');
    } catch (e) {
      app.toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.backendState != 'online') {
      return const EmptyState(iconSvg: 'nav-developer-hub', title: 'Backend offline', description: 'Reconnect to the local VELORA API to manage keys, logs and integrations.');
    }
    final dev = app.developer ?? const <String, dynamic>{};
    final server = asMap(dev['server']);
    final stats = asMap(dev['stats']);
    final sdk = asMap(dev['sdk']);
    final cli = asMap(dev['cli']);
    final mcp = asMap(dev['mcp']);
    final base = (server['base_url'] ?? app.api.baseUrl).toString();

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
                    Text('Developer Hub', style: veloraText(size: 18, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      'Local REST API · v${dev['version'] ?? (app.health?['version'] ?? '--')} · Python ${dev['python'] ?? '--'} · ${server['auth_required'] == true ? 'API key required' : 'Open on localhost'}',
                      style: veloraText(size: 12, color: VeloraColors.textMuted),
                    ),
                  ],
                ),
              ),
              CopyButton(text: base, label: 'Copy API URL'),
              const SizedBox(width: 6),
              VeloraButton(label: 'Refresh', size: VeloraButtonSize.sm, iconSvg: 'refresh', onPressed: _loading ? null : _refresh),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: UnderlineTabs(
            labels: const ['API Keys', 'Request Logs', 'SDK · CLI · MCP', 'Server & Stats'],
            selected: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: switch (_tab) {
              0 => _buildKeys(app),
              1 => _buildLogs(app),
              2 => _buildIntegrations(base, sdk, cli, mcp),
              _ => _buildServer(base, server, stats),
            },
          ),
        ),
      ],
    );
  }

  Widget _buildKeys(AppState app) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Keys authenticate SDK, CLI, MCP and third-party clients. Local desktop calls work without a key until you create one (auth mode “auto”).',
                style: veloraText(size: 12.5, color: VeloraColors.textSecondary, height: 1.5),
              ),
            ),
            const SizedBox(width: 12),
            VeloraButton(label: 'Create API Key', variant: VeloraButtonVariant.primary, size: VeloraButtonSize.sm, iconSvg: 'key', onPressed: _createKey),
          ],
        ),
        const SizedBox(height: 12),
        if (_keys.isEmpty)
          VeloraCard(child: Text('No API keys yet. Requests from this computer are accepted while no active key exists.', style: veloraText(size: 12.5, color: VeloraColors.textMuted)))
        else
          ..._keys.map((k) {
            final active = k['active'] == true;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: VeloraCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
                      child: VeloraIcon('key', size: 15, color: active ? VeloraColors.accentText : VeloraColors.textMuted),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(child: Text(k['name']?.toString() ?? 'Key', maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13, weight: FontWeight.w600))),
                              const SizedBox(width: 8),
                              VeloraBadge(active ? 'Active' : 'Revoked', fg: active ? VeloraColors.success : VeloraColors.textMuted, bg: active ? VeloraColors.successSoft : VeloraColors.hover, border: active ? const Color(0x4734D399) : VeloraColors.borderSubtle, height: 19, fontSize: 10),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${k['prefix'] ?? 'vlr_'}…  ·  created ${formatDate(k['created_at']?.toString())}${k['last_used_at'] != null ? '  ·  last used ${formatDate(k['last_used_at']?.toString())}' : '  ·  never used'}',
                            style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true),
                          ),
                        ],
                      ),
                    ),
                    if (active) VeloraButton(label: 'Revoke', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.danger, onPressed: () => _revoke(k)),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildLogs(AppState app) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('The most recent API requests (newest first). Text prompts are redacted when “Redact text in logs” is on.', style: veloraText(size: 12.5, color: VeloraColors.textSecondary))),
            VeloraButton(label: 'Clear Logs', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.danger, onPressed: _logs.isEmpty ? null : _clearLogs),
          ],
        ),
        const SizedBox(height: 12),
        if (_logs.isEmpty)
          VeloraCard(child: Text('No requests logged yet.', style: veloraText(size: 12.5, color: VeloraColors.textMuted)))
        else
          VeloraCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VeloraColors.borderSubtle))),
                  child: Row(
                    children: [
                      SizedBox(width: 128, child: Overline('Time', size: 9.5)),
                      SizedBox(width: 56, child: Overline('Method', size: 9.5)),
                      Expanded(child: Overline('Path', size: 9.5)),
                      SizedBox(width: 46, child: Overline('Status', size: 9.5)),
                      SizedBox(width: 62, child: Align(alignment: Alignment.centerRight, child: Overline('Time ms', size: 9.5))),
                    ],
                  ),
                ),
                ..._logs.take(80).map((log) {
                  final status = (log['status_code'] ?? 0) as int;
                  final ok = status >= 200 && status < 400;
                  final method = (log['method'] ?? '').toString();
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0x0DFFFFFF)))),
                    child: Row(
                      children: [
                        SizedBox(width: 128, child: Text(formatDate(log['created_at']?.toString()), style: veloraText(size: 11, color: VeloraColors.textMuted, mono: true))),
                        SizedBox(
                          width: 56,
                          child: Text(
                            method,
                            style: veloraText(size: 11, mono: true, weight: FontWeight.w600, color: switch (method) { 'GET' => VeloraColors.cyanText, 'POST' => VeloraColors.success, 'PUT' || 'PATCH' => VeloraColors.warning, 'DELETE' => VeloraColors.error, _ => VeloraColors.textSecondary }),
                          ),
                        ),
                        Expanded(child: Text((log['path'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11.5, mono: true, color: VeloraColors.textSecondary))),
                        SizedBox(width: 46, child: Text('$status', style: veloraText(size: 11.5, mono: true, color: ok ? VeloraColors.success : VeloraColors.error))),
                        SizedBox(width: 62, child: Text(toDouble(log['duration_ms']).toStringAsFixed(1), textAlign: TextAlign.right, style: veloraText(size: 11.5, mono: true, color: VeloraColors.textMuted))),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildIntegrations(String base, Map<String, dynamic> sdk, Map<String, dynamic> cli, Map<String, dynamic> mcp) {
    final mcpConfig = const JsonEncoder.withIndent('  ').convert(asMap(mcp['config']).isEmpty ? {'mcpServers': <String, dynamic>{}} : mcp['config']);
    final curlSnippet = '''curl -X POST "$base/v1/audio/speech" \\
  -H "Content-Type: application/json" \\
  -H "X-API-Key: vlr_..." \\
  -d '{"model": "piper-en-us-lessac-medium", "input": "Hello from VELORA.", "voice": "en_US-lessac-medium", "response_format": "wav"}' \\
  --output hello.wav

# Async job variant
curl -X POST "$base/v1/jobs" -H "Content-Type: application/json" \\
  -d '{"kind": "speech", "params": {"text": "Hello from VELORA.", "language": "en"}}'
''';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _integrationCard(
          iconSvg: 'copy',
          title: 'Python SDK',
          subtitle: 'Typed client for speech, voices, dubbing, workshop and jobs.',
          snippet: '${sdk['install'] ?? 'pip install -e sdk/python'}\n\n${sdk['snippet'] ?? ''}',
        ),
        const SizedBox(height: 12),
        _integrationCard(
          iconSvg: 'nav-developer-hub',
          title: 'Command Line (velora)',
          subtitle: 'Terminal control for status, models, voices, generation and jobs.',
          snippet: '${cli['install'] ?? 'pip install -e .'}\n\n${cli['snippet'] ?? ''}',
        ),
        const SizedBox(height: 12),
        _integrationCard(
          iconSvg: 'nav-generate',
          title: 'MCP Server (velora-mcp)',
          subtitle: 'Model Context Protocol server over stdio. Add this block to your MCP client configuration:',
          snippet: mcpConfig,
        ),
        const SizedBox(height: 12),
        _integrationCard(
          iconSvg: 'nav-dubbing-studio',
          title: 'OpenAI-Compatible REST',
          subtitle: 'POST /v1/audio/speech works with OpenAI-style clients. Full reference lives at /docs (Swagger UI) and /openapi.json.',
          snippet: curlSnippet,
        ),
      ],
    );
  }

  Widget _integrationCard({required String iconSvg, required String title, required String subtitle, required String snippet}) {
    return VeloraCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
                child: VeloraIcon(iconSvg, size: 14, color: VeloraColors.accentText),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: veloraText(size: 13.5, weight: FontWeight.w600)),
                    const SizedBox(height: 1),
                    Text(subtitle, style: veloraText(size: 11.5, color: VeloraColors.textMuted, height: 1.4)),
                  ],
                ),
              ),
              CopyButton(text: snippet, label: 'Copy'),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
            child: SelectableText(snippet, style: veloraText(size: 11.5, mono: true, color: VeloraColors.textSecondary, height: 1.55)),
          ),
        ],
      ),
    );
  }

  Widget _buildServer(String base, Map<String, dynamic> server, Map<String, dynamic> stats) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 860 ? 4 : 2;
            final w = (c.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(width: w, child: MetricTile(label: 'Requests logged', value: '${stats['requests_logged'] ?? 0}', mono: true)),
                SizedBox(width: w, child: MetricTile(label: 'Active API keys', value: '${stats['active_keys'] ?? 0}', mono: true)),
                SizedBox(width: w, child: MetricTile(label: 'Jobs completed', value: '${stats['jobs_completed'] ?? 0}', mono: true)),
                SizedBox(width: w, child: MetricTile(label: 'Active jobs', value: '${stats['active_jobs'] ?? 0}', mono: true)),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        VeloraCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('Local Server Endpoints', subtitle: 'VELORA listens on the loopback interface only.'),
              const SizedBox(height: 10),
              _endpointRow('API base', '$base/v1'),
              _endpointRow('Swagger UI', (server['docs_url'] ?? '$base/docs').toString()),
              _endpointRow('OpenAPI schema', (server['openapi_url'] ?? '$base/openapi.json').toString()),
              _endpointRow('WebSocket events', (server['websocket_url'] ?? '$base/v1/ws').toString()),
              _endpointRow('Auth mode', '${server['auth_mode'] ?? 'auto'}${server['auth_required'] == true ? ' (key required now)' : ' (no key required now)'}'),
              _endpointRow('Home directory', ((context.read<AppState>().status?['home'] ?? '').toString().isEmpty ? '--' : '${context.read<AppState>().status?['home']}')),
            ],
          ),
        ),
      ],
    );
  }

  Widget _endpointRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 150, child: Text(label, style: veloraText(size: 12, color: VeloraColors.textMuted))),
          Expanded(child: SelectableText(value, style: veloraText(size: 12, mono: true, color: VeloraColors.textSecondary))),
          CopyButton(text: value, label: 'Copy'),
        ],
      ),
    );
  }
}
