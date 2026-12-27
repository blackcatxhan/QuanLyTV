/// What the app can do on the TV. Ported from src/tvops.py with its rule: check first, and nothing typed by
/// a person reaches the TV's shell unquoted.
library;

import '../adb/client.dart' show long;
import 'guard.dart';
import 'keypad.dart';
import 'tv.dart';

const _keys = {
  'up': 'DPAD_UP', 'down': 'DPAD_DOWN', 'left': 'DPAD_LEFT', 'right': 'DPAD_RIGHT', 'ok': 'DPAD_CENTER', //
  'back': 'BACK', 'home': 'HOME', 'menu': 'MENU', 'settings': 'SETTINGS', 'search': 'SEARCH',
  'volup': 'VOLUME_UP', 'voldown': 'VOLUME_DOWN', 'mute': 'VOLUME_MUTE',
  'play': 'MEDIA_PLAY_PAUSE', 'stop': 'MEDIA_STOP', 'rewind': 'MEDIA_REWIND', 'forward': 'MEDIA_FAST_FORWARD',
  'previous': 'MEDIA_PREVIOUS', 'next': 'MEDIA_NEXT',
  'chup': 'CHANNEL_UP', 'chdown': 'CHANNEL_DOWN', 'input': 'TV_INPUT',
  'sleep': 'SLEEP', 'wake': 'WAKEUP', 'power': 'POWER', 'delete': 'DEL', 'enter': 'ENTER',
};
const root = '/sdcard';
const _protectedPaths = {'/sdcard', '/sdcard/Android', '/sdcard/Android/data', '/sdcard/Android/obb'};

Future<void> key(Tv tv, String name, [Keypad? keypad]) async {
  final code = RegExp(r'^\d$').hasMatch(name) ? name : _keys[name];
  if (code == null) throw Refused('Không có phím "$name".');
  if (await keypad?.send('key $code') ?? false) return;
  await tv.shell('input keyevent KEYCODE_$code');
}

/// `input text` types ASCII only; Vietnamese accents would arrive broken, so they are refused.
Future<void> typeText(Tv tv, String text) async {
  if (text.isEmpty || text.length > 500 || !text.codeUnits.every((c) => c >= 32 && c < 127)) {
    throw const Refused('TV chỉ nhận chữ không dấu (tối đa 500 ký tự).');
  }
  await tv.shell('input text ${quote(text.replaceAll(' ', '%s'))}');
}

/// Whitespace and control characters end a link; everything else is quoted.
String checkUrl(String url) {
  if (!RegExp(r'^https?://[^\s\x00-\x1f]{1,2000}$').hasMatch(url) || url.contains('\n')) {
    throw const Refused('Hãy nhập liên kết bắt đầu bằng http:// hoặc https://');
  }
  return url;
}

Future<void> openUrl(Tv tv, String url) async {
  final out = await tv.shell('am start -a android.intent.action.VIEW -d ${quote(checkUrl(url))}');
  if (out.contains('Error')) throw const Failed('TV không có ứng dụng nào mở được liên kết này.');
}

Future<void> launch(Tv tv, String package) async {
  checkPackage(package);
  for (final category in ['LEANBACK_LAUNCHER', 'LAUNCHER']) {
    final out = await tv.shell('monkey -p $package -c android.intent.category.$category 1');
    if (!out.contains('No activities found')) return;
  }
  throw const Failed('Ứng dụng này không có màn hình để mở.');
}

Future<void> forceStop(Tv tv, String package) async {
  checkPackage(package);
  if (package == launcher) {
    throw const Refused('Không buộc dừng launcher: nút bấm trên điều khiển sẽ ngừng hoạt động.');
  }
  await tv.shell('am force-stop $package');
}

Future<void> _ownApp(Tv tv, String package) async {
  checkPackage(package);
  if (!(await removable(tv)).contains(package)) {
    throw Refused('$package được bảo vệ: chỉ áp dụng cho ứng dụng bạn đã cài.');
  }
}

