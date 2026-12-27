/// Real app names and sizes, TV settings, themes and dock, taps, and the sleep timer. Ported from
/// src/extras.py: check first, quote everything.
library;

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import '../adb/client.dart' show long;
import 'guard.dart';
import 'keypad.dart';
import 'tv.dart';

const _helperOnTv = '/data/local/tmp/cyt-info.dex';
const _launcherDir = '/sdcard/Android/data/$launcher/files';
const _launcherUri = 'content://$launcher.theme';
const _stage = '/data/local/tmp/cyt-theme';
const _personal = ['dock_apps', 'columns']; // the person's own layout, kept across a change of look
const timeouts = [60000, 300000, 900000, 1800000, 3600000, 2147483647];

Future<void> _pushBytes(Tv tv, Uint8List data, String target) => tv.push(Stream.value(data), data.length, target);

// --- apps ------------------------------------------------------------------------------------

class AppDetail {
  const AppDetail({this.label = '', this.version = '', this.icon});
  final String label, version;
  final Uint8List? icon;
}

/// Names, versions and icons, read by the helper that runs on the TV and installs nothing.
Future<Map<String, AppDetail>> appDetails(Tv tv, Uint8List helper, List<String> packages) async {
  packages.forEach(checkPackage);
  if (packages.isEmpty) return {};
  await _pushBytes(tv, helper, _helperOnTv);
  return parseDetails(await tv.shell(
      'CLASSPATH=$_helperOnTv app_process /system/bin Info ${packages.join(' ')} 2>/dev/null',
      timeout: const Duration(minutes: 2)));
}

Map<String, AppDetail> parseDetails(String out) {
  final found = <String, AppDetail>{};
  // Not lines(): it trims the end, and an app without an icon would lose its last field and so its name.
  for (final line in out.split('\n')) {
    final parts = line.replaceAll('\r', '').split('\t');
    if (parts.length != 5 || parts[0] != 'CYT') continue;
    try {
      found[parts[1]] = AppDetail(
          label: utf8.decode(base64.decode(parts[2])),
          version: utf8.decode(base64.decode(parts[3])),
          icon: base64.decode(parts[4]));
    } on FormatException {
      continue;
    }
  }
  return found;
}

class Usage {
  int size = 0, ram = 0;
}

/// Storage and memory of each package, in bytes.
Future<Map<String, Usage>> usage(Tv tv) async {
  final result = <String, Usage>{};
  final stats = await tv.shell('dumpsys diskstats', timeout: const Duration(minutes: 2));
  List<dynamic> array(String name) {
    final found = RegExp('^$name: (\\[.*\\])\\s*\$', multiLine: true).firstMatch(stats);
    try {
      return found == null ? const [] : jsonDecode(found[1]!) as List<dynamic>;
    } on FormatException {
      return const [];
    }
  }

  final names = array('Package Names');
  final sizes = [array('App Sizes'), array('App Data Sizes'), array('Cache Sizes')];
  for (final (i, name) in names.indexed) {
    result['$name'] = Usage()
      ..size = sizes.fold(0, (sum, list) => sum + (i < list.length ? (list[i] as num).toInt() : 0));
  }
  var inList = false;
  for (final line in lines(await tv.shell('dumpsys meminfo', timeout: const Duration(minutes: 2)))) {
    if (line.startsWith('Total PSS by')) {
      inList = line.startsWith('Total PSS by process');
      continue;
    }
    final found = inList ? RegExp(r'^\s+([\d,]+)K: ([\w.]+)').firstMatch(line) : null;
    if (found == null) continue;
    (result[found[2]!] ??= Usage()).ram += int.parse(found[1]!.replaceAll(',', '')) * 1024;
  }
  return result;
}

// --- TV settings -----------------------------------------------------------------------------

class TvSettings {
  const TvSettings({this.volume, this.maxVolume, this.timeout, this.dnsMode = '', this.dnsHost = ''});
  final int? volume, maxVolume, timeout;
  final String dnsMode, dnsHost;
}

