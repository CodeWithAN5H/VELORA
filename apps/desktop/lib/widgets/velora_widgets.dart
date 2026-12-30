import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../services/audio_service.dart';
import '../state/app_state.dart';
import '../theme/velora.dart';
import '../utils/format.dart';

// ---------------------------------------------------------------------------
// Icons
// ---------------------------------------------------------------------------
class VeloraIcon extends StatelessWidget {
  const VeloraIcon(this.name, {super.key, this.size = 16, this.color = VeloraColors.textSecondary});
  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

class VeloraLogo extends StatelessWidget {
  const VeloraLogo({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset('assets/logos/velora-logo-icon.svg', width: size, height: size);
  }
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------
enum VeloraButtonVariant { primary, secondary, ghost, danger }

enum VeloraButtonSize { sm, md, lg }

class VeloraButton extends StatefulWidget {
  const VeloraButton({
    super.key,
    required this.label,
    this.onPressed,
    this.variant = VeloraButtonVariant.secondary,
    this.size = VeloraButtonSize.md,
    this.icon,
    this.iconSvg,
    this.iconSize,
    this.expand = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final VeloraButtonVariant variant;
  final VeloraButtonSize size;
  final IconData? icon;
  final String? iconSvg;
  final double? iconSize;
  final bool expand;
  final String? tooltip;

  @override
  State<VeloraButton> createState() => _VeloraButtonState();
}

class _VeloraButtonState extends State<VeloraButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final height = switch (widget.size) { VeloraButtonSize.sm => 28.0, VeloraButtonSize.lg => 40.0, _ => 34.0 };
    final padH = switch (widget.size) { VeloraButtonSize.sm => 10.0, VeloraButtonSize.lg => 18.0, _ => 13.0 };
    final fontSize = switch (widget.size) { VeloraButtonSize.sm => 12.0, VeloraButtonSize.lg => 13.5, _ => 13.0 };
    final radius = widget.size == VeloraButtonSize.sm ? 6.0 : 8.0;

    Color bg;
    Color fg;
    Color border;
    List<BoxShadow> shadow = const [];
    switch (widget.variant) {
      case VeloraButtonVariant.primary:
        bg = _down ? VeloraColors.accentActive : (_hover ? VeloraColors.accentHover : VeloraColors.accentSolid);
        fg = Colors.white;
        border = const Color(0x1FFFFFFF);
        shadow = [
          BoxShadow(color: const Color(0xFF6455E3).withValues(alpha: _hover ? 0.36 : 0.28), blurRadius: _hover ? 18 : 14, offset: const Offset(0, 4)),
        ];
      case VeloraButtonVariant.secondary:
        bg = _hover ? VeloraColors.hover : VeloraColors.elevated;
        fg = VeloraColors.textPrimary;
        border = _hover ? VeloraColors.borderStrong : VeloraColors.borderDefault;
      case VeloraButtonVariant.ghost:
        bg = _hover ? VeloraColors.hover : Colors.transparent;
        fg = _hover ? VeloraColors.textPrimary : VeloraColors.textSecondary;
        border = Colors.transparent;
      case VeloraButtonVariant.danger:
        bg = _hover ? const Color(0x38F26D78) : const Color(0x24F26D78);
        fg = _hover ? const Color(0xFFFFD0D4) : const Color(0xFFF9969F);
        border = _hover ? const Color(0x8CF26D78) : const Color(0x57F26D78);
    }

    final radiusCircular = BorderRadius.circular(radius);
    Widget content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.iconSvg != null) ...[
          VeloraIcon(widget.iconSvg!, size: widget.iconSize ?? (widget.size == VeloraButtonSize.sm ? 13.5 : 15), color: fg),
          const SizedBox(width: 7),
        ] else if (widget.icon != null) ...[
          Icon(widget.icon, size: widget.iconSize ?? (widget.size == VeloraButtonSize.sm ? 14 : 16), color: fg),
          const SizedBox(width: 7),
        ],
        Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: fontSize, weight: FontWeight.w500, color: fg)),
      ],
    );

    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down && enabled ? 0.975 : 1.0,
          duration: VeloraMotion.micro,
          curve: VeloraMotion.standard,
          child: AnimatedContainer(
            duration: VeloraMotion.micro,
            curve: VeloraMotion.standard,
            height: height,
            padding: EdgeInsets.symmetric(horizontal: padH),
            decoration: BoxDecoration(color: bg, borderRadius: radiusCircular, border: Border.all(color: border), boxShadow: shadow),
            child: Opacity(opacity: enabled ? 1 : 0.45, child: content),
          ),
        ),
      ),
    );
    if (widget.expand) {
      content = SizedBox(width: double.infinity, child: content);
    }
    final wrapped = widget.expand ? SizedBox(width: double.infinity, child: button) : button;
    return widget.tooltip == null ? wrapped : Tooltip(message: widget.tooltip!, child: wrapped);
  }
}

