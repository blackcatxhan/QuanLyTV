import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../tv/names.dart';
import '../../tv/ops.dart' as ops;
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/layout.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';
import 'apps_page.dart' show pickFiles;

class FilesPage extends StatefulWidget {
  const FilesPage({super.key});

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  String _folder = ops.root;
  List<ops.TvFile>? _files;

  Session get _session => SessionScope.read(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open(_folder));
  }

  Future<void> _open(String path) async {
    if (!mounted) return;
    final files = await _session.act((tv) => ops.listDir(tv, path));
    if (files != null && mounted) {
      setState(() {
        _folder = path;
        _files = files;
      });
    }
  }

  Future<void> _create() async {
    final name = await askText(
      context,
      title: 'Thư mục mới',
      text: 'Tạo trong $_folder',
      yes: 'Tạo',
      hint: 'Tên thư mục',
    );
    if (name == null || !mounted) return;
    if (await _session.tell((tv) => ops.makeDir(tv, _folder, name), done: 'Đã tạo')) await _open(_folder);
  }

  Future<void> _delete(ops.TvFile file) async {
    if (!await confirm(
      context,
      title: 'Xóa ${file.name}?',
      text: file.folder
          ? 'Cả thư mục và mọi thứ bên trong bị xóa khỏi TV. Không hoàn tác được.'
          : 'Tệp bị xóa khỏi TV. Không hoàn tác được.',
      yes: 'Xóa',
    )) {
      return;
    }
    if (!mounted) return;
    if (await _session.tell((tv) => ops.delete(tv, '$_folder/${file.name}'), done: 'Đã xóa')) await _open(_folder);
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final c = Chassis.of(context);
    final parts = _folder.split('/').where((part) => part.isNotEmpty).toList();
    final folder = _folder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ActionBar(
                'Chép tệp lên TV',
                onTap: session.connected
                    ? () => pickFiles(
                        context,
                        (name, size, open) => session.upload(
                          name,
                          size,
                          open,
                          folder,
                          after: () => folder == _folder ? _open(folder) : null,
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(width: Gap.plate),
            SmallKey(
              'Thư mục mới',
              icon: Icons.create_new_folder_outlined,
              iconOnly: true,
              onTap: session.connected ? _create : null,
            ),
          ],
        ),
        const SizedBox(height: Gap.plate),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true, // a long path shows its end, where the person is
            child: Row(
              children: [
                for (final (i, part) in parts.indexed) ...[
                  if (i > 0) Icon(Icons.chevron_right_rounded, size: 18, color: c.secondary),
                  SmallKey(
                    i == 0 ? 'Bộ nhớ TV' : part,
                    selected: i == parts.length - 1,
                    onTap: () => _open('/${parts.take(i + 1).join('/')}'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (_files case final files?)
          PlateGrid(
            children: [
              for (final file in files)
              PlateRow(
                title: file.name,
                detail: file.folder ? file.time : '${formatBytes(file.size)} · ${file.time}',
                lead: Icon(file.folder ? Icons.folder_rounded : Icons.insert_drive_file_outlined, color: c.secondary),
                onTap: file.folder
                    ? () => _open('$_folder/${file.name}')
                    : () => session.download('$_folder/${file.name}'),
                trail: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!file.folder)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Icon(Icons.download_rounded, size: 20, color: c.secondary),
                      ),
                    SmallKey(
                      'Xóa ${file.name}',
                      icon: Icons.delete_outline_rounded,
                      iconOnly: true,
                      onTap: () => _delete(file),
                    ),
                  ],
                ),
              ),
            ],
          ),
        if (_files?.isEmpty ?? false) const Note('Thư mục trống.'),
        if (_files == null) const Note('Đang mở thư mục.'),
      ],
    );
  }
}
