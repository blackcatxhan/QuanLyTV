import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'adb_tv.dart';
import 'store.dart';
import 'tv/discovery.dart';
import 'tv/extras.dart' as extras;
import 'tv/guard.dart' as guard;
import 'tv/keypad.dart';
import 'tv/live.dart';
import 'tv/names.dart';
import 'tv/ops.dart' as ops;
import 'tv/tune.dart' as tune;
import 'tv/tv.dart';

enum Phase { idle, connecting, askAllow, connected, reconnecting }

enum JobState { waiting, running, done, failed }

class Job {
  Job(this.doing, this.did, this.name, this._work);

  /// Words for the card: "Đang cài", "Đã cài", and what it is about.
  final String doing, did, name;
  final Future<void> Function(Tv tv, Job job) _work;
  JobState state = JobState.waiting;

  /// Null while there is nothing to count.
  int? percent;
  String stage = '';
  String message = '';

  /// A file this job left on the device, offered to the share sheet.
  String? file;
}

class Notice {
  const Notice(this.text, {this.bad = false});
  final String text;
  final bool bad;
}

/// The one TV the app is talking to, and everything the screens show about it.
class Session extends ChangeNotifier {
  Session({
    required this.store,
    required this.shelf,
    required this.library,
    required this.link,
    this.decoder,
    this.find = _findTvs,
    this.beat = const Duration(seconds: 3),
  });

  final Store store;
  final Shelf shelf;
  final Library library;
  final Connector link;

  /// Null where the app cannot show video; the glass then gets single pictures.
  final VideoDecoder? decoder;
  final Future<List<String>> Function() find;
  final Duration beat;

  static Future<List<String>> _findTvs() async => scan(await localPrefixes());

  Phase phase = Phase.idle;
  String host = '';
  String error = '';
  ops.TvInfo info = const ops.TvInfo();
  List<ops.TvApp> apps = [];
  Map<String, extras.AppDetail> details = {};
  Map<String, extras.Usage> usage = {};
  List<SavedTv> saved = [];
  List<String> found = [];
  bool scanning = false, scanned = false;
  List<double> ram = [];
  Job? job;
  final waiting = Queue<Job>();

  /// The latest picture of the TV's screen, and why there is none.
  final frame = ValueNotifier<Uint8List?>(null);
  final frameProblem = ValueNotifier<String>('');

  /// The texture with the TV's video on it. It keeps its last picture until a newer one is in [frame].
  final video = ValueNotifier<int?>(null);

  final _notices = StreamController<Notice>.broadcast();
  Stream<Notice> get notices => _notices.stream;
  void say(String text, {bool bad = false}) => _notices.add(Notice(text, bad: bad));

  /// What this app has turned off on this TV.
  List<String> turnedOff = [];
  String _serial = '';

  TvLink? _tv;
  Keypad? _keypad;
  Timer? _pulse;
  int _turn = 0;
  int _attempt = 0;
  bool _refreshing = false, _away = false, _disposed = false;

  bool get connected => phase == Phase.connected;
  bool get busy => job?.state == JobState.running;
  String nameOf(String package) {
    final label = details[package]?.label ?? '';
    return label.isEmpty ? guessName(package) : label;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pulse?.cancel();
    _stopVideo();
    _tv?.close();
    decoder?.close();
    _notices.close();
    frame.dispose();
    frameProblem.dispose();
    video.dispose();
    super.dispose();
  }

  // --- connecting ----------------------------------------------------------------------------

  Future<void> start() async {
    saved = await store.tvs();
    _changed();
    if (saved.isNotEmpty) await connect(saved.first.host, serial: saved.first.serial);
  }

  /// Connect to [address]. With a [serial], a TV that moved to another address is looked for as well.
  Future<void> connect(String address, {String? serial}) async {
    final target = address.trim();
    if (!isHomeAddress(target)) {
      error = 'Hãy nhập địa chỉ IP trong mạng nhà, ví dụ 192.168.1.50.';
      return _changed();
    }
    final attempt = ++_attempt;
    _drop();
    host = target;
    phase = Phase.connecting;
    error = '';
    _changed();
    try {
      await _open(target, attempt);
    } on Failed catch (e) {
      if (attempt != _attempt) return;
      if (serial != null && await _lookFor(serial, target, attempt)) return;
      if (attempt != _attempt) return;
      phase = Phase.idle;
      error = 'Không kết nối được $target. TV đã bật và đã bật gỡ lỗi mạng chưa? (${e.message})';
      _changed();
    }
  }

