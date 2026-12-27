import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:quanlytv/adb/protocol.dart';

/// A small TV on a real socket: enough of adbd to prove the client against, including its bad days.
class FakeAdbd {
  FakeAdbd._(this._server, this.answer);

  static Future<FakeAdbd> start(FutureOr<List<int>> Function(String service) answer) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeAdbd._(server, answer);
    server.listen(fake._serve);
    return fake;
  }

  final ServerSocket _server;
  final FutureOr<List<int>> Function(String service) answer;
  final token = Uint8List.fromList(List.generate(20, (i) => i * 7 % 256));
  final files = <String, Uint8List>{};
  final modes = <String, String>{};
  Uint8List? signature;
  String? publicKey;

  bool knowsKey = false;
  bool allows = true;
  bool oneByteAtATime = false;
  bool silent = false;
  String? refusePush;

  /// Hears what is written to a command.
  void Function(String text)? heard;
  Socket? _last;

  int get port => _server.port;
  void dropConnection() => _last?.destroy();
  Future<void> stop() async {
    _last?.destroy();
    await _server.close();
  }

  void _serve(Socket socket) {
    _last = socket;
    final reader = PacketReader();
    final acks = <int, Completer<void>>{};
    final sync = <int, BytesBuilder>{};

    void send(int command, int a, int b, [List<int> data = const []]) {
      if (silent) return;
      final bytes = Packet(command, a, b, Uint8List.fromList(data)).encode();
      if (!oneByteAtATime) return socket.add(bytes);
      for (final byte in bytes) {
        socket.add([byte]);
      }
    }

    Future<void> write(int id, int peer, List<int> data) {
      final ack = acks[id] = Completer<void>();
      send(Command.write, id, peer, data);
      return ack.future;
    }

    void welcome() => send(Command.connect, protocolVersion, 4096, utf8.encode('device::'));

    Future<void> onSync(int id, int peer) async {
      final bytes = sync[id]!.toBytes();
      if (bytes.length < 8) return;
      final head = ascii.decode(bytes.sublist(0, 4));
      final length = ByteData.sublistView(bytes).getUint32(4, Endian.little);
      Uint8List word(String name, int value) =>
          (BytesBuilder()..add(ascii.encode(name))..add(Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little))).toBytes();
      if (head == 'STAT') {
        if (bytes.length < 8 + length) return;
        final path = utf8.decode(bytes.sublist(8, 8 + length));
        sync[id] = BytesBuilder()..add(bytes.sublist(8 + length));
        final size = Uint8List(8)..buffer.asByteData().setUint32(0, files[path]?.length ?? 0, Endian.little);
        await write(id, peer, [...word('STAT', 33188), ...size]);
        return onSync(id, peer);
      }
      if (head == 'RECV') {
        if (bytes.length < 8 + length) return;
        final data = files[utf8.decode(bytes.sublist(8, 8 + length))];
        sync[id] = BytesBuilder();
        if (data == null) {
          final why = utf8.encode('No such file');
          return write(id, peer, [...word('FAIL', why.length), ...why]);
        }
        final out = BytesBuilder();
        for (var at = 0; at < data.length; at += 1000) {
          final part = data.sublist(at, at + 1000 > data.length ? data.length : at + 1000);
          out..add(word('DATA', part.length))..add(part);
        }
        out.add(word('DONE', 0));
        final all = out.toBytes();
        for (var at = 0; at < all.length; at += 777) {
          await write(id, peer, all.sublist(at, at + 777 > all.length ? all.length : at + 777));
        }
        return;
      }
      if (head == 'SEND') {
        var at = 8 + length;
        final target = utf8.decode(bytes.sublist(8, at));
        final body = BytesBuilder();
        while (bytes.length >= at + 8) {
          final id2 = ascii.decode(bytes.sublist(at, at + 4));
          final size = ByteData.sublistView(bytes, at).getUint32(4, Endian.little);
          if (id2 == 'DONE') {
            if (refusePush case final why?) {
              final text = utf8.encode(why);
              return write(id, peer, [...word('FAIL', text.length), ...text]);
            }
            final cut = target.lastIndexOf(',');
            files[target.substring(0, cut)] = body.toBytes();
            modes[target.substring(0, cut)] = target.substring(cut + 1);
            return write(id, peer, word('OKAY', 0));
          }
          if (bytes.length < at + 8 + size) return;
          body.add(bytes.sublist(at + 8, at + 8 + size));
          at += 8 + size;
        }
      }
    }

    void handle(Packet p) {
      switch (p.command) {
        case Command.connect:
          send(Command.auth, 1, 0, token);
        case Command.auth:
          if (p.arg0 == 2) {
            signature = p.data;
            knowsKey ? welcome() : send(Command.auth, 1, 0, token);
          } else {
            publicKey = utf8.decode(p.data);
            if (allows) welcome();
          }
        case Command.open:
          final service = utf8.decode(p.data.sublist(0, p.data.length - 1));
          final id = p.arg0 + 1000;
          if (service == 'shell:nope') return send(Command.close, 0, p.arg0);
          send(Command.okay, id, p.arg0);
          if (service == 'sync:') {
            sync[id] = BytesBuilder();
            return;
          }
          Future(() async {
            final out = await answer(service);
            for (var at = 0; at < out.length; at += 500) {
              await write(id, p.arg0, out.sublist(at, at + 500 > out.length ? out.length : at + 500));
            }
            send(Command.close, id, p.arg0);
          }).ignore();
        case Command.write:
          send(Command.okay, p.arg1, p.arg0);
          if (sync[p.arg1] case final buffer?) {
            buffer.add(p.data);
            onSync(p.arg1, p.arg0).ignore();
          } else {
            heard?.call(utf8.decode(p.data));
          }
        case Command.okay:
          acks.remove(p.arg1)?.complete();
      }
    }

    socket.listen((chunk) => reader.add(chunk).forEach(handle), onError: (_) {}, cancelOnError: true);
    socket.done.ignore();
  }
}
