import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';
import '../widgets/velora_widgets.dart';
import 'audio_workshop_screen.dart';
import 'developer_hub_screen.dart';
import 'dialogue_studio_screen.dart';
import 'dubbing_studio_screen.dart';
import 'expression_lab_screen.dart';
import 'generate_screen.dart';
import 'settings_screen.dart';
import 'voice_lab_screen.dart';

class _NavEntry {
  const _NavEntry(this.index, this.label, this.icon, this.crumb);
  final int index;
  final String label;
  final String icon;
  final String crumb;
}

const _navCreate = [
  _NavEntry(0, 'Generate', 'nav-generate', 'Create / Speech Workspace'),
  _NavEntry(1, 'Voice Lab', 'nav-voice-lab', 'Create / Voice Library & Cloning'),
  _NavEntry(2, 'Expression Lab', 'nav-expression-lab', 'Create / Prosody & Emotion'),
];
const _navProduction = [
  _NavEntry(3, 'Dialogue Studio', 'nav-dialogue-studio', 'Production / Dialogue Projects'),
  _NavEntry(4, 'Dubbing Studio', 'nav-dubbing-studio', 'Production / Video Dubbing'),
  _NavEntry(5, 'Audio Workshop', 'nav-audio-workshop', 'Production / Mastering & Processing'),
];
const _navSystem = [
  _NavEntry(6, 'Developer Hub', 'nav-developer-hub', 'System / Local API & MCP Bridge'),
  _NavEntry(7, 'Settings', 'nav-settings', 'System / Preferences'),
];
const _allEntries = [..._navCreate, ..._navProduction, ..._navSystem];

class StudioShell extends StatefulWidget {
  const StudioShell({super.key});

  @override
  State<StudioShell> createState() => _StudioShellState();
}

class _StudioShellState extends State<StudioShell> with SingleTickerProviderStateMixin {
  late final AnimationController _screenController = AnimationController(vsync: this, duration: VeloraMotion.screen, value: 1);
  late final Animation<double> _fade = CurvedAnimation(parent: _screenController, curve: VeloraMotion.decelerate);
  late final Animation<Offset> _slide = Tween<Offset>(begin: const Offset(0, 0.012), end: Offset.zero).animate(CurvedAnimation(parent: _screenController, curve: VeloraMotion.decelerate));
  late final List<Widget> _screens = const [
    GenerateScreen(),
    VoiceLabScreen(),
    ExpressionLabScreen(),
    DialogueStudioScreen(),
    DubbingStudioScreen(),
    AudioWorkshopScreen(),
    DeveloperHubScreen(),
    SettingsScreen(),
  ];

  @override
  void dispose() {
    _screenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final entry = _allEntries.firstWhere((e) => e.index == app.screenIndex, orElse: () => _allEntries.first);
    final reduced = MediaQuery.disableAnimationsOf(context) || app.reducedMotion;
    if (app.screenIndex != _lastIndex) {
      _lastIndex = app.screenIndex;
      if (reduced) {
        _screenController.value = 1;
      } else {
        _screenController.forward(from: 0);
      }
    }
    return Scaffold(
      backgroundColor: VeloraColors.canvas,
      body: Stack(
        children: [
          Row(
            children: [
              _Sidebar(collapsed: app.sidebarCollapsed),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(entry: entry),
                    if (app.safeMode || app.backendState == 'offline')
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                        child: VeloraBanner(
                          type: 'warning',
                          text: app.safeMode
                              ? 'Safe Mode: the local backend is off. Browsing the interface only. Choose Retry to connect.'
                              : 'The local backend is offline. Your work is safe on disk. Start the backend and retry.',
                          action: VeloraButton(
                            label: app.safeMode ? 'Exit Safe Mode' : 'Retry',
                            size: VeloraButtonSize.sm,
                            variant: VeloraButtonVariant.secondary,
                            onPressed: () async {
                              if (app.safeMode) {
                                // Re-run startup through Retry: safeMode resets inside initialize.
                                app.safeMode = false;
                                app.toast('Reconnecting to the local backend…');
                                await app.retryConnection();
                              } else {
                                await app.retryConnection();
                              }
                            },
                          ),
                        ),
                      ),
                    Expanded(
                      child: FadeTransition(
                        opacity: reduced ? const AlwaysStoppedAnimation(1) : _fade,
                        child: SlideTransition(
                          position: reduced ? const AlwaysStoppedAnimation(Offset.zero) : _slide,
                          child: IndexedStack(index: app.screenIndex, children: _screens),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const ToastHost(),
        ],
      ),
    );
  }

  int _lastIndex = 0;
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.collapsed});
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final width = collapsed ? VeloraLayout.sidebarCollapsedWidth : VeloraLayout.sidebarWidth;
    return AnimatedContainer(
      duration: VeloraMotion.drawer,
      curve: VeloraMotion.decelerate,
      width: width,
      decoration: const BoxDecoration(
        color: VeloraColors.sidebar,
        border: Border(right: BorderSide(color: VeloraColors.borderSubtle)),
      ),
      child: Column(
        children: [
          Container(
            height: VeloraLayout.headerHeight,
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 14),
            alignment: collapsed ? Alignment.center : Alignment.centerLeft,
            child: Row(
              mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => app.navigate(0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const VeloraLogo(size: 24),
                        if (!collapsed) ...[
                          const SizedBox(width: 9),
                          Text('VELORA', style: veloraText(size: 15, weight: FontWeight.w700, letterSpacing: 3.2)),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!collapsed)
                  VeloraIconButton(iconSvg: 'sidebar-collapse', tooltip: 'Collapse sidebar', onPressed: app.toggleSidebar, size: 26, iconSize: 13)
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
          if (collapsed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: VeloraIconButton(iconSvg: 'sidebar-collapse', tooltip: 'Expand sidebar', onPressed: app.toggleSidebar, size: 26, iconSize: 13),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: collapsed ? 8 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _group(context, 'Create', _navCreate, collapsed),
                  _group(context, 'Production', _navProduction, collapsed),
                  _group(context, 'System', _navSystem, collapsed),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: _EngineCard(collapsed: collapsed),
          ),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, String label, List<_NavEntry> entries, bool collapsed) {
    final app = context.watch<AppState>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!collapsed)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 7),
            child: Overline(label),
          )
        else
          const SizedBox(height: 10),
        ...entries.map((e) {
          final active = app.screenIndex == e.index;
          return Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: _NavButton(entry: e, active: active, collapsed: collapsed, onTap: () => app.navigate(e.index)),
          );
        }),
      ],
    );
  }
}

