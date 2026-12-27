import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'replace.dart';
import 'store.dart';
import 'tv/tv.dart' show Failed;
import 'update.dart';

Installer deviceInstaller(Shelf shelf) => Platform.isAndroid
    ? AndroidInstaller()
    : Platform.isWindows
        ? WindowsInstaller()
        : Platform.isMacOS
            ? MacInstaller(shelf)
            : PageInstaller();

/// iPhone and iPad: an app may not install anything, so the person gets the page.
class PageInstaller implements Installer {
  @override
  String? get wanted => null;
  @override
  String get action => 'Mở trang tải';
  @override
  String get explains => 'iPhone và iPad không cho ứng dụng tự cài. Tải tệp .ipa trên máy tính rồi cài đè bằng '
      'Sideloadly với cùng Apple ID: TV đã lưu và khóa kết nối được giữ nguyên.';
  @override
  Future<void> prepare() async {}
  @override
  Future<Directory> folder() async {
    final folder = Directory('${(await getTemporaryDirectory()).path}/QuanLyTV-cap-nhat');
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException {
      // a file of the last update may still be in use; it is written over
    }
    return folder.create(recursive: true);
  }

  @override
  Future<String?> install(File file, String version) async => null;
  @override
  Future<void> open(String page) async {
    if (!await launchUrl(Uri.parse(page), mode: LaunchMode.externalApplication)) {
      throw Failed('Không mở được trình duyệt. Địa chỉ: $page');
    }
  }
}

/// Android asks the person itself, and only takes an app signed with the same key.
class AndroidInstaller extends PageInstaller {
  static const _channel = MethodChannel('quanlytv/update');

  @override
  String get wanted => 'QuanLyTV-android.apk';
  @override
  String get action => 'Tải và cài';
  @override
  String get explains => 'Android sẽ hỏi trước khi cài. Lần đầu, hãy bật Cho phép từ nguồn này. Ứng dụng tự đóng khi cài '
      'xong; TV đã lưu được giữ nguyên.';

  @override
  Future<String?> install(File file, String version) async {
    try {
      await _channel.invokeMethod<void>('install', {'path': file.path});
      return null;
    } on PlatformException catch (e) {
      throw Failed(switch (e.code) {
        'aborted' => 'Bạn chưa cho cài bản mới.',
        'conflict' => 'Bản đang dùng có chữ ký khác nên Android không cho cài đè. Hãy gỡ ứng dụng rồi cài tệp từ trang '
            'tải. Nếu đã dùng Tối ưu TV, bấm Hoàn tác trước khi gỡ.',
        'storage' => 'Thiết bị không đủ chỗ trống để cài.',
        _ => 'Android không cài được bản mới (${e.message ?? e.code}).',
      });
    }
  }
}

/// The new version copies itself over the old one: a running program cannot be replaced by itself.
class WindowsInstaller extends PageInstaller {
  static final _program = File(Platform.resolvedExecutable);

  @override
  String get wanted => 'QuanLyTV-windows.zip';
  @override
  String get action => 'Tải và cài';
  @override
  String get explains => 'Ứng dụng tự đóng, thay bản cũ rồi mở lại. TV đã lưu được giữ nguyên.';

  @override
  Future<void> prepare() async {
    try {
      final probe = File('${_program.parent.path}/.thu');
      await probe.writeAsString('');
      await probe.delete();
    } on FileSystemException {
      throw Failed('Không ghi được vào thư mục ${_program.parent.path}. Hãy tải tệp từ trang tải và thay bằng tay.');
    }
  }

  @override
  Future<String?> install(File file, String version) async {
    final fresh = await Directory('${file.parent.path}/moi').create();
    final tar = await unpack(file, fresh);
    final program = File('${fresh.path}/$programName');
    if (tar != 0 || !await program.exists()) throw const Failed('Không giải nén được bản mới.');
    try {
      await Process.start(program.path, [replaceFlag, _program.parent.path],
          mode: ProcessStartMode.detached, workingDirectory: fresh.path);
    } on ProcessException {
      throw const Failed('Windows không cho chạy bản mới. Hãy tải tệp từ trang tải và thay bằng tay.');
    }
    exit(0);
  }

  /// With the tar that is part of Windows since 10 (1803) and reads zip files too. It cannot open a path with
  /// Vietnamese letters, such as the name of a user, so it is started inside [to] and told only the way from there.
  static Future<int> unpack(File zip, Directory to) async {
    try {
      return (await Process.run('${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32\\tar.exe',
              ['-xf', '../${zip.uri.pathSegments.last}'], workingDirectory: to.path))
          .exitCode;
    } on ProcessException {
      return -1;
    }
  }
}

/// A Mac app in Apple's sandbox may not touch the Applications folder, so the person moves the new one there.
class MacInstaller extends PageInstaller {
  MacInstaller(this.shelf);
  final Shelf shelf;

  @override
  String get wanted => 'QuanLyTV-macos.zip';
  @override
  String get action => 'Tải bản mới';
  @override
  String get explains => 'Tệp được lưu vào thư mục Tải về. Bạn thay bản cũ bằng tay vì macOS không cho ứng dụng tự làm.';

  @override
  Future<String?> install(File file, String version) async {
    final kept = await shelf.blank('QuanLyTV-macos-$version.zip');
    await file.copy(kept.path);
    await file.delete();
    await launchUrl(Uri.directory(kept.parent.path));
    return 'Đã lưu ${kept.path}. Thoát ứng dụng này, giải nén tệp, rồi kéo QuanLyTV vào thư mục Ứng dụng và chọn '
        'Thay thế. macOS chặn ở lần mở đầu: vào Quyền riêng tư & Bảo mật, bấm Vẫn mở.';
  }
}
