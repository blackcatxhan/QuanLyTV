import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../tv/guard.dart' as guard;
import '../../tv/names.dart';
import '../../tv/ops.dart' as ops;
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';

/// Let the person pick files and hand each one on as a stream, so a large APK never sits in memory.
Future<void> pickFiles(BuildContext context,
    void Function(String name, int size, Stream<List<int>> Function() open) use) async {
  final session = SessionScope.read(context);
  try {
    for (final file in await FilePicker.pickFiles()) {
      final size = await file.length();
      if (size == null) {
        session.say('Không đọc được ${file.name}.', bad: true);
      } else {
        use(file.name, size, file.readAsByteStream);
      }
    }
  } on Exception {
    session.say('Không mở được trình chọn tệp.', bad: true);
  }
}

enum _Sort { name, size, ram }

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});

  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  final _search = TextEditingController();
  bool _off = false;
  _Sort _sort = _Sort.name;
  bool _measuring = false;
  List<String> _systemOff = [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Session get _session => SessionScope.read(context);

  Future<void> _loadOff() async {
    final all = await _session.act(guard.disabled);
    if (all != null && mounted) setState(() => _systemOff = all);
  }

  Future<void> _sortBy(_Sort by) async {
    setState(() => _sort = by);
    if (by == _Sort.name || _session.usage.isNotEmpty) return;
    setState(() => _measuring = true);
    await _session.loadUsage();
    if (mounted) setState(() => _measuring = false);
  }

  Future<void> _link() async {
    final session = _session;
    final link = await askText(context,
        title: 'Cài từ link',
        text: 'Dán liên kết trực tiếp tới tệp .apk. Chỉ dùng nguồn bạn tin cậy.',
        yes: 'Tải và cài',
        hint: 'https://',
        keyboard: TextInputType.url);
    if (link != null) session.installLink(link);
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final wanted = fold(_search.text.trim());
    bool matches(String package) => fold('$package ${session.nameOf(package)}').contains(wanted);
    int used(ops.TvApp app) =>
        (_sort == _Sort.size ? session.usage[app.package]?.size : session.usage[app.package]?.ram) ?? 0;
    final apps = session.apps.where((app) => app.disabled == _off && matches(app.package)).toList()
      ..sort((a, b) {
        final by = _sort == _Sort.name ? 0 : used(b).compareTo(used(a));
        return by != 0 ? by : fold(session.nameOf(a.package)).compareTo(fold(session.nameOf(b.package)));
      });
    final system = _off
        ? _systemOff.where((p) => matches(p) && !session.apps.any((app) => app.package == p)).toList()
        : const <String>[];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: ActionBar('Cài APK',
              onTap: session.connected ? () => pickFiles(context, session.installFile) : null),
        ),
        const SizedBox(width: Gap.plate),
        SmallKey('Từ link', icon: Icons.link_rounded, onTap: session.connected ? _link : null),
      ]),
      const SizedBox(height: Gap.plate),
      Slot(controller: _search, hint: 'Tìm ứng dụng', icon: Icons.search_rounded, onChanged: (_) => setState(() {})),
      const SizedBox(height: Gap.plate),
      Segments(
          options: const {false: 'Đã cài', true: 'Đang tắt'},
          value: _off,
          onChanged: (off) {
            setState(() => _off = off);
            if (off) _loadOff();
          }),
      SectionStamp('${apps.length + system.length} ứng dụng',
          trail: SmallKey(
              _measuring
                  ? 'Đang đọc'
                  : switch (_sort) { _Sort.name => 'Theo tên', _Sort.size => 'Theo dung lượng', _Sort.ram => 'Theo RAM' },
              icon: Icons.swap_vert_rounded,
              onTap: _measuring
                  ? null
                  : () async {
                      final by = await choose(context,
                          title: 'Xếp theo',
                          current: _sort,
                          options: const {_Sort.name: 'Tên', _Sort.size: 'Dung lượng', _Sort.ram: 'RAM đang dùng'});
                      if (by != null) await _sortBy(by);
                    })),
      for (final app in apps)
        Padding(padding: const EdgeInsets.only(bottom: Gap.plate), child: _AppRow(app: app)),
      for (final package in system)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.plate),
          child: PlateRow(
              title: session.nameOf(package),
              detail: package,
              trail: const GlassChip('Bật lại'),
              onTap: () => _enableSystem(package)),
        ),
      if (apps.isEmpty && system.isEmpty)
        Note(wanted.isNotEmpty
            ? 'Không có ứng dụng nào khớp.'
            : _off
                ? 'Không có ứng dụng nào đang tắt.'
                : 'Đang đọc danh sách ứng dụng từ TV.'),
    ]);
  }

  Future<void> _enableSystem(String package) async {
    if (!await confirm(context,
        title: 'Bật lại ${_session.nameOf(package)}?',
        text: 'Gói của hãng ($package) đã được tắt trước đó. Bật lại có thể làm quảng cáo hoặc màn hình '
            'chính cũ xuất hiện.',
        yes: 'Bật lại')) {
      return;
    }
    if (await _session.tell((tv) => ops.enable(tv, package), done: 'Đã bật lại', refreshApps: true)) await _loadOff();
  }
}

