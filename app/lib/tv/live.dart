/// The TV's screen as live video. Android's own `screenrecord` can write H.264 to its output, so nothing is
/// put on the TV; it stops when the stream is closed.
library;

import 'dart:async';
import 'dart:typed_data';

import 'tv.dart';

/// Turns H.264 pictures into something the app can draw.
abstract class VideoDecoder {
  /// The Flutter texture the pictures appear on. The same one every time.
  Future<int> open();

  /// Decode one whole picture and show it. Throws when it cannot.
  Future<void> show(Uint8List picture);
  void close();
}

/// Data went on after a picture was taken as finished.
class Torn implements Exception {
  const Torn();
}

/// Cuts the byte stream into whole pictures. The stream does not say where a picture ends: only the start of
/// the next one does, and a picture often arrives in two pieces.
class PictureCutter {
  Uint8List _held = Uint8List(0);
  int _at = 0;
  bool _picture = false, _early = false;

  /// Whether there is a picture that may be finished.
  bool get waiting => _picture;

  List<Uint8List> add(Uint8List data) {
    _held = Uint8List(_held.length + data.length)
      ..setAll(0, _held)
      ..setAll(_held.length, data);
    if (_early) {
      if (_held.length < 4) return const [];
      if (_held[0] != 0 || _held[1] != 0 || _held[2] > 1 || (_held[2] == 0 && _held[3] != 1)) throw const Torn();
      _early = false;
    }
    final out = <Uint8List>[];
    var from = 0;
    // The two bytes after a start code tell what begins there.
    for (; _at + 4 < _held.length; _at++) {
      if (_held[_at] != 0 || _held[_at + 1] != 0 || _held[_at + 2] != 1) continue;
      final kind = _held[_at + 3] & 31;
      final slice = kind == 1 || kind == 5;
      // A slice that starts at the first block, or anything that leads a picture.
      final leads = slice ? _held[_at + 4] & 0x80 != 0 : kind >= 6 && kind <= 9;
      if (_picture && leads) {
        final end = _at > from && _held[_at - 1] == 0 ? _at - 1 : _at;
        out.add(Uint8List.sublistView(_held, from, end));
        from = end;
        _picture = false;
      }
      _picture |= slice;
    }
    _held = Uint8List.sublistView(_held, from);
    _at -= from;
    return out;
  }

  /// The last picture, when nothing has followed it for a while.
  Uint8List? rest() {
    if (!_picture) return null;
    final out = _held;
    _held = Uint8List(0);
    _at = 0;
    _picture = false;
    _early = true;
    return out;
  }
}

/// A small picture is what keeps this quick: many TVs compress video on their processor.
String videoSize(String screen) {
  final parts = screen.split('x').map(int.tryParse).toList();
  if (parts.length != 2 || (parts[0] ?? 0) <= 0 || (parts[1] ?? 0) <= 0) return '848x480';
  final width = parts[0]! < 848 ? parts[0]! ~/ 16 * 16 : 848;
  final height = (width * parts[1]! / parts[0]! / 16).round() * 16;
  return width < 16 || height < 16 ? '848x480' : '${width}x$height';
}

class LiveVideo {
  LiveVideo(this._tv, this._decoder, {required String screen, required this.onPicture})
      : _command = 'screenrecord --output-format=h264 --size ${videoSize(screen)} --bit-rate 4000000 - 2>/dev/null';

  final Tv _tv;
  final VideoDecoder _decoder;
  final String _command;
  final void Function(int texture) onPicture;

  /// Longer than the two pieces of one picture are apart on ordinary Wi-Fi.
  static const quiet = Duration(milliseconds: 120);
  static const patience = Duration(seconds: 6);

  StreamIterator<Uint8List>? _stream;
  bool _stopped = false;

  void stop() {
    _stopped = true;
    _stream?.cancel();
  }

  /// Shows the video until [stop]. Fails when this TV or this device cannot do it.
  Future<void> run() async {
    final texture = await _decoder.open();
    // Android ends a recording after three minutes, and a torn picture needs a fresh start: go again at once,
    // but not for ever when it keeps ending early.
    for (var short = 0; !_stopped;) {
      final watch = Stopwatch()..start();
      await _once(texture);
      short = watch.elapsed > const Duration(seconds: 5) ? 0 : short + 1;
      if (short == 3 && !_stopped) throw const Failed('TV không phát được video màn hình.');
    }
  }

  Future<void> _once(int texture) async {
    if (_stopped) return;
    final stream = _stream = StreamIterator(_tv.stream(_command));
    final cutter = PictureCutter();
    var shown = false;
    Future<void> show(Uint8List picture) async {
      await _decoder.show(picture);
      if (!_stopped) onPicture(texture);
      shown = true;
    }

    try {
      Future<bool?> wait() => stream.moveNext().then<bool?>((more) => more);
      var next = wait();
      while (!_stopped) {
        final limit = cutter.waiting ? quiet : shown ? null : patience;
        final more = limit == null ? await next : await next.timeout(limit, onTimeout: () => null);
        if (_stopped || more == false) break;
        if (more == null) {
          final last = cutter.rest();
          if (last == null) break; // no picture at all
          await show(last);
          continue;
        }
        for (final picture in cutter.add(stream.current)) {
          await show(picture);
        }
        next = wait();
      }
    } on Failed {
      rethrow; // the connection
    } on Exception {
      // torn, or not decodable: the next stream begins with a whole picture
    } finally {
      await stream.cancel();
    }
  }
}
