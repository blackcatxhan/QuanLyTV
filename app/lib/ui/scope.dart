import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../update.dart';

/// Hands the session to every screen and rebuilds the ones that read it.
class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child}) : super(notifier: session);

  static Session of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;

  /// For callbacks, which must not subscribe.
  static Session read(BuildContext context) => context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}

class UpdateScope extends InheritedNotifier<Updater> {
  const UpdateScope({super.key, required Updater updater, required super.child}) : super(notifier: updater);

  static Updater of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<UpdateScope>()!.notifier!;
}