class VeloraIconButton extends StatefulWidget {
  const VeloraIconButton({super.key, required this.iconSvg, this.tooltip, this.onPressed, this.active = false, this.size = 28, this.iconSize = 14, this.color});
  final String iconSvg;
  final String? tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  final double iconSize;
  final Color? color;

  @override
  State<VeloraIconButton> createState() => _VeloraIconButtonState();
}

class _VeloraIconButtonState extends State<VeloraIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final fg = widget.active ? VeloraColors.accentText : (_hover ? VeloraColors.textPrimary : (widget.color ?? VeloraColors.textSecondary));
    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: VeloraMotion.micro,
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: widget.active ? VeloraColors.accentSoft : (_hover ? VeloraColors.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: widget.active ? VeloraColors.borderAccent : Colors.transparent),
          ),
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Center(child: VeloraIcon(widget.iconSvg, size: widget.iconSize, color: fg)),
          ),
        ),
      ),
    );
    return widget.tooltip == null ? button : Tooltip(message: widget.tooltip!, child: button);
  }
}

// ---------------------------------------------------------------------------
// Surfaces & text
// ---------------------------------------------------------------------------
class VeloraCard extends StatelessWidget {
  const VeloraCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.elevated = false, this.highlighted = false, this.radius = 12});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool elevated;
  final bool highlighted;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: elevated ? VeloraColors.elevated : VeloraColors.panel,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: highlighted ? VeloraColors.borderAccent : (elevated ? VeloraColors.borderDefault : VeloraColors.borderSubtle)),
        boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: child,
    );
  }
}

class Overline extends StatelessWidget {
  const Overline(this.text, {super.key, this.color = VeloraColors.textMuted, this.size = 10.5});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(text.toUpperCase(), style: veloraText(size: size, weight: FontWeight.w600, color: color, letterSpacing: 0.8, height: 1.2));
  }
}

class VeloraKbd extends StatelessWidget {
  const VeloraKbd(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 19,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(4), border: Border.all(color: VeloraColors.borderDefault)),
      child: Text(text, style: veloraText(size: 10.5, color: VeloraColors.textMuted, mono: true, height: 1.1)),
    );
  }
}

class VeloraBadge extends StatelessWidget {
  const VeloraBadge(this.label, {super.key, this.fg = VeloraColors.textSecondary, this.bg = VeloraColors.hover, this.border = VeloraColors.borderSubtle, this.iconSvg, this.height = 22, this.fontSize = 11});
  final String label;
  final Color fg;
  final Color bg;
  final Color border;
  final String? iconSvg;
  final double height;
  final double fontSize;

