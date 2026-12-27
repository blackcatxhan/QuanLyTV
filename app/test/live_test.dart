import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/session.dart';
import 'package:quanlytv/store.dart';
import 'package:quanlytv/tv/live.dart';
import 'package:quanlytv/tv/tv.dart';

import 'session_test.dart' show FakeLink, MemoryStore, TempShelf;

const _start = [0, 0, 0, 1];
final _first = [..._start, 0x67, 1, 2, ..._start, 0x68, 3, ..._start, 0x65, 0xb8, 0, 4, 5];
List<int> _next(int mark) => [..._start, 0x61, 0xe0, mark, 0, 0, 3, 1, mark];
Uint8List _bytes(List<int> list) => Uint8List.fromList(list);

class FakeDecoder implements VideoDecoder {
  final shown = <List<int>>[];
  bool broken = false, closed = false;
  @override
  Future<int> open() async => 7;
  @override
  Future<void> show(Uint8List picture) async {
    if (broken) throw Exception('cannot decode');
    shown.add([...picture]);
  }

  @override
  void close() => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cutting', () {
    test('the same pictures come out however the bytes are divided', () {
      final all = [...utf8.encode('driver warning\n'), ..._first, ..._next(1), ..._next(2)];
      for (var size = 1; size <= all.length; size++) {
        final cutter = PictureCutter(), out = <List<int>>[];
        for (var at = 0; at < all.length; at += size) {
          out.addAll(cutter.add(_bytes(all.sublist(at, (at + size).clamp(0, all.length)))));
        }
        out.add(cutter.rest()!);
        expect(out[0].sublist(out[0].length - _first.length), _first, reason: 'pieces of $size');
        expect(out.sublist(1), [_next(1), _next(2)], reason: 'pieces of $size');
        expect(cutter.waiting, isFalse);
      }
    });

    test('slices of one picture stay together', () {
      final two = [..._next(1), 0, 0, 1, 0x61, 0x40, 9];
      final cutter = PictureCutter();
      expect(cutter.add(_bytes([...two, ..._next(2)])), [two]);
    });

    test('a picture taken too early is noticed', () {
      final cutter = PictureCutter()..add(_bytes(_first));
      cutter.rest();
      expect(cutter.add(_bytes([0])), isEmpty);
      expect(cutter.rest(), isNull);
      expect(cutter.add(_bytes(_next(1).sublist(1))), isEmpty);
      expect(cutter.rest(), _next(1));
      expect(() => cutter.add(_bytes([5, 6, 7, 8])), throwsA(isA<Torn>()));
    });
  });

  test('the video keeps the shape of the screen', () {
    expect([for (final s in ['1920x1080', '3840x2160', '1280x720', '640x360', '', 'x', '1080x1920']) videoSize(s)],
        ['848x480', '848x480', '848x480', '640x368', '848x480', '848x480', '848x1504']);
  });

  group('in the session', () {
    late FakeLink tv;
    late FakeDecoder decoder;
    late TempShelf shelf;
    late Session session;
    final viewer = Object();
    Future<void> settle([int ms = 30]) => Future<void>.delayed(Duration(milliseconds: ms));

    setUp(() async {
      tv = FakeLink();
      decoder = FakeDecoder();
      shelf = TempShelf();
      session = Session(
          store: MemoryStore(),
          shelf: shelf,
          library: Library(rootBundle),
          decoder: decoder,
          find: () async => [],
          link: (host, {onAskAllow}) async => tv);
      await session.connect('192.168.1.5');
      await settle();
    });
    tearDown(() {
      session.dispose();
      expect(decoder.closed, isTrue);
      shelf.folder.deleteSync(recursive: true);
    });

    test('a picture shows at once when the next begins, and the last after a pause', () async {
      expect(session.watch(viewer), isTrue);
      await settle();
      tv.streams.single.add(_bytes(_first));
      await settle();
      expect(decoder.shown, isEmpty);
      tv.streams.single.add(_bytes(_next(1)));
      await settle();
      expect(decoder.shown, [_first]);
      expect(session.video.value, 7);
      await settle(150);
      expect(decoder.shown, [_first, _next(1)]);
    });

    test('a stream that ends begins again, and one that keeps failing gives way to pictures', () async {
      session.watch(viewer);
      await settle();
      for (var turn = 0; turn < 3; turn++) {
        expect(tv.streams, hasLength(turn + 1));
        expect(session.watch(viewer), isTrue);
        unawaited(tv.streams.last.close());
        await settle();
      }
      expect(tv.streams, hasLength(3));
      expect(session.watch(viewer), isFalse);
    });

    test('pictures that cannot be decoded give way to screenshots', () async {
      decoder.broken = true;
      session.watch(viewer);
      for (var turn = 0; turn < 3; turn++) {
        await settle();
        tv.streams[turn].add(_bytes([..._first, ..._next(1)]));
      }
      await settle();
      expect(session.watch(viewer), isFalse);
      expect(session.video.value, isNull);
    });

    test('the full screen takes the video over from the page below', () async {
      final full = Object();
      session.watch(viewer);
      await settle();
      session.watch(full);
      session.unwatch(viewer);
      await settle();
      expect(tv.streams.single.hasListener, isTrue);
      session.unwatch(full);
      await settle();
      expect(tv.streams.single.hasListener, isFalse);
    });

    test('the background and a lost connection stop it, and it can start again', () async {
      session.watch(viewer);
      await settle();
      session.pause();
      await settle();
      expect(tv.streams.single.hasListener, isFalse);
      expect(session.watch(viewer), isFalse);
      await session.resume();
      expect(session.watch(viewer), isTrue);
      await settle();
      expect(tv.streams, hasLength(2));
      final lost = tv;
      tv = FakeLink();
      lost.streams.last.addError(const Failed('Mất kết nối với TV.'));
      lost.close();
      await settle(60);
      expect(session.connected, isTrue);
      expect(session.watch(viewer), isTrue);
      await settle();
      expect(tv.streams, hasLength(1));
    });

    test('the last video picture stays until a screenshot replaces it', () async {
      session.watch(viewer);
      await settle();
      tv.streams.single.add(_bytes([..._first, ..._next(1)]));
      await settle();
      session.unwatch(viewer);
      expect(session.video.value, 7);
      tv.picture = _bytes([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 1]);
      await session.grab();
      expect(session.video.value, isNull);
      expect(session.frame.value, tv.picture);
      final asked = tv.sent.length;
      await session.grab();
      expect(tv.sent.sublist(asked), ['screencap -p'], reason: 'the light way is not tried again');
    });
  });
}
