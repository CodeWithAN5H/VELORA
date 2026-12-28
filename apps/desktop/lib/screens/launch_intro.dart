import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/velora.dart';
import '../widgets/velora_widgets.dart';
import 'shell.dart';

/// Unskippable launch choreography (~2.1 s) running real backend initialization in parallel.
class LaunchGate extends StatefulWidget {
  const LaunchGate({super.key});

  @override
  State<LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends State<LaunchGate> with SingleTickerProviderStateMixin {
  late final AnimationController _logoController = AnimationController(vsync: this, duration: const Duration(milliseconds: 680));
  late final Animation<double> _logoOpacity = CurvedAnimation(parent: _logoController, curve: VeloraMotion.decelerate);
  late final Animation<double> _logoScale = Tween<double>(begin: 0.90, end: 1.0).animate(CurvedAnimation(parent: _logoController, curve: VeloraMotion.decelerate));
  late final AnimationController _wordController = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final Animation<double> _wordOpacity = CurvedAnimation(parent: _wordController, curve: VeloraMotion.decelerate);
  late final Animation<double> _tagOpacity = CurvedAnimation(parent: _wordController, curve: const Interval(0.55, 1.0, curve: VeloraMotion.decelerate));
  late final AnimationController _barController = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Animation<double> _barGrow = CurvedAnimation(parent: _barController, curve: VeloraMotion.decelerate);

  Timer? _timers;
  bool _minTimeElapsed = false;
  bool _entering = false;
  bool _entered = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _startSequence();
  }

  Future<void> _startSequence() async {
    final app = context.read<AppState>();
    final reduced = MediaQuery.disableAnimationsOf(context) || app.reducedMotion;
    if (reduced) {
      _logoController.value = 1;
      _wordController.value = 1;
      _barController.value = 1;
    } else {
      _logoController.forward();
      Future.delayed(const Duration(milliseconds: 680), () {
        if (mounted) _wordController.forward();
      });
      Future.delayed(const Duration(milliseconds: 680 + 420), () {
        if (mounted) _barController.forward();
      });
    }
    // Minimum intro duration is 2.1 s; the app never waits longer if it is ready.
    Future.delayed(const Duration(milliseconds: 2100), () {
      if (!mounted) return;
      _minTimeElapsed = true;
      _maybeEnter();
    });
    await app.initialize();
  }

  void _maybeEnter() {
    final app = context.read<AppState>();
    if (!_minTimeElapsed || _entered || _entering || app.initError != null) return;
    final ready = app.booted || app.backendState == 'offline';
    if (!ready) return;
    setState(() => _entering = true);
    Future.delayed(const Duration(milliseconds: 260), () {
      if (mounted) setState(() => _entered = true);
    });
  }

