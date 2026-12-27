import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../store.dart';
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';
import 'update_panel.dart';

/// Finding the TV. Shown until one is connected.
class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  final _address = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _connect(Session session, String host, [String? serial]) {
    FocusScope.of(context).unfocus();
    session.connect(host, serial: serial);
  }

  Future<void> _forget(Session session, SavedTv tv) async {
    if (await confirm(context,
        title: 'Quên ${tv.model.isEmpty ? tv.host : tv.model}?',
        text: 'TV này không còn trong danh sách. Trên TV không có gì thay đổi, và bạn vẫn tìm lại được.',
        yes: 'Quên TV')) {
      await session.forget(tv);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final trying = session.phase == Phase.connecting || session.phase == Phase.askAllow;
    final fresh = session.found.where((host) => !session.saved.any((tv) => tv.host == host)).toList();

    final (title, text) = switch (session.phase) {
      Phase.askAllow => ('Hãy nhìn lên TV', 'Chọn Cho phép trong khung vừa hiện trên TV. Nên chọn cả Luôn cho phép.'),
      Phase.connecting => ('Đang kết nối', session.host),
      _ when session.scanning => ('Đang tìm TV', 'Dò các thiết bị trong mạng nhà'),
      _ when session.error.isNotEmpty => ('Chưa kết nối', session.error),
      _ => ('Chưa kết nối', 'Bật TV, rồi tìm TV trong cùng mạng Wi-Fi.'),
    };

    final glass = Glass(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 92),
        child: Column(
            mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Semantics(liveRegion: true, child: Text(title, style: Chassis.windowTitle))),
            const SizedBox(width: 10),
            if (trying || session.scanning) const Lamp(lit: false, blinking: true),
          ]),
          const SizedBox(height: 5),
          Text(text, style: Chassis.glassMeta.copyWith(fontSize: 14)),
        ]),
      ),
    );

    final controls = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (trying)
        ActionBar('Dừng kết nối', lamp: false, onTap: session.disconnect)
      else
        ActionBar(session.scanning ? 'Đang tìm TV' : 'Tìm TV', onTap: session.scanning ? null : session.search),
      if (session.saved.isNotEmpty) ...[
        const SectionStamp('TV đã dùng'),
        for (final tv in session.saved)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.plate),
            child: PlateRow(
              title: tv.model.isEmpty ? 'Android TV' : tv.model,
              detail: tv.host,
              onTap: trying ? null : () => _connect(session, tv.host, tv.serial),
              trail: SmallKey('Quên TV này',
                  icon: Icons.close_rounded, iconOnly: true, onTap: trying ? null : () => _forget(session, tv)),
            ),
          ),
      ],
      if (fresh.isNotEmpty) ...[
        const SectionStamp('Tìm thấy trong mạng'),
        for (final host in fresh)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.plate),
            child: PlateRow(
                title: 'Android TV',
                detail: host,
                trail: const GlassChip('Kết nối'),
                onTap: trying ? null : () => _connect(session, host)),
          ),
      ] else if (session.scanned && !session.scanning)
        const Note('Không thấy TV nào. Kiểm tra TV đã bật gỡ lỗi mạng. Nếu máy vừa hỏi quyền mạng cục bộ, hãy '
            'cho phép rồi bấm tìm lại. TV cắm dây mạng và điện thoại dùng Wi-Fi đôi khi ở hai dải khác nhau nên '
            'không dò thấy — khi đó hãy nhập địa chỉ IP của TV ở dưới; lần sau ứng dụng tự nối lại.'),
      const SectionStamp('Nhập địa chỉ IP'),
      Row(children: [
        Expanded(
          child: Slot(
              controller: _address,
              hint: '192.168.1.50',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              formatters: const [DotsAndDigits()],
              action: TextInputAction.go,
              onSubmitted: (value) => _connect(session, value.replaceAll(',', '.'))),
        ),
        const SizedBox(width: Gap.plate),
        SmallKey('Kết nối',
            onTap: trying ? null : () => _connect(session, _address.text.replaceAll(',', '.'))),
      ]),
    ]);

    const steps = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionStamp('Chuẩn bị TV, chỉ làm một lần'),
      _Step(1, 'Mở Cài đặt, Giới thiệu, rồi bấm Bản dựng 7 lần.'),
      _Step(2, 'Trong Tùy chọn cho nhà phát triển, bật Gỡ lỗi qua mạng.'),
      _Step(3, 'Bấm Tìm TV ở đây, rồi chọn Cho phép trên TV.'),
      Note('Kết nối này không mã hóa. Chỉ dùng trong mạng nhà, và tắt gỡ lỗi trên TV khi xong việc.'),
      SizedBox(height: Gap.section),
      VersionRow(),
    ]);

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 600;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.margin, 12, Gap.margin, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1040 : 560),
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch, children: [glass, steps])),
                    const SizedBox(width: 24),
                    Expanded(child: controls),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    glass,
                    const SizedBox(height: Gap.section),
                    controls,
                    steps,
                  ]),
          ),
        ),
      );
    });
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Chassis.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 24, child: Text('$number', style: c.keyGlyph)),
        Expanded(child: Text(text, style: c.body)),
      ]),
    );
  }
}