Future<TvSettings> settings(Tv tv) async {
  final out = await tv.shell(
      'media volume --stream 3 --get 2>&1; echo CYT; settings get system screen_off_timeout; '
      'settings get global private_dns_mode; settings get global private_dns_specifier');
  final volume = RegExp(r'volume is (\d+) in range \[\d+\.\.(\d+)\]').firstMatch(out);
  final rest = [...lines(out.split('CYT').last.trim()).map((line) => line.trim()), '', '', ''];
  return TvSettings(
      volume: volume == null ? null : int.parse(volume[1]!),
      maxVolume: volume == null ? null : int.parse(volume[2]!),
      timeout: int.tryParse(rest[0]),
      dnsMode: rest[1],
      dnsHost: rest[2] == 'null' ? '' : rest[2]);
}

Future<void> setVolume(Tv tv, int value) async {
  if (value < 0 || value > 100) throw const Refused('Âm lượng không hợp lệ.');
  await tv.shell('media volume --stream 3 --set $value');
}

Future<void> setTimeout(Tv tv, int value) async {
  if (!timeouts.contains(value)) throw const Refused('Thời gian không hợp lệ.');
  await tv.shell('settings put system screen_off_timeout $value');
}

Future<void> setDns(Tv tv, String mode, [String host = '']) async {
  if (mode == 'off' || mode == 'opportunistic') {
    await tv.shell('settings put global private_dns_mode $mode');
  } else if (mode == 'hostname' &&
      RegExp(r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$').hasMatch(host) &&
      !host.contains('\n')) {
    await tv.shell('settings put global private_dns_specifier $host && '
        'settings put global private_dns_mode hostname');
  } else {
    throw const Refused('Tên máy chủ DNS không hợp lệ, ví dụ dns.adguard-dns.com.');
  }
}

// --- the picture -----------------------------------------------------------------------------

Future<Uint8List> screenshot(Tv tv) async {
  final data = await tv.exec('screencap -p', timeout: const Duration(seconds: 60));
  return _from(data, _png) ?? (throw _noPicture);
}

const _noPicture = Failed('Không chụp được. TV hình, HDMI và vài ứng dụng phim chặn chụp màn hình.');
const _png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a];

/// [data] from where [start] is: some TVs print driver warnings ahead of the picture.
Uint8List? _from(Uint8List data, List<int> start) {
  for (var at = 0; at <= data.length - start.length; at++) {
    var same = true;
    for (var i = 0; same && i < start.length; i++) {
      same = data[at + i] == start[i];
    }
    if (same) return Uint8List.sublistView(data, at);
  }
  return null;
}

/// A picture for looking at, not for keeping. Making a PNG takes a TV's processor seconds; light compression
/// takes a third of that. Null when this TV cannot do it this way.
Future<Uint8List?> glimpse(Tv tv) async {
  final data = await tv.exec('screencap 2>/dev/null | gzip -1', timeout: const Duration(seconds: 60));
  final packed = _from(data, const [0x1f, 0x8b, 8]);
  return packed == null ? null : Isolate.run(() => bitmap(packed));
}

/// A BMP from what `screencap` writes: width, height, format, from Android 9 a colour space, then the pixels.
/// Null for a pixel format this does not know.
Uint8List? bitmap(Uint8List packed) {
  final List<int> plain;
  try {
    plain = gzip.decode(packed);
  } on FormatException {
    return null;
  }
  final raw = plain is Uint8List ? plain : Uint8List.fromList(plain);
  if (raw.length < 16) throw _noPicture;
  final head = ByteData.sublistView(raw);
  final width = head.getUint32(0, Endian.little), height = head.getUint32(4, Endian.little);
  final format = head.getUint32(8, Endian.little);
  final size = width * height * 4, skip = raw.length - size;
  if ((format != 1 && format != 2) || width == 0 || height == 0 || (skip != 12 && skip != 16)) return null;
  const top = 66;
  final out = Uint8List(top + size);
  final to = ByteData.sublistView(out);
  void word(int at, int value) => to.setUint32(at, value, Endian.little);
  out.setAll(0, const [0x42, 0x4d]);
  word(2, out.length);
  word(10, top);
  word(14, 40);
  word(18, width);
  to.setInt32(22, -height, Endian.little); // the first row is the top one
  to.setUint16(26, 1, Endian.little);
  to.setUint16(28, 32, Endian.little);
  word(30, 3); // where each colour sits follows
  word(34, size);
  word(54, 0x0000ff);
  word(58, 0x00ff00);
  word(62, 0xff0000);
  out.setRange(top, out.length, raw, skip);
  return out;
}