  factory VeloraBadge.accent(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.accentText, bg: VeloraColors.accentSoft, border: const Color(0x477B6CF6), iconSvg: iconSvg, height: height, fontSize: fontSize);
  factory VeloraBadge.cyan(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.cyanText, bg: VeloraColors.cyanSoft, border: const Color(0x4738BDF8), iconSvg: iconSvg, height: height, fontSize: fontSize);
  factory VeloraBadge.success(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.success, bg: VeloraColors.successSoft, border: const Color(0x4734D399), iconSvg: iconSvg, height: height, fontSize: fontSize);
  factory VeloraBadge.warning(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.warning, bg: VeloraColors.warningSoft, border: const Color(0x47F5B041), iconSvg: iconSvg, height: height, fontSize: fontSize);
  factory VeloraBadge.error(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.error, bg: VeloraColors.errorSoft, border: const Color(0x47F26D78), iconSvg: iconSvg, height: height, fontSize: fontSize);
  factory VeloraBadge.info(String label, {String? iconSvg, double height = 22, double fontSize = 11}) => VeloraBadge(label, fg: VeloraColors.info, bg: VeloraColors.infoSoft, border: const Color(0x4260A5FA), iconSvg: iconSvg, height: height, fontSize: fontSize);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconSvg != null) ...[VeloraIcon(iconSvg!, size: fontSize + 1, color: fg), const SizedBox(width: 4)],
          Text(label, maxLines: 1, style: veloraText(size: fontSize, weight: FontWeight.w600, color: fg, height: 1.0, letterSpacing: 0.1)),
        ],
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, this.color = VeloraColors.success, this.glow = true, this.size = 7});
  final Color color;
  final bool glow;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow ? [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 7, spreadRadius: 1)] : null,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Inputs
// ---------------------------------------------------------------------------
class VeloraInput extends StatefulWidget {
  const VeloraInput({super.key, this.controller, this.hint, this.mono = false, this.onChanged, this.onSubmitted, this.enabled = true, this.error = false, this.maxLines = 1, this.prefixIcon, this.textInputAction});
  final TextEditingController? controller;
  final String? hint;
  final bool mono;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final bool error;
  final int maxLines;
  final String? prefixIcon;
  final TextInputAction? textInputAction;

  @override
  State<VeloraInput> createState() => _VeloraInputState();
}

