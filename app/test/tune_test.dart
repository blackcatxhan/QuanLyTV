import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/tv/tune.dart';
import 'package:quanlytv/tv/tv.dart';

import 'fake_tv.dart';

/// A TV whose packages really go on and off.
class PackageTv extends FakeTv {
  PackageTv(Iterable<String> on, {Iterable<String> off = const [], Map<String, String> props = const {}})
      : on = on.toSet(), off = off.toSet() {
    answers.addAll({
      'for p in ro.': props.entries.map((e) => '${e.key}=${e.value}\n').join(),
      'category.HOME': '2 activities found:\n  Activity #0:\n    priority=0 match=0x1 isDefault=true\n'
          '    com.stock.home/.Main\n    com.android.tv.settings/.system.FallbackHome\n',
      'android.settings.SETTINGS': '    com.android.tv.settings/.MainSettings\n',
      'vnd.android.cursor.item/channel': '    com.maker.tvapp/.Main\n    com.maker.inputs/.hdmi.Hdmi\n',
      'default_input_method': 'com.maker.keys/com.other.Ime\nnull\n',
      'LEANBACK_LAUNCHER': '    com.film.app/.Main\n',
    });
  }
  final Set<String> on, off;
  final hardware = <String>{}, unreadable = <String>{}, stubborn = <String>{};
  String? homeBreaker;

  @override
  Future<String> shell(String line, {Duration timeout = const Duration(seconds: 1)}) async {
    String list(Set<String> all) => all.map((p) => 'package:$p\r\n').join();
    if (line == 'pm list packages -e --user 0') return list(on);
    if (line == 'pm list packages -d --user 0') return list(off);
    if (line.contains('resolve-activity')) {
      return homeBreaker != null && off.contains(homeBreaker) ? 'com.bad.home/.A\n' : 'com.stock.home/.Main\n';
    }
    if (line.contains('dumpsys package')) {
      final asked = RegExp(r'for p in ([^;]*);').firstMatch(line)![1]!.split(' ');
      return [
        for (final p in asked) hardware.contains(p) ? 'HW $p\n' : unreadable.contains(p) ? 'NO $p\n' : 'OK $p\n'
      ].join();
    }
    final change = RegExp(r'^pm (disable-user|enable) --user 0 (\S+)$').firstMatch(line);
    if (change != null) {
      sent.add(line);
      final p = change[2]!;
      if (change[1] == 'enable') {
        if (off.remove(p)) on.add(p);
      } else if (!stubborn.contains(p) && on.remove(p)) {
        off.add(p);
      }
      return '';
    }
    return super.shell(line, timeout: timeout);
  }
}

final refused = throwsA(isA<Refused>());

