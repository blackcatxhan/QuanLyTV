/// Turning off what a TV does not need: which TV this is, what may be offered on it, and doing it with a way
/// back. The rules are those of the cleanyourtv project (tools/disable.sh): disable, never uninstall; never
/// what the TV needs; write down first what is about to change; read the TV back afterwards.
library;

import 'dart:convert';

import 'guard.dart';
import 'tv.dart';

enum Kind { data, ads, shop, other }

class TvList {
  TvList(this.id, this.tv, String head, this.android, this.off) : _head = _plain(head);
  final String id, tv;
  final String _head;
  final int android;
  final List<String> off;
}

/// The tested lists the app carries, made by tool/tv_lists.py.
class TvLists {
  TvLists(this.lists, this.safe, this._kinds);
  final List<TvList> lists;

  /// What many lists turn off and none warns about: all that may be offered on a TV nobody has tested.
  final Set<String> safe;
  final Map<String, Kind> _kinds;
  Kind kind(String package) => _kinds[package] ?? Kind.other;

  factory TvLists.parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    final names = (json['packages'] as List).cast<String>();
    final kinds = json['kinds'] as String;
    List<String> of(Object? at) => [for (final i in (at! as List).cast<int>()) names[i]];
    return TvLists(
      [
        for (final list in (json['lists'] as List).cast<Map<String, dynamic>>())
          TvList(list['id'] as String, list['tv'] as String, list['head'] as String, list['android'] as int, of(list['off']))
      ],
      of(json['safe']).toSet(),
      {for (final (i, name) in names.indexed) name: Kind.values[int.parse(kinds[i])]},
    );
  }
}

/// Words with single spaces around them, so that "g08" is not found in "g0812".
String _plain(String text) => ' ${text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim()} ';

class TvIdentity {
  const TvIdentity({this.model = '', this.device = '', this.product = '', this.build = '', this.android = 0});
  final String model, device, product, build;
  final int android;
}

Future<TvIdentity> identify(Tv tv) async {
  final out = await tv.shell('for p in ro.product.model ro.product.device ro.product.name ro.build.id '
      'ro.build.version.release; do echo "\$p=\$(getprop \$p)"; done');
  final found = <String, String>{};
  for (final line in lines(out)) {
    final at = line.indexOf('=');
    if (at > 0) found[line.substring(0, at)] = line.substring(at + 1).trim();
  }
  return TvIdentity(
      model: found['ro.product.model'] ?? '',
      device: found['ro.product.device'] ?? '',
      product: found['ro.product.name'] ?? '',
      build: found['ro.build.id'] ?? '',
      android: int.tryParse((found['ro.build.version.release'] ?? '').split('.').first) ?? 0);
}

/// The list tested on this very TV, or null. The Android version must agree, and the list's opening words must
/// hold the model and one more name of the TV: makers reuse a model name for many sets, and sets of different
/// brands share a board and its firmware.
TvList? listFor(TvIdentity tv, TvLists all, Set<String> installed) {
  TvList? best;
  var most = (0, 0.0);
  final model = _plain(tv.model);
  final names = {for (final name in [tv.model, tv.device, tv.product, tv.build]) _plain(name)}
    ..removeWhere((name) => name.length < 5);
  for (final list in all.lists) {
    if (list.android != tv.android || list.off.isEmpty || !names.contains(model) || !list._head.contains(model)) continue;
    final seen = names.where(list._head.contains).toList();
    // "x" inside "x eu" is the same name twice.
    final apart = seen.where((name) => !seen.any((other) => other != name && other.contains(name))).length;
    final score = (apart, list.off.where(installed.contains).length / list.off.length);
    if (apart < 2 || score.$2 < .5) continue;
    if (score.$1 > most.$1 || (score.$1 == most.$1 && score.$2 > most.$2)) {
      best = list;
      most = score;
    }
  }
  return best;
}

