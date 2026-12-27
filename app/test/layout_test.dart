import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Drawer;
import 'package:quanlytv/update.dart';
import 'package:quanlytv/ui/parts/controls.dart';
import 'package:quanlytv/ui/shell.dart' show Section;
import 'package:quanlytv/ui/tv_glass.dart';
import 'package:quanlytv/version.dart';

import '../tool/demo_tv.dart';
import 'ui_help.dart';

void main() {
  const sizes = [
    Size(320, 568), Size(402, 874), Size(667, 375), Size(874, 402), Size(700, 840), Size(834, 1194), //
    Size(1194, 834), Size(1366, 700), Size(1920, 1040),
  ];

  for (final size in sizes) {
    final name = '${size.width.round()} x ${size.height.round()}';
    testWidgets('the knobs stay on the screen, in one row, on every page: $name', (tester) async {
      final session = await open(tester, size);
      final places = <Rect>{};
      for (final section in Section.values) {
        await tester.tap(find.byWidgetPredicate((w) => w is SectionKnob && w.label == section.label));
        await tester.pump(const Duration(milliseconds: 300));
        for (final knob in find.byType(SectionKnob).evaluate()) {
          final at = tester.getRect(find.byWidget(knob.widget));
          expect((Offset.zero & size).expandToInclude(at), Offset.zero & size);
          places.add(at);
        }
      }
      expect(places, hasLength(4), reason: 'four knobs, and none of them ever moves');
      expect(places.map((at) => at.top).toSet(), hasLength(1));
      await shut(tester, session);
    });
  }

  for (final size in const [Size(402, 874), Size(667, 375), Size(874, 402), Size(834, 1194), Size(1366, 700)]) {
    testWidgets('the disc and the volume need no scrolling: ${size.width.round()} x ${size.height.round()}',
        (tester) async {
      final session = await open(tester, size);
      final knobs = size.width > size.height ? size.height : tester.getRect(find.byType(SectionKnob).first).top;
      expect(tester.getRect(find.byType(DiscPad)).bottom, lessThan(knobs));
      expect(tester.getRect(find.byIcon(Icons.volume_up_rounded)).bottom, lessThan(knobs));
      await shut(tester, session);
    });
  }

  testWidgets('turning the device keeps the page and what was typed', (tester) async {
    final session = await open(tester, const Size(402, 874));
    await tester.enterText(find.byType(TextField).first, 'nhac tre');
    tester.view.physicalSize = const Size(874, 402);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('nhac tre'), findsOneWidget);
    expect(find.byType(TvGlass), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shut(tester, session);
  });

  for (final (size, keyboard) in const [(Size(700, 840), 350.0), (Size(874, 402), 220.0), (Size(568, 320), 200.0)]) {
    testWidgets('the keyboard changes nothing but the height: ${size.width.round()} x ${size.height.round()}',
        (tester) async {
      final session = await open(tester, size);
      final split = find.byType(VerticalDivider).evaluate().length;
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(VerticalDivider).evaluate().length, split);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(tester.takeException(), isNull);
      await shut(tester, session);
    });
  }

  testWidgets('the knobs give their room to the keyboard', (tester) async {
    final session = await open(tester, const Size(402, 874));
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pump();
    expect(find.byType(SectionKnob), findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(find.byType(SectionKnob), findsNWidgets(4));
    await shut(tester, session);
  });

  testWidgets('the version is shown before and after connecting, and a newer one lights the knob', (tester) async {
    final updater = demoUpdater()
      ..latest = const Release(
          version: '9.0.0', notes: 'Có thêm điều hay', file: ReleaseFile(url: 'x', size: 1, sha256: 'x'))
      ..state = UpdateState.available;
    var session = await open(tester, const Size(402, 1400), connect: false, updater: updater);
    expect(find.text('Phiên bản $appVersion'), findsOneWidget);
    await shut(tester, session);

    session = await open(tester, const Size(402, 874), updater: updater);
    await tester.tap(find.bySemanticsLabel('Thêm').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Phiên bản $appVersion'));
    await tester.pump();
    await tester.tap(find.text('Phiên bản $appVersion'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Đã có bản 9.0.0'), findsWidgets);
    expect(find.text('Có thêm điều hay'), findsOneWidget);
    expect(find.text('Tải và cài'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shut(tester, session);
  });
}