void main() {
  final all = TvLists.parse(File('assets/tvs.json').readAsStringSync());
  const vina = {
    'ro.product.model': 'VINATV 4K', 'ro.product.device': 'samseong', 'ro.product.name': 'TM6001_Vsmart', //
    'ro.build.id': 'PTO1.200918.001', 'ro.build.version.release': '9',
  };
  TvList list(String id) => all.lists.firstWhere((list) => list.id == id);

  group('recognising', () {
    test('a TV is given the list tested on it, and only with its own Android version', () async {
      final own = list('vsmart-vinatv-4k');
      final here = own.off.toSet();
      expect(listFor(await identify(PackageTv(const [], props: vina)), all, here)?.id, 'vsmart-vinatv-4k');
      expect(listFor(const TvIdentity(model: 'VINATV 4K', device: 'samseong', android: 11), all, here), isNull);
    });

    test('one name is not enough, and neither is a list whose packages are not there', () {
      final here = list('vsmart-vinatv-4k').off.toSet();
      expect(listFor(const TvIdentity(model: 'VINATV 4K', android: 9), all, here), isNull);
      expect(listFor(const TvIdentity(model: 'SMART_TV', device: 'm7322', android: 9), all, here), isNull);
      expect(listFor(const TvIdentity(model: 'VINATV 4K', device: 'samseong', android: 9), all, {}), isNull);
      expect(listFor(const TvIdentity(), all, here), isNull);
      // Another model on the same board with the same firmware.
      expect(listFor(const TvIdentity(model: 'OTHER 55', device: 'samseong', product: 'TM6001_Vsmart', build: 'PTO1.200918.001',
          android: 9), all, here), isNull);
    });
  });

  test('nothing the TV needs is ever offered on an unknown TV', () {
    const needed = [
      'com.android.systemui', 'com.android.settings', 'com.android.tv.settings', 'com.google.android.gms', //
      'com.android.vending', 'com.google.android.tungsten.setupwraith', 'com.google.android.apps.tv.launcherx',
      'com.google.android.tvlauncher', 'com.google.android.katniss', 'com.google.android.tv.remote.service',
      'com.tianci.movieplatform', 'com.talents.huanclientauth', 'com.google.android.webview',
    ];
    expect(needed.where(all.safe.contains), isEmpty);
    expect(all.safe.length, inInclusiveRange(50, 130));
  });

  test('a tested TV: its list, without what it needs, and the family\'s apps not ticked', () async {
    final tv = PackageTv([...list('vsmart-vinatv-4k').off, 'com.unlisted'], props: vina)
      ..hardware.add('com.homwee.serialportinspection')
      ..unreadable.add('com.vinds.app')
      ..answers['LEANBACK_LAUNCHER'] = '    net.fptplay.ottbox/.Main\n'
      ..on.remove('com.android.printspooler')
      ..off.add('com.android.printspooler');
    final got = await plan(tv, all);
    final ticked = {for (final offer in got.offers) offer.package: offer.ticked};
    expect(got.tested?.tv, 'Vsmart VINATV 4K');
    expect(got.alreadyOff, 1);
    expect(got.held, unorderedEquals(['com.homwee.serialportinspection', 'com.vinds.app']));
    expect(ticked['com.google.android.feedback'], isTrue);
    expect(ticked['net.fptplay.ottbox'], isFalse);
    expect(ticked['com.google.android.marvin.talkback'], isFalse);
    expect(ticked.keys, isNot(contains('com.unlisted')));
    expect(tv.sent.where((s) => s.startsWith('pm ')), isEmpty);
  });

  test('an unknown TV gets only packages from the safe group', () async {
    final tv = PackageTv(['com.tcl.bi', 'com.google.android.feedback', 'com.maker.own', 'com.film.app'],
        props: {'ro.product.model': 'Mystery', 'ro.build.version.release': '12'});
    final got = await plan(tv, all);
    expect(got.tested, isNull);
    expect(got.offers.map((offer) => offer.package), everyElement(isIn(all.safe)));
    expect(got.offers.map((offer) => offer.package), contains('com.tcl.bi'));
  });

  test('a TV that does not say what it needs is left alone', () async {
    for (final silent in ['category.HOME', 'android.settings.SETTINGS']) {
      final tv = PackageTv(['com.tcl.bi'])..answers[silent] = 'cmd: not found\n';
      await expectLater(turnOff(tv, ['com.tcl.bi'], save: (_) async {}), refused);
      expect(tv.sent.where((s) => s.startsWith('pm ')), isEmpty);
    }
  });

  group('turning off', () {
    test('is written down first, skips what is needed, and can be undone', () async {
      const mine = ['com.a.one', 'com.a.two', 'com.a.three', 'com.a.four', 'com.a.five', 'com.a.six'];
      final tv = PackageTv([
        ...mine, 'com.stock.home', 'com.maker.tvapp', 'com.maker.inputs', 'com.maker.keys', 'com.android.systemui', //
        'com.google.android.tungsten.setupwraith', 'com.android.providers.media', 'com.mediatek.hotkey.dispatcher',
        'com.mediatek.tvinputservice.arbitratorservice', 'com.homwee.synckey',
      ])
        ..stubborn.add('com.a.six');
      final before = {...tv.on};
      List<String>? saved;
      final done = await turnOff(tv, [...tv.on, 'com.not.there'], save: (list) async {
        expect(tv.sent.where((s) => s.startsWith('pm ')), isEmpty);
        saved = list;
      });
      expect(saved, mine);
      expect(done, mine.take(5));
      expect(await turnOn(tv, saved!), isEmpty);
      expect(tv.on, before);
    });

    test('does nothing when it cannot be written down', () async {
      final tv = PackageTv(['com.a.one']);
      await expectLater(turnOff(tv, ['com.a.one'], save: (_) async => throw const FileSystemException()),
          throwsA(isA<FileSystemException>()));
      expect(tv.on, {'com.a.one'});
    });

    test('stops and gives back the last ones when Home changes', () async {
      final names = [for (var i = 0; i < 12; i++) 'com.a.p$i'];
      final tv = PackageTv(names)..homeBreaker = 'com.a.p7';
      await expectLater(turnOff(tv, names, save: (_) async {}), throwsA(isA<Failed>()));
      expect(tv.off, names.take(5).toSet());
    });

    test('a name that is not a package never reaches the TV', () async {
      final tv = PackageTv(['com.a.one']);
      await expectLater(turnOff(tv, ['com.a.one; reboot'], save: (_) async {}), refused);
      await expectLater(turnOn(tv, [r'com.a.$(reboot)']), refused);
      expect(tv.sent.where((s) => s.contains('reboot')), isEmpty);
    });
  });
}
