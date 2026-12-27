import 'package:material_ui/material_ui.dart';

import '../../update.dart';
import '../../version.dart';
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';

/// The version in use, and the way to a newer one. On the first page and under Thêm.
class VersionRow extends StatelessWidget {
  const VersionRow({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = UpdateScope.of(context);
    final c = Chassis.of(context);
    return PlateRow(
      title: 'Phiên bản ${updater.version}',
      detail: updater.latest == null ? 'Kiểm tra bản mới' : 'Đã có bản ${updater.latest!.version}',
      lead: updater.available
          ? const Lamp(lit: true, size: 9)
          : Icon(Icons.system_update_alt_rounded, color: c.secondary),
      trail: updater.available
          ? const GlassChip('Cập nhật')
          : Icon(Icons.chevron_right_rounded, color: c.secondary),
      onTap: () {
        if (updater.state == UpdateState.idle) updater.check();
        openPanel<void>(context, title: 'Phiên bản và cập nhật', builder: (_) => const UpdatePanel());
      },
    );
  }
}

class UpdatePanel extends StatelessWidget {
  const UpdatePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = UpdateScope.of(context);
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    final latest = updater.latest;
    final (title, text) = switch (updater.state) {
      UpdateState.checking => ('Đang hỏi GitHub', ''),
      UpdateState.downloading => ('Đang tải ${updater.percent} %', 'Đừng đóng ứng dụng.'),
      UpdateState.installing => ('Đang cài', 'Làm theo hướng dẫn trên màn hình.'),
      UpdateState.handed => ('Đã tải xong', updater.message),
      UpdateState.failed => ('Chưa cập nhật được', updater.message),
      _ when latest != null => ('Đã có bản ${latest.version}', ''),
      UpdateState.current => ('Đang dùng bản mới nhất', ''),
      _ => ('Chưa kiểm tra', ''),
    };
    final using = 'Đang dùng ${updater.version}${appBuild.isEmpty ? '' : ' (bản dựng $appBuild)'}';
    // Closing the app in the middle would leave the TV with half of the work.
    final blocked = session.busy;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Semantics(liveRegion: true, child: Text(title, style: Chassis.windowTitle))),
            const SizedBox(width: 10),
            if (updater.working || latest != null) Lamp(lit: !updater.working, blinking: updater.working),
          ]),
          const SizedBox(height: 4),
          Text(using, style: Chassis.glassMeta),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(text, style: Chassis.glassMeta.copyWith(fontSize: 14, color: Chassis.onGlass)),
          ],
          if (updater.state == UpdateState.downloading) ...[
            const SizedBox(height: 12),
            Ladder(updater.percent / 100),
          ],
        ]),
      ),
      const SizedBox(height: Gap.plate),
      if (latest != null) ...[
        ActionBar(latest.file == null ? 'Mở trang tải' : updater.installer.action,
            onTap: updater.working || blocked ? null : updater.update),
        Note(blocked ? 'Chờ việc đang chạy với TV xong rồi mới cập nhật.' : updater.installer.explains),
        if (latest.notes.isNotEmpty) ...[
          const SectionStamp('Có gì mới'),
          Text(latest.notes, style: c.body),
        ],
        if (latest.file != null) ...[
          const SizedBox(height: Gap.section),
          ActionBar('Mở trang tải', lamp: false, onTap: updater.openPage),
        ],
      ] else
        ActionBar('Kiểm tra bản mới', onTap: updater.working ? null : updater.check),
      const SizedBox(height: Gap.plate),
      SwitchRow('Tự kiểm tra mỗi ngày',
          detail: 'Hỏi GitHub khi mở ứng dụng, không gửi gì về TV của bạn',
          value: updater.auto,
          onChanged: updater.setAuto),
    ]);
  }
}