/// Coordinates are fractions of the picture, so any preview size works.
Future<void> tap(Tv tv, String screen, List<double> points, [Keypad? keypad]) async {
  final size = RegExp(r'^(\d+)x(\d+)$').firstMatch(screen);
  if (size == null ||
      (points.length != 2 && points.length != 4) ||
      !points.every((v) => v.isFinite && v >= 0 && v <= 1)) {
    throw const Refused('Vị trí chạm không hợp lệ.');
  }
  final edges = [int.parse(size[1]!), int.parse(size[2]!)];
  final scaled = [for (final (i, v) in points.indexed) (v * edges[i % 2]).round()].join(' ');
  if (points.length == 2 && (await keypad?.send('tap $scaled') ?? false)) return;
  await tv.shell('input ${points.length == 2 ? 'tap' : 'swipe'} $scaled');
}

// --- sleep timer -----------------------------------------------------------------------------

const _timerFile = '/data/local/tmp/cyt-sleep';

/// The countdown runs on the TV, because a phone stops an app that is in the background. It watches the
/// clock, so a TV that slept through the moment and woke much later is left alone.
Future<void> setSleepTimer(Tv tv, int minutes) async {
  if (minutes < 0 || minutes > 600) throw const Refused('Số phút không hợp lệ.');
  // The process id is checked against its command line, so a number the TV has reused is never killed.
  await tv.shell('if read p e < $_timerFile; then grep -q cyt-sleep /proc/\$p/cmdline && kill \$p; fi 2>/dev/null; '
      ': > $_timerFile');
  if (minutes == 0) return;
  final script = 'e=\$((\$(date +%s)+${minutes * 60})); echo \$\$ \$e > $_timerFile; '
      'while [ \$(date +%s) -lt \$e ]; do sleep 5; done; : > $_timerFile; '
      '[ \$((\$(date +%s)-e)) -lt 120 ] && input keyevent KEYCODE_SLEEP';
  await tv.shell('setsid sh -c ${quote(script)} </dev/null >/dev/null 2>&1 &');
}

/// How long until the TV sleeps, or null when no timer runs. Counted by the TV's own clock.
Future<Duration?> sleepTimer(Tv tv) async {
  final out = await tv.shell('if read p e < $_timerFile; then grep -q cyt-sleep /proc/\$p/cmdline && '
      'echo CYT \$((e-\$(date +%s))); fi 2>/dev/null');
  final left = RegExp(r'CYT (\d+)').firstMatch(out);
  return left == null ? null : Duration(seconds: int.parse(left[1]!));
}

// --- launcher themes and dock ----------------------------------------------------------------

/// A theme as the app carries it: file name inside the theme folder -> contents.
typedef ThemeFiles = Map<String, Uint8List>;

Future<Map<String, dynamic>> readConfig(Tv tv) async {
  final installed = await tv.shell('pm list packages $launcher');
  if (!lines(installed).any((line) => line.trim() == 'package:$launcher')) {
    throw const Refused('TV này chưa cài launcher TV Home, nên không đổi được theme hay dock.');
  }
  final text = (await tv.shell('cat $_launcherDir/config.json 2>/dev/null')).trim();
  try {
    final config = text.isEmpty ? null : jsonDecode(text);
    return config is Map<String, dynamic> ? config : {};
  } on FormatException {
    return {};
  }
}

/// Write one file into the launcher's folder: through its provider where Android has `content write`, by
/// copy where it does not (Android 8 and 9), and check the size either way.
Future<void> _put(Tv tv, Uint8List data, String name) async {
  final staged = '$_stage-${name.replaceAll('/', '-')}';
  final target = '$_launcherDir/$name';
  final folder = target.substring(0, target.lastIndexOf('/'));
  final size = data.length;
  await _pushBytes(tv, data, staged);
  final out = await tv.shell('rm -f $target 2>/dev/null; '
      'o=\$(content write --uri $_launcherUri/$name < $staged 2>&1); '
      '[ "\$(wc -c < $target 2>/dev/null)" = "$size" ] || '
      '{ mkdir -p $folder 2>/dev/null; cp $staged $target 2>/dev/null; }; rm -f $staged; '
      '[ "\$(wc -c < $target 2>/dev/null)" = "$size" ] && echo CYT-OK');
  if (!out.contains('CYT-OK')) throw Failed('TV không nhận tệp $name.');
}