class _VeloraInputState extends State<VeloraInput> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final borderColor = widget.error ? VeloraColors.error : (_focused ? VeloraColors.accent : VeloraColors.borderAccessible);
    return Opacity(
      opacity: widget.enabled ? 1 : 0.5,
      child: AnimatedContainer(
        duration: VeloraMotion.micro,
        decoration: BoxDecoration(
          color: VeloraColors.recessed,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
          boxShadow: _focused ? [BoxShadow(color: (widget.error ? VeloraColors.errorSoft : VeloraColors.accentSoft), spreadRadius: 3)] : null,
        ),
        child: Row(
          children: [
            if (widget.prefixIcon != null) Padding(padding: const EdgeInsets.only(left: 10), child: VeloraIcon(widget.prefixIcon!, size: 14, color: VeloraColors.textMuted)),
            Expanded(
              child: Focus(
                onFocusChange: (v) => setState(() => _focused = v),
                child: TextField(
                  controller: widget.controller,
                  enabled: widget.enabled,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  maxLines: widget.maxLines,
                  textInputAction: widget.textInputAction,
                  style: veloraText(size: widget.mono ? 12.5 : 13, mono: widget.mono, height: 1.4),
                  cursorColor: VeloraColors.accent,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: widget.hint,
                    hintStyle: veloraText(size: 13, color: VeloraColors.textMuted),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: widget.maxLines > 1 ? 10 : 0),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VeloraTextarea extends StatefulWidget {
  const VeloraTextarea({super.key, this.controller, this.focusNode, this.hint, this.onChanged, this.enabled = true, this.minLines = 3, this.style, this.focusedBorder = VeloraColors.accent});
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final int minLines;
  final TextStyle? style;
  final Color focusedBorder;

  @override
  State<VeloraTextarea> createState() => _VeloraTextareaState();
}

class _VeloraTextareaState extends State<VeloraTextarea> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: widget.enabled ? 1 : 0.5,
      child: AnimatedContainer(
        duration: VeloraMotion.micro,
        decoration: BoxDecoration(
          color: VeloraColors.recessed,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _focused ? widget.focusedBorder : VeloraColors.borderAccessible),
          boxShadow: _focused ? [BoxShadow(color: VeloraColors.accentSoft, spreadRadius: 3)] : null,
        ),
        child: Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            onChanged: widget.onChanged,
            minLines: widget.minLines,
            maxLines: null,
            expands: false,
            cursorColor: VeloraColors.accent,
            style: widget.style ?? veloraText(size: 13, height: 1.6),
            decoration: InputDecoration(
              isDense: true,
              hintText: widget.hint,
              hintStyle: veloraText(size: 13, color: VeloraColors.textMuted),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
        ),
      ),
    );
  }
}

class VeloraSelect<T> extends StatelessWidget {
  const VeloraSelect({super.key, required this.value, required this.items, required this.onChanged, this.enabled = true, this.height = 34});
  final T value;
  final List<({T value, String label})> items;
  final ValueChanged<T>? onChanged;
  final bool enabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final hasValue = items.any((e) => e.value == value);
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderAccessible)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: hasValue ? value : (items.isNotEmpty ? items.first.value : null),
            isExpanded: true,
            isDense: true,
            dropdownColor: VeloraColors.elevated,
            focusColor: Colors.transparent,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: VeloraColors.textSecondary),
            style: veloraText(size: 13, height: 1.2),
            onChanged: enabled && onChanged != null ? (v) => onChanged!(v as T) : null,
            items: items.map((e) => DropdownMenuItem<T>(value: e.value, child: Text(e.label, overflow: TextOverflow.ellipsis, style: veloraText(size: 13)))).toList(),
          ),
        ),
      ),
    );
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(text, style: veloraText(size: 12, weight: FontWeight.w500, color: VeloraColors.textSecondary))),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class VeloraSlider extends StatelessWidget {
  const VeloraSlider({super.key, required this.label, required this.value, required this.min, required this.max, required this.onChanged, required this.valueLabel, this.divisions, this.enabled = true, this.onChangedEnd});
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangedEnd;
  final String valueLabel;
  final int? divisions;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label, trailing: Text(enabled ? valueLabel : 'Locked', style: veloraText(size: 11.5, color: enabled ? VeloraColors.cyanText : VeloraColors.textMuted, mono: true))),
        const SizedBox(height: 2),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: VeloraColors.accent,
            inactiveTrackColor: const Color(0xFF2C3345),
            disabledActiveTrackColor: const Color(0xFF3A4258),
            disabledInactiveTrackColor: const Color(0xFF2C3345),
            thumbColor: const Color(0xFFF1F3F9),
            overlayColor: VeloraColors.accentSoft,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7, disabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            trackShape: const RoundedRectSliderTrackShape(),
          ),
          child: SizedBox(
            height: 24,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: enabled ? onChanged : null,
              onChangeEnd: enabled ? onChangedEnd : null,
            ),
          ),
        ),
      ],
    );
  }
}

