// Draws the screens that tool/readme_images.py puts into device frames for the README:
//   flutter test tool/readme_test.dart --dart-define=OUT=build/readme --dart-define=FONTS=<flutter>/bin/cache/artifacts/material_fonts
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/adb_tv.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/ui/pages/more_page.dart' show Drawer;
import 'package:quanlytv/ui/shell.dart' show Section;

import 'shots.dart';

const phone = Size(402, 874), ipad = Size(1194, 834), window = Size(1100, 740);
const notch = EdgeInsets.only(top: 56, bottom: 26), bar = EdgeInsets.only(top: 36, bottom: 18);
const slim = EdgeInsets.only(top: 26, bottom: 18);

void main() {
  setUpAll(loadFonts);

  Future<Session> start(WidgetTester tester, Size size, Brightness brightness, EdgeInsets insets, {int? stopAt}) =>
      open(tester, size, brightness,
          insets: insets, theme: 'scenes', front: 'com.gathin.tvhome', stopAt: stopAt);

  Future<void> go(WidgetTester tester, Section section, [Drawer? drawer]) async {
    await tester.tap(find.bySemanticsLabel(section.label).first);
    await settle(tester);
    if (drawer == null) return;
    await tester.ensureVisible(find.text(drawer.title).first);
    await tester.pump();
    await tester.tap(find.text(drawer.title).first);
    await settle(tester);
  }

  /// Bring [text] to [at] of the page's height; 0 is the top.
  Future<void> scrollTo(WidgetTester tester, String text, double at) async {
    await Scrollable.ensureVisible(tester.element(find.text(text)), alignment: at);
    await settle(tester);
  }

  for (final (frame, insets) in [('iphone', notch), ('android', bar)]) {
    testWidgets('$frame first connection', (tester) async {
      final session = await open(tester, phone, Brightness.light,
          insets: insets,
          saved: const [],
          found: ['192.168.1.50'],
          link: (host, {onAskAllow}) {
            onAskAllow?.call();
            return Completer<TvLink>().future;
          });
      await shoot(tester, '$frame-start');
      await tester.tap(find.text('Tìm TV'));
      await shoot(tester, '$frame-found');
      await tester.tap(find.text('Android TV'));
      await shoot(tester, '$frame-allow');
      await shut(tester, session);
    });

    for (final brightness in Brightness.values) {
      testWidgets('$frame pages ${brightness.name}', (tester) async {
        String name(String page) => '$frame-${brightness.name}-$page';
        final session = await start(tester, phone, brightness, insets, stopAt: 64);
        await shoot(tester, name('remote'));
        await go(tester, Section.screen);
        await shoot(tester, name('screen'));
        await go(tester, Section.more, Drawer.files);
        await shoot(tester, name('files'));
        await go(tester, Section.more, Drawer.customise);
        await scrollTo(tester, 'Giao diện TV Home', .24);
        await shoot(tester, name('themes'));
        await go(tester, Section.apps);
        await shoot(tester, name('apps'));
        session.installFile('SmartTube.apk', 40000000, () => const Stream.empty());
        await shoot(tester, name('install'));
        await shut(tester, session);
      });
    }
  }

  for (final (name, size, insets) in [
    ('ipad', ipad, slim),
    ('ipad-up', ipad.flipped, slim),
    ('window', window, EdgeInsets.zero)
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('$name ${brightness.name}', (tester) async {
        final session = await start(tester, size, brightness, insets);
        await shoot(tester, '$name-${brightness.name}-remote');
        await go(tester, Section.apps);
        await shoot(tester, '$name-${brightness.name}-apps');
        await go(tester, Section.more, Drawer.customise);
        await scrollTo(tester, 'Giao diện TV Home', .05);
        await shoot(tester, '$name-${brightness.name}-themes');
        await shut(tester, session);
      });
    }
  }
}
