import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import 'adb/keys.dart';
import 'tv/extras.dart' show ThemeFiles;
import 'tv/tune.dart' show TvLists;

class SavedTv {
  const SavedTv({required this.serial, required this.host, required this.model});
  factory SavedTv.fromJson(Map<String, dynamic> json) =>
      SavedTv(serial: '${json['serial']}', host: '${json['host']}', model: '${json['model']}');

  final String serial, host, model;
  Map<String, String> toJson() => {'serial': serial, 'host': host, 'model': model};
}

/// What the app remembers: its key, and the TVs it has met, the latest first.
abstract class Store {
  Future<AdbKey> key();
  Future<List<SavedTv>> tvs();
  Future<void> remember(List<SavedTv> tvs);

  /// Packages this app turned off on the TV with that serial number, for turning them on again.
  Future<List<String>> turnedOff(String serial);
  Future<void> rememberOff(String serial, List<String> packages);

  /// When a newer version was last looked for, and what was found.
  Future<Map<String, dynamic>> updates();
  Future<void> rememberUpdates(Map<String, dynamic> updates);
}

/// Kept in the app's private folder. Android's cloud backup is switched off for it in the manifest, so the
/// key stays on this device.
class FileStore implements Store {
  Future<File> _file(String name) async => File('${(await getApplicationSupportDirectory()).path}/$name');

  Future<Object?> _read(String name) async {
    try {
      return jsonDecode(await (await _file(name)).readAsString());
    } on Exception {
      return null; // missing or damaged: start again
    }
  }

  Future<void> _write(String name, Object value) async {
    final file = await _file(name);
    await file.parent.create(recursive: true);
    final fresh = File('${file.path}.new');
    await fresh.writeAsString(jsonEncode(value), flush: true);
    await fresh.rename(file.path);
  }

  Future<AdbKey>? _key;

  @override
  Future<AdbKey> key() => _key ??= _loadKey();

  Future<AdbKey> _loadKey() async {
    if (await _read('adbkey.json') case final Map<String, dynamic> json) {
      try {
        return AdbKey.fromJson(json);
      } on Object {
        // damaged: a new key only means pressing Allow once more
      }
    }
    final fresh = await AdbKey.generate();
    await _write('adbkey.json', fresh.toJson());
    return fresh;
  }

  @override
  Future<List<SavedTv>> tvs() async => switch (await _read('tvs.json')) {
        final List<dynamic> list => [for (final tv in list) if (tv is Map<String, dynamic>) SavedTv.fromJson(tv)],
        _ => [],
      };

  @override
  Future<void> remember(List<SavedTv> tvs) => _write('tvs.json', [for (final tv in tvs) tv.toJson()]);

  Future<Map<String, dynamic>> _off() async => switch (await _read('off.json')) {
        final Map<String, dynamic> all => all,
        _ => {},
      };

  @override
  Future<List<String>> turnedOff(String serial) async => switch ((await _off())[serial]) {
        final List<dynamic> list => list.whereType<String>().toList(),
        _ => [],
      };

  @override
  Future<void> rememberOff(String serial, List<String> packages) async =>
      _write('off.json', {...await _off(), serial: packages}..removeWhere((_, list) => (list as List).isEmpty));

  @override
  Future<Map<String, dynamic>> updates() async => switch (await _read('cap-nhat.json')) {
        final Map<String, dynamic> all => all,
        _ => {},
      };

  @override
  Future<void> rememberUpdates(Map<String, dynamic> updates) => _write('cap-nhat.json', updates);
}

enum Kind { picture, video, file }

/// Where a file ended up, for the person and for the share sheet.
class Kept {
  const Kept(this.path, this.where);
  final String path, where;
}

/// Puts what comes from the TV where each system keeps such things.
abstract class Shelf {
  /// A new, empty file to write into. [name] may come from the TV and is made safe first.
  Future<File> blank(String name);
  Future<Kept> keep(File file, Kind kind);
}

String safeName(String name) {
  final clean = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  return clean.isEmpty ? 'tep' : clean;
}

class DeviceShelf implements Shelf {
  static final _desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  Future<Directory> _folder() async {
    final candidates = <Future<Directory> Function()>[
      if (Platform.isAndroid) () async => Directory('/storage/emulated/0/Download/QuanLyTV'),
      if (_desktop) () async => Directory('${(await getDownloadsDirectory())!.path}/QuanLyTV'),
      getApplicationDocumentsDirectory, // on iPhone and iPad this is the app's folder in Files
    ];
    for (final candidate in candidates) {
      try {
        final folder = await (await candidate()).create(recursive: true);
        final probe = File('${folder.path}/.thu');
        await probe.writeAsString('');
        await probe.delete();
        return folder;
      } on Object {
        continue; // older Android versions refuse the shared Download folder
      }
    }
    return getTemporaryDirectory();
  }

  @override
  Future<File> blank(String name) async {
    final folder = await _folder();
    final clean = safeName(name);
    final dot = clean.lastIndexOf('.');
    final (stem, end) = dot > 0 ? (clean.substring(0, dot), clean.substring(dot)) : (clean, '');
    var file = File('${folder.path}/$clean');
    for (var n = 2; await file.exists(); n++) {
      file = File('${folder.path}/$stem ($n)$end');
    }
    return file.create();
  }

  @override
  Future<Kept> keep(File file, Kind kind) async {
    if (!_desktop && kind != Kind.file) {
      try {
        kind == Kind.picture ? await Gal.putImage(file.path) : await Gal.putVideo(file.path);
        return Kept(file.path, 'Đã lưu vào Ảnh');
      } on GalException {
        // no permission for Photos: the copy in the folder is still there
      }
    }
    if (Platform.isIOS) return Kept(file.path, 'Đã lưu vào Tệp, mục Quản lý TV');
    return Kept(file.path, file.path.contains('/Download/') ? 'Đã lưu vào Download/QuanLyTV' : 'Đã lưu ${file.path}');
  }
}

/// The launcher themes and the helper program carried inside the app.
class Library {
  const Library(this.bundle);
  final AssetBundle bundle;
  static const _prefix = 'packages/tv_themes/';

  Future<List<String>> _assets() async => [
        for (final key in (await AssetManifest.loadFromAssetBundle(bundle)).listAssets())
          if (key.startsWith(_prefix)) key.substring(_prefix.length)
      ];

  Future<List<String>> themes() async => [
        for (final key in await _assets()) if (key.endsWith('/config.json')) key.split('/').first //
      ]..sort();

  static String picture(String theme) => '$_prefix$theme/screenshot.jpg';

  Future<Uint8List> _load(String key) async {
    final data = await bundle.load(key);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<ThemeFiles> theme(String name) async => {
        for (final key in await _assets())
          if (key.startsWith('$name/') && !key.endsWith('/screenshot.jpg'))
            key.substring(name.length + 1): await _load('$_prefix$key'),
      };

  Future<Uint8List> helper() => _load('assets/helper/info.dex');
  Future<TvLists> tvLists() async => TvLists.parse(utf8.decode(await _load('assets/tvs.json')));
  Future<Uint8List> keys() => _load('assets/helper/keys.dex');
}