Future<void> clearData(Tv tv, String package) async {
  await _ownApp(tv, package);
  if (!(await tv.shell('pm clear $package')).contains('Success')) {
    throw const Failed('TV không xóa được dữ liệu.');
  }
}

/// Only apps the person installed, so no core package can ever be switched off from here.
Future<void> disable(Tv tv, String package) async {
  await _ownApp(tv, package);
  if (!(await tv.shell('pm disable-user --user 0 $package')).contains('disabled')) {
    throw const Failed('TV không cho tắt ứng dụng này.');
  }
}

Future<void> enable(Tv tv, String package) async {
  checkPackage(package);
  if (!(await tv.shell('pm enable --user 0 $package')).contains('enabled')) {
    throw const Failed('TV không bật lại được ứng dụng này.');
  }
}

Future<List<String>> apkPaths(Tv tv, String package) async {
  checkPackage(package);
  final found = [
    for (final line in lines(await tv.shell('pm path $package')))
      if (line.startsWith('package:')) line.substring(8).trim()
  ];
  if (found.isEmpty) throw const Failed('TV không cho biết tệp APK của ứng dụng này.');
  return found;
}

// --- files -----------------------------------------------------------------------------------

/// A path inside /sdcard, with no way out through '..'.
String safePath(String path) {
  if (path.codeUnits.any((c) => c < 32)) throw const Refused('Đường dẫn không hợp lệ.');
  final parts = path.split('/').where((part) => part.isNotEmpty && part != '.').toList();
  final clean = '/${parts.join('/')}';
  if (!path.startsWith('/') || parts.contains('..') || !(clean == root || clean.startsWith('$root/'))) {
    throw const Refused('Chỉ làm việc trong bộ nhớ /sdcard của TV.');
  }
  return clean;
}

String safeChild(String folder, String name) {
  if (name.isEmpty || name.contains('/') || name == '.' || name == '..') throw const Refused('Tên không hợp lệ.');
  return safePath('${safePath(folder)}/$name');
}

class TvFile {
  const TvFile({required this.name, required this.folder, required this.size, required this.time});
  final String name;
  final bool folder;
  final int size;
  final String time;
}

final _listing = RegExp(r'^([-dl])\S{9,}\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\d{4}-\d\d-\d\d \d\d:\d\d)\s+(.+)$');

