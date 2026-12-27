import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:share_plus/share_plus.dart';

import '../session.dart';
import 'pages/apps_page.dart';
import 'pages/connect_page.dart';
import 'pages/customise_page.dart';
import 'pages/files_page.dart';
import 'pages/more_page.dart';
import 'pages/remote_page.dart';
import 'pages/screen_page.dart';
import 'pages/tune_page.dart';
import 'parts/controls.dart';
import 'parts/surfaces.dart';
import 'scope.dart';
import 'theme.dart';
import 'tv_glass.dart';

enum Section {
  remote('Điều khiển'),
  screen('Màn hình'),
  apps('Ứng dụng'),
  more('Thêm');

  const Section(this.label);
  final String label;
}

/// From this width the glass stays on the left and the section fills the right.
const wideFrom = 720.0;

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final _mirror = Mirror();
  final _scroll = ScrollController();
  Section _section = Section.remote;
  Drawer? _drawer;

  @override
  void dispose() {
    _mirror.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(Section section, [Drawer? drawer]) {
    FocusScope.of(context).unfocus();
    setState(() {
      _section = section;
      _drawer = drawer;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _expand() => Navigator.of(context)
      .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => FullScreenTv(mirror: _mirror)));

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final inside = session.connected || session.phase == Phase.reconnecting;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
      child: PopScope(
        canPop: !inside || (_section == Section.remote && _drawer == null),
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _drawer != null ? _go(Section.more) : _go(Section.remote);
        },
        child: Scaffold(
          body: Faceplate(
            child: SafeArea(
              bottom: false,
              child: Stack(children: [
                Column(children: [
                  Expanded(
                    child: !inside
                        ? const ConnectPage()
                        : LayoutBuilder(
                            builder: (context, box) => box.maxWidth >= wideFrom ? _wide(session, box) : _phone(box)),
                  ),
                  const JobCard(),
                ]),
                const Positioned(left: 0, right: 0, top: 0, child: Toasts()),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget get _knobs => Row(children: [
        for (final section in Section.values)
          Expanded(
              child: SectionKnob(
                  label: section.label, selected: section == _section, onTap: () => _go(section))),
      ]);

  Duration get _every => Duration(milliseconds: _section == Section.screen ? 600 : 2500);

  /// The other pages are about something else, and video keeps a small TV busier than a picture now and then.
  bool get _live => _section == Section.screen || _section == Section.remote;

  Widget get _page => KeyedSubtree(
        key: ValueKey((_section, _drawer)),
        child: switch ((_section, _drawer)) {
          (Section.remote, _) => const RemotePage(),
          (Section.screen, _) => ScreenPage(mirror: _mirror),
          (Section.apps, _) => const AppsPage(),
          (Section.more, null) => MorePage(onOpen: (drawer) => _go(Section.more, drawer)),
          (Section.more, Drawer.overview) => const OverviewPage(),
          (Section.more, Drawer.tune) => const TunePage(),
          (Section.more, Drawer.files) => const FilesPage(),
          (Section.more, Drawer.customise) => const CustomisePage(),
          (Section.more, Drawer.tools) => const ToolsPage(),
        },
      );

  Widget _drawerBar(Drawer drawer) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SmallKey('Quay lại mục Thêm',
              icon: Icons.arrow_back_rounded, iconOnly: true, onTap: () => _go(Section.more)),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(drawer.title,
                  textAlign: TextAlign.center, style: Chassis.of(context).plateTitle),
            ),
          ),
          const SizedBox(width: 46),
        ]),
      );

  EdgeInsets get _bottom => EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom);

  /// Glass, then the knobs, which stay in reach while the page scrolls under them.
  Widget _phone(BoxConstraints box) {
    final c = Chassis.of(context);
    final knobs = 6 * 2 + 6 + 38 + MediaQuery.textScalerOf(context).scale(11.5) * 1.3 + 14;
    // A short phone keeps the D-pad on the first screen by giving the glass less height.
    final glassWidth = ((box.maxHeight * .3) * 16 / 9).clamp(220.0, box.maxWidth - 28);
    return CustomScrollView(controller: _scroll, slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Gap.margin, 10, Gap.margin, 0),
        sliver: SliverToBoxAdapter(
          child: _drawer == Drawer.overview
              ? const GaugeGlass()
              : Center(
                  child: SizedBox(
                    width: _section == Section.screen ? null : glassWidth,
                    child: TvGlass(mirror: _mirror, every: _every, live: _live, onExpand: _expand),
                  ),
                ),
        ),
      ),
      SliverPersistentHeader(
        pinned: true,
        delegate: _KnobBar(height: knobs.ceilToDouble(), color: c.faceTop, edge: c.keylineDark, child: _knobs),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.margin) + _bottom,
        sliver: SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_drawer case final drawer?) _drawerBar(drawer),
                _page,
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _wide(Session session, BoxConstraints box) {
    final c = Chassis.of(context);
    final left = _section == Section.screen ? .58 : (box.maxWidth > 1000 ? .52 : .47);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: box.maxWidth * left,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0) + _bottom,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TvGlass(mirror: _mirror, every: _every, live: _live, onExpand: _expand),
            const SizedBox(height: 14),
            _knobs,
            const SizedBox(height: 14),
            const GaugePlates(),
          ]),
        ),
      ),
      VerticalDivider(width: 1, thickness: 1, color: c.keylineDark),
      Expanded(
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0) + _bottom,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_drawer case final drawer?) _drawerBar(drawer),
                _page,
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _KnobBar extends SliverPersistentHeaderDelegate {
  const _KnobBar({required this.height, required this.color, required this.edge, required this.child});
  final double height;
  final Color color, edge;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // overlapsContent stays false here: it is about slivers above this one, not the page passing below.
    final stuck = shrinkOffset > 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: stuck ? color : null,
        border: stuck ? Border(bottom: BorderSide(color: edge)) : null,
      ),
      child: SizedBox.expand(child: Padding(padding: const EdgeInsets.fromLTRB(6, 7, 6, 7), child: child)),
    );
  }

  @override
  bool shouldRebuild(_KnobBar old) => true;
}

