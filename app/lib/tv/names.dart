import 'guard.dart';

const _known = {
  launcher: 'TV Home',
  'com.family.velvetcinema': 'Velvet Cinema',
  'com.alphainventor.filemanager': 'File Manager +',
  'com.plexapp.android': 'Plex',
  'vn.vtv.vtvgotv': 'VTV Go',
  'com.tungpv.lichvannien': 'Lịch Vạn Niên',
  'org.smarttube.stable': 'SmartTube',
};
const _skip = {'com', 'org', 'net', 'vn', 'android', 'tv', 'app', 'apps', 'stable', 'one'};

/// A readable name for a package the TV has not described yet.
String guessName(String package) {
  if (_known[package] case final known?) return known;
  final word = package.split('.').reversed.firstWhere((w) => !_skip.contains(w) && w.isNotEmpty, orElse: () => package);
  return word[0].toUpperCase() + word.substring(1);
}

String formatBytes(int bytes) {
  String one(double value) => value.toStringAsFixed(1).replaceAll('.', ',');
  if (bytes >= 1 << 30) return '${one(bytes / (1 << 30))} GB';
  if (bytes >= 1 << 20) return '${one(bytes / (1 << 20))} MB';
  return '${(bytes / 1024).ceil()} KB';
}

const _marked = 'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ';
const _bare = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

/// Lower case without Vietnamese marks, so "lich van" finds "Lịch Vạn Niên".
String fold(String text) => text.toLowerCase().split('').map((c) {
      final at = _marked.indexOf(c);
      return at < 0 ? c : _bare[at];
    }).join();
