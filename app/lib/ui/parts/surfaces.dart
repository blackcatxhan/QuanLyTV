import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The satin metal behind everything.
class Faceplate extends StatelessWidget {
  const Faceplate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.faceTop, c.faceBottom])),
      child: child,
    );
  }
}

/// The black readout window. One to a screen.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return DecoratedBox(
      // The bevel: dark above, light below, as a window sunk into the plate.
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(10.5)),
        gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.bezelTop, c.bezelBottom]),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Round.glass),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, //
                  colors: [Chassis.glassTop, Chassis.glass], stops: [0, .12]),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Red when lit, and lit only for something live.
class Lamp extends StatefulWidget {
  const Lamp({super.key, required this.lit, this.blinking = false, this.size = 10});
  final bool lit, blinking;
  final double size;

  @override
  State<Lamp> createState() => _LampState();
}

class _LampState extends State<Lamp> with SingleTickerProviderStateMixin {
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(Lamp old) {
    super.didUpdateWidget(old);
    _run();
  }

  void _run() {
    if (widget.blinking && !MediaQuery.disableAnimationsOf(context)) {
      if (!_blink.isAnimating) _blink.repeat(reverse: true);
    } else {
      _blink
        ..stop()
        ..value = 1;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.lit || widget.blinking;
    return FadeTransition(
      opacity: _blink.drive(Tween(begin: .25, end: 1)),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? Chassis.signal : Chassis.of(context).secondary,
          boxShadow: on ? [BoxShadow(color: Chassis.signal.withValues(alpha: .45), blurRadius: 4)] : null,
        ),
      ),
    );
  }
}

/// A raised piece of metal that can be pressed. Everything that acts is one of these.
class Plate extends StatefulWidget {
  const Plate({
    super.key,
    required this.child,
    this.onTap,
    this.onHold,
    this.label,
    this.selected = false,
    this.radius = const BorderRadius.all(Round.plate),
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    this.minHeight = 60,
    this.raised = true,
  });

  final Widget child;
  final VoidCallback? onTap;

  /// Called again and again while the plate is held down.
  final Future<void> Function()? onHold;

  /// Spoken by a screen reader when the content alone does not say it.
  final String? label;
  final bool selected, raised;
  final BorderRadius radius;
  final EdgeInsets padding;
  final double minHeight;

  @override
  State<Plate> createState() => _PlateState();
}

class _PlateState extends State<Plate> {
  bool _down = false, _focused = false, _hovered = false;
  int _hold = 0;

  bool get _enabled => widget.onTap != null;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  void _tap() {
    HapticFeedback.mediumImpact();
    widget.onTap?.call();
  }

  Future<void> _startHold() async {
    final again = widget.onHold;
    if (again == null) return;
    final mine = ++_hold;
    while (mounted && mine == _hold) {
      HapticFeedback.selectionClick();
      await again();
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
  }

  @override
  void dispose() {
    _hold++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    final sunk = _down || widget.selected;
    return Semantics(
      button: _enabled || widget.label != null,
      enabled: _enabled,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: _enabled ? _tap : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        onShowHoverHighlight: (on) => setState(() => _hovered = on),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _tap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => _set(true) : null,
          onTapUp: _enabled ? (_) => _set(false) : null,
          onTapCancel: _enabled ? () => _set(false) : null,
          onTap: _enabled ? _tap : null,
          onLongPressStart: widget.onHold == null || !_enabled
              ? null
              : (_) {
                  _set(true);
                  _startHold();
                },
          onLongPressEnd: widget.onHold == null
              ? null
              : (_) {
                  _hold++;
                  _set(false);
                },
          onLongPressCancel: widget.onHold == null ? null : () => _hold++,
          child: Container(
            constraints: BoxConstraints(minHeight: widget.minHeight),
            decoration: BoxDecoration(
              borderRadius: widget.radius,
              border: Border.all(color: _focused ? c.ink : c.keylineDark, width: _focused ? 2 : 1),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: !_enabled && widget.onTap == null && widget.label != null
                    ? [c.plateBottom, c.plateBottom]
                    : sunk
                        ? [c.dish, c.plateBottom]
                        : _hovered
                            ? [c.plateTop, c.plateTop]
                            : [c.plateTop, c.plateBottom],
              ),
              boxShadow: sunk || !widget.raised
                  ? null
                  : const [BoxShadow(color: Chassis.shadow, blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// A list row: optional lead, title, one line of detail, and whatever stands at the end.
class PlateRow extends StatelessWidget {
  const PlateRow({
    super.key,
    required this.title,
    this.detail,
    this.lead,
    this.trail,
    this.onTap,
    this.selected = false,
    this.detailLines = 1,
  });

  final String title;
  final String? detail;
  final Widget? lead, trail;
  final VoidCallback? onTap;
  final bool selected;
  final int detailLines;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Plate(
      onTap: onTap,
      selected: selected,
      child: Row(children: [
        if (lead case final lead?) ...[lead, const SizedBox(width: 12)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: c.plateTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (detail case final detail? when detail.isNotEmpty)
              Text(detail, style: c.meta, maxLines: detailLines, overflow: TextOverflow.ellipsis),
          ]),
        ),
        if (trail case final trail?) ...[const SizedBox(width: 10), trail],
      ]),
    );
  }
}

/// A value on a small piece of black glass, at the end of a row.
class GlassChip extends StatelessWidget {
  const GlassChip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 54, minHeight: 30, maxWidth: 170),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: const BoxDecoration(color: Chassis.glass, borderRadius: BorderRadius.all(Radius.circular(4))),
        child: Text(text,
            style: Chassis.chip, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}

class SectionStamp extends StatelessWidget {
  const SectionStamp(this.text, {super.key, this.trail});
  final String text;
  final Widget? trail;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.section, bottom: 8, left: 2),
        child: Row(children: [
          Expanded(
              child: Semantics(header: true, child: Text(text, style: Chassis.of(context).sectionStamp))),
          ?trail,
        ]),
      );
}

/// A line of explanation printed on the metal.
class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
        child: Text(text, style: Chassis.of(context).meta),
      );
}
