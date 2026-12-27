import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// The RSA key a TV remembers after "Always allow from this device".
class AdbKey {
  AdbKey(this.n, this.d, {this.owner = 'QuanLyTV'});

  final BigInt n;
  final BigInt d;
  final String owner;

  static final _e = BigInt.from(65537);
  static const _bytes = 256;

  /// DER prefix of a SHA-1 DigestInfo. The TV's 20-byte token takes the place of the digest.
  static const _sha1Prefix = [
    0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14, //
  ];

  /// Making a 2048-bit key takes a phone a few seconds, so it runs off the UI thread.
  static Future<AdbKey> generate() => Isolate.run(generateNow);

  static AdbKey generateNow() {
    final seed = Random.secure();
    final random = FortunaRandom()
      ..seed(KeyParameter(Uint8List.fromList(List.generate(32, (_) => seed.nextInt(256)))));
    final generator = RSAKeyGenerator()
      ..init(ParametersWithRandom(RSAKeyGeneratorParameters(_e, _bytes * 8, 64), random));
    final private = generator.generateKeyPair().privateKey;
    return AdbKey(private.modulus!, private.privateExponent!);
  }

  factory AdbKey.fromJson(Map<String, dynamic> json) =>
      AdbKey(BigInt.parse(json['n'] as String, radix: 16), BigInt.parse(json['d'] as String, radix: 16));

  Map<String, String> toJson() => {'n': n.toRadixString(16), 'd': d.toRadixString(16)};

  /// PKCS#1 v1.5 signature over the token.
  Uint8List sign(Uint8List token) {
    final block = Uint8List(_bytes)..fillRange(0, _bytes, 0xff);
    final tail = [0x00, ..._sha1Prefix, ...token];
    block[0] = 0x00;
    block[1] = 0x01;
    block.setAll(_bytes - tail.length, tail);
    return _toBytes(_fromBytes(block).modPow(d, n));
  }

  /// Android's own public key layout, in base64, followed by the name the TV lists.
  String get publicKeyLine {
    final word = BigInt.one << 32;
    final inverse = word - (n % word).modInverse(word);
    final rr = (BigInt.one << (_bytes * 16)) % n;
    final out = ByteData(4 + 4 + _bytes + _bytes + 4)
      ..setUint32(0, _bytes ~/ 4, Endian.little)
      ..setUint32(4, inverse.toInt(), Endian.little)
      ..setUint32(8 + _bytes * 2, 65537, Endian.little);
    final bytes = out.buffer.asUint8List();
    bytes.setAll(8, _toBytes(n).reversed);
    bytes.setAll(8 + _bytes, _toBytes(rr).reversed);
    return '${base64.encode(bytes)} $owner';
  }

  static BigInt _fromBytes(Uint8List bytes) =>
      BigInt.parse(bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), radix: 16);

  static Uint8List _toBytes(BigInt value) {
    final hex = value.toRadixString(16).padLeft(_bytes * 2, '0');
    return Uint8List.fromList(
        [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
  }
}
