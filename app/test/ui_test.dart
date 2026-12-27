import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';
import 'package:quanlytv/ui/app.dart';
import 'package:quanlytv/ui/pages/more_page.dart' show Drawer;
import 'package:quanlytv/ui/parts/controls.dart';
import 'package:quanlytv/ui/shell.dart' show Section;

import '../tool/demo_tv.dart';

void main() {
  group('the IP field turns a comma into a dot', () {
    String typed(String text) {
      const formatter = DotsAndDigits();
      var value = TextEditingValue.empty;
      for (var i = 0; i < text.length; i++) {
        final next = value.text + text[i];
        value = formatter.formatEditUpdate(
            value, TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length)));
      }
      return value.text;
    }

    test('a decimal keyboard that shows commas still makes an address', () {
      expect(typed('192,168,1,50'), '192.168.1.50');
      expect(typed('192.168.1.50'), '192.168.1.50');
    });

    test('letters and spaces are dropped', () {
      expect(typed('abc 10,0 . 0 ,8'), '10.0.0.8');
    });

    test('a comma typed in the middle keeps the cursor and the rest', () {
      const formatter = DotsAndDigits();
      final before = formatter.formatEditUpdate(
          TextEditingValue.empty, const TextEditingValue(text: '19250', selection: TextSelection.collapsed(offset: 3)));
      final after = formatter.formatEditUpdate(before,
          const TextEditingValue(text: '192,50', selection: TextSelection.collapsed(offset: 4)));
      expect(after.text, '192.50');
      expect(after.selection.baseOffset, 4);
    });
  });

  late DemoTv tv;

  Future<Session> open(WidgetTester tester, Size size,
      {Brightness brightness = Brightness.light, double text = 1, bool connect = true}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = text;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    tv = DemoTv();
    final session = Session(
      store: DemoStore(const [SavedTv(serial: 'DEMO', host: '192.168.1.50', model: 'Google TV Streamer')]),
      shelf: DemoShelf(),
      library: Library(rootBundle),
      find: () async => ['192.168.1.50', '192.168.1.64'],
      link: (host, {onAskAllow}) async => connect ? tv : throw const Failed('không thấy'),
    );
    await tester.runAsync(() async {
      await session.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpWidget(QuanLyTvApp(session: session));
    await tester.pump(const Duration(milliseconds: 50));
    addTearDown(session.dispose);
    return session;
  }

  /// Leave nothing running: timers belong to the session and the widgets.
  Future<void> shut(WidgetTester tester, Session session) async {
    session.disconnect();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  }

  Future<void> scrollThrough(WidgetTester tester) async {
    for (final view in tester.stateList<ScrollableState>(find.byType(Scrollable)).toList()) {
      if (!view.mounted || view.position.axis != Axis.vertical) continue;
      for (var at = 0.0; at < view.position.maxScrollExtent; at += 400) {
        view.position.jumpTo(at);
        await tester.pump();
      }
      view.position.jumpTo(0);
    }
    await tester.pump();
  }

  const sizes = {
    'small phone': Size(320, 568), 'iPhone': Size(402, 874), 'phone on its side': Size(874, 402), //
    'iPad': Size(834, 1194), 'iPad on its side': Size(1194, 834),
  };

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    for (final (brightness, text) in [(Brightness.light, 1.0), (Brightness.dark, 1.5)]) {
      testWidgets('every page fits: $name, ${brightness.name}, text x$text', (tester) async {
        final session = await open(tester, size, brightness: brightness, text: text);
        for (final section in Section.values) {
          await tester.tap(find.bySemanticsLabel(section.label).first);
          await tester.pump(const Duration(milliseconds: 300));
          await scrollThrough(tester);
        }
        for (final drawer in Drawer.values) {
          final row = find.text(drawer.title).first;
          await tester.ensureVisible(row);
          await tester.pump();
          await tester.tap(row);
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await tester.pump(const Duration(milliseconds: 500));
          await scrollThrough(tester);
          await tester.tap(find.bySemanticsLabel('Quay lại mục Thêm'));
          await tester.pump(const Duration(milliseconds: 300));
        }
        expect(tester.takeException(), isNull);
        await shut(tester, session);
      });
    }
    testWidgets('the first page fits: $name', (tester) async {
      final session = await open(tester, size, text: 1.5, connect: false);
      expect(find.textContaining('Không kết nối được'), findsOneWidget);
      await tester.tap(find.text('Tìm TV'));
      await tester.pump(const Duration(milliseconds: 100));
      await scrollThrough(tester);
      expect(find.text('192.168.1.64', skipOffstage: false), findsOneWidget);
      await shut(tester, session);
    });
  }

  testWidgets('the section knobs cover the page that scrolls under them', (tester) async {
    final session = await open(tester, const Size(402, 874));
    BoxDecoration bar() => tester
        .widgetList<DecoratedBox>(
            find.ancestor(of: find.byType(SectionKnob).first, matching: find.byType(DecoratedBox)))
        .first
        .decoration as BoxDecoration;
    expect(bar().color, isNull, reason: 'at rest the faceplate shows through');
    tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.jumpTo(500);
    await tester.pump();
    expect(bar().color?.a, 1);
    await shut(tester, session);
  });

  testWidgets('the disc sends the direction that was pressed, once', (tester) async {
    final session = await open(tester, const Size(402, 874));
    tv.sent.clear();
    final disc = tester.getRect(find.byType(DiscPad));
    for (final at in [disc.topCenter + const Offset(0, 40), disc.centerRight - const Offset(40, 0), disc.center]) {
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 600));
    }
    expect(tv.sent.where((s) => s.contains('keyevent')), [
      'input keyevent KEYCODE_DPAD_UP', 'input keyevent KEYCODE_DPAD_RIGHT', 'input keyevent KEYCODE_DPAD_CENTER', //
    ]);
    await shut(tester, session);
  });

  testWidgets('video takes the place of the picture, and hiding the TV hides it', (tester) async {
    final session = await open(tester, const Size(402, 874));
    expect(find.byType(Texture), findsNothing);
    session.video.value = 7;
    await tester.pump();
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 7);
    final size = tester.getSize(find.byType(Texture));
    expect(size.width / size.height, closeTo(16 / 9, .02));
    await tester.tap(find.byIcon(Icons.visibility_rounded));
    await tester.pump();
    expect(find.byType(Texture), findsNothing);
    await shut(tester, session);
  });

  testWidgets('holding the disc repeats, and letting go stops it', (tester) async {
    final session = await open(tester, const Size(402, 874));
    int downs() => tv.sent.where((s) => s.endsWith('DPAD_DOWN')).length;
    final press = await tester.startGesture(tester.getRect(find.byType(DiscPad)).bottomCenter - const Offset(0, 40));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await press.up();
    final sent = downs();
    expect(sent, greaterThan(3));
    await tester.pump(const Duration(seconds: 1));
    expect(downs(), sent);
    await shut(tester, session);
  });

  testWidgets('nothing is turned off until the person confirms, and it can be undone', (tester) async {
    final session = await open(tester, const Size(402, 874));
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    Future<void> press(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pump();
      await tester.tap(what);
      await settle();
    }

    Iterable<String> changes() => tv.sent.where((s) => s.startsWith('pm disable-user') || s.startsWith('pm enable'));
    await press(find.bySemanticsLabel('Thêm').first);
    await press(find.text('Tối ưu TV'));
    await settle();
    expect(find.text('Chưa có danh sách cho TV này'), findsOneWidget);
    await press(find.text('com.android.adservices.api'));
    await press(find.textContaining(RegExp(r'^Tắt \d+ gói$')));
    await press(find.text('Hủy'));
    expect(changes(), isEmpty);
    await press(find.textContaining(RegExp(r'^Tắt \d+ gói$')));
    await press(find.textContaining(RegExp(r'^Tắt \d+ gói$')).last);
    await settle();
    expect(changes(), isNotEmpty);
    expect(changes().join(), isNot(contains('adservices')));
    expect(find.textContaining(RegExp(r'^Đã tắt \d+ gói$')), findsWidgets);
    final off = changes().map((s) => s.split(' ').last).toSet();
    tv.sent.clear();
    await press(find.text('Hoàn tác'));
    await press(find.text('Bật lại tất cả'));
    await settle();
    expect(changes().where((s) => s.startsWith('pm enable')).map((s) => s.split(' ').last).toSet(), off);
    expect(session.turnedOff, isEmpty);
    expect(tester.takeException(), isNull);
    await shut(tester, session);
  });

  testWidgets('nothing is removed until the person confirms', (tester) async {
    final session = await open(tester, const Size(402, 874));
    await tester.tap(find.bySemanticsLabel('Ứng dụng').first);
    await tester.pump(const Duration(milliseconds: 300));
    Future<void> ask(String answer) async {
      await tester.ensureVisible(find.text('Plex'));
      await tester.pump();
      await tester.tap(find.text('Plex'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.text('Gỡ'));
      await tester.pump();
      await tester.tap(find.text('Gỡ'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(answer));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await ask('Hủy');
    expect(tv.sent.where((s) => s.startsWith('pm uninstall')), isEmpty);
    await ask('Gỡ ứng dụng');
    expect(tv.sent, contains('pm uninstall com.plexapp.android'));
    await shut(tester, session);
  });

  testWidgets('the launcher offers no way to stop, disable or remove it', (tester) async {
    final session = await open(tester, const Size(402, 1400));
    await tester.tap(find.bySemanticsLabel('Ứng dụng').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('TV Home'));
    await tester.pump();
    await tester.tap(find.text('TV Home'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sao lưu APK'), findsOneWidget);
    for (final action in ['Buộc dừng', 'Tắt', 'Xóa dữ liệu', 'Gỡ']) {
      expect(find.text(action), findsNothing, reason: action);
    }
    await shut(tester, session);
  });
}
