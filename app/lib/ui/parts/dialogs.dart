import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'controls.dart';
import 'surfaces.dart';

/// A plate that slides up from the bottom on a phone and sits in the middle of a tablet.
Future<T?> openPanel<T>(BuildContext context, {required String title, required WidgetBuilder builder}) {
  Widget panel(BuildContext context) {
    final c = Chassis.of(context);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(14), bottom: Radius.circular(8)),
      child: Faceplate(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(Gap.margin, 16, Gap.margin, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Semantics(header: true, child: Text(title, style: c.plateTitle.copyWith(fontSize: 19)))),
                SmallKey('Đóng', icon: Icons.close_rounded, iconOnly: true, onTap: () => Navigator.pop(context)),
              ]),
              const SizedBox(height: 12),
              Flexible(child: SingleChildScrollView(child: builder(context))),
            ]),
          ),
        ),
      ),
    );
  }

  if (MediaQuery.sizeOf(context).width >= 720) {
    return showDialog<T>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: panel(context)),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: panel,
  );
}

/// Ask before something that cannot be taken back. True only when the person says yes.
Future<bool> confirm(BuildContext context, {required String title, required String text, required String yes}) async =>
    await openPanel<bool>(
      context,
      title: title,
      builder: (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(text, style: Chassis.of(context).body),
        const SizedBox(height: 18),
        ActionBar(yes, lamp: false, onTap: () => Navigator.pop(context, true)),
        const SizedBox(height: Gap.plate),
        ActionBar('Hủy', lamp: false, onTap: () => Navigator.pop(context, false)),
      ]),
    ) ??
    false;

/// Ask for one line of text. Null when the person changes their mind.
Future<String?> askText(BuildContext context,
    {required String title, required String text, required String yes, String hint = '', TextInputType? keyboard}) async {
  final answer = await openPanel<String>(
    context,
    title: title,
    builder: (context) => _TextQuestion(text: text, yes: yes, hint: hint, keyboard: keyboard),
  );
  return answer == null || answer.isEmpty ? null : answer;
}

class _TextQuestion extends StatefulWidget {
  const _TextQuestion({required this.text, required this.yes, required this.hint, this.keyboard});
  final String text, yes, hint;
  final TextInputType? keyboard;

  @override
  State<_TextQuestion> createState() => _TextQuestionState();
}

class _TextQuestionState extends State<_TextQuestion> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _input.text.trim());

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.text, style: Chassis.of(context).body),
        const SizedBox(height: 12),
        Slot(controller: _input, hint: widget.hint, keyboard: widget.keyboard, autofocus: true, onSubmitted: (_) => _done()),
        const SizedBox(height: 14),
        ActionBar(widget.yes, onTap: _done),
      ]);
}

/// Choose one of a list. Null when the person changes their mind.
Future<T?> choose<T>(BuildContext context, {required String title, required Map<T, String> options, T? current}) =>
    openPanel<T>(
      context,
      title: title,
      builder: (context) => Column(children: [
        for (final MapEntry(key: option, value: label) in options.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PlateRow(
              title: label,
              selected: option == current,
              trail: option == current ? Icon(Icons.check_rounded, color: Chassis.of(context).ink) : null,
              onTap: () => Navigator.pop(context, option),
            ),
          ),
      ]),
    );

/// A row that shows its value and opens [choose].
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    this.detail,
    required this.options,
    required this.value,
    required this.onChanged,
    this.unknown = 'Không rõ',
  });
  final String title, unknown;
  final String? detail;
  final Map<T, String> options;
  final T? value;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) => PlateRow(
        title: title,
        detail: detail,
        detailLines: 2,
        trail: GlassChip(options[value] ?? unknown),
        onTap: onChanged == null
            ? null
            : () async {
                final picked = await choose(context, title: title, options: options, current: value);
                if (picked != null) onChanged!(picked);
              },
      );
}
