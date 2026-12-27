import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../update.dart';
import 'scope.dart';
import 'shell.dart';
import 'theme.dart';

class QuanLyTvApp extends StatefulWidget {
  const QuanLyTvApp({super.key, required this.session, required this.updater});
  final Session session;
  final Updater updater;

  @override
  State<QuanLyTvApp> createState() => _QuanLyTvAppState();
}

class _QuanLyTvAppState extends State<QuanLyTvApp> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: widget.session.pause, onShow: widget.session.resume);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SessionScope(
        session: widget.session,
        child: UpdateScope(
        updater: widget.updater,
        child: MaterialApp(
          title: 'Quản lý TV',
          debugShowCheckedModeBanner: false,
          theme: chassisTheme(Brightness.light),
          darkTheme: chassisTheme(Brightness.dark),
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Larger system text is followed up to the point where a key still holds its label.
          builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: child!),
          home: const Shell(),
        ),
        ),
      );
}