class VeloraSwitch extends StatelessWidget {
  const VeloraSwitch({super.key, required this.value, required this.onChanged, this.enabled = true});
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: enabled && onChanged != null ? () => onChanged!(!value) : null,
          child: AnimatedContainer(
            duration: VeloraMotion.control,
            curve: VeloraMotion.decelerate,
            width: 36,
            height: 20,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: value ? VeloraColors.accentSolid : const Color(0xFF272E3F),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: value ? VeloraColors.accent : VeloraColors.borderAccessible),
            ),
            child: AnimatedAlign(
              duration: VeloraMotion.control,
              curve: VeloraMotion.decelerate,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: value ? Colors.white : const Color(0xFFC7D0E0), shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VeloraSwitchRow extends StatelessWidget {
  const VeloraSwitchRow({super.key, required this.title, this.description = '', required this.value, required this.onChanged, this.enabled = true});
  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: veloraText(size: 13, weight: FontWeight.w500, color: VeloraColors.textPrimary)),
                if (description.isNotEmpty) Text(description, style: veloraText(size: 11.5, color: VeloraColors.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          VeloraSwitch(value: value, onChanged: onChanged, enabled: enabled),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Progress, tabs, banners, metrics
// ---------------------------------------------------------------------------
class VeloraProgress extends StatelessWidget {
  const VeloraProgress({super.key, this.value, this.color, this.height = 6});
  final double? value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (value == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, constraints) => _IndeterminateBar(width: constraints.maxWidth, height: height, color: color),
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: height,
        color: const Color(0xFF1F2432),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: (value! / 100).clamp(0.0, 1.0),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            decoration: BoxDecoration(color: color ?? VeloraColors.accent, gradient: color == null ? VeloraColors.brandGradient : null),
          ),
        ),
      ),
    );
  }
}

class _IndeterminateBar extends StatefulWidget {
  const _IndeterminateBar({required this.width, required this.height, this.color});
  final double width;
  final double height;
  final Color? color;

  @override
  State<_IndeterminateBar> createState() => _IndeterminateBarState();
}

class _IndeterminateBarState extends State<_IndeterminateBar> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1450))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final left = -0.38 + t * 1.38;
        return Stack(
          children: [
            Container(color: const Color(0xFF1F2432)),
            Positioned(
              left: left * widget.width,
              width: widget.width * 0.38,
              top: 0,
              bottom: 0,
              child: Container(decoration: BoxDecoration(color: widget.color ?? VeloraColors.accent, gradient: widget.color == null ? VeloraColors.brandGradient : null)),
            ),
          ],
        );
      },
    );
  }
}

class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({super.key, required this.labels, required this.selected, required this.onChanged, this.expand = false});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final tabs = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: List.generate(labels.length, (i) {
          final active = i == selected;
          return Expanded(
            flex: expand ? 1 : 0,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: VeloraMotion.micro,
                  height: 28,
                  padding: EdgeInsets.symmetric(horizontal: expand ? 6 : 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? VeloraColors.elevated : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: active ? Border.all(color: const Color(0x12FFFFFF)) : null,
                    boxShadow: active ? const [BoxShadow(color: Color(0x59000000), blurRadius: 4, offset: Offset(0, 1))] : null,
                  ),
                  // Keep each label on one line; shrink it slightly when a narrow
                  // panel splits the width between four tabs.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(labels[i], maxLines: 1, softWrap: false, style: veloraText(size: 12.5, weight: FontWeight.w500, color: active ? VeloraColors.textPrimary : VeloraColors.textSecondary)),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: tabs) : tabs;
  }
}

class UnderlineTabs extends StatelessWidget {
  const UnderlineTabs({super.key, required this.labels, required this.selected, required this.onChanged});
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: VeloraColors.borderSubtle))),
      child: Row(
        children: List.generate(labels.length, (i) {
          final active = i == selected;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Text(labels[i], style: veloraText(size: 13, weight: FontWeight.w500, color: active ? VeloraColors.textPrimary : VeloraColors.textSecondary)),
                  ),
                  AnimatedContainer(
                    duration: VeloraMotion.micro,
                    height: 2,
                    width: active ? 64 : 0,
                    decoration: BoxDecoration(borderRadius: const BorderRadius.vertical(top: Radius.circular(2)), gradient: active ? VeloraColors.brandGradient : null),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class VeloraBanner extends StatelessWidget {
  const VeloraBanner({super.key, required this.text, this.type = 'info', this.iconSvg, this.action});
  final String text;
  final String type;
  final String? iconSvg;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border, icon) = switch (type) {
      'warning' => (const Color(0xFFF8CA78), VeloraColors.warningSoft, const Color(0x47F5B041), 'alert-triangle'),
      'error' => (const Color(0xFFFAA0A8), VeloraColors.errorSoft, const Color(0x47F26D78), 'x-circle'),
      'success' => (const Color(0xFF7BE7BD), VeloraColors.successSoft, const Color(0x4234D399), 'check-circle'),
      _ => (const Color(0xFF9EC5FF), VeloraColors.infoSoft, const Color(0x4260A5FA), 'bell'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: border)),
      child: Row(
        children: [
          VeloraIcon(iconSvg ?? icon, size: 16, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: veloraText(size: 12.5, color: fg, height: 1.45))),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}

class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.label, required this.value, this.color = VeloraColors.textPrimary, this.mono = false});
  final String label;
  final String value;
  final Color color;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(8), border: Border.all(color: VeloraColors.borderSubtle)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 11, color: VeloraColors.textMuted)),
          const SizedBox(height: 5),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: veloraText(size: 13.5, weight: FontWeight.w600, color: color, mono: mono, tabular: true)),
        ],
      ),
    );
  }
}

