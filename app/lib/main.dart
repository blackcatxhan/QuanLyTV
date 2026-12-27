import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'adb_tv.dart';
import 'session.dart';
import 'store.dart';
import 'ui/app.dart';
import 'video.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final store = FileStore();
  final session = Session(
    store: store,
    shelf: DeviceShelf(),
    library: Library(rootBundle),
    decoder: Platform.isIOS ? AppleVideo() : null,
    link: (host, {onAskAllow}) async => AdbTv.connect(host, await store.key(), onAskAllow: onAskAllow),
  );
  unawaited(store.key()); // made ahead of the first connection, which would otherwise wait for it
  unawaited(session.start());
  runApp(QuanLyTvApp(session: session));
}
