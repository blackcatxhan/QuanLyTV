import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quanlytv/adb/client.dart' show quick;
import 'package:quanlytv/adb/keys.dart';
import 'package:quanlytv/adb_tv.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';
import 'package:quanlytv/update.dart';

/// A make-believe TV, for looking at the screens without a real one and for the interface tests.
class DemoTv implements TvLink {
  DemoTv({this.picture, this.front = 'org.smarttube.stable', this.stopAt});
  final Uint8List? picture;

  /// The app open on the TV.
  final String front;

  /// Leave a copy to the TV unfinished at this percentage, to look at a job that is running.
  final int? stopAt;
  final sent = <String>[];
  final _done = Completer<void>();
  int _beat = 0;

  static const _apps = {
    'com.gathin.tvhome': 'TV Home', 'org.smarttube.stable': 'SmartTube', 'com.plexapp.android': 'Plex', //
    'vn.vtv.vtvgotv': 'VTV Go', 'com.tungpv.lichvannien': 'Lịch Vạn Niên',
    'com.alphainventor.filemanager': 'File Manager +', 'com.fptplay.tv': 'FPT Play', 'org.videolan.vlc': 'VLC',
    'com.spotify.tv.android': 'Spotify',
  };

  final _switched = <String>{};
  static const _extra = [
    'com.android.adservices.api', 'com.android.tv.feedbackconsent', 'com.google.android.tv.bugreportsender', //
    'com.google.android.leanbacklauncher.partnercustomizer', 'com.google.android.tvtutorials', 'fusion.android.tv.demo',
  ];

  static String _b(String text) => base64.encode(utf8.encode(text));

  @override
  Future<String> shell(String line, {Duration timeout = quick}) async {
    sent.add(line);
    if (_done.isCompleted) throw const Failed('Mất kết nối với TV.');
    final free = 520000 + (_beat * 37 % 11) * 26000;
    if (line.startsWith('getprop ro.product.model')) {
      _beat++;
      return 'Google TV Streamer\n14\n34\nkirkwood\nPhysical size: 1920x1080\n273840.22 900.10\n'
          '/dev/block/dm-9 25000000 15300000 9700000 62% /data\nMemTotal:  2041000 kB\n'
          'MemAvailable:  $free kB\n  topResumedActivity=ActivityRecord{1a u0 $front/.Main t5}\n';
    }
    if (line == 'getprop ro.serialno') return 'DEMO\n';
    if (line.contains('resolve-activity')) return 'com.gathin.tvhome/.MainActivity\n';
    if (line.startsWith('for p in ro.')) return 'ro.product.model=Google TV Streamer\nro.build.version.release=14\n';
    if (line.startsWith('cmd package query-activities')) {
      return line.contains('SETTINGS') ? '  com.android.tv.settings/.MainSettings\n' : '  com.gathin.tvhome/.MainActivity\n';
    }
    if (line == 'pm list packages -e --user 0') return _extra.where((p) => !_switched.contains(p)).map((p) => 'package:$p\n').join();
    if (line == 'pm list packages -d --user 0') return ['com.android.printspooler', ..._switched].map((p) => 'package:$p\n').join();
    if (RegExp(r'^pm (disable-user|enable) --user 0 (\S+)$').firstMatch(line) case final change?) {
      change[1] == 'enable' ? _switched.remove(change[2]) : _switched.add(change[2]!);
    }
    if (line.contains('dumpsys package \$p')) return _extra.map((p) => 'OK $p\n').join();
    if (line == 'pm list packages -3') return _apps.keys.map((p) => 'package:$p\n').join();
    if (line == 'pm list packages -d') return 'package:com.fptplay.tv\npackage:com.vendor.adservice\n';
    if (line.startsWith('pm list packages com.gathin')) return 'package:com.gathin.tvhome\n';
    if (line.contains('app_process')) {
      return _apps.entries.map((e) => 'CYT\t${e.key}\t${_b(e.value)}\t${_b('2.4.1')}\t\n').join();
    }
    if (line.contains('diskstats')) {
      return 'Package Names: ${jsonEncode(_apps.keys.toList())}\n'
          'App Sizes: ${jsonEncode([for (var i = 1; i <= _apps.length; i++) i * 23000000])}\n';
    }
    if (line.contains('meminfo')) return 'Total PSS by process:\n   182,400K: org.smarttube.stable (pid 1)\n';
    if (line.startsWith('ls -lA')) {
      return line.contains('Movies')
          ? '-rw-rw---- 1 root sdcard_rw 734003200 2026-12-20 21:14 Phim gia đình 2026.mkv\n'
          : 'drwxrwx--x 2 root sdcard_rw 4096 2026-12-02 10:00 Android\n'
              'drwxrwx--x 2 root sdcard_rw 4096 2026-12-24 19:30 Download\n'
              'drwxrwx--x 2 root sdcard_rw 4096 2026-12-20 21:14 Movies\n'
              '-rw-rw---- 1 root sdcard_rw 48234 2026-12-18 08:12 danh-sach-kenh.m3u\n';
    }
    if (line.startsWith('media volume --stream 3 --get')) {
      return '[V] volume is 14 in range [0..30]\nCYT\n300000\nopportunistic\nnull\n';
    }
    if (line.contains('cyt-sleep') && line.contains('echo CYT')) return '';
    if (line.startsWith('cat /sdcard')) return '{"dock_apps": ["org.smarttube.stable", "com.plexapp.android", "vn.vtv.vtvgotv"]}';
    if (line.contains('echo yes')) return 'yes\n';
    if (line.startsWith('logcat')) return '12-27 10:02:11.301 W/AudioFlinger( 412): write blocked for 64 msecs\n';
    return 'Success CYT-OK disabled enabled package:/data/app/x/base.apk\n';
  }

