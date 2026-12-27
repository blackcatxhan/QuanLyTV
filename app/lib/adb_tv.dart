import 'dart:async';
import 'dart:typed_data';

import 'adb/client.dart';
import 'adb/keys.dart';
import 'tv/tv.dart';

/// A TV that can go away.
abstract class TvLink implements Tv {
  Future<void> get done;
  void close();
}

typedef Connector = Future<TvLink> Function(String host, {void Function()? onAskAllow});

/// The operations' view of an ADB connection: percentages, and errors a person can read.
class AdbTv implements TvLink {
  AdbTv(this._client);

  final AdbClient _client;

  static Future<TvLink> connect(String host, AdbKey key, {void Function()? onAskAllow}) async {
    try {
      return AdbTv(await AdbClient.connect(host, key: key, onAskAllow: onAskAllow));
    } on TimeoutException {
      throw const Failed('TV chưa cho phép. Bấm Cho phép trên TV rồi thử lại.');
    } on AdbLost catch (e) {
      throw Failed(e.reason);
    }
  }

  static Future<T> _run<T>(Future<T> Function() work) async {
    try {
      return await work();
    } on AdbLost {
      throw const Failed('Mất kết nối với TV.');
    } on AdbRefused catch (e) {
      throw Failed(e.reason);
    }
  }

  static int _percent(int part, int total) => total <= 0 ? 0 : (part * 100 ~/ total).clamp(0, 100);

  @override
  Future<String> shell(String line, {Duration timeout = quick}) => _run(() => _client.shell(line, timeout: timeout));

  @override
  Future<Uint8List> exec(String line, {Duration timeout = quick}) => _run(() => _client.exec(line, timeout: timeout));

  @override
  Stream<Uint8List> stream(String line) => _client.stream(line).handleError((Object e) => throw switch (e) {
        AdbLost() => const Failed('Mất kết nối với TV.'),
        AdbRefused(:final reason) => Failed(reason),
        _ => e,
      });

  @override
  Future<Talk> talk(String line) => _run(() async => _AdbTalk(await _client.talk(line)));

  @override
  Future<void> push(Stream<List<int>> data, int size, String target, {Progress? progress}) =>
      _run(() => _client.push(data, target, onProgress: (sent) => progress?.call(_percent(sent, size))));

  @override
  Future<void> pull(String source, FutureOr<void> Function(Uint8List part) sink, {Progress? progress}) =>
      _run(() => _client.pull(source, sink, onProgress: (done, total) => progress?.call(_percent(done, total))));

  @override
  Future<void> get done => _client.done;

  @override
  void close() => _client.close();
}

class _AdbTalk implements Talk {
  _AdbTalk(this._talk);
  final AdbTalk _talk;

  @override
  Future<void> say(String text) => AdbTv._run(() => _talk.say(text));
  @override
  Future<String?> line() => AdbTv._run(_talk.line);
  @override
  void close() => _talk.close();
}
