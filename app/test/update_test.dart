import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/install.dart';
import 'package:quanlytv/replace.dart';
import 'package:quanlytv/tv/tv.dart' show Failed;
import 'package:quanlytv/update.dart';
import 'package:quanlytv/version.dart';

import '../tool/demo_tv.dart';

const _apk = 'QuanLyTV-android.apk';

void main() {
  test('the version in the app is the one it is built as', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains(RegExp('^version: ${RegExp.escape(appVersion)}\\+', multiLine: true)));
  });

  test('versions are compared as numbers', () {
    expect(isNewer('1.10.0', '1.9.9'), isTrue);
    expect(isNewer('2.0.0', '1.99.99'), isTrue);
    expect(isNewer('1.1.0', '1.1.0'), isFalse);
    expect(isNewer('1.0.9', '1.1.0'), isFalse);
  });

  test('the notes lose their Markdown and the part about installing', () {
    expect(plainNotes('**Mới**\r\n\r\n- **Phím**: `nhanh`, xem [README](https://a.b/c)\r\n\r\n---\r\n\r\n| Tệp |'),
        'Mới\n\n• Phím: nhanh, xem README');
  });

  Map<String, dynamic> release({String tag = 'v1.2.0', String? url, String? digest, Object? size = 5}) => {
        'tag_name': tag,
        'draft': false,
        'prerelease': false,
        'body': 'Tin mới',
        'assets': [
          {'name': _apk, 'browser_download_url': url, 'digest': digest ?? 'sha256:${'a' * 64}', 'size': size}
        ],
      };

  test('a file is taken only from this repository and only with its checksum', () {
    const good = 'https://github.com/blackcatxhan/QuanLyTV/releases/download/v1.2.0/$_apk';
    expect(Release.parse(release(url: good), _apk)!.file!.url, good);
    expect(Release.parse(release(url: 'https://github.com/someone/else/releases/download/v1.2.0/$_apk'), _apk)!.file, isNull);
    expect(Release.parse(release(url: good, digest: 'null'), _apk)!.file, isNull);
    expect(Release.parse(release(url: good), null)!.file, isNull, reason: 'an iPhone gets the page');
    expect(Release.parse(release(url: good, tag: 'v2-beta'), _apk), isNull);
    expect(Release.parse({...release(url: good), 'prerelease': true}, _apk), isNull);
    expect(Release.parse(['?'], _apk), isNull);
  });

  group('over the network', () {
    late HttpServer server;
    late DemoStore store;
    late DemoInstaller installer;
    late DateTime clock;
    var asked = 0;
    var tag = 'v1.2.0';
    var sent = 'hello';
    // sha256 of "hello"
    const sum = 'sha256:2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824';

    setUp(() async {
      asked = 0;
      tag = 'v1.2.0';
      sent = 'hello';
      clock = DateTime(2027);
      store = DemoStore();
      installer = DemoInstaller();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        if (request.uri.path == '/latest') {
          asked++;
          request.response.write(jsonEncode(
              release(tag: tag, url: 'http://127.0.0.1:${server.port}/files/$_apk', digest: sum)));
        } else {
          request.response.write(sent);
        }
        request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    Updater make([String version = '1.1.0']) => Updater(
        store: store, installer: installer, version: version, now: () => clock,
        feed: 'http://127.0.0.1:${server.port}/latest', from: 'http://127.0.0.1:${server.port}/files/');

    test('a newer version is found, fetched, checked and installed', () async {
      final updater = make();
      await updater.start();
      expect(updater.state, UpdateState.available);
      expect(updater.latest!.version, '1.2.0');
      await updater.update();
      expect(updater.message, '');
      expect(installer.done, ['prepare', 'install 1.2.0 5']);
    });

    test('the version in use is not offered again', () async {
      final updater = make('1.2.0');
      await updater.check();
      expect(updater.state, UpdateState.current);
      expect(updater.available, isFalse);
    });

    test('a file that is not the released one is never installed', () async {
      for (final other in ['jello', 'hel', 'hello there']) {
        sent = other;
        installer.done.clear();
        final updater = make();
        await updater.check();
        await updater.update();
        expect(updater.state, UpdateState.failed, reason: other);
        expect(installer.done, ['prepare'], reason: other);
      }
    });

    test('GitHub is asked once a day, or again while a newer version waits', () async {
      tag = 'v1.1.0';
      await make().start();
      await make().start();
      expect(asked, 1);
      clock = clock.add(const Duration(days: 1));
      tag = 'v1.2.0';
      await make().start();
      expect(asked, 2);
      await make().start();
      expect(asked, 3, reason: 'the person has not updated yet');
      await make('1.2.0').start();
      expect(asked, 3);
    });

    test('nothing is asked once the person turned it off', () async {
      await make().setAuto(false);
      final updater = make();
      await updater.start();
      expect(updater.auto, isFalse);
      expect(asked, 0);
    });

    test('no network is no news at the start, and an answer when asked', () async {
      final updater = make();
      await server.close(force: true);
      await updater.start();
      expect(updater.state, UpdateState.idle);
      await updater.check();
      expect(updater.state, UpdateState.failed);
      expect(updater.message, contains('GitHub'));
    });
  });

  group('the new version takes the place of the old one', () {
    late Directory box, from, to;
    File at(Directory folder, String name) => File('${folder.path}/$name');
    void put(Directory folder, String name, String text) => at(folder, name)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    setUp(() {
      box = Directory.systemTemp.createTempSync('quanlytv thay');
      from = Directory('${box.path}/moi')..createSync();
      to = Directory('${box.path}/Quản lý TV')..createSync();
      put(from, programName, 'new');
      put(from, 'data/app.so', 'new');
      put(from, 'data/more/added.txt', 'new');
      put(to, programName, 'old');
      put(to, 'data/app.so', 'old');
      put(to, 'ghi chú của tôi.txt', 'mine');
    });
    tearDown(() => box.deleteSync(recursive: true));

    test('after being unpacked in a folder with Vietnamese letters', () async {
      if (!Platform.isWindows) return;
      final place = Directory('${box.path}/Người dùng Hiền')..createSync();
      final zip = File('${place.path}/ban.zip');
      final made = await Process.run('${Platform.environment['SystemRoot']}\\System32\\tar.exe',
          ['-a', '-cf', 'ban.zip', programName, 'data'], workingDirectory: from.path);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      at(from, 'ban.zip').renameSync(zip.path);
      final fresh = Directory('${place.path}/moi')..createSync();
      expect(await WindowsInstaller.unpack(zip, fresh), 0);
      expect(at(fresh, 'data/more/added.txt').readAsStringSync(), 'new');
    });

    test('and leaves what is not its own', () async {
      await replaceProgram(from, to);
      expect(at(to, programName).readAsStringSync(), 'new');
      expect(at(to, 'data/app.so').readAsStringSync(), 'new');
      expect(at(to, 'data/more/added.txt').readAsStringSync(), 'new');
      expect(at(to, 'ghi chú của tôi.txt').readAsStringSync(), 'mine');
      expect(Directory('${to.path}/.ban-cu').existsSync(), isFalse);
    });

    test('and puts it back when a file cannot be written', () async {
      put(from, 'z/file.txt', 'new');
      put(to, 'z', 'a file where a folder should go');
      await expectLater(replaceProgram(from, to), throwsA(isA<Failed>()));
      expect(at(to, programName).readAsStringSync(), 'old');
      expect(at(to, 'data/app.so').readAsStringSync(), 'old');
      expect(at(to, 'data/more/added.txt').existsSync(), isFalse);
      expect(Directory('${to.path}/.ban-cu').existsSync(), isFalse);
    });

    test('and mends an attempt that was cut short', () async {
      at(to, programName).renameSync((at(to, '.ban-cu/$programName')..parent.createSync()).path);
      put(to, programName, 'half');
      await replaceProgram(from, to);
      expect(at(to, programName).readAsStringSync(), 'new');
      expect(Directory('${to.path}/.ban-cu').existsSync(), isFalse);
    });

    test('and touches nothing while the old one is open', () async {
      if (!Platform.isWindows) return;
      // A running program is locked by Windows; a copy of one stands in for ours.
      File('${Platform.environment['SystemRoot']}\\System32\\PING.EXE').copySync(at(to, programName).path);
      final running = await Process.start(at(to, programName).path, ['-n', '30', '127.0.0.1']);
      try {
        await expectLater(replaceProgram(from, to, patience: const Duration(milliseconds: 500)), throwsA(isA<Failed>()));
        expect(at(to, 'data/app.so').readAsStringSync(), 'old');
        final waiting = replaceProgram(from, to);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        running.kill();
        await waiting;
        expect(at(to, programName).readAsStringSync(), 'new');
      } finally {
        running.kill();
        await running.exitCode;
      }
    });
  });
}
