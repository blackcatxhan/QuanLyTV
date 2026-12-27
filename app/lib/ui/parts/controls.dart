import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'surfaces.dart';

class KeySpec {
  const KeySpec(this.label, {this.icon, this.glyph, required this.onTap, this.onHold, this.selected = false});
  final String label;
  final IconData? icon;
  final String? glyph;
  final VoidCallback? onTap;
  final Future<void> Function()? onHold;
  final bool selected;
}

/// Square keys butted together in one dark groove, each with its name stamped below.
class KeyBank extends StatelessWidget {
  const KeyBank(this.keys, {super.key, this.showLabels = true});
  final List<KeySpec> keys;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: c.groove, borderRadius: const BorderRadius.all(Radius.circular(7))),
        child: Row(children: [
          for (final (i, key) in keys.indexed) ...[
            if (i > 0) const SizedBox(width: 1.5),
            Expanded(
              child: Plate(
                label: key.label,
                onTap: key.onTap,
                onHold: key.onHold,
                selected: key.selected,
                minHeight: 52,
                raised: false,
                radius: const BorderRadius.all(Round.key),
                padding: EdgeInsets.zero,
                child: SizedBox(
                  height: 50,
                  child: Center(
                    child: Opacity(
                      opacity: key.onTap == null ? .35 : 1,
                      child: key.icon != null
                          ? Icon(key.icon, size: 22, color: c.ink)
                          : FittedBox(
                              child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(key.glyph ?? key.label, style: c.keyGlyph)),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
      if (showLabels)
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final key in keys)
                Expanded(
                    child: Text(key.label,
                        style: c.stamp, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ),
    ]);
  }
}

/// A round navigation knob: the pressed one is where you are.
class SectionKnob extends StatelessWidget {
  const SectionKnob({super.key, required this.label, required this.selected, required this.onTap, this.lamp = false});
  final String label;

  /// Something new waits behind this knob.
  final bool selected, lamp;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      hint: lamp ? 'Có bản mới' : null,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onTap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.stamp.copyWith(
                      color: selected ? c.ink : null, fontWeight: selected ? FontWeight.w700 : null)),
              const SizedBox(height: 6),
              Stack(clipBehavior: Clip.none, children: [
                CustomPaint(size: const Size.square(38), painter: _KnobPainter(c, selected)),
                if (lamp) const Positioned(right: -1, top: -1, child: Lamp(lit: true, size: 9)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _KnobPainter extends CustomPainter {
  const _KnobPainter(this.c, this.selected);
  final Chassis c;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(centre.translate(0, 1.5), r, Paint()
      ..color = Chassis.shadow
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
    _convex(canvas, centre, r, c.plateTop, c.plateBottom);
    canvas.drawCircle(centre, r - .5, Paint()
      ..style = PaintingStyle.stroke
      ..color = c.keylineDark);
    // The dish is lit from above too, so it is darker at the top.
    _convex(canvas, centre, 13, selected ? c.dish : c.plateBottom, selected ? c.dish : c.plateTop);
    canvas.drawCircle(centre, 13, Paint()
      ..style = PaintingStyle.stroke
      ..color = c.keylineDark.withValues(alpha: .6));
  }

  @override
  bool shouldRepaint(_KnobPainter old) => old.c != c || old.selected != selected;
}

void _convex(Canvas canvas, Offset centre, double r, Color top, Color bottom) {
  final box = Rect.fromCircle(center: centre, radius: r);
  canvas.drawCircle(centre, r, Paint()
    ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom])
        .createShader(box));
}

enum Direction { up, right, down, left }

/// The spun-metal disc: four arrow wedges and an OK hub. Holding a wedge repeats it.
class DiscPad extends StatefulWidget {
  const DiscPad({super.key, required this.onDirection, required this.onOk, this.enabled = true});
  final Future<void> Function(Direction direction) onDirection;
  final Future<void> Function() onOk;
  final bool enabled;

  @override
  State<DiscPad> createState() => _DiscPadState();
}

class _DiscPadState extends State<DiscPad> {
  static const _hub = .36; // of the radius
  Direction? _pressed;
  bool _ok = false;
  int _hold = 0;

  @override
  void dispose() {
    _hold++;
    super.dispose();
  }

  void _down(Offset at, double r) {
    if (!widget.enabled) return;
    final from = at - Offset(r, r);
    if (from.distance > r) return;
    HapticFeedback.mediumImpact();
    if (from.distance < r * _hub) {
      setState(() => _ok = true);
      widget.onOk();
      return;
    }
    final direction = from.dx.abs() > from.dy.abs()
        ? (from.dx > 0 ? Direction.right : Direction.left)
        : (from.dy > 0 ? Direction.down : Direction.up);
    setState(() => _pressed = direction);
    _repeat(direction);
  }

  Future<void> _repeat(Direction direction) async {
    final mine = ++_hold;
    final first = widget.onDirection(direction);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    await first;
    while (mounted && mine == _hold) {
      HapticFeedback.selectionClick();
      await widget.onDirection(direction); // the next one waits for the TV, so none pile up
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
  }

  void _up() {
    _hold++;
    if (_pressed != null || _ok) {
      setState(() {
        _pressed = null;
        _ok = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return LayoutBuilder(builder: (context, box) {
      final side = box.biggest.shortestSide;
      final r = side / 2;
      Widget spot(String label, Alignment at, VoidCallback act) => Align(
            alignment: at,
            child: Semantics(
              button: true,
              label: label,
              enabled: widget.enabled,
              onTap: widget.enabled ? act : null,
              child: SizedBox.square(dimension: side * .3),
            ),
          );
      return Center(
        child: SizedBox.square(
          dimension: side,
          child: RawGestureDetector(
            // Claims the touch at once, so a press near the edge never turns into a scroll.
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new, (_) {}),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _down(e.localPosition, r),
              onPointerUp: (_) => _up(),
              onPointerCancel: (_) => _up(),
              child: CustomPaint(
                painter: _DiscPainter(c, _pressed, _ok, widget.enabled, _hub),
                child: Stack(children: [
                  spot('Lên', Alignment.topCenter, () => widget.onDirection(Direction.up)),
                  spot('Xuống', Alignment.bottomCenter, () => widget.onDirection(Direction.down)),
                  spot('Trái', Alignment.centerLeft, () => widget.onDirection(Direction.left)),
                  spot('Phải', Alignment.centerRight, () => widget.onDirection(Direction.right)),
                  spot('OK', Alignment.center, () => widget.onOk()),
                  Center(
                    child: ExcludeSemantics(
                      child: Text('OK',
                          style: c.keyGlyph.copyWith(
                              fontSize: 19, color: widget.enabled ? c.ink : c.ink.withValues(alpha: .35))),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter(this.c, this.pressed, this.ok, this.enabled, this.hub);
  final Chassis c;
  final Direction? pressed;
  final bool ok, enabled;
  final double hub;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final outer = size.width / 2;
    final tick = Paint()
      ..strokeWidth = 1
      ..color = c.tertiary;
    for (var i = 0; i < 60; i++) {
      final way = Offset.fromDirection(i * pi / 30);
      canvas.drawLine(centre + way * (outer - (i % 5 == 0 ? 9 : 6)), centre + way * (outer - 1), tick);
    }

    final r = outer - 14;
    final box = Rect.fromCircle(center: centre, radius: r);
    canvas.drawCircle(centre.translate(0, 2), r, Paint()
      ..color = Chassis.shadow
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    // Spun metal: light and shade alternate around the centre.
    canvas.drawCircle(centre, r, Paint()
      ..shader = SweepGradient(colors: [
        for (var i = 0; i <= 8; i++) i.isEven ? c.discLight : c.discDark //
      ]).createShader(box));
    final line = Paint()..style = PaintingStyle.stroke;
    for (var ring = r * hub + 10; ring < r - 4; ring += 5) {
      canvas.drawCircle(centre, ring, line..color = c.keylineLight.withValues(alpha: .16));
    }
    canvas.drawCircle(centre, r - .5, line..color = c.keylineDark);
    canvas.drawCircle(centre, r - 2, line..color = c.keylineLight.withValues(alpha: .7));

    const angles = {
      Direction.up: -pi / 2, Direction.right: 0.0, Direction.down: pi / 2, Direction.left: pi, //
    };
    for (final MapEntry(key: direction, value: angle) in angles.entries) {
      final down = direction == pressed;
      const half = .36;
      final near = r * .56, far = r * .9;
      final wedge = Path()
        ..arcTo(Rect.fromCircle(center: centre, radius: far), angle - half, half * 2, true)
        ..arcTo(Rect.fromCircle(center: centre, radius: near), angle + half, -half * 2, false)
        ..close();
      canvas.drawPath(wedge, Paint()
        ..color = Chassis.glass.withValues(alpha: enabled ? 1 : .35)
        ..strokeJoin = StrokeJoin.round);
      canvas.drawPath(wedge, line..color = down ? Chassis.onGlass : c.keylineDark);
      final middle = centre + Offset.fromDirection(angle, (near + far) / 2);
      final size = r * .062;
      final arrow = Path()
        ..moveTo(size, 0)
        ..lineTo(-size * .7, -size * 1.15)
        ..lineTo(-size * .7, size * 1.15)
        ..close();
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        ..rotate(angle)
        ..drawPath(arrow, Paint()..color = down ? Chassis.onGlass : Chassis.onGlassSoft)
        ..restore();
    }

    final h = r * hub;
    canvas.drawCircle(centre, h + 3, Paint()..color = c.groove);
    _convex(canvas, centre, h, ok ? c.dish : c.plateTop, ok ? c.plateTop : c.plateBottom);
    canvas.drawCircle(centre, h - 1, line..color = c.keylineLight);
  }

  @override
  bool shouldRepaint(_DiscPainter old) =>
      old.c != c || old.pressed != pressed || old.ok != ok || old.enabled != enabled;
}

/// A row of lamps that fills with [value], from 0 to 1. For glass only.
class Ladder extends StatelessWidget {
  const Ladder(this.value, {super.key, this.height = 9});
  final double? value;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _LadderPainter(value)),
      );
}

class _LadderPainter extends CustomPainter {
  const _LadderPainter(this.value);
  final double? value;

  @override
  void paint(Canvas canvas, Size size) {
    const pitch = 7.0, dash = 4.0;
    final count = size.width ~/ pitch;
    final lit = ((value ?? 0) * count).round();
    for (var i = 0; i < count; i++) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(i * pitch, 0, dash, size.height), const Radius.circular(1.5)),
          Paint()..color = i < lit ? Chassis.onGlass : Chassis.unlit);
    }
  }

  @override
  bool shouldRepaint(_LadderPainter old) => old.value != value;
}

/// The last readings as columns of dashes, the newest on the right.
class LadderChart extends StatelessWidget {
  const LadderChart(this.values, {super.key, this.height = 64});
  final List<double> values;
  final double height;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _ChartPainter(List.of(values))));
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    const across = 9.0, up = 6.0;
    final columns = size.width ~/ across, rows = size.height ~/ up;
    for (var column = 0; column < columns; column++) {
      final at = values.length - columns + column;
      final lit = at < 0 ? 0 : (values[at] * rows).round();
      for (var row = 0; row < rows; row++) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(column * across, size.height - (row + 1) * up + 3, 7, 3), const Radius.circular(1.5)),
            Paint()..color = row < lit ? Chassis.onGlass : Chassis.unlit.withValues(alpha: .6));
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

/// The one main action of a page.
class ActionBar extends StatelessWidget {
  const ActionBar(this.label, {super.key, required this.onTap, this.lamp = true});
  final String label;
  final VoidCallback? onTap;
  final bool lamp;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Plate(
      onTap: onTap,
      minHeight: 52,
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (lamp && onTap != null) ...[const Lamp(lit: true, size: 9), const SizedBox(width: 10)],
          Flexible(child: Text(label, style: c.keyGlyph.copyWith(fontSize: 17), textAlign: TextAlign.center)),
        ]),
      ),
    );
  }
}

/// A smaller plate with words on it, for actions beside the main one.
class SmallKey extends StatelessWidget {
  const SmallKey(this.label, {super.key, required this.onTap, this.icon, this.selected = false, this.iconOnly = false});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected, iconOnly;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Plate(
      label: label,
      onTap: onTap,
      selected: selected,
      minHeight: 48,
      radius: const BorderRadius.all(Round.icon),
      padding: EdgeInsets.symmetric(horizontal: iconOnly ? 12 : 14, vertical: 8),
      child: Opacity(
        opacity: onTap == null ? .4 : 1,
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) Icon(icon, size: 20, color: c.ink),
          if (icon != null && !iconOnly) const SizedBox(width: 7),
          if (!iconOnly) Flexible(child: Text(label, style: c.keyGlyph, textAlign: TextAlign.center)),
        ]),
      ),
    );
  }
}

/// A choice of a few, side by side in one groove.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.value, required this.onChanged});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => KeyBank(showLabels: false, [
        for (final MapEntry(key: option, value: label) in options.entries)
          KeySpec(label,
              selected: option == value, onTap: onChanged == null ? null : () => onChanged!(option)),
      ]);
}

/// A switch drawn as a row that lights its lamp.
class SwitchRow extends StatelessWidget {
  const SwitchRow(this.title, {super.key, this.detail, required this.value, required this.onChanged});
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          toggled: value,
          child: PlateRow(
            title: title,
            detail: detail,
            detailLines: 2,
            lead: Lamp(lit: value, size: 9),
            trail: GlassChip(value ? 'Bật' : 'Tắt'),
            onTap: () => onChanged(!value),
          ),
        ),
      );
}

