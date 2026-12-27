import 'dart:async';
import 'dart:typed_data';

import '../adb/client.dart' show quick;

/// Nothing was changed on the TV.
class Refused implements Exception {
  const Refused(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The TV was asked and did not do it.
class Failed implements Exception {
  const Failed(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef Progress = void Function(int percent);

/// A program on the TV that is spoken to line by line.
abstract class Talk {
  Future<void> say(String text);

  /// The next line it writes, or null once it has ended.
  Future<String?> line();
  void close();
}

/// What the operations need from a TV. The app gives them an ADB connection, the tests a fake.
abstract class Tv {
  Future<String> shell(String line, {Duration timeout = quick});
  Future<Uint8List> exec(String line, {Duration timeout = quick});
  Stream<Uint8List> stream(String line);
  Future<Talk> talk(String line);
  Future<void> push(Stream<List<int>> data, int size, String target, {Progress? progress});
  Future<void> pull(String source, FutureOr<void> Function(Uint8List part) sink, {Progress? progress});
}

final _plain = RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$');

/// One shell word, whatever is in it. The same rule as Python's shlex.quote.
String quote(String text) {
  if (text.isEmpty) return "''";
  return _plain.hasMatch(text) ? text : "'${text.replaceAll("'", "'\"'\"'")}'";
}

Iterable<String> lines(String out) => out.split('\n').map((line) => line.trimRight());
