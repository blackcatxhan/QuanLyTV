import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/tv/extras.dart';

void main() {
  test('an app without an icon keeps its name', () {
    String b(String text) => base64.encode(utf8.encode(text));
    final found = parseDetails('CYT\torg.videolan.vlc\t${b('VLC')}\t${b('3.6')}\t\r\n'
        'CYT\tvn.vtv.vtvgotv\t${b('VTV Go')}\t${b('1')}\t${b('x')}\n');
    expect(found['org.videolan.vlc']?.label, 'VLC');
    expect(found['org.videolan.vlc']?.icon, isEmpty);
    expect(found['vn.vtv.vtvgotv']?.label, 'VTV Go');
  });
}
