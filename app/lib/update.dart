import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:pointycastle/digests/sha256.dart';

import 'store.dart';
import 'tv/tv.dart' show Failed;
import 'version.dart';

const _home = 'https://github.com/blackcatxhan/QuanLyTV/releases';

/// The part of a release this device needs.
class Release {
  const Release({required this.version, this.notes = '', this.page = '$_home/latest', this.file});

  /// Null when the answer is not a release with a plain version number, or names a file that is not ours.
  static Release? parse(Object? json, String? wanted, {String from = '$_home/download/'}) {
    if (json is! Map<String, dynamic>) return null;
    final tag = '${json['tag_name']}';
    if (!RegExp(r'^v\d+\.\d+\.\d+$').hasMatch(tag) || json['draft'] == true || json['prerelease'] == true) return null;
    ReleaseFile? file;
    for (final asset in json['assets'] is List ? json['assets'] as List : const []) {
      if (asset is! Map<String, dynamic> || asset['name'] != wanted) continue;
      final url = '${asset['browser_download_url']}', digest = '${asset['digest']}', size = asset['size'];
      if (url.startsWith(from) && RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) && size is int && size > 0) {
        file = ReleaseFile(url: url, size: size, sha256: digest.substring(7));
      }
    }
    return Release(
        version: tag.substring(1), notes: plainNotes('${json['body'] ?? ''}'), page: '$_home/tag/$tag', file: file);
  }

  final String version, notes, page;

  /// Null when this kind of device cannot install the file itself, or the release has none for it.
  final ReleaseFile? file;
}

class ReleaseFile {
  const ReleaseFile({required this.url, required this.size, required this.sha256});
  final String url, sha256;
  final int size;
}

/// What changed, without Markdown. The part after the first rule is about installing by hand.
String plainNotes(String body) => body
    .replaceAll('\r', '')
    .split(RegExp(r'^---+$', multiLine: true))
    .first
    .replaceAll('**', '')
    .replaceAll('`', '')
    .replaceAll(RegExp(r'^#+ *', multiLine: true), '')
    .replaceAll(RegExp(r'^[-*] ', multiLine: true), '• ')
    .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (link) => link[1]!)
    .trim();

