import 'package:material_ui/material_ui.dart';

import '../../tv/names.dart';
import '../../tv/ops.dart' as ops;
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/layout.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';
import 'update_panel.dart';

enum Drawer {
  overview('Tổng quan', 'Thông tin TV, bộ nhớ và RAM', Icons.monitor_heart_outlined),
  tune('Tối ưu TV', 'Tắt quảng cáo và gói thừa, hoàn tác được', Icons.auto_fix_high_outlined),
  files('Tệp trên TV', 'Chép lên, tải về, xóa', Icons.folder_outlined),
  customise('Tùy biến', 'Âm lượng, hẹn giờ, DNS, dock, giao diện', Icons.tune_rounded),
  tools('Công cụ', 'Cài đặt TV, khởi động lại, nhật ký', Icons.build_outlined);

  const Drawer(this.title, this.detail, this.icon);
  final String title, detail;
  final IconData icon;
}

class MorePage extends StatelessWidget {
  const MorePage({super.key, required this.onOpen});
  final ValueChanged<Drawer> onOpen;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      PlateGrid(children: [
        for (final drawer in Drawer.values)
          PlateRow(
            title: drawer.title,
            detail: drawer.detail,
            detailLines: 2,
            lead: Icon(drawer.icon, color: c.secondary),
            trail: Icon(Icons.chevron_right_rounded, color: c.secondary),
            onTap: () => onOpen(drawer),
          ),
      ]),
      const SectionStamp('Kết nối'),
      PlateRow(
        title: session.info.model.isEmpty ? 'TV của bạn' : session.info.model,
        detail: session.host,
        lead: Lamp(lit: session.connected, blinking: !session.connected, size: 9),
        trail: SmallKey('Đổi TV', onTap: session.disconnect),
      ),
      const SectionStamp('Ứng dụng này'),
      const VersionRow(),
    ]);
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  static String _uptime(int seconds) {
    final days = seconds ~/ 86400, hours = seconds % 86400 ~/ 3600, minutes = seconds % 3600 ~/ 60;
    return days > 0 ? '$days ngày $hours giờ' : '$hours giờ $minutes phút';
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final i = session.info;
    VoidCallback? press(String key) =>
        session.connected ? () => session.press(key) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      KeyBank([
        KeySpec('Về Home', icon: Icons.home_rounded, onTap: press('home')),
        KeySpec('Đánh thức', icon: Icons.wb_sunny_outlined, onTap: press('wake')),
        KeySpec('Cho ngủ', icon: Icons.bedtime_outlined, onTap: press('sleep')),
        KeySpec('Dọn RAM',
            icon: Icons.cleaning_services_outlined,
            onTap: session.connected
                ? () => session.tell(ops.freeMemory, done: 'Đã dọn ứng dụng nền', refreshApps: true)
                : null),
      ]),
      const SectionStamp('Thiết bị'),
      TwoUp(first: [
        _Fact('Kiểu máy', i.model),
        _Fact('Android', i.android.isEmpty ? '' : '${i.android} (SDK ${i.sdk})'),
        _Fact('Bo mạch', i.board),
      ], second: [
        _Fact('Độ phân giải', i.screen.replaceAll('x', ' × ')),
        _Fact('Địa chỉ', session.host),
        if (i.uptime case final uptime?) _Fact('Đã bật', _uptime(uptime)),
      ]),
    ]);
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.name, this.value);
  final String name, value;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    if (value.isEmpty) return const SizedBox.shrink();
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 11),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.keylineDark, width: .7))),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(name, style: c.body.copyWith(color: c.secondary))),
          const SizedBox(width: 16),
          Flexible(
              flex: 2,
              child: Text(value,
                  textAlign: TextAlign.end, style: c.keyGlyph, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
      ),
    );
  }
}