class _NavButton extends StatefulWidget {
  const _NavButton({required this.entry, required this.active, required this.collapsed, required this.onTap});
  final _NavEntry entry;
  final bool active;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.active ? VeloraColors.accentText : (_hover ? VeloraColors.textPrimary : VeloraColors.textSecondary);
    final row = Row(
      mainAxisAlignment: widget.collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        _AnimatedNavIcon(icon: widget.entry.icon, active: widget.active, color: fg, index: widget.entry.index),
        if (!widget.collapsed) ...[
          const SizedBox(width: 11),
          Expanded(child: Text(widget.entry.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13, weight: widget.active ? FontWeight.w600 : FontWeight.w500, color: fg))),
        ],
      ],
    );
    return Tooltip(
      message: widget.collapsed ? widget.entry.label : '',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: VeloraMotion.control,
            curve: VeloraMotion.decelerate,
            height: 36,
            padding: EdgeInsets.symmetric(horizontal: widget.collapsed ? 0 : 10),
            decoration: BoxDecoration(
              color: widget.active ? VeloraColors.accentSoft : (_hover ? VeloraColors.hover : Colors.transparent),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: widget.active ? VeloraColors.borderAccent : Colors.transparent),
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// Subtle purposeful icon motion: the Generate waveform pulses while active; others only on hover.
class _AnimatedNavIcon extends StatefulWidget {
  const _AnimatedNavIcon({required this.icon, required this.active, required this.color, required this.index});
  final String icon;
  final bool active;
  final Color color;
  final int index;

  @override
  State<_AnimatedNavIcon> createState() => _AnimatedNavIconState();
}

class _AnimatedNavIconState extends State<_AnimatedNavIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    if (widget.active && widget.index == 0) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _AnimatedNavIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldAnimate = widget.active && widget.index == 0;
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = VeloraIcon(widget.icon, size: 16, color: widget.color);
    if (widget.index != 0) return icon;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Transform.scale(scaleY: 1 + 0.12 * (1 - _controller.value), child: child),
      child: icon,
    );
  }
}

class _EngineCard extends StatelessWidget {
  const _EngineCard({required this.collapsed});
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final loaded = app.loadedModel;
    final gpu = app.gpuInfo;
    final dotColor = loaded != null ? VeloraColors.success : (app.backendState == 'online' ? VeloraColors.warning : VeloraColors.textMuted);
    final name = loaded != null ? loaded['name']?.toString() ?? '' : (app.backendState == 'online' ? 'No model loaded' : 'Backend offline');
    final meta = gpu != null
        ? 'CUDA · ${(toDouble(gpu['vram_used_gb'])).toStringAsFixed(1)} / ${(toDouble(gpu['vram_total_gb'])).toStringAsFixed(0)} GB'
        : (loaded != null ? '${(loaded['device'] ?? 'cpu').toString().toUpperCase()} · CPU' : 'Open Settings');
    return Tooltip(
      message: collapsed ? name : '',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => app.navigate(7),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 11, vertical: 9),
            alignment: collapsed ? Alignment.center : Alignment.centerLeft,
            decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(10), border: Border.all(color: VeloraColors.borderSubtle)),
            child: collapsed
                ? StatusDot(color: dotColor)
                : Row(
                    children: [
                      StatusDot(color: dotColor),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12, weight: FontWeight.w600)),
                            const SizedBox(height: 1),
                            Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true)),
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

