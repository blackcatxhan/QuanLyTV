import 'dart:typed_data';

/// The six ADB messages, plus STLS, which newer TVs send on their wireless-debugging port.
abstract final class Command {
  static const connect = 0x4e584e43; // CNXN
  static const auth = 0x48545541; // AUTH
  static const open = 0x4e45504f; // OPEN
  static const okay = 0x59414b4f; // OKAY
  static const close = 0x45534c43; // CLSE
  static const write = 0x45545257; // WRTE
  static const tls = 0x534c5453; // STLS
}

const headerSize = 24;
const protocolVersion = 0x01000000;

/// The largest payload we accept. The TV names its own limit when it answers.
const maxPayload = 256 * 1024;

class Packet {
  Packet(this.command, this.arg0, this.arg1, [Uint8List? data]) : data = data ?? Uint8List(0);

  final int command;
  final int arg0;
  final int arg1;
  final Uint8List data;

  Uint8List encode() {
    final out = Uint8List(headerSize + data.length);
    var sum = 0;
    for (final byte in data) {
      sum += byte;
    }
    ByteData.sublistView(out)
      ..setUint32(0, command, Endian.little)
      ..setUint32(4, arg0, Endian.little)
      ..setUint32(8, arg1, Endian.little)
      ..setUint32(12, data.length, Endian.little)
      ..setUint32(16, sum & 0xffffffff, Endian.little)
      ..setUint32(20, command ^ 0xffffffff, Endian.little);
    out.setAll(headerSize, data);
    return out;
  }
}

/// Turns the byte stream of a socket back into packets, however TCP happened to cut it.
class PacketReader {
  final _pending = BytesBuilder(copy: false);

  Iterable<Packet> add(Uint8List chunk) sync* {
    _pending.add(chunk);
    if (_pending.length < headerSize) return;
    final buffer = _pending.takeBytes();
    var at = 0;
    while (buffer.length - at >= headerSize) {
      final head = ByteData.sublistView(buffer, at, at + headerSize);
      final command = head.getUint32(0, Endian.little);
      final length = head.getUint32(12, Endian.little);
      if (head.getUint32(20, Endian.little) != command ^ 0xffffffff || length > 16 * 1024 * 1024) {
        throw const FormatException('Not an ADB message');
      }
      final end = at + headerSize + length;
      if (buffer.length < end) break;
      yield Packet(command, head.getUint32(4, Endian.little), head.getUint32(8, Endian.little),
          Uint8List.sublistView(buffer, at + headerSize, end));
      at = end;
    }
    if (at < buffer.length) _pending.add(Uint8List.sublistView(buffer, at));
  }
}