final _core = RegExp(r'^(android|android\.ext\.(services|shared)|com\.(google\.)?android\.sdksandbox|com\.android\.location\.fused|com\.android\.systemui|com\.android\.shell|com\.android\.phone|com\.android\.settings|com\.android\.tv\.settings|com\.(google\.)?android\.(permissioncontroller|packageinstaller|ext\.services|ext\.shared|modulemetadata)|com\.google\.android\.overlay\.modules.*|com\.android\.providers\..*|com\.cltv\.mal|com\.mediatek\.(tis|tv\.service|tv\.agent))$');
final _coreFree = RegExp(r'^com\.android\.providers\.(calendar|contacts|userdictionary|blockednumber)$');

/// Turned off, these cost the TV its Wi-Fi, its Home screen, its remote, its inputs or its shop.
final _never = RegExp(
    r'launcher(?!\.?(recommendations|partnercustomizer|customizer))|\.tungsten\.setupwraith$|\.android\.(gms|gsf|vending|webview)$|'
    r'inputmethod|tvinput|inputdevices|hotkey|synckey|bluetooth|\.tv\.remote\.service$|^com\.gathin\.|factory',
    caseSensitive: false);

/// Someone in the family may use these: offered, never ticked.
final _ask = RegExp(
    r'katniss|assistant|alexa|mediashell|miracast|wfd|airplay|cast|talkback|accessib|\.tts|speech|updat|upgrade|\bota\b|fota|'
    r'dream|backdrop|smartconnect|player|explorer|gallery|music|video|youtube|games',
    caseSensitive: false);

class Offer {
  const Offer(this.package, this.kind, {required this.ticked});
  final String package;
  final Kind kind;
  final bool ticked;
}

class Plan {
  const Plan({this.tested, this.offers = const [], this.off = const {}, this.alreadyOff = 0, this.held = const []});

  /// Null for a TV nobody has tested.
  final TvList? tested;
  final List<Offer> offers;

  /// Everything that is off on this TV now, whoever turned it off.
  final Set<String> off;

  /// How many of the list's packages are off already.
  final int alreadyOff;

  /// On the list, and kept because this TV needs them.
  final List<String> held;
}

Set<String> _components(String out) => {
      for (final line in lines(out))
        if (RegExp(r'^\s*([A-Za-z_]\w*(?:\.\w+)+)/\S+\s*$').firstMatch(line) case final found?) found[1]!
    };

Set<String> _packages(String out) =>
    {for (final line in lines(out)) if (line.startsWith('package:')) line.substring(8).trim()};

const _query = 'cmd package query-activities --brief';
const _on = 'pm list packages -e --user 0', _off = 'pm list packages -d --user 0';

/// What this TV relies on, asked of the TV itself. Refuses when it does not say.
Future<Set<String>> _needed(Tv tv) async {
  final home = _components(await tv.shell('$_query -a android.intent.action.MAIN -c android.intent.category.HOME'));
  final settings = _components(await tv.shell('$_query -a android.settings.SETTINGS'));
  if (home.isEmpty || settings.isEmpty) {
    throw const Refused('TV này không cho biết nó cần những gói nào, nên không tắt gì cả.');
  }
  final inputs = _components(await tv.shell('$_query -a android.intent.action.VIEW -t vnd.android.cursor.item/channel; '
      'cmd package query-services --brief -a android.media.tv.TvInputService'));
  // The keyboard, the helpers for remote keys, and the web view: names inside longer text.
  final used = await tv.shell('settings get secure default_input_method; settings get secure enabled_accessibility_services; '
      'dumpsys webviewupdate | grep "Current WebView package"');
  return {
    ...home, ...settings, ...inputs, //
    for (final name in RegExp(r'[A-Za-z_]\w*(?:\.\w+)+').allMatches(used)) name[0]!,
  };
}

