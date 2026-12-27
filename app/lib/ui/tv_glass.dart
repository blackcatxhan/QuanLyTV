import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../tv/guard.dart' show launcher;
import 'parts/surfaces.dart';
import 'scope.dart';
import 'theme.dart';

/// Whether the live picture is wanted, how often, and whether touching it drives the TV.
class Mirror extends ChangeNotifier {
  bool _on = true, _touch = false;

  bool get on => _on;
  bool get touch => _touch;
  set on(bool value) {
    _on = value;
    if (!value) _touch = false;
    notifyListeners();
  }

  set touch(bool value) {
    _touch = value;
    if (value) _on = true;
    notifyListeners();
  }
}

/// The television itself: its picture, or what it is doing when it will not show one.
class TvGlass extends StatefulWidget {
  const TvGlass(
      {super.key, required this.mirror, required this.every, this.live = false, this.full = false, this.onExpand});
  final Mirror mirror;

  /// The pause between two pictures. A picture keeps the TV busy, so only the screen page asks quickly.
  final Duration every;

  /// Video in place of single pictures, where the app can show it.
  final bool live;

  /// Fill the space given, without a frame.
  final bool full;
  final VoidCallback? onExpand;

  @override
  State<TvGlass> createState() => _TvGlassState();
}

class _TvGlassState extends State<TvGlass> {
  Timer? _next;
  Offset? _from;
  Offset? _at;
  late final Session _session;

  @override
  void initState() {
    super.initState();
    _session = SessionScope.read(context);
    widget.mirror.addListener(_wake);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loop());
  }

  @override
  void didUpdateWidget(TvGlass old) {
    super.didUpdateWidget(old);
    if (old.mirror != widget.mirror) {
      old.mirror.removeListener(_wake);
      widget.mirror.addListener(_wake);
    }
    if (old.every != widget.every || old.live != widget.live) _wake();
  }

  @override
  void dispose() {
    _session.unwatch(this);
    widget.mirror.removeListener(_wake);
    _next?.cancel();
    super.dispose();
  }

  void _wake() {
    _next?.cancel();
    _next = Timer(Duration.zero, _loop);
  }

  Future<void> _loop() async {
    if (!mounted) return;
    // A page under another one keeps quiet.
    final wanted = widget.mirror.on && _session.connected && (ModalRoute.of(context)?.isCurrent ?? true);
    if (!wanted || !widget.live) {
      _session.unwatch(this);
      if (wanted) await _session.grab();
    } else if (!_session.watch(this)) {
      await _session.grab();
    }
    if (!mounted) return;
    _next?.cancel();
    _next = Timer(widget.every, _loop);
  }

  double get _ratio {
    final screen = _session.info.screen.split('x').map(double.tryParse).toList();
    return screen.length == 2 && screen[0] != null && screen[1] != null ? screen[0]! / screen[1]! : 16 / 9;
  }

  /// The part of the picture under the finger, as fractions, or null outside it.
  Offset? _spot(Offset local, Size size) {
    final ratio = _ratio;
    final fitted = size.width / size.height > ratio
        ? Size(size.height * ratio, size.height)
        : Size(size.width, size.width / ratio);
    final x = (local.dx - (size.width - fitted.width) / 2) / fitted.width;
    final y = (local.dy - (size.height - fitted.height) / 2) / fitted.height;
    return x < 0 || x > 1 || y < 0 || y > 1 ? null : Offset(x, y);
  }

  Future<void> _release(Size size) async {
    final from = _from, at = _at;
    _from = _at = null;
    final start = from == null ? null : _spot(from, size), end = at == null ? null : _spot(at, size);
    if (start == null || end == null) return;
    final session = SessionScope.read(context);
    final moved = (end - start).distance > .03;
    await session.touch([start.dx, start.dy, if (moved) ...[end.dx, end.dy]]);
    _next?.cancel();
    if (mounted) _next = Timer(const Duration(milliseconds: 350), _loop);
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.mirror, session.frame, session.frameProblem, session.video]),
      builder: (context, _) {
        final picture = widget.mirror.on ? session.frame.value : null;
        final video = widget.mirror.on ? session.video.value : null;
        final seen = picture != null || video != null;
        Widget screen = LayoutBuilder(builder: (context, box) {
          final view = video != null
              ? Center(
                  child: AspectRatio(
                      aspectRatio: _ratio,
                      child: Semantics(image: true, label: 'Hình trên TV', child: Texture(textureId: video))))
              : picture != null
                  ? _Picture(picture, width: box.maxWidth)
                  : _Words(session: session, mirror: widget.mirror);
          if (!widget.mirror.touch || !seen) return SizedBox.expand(child: view);
          return RawGestureDetector(
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new, (_) {}),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _from = _at = e.localPosition,
              onPointerMove: (e) => _at = e.localPosition,
              onPointerUp: (_) => _release(box.biggest),
              onPointerCancel: (_) => _from = _at = null,
              child: SizedBox.expand(child: view),
            ),
          );
        });
        if (widget.full) return ColoredBox(color: Chassis.glass, child: screen);
        screen = Stack(children: [
          Positioned.fill(child: screen),
          if (seen)
            Positioned(left: 0, right: 0, bottom: 0, child: IgnorePointer(child: _Caption(session: session))),
          Positioned(
            right: 0,
            top: 0,
            child: Row(children: [
              if (widget.onExpand != null && seen)
                _GlassButton(Icons.fullscreen_rounded, 'Toàn màn hình', widget.onExpand!),
              _GlassButton(
                  widget.mirror.on ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                  widget.mirror.on ? 'Ẩn hình TV' : 'Hiện hình TV',
                  () => widget.mirror.on = !widget.mirror.on),
            ]),
          ),
        ]);
        return Glass(padding: EdgeInsets.zero, child: AspectRatio(aspectRatio: 16 / 9, child: screen));
      },
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture(this.bytes, {required this.width});
  final Uint8List bytes;
  final double width;

  @override
  Widget build(BuildContext context) => Image.memory(
        bytes,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        // Decoding a 4K picture for a phone-sized window would waste memory every second.
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        semanticLabel: 'Hình trên TV',
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
}