  Future<void> _open(String target, int attempt) async {
    final tv = await link(target, onAskAllow: () {
      if (attempt != _attempt || phase == Phase.reconnecting) return;
      phase = Phase.askAllow;
      _changed();
    });
    if (attempt != _attempt || _disposed) return tv.close();
    _tv = tv;
    _noVideo = _heavyOnly = false;
    host = target;
    unawaited(tv.done.then((_) => _onLost(tv)));
    info = await ops.status(tv);
    final serial = (await tv.shell('getprop ro.serialno')).trim();
    final off = await store.turnedOff(_serial = serial.isEmpty ? target : serial);
    if (attempt != _attempt) return;
    turnedOff = off;
    phase = Phase.connected;
    error = '';
    if (Keypad.helps(info.sdk)) unawaited((_keypad = Keypad(tv, library.keys)).open());
    _changed();
    await _remember(SavedTv(serial: serial.isEmpty ? target : serial, host: target, model: info.model));
    _pulse ??= Timer.periodic(beat, (_) => _onPulse());
    unawaited(refresh());
  }

  Future<bool> _lookFor(String serial, String old, int attempt) async {
    await search();
    for (final other in found.where((h) => h != old)) {
      if (attempt != _attempt) return true;
      try {
        final tv = await link(other);
        final same = (await tv.shell('getprop ro.serialno')).trim() == serial;
        tv.close();
        if (!same) continue;
        await _open(other, attempt);
        return true;
      } on Failed {
        continue;
      }
    }
    return false;
  }

  Future<void> _remember(SavedTv tv) async {
    saved = [tv, ...saved.where((other) => other.serial != tv.serial && other.host != tv.host)];
    await store.remember(saved);
    _changed();
  }

  Future<void> forget(SavedTv tv) async {
    saved = [...saved.where((other) => other.serial != tv.serial)];
    await store.remember(saved);
    _changed();
  }

  Future<void> search() async {
    if (scanning) return;
    scanning = true;
    found = [];
    _changed();
    try {
      found = await find();
    } on Exception {
      found = [];
    } finally {
      scanning = false;
      scanned = true;
      _changed();
    }
  }

  void _drop() {
    final tv = _tv;
    _tv = null; // first, so its end is not mistaken for a lost connection
    _keypad = null; // ends with the connection
    tv?.close();
    info = const ops.TvInfo();
    apps = [];
    details = {};
    usage = {};
    turnedOff = [];
    ram = [];
    frame.value = null;
    frameProblem.value = '';
    _stopVideo();
    video.value = null;
  }

  void disconnect() {
    _attempt++;
    _drop();
    phase = Phase.idle;
    error = '';
    _changed();
  }

  void _onLost(TvLink tv) {
    if (_disposed || !identical(tv, _tv)) return;
    _tv = null;
    _keypad = null;
    _stopVideo();
    phase = Phase.reconnecting;
    _changed();
    if (!_away) unawaited(_recover());
  }

  /// Wi-Fi blinks, and a phone closes an app's connections while it is in the background. Two quiet tries
  /// come before the person hears about it.
  Future<void> _recover() async {
    final attempt = ++_attempt;
    String why = '';
    for (var turn = 0; turn < 2; turn++) {
      if (turn > 0) await Future<void>.delayed(const Duration(seconds: 2));
      if (attempt != _attempt || _disposed) return;
      try {
        return await _open(host, attempt);
      } on Failed catch (e) {
        why = e.message;
      }
    }
    if (attempt != _attempt || _disposed) return;
    _drop();
    phase = Phase.idle;
    error = 'Mất kết nối với TV. ($why)';
    _changed();
  }

  void pause() {
    _away = true;
    _stopVideo(); // the system takes the decoder away from an app in the background
  }

  Future<void> resume() async {
    if (!_away) return;
    _away = false;
    if (phase == Phase.reconnecting) return _recover();
    // The system may have closed the connection without telling us; asking finds out.
    try {
      await _tv?.shell('echo', timeout: const Duration(seconds: 3));
    } on Failed {
      // reported through _onLost
    }
  }

  // --- keeping up with the TV ------------------------------------------------------------------

  Future<void> _onPulse() async {
    if (_away || !connected || busy || _refreshing) return;
    await refresh(withApps: ++_turn % 4 == 0);
  }

