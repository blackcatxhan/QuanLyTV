// Runs the app with a make-believe TV: flutter run -t tool/demo.dart
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/ui/app.dart';

import 'demo_tv.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final file = await rootBundle.load(Library.picture('default'));
  final picture = (await (await ui.instantiateImageCodec(file.buffer.asUint8List())).getNextFrame()).image;
  final png = (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  final session = Session(
    store: DemoStore(const [SavedTv(serial: 'DEMO', host: '192.168.1.50', model: 'Google TV Streamer')]),
    shelf: DemoShelf(),
    library: Library(rootBundle),
    find: () async => ['192.168.1.50', '192.168.1.64'],
    link: (host, {onAskAllow}) async => DemoTv(picture: png),
  );
  await session.start();
  runApp(QuanLyTvApp(session: session, updater: demoUpdater()));
}