String frontName(Session session) {
  final front = session.info.front;
  return front.isEmpty ? '' : front == launcher ? 'Màn hình chính' : session.nameOf(front);
}

class _Caption extends StatelessWidget {
  const _Caption({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD90F1317), Color(0x000F1317)])),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 22, 14, 10),
          child: Row(children: [
            Lamp(lit: session.connected, blinking: session.busy || !session.connected, size: 9),
            const SizedBox(width: 9),
            Expanded(
              child: Text([session.info.model, frontName(session)].where((s) => s.isNotEmpty).join(' · '),
                  style: Chassis.glassMeta.copyWith(color: Chassis.onGlass, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      );
}

/// One line about the TV, where its picture would take the room a list needs.
class TvStrip extends StatelessWidget {
  const TvStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return Glass(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        Lamp(lit: session.connected, blinking: session.busy || !session.connected, size: 9),
        const SizedBox(width: 10),
        Expanded(
          child: Text([session.info.model, frontName(session)].where((s) => s.isNotEmpty).join(' · '),
              style: Chassis.glassMeta.copyWith(color: Chassis.onGlass, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.session, required this.mirror});
  final Session session;
  final Mirror mirror;

  @override
  Widget build(BuildContext context) {
    final front = frontName(session);
    final why = session.phase == Phase.reconnecting
        ? 'Đang nối lại với TV'
        : !mirror.on
            ? 'Hình TV đang ẩn'
            : session.frameProblem.value.isNotEmpty
                ? 'TV không cho chụp màn hình này'
                : 'Đang lấy hình TV';
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Flexible(
            child: Text(front.isEmpty ? session.info.model : front,
                style: Chassis.windowTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 10),
          Lamp(lit: session.connected, blinking: session.busy || !session.connected),
        ]),
        const SizedBox(height: 3),
        Text([if (front.isNotEmpty) session.info.model, why].join(' · '),
            style: Chassis.glassMeta, maxLines: 2, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: 32,
                height: 32,
                decoration:
                    const BoxDecoration(color: Color(0xB323292E), borderRadius: BorderRadius.all(Round.icon)),
                child: Icon(icon, size: 19, color: Chassis.onGlassSoft),
              ),
            ),
          ),
        ),
      );
}

/// The TV's picture on the whole screen, best with the phone on its side.
class FullScreenTv extends StatelessWidget {
  const FullScreenTv({super.key, required this.mirror});
  final Mirror mirror;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Chassis.glass,
        body: SafeArea(
          child: Stack(children: [
            Positioned.fill(child: TvGlass(mirror: mirror, every: const Duration(milliseconds: 500), live: true, full: true)),
            Positioned(
                left: 0, top: 0, child: _GlassButton(Icons.close_rounded, 'Đóng', () => Navigator.pop(context))),
          ]),
        ),
      );
}