List<TvFile> parseListing(String out) {
  final entries = <TvFile>[];
  for (final line in lines(out)) {
    final found = _listing.firstMatch(line);
    if (found == null) continue;
    // Android 9 writes a space as '\ '.
    final name = found[4]!.split(' -> ').first.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!);
    entries.add(TvFile(name: name, folder: found[1] != '-', size: int.parse(found[2]!), time: found[3]!));
  }
  return entries
    ..sort((a, b) => a.folder != b.folder ? (a.folder ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

Future<List<TvFile>> listDir(Tv tv, String path) async {
  final out = await tv.shell('ls -lA ${quote('${safePath(path)}/')} 2>&1');
  final entries = parseListing(out);
  if (entries.isEmpty && RegExp('No such file|Permission denied|Not a directory').hasMatch(out)) {
    throw const Failed('Không mở được thư mục này.');
  }
  return entries;
}

Future<void> makeDir(Tv tv, String folder, String name) async {
  final out = await tv.shell('mkdir ${quote(safeChild(folder, name))} 2>&1');
  if (out.trim().isNotEmpty) throw const Failed('Không tạo được thư mục.');
}

Future<void> delete(Tv tv, String path) async {
  final clean = safePath(path);
  if (_protectedPaths.contains(clean)) throw const Refused('Thư mục hệ thống này được bảo vệ.');
  final out = await tv.shell('rm -rf ${quote(clean)} 2>&1', timeout: long);
  if (out.trim().isNotEmpty) throw const Failed('TV không xóa được.');
}

// --- the TV itself ---------------------------------------------------------------------------

Future<void> reboot(Tv tv) => tv.shell('reboot');
Future<void> freeMemory(Tv tv) => tv.shell('am kill-all');
Future<String> log(Tv tv) => tv.shell("logcat -d -t 300 -v time '*:W'");

const _screens = {
  'settings': 'android.settings.SETTINGS',
  'wifi': 'android.settings.WIFI_SETTINGS',
  'apps': 'android.settings.APPLICATION_SETTINGS',
  'storage': 'android.settings.INTERNAL_STORAGE_SETTINGS',
  'developer': 'android.settings.APPLICATION_DEVELOPMENT_SETTINGS',
};

Future<void> openScreen(Tv tv, String name) async {
  final action = _screens[name];
  if (action == null) throw const Refused('Không có màn hình này.');
  await tv.shell('am start -a $action');
}

class TvInfo {
  const TvInfo({
    this.model = '', this.android = '', this.sdk = '', this.board = '', this.screen = '', this.front = '', //
    this.uptime, this.ramTotal, this.ramFree, this.diskTotal, this.diskFree,
  });

  final String model, android, sdk, board, screen, front;
  final int? uptime, ramTotal, ramFree, diskTotal, diskFree;

  double? get ramUsed => _used(ramTotal, ramFree);
  double? get diskUsed => _used(diskTotal, diskFree);
  static double? _used(int? total, int? free) =>
      total == null || free == null || total == 0 ? null : (1 - free / total).clamp(0, 1).toDouble();
}

const _status = 'getprop ro.product.model; getprop ro.build.version.release; getprop ro.build.version.sdk; '
    'getprop ro.product.board; wm size; cat /proc/uptime; df /data | tail -n 1; '
    "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; "
    'dumpsys activity activities | grep -m1 ResumedActivity';

Future<TvInfo> status(Tv tv) async => parseStatus(await tv.shell(_status));

TvInfo parseStatus(String out) {
  final all = [...lines(out).map((line) => line.trim()), '', '', '', ''];
  String screen = '', front = '';
  int? uptime, ramTotal, ramFree, diskTotal, diskFree;
  for (final line in all.skip(4)) {
    final words = line.split(RegExp(r'\s+'));
    if (line.startsWith('Physical size:')) {
      screen = words.last;
    } else if (words.length == 2 && RegExp(r'^\d+\.\d+$').hasMatch(words[0])) {
      uptime = double.parse(words[0]).toInt();
    } else if (line.startsWith('MemTotal:')) {
      ramTotal = int.parse(words[1]) * 1024;
    } else if (line.startsWith('MemAvailable:')) {
      ramFree = int.parse(words[1]) * 1024;
    } else if (line.contains('ResumedActivity')) {
      front = RegExp(r' ([\w.]+)/').firstMatch(line)?.group(1) ?? '';
    } else if (words.length >= 6 && int.tryParse(words[1]) != null && int.tryParse(words[3]) != null) {
      diskTotal = int.parse(words[1]) * 1024;
      diskFree = int.parse(words[3]) * 1024;
    }
  }
  return TvInfo(
      model: all[0], android: all[1], sdk: all[2], board: all[3], screen: screen, front: front, //
      uptime: uptime, ramTotal: ramTotal, ramFree: ramFree, diskTotal: diskTotal, diskFree: diskFree);
}

class TvApp {
  const TvApp(this.package, {required this.removable, required this.disabled});
  final String package;
  final bool removable, disabled;
}

Future<List<TvApp>> apps(Tv tv) async {
  Set<String> own;
  try {
    own = (await removable(tv)).toSet();
  } on Refused {
    own = {};
  }
  final off = (await disabled(tv)).toSet();
  return [
    for (final p in await packages(tv)) TvApp(p, removable: own.contains(p), disabled: off.contains(p))
  ];
}
