import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/tv/discovery.dart';
import 'package:quanlytv/tv/extras.dart' as extras;
import 'package:quanlytv/tv/guard.dart' as guard;
import 'package:quanlytv/tv/names.dart';
import 'package:quanlytv/tv/ops.dart' as ops;
import 'package:quanlytv/tv/tv.dart';

import 'package:quanlytv/tv/keypad.dart';
import 'fake_tv.dart';

final refused = throwsA(isA<Refused>());
final failed = throwsA(isA<Failed>());

void main() {
  group('removing and installing', () {
    test('removes an app of the person', () async {
      final tv = FakeTv.usual({'pm uninstall': 'Success\n'});
      await guard.uninstall(tv, 'com.example.app');
      expect(tv.sent, contains('pm uninstall com.example.app'));
    });

    test('system apps, the launcher and the current Home stay, whatever is asked of them', () async {
      for (final package in ['com.android.systemui', 'com.gathin.tvhome', 'com.other.home']) {
        for (final action in [guard.uninstall, ops.disable, ops.clearData]) {
          final tv = FakeTv.usual();
          await expectLater(action(tv, package), refused);
          expect(tv.sent.where((s) => RegExp('pm (uninstall|disable|clear)').hasMatch(s)), isEmpty, reason: package);
        }
      }
    });

    test('text that is not a package name is never sent', () async {
      final tv = FakeTv.usual();
      for (final bad in ['com.example.app; reboot', 'com.example.app\n', 'com.example.app\nreboot', 'reboot', '', r'a.$(id)']) {
        for (final action in [guard.uninstall, ops.disable, ops.clearData, ops.enable, ops.launch, ops.forceStop, ops.apkPaths]) {
          await expectLater(action(tv, bad), refused);
        }
      }
      expect(tv.sent, isEmpty);
    });

    test('nothing is removed when Home cannot be read', () async {
      await expectLater(guard.uninstall(FakeTv.usual()..answers['resolve-activity'] = '', 'com.example.app'), refused);
    });

    test('a failed removal says why', () async {
      await expectLater(guard.uninstall(FakeTv.usual({'pm uninstall': 'Failure [DELETE_FAILED]\n'}), 'com.example.app'),
          throwsA(isA<Failed>().having((e) => e.message, 'message', contains('DELETE_FAILED'))));
    });

    test('an APK is sent, installed, and its copy removed', () async {
      final tv = FakeTv({'pm install': 'Success\n'});
      await guard.install(tv, Stream.value([1, 2]), 2);
      expect(tv.sent.first, startsWith('--push '));
      expect(tv.sent[1], allOf(contains('pm install -r'), contains('rm -f')));
    });

    test('a refused install is explained and keeps its code', () async {
      final tv = FakeTv({'pm install': 'Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]\n'});
      await expectLater(guard.install(tv, Stream.value([1]), 1),
          throwsA(isA<Failed>().having((e) => e.message, 'message', allOf(contains('Gỡ bản cũ'), contains('UPDATE_INCOMPATIBLE')))));
    });
  });

  group('operations', () {
    test('typed text cannot run a second command', () async {
      final tv = FakeTv();
      await ops.typeText(tv, "a b'; reboot");
      expect(tv.sent, ["input text 'a%sb'\"'\"';%sreboot'"]);
    });

    test('accents, unknown keys and other links are refused before anything is sent', () async {
      final tv = FakeTv();
      await expectLater(ops.typeText(tv, 'tiếng'), refused);
      await expectLater(ops.typeText(tv, 'a\nb'), refused);
      await expectLater(ops.typeText(tv, 'a' * 501), refused);
      await expectLater(ops.key(tv, 'x; reboot'), refused);
      await expectLater(ops.key(tv, '12'), refused);
      await expectLater(ops.openUrl(tv, 'file:///x'), refused);
      await expectLater(ops.openUrl(tv, 'http://a\nreboot'), refused);
      expect(tv.sent, isEmpty);
    });

    test('keys are sent by name, digits too', () async {
      final tv = FakeTv();
      await ops.key(tv, 'ok');
      await ops.key(tv, '7');
      expect(tv.sent, ['input keyevent KEYCODE_DPAD_CENTER', 'input keyevent KEYCODE_7']);
    });

    test('files stay inside /sdcard and system folders stay', () async {
      final tv = FakeTv();
      for (final path in [
        '/system', '/sdcard/../data', '/sdcard', '/sdcard/', '//sdcard', '/sdcard/./', '/sdcard/Android/', //
        '/sdcard/Android/data', 'sdcard/x', '', '/sdcardx', '/sdcard/a\nb',
      ]) {
        await expectLater(ops.delete(tv, path), refused, reason: path);
      }
      expect(tv.sent, isEmpty);
    });

    test('file names with spaces, quotes and accents stay one word', () async {
      final tv = FakeTv();
      await ops.delete(tv, "/sdcard/Phim hay/it's \$(reboot) đây.mkv");
      expect(tv.sent, ["rm -rf '/sdcard/Phim hay/it'\"'\"'s \$(reboot) đây.mkv' 2>&1"]);
      expect(() => ops.safeChild('/sdcard', '../x'), refused);
      expect(() => ops.safeChild('/sdcard', '..'), refused);
    });

    test('a listing is read folders first', () {
      final entries = ops.parseListing('total 8\n-rw-rw---- 1 root sdcard_rw 12 2026-01-02 10:00 b\\ file.txt\n'
          'drwxrwx--x 2 root sdcard_rw 4096 2026-01-02 10:00 Movies\r\n');
      expect([for (final e in entries) (e.name, e.folder)], [('Movies', true), ('b file.txt', false)]);
    });

    test('the status of the TV is read, whatever is missing', () {
      final info = ops.parseStatus('MiTV\n11\n30\nbo\nPhysical size: 1920x1080\n86400.52 100.10\n'
          '/dev/block/dm-3 5000000 3000000 2000000 60% /data\nMemTotal:  2000000 kB\nMemAvailable:  500000 kB\n'
          '    mResumedActivity: ActivityRecord{1a u0 com.example.app/.Main t5}\n');
      expect((info.model, info.android, info.sdk, info.board, info.screen, info.front),
          ('MiTV', '11', '30', 'bo', '1920x1080', 'com.example.app'));
      expect((info.uptime, info.ramUsed, info.diskUsed), (86400, 0.75, 0.6));
      expect(ops.parseStatus('  topResumedActivity=ActivityRecord{1a u0 a.b/.C t5}').front, '');
      expect(ops.parseStatus('a\nb\nc\nd\n  topResumedActivity=ActivityRecord{1a u0 a.b/.C t5}').front, 'a.b');
      expect(ops.parseStatus('').ramUsed, isNull);
    });

    test('the app list marks what may not be removed', () async {
      final tv = FakeTv.usual({'packages -d': 'package:com.example.app\n'});
      expect({for (final a in await ops.apps(tv)) a.package: (a.removable, a.disabled)},
          {'com.example.app': (true, true), 'com.gathin.tvhome': (false, false), 'com.other.home': (false, false)});
    });
  });

  group('extras', () {
    test('bad values are refused before anything is sent', () async {
      final tv = FakeTv();
      await expectLater(extras.setDns(tv, 'hostname', 'a.com; reboot'), refused);
      await expectLater(extras.setDns(tv, 'hostname', 'a.com\nreboot'), refused);
      await expectLater(extras.setDns(tv, 'x'), refused);
      await expectLater(extras.setVolume(tv, 500), refused);
      await expectLater(extras.setTimeout(tv, 1), refused);
      await expectLater(extras.setSleepTimer(tv, 601), refused);
      await expectLater(extras.tap(tv, '1920x1080', [2, 0]), refused);
      await expectLater(extras.tap(tv, '', [0, 0]), refused);
      await expectLater(extras.setDock(tv, List.filled(9, 'a.b')), refused);
      await expectLater(extras.setDock(tv, ['a;b']), refused);
      await expectLater(extras.appDetails(tv, Uint8List(1), ['a;b']), refused);
      expect(tv.sent, isEmpty);
    });

    test('a tap is scaled to the screen of the TV', () async {
      final tv = FakeTv();
      await extras.tap(tv, '1920x1080', [.5, .25]);
      await extras.tap(tv, '1920x1080', [0, 0, 1, 1]);
      expect(tv.sent, ['input tap 960 270', 'input swipe 0 0 1920 1080']);
    });

    test('sizes and memory are read', () async {
      final used = await extras.usage(FakeTv({
        'diskstats': 'Package Names: ["a.b"]\nApp Sizes: [10]\nApp Data Sizes: [5]\nCache Sizes: [1]\n',
        'meminfo': 'Total PSS by process:\n      1,000K: a.b (pid 1)\n          2K: a.b:service (pid 2)\n'
            'Total PSS by OOM adjustment:\n      9,000K: a.b (pid 1)\n',
      }));
      expect((used['a.b']!.size, used['a.b']!.ram), (16, 1002 * 1024));
    });

    test('names and icons are read, broken lines skipped', () {
      String b(String s) => base64.encode(utf8.encode(s));
      final found = extras.parseDetails('noise\nCYT\ta.b\t${b('Lịch')}\t${b('1.2')}\t${b('png')}\nCYT\tc.d\t***\tx\ty\n');
      expect(found.keys, ['a.b']);
      expect((found['a.b']!.label, found['a.b']!.version), ('Lịch', '1.2'));
    });

    test('settings are read even when the TV knows none of them', () async {
      final known = await extras.settings(FakeTv({
        'media volume': '[V] volume is 12 in range [0..30]\nCYT\n300000\nhostname\ndns.google\n'
      }));
      expect((known.volume, known.maxVolume, known.timeout, known.dnsMode, known.dnsHost), (12, 30, 300000, 'hostname', 'dns.google'));
      final empty = await extras.settings(FakeTv());
      expect((empty.volume, empty.timeout, empty.dnsHost), (null, null, ''));
    });

    test('warnings ahead of the picture are cut off, and no picture is an error', () async {
      final tv = FakeTv()..picture = Uint8List.fromList([...utf8.encode('open mma failed\n'), 0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 1]);
      expect(await extras.screenshot(tv), [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 1]);
      await expectLater(extras.screenshot(FakeTv()), failed);
    });

    test('a light picture is unpacked to the same pixels', () async {
      Uint8List raw(int format, {bool colourSpace = true}) {
        final head = Uint8List(colourSpace ? 16 : 12);
        ByteData.sublistView(head)
          ..setUint32(0, 2, Endian.little)
          ..setUint32(4, 2, Endian.little)
          ..setUint32(8, format, Endian.little);
        return Uint8List.fromList([...head, 255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 9, 8, 7, 255]);
      }

      for (final colourSpace in [true, false]) {
        final tv = FakeTv()
          ..picture = Uint8List.fromList([...utf8.encode('warning\n'), ...gzip.encode(raw(1, colourSpace: colourSpace))]);
        final codec = await ui.instantiateImageCodec((await extras.glimpse(tv))!);
        final image = (await codec.getNextFrame()).image;
        expect((image.width, image.height), (2, 2));
        expect((await image.toByteData())!.buffer.asUint8List(),
            [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 9, 8, 7, 255]);
      }
      expect(extras.bitmap(Uint8List.fromList(gzip.encode(raw(4)))), isNull);
      expect(await extras.glimpse(FakeTv()..picture = Uint8List.fromList(utf8.encode('gzip: not found'))), isNull);
      await expectLater(extras.glimpse(FakeTv()..picture = Uint8List.fromList(gzip.encode([]))), failed);
    });

    test('the keypad takes keys and taps, and `input` does what it cannot', () async {
      final tv = FakeTv()..program = (line) => line.contains('HOME') ? 'no' : 'ok';
      final keypad = Keypad(tv, () async => Uint8List(3));
      await ops.key(tv, 'up', keypad); // not open yet
      await keypad.open();
      tv.sent.clear();
      await ops.key(tv, 'up', keypad);
      await ops.key(tv, 'home', keypad);
      await extras.tap(tv, '1920x1080', [.5, .5], keypad);
      await extras.tap(tv, '1920x1080', [0, 0, 1, 1], keypad);
      expect(tv.sent, [
        '> key DPAD_UP', '> key HOME', 'input keyevent KEYCODE_HOME', '> tap 960 540', 'input swipe 0 0 1920 1080', //
      ]);
    });

    test('a press whose answer is lost is not repeated, and the next one uses `input`', () async {
      final tv = FakeTv()..program = (_) => null;
      final keypad = Keypad(tv, () async => Uint8List(3));
      await keypad.open();
      tv.sent.clear();
      await expectLater(ops.key(tv, 'up', keypad), failed);
      await ops.key(tv, 'down', keypad);
      expect(tv.sent, ['> key DPAD_UP', 'input keyevent KEYCODE_DPAD_DOWN']);
    });

    test('a TV that cannot run the keypad, or does not need it', () async {
      final tv = FakeTv();
      final keypad = Keypad(tv, () async => Uint8List(3));
      await keypad.open();
      await ops.key(tv, 'up', keypad);
      expect(tv.sent.last, 'input keyevent KEYCODE_DPAD_UP');
      expect([for (final sdk in ['28', '29', '30', '34', '']) Keypad.helps(sdk)], [true, true, false, false, false]);
    });

    test('the launcher must be there before its files are touched', () async {
      final tv = FakeTv();
      await expectLater(extras.setDock(tv, ['a.b']), refused);
      expect(tv.sent, hasLength(1));
    });

    FakeTv withLauncher(Map<String, dynamic> config) => FakeTv({
          'pm list packages com.gathin.tvhome': 'package:com.gathin.tvhome\n',
          'cat /sdcard': jsonEncode(config),
          'CYT-OK': 'CYT-OK\n',
        });
    Map<String, dynamic> written(FakeTv tv) =>
        jsonDecode(utf8.decode(tv.pushed['/data/local/tmp/cyt-theme-config.json']!)) as Map<String, dynamic>;

    test('resetting the theme keeps the dock and its columns', () async {
      final tv = withLauncher({'dock_apps': ['a.b'], 'columns': 5, 'wallpaper': true});
      await extras.resetTheme(tv);
      expect(written(tv), {'dock_apps': ['a.b'], 'columns': 5});
    });

    test('a theme brings its pictures and leaves the dock alone', () async {
      final tv = withLauncher({'dock_apps': ['a.b'], 'wallpaper': false});
      final steps = <int>[];
      await extras.applyTheme(tv, {
        'config.json': utf8.encode('{"wallpaper": true}'),
        'wallpapers/01-a.jpg': Uint8List(3),
        'wallpapers/a b;reboot.jpg': Uint8List(3),
        'screenshot.jpg': Uint8List(3),
      }, progress: steps.add);
      expect(written(tv), {'dock_apps': ['a.b'], 'wallpaper': true});
      expect(tv.pushed.keys.where((k) => k.contains('jpg')), ['/data/local/tmp/cyt-theme-wallpapers-01-a.jpg']);
      expect(tv.sent.last, contains('category.HOME'));
      expect(steps, [0]);
    });

    test('a recording is removed from the TV even when saving fails', () async {
      final tv = FakeTv({'echo yes': 'yes\n'});
      await expectLater(extras.record(tv, 10, (_) async => throw const Failed('x')), failed);
      expect(tv.sent.last, startsWith('rm -f '));
    });

    test('a new sleep timer replaces the old one, and none only stops it', () async {
      final tv = FakeTv();
      await extras.setSleepTimer(tv, 0);
      expect(tv.sent, hasLength(1));
      await extras.setSleepTimer(tv, 30);
      expect(tv.sent.last, allOf(startsWith('setsid sh -c '), contains('1800'), contains('KEYCODE_SLEEP')));
      expect(await extras.sleepTimer(FakeTv({'cyt-sleep': 'CYT 90\n'})), const Duration(seconds: 90));
      expect(await extras.sleepTimer(FakeTv()), isNull);
    });
  });

  test('only home addresses are accepted', () {
    for (final good in ['192.168.1.50', '10.0.0.2', '172.16.0.1', '172.31.9.9']) {
      expect(isHomeAddress(good), isTrue, reason: good);
    }
    for (final bad in ['8.8.8.8', 'example.com', '127.0.0.1; reboot', '172.32.0.1', '192.168.1.500', '192.168.1', '', '10.0.0.2\n']) {
      expect(isHomeAddress(bad), isFalse, reason: bad);
    }
  });

  test('a scan returns the addresses that answer, in order', () async {
    expect(await scan(['10.0.0.'], probe: (h) async => h == '10.0.0.200' || h == '10.0.0.3'), ['10.0.0.3', '10.0.0.200']);
  });

  test('the groups cover every address from .1 to .254 across prefixes', () async {
    final wanted = {'192.168.0.1', '192.168.0.244', '192.168.0.254', '10.0.0.1'};
    final seen = <String>[];
    final found = await scan(['192.168.0.', '10.0.0.'], probe: (h) async {
      seen.add(h);
      return wanted.contains(h);
    });
    expect(found, containsAll(wanted));
    expect(seen.length, 254 * 2); // .1..254 of each prefix, none skipped or repeated
    expect(seen.toSet().length, seen.length);
  });

  test('names, sizes and search', () {
    expect(guessName('com.gathin.tvhome'), 'TV Home');
    expect(guessName('com.netflix.app'), 'Netflix');
    expect(guessName('com.app'), 'Com.app');
    expect(formatBytes(1610612736), '1,5 GB');
    expect(formatBytes(1), '1 KB');
    expect(fold('Lịch Vạn Niên Đỏ'), 'lich van nien do');
  });
}