/// Memory and storage on the glass, for the overview on a phone.
class GaugeGlass extends StatelessWidget {
  const GaugeGlass({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final i = session.info;
    final used = i.ramUsed;
    String of(int? total, int? free) =>
        total == null || free == null ? 'chưa có số liệu' : '${formatBytes(total - free)} / ${formatBytes(total)}';
    return Glass(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(used == null ? '0' : '${(used * 100).round()}', style: Chassis.readout),
            const Text(' % RAM', style: Chassis.readoutUnit),
            const SizedBox(width: 10),
            Padding(padding: const EdgeInsets.only(bottom: 28), child: Lamp(lit: session.connected)),
          ]),
        ),
        const SizedBox(height: 4),
        Text(of(i.ramTotal, i.ramFree), style: Chassis.glassMeta),
        const SizedBox(height: 12),
        LadderChart(session.ram),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Flexible(child: Text('Bộ nhớ', style: Chassis.glassMeta)),
          Flexible(
              flex: 3, child: Text(of(i.diskTotal, i.diskFree), textAlign: TextAlign.end, style: Chassis.glassMeta)),
        ]),
        const SizedBox(height: 7),
        Ladder(i.diskUsed),
      ]),
    );
  }
}

/// The same two readings printed on the metal, for the tablet's left side, whose glass is the TV.
class GaugePlates extends StatelessWidget {
  const GaugePlates({super.key});

  @override
  Widget build(BuildContext context) {
    final i = SessionScope.of(context).info;
    String share(double? used) => used == null ? 'chưa rõ' : '${(used * 100).round()} %';
    String free(int? bytes) => bytes == null ? '' : 'còn ${formatBytes(bytes)}';
    return PlateGrid(minWidth: 160, children: [
      PlateRow(title: 'RAM', detail: free(i.ramFree), trail: GlassChip(share(i.ramUsed))),
      PlateRow(title: 'Bộ nhớ', detail: free(i.diskFree), trail: GlassChip(share(i.diskUsed))),
    ]);
  }
}

class ToolsPage extends StatefulWidget {
  const ToolsPage({super.key});

  @override
  State<ToolsPage> createState() => _ToolsPageState();
}

class _ToolsPageState extends State<ToolsPage> {
  String? _log;
  bool _loading = false;

  Future<void> _loadLog() async {
    setState(() => _loading = true);
    final log = await SessionScope.read(context).act(ops.log);
    if (mounted) {
      setState(() {
        _loading = false;
        if (log != null) _log = log.trim().isEmpty ? 'Không có lỗi nào.' : log.trim();
      });
    }
  }

  Future<void> _reboot() async {
    final session = SessionScope.read(context);
    if (await confirm(context,
        title: 'Khởi động lại TV?',
        text: 'Chương trình đang xem sẽ dừng. Kết nối lại sau khoảng một phút.',
        yes: 'Khởi động lại')) {
      await session.tell(ops.reboot, done: 'TV đang khởi động lại');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    Widget screen(String title, String name) => PlateRow(
        title: title,
        trail: Icon(Icons.tv_rounded, size: 20, color: c.secondary),
        onTap: session.connected
            ? () => session.tell((tv) => ops.openScreen(tv, name), done: 'Đã mở trên TV')
            : null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionStamp('Mở cài đặt trên TV'),
      PlateGrid(minWidth: 240, children: [
        screen('Cài đặt chung', 'settings'),
        screen('Wi-Fi', 'wifi'),
        screen('Ứng dụng', 'apps'),
        screen('Bộ nhớ', 'storage'),
        screen('Nhà phát triển', 'developer'),
      ]),
      const Note('Khi dùng xong, vào Nhà phát triển để tắt gỡ lỗi: kết nối này không được mã hóa.'),
      TwoUp(from: 480, first: [
        const SectionStamp('Nguồn'),
        ActionBar('Khởi động lại TV', lamp: false, onTap: session.connected ? _reboot : null),
      ], second: [
        const SectionStamp('Nhật ký lỗi của TV'),
        ActionBar(_loading ? 'Đang tải' : 'Tải nhật ký',
            lamp: false, onTap: session.connected && !_loading ? _loadLog : null),
      ]),
      if (_log case final log?)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SelectableText(log,
              style: c.meta.copyWith(fontSize: 12, fontFamily: 'monospace', fontFamilyFallback: const ['Menlo', 'Consolas'])),
        ),
    ]);
  }
}
