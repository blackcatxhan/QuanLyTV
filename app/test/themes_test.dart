import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every theme folder and its pictures are declared for the app', () {
    final declared = File('../themes/pubspec.yaml').readAsLinesSync().map((line) => line.trim()).toSet();
    for (final folder in Directory('../themes').listSync().whereType<Directory>()) {
      final name = folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!File('${folder.path}/config.json').existsSync()) continue;
      expect(declared, contains('- $name/config.json'));
      for (final picture in ['screenshot.jpg', 'wallpaper.jpg']) {
        if (File('${folder.path}/$picture').existsSync()) expect(declared, contains('- $name/$picture'));
      }
      if (Directory('${folder.path}/wallpapers').existsSync()) expect(declared, contains('- $name/wallpapers/'));
    }
  });

  test('the helper that runs on the TV is the one the Windows version carries', () {
    expect(File('assets/helper/info.dex').readAsBytesSync(), File('../src/helper/info.dex').readAsBytesSync());
  });
}