/// A field sunk into the metal.
/// Keeps a field to digits and dots, and turns the comma that a decimal
/// keyboard shows in some languages (Vietnamese among them) into a dot, so an
/// address reads 192.168.1.50 while it is typed, not 192,168,1,50.
class DotsAndDigits extends TextInputFormatter {
  const DotsAndDigits();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue _, TextEditingValue value) {
    var offset = value.selection.end;
    final out = StringBuffer();
    for (var i = 0; i < value.text.length; i++) {
      final ch = value.text[i];
      final code = ch.codeUnitAt(0);
      if (ch == ',' || ch == '.') {
        out.write('.');
      } else if (code >= 0x30 && code <= 0x39) {
        out.write(ch);
      } else if (i < value.selection.end) {
        offset--; // a dropped character sat before the cursor
      }
    }
    final text = out.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)));
  }
}

class Slot extends StatelessWidget {
  const Slot({
    super.key,
    required this.controller,
    required this.hint,
    this.onSubmitted,
    this.onChanged,
    this.keyboard,
    this.maxLength,
    this.formatters,
    this.action = TextInputAction.done,
    this.autofocus = false,
    this.icon,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onSubmitted, onChanged;
  final TextInputType? keyboard;
  final int? maxLength;
  final List<TextInputFormatter>? formatters;
  final TextInputAction action;
  final bool autofocus;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    OutlineInputBorder edge(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: const BorderRadius.all(Round.key), borderSide: BorderSide(color: color, width: width));
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      keyboardType: keyboard,
      textInputAction: action,
      autofocus: autofocus,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: [if (maxLength != null) LengthLimitingTextInputFormatter(maxLength), ...?formatters],
      style: c.body.copyWith(fontSize: 16),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: c.body.copyWith(fontSize: 16, color: c.secondary),
        prefixIcon: icon == null ? null : Icon(icon, size: 20, color: c.secondary),
        filled: true,
        fillColor: c.plateTop,
        constraints: const BoxConstraints(minHeight: 48),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        enabledBorder: edge(c.groove),
        focusedBorder: edge(c.ink, 2),
      ),
    );
  }
}
