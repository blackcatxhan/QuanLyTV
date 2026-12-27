/// Keys and taps without the wait: a small program (helper/Keys.java) that stays open on the TV while the app is
/// connected. It installs nothing and ends with the connection.
library;

import 'dart:async';
import 'dart:typed_data';

import 'tv.dart';

class Keypad {
  Keypad(this._tv, this._program);

  final Tv _tv;
  final Future<Uint8List> Function() _program;
  static const _onTv = '/data/local/tmp/cyt-keys.dex';

  Talk? _talk;
  Future<void> _last = Future.value();
  bool _closed = false;

  /// From Android 11 on, `input` is quick by itself.
  static bool helps(String sdk) => (int.tryParse(sdk) ?? 99) < 30;

  /// Until this is done, and for good when it fails, [send] declines.
  Future<void> open() async {
    try {
      final program = await _program();
      await _tv.push(Stream.value(program), program.length, _onTv);
      final talk = await _tv.talk('CLASSPATH=$_onTv app_process /system/bin Keys 2>/dev/null');
      final ready = await talk.line() == 'ready';
      ready && !_closed ? _talk = talk : talk.close();
    } on Exception {
      // `input` does the work
    }
  }

  /// "key DPAD_UP" or "tap 960 540". False when it was not done and `input` should do it.
  Future<bool> send(String what) {
    final turn = _last.then((_) async {
      final talk = _talk;
      if (talk == null) return false;
      try {
        await talk.say('$what\n');
      } on Failed {
        close();
        return false;
      }
      // Past this point the TV may have done it, so a lost answer is not a reason to press again.
      final answer = await talk.line();
      if (answer == null) {
        close();
        throw const Failed('TV không trả lời phím vừa bấm.');
      }
      return answer == 'ok';
    });
    _last = turn.then((_) {}, onError: (_) {});
    return turn;
  }

  void close() {
    _closed = true;
    _talk?.close();
    _talk = null;
  }
}