  Future<void> refresh({bool withApps = true}) async {
    final tv = _tv;
    if (tv == null || _refreshing) return;
    _refreshing = true;
    try {
      final news = await ops.status(tv);
      final list = withApps ? await ops.apps(tv) : apps;
      if (!identical(tv, _tv)) return;
      info = news;
      apps = list;
      if (news.ramUsed case final used?) ram = [...ram.skip(ram.length >= 40 ? 1 : 0), used];
      _changed();
      final unknown = [for (final app in apps) if (!details.containsKey(app.package)) app.package];
      if (unknown.isEmpty) return;
      final described = await extras.appDetails(tv, await library.helper(), unknown);
      if (!identical(tv, _tv)) return;
      // Also remember the ones the TV could not describe, so they are not asked about again.
      details = {...details, for (final p in unknown) p: described[p] ?? const extras.AppDetail()};
      _changed();
    } on Failed {
      // a lost connection is handled in _onLost; anything else is asked again at the next beat
    } finally {
      _refreshing = false;
    }
  }

  bool _grabbing = false;

  /// This TV only gives PNG pictures.
  bool _heavyOnly = false;

  Future<void> grab() async {
    final tv = _tv;
    if (tv == null || _grabbing || _away || busy) return;
    _grabbing = true;
    try {
      Uint8List? picture;
      if (!_heavyOnly) {
        picture = await extras.glimpse(tv);
        if (picture == null && identical(tv, _tv)) _heavyOnly = true;
      }
      picture ??= await extras.screenshot(tv);
      if (identical(tv, _tv) && !_disposed) {
        frame.value = picture;
        if (_live == null) video.value = null;
        frameProblem.value = '';
      }
    } on Failed catch (e) {
      if (identical(tv, _tv) && !_disposed) {
        frame.value = null;
        if (_live == null) video.value = null;
        frameProblem.value = e.message;
      }
    } finally {
      _grabbing = false;
    }
  }

  LiveVideo? _live;
  Object? _viewer;
  bool _noVideo = false;

  /// Keep the TV's video running for [viewer]. False when there is none to be had now: ask for pictures.
  bool watch(Object viewer) {
    final tv = _tv, decoder = this.decoder;
    if (tv == null || decoder == null || _noVideo || _away || busy) {
      unwatch(viewer);
      return false;
    }
    _viewer = viewer;
    if (_live == null) unawaited(_play(tv, decoder));
    return true;
  }

  /// Only the last one watching can stop it: the full screen takes over from the page below it.
  void unwatch(Object viewer) {
    if (identical(viewer, _viewer)) _stopVideo();
  }

  void _stopVideo() {
    _live?.stop();
    _live = _viewer = null;
  }

  Future<void> _play(Tv tv, VideoDecoder decoder) async {
    late final LiveVideo live;
    live = _live = LiveVideo(tv, decoder, screen: info.screen, onPicture: (texture) {
      if (_disposed || !identical(live, _live)) return;
      video.value = texture;
      frameProblem.value = '';
    });
    try {
      await live.run();
    } on Exception {
      if (!identical(live, _live)) return;
      _stopVideo();
      _noVideo = true; // until the next connection
    }
  }

  // --- doing things ----------------------------------------------------------------------------

  /// Run one quick action. Returns null and tells the person when it did not work.
  Future<T?> act<T>(Future<T> Function(Tv tv) work, {String? done}) async {
    final tv = _tv;
    if (tv == null) {
      say(phase == Phase.reconnecting ? 'Đang nối lại với TV.' : 'Chưa kết nối TV.', bad: true);
      return null;
    }
    try {
      final result = await work(tv);
      if (done != null) say(done);
      return result;
    } on Refused catch (e) {
      say(e.message, bad: true);
    } on Failed catch (e) {
      say(e.message, bad: true);
    }
    return null;
  }

  Future<bool> press(String key) => tell((tv) => ops.key(tv, key, _keypad));

  /// [points] are fractions of the picture: one place to tap, or two to swipe between.
  Future<bool> touch(List<double> points) => tell((tv) => extras.tap(tv, info.screen, points, _keypad));

  Future<bool> tell(Future<void> Function(Tv tv) work, {String? done, bool refreshApps = false}) async {
    final ok = await act((tv) async {
      await work(tv);
      return true;
    }, done: done);
    if (ok != null && refreshApps) unawaited(refresh());
    return ok ?? false;
  }

  Future<void> loadUsage() async {
    final read = await act(extras.usage);
    if (read != null) {
      usage = read;
      _changed();
    }
  }

  // --- long jobs, one after another ------------------------------------------------------------

  void _enqueue(Job next) {
    if (_tv == null) return say('Hãy kết nối TV trước.', bad: true);
    waiting.add(next);
    if (!busy) unawaited(_work());
    _changed();
  }

