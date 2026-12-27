import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'keys.dart';
import 'protocol.dart';

/// The connection itself failed; the client is closed and a new one is needed.
class AdbLost implements Exception {
  const AdbLost(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// The TV answered, and the answer was no. The connection is still good.
class AdbRefused implements Exception {
  const AdbRefused(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

const quick = Duration(seconds: 30);
const long = Duration(minutes: 10);

/// One TCP connection to a TV. Several commands can run at once, each on its own stream, so a key press
/// does not wait for a screenshot.
class AdbClient {
  AdbClient._(this._socket);

  static Future<AdbClient> connect(
    String host, {
    int port = 5555,
    required AdbKey key,
    Duration reach = const Duration(seconds: 5),
    Duration allow = const Duration(seconds: 60),
    void Function()? onAskAllow,
  }) async {
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: reach);
    } on SocketException catch (e) {
      throw AdbLost(e.osError?.message ?? e.message);
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    final client = AdbClient._(socket)
      .._key = key
      .._onAskAllow = onAskAllow;
    client._listen();
    client._send(Packet(Command.connect, protocolVersion, maxPayload, _text('host::')));
    try {
      await client._ready.future.timeout(allow);
    } on TimeoutException {
      client._fail(const AdbLost('TV không trả lời. Hãy bấm Cho phép trên TV rồi thử lại.'));
      rethrow;
    }
    return client;
  }

  final Socket _socket;
  late final AdbKey _key;
  void Function()? _onAskAllow;
  final _reader = PacketReader();
  final _ready = Completer<void>();
  final _done = Completer<void>();
  final _streams = <int, _Channel>{};
  AdbLost? _lost;
  bool _signed = false;
  int _nextId = 1;
  int _limit = 4096;

  /// Completes when the connection ends, for whatever reason.
  Future<void> get done => _done.future;
  bool get isClosed => _lost != null;

  Future<String> shell(String line, {Duration timeout = quick}) async =>
      utf8.decode(await _collect('shell:$line', timeout), allowMalformed: true);

  /// Like [shell], but the bytes arrive untouched, which a picture needs.
  Future<Uint8List> exec(String line, {Duration timeout = quick}) => _collect('exec:$line', timeout);

  /// What a command writes while it runs. Cancelling ends the command.
  Stream<Uint8List> stream(String line) {
    _Channel? channel;
    Completer<void>? paused;
    var over = false;
    late final StreamController<Uint8List> out;
    void wake() {
      paused?.complete();
      paused = null;
    }

    Future<void> run() async {
      try {
        final opened = channel = await _open('exec:$line', quick);
        while (!over) {
          // A still picture sends nothing for minutes, so silence is no sign of a lost TV here.
          final part = await opened.read(long);
          if (part == null || over) break;
          out.add(part);
          if (out.isPaused) await (paused = Completer<void>()).future;
        }
      } on Exception catch (e, trace) {
        if (!over) out.addError(e, trace);
      } finally {
        channel?.close();
      }
      if (!over) await out.close();
    }

    out = StreamController(
      onListen: run,
      onResume: wake,
      onCancel: () {
        over = true;
        channel?.close();
        wake();
      },
    );
    return out.stream;
  }

  /// Start a command that goes on listening.
  Future<AdbTalk> talk(String line) async => AdbTalk._(await _open('exec:$line', quick));

  Future<Uint8List> _collect(String service, Duration timeout) async {
    final channel = await _open(service, timeout);
    final out = BytesBuilder(copy: false);
    try {
      for (var part = await channel.read(timeout); part != null; part = await channel.read(timeout)) {
        out.add(part);
      }
    } finally {
      channel.close();
    }
    return out.takeBytes();
  }

  Future<void> push(Stream<List<int>> data, String target, {void Function(int sent)? onProgress}) async {
    final channel = await _open('sync:', quick);
    try {
      await channel.write(_syncText('SEND', '$target,33188')); // 0100644
      var sent = 0;
      const block = 64 * 1024;
      await for (final part in data) {
        final bytes = part is Uint8List ? part : Uint8List.fromList(part);
        for (var at = 0; at < bytes.length; at += block) {
          final end = at + block < bytes.length ? at + block : bytes.length;
          final piece = Uint8List.sublistView(bytes, at, end);
          await channel.write(_sync('DATA', piece.length, piece));
          sent += piece.length;
          onProgress?.call(sent);
        }
      }
      await channel.write(_sync('DONE', DateTime.now().millisecondsSinceEpoch ~/ 1000));
      final input = _SyncInput(channel, long);
      final (id, length) = await input.head();
      if (id == 'FAIL') throw AdbRefused(utf8.decode(await input.take(length), allowMalformed: true));
      if (id != 'OKAY') throw const AdbRefused('TV trả lời không đúng khi nhận tệp.');
    } finally {
      channel.close();
    }
  }

  Future<void> pull(String source, FutureOr<void> Function(Uint8List part) sink,
      {void Function(int received, int total)? onProgress}) async {
    final channel = await _open('sync:', quick);
    try {
      final input = _SyncInput(channel, quick);
      await channel.write(_syncText('STAT', source));
      final (stat, _) = await input.head();
      final rest = ByteData.sublistView(await input.take(8)); // mode came in the head; size and time follow
      if (stat != 'STAT') throw const AdbRefused('TV trả lời không đúng khi gửi tệp.');
      final total = rest.getUint32(0, Endian.little);
      await channel.write(_syncText('RECV', source));
      var received = 0;
      while (true) {
        final (id, length) = await input.head();
        if (id == 'DONE') break;
        final part = await input.take(length);
        if (id == 'FAIL') throw AdbRefused(utf8.decode(part, allowMalformed: true));
        if (id != 'DATA') throw const AdbRefused('TV trả lời không đúng khi gửi tệp.');
        await sink(part);
        received += part.length;
        onProgress?.call(received, total);
      }
    } finally {
      channel.close();
    }
  }

  void close() => _fail(const AdbLost('Đã ngắt kết nối.'));

  // --- the wire ------------------------------------------------------------------------------

  Future<_Channel> _open(String service, Duration timeout) async {
    if (_lost case final lost?) throw lost;
    final channel = _Channel(this, _nextId++);
    _streams[channel.local] = channel;
    _send(Packet(Command.open, channel.local, 0, _text(service)));
    await channel._guard(channel._opened.future, timeout);
    return channel;
  }

  void _listen() {
    _socket.listen(
      (chunk) {
        try {
          _reader.add(chunk).forEach(_handle);
        } on FormatException {
          _fail(const AdbLost('Thiết bị này không nói giao thức ADB.'));
        }
      },
      onError: (Object e) => _fail(const AdbLost('Mất kết nối với TV.')),
      onDone: () => _fail(const AdbLost('Mất kết nối với TV.')),
      cancelOnError: true,
    );
    // A failed write surfaces here; the listener above reports it too.
    _socket.done.catchError((Object _) => _fail(const AdbLost('Mất kết nối với TV.')));
  }

  void _handle(Packet packet) {
    switch (packet.command) {
      case Command.connect:
        _limit = packet.arg1.clamp(4096, maxPayload);
        if (!_ready.isCompleted) _ready.complete();
      case Command.auth:
        // First offer a signature. If the TV asks again it does not know this key, so send the key.
        if (!_signed) {
          _signed = true;
          _send(Packet(Command.auth, 2, 0, _key.sign(packet.data)));
        } else {
          _onAskAllow?.call();
          _send(Packet(Command.auth, 3, 0, _text(_key.publicKeyLine)));
        }
      case Command.tls:
        _fail(const AdbLost('TV chỉ mở gỡ lỗi không dây kiểu ghép mã. Hãy bật Gỡ lỗi qua mạng (cổng 5555).'));
      case Command.okay:
        _streams[packet.arg1]?._onOkay(packet.arg0);
      case Command.write:
        final channel = _streams[packet.arg1];
        channel == null ? _send(Packet(Command.close, 0, packet.arg0)) : channel._onData(packet.data);
      case Command.close:
        _streams.remove(packet.arg1)?._onClosed();
    }
  }

  void _send(Packet packet) {
    if (_lost == null) _socket.add(packet.encode());
  }

  void _fail(AdbLost reason) {
    if (_lost != null) return;
    _lost = reason;
    if (!_ready.isCompleted) _ready.completeError(reason);
    for (final channel in _streams.values.toList()) {
      channel._onClosed(reason);
    }
    _streams.clear();
    _socket.destroy();
    _done.complete();
  }
}

Uint8List _text(String value) => Uint8List.fromList([...utf8.encode(value), 0]);

Uint8List _sync(String id, int value, [Uint8List? data]) {
  final out = Uint8List(8 + (data?.length ?? 0))..setAll(0, ascii.encode(id));
  ByteData.sublistView(out).setUint32(4, value, Endian.little);
  if (data != null) out.setAll(8, data);
  return out;
}

Uint8List _syncText(String id, String value) {
  final bytes = utf8.encode(value);
  return _sync(id, bytes.length, bytes);
}

/// One command's two-way stream inside the connection.
class _Channel {
  _Channel(this._client, this.local);

  final AdbClient _client;
  final int local;
  int _remote = 0;
  final _opened = Completer<void>();
  final _parts = Queue<Uint8List>();
  Completer<void>? _arrived;
  Completer<void>? _acknowledged;
  bool _closed = false;
  AdbLost? _lost;

  void _onOkay(int remote) {
    _remote = remote;
    if (!_opened.isCompleted) return _opened.complete();
    _acknowledged?.complete();
    _acknowledged = null;
  }

  void _onData(Uint8List data) {
    _parts.add(data);
    _wake();
  }

  void _onClosed([AdbLost? lost]) {
    _closed = true;
    _lost = lost;
    final error = lost ?? const AdbRefused('TV không nhận lệnh này.');
    if (!_opened.isCompleted) _opened.completeError(error);
    _acknowledged?.completeError(error);
    _acknowledged = null;
    _wake();
  }

  void _wake() {
    _arrived?.complete();
    _arrived = null;
  }

  /// The next piece, or null once the TV has closed the stream. Taking a piece is what allows the TV to
  /// send another, so a slow disk never fills the phone's memory.
  Future<Uint8List?> read(Duration timeout) async {
    while (_parts.isEmpty) {
      if (_lost case final lost?) throw lost;
      if (_closed) return null;
      await _guard((_arrived ??= Completer<void>()).future, timeout);
    }
    final part = _parts.removeFirst();
    if (!_closed) _client._send(Packet(Command.okay, local, _remote));
    return part;
  }

  Future<void> write(Uint8List data) async {
    for (var at = 0; at < data.length; at += _client._limit) {
      if (_closed) throw _lost ?? const AdbRefused('TV đã dừng nhận dữ liệu.');
      final end = at + _client._limit < data.length ? at + _client._limit : data.length;
      final waiting = _acknowledged = Completer<void>();
      _client._send(Packet(Command.write, local, _remote, Uint8List.sublistView(data, at, end)));
      await _guard(waiting.future, quick);
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client._streams.remove(local);
    _client._send(Packet(Command.close, local, _remote));
    _wake();
  }

  /// A TV that says nothing for this long has left the network: the whole connection is given up.
  Future<void> _guard(Future<void> waiting, Duration timeout) => waiting.timeout(timeout, onTimeout: () {
        const lost = AdbLost('TV không trả lời.');
        _client._fail(lost);
        throw lost;
      });
}

/// A command that is given lines and answers with lines.
class AdbTalk {
  AdbTalk._(this._channel);

  final _Channel _channel;
  final _rest = <int>[];

  Future<void> say(String text) => _channel.write(utf8.encode(text));

  Future<String?> line() async {
    while (true) {
      final end = _rest.indexOf(10);
      if (end >= 0) {
        final line = utf8.decode(_rest.sublist(0, end), allowMalformed: true).trim();
        _rest.removeRange(0, end + 1);
        return line;
      }
      final part = await _channel.read(quick);
      if (part == null) return null;
      _rest.addAll(part);
    }
  }

  void close() => _channel.close();
}

/// Reads the sync service's own framing, which does not line up with ADB packets.
class _SyncInput {
  _SyncInput(this._channel, this._timeout);

  final _Channel _channel;
  final Duration _timeout;
  Uint8List _rest = Uint8List(0);

  Future<Uint8List> take(int count) async {
    if (_rest.length < count) {
      final joined = BytesBuilder(copy: false)..add(_rest);
      while (joined.length < count) {
        final part = await _channel.read(_timeout);
        if (part == null) throw const AdbRefused('TV dừng truyền tệp giữa chừng.');
        joined.add(part);
      }
      _rest = joined.takeBytes();
    }
    final out = Uint8List.sublistView(_rest, 0, count);
    _rest = Uint8List.sublistView(_rest, count);
    return out;
  }

  Future<(String, int)> head() async {
    final bytes = await take(8);
    return (ascii.decode(bytes.sublist(0, 4), allowInvalid: true),
        ByteData.sublistView(bytes).getUint32(4, Endian.little));
  }
}
