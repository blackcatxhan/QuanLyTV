import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/ui/pages/more_page.dart' show Drawer;
import 'package:quanlytv/ui/shell.dart' show Section;

import 'ui_help.dart';

/// Every page at every size. The sizes are shared out over a few files so that they are tested side by side.
void everyPageFits(Map<String, Size> sizes) {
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
}