  Future<void> _work() async {
    while (waiting.isNotEmpty) {
      final now = job = waiting.removeFirst();
      now.state = JobState.running;
      _changed();
      try {
        final tv = _tv;
        if (tv == null) throw const Failed('Mất kết nối với TV.');
        await now._work(tv, now);
        now.state = JobState.done;
      } on Refused catch (e) {
        _failed(now, e.message);
      } on Failed catch (e) {
        _failed(now, e.message);
      } on IOException {
        _failed(now, 'Không đọc hoặc ghi được tệp trên thiết bị này.');
      }
      _changed();
    }
    unawaited(refresh());
  }

  void _failed(Job job, String message) => job
    ..state = JobState.failed
    ..message = message;

  void dismissJob() {
    if (busy) return;
    job = null;
    _changed();
  }

  Progress _progress(Job job, [String? after]) => (percent) {
        if (percent == job.percent) return;
        job.percent = percent;
        if (percent == 100 && after != null) {
          job
            ..stage = after
            ..percent = null;
        }
        _changed();
      };

  void installFile(String name, int size, Stream<List<int>> Function() open) {
    if (!name.toLowerCase().endsWith('.apk')) return say('$name không phải tệp .apk', bad: true);
    _enqueue(Job('Đang cài', 'Đã cài', name, (tv, job) async {
      job.stage = 'Đang gửi sang TV';
      await guard.install(tv, open(), size, progress: _progress(job, 'Đang cài trên TV'));
      details = {}; // an update may change a name or an icon
    }));
  }

