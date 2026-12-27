/// What may be removed, and the one way to install. Ported from src/remote.py.
library;

import '../adb/client.dart' show long;
import 'tv.dart';

const launcher = 'com.gathin.tvhome';
const _staged = '/data/local/tmp/remote-install.apk';
final _package = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$');

String checkPackage(String package) {
  // `$` also matches before a final line break, which would end the command early.
  if (!_package.hasMatch(package) || package.contains('\n')) throw Refused('"$package" không phải tên gói.');
  return package;
}

List<String> _names(String out) =>
    [for (final line in lines(out)) if (line.startsWith('package:')) line.substring(8).trim()]..sort();

Future<List<String>> packages(Tv tv) async => _names(await tv.shell('pm list packages -3'));

Future<List<String>> disabled(Tv tv) async => _names(await tv.shell('pm list packages -d'));

Future<String> homePackage(Tv tv) async {
  final out = await tv.shell(
      'cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME');
  final last = lines(out.trim()).last;
  return last.contains('/') ? last.split('/').first.trim() : '';
}

/// Only apps the person installed, never the launcher or whichever app owns Home.
Future<List<String>> removable(Tv tv) async {
  final home = await homePackage(tv);
  if (home.isEmpty) {
    throw const Refused('Không đọc được ứng dụng nào đang là màn hình chính, nên không gỡ gì cả.');
  }
  return [for (final p in await packages(tv)) if (p != launcher && p != home) p];
}

Future<void> uninstall(Tv tv, String package) async {
  checkPackage(package);
  if (!(await removable(tv)).contains(package)) {
    throw Refused('Không gỡ $package: chỉ gỡ được ứng dụng bạn đã cài, trừ launcher và màn hình chính.');
  }
  final out = await tv.shell('pm uninstall $package', timeout: long);
  if (!out.contains('Success')) throw Failed(_reason(out, 'pm uninstall không trả lời'));
}

Future<void> install(Tv tv, Stream<List<int>> apk, int size, {Progress? progress}) async {
  await tv.push(apk, size, _staged, progress: progress);
  final out = await tv.shell('pm install -r $_staged; rm -f $_staged', timeout: long);
  if (!out.contains('Success')) throw Failed(_installReason(out));
}

String _reason(String out, String otherwise) => out.trim().isEmpty ? otherwise : out.trim();

String _installReason(String out) {
  final code = RegExp(r'INSTALL_\w+').firstMatch(out)?.group(0);
  final why = switch (code) {
    'INSTALL_FAILED_UPDATE_INCOMPATIBLE' => 'Bản đang có trên TV được ký bằng khóa khác. Gỡ bản cũ rồi cài lại.',
    'INSTALL_FAILED_VERSION_DOWNGRADE' => 'TV đang có phiên bản mới hơn.',
    'INSTALL_FAILED_INSUFFICIENT_STORAGE' => 'TV không đủ bộ nhớ.',
    'INSTALL_FAILED_OLDER_SDK' => 'Ứng dụng cần Android mới hơn bản trên TV.',
    'INSTALL_FAILED_NO_MATCHING_ABIS' => 'Ứng dụng không dành cho bộ xử lý của TV này.',
    'INSTALL_PARSE_FAILED_NOT_APK' => 'Tệp này không phải APK hợp lệ.',
    _ => null,
  };
  return why == null ? _reason(out, 'pm install không trả lời') : '$why ($code)';
}
