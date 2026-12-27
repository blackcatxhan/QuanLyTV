import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/adb/keys.dart';
import 'package:quanlytv/adb_tv.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/tv.dart';

import 'fake_tv.dart';

class FakeLink extends FakeTv implements TvLink {
  FakeLink({this.serial = 'S1'}) : super.usual() {
    answers['ro.serialno'] = '$serial\n';
    answers['ro.product.model'] = 'MiTV\n11\n30\nbo\n';
    answers['pm install'] = 'Success\n';
  }
  final String serial;
  final _done = Completer<void>();
  @override
  Future<void> get done => _done.future;
  @override
  void close() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<String> shell(String line, {Duration timeout = const Duration(seconds: 1)}) {
    if (_done.isCompleted) throw const Failed('Mất kết nối với TV.');
    return super.shell(line, timeout: timeout);
  }
}

class MemoryStore implements Store {
  @override
  Future<Map<String, dynamic>> updates() async => {};
  @override
  Future<void> rememberUpdates(Map<String, dynamic> updates) async {}
  List<SavedTv> list = [];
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
}

class TempShelf implements Shelf {
  final folder = Directory.systemTemp.createTempSync('quanlytv-test');
  @override
  Future<File> blank(String name) => File('${folder.path}/${safeName(name)}').create();
  @override
  Future<Kept> keep(File file, Kind kind) async => Kept(file.path, 'Đã lưu $kind');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tvs = <String, FakeLink Function()>{};
  final opened = <String>[];
  late MemoryStore store;
  late TempShelf shelf;
  late Session session;

  setUp(() {
    tvs.clear();
    opened.clear();
    store = MemoryStore();
    shelf = TempShelf();
    session = Session(
        store: store,
        shelf: shelf,
        library: Library(rootBundle),
        find: () async => tvs.keys.toList(),
        link: (host, {onAskAllow}) async {
          opened.add(host);
          return tvs[host]?.call() ?? (throw const Failed('không thấy'));
        });
  });
  tearDown(() {
    session.dispose();
    shelf.folder.deleteSync(recursive: true);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  test('connecting reads the TV and remembers it', () async {
    tvs['192.168.1.5'] = FakeLink.new;
    await session.connect(' 192.168.1.5 ');
    await settle();
    expect((session.phase, session.info.model, session.apps.length), (Phase.connected, 'MiTV', 3));
    expect(store.list.single.serial, 'S1');
  });

  test('an address outside the home network is refused without a connection', () async {
    for (final bad in ['8.8.8.8', 'example.com', '']) {
      await session.connect(bad);
      expect(session.phase, Phase.idle);
      expect(opened, isEmpty);
      expect(session.error, contains('mạng nhà'));
    }
  });

  test('a saved TV that moved is found again by its serial number', () async {
    store.list = [const SavedTv(serial: 'S1', host: '192.168.1.5', model: 'MiTV')];
    tvs['192.168.1.8'] = () => FakeLink(serial: 'OTHER');
    tvs['192.168.1.9'] = FakeLink.new;
    await session.start();
    expect((session.phase, session.host), (Phase.connected, '192.168.1.9'));
    expect(store.list.map((tv) => tv.host), ['192.168.1.9']);
  });

  test('a dropped connection comes back by itself, without an error', () async {
    late FakeLink first;
    tvs['192.168.1.5'] = () => first = FakeLink();
    await session.connect('192.168.1.5');
    final phases = <Phase>[];
    session.addListener(() => phases.add(session.phase));
    first.close();
    await settle();
    expect(phases.first, Phase.reconnecting);
    expect(phases, isNot(contains(Phase.idle)));
    expect((session.phase, session.error, opened.length), (Phase.connected, '', 2));
  });

  test('coming back from the background reconnects', () async {
    late FakeLink first;
    tvs['192.168.1.5'] = () => first = FakeLink();
    await session.connect('192.168.1.5');
    session.pause();
    first.close();
    await settle();
    expect((session.phase, opened.length), (Phase.reconnecting, 1)); // nothing is tried while away
    await session.resume();
    expect((session.phase, session.error), (Phase.connected, ''));
  });

  test('a TV that stays away ends in a message', () async {
    late FakeLink first;
    tvs['192.168.1.5'] = () => first = FakeLink();
    await session.connect('192.168.1.5');
    tvs.clear();
    first.close();
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    expect(session.phase, Phase.idle);
    expect(session.error, contains('Mất kết nối'));
  });

  test('disconnecting on purpose does not reconnect', () async {
    tvs['192.168.1.5'] = FakeLink.new;
    await session.connect('192.168.1.5');
    session.disconnect();
    await settle();
    expect((session.phase, opened.length), (Phase.idle, 1));
  });

  test('jobs run one after another and a refusal does not stop the next', () async {
    late FakeLink tv;
    tvs['192.168.1.5'] = () => tv = FakeLink();
    await session.connect('192.168.1.5');
    final ended = <(String, JobState)>[];
    session.addListener(() {
      final j = session.job;
      if (j != null && j.state != JobState.running && !ended.contains((j.name, j.state))) ended.add((j.name, j.state));
    });
    session.uninstall('com.gathin.tvhome');
    session.installFile('a.apk', 2, () => Stream.value([1, 2]));
    session.installFile('b.txt', 2, () => Stream.value([1, 2]));
    await settle();
    expect(ended, [('TV Home', JobState.failed), ('a.apk', JobState.done)]);
    expect(tv.sent.where((s) => s.startsWith('pm uninstall')), isEmpty);
  });

  test('a download is saved under a safe name', () async {
    tvs['192.168.1.5'] = FakeLink.new;
    await session.connect('192.168.1.5');
    session.download('/sdcard/a:b?.txt');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(session.job!.state, JobState.done, reason: session.job!.message);
    expect(File(session.job!.file!).readAsBytesSync(), Uint8List.fromList([1, 2, 3]));
    expect(session.job!.file, endsWith('a_b_.txt'));
    expect(safeName('../..'), '_');
    expect(safeName('...'), 'tep');
  });

  test('a link that gives a web page is not installed', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => request.response
      ..write(request.uri.path == '/ok.apk' ? 'PK apk' : '<html>')
      ..close());
    late FakeLink tv;
    tvs['192.168.1.5'] = () => tv = FakeLink();
    await HttpOverrides.runZoned(() async {
      await session.connect('192.168.1.5');
      session.installLink('http://127.0.0.1:${server.port}/page.apk');
      session.installLink('http://127.0.0.1:${server.port}/ok.apk');
      session.installLink('file:///etc/passwd');
      expect(session.waiting.length, 1);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }, createHttpClient: (context) => _RealHttp().createHttpClient(context));
    expect(session.job!.state, JobState.done, reason: session.job!.message);
    expect(tv.sent.where((s) => s.contains('pm install')), hasLength(1));
    await server.close(force: true);
  });

  test('the themes and the helper are in the app', () async {
    final names = await session.library.themes();
    expect(names, containsAll(['default', 'aerial', 'weeb']));
    expect((await session.library.theme('aerial')).keys, containsAll(['config.json', 'wallpapers/captions.txt']));
    expect((await session.library.helper()).length, 3360);
  });
}

class _RealHttp extends HttpOverrides {}
