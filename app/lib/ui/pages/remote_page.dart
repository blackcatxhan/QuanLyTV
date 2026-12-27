import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../tv/ops.dart' as ops;
import '../parts/controls.dart';
import '../parts/layout.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';

class RemotePage extends StatefulWidget {
  const RemotePage({super.key});

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> {
  final _text = TextEditingController(), _link = TextEditingController();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyboard);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyboard);
    _text.dispose();
    _link.dispose();
    super.dispose();
  }

  Session get _session => SessionScope.read(context);
  Future<void> _press(String key) => _session.press(key);

  static final _keyboard = {
    LogicalKeyboardKey.arrowUp: 'up', LogicalKeyboardKey.arrowDown: 'down', //
    LogicalKeyboardKey.arrowLeft: 'left', LogicalKeyboardKey.arrowRight: 'right',
    LogicalKeyboardKey.enter: 'ok', LogicalKeyboardKey.backspace: 'back',
    LogicalKeyboardKey.escape: 'back', LogicalKeyboardKey.home: 'home',
  };

  /// A computer's or iPad's keyboard drives the TV, except while something is being typed here.
  bool _onKeyboard(KeyEvent event) {
    final key = _keyboard[event.logicalKey];
    if (key == null || event is KeyUpEvent || !mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != true || !_session.connected) return false;
    if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) return false;
    _press(key);
    return true;
  }

  Future<void> _send() async {
    if (await _session.tell((tv) => ops.typeText(tv, _text.text), done: 'Đã gõ lên TV')) _text.clear();
  }

  Future<void> _open() async {
    await _session.tell((tv) => ops.openUrl(tv, _link.text.trim()), done: 'Đã mở trên TV');
  }

  @override
  Widget build(BuildContext context) {
    final on = SessionScope.of(context).connected;
    KeySpec key(String label, String name, {IconData? icon, String? glyph, bool hold = false}) => KeySpec(label,
        icon: icon, glyph: glyph, onTap: on ? () => _press(name) : null, onHold: hold ? () => _press(name) : null);

    final move = [
      key('Quay lại', 'back', icon: Icons.arrow_back_rounded),
      key('Home', 'home', icon: Icons.home_rounded),
      key('Menu', 'menu', icon: Icons.menu_rounded),
    ];
    final volume = [
      key('Âm −', 'voldown', icon: Icons.volume_down_rounded, hold: true),
      key('Tắt tiếng', 'mute', icon: Icons.volume_off_rounded),
      key('Âm +', 'volup', icon: Icons.volume_up_rounded, hold: true),
    ];
    final power = key('Nguồn', 'power', icon: Icons.power_settings_new_rounded);
    final input = key('Nguồn vào', 'input', icon: Icons.input_rounded);
    Widget disc(double side) => SizedBox.square(
          dimension: side,
          child: DiscPad(
              enabled: on, onDirection: (direction) => _press(direction.name), onOk: () => _press('ok')),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, box) {
        final height = MediaQuery.sizeOf(context).height;
        // Beside the disc where there is no height to put the keys below it, or width to spare.
        if (box.maxWidth >= 600 || (isShort(context) && box.maxWidth >= 320)) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Row(children: [
                disc(min(264, box.maxWidth * .46)),
                SizedBox(width: box.maxWidth >= 600 ? 28 : 14),
                Expanded(
                  child: Column(children: [
                    KeyBank(move),
                    const SizedBox(height: 12),
                    KeyBank(volume),
                    const SizedBox(height: 12),
                    KeyBank([power, input]),
                  ]),
                ),
              ]),
            ),
          );
        }
        Widget row(List<KeySpec> three, KeySpec one) =>
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: KeyBank(three)),
              const SizedBox(width: Gap.bank),
              Expanded(child: KeyBank([one])),
            ]);
        return Column(children: [
          disc(height < 700 ? 220 : 264),
          const SizedBox(height: 14),
          row(move, power),
          const SizedBox(height: 14),
          row(volume, input),
        ]);
      }),
      TwoUp(first: [
      const SectionStamp('Phát'),
      KeyBank(showLabels: false, [
        key('Bài trước', 'previous', icon: Icons.skip_previous_rounded),
        key('Tua lùi', 'rewind', icon: Icons.fast_rewind_rounded, hold: true),
        key('Phát hoặc tạm dừng', 'play', icon: Icons.play_arrow_rounded),
        key('Tua tới', 'forward', icon: Icons.fast_forward_rounded, hold: true),
        key('Bài sau', 'next', icon: Icons.skip_next_rounded),
      ]),
      const SectionStamp('Gõ chữ lên TV'),
      Row(children: [
        Expanded(
          child: Slot(
              controller: _text,
              hint: 'vd: nhac tre',
              maxLength: 500,
              action: TextInputAction.send,
              onSubmitted: (_) => _send()),
        ),
        const SizedBox(width: Gap.plate),
        SmallKey('Gửi', onTap: on ? _send : null),
      ]),
      const Note('Chọn ô nhập trên TV trước. TV chỉ nhận chữ không dấu.'),
      const SizedBox(height: Gap.plate),
      KeyBank(showLabels: false, [
        key('Xóa 1 ký tự', 'delete', hold: true),
        key('Enter', 'enter'),
      ]),
      const SectionStamp('Mở liên kết trên TV'),
      Row(children: [
        Expanded(
          child: Slot(
              controller: _link,
              hint: 'YouTube hoặc trang web',
              keyboard: TextInputType.url,
              action: TextInputAction.go,
              onSubmitted: (_) => _open()),
        ),
        const SizedBox(width: Gap.plate),
        SmallKey('Mở', onTap: on ? _open : null),
      ]),
      ], second: [
      const SectionStamp('Kênh và phím số'),
      for (final row in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: KeyBank(showLabels: false, [for (final n in row) key(n, n)]),
        ),
      KeyBank(showLabels: false, [
        key('Kênh −', 'chdown', hold: true),
        key('0', '0'),
        key('Kênh +', 'chup', hold: true),
      ]),
      ]),
    ]);
  }
}