class VeloraSpinner extends StatefulWidget {
  const VeloraSpinner({super.key, this.size = 16, this.color = VeloraColors.cyan});
  final double size;
  final Color color;

  @override
  State<VeloraSpinner> createState() => _VeloraSpinnerState();
}

class _VeloraSpinnerState extends State<VeloraSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 780))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border(
            top: BorderSide(color: widget.color, width: 2),
            right: BorderSide(color: const Color(0x29FFFFFF), width: 2),
            bottom: BorderSide(color: const Color(0x29FFFFFF), width: 2),
            left: BorderSide(color: const Color(0x29FFFFFF), width: 2),
          ),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.iconSvg, required this.title, required this.description, this.actionLabel, this.onAction, this.actionIcon});
  final String iconSvg;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? actionIcon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        margin: const EdgeInsets.all(28),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
        decoration: BoxDecoration(
          color: const Color(0x8C12151D),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: VeloraColors.borderDefault),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: VeloraColors.borderDefault)),
              child: Center(child: VeloraIcon(iconSvg, size: 22, color: VeloraColors.textSecondary)),
            ),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: veloraText(size: 15, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(description, textAlign: TextAlign.center, style: veloraText(size: 13, color: VeloraColors.textSecondary, height: 1.55)),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              VeloraButton(label: actionLabel!, onPressed: onAction, variant: VeloraButtonVariant.primary, size: VeloraButtonSize.sm, iconSvg: actionIcon),
            ],
          ],
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: veloraText(size: 14, weight: FontWeight.w600, height: 1.3)),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: veloraText(size: 12, color: VeloraColors.textMuted))),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Waveform + player strip
// ---------------------------------------------------------------------------
class WaveformView extends StatelessWidget {
  const WaveformView({super.key, required this.peaks, this.progress = 0.0, this.height = 48, this.onSeek, this.playing = false, this.compact = false});
  final List<double> peaks;
  final double progress;
  final double height;
  final ValueChanged<double>? onSeek;
  final bool playing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final painter = _WaveformPainter(peaks: peaks, progress: progress.clamp(0.0, 1.0), active: playing || progress > 0);
    Widget child = CustomPaint(size: Size(double.infinity, height), painter: painter);
    if (onSeek != null) {
      child = LayoutBuilder(
        builder: (context, constraints) => MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onSeek!((d.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0)),
            onHorizontalDragUpdate: (d) => onSeek!((d.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0)),
            child: SizedBox(height: height, width: constraints.maxWidth, child: CustomPaint(painter: painter)),
          ),
        ),
      );
    } else {
      child = SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter));
    }
    return child;
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({required this.peaks, required this.progress, required this.active});
  final List<double> peaks;
  final double progress;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 2.0;
    final count = peaks.isEmpty ? 64 : peaks.length;
    final barWidth = math.max(1.6, (size.width - gap * (count - 1)) / count);
    final mid = size.height / 2;
    final maxBar = size.height - 4;
    final playheadX = size.width * progress;
    final playedPaint = Paint()..shader = VeloraColors.brandGradient.createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final unplayedPaint = Paint()..color = active ? const Color(0x596A7488) : const Color(0x40A6B0C3);
    final cyanPaint = Paint()..color = VeloraColors.cyan;

    for (int i = 0; i < count; i++) {
      final p = peaks.isEmpty ? 0.1 : peaks[i].clamp(0.0, 1.0);
      final h = math.max(3.0, p * maxBar);
      final x = i * (barWidth + gap);
      final isPlayed = progress > 0 && x < playheadX;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x, mid - h / 2, barWidth, h), Radius.circular(barWidth / 2));
      if (progress > 0 && (x - playheadX).abs() < barWidth * 2) {
        canvas.drawRRect(rect, cyanPaint);
      } else {
        canvas.drawRRect(rect, isPlayed ? playedPaint : unplayedPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) => old.peaks != peaks || old.progress != progress || old.active != active;
}