/// The long job in progress, or how the last one ended.
class JobCard extends StatelessWidget {
  const JobCard({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final job = session.job;
    final c = Chassis.of(context);
    if (job == null) return const SizedBox.shrink();
    final running = job.state == JobState.running;
    final title = switch (job.state) {
      JobState.done => job.did,
      JobState.failed => 'Không thành công',
      _ when job.percent != null => '${job.stage.isEmpty ? job.doing : job.stage} ${job.percent} %',
      _ => job.stage.isEmpty ? job.doing : job.stage,
    };
    final more = session.waiting.length;
    final detail = [
      job.state == JobState.failed || job.message.isEmpty ? job.name : '${job.name} · ${job.message}',
      if (job.state == JobState.failed) job.message,
      if (more > 0) 'còn $more việc chờ',
    ].join('\n');
    return Semantics(
      liveRegion: !running,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.plateTop, c.plateBottom]),
          border: Border(top: BorderSide(color: c.keylineDark)),
        ),
        padding: EdgeInsets.fromLTRB(16, 11, 12, 11 + MediaQuery.paddingOf(context).bottom),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Row(children: [
              Lamp(lit: false, blinking: running, size: 9),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: c.keyGlyph, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(detail, style: c.meta, maxLines: 4, overflow: TextOverflow.ellipsis),
                  if (running && job.percent != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: Container(
                        height: 6,
                        decoration:
                            BoxDecoration(color: c.keylineDark, borderRadius: const BorderRadius.all(Round.segment)),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: job.percent! / 100,
                          child: const DecoratedBox(
                              decoration:
                                  BoxDecoration(color: Chassis.glass, borderRadius: BorderRadius.all(Round.segment)),
                              child: SizedBox.expand()),
                        ),
                      ),
                    ),
                ]),
              ),
              if (job.file case final file? when !running) ...[
                const SizedBox(width: 8),
                Builder(
                  builder: (context) => SmallKey('Chia sẻ',
                      icon: Icons.ios_share_rounded, iconOnly: true, onTap: () => _share(context, file)),
                ),
              ],
              if (!running) ...[
                const SizedBox(width: 8),
                SmallKey('Đóng', icon: Icons.close_rounded, iconOnly: true, onTap: session.dismissJob),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _share(BuildContext context, String path) async {
    // An iPad shows the sheet as a popover and needs to know what it points at.
    final box = context.findRenderObject() as RenderBox?;
    final session = SessionScope.read(context);
    try {
      await SharePlus.instance.share(ShareParams(
          files: [XFile(path)], sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size));
    } on Exception {
      session.say('Không mở được bảng chia sẻ.', bad: true);
    }
  }
}

/// Short answers to quick actions, on a strip of glass at the top.
class Toasts extends StatefulWidget {
  const Toasts({super.key});

  @override
  State<Toasts> createState() => _ToastsState();
}

class _ToastsState extends State<Toasts> {
  StreamSubscription<Notice>? _listening;
  Timer? _hide;
  Notice? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listening ??= SessionScope.read(context).notices.listen((notice) {
      if (!mounted) return;
      setState(() => _shown = notice);
      _hide?.cancel();
      _hide = Timer(Duration(seconds: notice.bad ? 6 : 2), () {
        if (mounted) setState(() => _shown = null);
      });
    });
  }

  @override
  void dispose() {
    _listening?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notice = _shown;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      child: notice == null
          ? const SizedBox.shrink()
          : Align(
              key: ValueKey(notice),
              alignment: Alignment.topCenter,
              heightFactor: 1,
              child: GestureDetector(
                onTap: () => setState(() => _shown = null),
                child: Semantics(
                  liveRegion: true,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    constraints: const BoxConstraints(maxWidth: 480),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(
                      color: Chassis.glass,
                      borderRadius: const BorderRadius.all(Round.plate),
                      border: Border.all(color: Chassis.unlit),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(notice.bad ? Icons.error_outline_rounded : Icons.check_rounded,
                          size: 19, color: Chassis.onGlass),
                      const SizedBox(width: 10),
                      Flexible(child: Text(notice.text, style: Chassis.chip.copyWith(height: 1.35))),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}
