import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';
import 'package:quanlytv/ui/app.dart';
import 'package:quanlytv/update.dart';

import '../tool/demo_tv.dart';

/// The TV that the last [open] connected to.
late DemoTv tv;

Future<Session> open(WidgetTester tester, Size size,
    {Brightness brightness = Brightness.light, double text = 1, bool connect = true, Updater? updater}) async {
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
  await tester.pumpWidget(QuanLyTvApp(session: session, updater: updater ?? demoUpdater()));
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