/// A play button + live waveform + timecode. [audioKey] is the AudioService key.
class PlayerStrip extends StatefulWidget {
  const PlayerStrip({
    super.key,
    required this.audioKey,
    required this.peaks,
    required this.durationSeconds,
    required this.onPlayToggle,
    this.onSeekFraction,
    this.height = 48,
    this.compact = false,
    this.darkWell = true,
  });
  final String audioKey;
  final List<double> peaks;
  final double durationSeconds;
  final Future<void> Function() onPlayToggle;
  final ValueChanged<double>? onSeekFraction;
  final double height;
  final bool compact;
  final bool darkWell;

  @override
  State<PlayerStrip> createState() => _PlayerStripState();
}

class _PlayerStripState extends State<PlayerStrip> {
  @override
  Widget build(BuildContext context) {
    final audio = context.watch<AudioService>();
    final isCurrent = audio.currentKey == widget.audioKey;
    final playing = isCurrent && audio.playing;
    final progress = isCurrent && audio.duration.inMilliseconds > 0 ? audio.progressFor(widget.audioKey) : 0.0;
    final posSec = isCurrent ? audio.position.inMilliseconds / 1000.0 : 0.0;
    final durSec = isCurrent && audio.duration.inMilliseconds > 0 ? audio.duration.inMilliseconds / 1000.0 : widget.durationSeconds;
    final err = isCurrent ? audio.error : null;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 10, vertical: 8),
      decoration: widget.darkWell
          ? BoxDecoration(color: VeloraColors.recessed, borderRadius: BorderRadius.circular(10), border: Border.all(color: err != null ? VeloraColors.error : VeloraColors.borderSubtle))
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _PlayButton(playing: playing, size: widget.height >= 44 ? 38 : 30, onTap: () async {
                await widget.onPlayToggle();
              }),
              const SizedBox(width: 10),
              Expanded(
                child: WaveformView(
                  peaks: widget.peaks,
                  progress: progress,
                  height: widget.height,
                  playing: playing,
                  onSeek: widget.onSeekFraction == null || !isCurrent
                      ? null
                      : (f) {
                          context.read<AudioService>().seek(Duration(milliseconds: (f * widget.durationSeconds * 1000).round()));
                        },
                ),
              ),
              const SizedBox(width: 10),
              Text('${formatTime(posSec)} / ${formatTime(durSec)}', style: veloraText(size: 11.5, color: VeloraColors.textSecondary, mono: true)),
            ],
          ),
          if (err != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(err, maxLines: 2, overflow: TextOverflow.ellipsis, style: veloraText(size: 11, color: VeloraColors.error)),
            ),
        ],
      ),
    );
  }
}

