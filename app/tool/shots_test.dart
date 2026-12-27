// Draws every screen to PNG files, without a TV or a device:
//   flutter test tool/shots_test.dart --dart-define=OUT=build/shots --dart-define=FONTS=<flutter>/bin/cache/artifacts/material_fonts
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';
import 'package:quanlytv/ui/app.dart';
import 'package:quanlytv/ui/pages/more_page.dart' show Drawer;
import 'package:quanlytv/ui/shell.dart' show Section;

import 'demo_tv.dart';

const out = String.fromEnvironment('OUT', defaultValue: 'build/shots');
const fonts = String.fromEnvironment('FONTS');

void main() {
  late Uint8List picture;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final text = FontLoader('Roboto'), icons = FontLoader('MaterialIcons');
    for (final file in Directory(fonts).listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last.toLowerCase();
      final data = file.readAsBytes().then(ByteData.sublistView);
      if (name.startsWith('roboto-')) text.addFont(data);
      if (name.startsWith('materialicons')) icons.addFont(data);
    }
    await text.load();
    await icons.load();
    Directory(out).createSync(recursive: true);
  });

  Future<Session> open(WidgetTester tester, Size size, Brightness brightness, {bool connect = true}) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    late Session session;
    await tester.runAsync(() async {
      final file = await rootBundle.load(Library.picture('default'));
      final frame = await (await ui.instantiateImageCodec(file.buffer.asUint8List())).getNextFrame();
      picture = (await frame.image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      session = Session(
        store: DemoStore(const [SavedTv(serial: 'DEMO', host: '192.168.1.50', model: 'Google TV Streamer')]),
        shelf: DemoShelf(),
        library: Library(rootBundle),
        find: () async => ['192.168.1.50', '192.168.1.64'],
        link: (host, {onAskAllow}) async => connect ? DemoTv(picture: picture) : throw const Failed('không thấy'),
      );
      await session.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpWidget(QuanLyTvApp(session: session));
    addTearDown(session.dispose);
    return session;
  }

  /// Real time for pictures to decode, then pretend time for the animations.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    }
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await settle(tester);
    final view = tester.binding.renderViews.first;
    await tester.runAsync(() async {
      final image = await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & tester.view.physicalSize);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> shut(WidgetTester tester, Session session) async {
    session.disconnect();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  }

  const devices = {'phone': Size(402, 874), 'ipad': Size(834, 1194), 'ipad-side': Size(1194, 834)};
  for (final MapEntry(key: device, value: size) in devices.entries) {
    for (final brightness in Brightness.values) {
      testWidgets('$device ${brightness.name}', (tester) async {
        String name(String page) => '$device-${brightness.name}-$page';
        var session = await open(tester, size, brightness, connect: false);
        await shoot(tester, name('connect'));
        await shut(tester, session);

        session = await open(tester, size, brightness);
        for (final section in Section.values) {
          await tester.tap(find.bySemanticsLabel(section.label).first);
          await shoot(tester, name(section.name));
        }
        for (final drawer in Drawer.values) {
          await tester.ensureVisible(find.text(drawer.title).first);
          await tester.pump();
          await tester.tap(find.text(drawer.title).first);
          await shoot(tester, name(drawer.name));
          await tester.tap(find.bySemanticsLabel('Quay lại mục Thêm'));
          await settle(tester);
        }
        await tester.tap(find.bySemanticsLabel(Section.apps.label).first);
        await settle(tester);
        await tester.tap(find.text('Plex'));
        await shoot(tester, name('panel'));
        await shut(tester, session);
      });
    }
  }
}
