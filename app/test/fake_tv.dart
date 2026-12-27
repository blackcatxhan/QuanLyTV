import 'dart:async';
import 'dart:typed_data';

import 'package:quanlytv/adb/client.dart' show quick;
import 'package:quanlytv/tv/tv.dart';

/// Answers each command by the first key it contains, and records what was sent.
class FakeTv implements Tv {
  FakeTv([Map<String, String>? answers]) : answers = {...?answers};

  /// A TV with one app of the person's, the launcher, and another launcher that owns Home.
  FakeTv.usual([Map<String, String>? more])
      : answers = {
          ...?more,
          'resolve-activity': 'priority=0 isDefault=true\ncom.other.home/.Main\n',
          'pm list packages -3': 'package:com.example.app\npackage:com.gathin.tvhome\npackage:com.other.home\n',
        };

  final Map<String, String> answers;
  final sent = <String>[];
  final pushed = <String, Uint8List>{};
  Uint8List picture = Uint8List(0);

  @override
  Future<String> shell(String line, {Duration timeout = quick}) async {
    sent.add(line);
    for (final MapEntry(:key, :value) in answers.entries) {
      if (line.contains(key)) return value;
    }
    return '';
  }

  @override
  Future<Uint8List> exec(String line, {Duration timeout = quick}) async {
    sent.add(line);
    return picture;
  }

  /// What a program answers to each line; null when it cannot be started.
  String? Function(String line)? program;
  @override
  Future<Talk> talk(String line) async {
    sent.add(line);
    return program == null ? (throw const Failed('TV không nhận lệnh này.')) : FakeTalk(this);
  }

  /// What each stream sends, in turn; a stream stays open until it is cancelled.
  final streams = <StreamController<Uint8List>>[];
  @override
  Stream<Uint8List> stream(String line) {
    sent.add(line);
    final out = StreamController<Uint8List>();
    streams.add(out);
    return out.stream;
  }

  @override
  Future<void> push(Stream<List<int>> data, int size, String target, {Progress? progress}) async {
    sent.add('--push $target');
    pushed[target] = Uint8List.fromList((await data.toList()).expand((part) => part).toList());
    progress?.call(100);
  }

  @override
  Future<void> pull(String source, FutureOr<void> Function(Uint8List part) sink, {Progress? progress}) async {
    sent.add('--pull $source');
    await sink(Uint8List.fromList([1, 2, 3]));
  }
}

class FakeTalk implements Talk {
  FakeTalk(this._tv);
  final FakeTv _tv;
  final _answers = <String?>['ready'];
  bool closed = false;

  @override
  Future<void> say(String text) async {
    _tv.sent.add('> ${text.trim()}');
    _answers.add(_tv.program!(text.trim()));
  }

  @override
  Future<String?> line() async => _answers.removeAt(0);
  @override
  void close() => closed = true;
}
