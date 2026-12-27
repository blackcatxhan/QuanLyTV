import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../store.dart';
import '../../tv/extras.dart' as extras;
import '../../tv/guard.dart' show launcher;
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/layout.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';
import 'apps_page.dart' show AppIcon;

class CustomisePage extends StatefulWidget {
  const CustomisePage({super.key});

  @override
  State<CustomisePage> createState() => _CustomisePageState();
}

class _CustomisePageState extends State<CustomisePage> {
  final _dns = TextEditingController();
  extras.TvSettings? _settings;
  double _volume = 0;
  int? _timeout;
  String _mode = '';
  DateTime? _sleepAt;
  List<String>? _dock;
  bool _noLauncher = false;
  List<String> _themes = [];

  Session get _session => SessionScope.read(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _dns.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final session = _session;
    final themes = await session.library.themes();
    if (!mounted) return;
    setState(() => _themes = themes);
    final settings = await session.act(extras.settings);
    if (settings != null && mounted) {
      setState(() {
        _settings = settings;
        _volume = (settings.volume ?? 0).toDouble();
        _timeout = settings.timeout;
        _mode = const {'off', 'hostname'}.contains(settings.dnsMode) ? settings.dnsMode : 'opportunistic';
        _dns.text = settings.dnsHost;
      });
    }
    await _loadTimer();
    if (!mounted) return;
    // A TV without this launcher is normal, so it is explained in place and not as an error.
    final installed = session.apps.isEmpty || session.apps.any((app) => app.package == launcher);
    if (!installed) return setState(() => _noLauncher = true);
    final dock = await session.act(extras.dock);
    if (mounted) setState(() => dock == null ? _noLauncher = true : _dock = dock);
  }

  Future<void> _loadTimer() async {
    final left = await _session.act(extras.sleepTimer);
    if (mounted) setState(() => _sleepAt = left == null ? null : DateTime.now().add(left));
  }

  Future<void> _setTimer(int minutes) async {
    await _session.tell((tv) => extras.setSleepTimer(tv, minutes), done: minutes == 0 ? 'Đã tắt hẹn giờ' : 'Đã hẹn giờ');
    // The TV starts the countdown a moment after it is told to.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) await _loadTimer();
  }

  Future<void> _applyDns() => _session.tell((tv) => extras.setDns(tv, _mode, _dns.text.trim()), done: 'Đã đổi DNS');

  Future<void> _addToDock() async {
    final session = _session, dock = _dock!;
    final free = {
      for (final app in session.apps)
        if (!app.disabled && app.package != launcher && !dock.contains(app.package)) app.package: session.nameOf(app.package)
    };
    if (free.isEmpty) return session.say('Mọi ứng dụng đã ở trong dock.');
    final picked = await choose(context, title: 'Thêm vào dock', options: free);
    if (picked != null && mounted) setState(() => dock.add(picked));
  }

  Future<void> _theme(String name) async {
    if (await confirm(context,
        title: 'Đổi sang $name?',
        text: 'Màn hình chính của TV khởi động lại với giao diện mới. Hình nền đang dùng được thay, dock giữ nguyên.',
        yes: 'Áp dụng')) {
      _session.applyTheme(name);
    }
  }

