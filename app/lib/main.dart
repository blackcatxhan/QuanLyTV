import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'adb_tv.dart';
import 'install.dart';
import 'replace.dart';
import 'session.dart';
import 'store.dart';
import 'ui/app.dart';
import 'update.dart';
import 'video.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows && arguments.length == 2 && arguments.first == replaceFlag) {
    return runApp(ReplaceApp(to: Directory(arguments.last)));
  }
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final store = FileStore();
  final shelf = DeviceShelf();
  final session = Session(
    store: store,
    shelf: shelf,
    library: Library(rootBundle),
    decoder: Platform.isIOS ? AppleVideo() : null,
    link: (host, {onAskAllow}) async => AdbTv.connect(host, await store.key(), onAskAllow: onAskAllow),
  );
  unawaited(store.key()); // made ahead of the first connection, which would otherwise wait for it
  unawaited(session.start());
  final updater = Updater(store: store, installer: deviceInstaller(shelf));
  unawaited(updater.start());
  runApp(QuanLyTvApp(session: session, updater: updater));
}
