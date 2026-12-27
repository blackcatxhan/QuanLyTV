import 'package:material_ui/material_ui.dart';

import '../parts/controls.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';
import '../tv_glass.dart';

class ScreenPage extends StatefulWidget {
  const ScreenPage({super.key, required this.mirror});
  final Mirror mirror;

  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> {
  int _seconds = 20;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final ready = session.connected && !session.busy;
    return ListenableBuilder(
      listenable: widget.mirror,
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 8),
        ActionBar('Chụp và lưu', lamp: false, onTap: ready ? session.savePicture : null),
        const SizedBox(height: Gap.plate),
        SwitchRow('Xem trực tiếp',
            detail: 'Ảnh chụp liên tiếp, không có tiếng',
            value: widget.mirror.on,
            onChanged: (on) => widget.mirror.on = on),
        const SizedBox(height: Gap.plate),
        SwitchRow('Chạm lên hình để điều khiển',
            detail: 'Ứng dụng chỉ nhận phím hướng sẽ không phản hồi',
            value: widget.mirror.touch,
            onChanged: (on) => widget.mirror.touch = on),
        const SectionStamp('Quay màn hình'),
        Segments(
            options: const {10: '10 giây', 20: '20 giây', 30: '30 giây', 60: '60 giây'},
            value: _seconds,
            onChanged: (value) => setState(() => _seconds = value)),
        const SizedBox(height: Gap.plate),
        ActionBar('Quay $_seconds giây', onTap: ready ? () => session.record(_seconds) : null),
        const Note('Video không có tiếng. TV hình, HDMI và một số ứng dụng phim chặn chụp và quay.'),
      ]),
    );
  }
}