Future<void> _drop(Tv tv, String name) =>
    tv.shell('rm -f $_launcherDir/$name 2>/dev/null; content delete --uri $_launcherUri/$name >/dev/null 2>&1');

/// Force-stop switches the launcher's key helpers off, so the list is written back afterwards.
Future<void> _restartLauncher(Tv tv) async {
  await tv.shell('s=\$(settings get secure enabled_accessibility_services); '
      'a=\$(settings get secure accessibility_enabled); '
      'am force-stop $launcher; case "\$s" in *$launcher*) '
      'settings put secure enabled_accessibility_services ""; '
      'settings put secure enabled_accessibility_services "\$s"; '
      'settings put secure accessibility_enabled "\$a" ;; esac');
  await tv.shell('am start -a android.intent.action.MAIN -c android.intent.category.HOME');
}

Future<void> _writeConfig(Tv tv, Map<String, dynamic> config) async {
  final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(config));
  if (bytes.length > 65536) throw const Refused('config.json quá lớn, launcher sẽ bỏ qua.');
  await _put(tv, bytes, 'config.json');
  final random = Random.secure();
  final revision = List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  await _put(tv, utf8.encode(revision), 'theme_revision');
}

Future<void> _clearWallpapers(Tv tv) async {
  await _drop(tv, 'wallpaper.jpg');
  await _drop(tv, 'wallpapers/captions.txt');
  final pictures = ['jpg', 'jpeg', 'png', 'webp'].map((ext) => '$_launcherDir/wallpapers/*.$ext').join(' ');
  await tv.shell('rm -f $pictures 2>/dev/null; content delete --uri $_launcherUri/wallpapers >/dev/null 2>&1');
}

final _picture = RegExp(r'^wallpapers/[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*\.(jpg|jpeg|png|webp|txt)$');

Map<String, dynamic> _keepPersonal(Map<String, dynamic> old) =>
    {for (final key in _personal) if (old.containsKey(key)) key: old[key]};

Future<void> applyTheme(Tv tv, ThemeFiles files, {Progress? progress}) async {
  final config = jsonDecode(utf8.decode(files['config.json']!)) as Map<String, dynamic>;
  final old = await readConfig(tv);
  final pictures = [for (final name in files.keys) if (name == 'wallpaper.jpg' || _picture.hasMatch(name)) name]..sort();
  await _clearWallpapers(tv);
  for (final (i, name) in pictures.indexed) {
    progress?.call(i * 100 ~/ (pictures.length + 1));
    await _put(tv, files[name]!, name);
  }
  await _writeConfig(tv, {..._keepPersonal(old), ...config}); // a theme's own values win
  await _restartLauncher(tv);
}

Future<void> resetTheme(Tv tv) async {
  final old = await readConfig(tv);
  await _clearWallpapers(tv);
  await _writeConfig(tv, _keepPersonal(old));
  await _restartLauncher(tv);
}

Future<List<String>> dock(Tv tv) async => switch ((await readConfig(tv))['dock_apps']) {
      final List<dynamic> list => [for (final p in list) if (p is String) p],
      _ => [],
    };

Future<void> setDock(Tv tv, List<String> packages) async {
  if (packages.length > 8) throw const Refused('Dock nhận tối đa 8 ứng dụng.');
  packages.forEach(checkPackage);
  await _writeConfig(tv, {...await readConfig(tv), 'dock_apps': packages});
  await _restartLauncher(tv);
}

// --- recording -------------------------------------------------------------------------------

const _recording = '/data/local/tmp/cyt-record.mp4';

/// Records on the TV, hands the finished file to [save], and removes it from the TV either way.
Future<void> record(Tv tv, int seconds, Future<void> Function(String path) save) async {
  final length = seconds.clamp(3, 60);
  try {
    await tv.shell('screenrecord --time-limit $length --bit-rate 6000000 $_recording', timeout: long);
    if ((await tv.shell('[ -s $_recording ] && echo yes')).trim().isEmpty) {
      throw const Failed('TV không quay được màn hình.');
    }
    await save(_recording);
  } finally {
    await tv.shell('rm -f $_recording');
  }
}
