import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'tv/tv.dart' show Failed;
import 'ui/parts/controls.dart';
import 'ui/parts/surfaces.dart';
import 'ui/theme.dart';

/// `QuanLyTV.exe --replace <folder>`: the new version, run from a temporary folder, takes the old one's place.
/// Versions already on people's computers call it like this, so it cannot change.
const replaceFlag = '--replace';
const programName = 'QuanLyTV.exe';
const _aside = '.ban-cu';

/// Copy every file of [from] over [to]. Files of [to] that the new version does not have stay: the folder may
/// hold other things. When anything goes wrong the old version is put back.
Future<void> replaceProgram(Directory from, Directory to,
    {Duration patience = const Duration(seconds: 30), String program = programName}) async {
  final aside = Directory('${to.path}/$_aside');
  Future<void> putBack() async {
    if (!await aside.exists()) return;
    await for (final old in aside.list(recursive: true)) {
      if (old is! File) continue;
      final place = File('${to.path}/${_within(aside, old)}');
      if (await place.exists()) await place.delete();
      await old.rename(place.path);
    }
    await aside.delete(recursive: true);
  }

  final running = File('${to.path}/$program');
  if (!await running.exists()) throw const Failed('Không tìm thấy bản cũ.');
  await _untilClosed(running, patience);
  final added = <File>[];
  try {
    await putBack(); // an earlier attempt may have been cut short, by a power cut for one
    final files = [await for (final file in from.list(recursive: true)) if (file is File) file];
    for (final file in files) {
      final name = _within(from, file), place = File('${to.path}/$name');
      if (await place.exists()) {
        final kept = File('${aside.path}/$name');
        await kept.parent.create(recursive: true);
        await place.rename(kept.path);
      } else {
        await place.parent.create(recursive: true);
        added.add(place);
      }
      await file.copy(place.path);
    }
  } on FileSystemException catch (e) {
    for (final file in added) {
      if (await file.exists()) await file.delete();
    }
    await putBack();
    throw Failed('Không thay được tệp ${e.path ?? ''}. Bản cũ vẫn còn nguyên.');
  }
  try {
    await aside.delete(recursive: true);
  } on FileSystemException {
    // a virus scanner may be reading one; the next update clears it
  }
}

String _within(Directory folder, File file) => file.path.substring(folder.path.length + 1);

/// Windows refuses to open a program for writing while it runs.
Future<void> _untilClosed(File program, Duration patience) async {
  final clock = Stopwatch()..start();
  while (true) {
    try {
      await (await program.open(mode: FileMode.append)).close();
      return;
    } on FileSystemException {
      if (clock.elapsed > patience) {
        throw const Failed('Bản cũ vẫn đang mở. Hãy đóng mọi cửa sổ Quản lý TV rồi thử lại.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }
}

/// The window shown for the second or two that this takes.
class ReplaceApp extends StatefulWidget {
  const ReplaceApp({super.key, required this.to});
  final Directory to;

  @override
  State<ReplaceApp> createState() => _ReplaceAppState();
}

class _ReplaceAppState extends State<ReplaceApp> {
  String _problem = '';
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await replaceProgram(File(Platform.resolvedExecutable).parent, widget.to);
      await _start();
    } on Failed catch (e) {
      _fail(e.message);
    } on IOException {
      _fail('Không thay được bản cũ. Hãy tải tệp từ trang tải và thay bằng tay.');
    }
  }

  void _fail(String words) => setState(() {
        _problem = words;
        _busy = false;
      });

  Future<void> _start() async {
    await Process.start('${widget.to.path}/$programName', const [],
        mode: ProcessStartMode.detached, workingDirectory: widget.to.path);
    exit(0);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Quản lý TV',
        debugShowCheckedModeBanner: false,
        theme: chassisTheme(Brightness.light),
        darkTheme: chassisTheme(Brightness.dark),
        home: Scaffold(
          body: Faceplate(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Glass(
                    child: Row(children: [
                      Lamp(lit: !_busy, blinking: _busy),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(_busy ? 'Đang thay bản cũ' : _problem,
                              style: _busy ? Chassis.windowTitle : Chassis.chip.copyWith(height: 1.35))),
                    ]),
                  ),
                  if (!_busy) ...[
                    const SizedBox(height: Gap.section),
                    ActionBar('Thử lại', onTap: _go),
                    const SizedBox(height: Gap.plate),
                    ActionBar('Mở bản cũ', lamp: false, onTap: _start),
                  ],
                ]),
              ),
            ),
          ),
        ),
      );
}