class _PlayButton extends StatefulWidget {
  const _PlayButton({required this.playing, required this.onTap, this.size = 38});
  final bool playing;
  final VoidCallback onTap;
  final double size;

  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: VeloraMotion.micro,
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _hover ? VeloraColors.accentHover : VeloraColors.accentSolid,
            boxShadow: [BoxShadow(color: VeloraColors.accent.withValues(alpha: _hover ? 0.45 : 0.3), blurRadius: 14, offset: const Offset(0, 3))],
          ),
          child: Center(
            child: widget.playing
                ? VeloraIcon('pause', size: widget.size * 0.4, color: Colors.white)
                : Padding(padding: const EdgeInsets.only(left: 2), child: VeloraIcon('play', size: widget.size * 0.4, color: Colors.white)),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dialog helpers & toasts
// ---------------------------------------------------------------------------
Future<T?> showVeloraDialog<T>({required BuildContext context, required String title, required Widget content, List<Widget> actions = const [], double width = 480}) {
  return showDialog<T>(
    context: context,
    barrierColor: const Color(0xAD04050A),
    builder: (ctx) => Dialog(
      backgroundColor: VeloraColors.elevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: VeloraColors.borderDefault)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: veloraText(size: 15.5, weight: FontWeight.w600))),
                  VeloraIconButton(iconSvg: 'x-circle', tooltip: 'Close', onPressed: () => Navigator.of(ctx).pop()),
                ],
              ),
            ),
            const Divider(height: 1, color: VeloraColors.borderSubtle),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: content,
              ),
            ),
            if (actions.isNotEmpty) ...[
              const Divider(height: 1, color: VeloraColors.borderSubtle),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(color: VeloraColors.panel, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16))),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class ToastHost extends StatelessWidget {
  const ToastHost({super.key});

  @override
  Widget build(BuildContext context) {
    final toasts = context.select<AppState, List<ToastItem>>((a) => a.toasts);
    return Positioned(
      right: 20,
      bottom: 20,
      child: IgnorePointer(
        ignoring: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: toasts.map((t) {
            final (fg, bg, border, glyph) = switch (t.type) {
              'success' => (VeloraColors.success, VeloraColors.successSoft, const Color(0x4734D399), 'check-circle'),
              'warning' => (VeloraColors.warning, VeloraColors.warningSoft, const Color(0x47F5B041), 'alert-triangle'),
              'error' => (VeloraColors.error, VeloraColors.errorSoft, const Color(0x47F26D78), 'x-circle'),
              _ => (VeloraColors.cyanText, VeloraColors.cyanSoft, const Color(0x4738BDF8), 'bell'),
            };
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: VeloraMotion.control,
                curve: VeloraMotion.decelerate,
                builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(16 * (1 - v), 0), child: child)),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 280, maxWidth: 380),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(color: VeloraColors.elevated, borderRadius: BorderRadius.circular(12), border: Border.all(color: VeloraColors.borderDefault), boxShadow: const [BoxShadow(color: Color(0x8A000000), blurRadius: 32, offset: Offset(0, 12))]),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(width: 20, height: 20, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99), border: Border.all(color: border)), child: Center(child: VeloraIcon(glyph, size: 12, color: fg))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.title, style: veloraText(size: 12.5, weight: FontWeight.w600)),
                            if (t.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(t.description, style: veloraText(size: 12, color: VeloraColors.textSecondary))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class CopyButton extends StatelessWidget {
  const CopyButton({super.key, required this.text, this.label = 'Copy', this.small = true});
  final String text;
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return VeloraButton(
      label: label,
      size: small ? VeloraButtonSize.sm : VeloraButtonSize.md,
      variant: VeloraButtonVariant.ghost,
      iconSvg: 'copy',
      onPressed: () {
        Clipboard.setData(ClipboardData(text: text));
        context.read<AppState>().toast('Copied to clipboard', type: 'success');
      },
    );
  }
}

class VeloraDivider extends StatelessWidget {
  const VeloraDivider({super.key, this.vertical = false, this.margin = const EdgeInsets.all(0)});
  final bool vertical;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Container(width: vertical ? 1 : double.infinity, height: vertical ? double.infinity : 1, color: VeloraColors.borderSubtle),
    );
  }
}
