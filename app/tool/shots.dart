import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quanlytv/adb_tv.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';
import 'package:quanlytv/ui/app.dart';

import 'demo_tv.dart';

const out = String.fromEnvironment('OUT', defaultValue: 'build/shots');
const fonts = String.fromEnvironment('FONTS');

/// Real letters and icons; a test draws boxes without them.
Future<void> loadFonts() async {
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
}

const used = [SavedTv(serial: 'DEMO', host: '192.168.1.50', model: 'Google TV Streamer')];

/// Starts the app on a screen of [size], with a make-believe TV or with [link].
Future<Session> open(WidgetTester tester, Size size, Brightness brightness,
    {bool connect = true,
    List<SavedTv> saved = used,
    List<String> found = const ['192.168.1.50', '192.168.1.64'],
    EdgeInsets insets = EdgeInsets.zero,
    String theme = 'default',
    String front = 'org.smarttube.stable',
    int? stopAt,
    Connector? link}) async {
  final padding = FakeViewPadding(
      left: insets.left * 2, top: insets.top * 2, right: insets.right * 2, bottom: insets.bottom * 2);
  tester.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2
    ..padding = padding
    ..viewPadding = padding;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
  late Session session;
  await tester.runAsync(() async {
    final file = await rootBundle.load(Library.picture(theme));
    final frame = await (await ui.instantiateImageCodec(file.buffer.asUint8List())).getNextFrame();
    final picture = (await frame.image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    session = Session(
      store: DemoStore(saved),
      shelf: DemoShelf(),
      library: Library(rootBundle),
      find: () async => found,
      link: link ??
          (host, {onAskAllow}) async => connect
              ? DemoTv(picture: picture, front: front, stopAt: stopAt)
              : throw const Failed('không thấy'),
    );
    await session.start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpWidget(QuanLyTvApp(session: session, updater: demoUpdater()));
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

/// Leave nothing running: timers belong to the session and the widgets.
Future<void> shut(WidgetTester tester, Session session) async {
  session.disconnect();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 7));
}