  @override
  void dispose() {
    _timers?.cancel();
    _logoController.dispose();
    _wordController.dispose();
    _barController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (app.initError != null) return _FailureScreen(error: app.initError!, steps: app.initSteps, onRetry: () {
      app.initialize();
    }, onSafeMode: () {
      app.initialize(useSafeMode: true);
      // Safe mode skips the backend and enters the shell directly.
    });
    // Backend initialization can finish after the 2.1 s minimum intro time, so
    // keep trying to enter on every rebuild until the intro is dismissed.
    if (!_entered && !_entering && app.initError == null &&
        (app.booted || app.backendState == 'online' || app.backendState == 'offline')) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeEnter());
    }
    if (app.safeMode && !_entered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _entered = true);
      });
    }

    return AnimatedSwitcher(
      duration: VeloraMotion.screen,
      switchInCurve: VeloraMotion.decelerate,
      switchOutCurve: VeloraMotion.standard,
      child: _entered
          ? const StudioShell(key: ValueKey('studio'))
          : _buildIntro(app, reduced: MediaQuery.disableAnimationsOf(context) || app.reducedMotion),
    );
  }

  Widget _buildIntro(AppState app, {required bool reduced}) {
    final stillLoading = !app.booted && app.backendState == 'connecting';
    final tookLong = stillLoading && _minTimeElapsed;
    final step = tookLong ? app.initStep : (app.booted ? 'Studio ready' : app.initStep);
    return Scaffold(
      key: const ValueKey('intro'),
      backgroundColor: const Color(0xFF07080C),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.48,
            child: Image.asset('assets/backgrounds/velora-ambient-bg.png', fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(colors: [Colors.transparent, const Color(0xFF07080C).withValues(alpha: 0.85)], radius: 0.95),
            ),
          ),
          Center(
            child: Opacity(
              opacity: _entering ? 0 : 1,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FadeTransition(
                    opacity: _logoOpacity,
                    child: ScaleTransition(
                      scale: _logoScale,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: [BoxShadow(color: VeloraColors.accent.withValues(alpha: 0.35), blurRadius: 60, spreadRadius: 4)],
                        ),
                        child: SvgPicture.asset('assets/logos/velora-logo-icon.svg', width: 104, height: 104),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  FadeTransition(
                    opacity: _wordOpacity,
                    child: ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(colors: [Color(0xFFF1F3F9), Color(0xFFC7CCFF), Color(0xFF8FD6FF)]).createShader(bounds),
                      child: Text(
                        'VELORA',
                        style: veloraText(size: 34, weight: FontWeight.w700, letterSpacing: 10, color: Colors.white, height: 1.1),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FadeTransition(
                    opacity: _tagOpacity,
                    child: Text('Voice, Reimagined.', style: veloraText(size: 14, color: VeloraColors.textSecondary, letterSpacing: 1.2)),
                  ),
                  const SizedBox(height: 44),
                  SizedBox(
                    width: 240,
                    child: Column(
                      children: [
                        if (tookLong)
                          const VeloraProgress(value: null, height: 3)
                        else
                          SizedBox(
                            height: 3,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: Container(
                                color: const Color(0xFF1F2432),
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: app.booted ? 1.0 : 0.92 * _barGrow.value,
                                  child: Container(decoration: const BoxDecoration(gradient: VeloraColors.brandGradient)),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        AnimatedSwitcher(
                          duration: VeloraMotion.control,
                          child: Text(
                            step,
                            key: ValueKey(step),
                            style: veloraText(size: 12, color: VeloraColors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FailureScreen extends StatelessWidget {
  const _FailureScreen({required this.error, required this.steps, required this.onRetry, required this.onSafeMode});
  final String error;
  final List<InitStep> steps;
  final VoidCallback onRetry;
  final VoidCallback onSafeMode;

  @override
  Widget build(BuildContext context) {
    final failed = steps.where((s) => s.failed).toList();
    return Scaffold(
      backgroundColor: VeloraColors.canvas,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 540),
          margin: const EdgeInsets.all(28),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: VeloraColors.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: VeloraColors.error.withValues(alpha: 0.4)),
            boxShadow: const [BoxShadow(color: Color(0xB8000000), blurRadius: 64, offset: Offset(0, 24))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: VeloraColors.errorSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: VeloraColors.error.withValues(alpha: 0.35))),
                    child: const Center(child: VeloraIcon('alert-triangle', size: 22, color: VeloraColors.error)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('VELORA could not finish starting', style: veloraText(size: 17, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('The local backend did not answer. Your files were not changed.', style: veloraText(size: 12.5, color: VeloraColors.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (failed.isNotEmpty) ...[
                Overline('Failed step'),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderDefault)),
                  child: Text(failed.last.label, style: veloraText(size: 12.5, color: VeloraColors.textPrimary)),
                ),
                const SizedBox(height: 12),
              ],
              Overline('Details'),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderDefault)),
                child: SelectableText(error, style: veloraText(size: 12, color: VeloraColors.textSecondary, mono: true, height: 1.55)),
              ),
              const SizedBox(height: 14),
              Text(
                'Start the backend from a terminal with "velora-api", then retry. Or open Safe Mode to browse the studio while the backend is offline.',
                style: veloraText(size: 12.5, color: VeloraColors.textMuted, height: 1.5),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  VeloraButton(label: 'Open Safe Mode', variant: VeloraButtonVariant.secondary, onPressed: onSafeMode),
                  const SizedBox(width: 8),
                  VeloraButton(label: 'Retry Startup', variant: VeloraButtonVariant.primary, iconSvg: 'refresh', onPressed: onRetry),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