  @override
  Future<Uint8List> exec(String line, {Duration timeout = quick}) async =>
      picture ?? (throw const Failed('Không chụp được.'));

  @override
  Stream<Uint8List> stream(String line) => const Stream.empty();

  @override
  Future<Talk> talk(String line) => throw const Failed('Không có.');

  @override
  Future<void> push(Stream<List<int>> data, int size, String target, {Progress? progress}) async {
    if (stopAt case final percent?) {
      progress?.call(percent);
      return done; // goes on until the connection closes
    }
    await data.drain<void>();
    for (var percent = 0; percent <= 100; percent += 20) {
      progress?.call(percent);
    }
  }

  @override
  Future<void> pull(String source, FutureOr<void> Function(Uint8List part) sink, {Progress? progress}) async =>
      sink(Uint8List(3));

  @override
  Future<void> get done => _done.future;

  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }
}

class DemoStore implements Store {
  DemoStore([this.list = const []]);
  List<SavedTv> list;
  @override
  Future<AdbKey> key() => throw UnimplementedError();
  @override
  Future<List<SavedTv>> tvs() async => list;
  @override
  Future<void> remember(List<SavedTv> tvs) async => list = tvs;

  final off = <String, List<String>>{};
  @override
  Future<List<String>> turnedOff(String serial) async => off[serial] ?? [];
  @override
  Future<void> rememberOff(String serial, List<String> packages) async => off[serial] = packages;

  Map<String, dynamic> update = {};
  @override
  Future<Map<String, dynamic>> updates() async => update;
  @override
  Future<void> rememberUpdates(Map<String, dynamic> updates) async => update = updates;
}

/// Installs nothing and opens nothing.
class DemoInstaller implements Installer {
  DemoInstaller({this.wanted = 'QuanLyTV-android.apk'});
  @override
  final String? wanted;
  final done = <String>[];
  @override
  String get action => 'Tải và cài';
  @override
  String get explains => 'Android sẽ hỏi trước khi cài.';
  @override
  Future<void> prepare() async => done.add('prepare');
  @override
  Future<Directory> folder() => Directory.systemTemp.createTemp('quanlytv');
  @override
  Future<String?> install(File file, String version) async {
    done.add('install $version ${await file.length()}');
    return null;
  }

  @override
  Future<void> open(String page) async => done.add('open $page');
}

Updater demoUpdater() => Updater(store: DemoStore(), installer: DemoInstaller());

class DemoShelf implements Shelf {
  @override
  Future<File> blank(String name) => throw const FileSystemException();
  @override
  Future<Kept> keep(File file, Kind kind) => throw const FileSystemException();
}
