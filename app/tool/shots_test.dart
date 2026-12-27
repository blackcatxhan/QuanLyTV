// Draws every screen to PNG files, without a TV or a device:
//   flutter test tool/shots_test.dart --dart-define=OUT=build/shots --dart-define=FONTS=<flutter>/bin/cache/artifacts/material_fonts
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/ui/pages/more_page.dart' show Drawer;
import 'package:quanlytv/ui/shell.dart' show Section;

import 'shots.dart';

void main() {
  setUpAll(loadFonts);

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