  void installLink(String link) {
    final url = link.trim();
    try {
      ops.checkUrl(url);
    } on Refused catch (e) {
      return say(e.message, bad: true);
    }
    final last = Uri.tryParse(url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
    _enqueue(Job('Đang cài', 'Đã cài', last ?? url, (tv, job) async {
      final temp = await Directory.systemTemp.createTemp('quanlytv');
      try {
        job.stage = 'Đang tải từ link';
        final apk = File('${temp.path}/download.apk');
        await _fetch(url, apk, _progress(job));
        job
          ..stage = 'Đang gửi sang TV'
          ..percent = 0;
        await guard.install(tv, apk.openRead(), await apk.length(), progress: _progress(job, 'Đang cài trên TV'));
        details = {};
      } finally {
        await temp.delete(recursive: true);
      }
    }));
  }

  void upload(String name, int size, Stream<List<int>> Function() open, String folder, {void Function()? after}) {
    _enqueue(Job('Đang chép lên TV', 'Đã chép', name, (tv, job) async {
      final target = ops.safeChild(folder, name);
      await tv.push(open(), size, target, progress: _progress(job));
      job.message = target;
      after?.call();
    }));
  }

  /// Copy [source] off the TV into a new file; a copy that broke off is not left behind.
  Future<File> _save(Tv tv, String source, String name, Progress progress) async {
    final file = await shelf.blank(name);
    final out = await file.open(mode: FileMode.write);
    var whole = false;
    try {
      await tv.pull(source, (part) async => out.writeFrom(part), progress: progress);
      whole = true;
    } finally {
      await out.close();
      if (!whole) await file.delete();
    }
    return file;
  }

  Future<void> _keep(Job job, File file, Kind kind) async {
    final kept = await shelf.keep(file, kind);
    job
      ..message = kept.where
      ..file = kept.path;
  }

  void download(String path) {
    final name = path.split('/').last;
    _enqueue(Job('Đang tải về', 'Đã tải về', name, (tv, job) async {
      await _keep(job, await _save(tv, ops.safePath(path), name, _progress(job)), Kind.file);
    }));
  }

  void backup(String package) {
    _enqueue(Job('Đang sao lưu APK', 'Đã sao lưu', nameOf(package), (tv, job) async {
      final paths = await ops.apkPaths(tv, package);
      for (final (i, path) in paths.indexed) {
        final part = path.split('/').last;
        job.stage = paths.length > 1 ? 'Tệp ${i + 1} trên ${paths.length}' : '';
        final name = part == 'base.apk' ? '$package.apk' : '$package-$part';
        await _keep(job, await _save(tv, path, name, _progress(job)), Kind.file);
      }
    }));
  }

  static String _stamp() =>
      DateTime.now().toIso8601String().substring(0, 19).replaceAll('T', '-').replaceAll(':', '');

  void record(int seconds) {
    _enqueue(Job('Đang quay màn hình', 'Đã quay', '$seconds giây', (tv, job) async {
      await extras.record(tv, seconds, (path) async {
        job.stage = 'Đang tải video về';
        await _keep(job, await _save(tv, path, 'quay-${_stamp()}.mp4', _progress(job)), Kind.video);
      });
    }));
  }

  void savePicture() {
    _enqueue(Job('Đang chụp', 'Đã chụp', 'Màn hình TV', (tv, job) async {
      final picture = await extras.screenshot(tv);
      frame.value = picture;
      final file = await shelf.blank('man-hinh-${_stamp()}.png');
      await file.writeAsBytes(picture, flush: true);
      await _keep(job, file, Kind.picture);
    }));
  }

  // --- turning off what the TV does not need ---------------------------------------------------

  Future<tune.Plan?> tunePlan() => act((tv) async => tune.plan(tv, await library.tvLists()));

  void _rememberOff(String serial, List<String> packages) {
    if (serial == _serial) turnedOff = packages;
    _changed();
  }

  void turnOff(List<String> packages) {
    final serial = _serial;
    _enqueue(Job('Đang tối ưu TV', 'Đã tối ưu TV', '${packages.length} gói', (tv, job) async {
      final before = await store.turnedOff(serial);
      var asked = <String>[];
      List<String> together(List<String> more) => {...before, ...more}.toList();
      final done = await tune.turnOff(tv, packages, progress: _progress(job), save: (list) async {
        asked = list;
        await store.rememberOff(serial, together(list));
        _rememberOff(serial, together(list));
      });
      await store.rememberOff(serial, together(done));
      _rememberOff(serial, together(done));
      if (done.length < asked.length) job.message = 'Đã tắt ${done.length} gói, TV giữ lại ${asked.length - done.length} gói';
    }));
  }

  void turnBackOn() {
    final serial = _serial, packages = turnedOff;
    _enqueue(Job('Đang hoàn tác', 'Đã hoàn tác', '${packages.length} gói', (tv, job) async {
      final left = await tune.turnOn(tv, packages, progress: _progress(job));
      await store.rememberOff(serial, left);
      _rememberOff(serial, left);
      if (left.isNotEmpty) throw Failed('TV không bật lại ${left.length} gói. Hãy thử lại sau khi khởi động lại TV.');
    }));
  }

  void uninstall(String package) => _enqueue(
      Job('Đang gỡ', 'Đã gỡ', nameOf(package), (tv, job) => guard.uninstall(tv, package)));

  void applyTheme(String name) => _enqueue(Job('Đang đổi giao diện TV', 'Đã đổi giao diện', name, (tv, job) async {
        await extras.applyTheme(tv, await library.theme(name), progress: _progress(job));
      }));

  void resetTheme() => _enqueue(
      Job('Đang đổi giao diện TV', 'Đã về giao diện gốc', 'Giao diện gốc', (tv, job) => extras.resetTheme(tv)));
}

/// Download an APK into [target], refusing a web page that only looks like one.
Future<void> _fetch(String url, File target, Progress progress) async {
  const limit = 2 * 1024 * 1024 * 1024;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 30)
    ..userAgent = 'QuanLyTV';
  try {
    final answer = await (await client.getUrl(Uri.parse(url))).close();
    if (answer.statusCode != 200) throw Failed('Không tải được liên kết (mã ${answer.statusCode}).');
    final out = await target.open(mode: FileMode.write);
    var received = 0;
    try {
      await for (final part in answer.timeout(const Duration(seconds: 30))) {
        received += part.length;
        if (received > limit) throw const Failed('Tệp lớn hơn 2 GB.');
        await out.writeFrom(part);
        if (answer.contentLength > 0) progress((received * 100 ~/ answer.contentLength).clamp(0, 100));
      }
    } finally {
      await out.close();
    }
    if (answer.contentLength > 0 && received < answer.contentLength) throw const Failed('Tải bị ngắt giữa chừng.');
  } on TimeoutException {
    throw const Failed('Tải bị ngắt giữa chừng.');
  } on IOException {
    throw const Failed('Không tải được liên kết. Kiểm tra mạng và địa chỉ.');
  } on FormatException {
    throw const Failed('Liên kết không hợp lệ.');
  } finally {
    client.close(force: true);
  }
  final head = await target.openRead(0, 2).fold<List<int>>([], (all, part) => [...all, ...part]);
  if (head.length < 2 || head[0] != 0x50 || head[1] != 0x4b) {
    throw const Failed('Liên kết này không trả về tệp APK (có thể là trang web).');
  }
}