/// Those of [packages] that may be turned off. HDMI and the tuner run on whatever asks for TV_INPUT_HARDWARE;
/// a package whose permissions cannot be read is kept as well.
Future<Set<String>> _allowed(Tv tv, Iterable<String> packages) async {
  final needed = await _needed(tv);
  final asked = [
    for (final p in packages)
      if (!needed.contains(checkPackage(p)) && !_never.hasMatch(p) && (!_core.hasMatch(p) || _coreFree.hasMatch(p))) p
  ];
  if (asked.isEmpty) return {};
  final out = await tv.shell(
      's=\$(getprop ro.build.version.sdk); for p in ${asked.join(' ')}; do d=\$(dumpsys package \$p 2>/dev/null); '
      // Its own requests only: the dump also shows what the packages sharing its user were given.
      'r=\$(echo "\$d" | sed -n -E "/requested permissions:/,/(install|runtime) permissions:|User [0-9]+:/p"); '
      'case "\$d" in *"Package [\$p]"*) ;; *) echo "NO \$p"; continue;; esac; '
      'case "\$r" in *TV_INPUT_HARDWARE*) echo "HW \$p";; *requested*) echo "OK \$p";; '
      // From Android 6 on, no such part means that it asks for nothing.
      '*) if [ "\$s" -ge 23 ]; then echo "OK \$p"; else echo "NO \$p"; fi;; esac; done',
      timeout: const Duration(minutes: 3));
  return {for (final line in lines(out)) if (line.startsWith('OK ')) line.substring(3).trim()}..retainAll(asked);
}

Future<Plan> plan(Tv tv, TvLists all) async {
  final on = _packages(await tv.shell(_on)), off = _packages(await tv.shell(_off));
  if (on.isEmpty) throw const Failed('Không đọc được danh sách gói của TV.');
  final tested = listFor(await identify(tv), all, {...on, ...off});
  final wanted = tested?.off ?? all.safe.toList();
  final candidates = [for (final p in wanted) if (on.contains(p)) p];
  final allowed = await _allowed(tv, candidates);
  final tiles = _components(await tv.shell('$_query -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER'));
  return Plan(
    tested: tested,
    off: off,
    alreadyOff: wanted.where(off.contains).length,
    held: [for (final p in candidates) if (!allowed.contains(p)) p],
    offers: [
      for (final p in candidates)
        if (allowed.contains(p))
          Offer(p, all.kind(p), ticked: !_ask.hasMatch(p) && (!tiles.contains(p) || all.kind(p) == Kind.shop))
    ]..sort((a, b) => a.kind.index.compareTo(b.kind.index)),
  );
}

const _batch = 5;

/// Turn [packages] off. [save] is given everything about to change before the first command is sent; a TV that
/// stops answering, or whose Home changes, gets back what the last commands took.
Future<List<String>> turnOff(Tv tv, List<String> packages,
    {required Future<void> Function(List<String> packages) save, Progress? progress}) async {
  final allowed = await _allowed(tv, packages);
  final on = _packages(await tv.shell(_on));
  final now = [for (final p in packages) if (allowed.contains(p) && on.contains(p)) p];
  if (now.isEmpty) throw const Refused('Không còn gói nào để tắt.');
  final home = await homePackage(tv);
  if (home.isEmpty) throw const Refused('Không đọc được màn hình chính của TV, nên không tắt gì cả.');
  await save(now);
  for (var at = 0; at < now.length; at += _batch) {
    final part = now.skip(at).take(_batch).toList();
    for (final p in part) {
      await tv.shell('pm disable-user --user 0 $p');
    }
    if (await homePackage(tv) != home) {
      for (final p in part) {
        await tv.shell('pm enable --user 0 $p');
      }
      throw const Failed('Màn hình chính của TV thay đổi nên đã dừng và bật lại nhóm gói vừa tắt.');
    }
    progress?.call(((at + part.length) * 100 ~/ now.length));
  }
  final off = _packages(await tv.shell(_off));
  final done = [for (final p in now) if (off.contains(p)) p];
  if (done.isEmpty) throw const Failed('TV không cho tắt gói nào.');
  return done;
}

/// Turn [packages] on again. Gives back those the TV left off.
Future<List<String>> turnOn(Tv tv, List<String> packages, {Progress? progress}) async {
  for (final (i, p) in packages.indexed) {
    await tv.shell('pm enable --user 0 ${checkPackage(p)}');
    progress?.call((i + 1) * 100 ~/ packages.length);
  }
  final off = _packages(await tv.shell(_off));
  return [for (final p in packages) if (off.contains(p)) p];
}