class AppIcon extends StatelessWidget {
  const AppIcon(this.package, {super.key, this.size = 40});
  final String package;
  final double size;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    final letter = Center(
        child: Text(session.nameOf(package).characters.first, style: c.plateTitle.copyWith(color: c.secondary)));
    final icon = session.details[package]?.icon;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: icon == null || icon.isEmpty
            ? DecoratedBox(
                decoration: BoxDecoration(
                    color: c.faceBottom,
                    border: Border.all(color: c.keylineDark),
                    borderRadius: const BorderRadius.all(Round.icon)),
                child: letter)
            : Image.memory(icon, gaplessPlayback: true, errorBuilder: (_, _, _) => letter),
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({required this.app});
  final ops.TvApp app;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final p = app.package;
    final open = session.info.front == p;
    final use = session.usage[p];
    final detail = [
      if (open) 'Đang mở',
      if (use != null && use.size > 0) formatBytes(use.size),
      if (use != null && use.ram > 0) 'RAM ${formatBytes(use.ram)}',
    ];
    return PlateRow(
      title: session.nameOf(p),
      detail: detail.isEmpty ? p : detail.join(' · '),
      lead: AppIcon(p),
      trail: Row(mainAxisSize: MainAxisSize.min, children: [
        if (open) const Padding(padding: EdgeInsets.only(right: 10), child: Lamp(lit: true, size: 8)),
        if (app.disabled)
          SmallKey('Bật lại', onTap: () => _enable(session))
        else
          SmallKey('Mở', onTap: () => _launch(session)),
      ]),
      onTap: () => _actions(context, session),
    );
  }

  void _launch(Session session) => session.tell((tv) => ops.launch(tv, app.package),
      done: 'Đã mở ${session.nameOf(app.package)}', refreshApps: true);
  void _enable(Session session) => session.tell((tv) => ops.enable(tv, app.package),
      done: 'Đã bật ${session.nameOf(app.package)}', refreshApps: true);

  void _actions(BuildContext context, Session session) {
    final p = app.package, name = session.nameOf(p);
    final version = session.details[p]?.version ?? '';

    Widget row(BuildContext panel, String title, String detail, VoidCallback act) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: PlateRow(
              title: title,
              detail: detail,
              detailLines: 2,
              onTap: () {
                Navigator.pop(panel);
                act();
              }),
        );
    Future<void> sure(String title, String text, String yes, void Function() act) async {
      if (await confirm(context, title: title, text: text, yes: yes)) act();
    }

    openPanel<void>(context, title: name, builder: (panel) {
      final c = Chassis.of(panel);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text([p, if (version.isNotEmpty) 'phiên bản $version'].join(' · '), style: c.meta),
        const SizedBox(height: 14),
        if (app.disabled)
          row(panel, 'Bật lại', 'Ứng dụng hiện lại trên TV', () => _enable(session))
        else
          row(panel, 'Mở trên TV', '', () => _launch(session)),
        if (!app.disabled && p != guard.launcher)
          row(panel, 'Buộc dừng', 'Dùng khi ứng dụng bị treo',
              () => session.tell((tv) => ops.forceStop(tv, p), done: 'Đã dừng $name', refreshApps: true)),
        row(panel, 'Sao lưu APK', 'Lưu tệp cài đặt về thiết bị này', () => session.backup(p)),
        if (app.removable) ...[
          if (!app.disabled)
            row(panel, 'Tắt', 'Ẩn khỏi TV, giữ dữ liệu', () => sure(
                'Tắt $name?', 'Ứng dụng biến mất khỏi TV cho tới khi bạn bật lại. Dữ liệu được giữ.', 'Tắt ứng dụng',
                () => session.tell((tv) => ops.disable(tv, p), done: 'Đã tắt $name', refreshApps: true))),
          row(panel, 'Xóa dữ liệu', 'Mất đăng nhập và cài đặt', () => sure(
              'Xóa dữ liệu của $name?', 'Mất đăng nhập và cài đặt của ứng dụng này. Không hoàn tác được.', 'Xóa dữ liệu',
              () => session.tell((tv) => ops.clearData(tv, p), done: 'Đã xóa dữ liệu $name', refreshApps: true))),
          row(panel, 'Gỡ', 'Xóa ứng dụng khỏi TV', () => sure(
              'Gỡ $name?', 'Ứng dụng và dữ liệu của nó bị xóa khỏi TV. Không hoàn tác được.', 'Gỡ ứng dụng',
              () => session.uninstall(p))),
        ] else
          const Note('Ứng dụng này được bảo vệ, nên không tắt hay gỡ được từ đây.'),
      ]);
    });
  }
}