  Future<void> _reset() async {
    if (await confirm(context,
        title: 'Về giao diện gốc?',
        text: 'Xóa theme và hình nền hiện tại trên TV. Dock giữ nguyên.',
        yes: 'Về giao diện gốc')) {
      _session.resetTheme();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    final on = session.connected;
    final sleepAt = _sleepAt;
    final max = _settings?.maxVolume;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TwoUp(first: [
      SectionStamp('Âm lượng', trail: max == null ? null : GlassChip('${_volume.round()} / $max')),
      if (max != null && max > 0)
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 6,
            activeTrackColor: Chassis.glass,
            inactiveTrackColor: c.keylineDark,
            thumbColor: c.plateTop,
            overlayColor: Colors.transparent,
            thumbShape: _MetalThumb(c),
            trackShape: const RoundedRectSliderTrackShape(),
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Slider(
            value: _volume.clamp(0, max.toDouble()),
            max: max.toDouble(),
            divisions: max,
            label: 'Âm lượng',
            semanticFormatterCallback: (v) => 'Âm lượng ${v.round()}',
            onChanged: on ? (v) => setState(() => _volume = v) : null,
            onChangeEnd: (v) => session.tell((tv) => extras.setVolume(tv, v.round())),
          ),
        )
      else
        Note(_settings == null ? 'Đang đọc cài đặt của TV.' : 'TV này không cho đọc âm lượng. Dùng phím âm lượng ở mục Điều khiển.'),
      const SectionStamp('Màn hình và giấc ngủ'),
      ChoiceRow<int>(
        title: 'Trình bảo vệ màn hình sau',
        value: _timeout,
        options: const {
          60000: '1 phút', 300000: '5 phút', 900000: '15 phút', 1800000: '30 phút', 3600000: '1 giờ', //
          2147483647: 'Không bao giờ',
        },
        onChanged: on
            ? (v) async {
                if (await session.tell((tv) => extras.setTimeout(tv, v), done: 'Đã đổi') && mounted) {
                  setState(() => _timeout = v);
                }
              }
            : null,
      ),
      const SizedBox(height: Gap.plate),
      ChoiceRow<int>(
        title: 'Hẹn giờ cho TV ngủ',
        detail: sleepAt == null
            ? 'Chạy trên TV, đóng ứng dụng vẫn chạy'
            : 'TV sẽ ngủ lúc ${TimeOfDay.fromDateTime(sleepAt).format(context)}',
        value: sleepAt == null ? 0 : null,
        unknown: 'Đang hẹn',
        options: const {0: 'Tắt', 15: '15 phút', 30: '30 phút', 60: '1 giờ', 90: '90 phút', 120: '2 giờ'},
        onChanged: on ? _setTimer : null,
      ),
      const SectionStamp('DNS chặn quảng cáo'),
      ChoiceRow<String>(
        title: 'Private DNS',
        detail: 'Cho mọi ứng dụng trên TV, Android 9 trở lên',
        value: _mode,
        options: const {'opportunistic': 'Tự động', 'off': 'Tắt', 'hostname': 'Tự chọn'},
        onChanged: on
            ? (v) {
                setState(() => _mode = v);
                if (v != 'hostname') _applyDns();
              }
            : null,
      ),
      if (_mode == 'hostname') ...[
        const SizedBox(height: Gap.plate),
        Row(children: [
          Expanded(
            child: Slot(
                controller: _dns, hint: 'dns.adguard-dns.com', keyboard: TextInputType.url, onSubmitted: (_) => _applyDns()),
          ),
          const SizedBox(width: Gap.plate),
          SmallKey('Áp dụng', onTap: on ? _applyDns : null),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final host in const ['dns.adguard-dns.com', 'family.adguard-dns.com', 'dns.google', 'one.one.one.one'])
            SmallKey(host, onTap: () => setState(() => _dns.text = host)),
        ]),
      ],
      const Note('Nếu TV mất mạng sau khi đổi, chọn lại Tự động.'),
      ], second: [
      const SectionStamp('Dock của màn hình chính'),
      if (_noLauncher)
        const Note('TV này chưa cài launcher TV Home, nên không đổi được dock và giao diện.')
      else if (_dock case final dock?) ...[
        for (final (i, package) in dock.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PlateRow(
              title: session.nameOf(package),
              detail: 'Ô ${i + 1}',
              lead: AppIcon(package),
              trail: Row(mainAxisSize: MainAxisSize.min, children: [
                SmallKey('Đưa ${session.nameOf(package)} sang trái',
                    icon: Icons.arrow_upward_rounded,
                    iconOnly: true,
                    onTap: i == 0 ? null : () => setState(() => dock.insert(i - 1, dock.removeAt(i)))),
                const SizedBox(width: 6),
                SmallKey('Bỏ ${session.nameOf(package)} khỏi dock',
                    icon: Icons.close_rounded, iconOnly: true, onTap: () => setState(() => dock.removeAt(i))),
              ]),
            ),
          ),
        if (dock.isEmpty) const Note('Chưa đặt riêng: TV đang dùng dock mặc định.'),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: ActionBar('Thêm', lamp: false, onTap: on && dock.length < 8 ? _addToDock : null)),
          const SizedBox(width: Gap.plate),
          Expanded(
            child: ActionBar('Lưu dock',
                onTap: on && dock.isNotEmpty
                    ? () => session.tell((tv) => extras.setDock(tv, List.of(dock)), done: 'Đã lưu dock')
                    : null),
          ),
        ]),
        const Note('Tối đa 8 ứng dụng, ô 1 ở ngoài cùng bên trái. Nếu bạn đã tự sắp xếp trên TV, sắp xếp đó có '
            'thể được ưu tiên.'),
      ] else
        const Note('Đang đọc dock từ TV.'),
      ]),
      if (!_noLauncher && _dock != null) ...[
        SectionStamp('Giao diện TV Home', trail: SmallKey('Về gốc', onTap: on ? _reset : null)),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: _themes.length,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.26),
          itemBuilder: (context, i) => Plate(
            label: 'Giao diện ${_themes[i]}',
            padding: const EdgeInsets.all(5),
            onTap: on ? () => _theme(_themes[i]) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.all(Round.key),
                  child: Image.asset(Library.picture(_themes[i]),
                      fit: BoxFit.cover,
                      cacheWidth: 440,
                      errorBuilder: (_, _, _) => const ColoredBox(color: Chassis.glass)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 5, 5, 2),
                child: Text(_themes[i],
                    style: c.keyGlyph.copyWith(fontSize: 14), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }
}

/// The volume knob: a small machined cap.
class _MetalThumb extends SliderComponentShape {
  const _MetalThumb(this.c);
  final Chassis c;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(26, 34);

  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    final cap = RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: 24, height: 32), Round.key);
    context.canvas
      ..drawRRect(cap.shift(const Offset(0, 1)), Paint()..color = Chassis.shadow)
      ..drawRRect(
          cap,
          Paint()
            ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c.plateTop, c.plateBottom]).createShader(cap.outerRect))
      ..drawRRect(cap, Paint()
        ..style = PaintingStyle.stroke
        ..color = c.groove)
      ..drawLine(center.translate(0, -8), center.translate(0, 8), Paint()
        ..color = c.ink
        ..strokeWidth = 2);
  }
}