bool isNewer(String version, String than) {
  List<int> parts(String v) => [for (final part in v.split('.')) int.tryParse(part) ?? 0];
  final a = parts(version), b = parts(than);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Puts a downloaded release in place, each system in its own way.
abstract class Installer {
  /// The file of a release for this device. Null where an app may not install anything, as on iPhone and iPad.
  String? get wanted;

  /// What the button says, and what happens after it.
  String get action;
  String get explains;

  /// Throws [Failed] before anything is downloaded when it could not be installed anyway.
  Future<void> prepare();

  /// Where to download to. The folder is emptied first.
  Future<Directory> folder();

  /// Returns words for the person when they have something left to do.
  Future<String?> install(File file, String version);
  Future<void> open(String page);
}

enum UpdateState { idle, checking, current, available, downloading, installing, handed, failed }

/// Knows whether there is a newer version, and fetches it.
class Updater extends ChangeNotifier {
  Updater({
    required this.store,
    required this.installer,
    this.version = appVersion,
    this.feed = 'https://api.github.com/repos/blackcatxhan/QuanLyTV/releases/latest',
    this.from = '$_home/download/',
    this.now = DateTime.now,
  });

  final Store store;
  final Installer installer;
  final String version, feed, from;
  final DateTime Function() now;

  UpdateState state = UpdateState.idle;
  Release? latest;
  int percent = 0;

  /// Why it failed, or what is left to do.
  String message = '';
  bool auto = true;
  bool _disposed = false;
  Map<String, dynamic> _memory = {};

  bool get available => latest != null;
  bool get working => state == UpdateState.downloading || state == UpdateState.checking;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _show(UpdateState next, [String words = '']) {
    state = next;
    message = words;
    if (!_disposed) notifyListeners();
  }

  /// Once a day at most, unless a newer version is already known about. Says nothing when it fails.
  Future<void> start() async {
    _memory = await store.updates();
    auto = _memory['auto'] != false;
    if (!_disposed) notifyListeners();
    if (!auto) return;
    final last = _memory['checked'], known = _memory['latest'];
    final age = last is int ? now().difference(DateTime.fromMillisecondsSinceEpoch(last)) : const Duration(days: 99);
    final rested = age.isNegative || age >= const Duration(days: 1);
    if (!rested && !(known is String && isNewer(known, version))) return;
    await check(quiet: true);
  }

  Future<void> setAuto(bool on) async {
    auto = on;
    if (!_disposed) notifyListeners();
    await _remember({'auto': on});
  }

  Future<void> _remember(Map<String, dynamic> more) => store.rememberUpdates(_memory = {..._memory, ...more});

  Future<void> check({bool quiet = false}) async {
    if (working || state == UpdateState.installing) return;
    _show(UpdateState.checking);
    try {
      final release = Release.parse(jsonDecode(await _read(feed)), installer.wanted, from: from);
      if (release == null) throw const Failed('GitHub trả lời không đúng dạng. Hãy thử lại sau.');
      latest = isNewer(release.version, version) ? release : null;
      await _remember({'checked': now().millisecondsSinceEpoch, 'latest': release.version});
      _show(latest == null ? UpdateState.current : UpdateState.available);
    } on Failed catch (e) {
      _show(quiet ? (available ? UpdateState.available : UpdateState.idle) : UpdateState.failed, quiet ? '' : e.message);
    } on FormatException {
      _show(quiet ? UpdateState.idle : UpdateState.failed, quiet ? '' : 'GitHub trả lời không đúng dạng. Hãy thử lại sau.');
    }
  }

  Future<void> update() async {
    final release = latest;
    if (release == null || working) return;
    final file = release.file;
    if (file == null) return openPage();
    try {
      percent = 0;
      _show(UpdateState.downloading);
      await installer.prepare();
      final target = File('${(await installer.folder()).path}/${installer.wanted}');
      await _download(file, target);
      _show(UpdateState.installing);
      final left = await installer.install(target, release.version);
      _show(UpdateState.handed, left ?? '');
    } on Failed catch (e) {
      _show(UpdateState.failed, e.message);
    } on FileSystemException {
      _show(UpdateState.failed, 'Không ghi được tệp. Kiểm tra dung lượng trống.');
    }
  }

  Future<void> openPage() async {
    try {
      await installer.open(latest?.page ?? '$_home/latest');
    } on Failed catch (e) {
      _show(UpdateState.failed, e.message);
    }
  }

  static HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = 'QuanLyTV';

  Future<String> _read(String url) => _online((client) async {
        final answer = await (await client.getUrl(Uri.parse(url))).close();
        if (answer.statusCode == 403 || answer.statusCode == 429) {
          throw const Failed('GitHub đang giới hạn số lần hỏi từ mạng này. Hãy thử lại sau một giờ.');
        }
        if (answer.statusCode != 200) throw Failed('Không hỏi được bản mới (mã ${answer.statusCode}).');
        final bytes = BytesBuilder(copy: false);
        await for (final part in answer) {
          bytes.add(part);
          if (bytes.length > 4 * 1024 * 1024) throw const Failed('GitHub trả lời không đúng dạng. Hãy thử lại sau.');
        }
        return utf8.decode(bytes.takeBytes());
      }).timeout(const Duration(seconds: 40), onTimeout: () => throw const Failed('GitHub không trả lời.'));

  /// Nothing is installed unless its size and SHA-256 are those that GitHub lists for the release.
  Future<void> _download(ReleaseFile file, File target) => _online((client) async {
        final answer = await (await client.getUrl(Uri.parse(file.url))).close();
        if (answer.statusCode != 200) throw Failed('Không tải được bản mới (mã ${answer.statusCode}).');
        final digest = SHA256Digest();
        final out = await target.open(mode: FileMode.write);
        var received = 0;
        try {
          await for (final part in answer.timeout(const Duration(seconds: 30))) {
            received += part.length;
            if (received > file.size) throw const Failed('Tệp tải về không khớp với bản phát hành.');
            digest.update(part is Uint8List ? part : Uint8List.fromList(part), 0, part.length);
            await out.writeFrom(part);
            final done = received * 100 ~/ file.size;
            if (done != percent) {
              percent = done;
              if (!_disposed) notifyListeners();
            }
          }
        } finally {
          await out.close();
        }
        if (received < file.size) throw const Failed('Tải bị ngắt giữa chừng.');
        final sum = Uint8List(32);
        digest.doFinal(sum, 0);
        if ([for (final byte in sum) byte.toRadixString(16).padLeft(2, '0')].join() != file.sha256) {
          await target.delete();
          throw const Failed('Tệp tải về không khớp với bản phát hành.');
        }
      });

  Future<T> _online<T>(Future<T> Function(HttpClient client) work) async {
    final client = _client();
    try {
      return await work(client);
    } on TimeoutException {
      throw const Failed('Mạng bị ngắt giữa chừng.');
    } on FileSystemException {
      rethrow;
    } on IOException {
      throw const Failed('Không nối được tới GitHub. Kiểm tra mạng.');
    } finally {
      client.close(force: true);
    }
  }
}