class _TopBar extends StatelessWidget {
  const _TopBar({required this.entry});
  final _NavEntry entry;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final loaded = app.loadedModel;
    final gpu = app.gpuInfo;
    return Container(
      height: VeloraLayout.headerHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: VeloraColors.sidebar,
        border: Border(bottom: BorderSide(color: VeloraColors.borderSubtle)),
      ),
      child: Row(
        children: [
          if (app.sidebarCollapsed) ...[
            VeloraIconButton(iconSvg: 'sidebar-collapse', tooltip: 'Expand sidebar', onPressed: app.toggleSidebar, size: 28),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Row(
              children: [
                Text(entry.label, style: veloraText(size: 18, weight: FontWeight.w600, letterSpacing: -0.2, height: 1.2)),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(entry.crumb, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 12, color: VeloraColors.textMuted)),
                ),
              ],
            ),
          ),
          if (app.backendState == 'online') ...[
            _TelemetryPill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StatusDot(color: loaded != null ? VeloraColors.success : VeloraColors.warning),
                  const SizedBox(width: 6),
                  RichText(
                    text: TextSpan(
                      style: veloraText(size: 11.5, color: VeloraColors.textSecondary),
                      children: [
                        TextSpan(text: loaded != null ? 'Ready' : 'Idle', style: veloraText(size: 11.5, weight: FontWeight.w600)),
                        TextSpan(text: ' · ${loaded != null ? (loaded['name'] ?? '').toString().split(' (').first : 'no model'}'),
                      ],
                    ),
                  ),
                ],
              ),
              tooltip: 'Loaded local synthesis model',
            ),
            const SizedBox(width: 8),
            _TelemetryPill(
              tooltip: 'GPU VRAM utilization',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const VeloraIcon('nav-developer-hub', size: 12, color: VeloraColors.textMuted),
                  const SizedBox(width: 6),
                  Text(
                    gpu != null ? '${toDouble(gpu['vram_used_gb']).toStringAsFixed(1)} / ${toDouble(gpu['vram_total_gb']).toStringAsFixed(0)} GB' : 'CPU mode',
                    style: veloraText(size: 11.5, color: VeloraColors.textSecondary, mono: true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
          _NotificationsButton(),
          const SizedBox(width: 4),
          VeloraIconButton(iconSvg: 'nav-settings', tooltip: 'Settings', onPressed: () => app.navigate(7), size: 30),
        ],
      ),
    );
  }
}

class _TelemetryPill extends StatelessWidget {
  const _TelemetryPill({required this.child, this.tooltip});
  final Widget child;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(99), border: Border.all(color: VeloraColors.borderSubtle)),
      child: child,
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}

class _NotificationsButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final hasNew = app.notifications.isNotEmpty;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        VeloraIconButton(
          iconSvg: 'bell',
          tooltip: 'Notifications',
          size: 30,
          onPressed: () {
            showVeloraDialog<void>(
              context: context,
              title: 'Notifications',
              width: 420,
              content: app.notifications.isEmpty
                  ? Text('No notifications yet. Model loads and exports appear here.', style: veloraText(size: 13, color: VeloraColors.textSecondary))
                  : Column(
                      children: app.notifications.map((n) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: VeloraColors.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(n['title']?.toString() ?? '', style: veloraText(size: 12.5, weight: FontWeight.w600)),
                              if ((n['description'] ?? '').toString().isNotEmpty)
                                Padding(padding: const EdgeInsets.only(top: 2), child: Text(n['description'].toString(), style: veloraText(size: 11.5, color: VeloraColors.textMuted))),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
              actions: [
                if (app.notifications.isNotEmpty) VeloraButton(label: 'Clear all', size: VeloraButtonSize.sm, variant: VeloraButtonVariant.ghost, onPressed: () => app.clearNotifications()),
                VeloraButton(label: 'Close', size: VeloraButtonSize.sm, onPressed: () => Navigator.of(context).pop()),
              ],
            );
          },
        ),
        if (hasNew)
          Positioned(
            right: 5,
            top: 5,
            child: Container(width: 7, height: 7, decoration: BoxDecoration(color: VeloraColors.cyan, shape: BoxShape.circle, boxShadow: [BoxShadow(color: VeloraColors.cyan.withValues(alpha: 0.6), blurRadius: 6)])),
          ),
      ],
    );
  }
}
