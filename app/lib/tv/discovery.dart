import 'dart:io';

final _private = RegExp(r'^(10|192\.168|172\.(1[6-9]|2\d|3[01]))\.');

/// An address on a home network, and nothing else.
bool isHomeAddress(String host) {
  final parts = host.split('.');
  return parts.length == 4 &&
      parts.every((p) => RegExp(r'^\d{1,3}$').hasMatch(p) && int.parse(p) < 256) &&
      _private.hasMatch(host);
}

/// The /24 of each private IPv4 address of this device, as '192.168.0.'.
Future<List<String>> localPrefixes() async {
  final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
  return {
    for (final interface in interfaces)
      for (final address in interface.addresses)
        if (_private.hasMatch(address.address)) address.address.substring(0, address.address.lastIndexOf('.') + 1)
  }.toList()
    ..sort();
}

Future<bool> portOpen(String host) async {
  try {
    (await Socket.connect(host, 5555, timeout: const Duration(milliseconds: 1200))).destroy();
    return true;
  } on SocketException {
    return false;
  }
}

/// Knocks on port 5555 of every address, a group at a time. A big burst of
/// connections at once makes iOS drop some, so a TV that is really there can be
/// missed; a smaller group is slower but finds it. (iOS also caps open sockets.)
const _group = 48;

Future<List<String>> scan(List<String> prefixes, {Future<bool> Function(String host) probe = portOpen}) async {
  final hosts = [for (final prefix in prefixes) for (var n = 1; n < 255; n++) '$prefix$n'];
  final found = <String>[];
  for (var at = 0; at < hosts.length; at += _group) {
    final group = hosts.skip(at).take(_group).toList();
    final open = await Future.wait(group.map(probe));
    found.addAll([for (final (i, host) in group.indexed) if (open[i]) host]);
  }
  return found;
}
