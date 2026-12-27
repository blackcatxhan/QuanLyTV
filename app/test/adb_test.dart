import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quanlytv/adb/client.dart';
import 'package:quanlytv/adb/keys.dart';

import 'fake_adbd.dart';

void main() {
  final key = AdbKey.generateNow(); // one key for the file: making it is the slow part
  late FakeAdbd tv;
  FutureOr<List<int>> Function(String) answer = (service) => utf8.encode('$service\n');

  setUp(() async => tv = await FakeAdbd.start((service) => answer(service)));
  tearDown(() async {
    await tv.stop();
    answer = (service) => utf8.encode('$service\n');
  });

  Future<AdbClient> connect({Duration allow = const Duration(seconds: 5), void Function()? onAskAllow}) =>
      AdbClient.connect('127.0.0.1', port: tv.port, key: key, allow: allow, onAskAllow: onAskAllow);

  test('a TV that knows the key is not asked again', () async {
    tv.knowsKey = true;
    var asked = false;
    final client = await connect(onAskAllow: () => asked = true);
    expect(asked, isFalse);
    expect(tv.publicKey, isNull);
    client.close();
  });

  test('the signature opens to the token with the public key', () async {
    tv.knowsKey = true;
    (await connect()).close();
    final opened = BigInt.parse(tv.signature!.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), radix: 16)
        .modPow(BigInt.from(65537), key.n)
        .toRadixString(16);
    final token = tv.token.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    expect(opened, startsWith('1ffff'));
    expect(opened, endsWith('003021300906052b0e03021a05000414$token'));
  });

  test('a new TV is sent the public key and the person is told to allow it', () async {
    var asked = false;
    final client = await connect(onAskAllow: () => asked = true);
    expect(asked, isTrue);
    expect(tv.publicKey, '${key.publicKeyLine}\u0000');
    expect(await client.shell('id'), 'shell:id\n');
    client.close();
  });

  test('nobody pressing Allow ends in an error, not a hang', () async {
    tv.allows = false;
    await expectLater(connect(allow: const Duration(milliseconds: 200)), throwsA(isA<TimeoutException>()));
  });

  test('a closed port is reported', () async {
    final port = tv.port;
    await tv.stop();
    await expectLater(AdbClient.connect('127.0.0.1', port: port, key: key), throwsA(isA<AdbLost>()));
  });

  test('long output arrives whole, even one byte at a time', () async {
    tv.oneByteAtATime = true;
    final long = 'Tiếng Việt ' * 200;
    answer = (_) => utf8.encode(long);
    final client = await connect();
    expect(await client.shell('x'), long);
    client.close();
  });

  test('a stream gives what comes, and leaving it closes only that command', () async {
    final never = Completer<List<int>>();
    addTearDown(() => never.complete(const []));
    answer = (service) => service.contains('still') ? never.future : utf8.encode(service);
    final client = await connect();
    expect(utf8.decode((await client.stream('video').toList()).expand((part) => part).toList()), 'exec:video');
    final still = StreamIterator(client.stream('still'));
    final next = still.moveNext();
    await client.shell('id');
    await still.cancel();
    expect(await next, isFalse);
    expect(await client.shell('id'), 'shell:id');
    expect(client.isClosed, isFalse);
    client.close();
  });

  test('a program is spoken to line by line', () async {
    final said = Completer<String>();
    tv.heard = said.complete;
    answer = (_) async => utf8.encode('${await said.future}\r\nok\n');
    final client = await connect();
    final talk = await client.talk('Keys');
    await talk.say('key HOME');
    expect([await talk.line(), await talk.line(), await talk.line()], ['key HOME', 'ok', null]);
    client.close();
  });

  test('a stream reports a connection that is lost', () async {
    answer = (service) => service.contains('still') ? Completer<List<int>>().future : utf8.encode(service);
    final client = await connect();
    final all = client.stream('still').toList();
    await client.shell('id');
    tv.dropConnection();
    await expectLater(all, throwsA(isA<AdbLost>()));
  });

  test('a quick command does not wait for a slow one', () async {
    final slow = Completer<List<int>>();
    answer = (service) => service.contains('slow') ? slow.future : utf8.encode('fast');
    final client = await connect();
    final waiting = client.shell('slow');
    expect(await client.shell('key'), 'fast');
    slow.complete(utf8.encode('late'));
    expect(await waiting, 'late');
    client.close();
  });

  test('a refused command leaves the connection usable', () async {
    final client = await connect();
    await expectLater(client.shell('nope'), throwsA(isA<AdbRefused>()));
    expect(await client.shell('ok'), 'shell:ok\n');
    client.close();
  });

  test('a file goes over and comes back the same, with its progress', () async {
    final client = await connect();
    final data = Uint8List.fromList(List.generate(200001, (i) => i * 31 % 256));
    final sent = <int>[], received = <int>[];
    await client.push(Stream.fromIterable([data.sublist(0, 7), data.sublist(7)]), '/sdcard/a b.bin', onProgress: sent.add);
    expect(tv.files['/sdcard/a b.bin'], data);
    expect(tv.modes['/sdcard/a b.bin'], '33188');
    expect(sent.last, data.length);
    final back = BytesBuilder();
    await client.pull('/sdcard/a b.bin', back.add, onProgress: (done, total) {
      expect(total, data.length);
      received.add(done);
    });
    expect(back.toBytes(), data);
    expect(received.last, data.length);
    client.close();
  });

  test('an empty file can be sent', () async {
    final client = await connect();
    await client.push(const Stream.empty(), '/sdcard/empty');
    expect(tv.files['/sdcard/empty'], isEmpty);
    client.close();
  });

  test('the reason a TV gives for refusing a file is passed on', () async {
    tv.refusePush = 'No space left on device';
    final client = await connect();
    await expectLater(client.push(Stream.value(Uint8List(10)), '/sdcard/x'),
        throwsA(isA<AdbRefused>().having((e) => e.reason, 'reason', 'No space left on device')));
    await expectLater(client.pull('/sdcard/none', (_) {}), throwsA(isA<AdbRefused>()));
    client.close();
  });

  test('losing the network fails the command that was waiting, and every later one', () async {
    answer = (_) => Completer<List<int>>().future;
    final client = await connect();
    final waiting = expectLater(client.shell('x'), throwsA(isA<AdbLost>()));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    tv.dropConnection();
    await waiting;
    await client.done;
    expect(client.isClosed, isTrue);
    await expectLater(client.shell('y'), throwsA(isA<AdbLost>()));
  });

  test('a TV that goes silent is given up after the time limit', () async {
    final client = await connect();
    tv.silent = true;
    await expectLater(client.shell('x', timeout: const Duration(milliseconds: 200)), throwsA(isA<AdbLost>()));
    expect(client.isClosed, isTrue);
  });

  test('a saved key is the same key', () {
    final again = AdbKey.fromJson(jsonDecode(jsonEncode(key.toJson())) as Map<String, dynamic>);
    expect(again.publicKeyLine, key.publicKeyLine);
    expect(again.sign(tv.token), key.sign(tv.token));
  });
}
