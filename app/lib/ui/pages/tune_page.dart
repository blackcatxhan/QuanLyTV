import 'package:material_ui/material_ui.dart';

import '../../session.dart';
import '../../tv/extras.dart' as extras;
import '../../tv/names.dart';
import '../../tv/tune.dart' as tune;
import '../parts/controls.dart';
import '../parts/dialogs.dart';
import '../parts/surfaces.dart';
import '../scope.dart';
import '../theme.dart';

const _kinds = {
  tune.Kind.data: 'Thu thập dữ liệu',
  tune.Kind.ads: 'Quảng cáo và gợi ý',
  tune.Kind.shop: 'Trưng bày ở cửa hàng',
  tune.Kind.other: 'Gói khác ít dùng',
};

/// Turning off what this TV does not need.
class TunePage extends StatefulWidget {
  const TunePage({super.key});

  @override
  State<TunePage> createState() => _TunePageState();
}

class _TunePageState extends State<TunePage> {
  late final Session _session = SessionScope.read(context);
  tune.Plan? _plan;
  Map<String, extras.AppDetail> _names = {};
  Set<String> _chosen = {};
  bool _reading = true;
  Job? _seen;

  @override
  void initState() {
    super.initState();
    _seen = _session.job;
    _session.addListener(_watch);
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  @override
  void dispose() {
    _session.removeListener(_watch);
    super.dispose();
  }

  /// A finished job may have changed what is on.
  void _watch() {
    final job = _session.job;
    if (job == null || identical(job, _seen) || job.state == JobState.running || job.state == JobState.waiting) return;
    _seen = job;
    _read();
  }

  Future<void> _read() async {
    if (!mounted) return;
    setState(() => _reading = true);
    final plan = await _session.tunePlan();
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _reading = false;
      _chosen = {for (final offer in plan?.offers ?? const <tune.Offer>[]) if (offer.ticked) offer.package};
    });
    final unnamed = [for (final offer in plan?.offers ?? const <tune.Offer>[]) offer.package]
      ..removeWhere(_names.containsKey);
    if (unnamed.isEmpty) return;
    final named = await _session.act((tv) async => extras.appDetails(tv, await _session.library.helper(), unnamed));
    if (named != null && mounted) setState(() => _names = {..._names, ...named});
  }

  String _name(String package) {
    final label = _names[package]?.label ?? '';
    return label.isEmpty ? guessName(package) : label;
  }

  Future<void> _start() async {
    final packages = [for (final offer in _plan!.offers) if (_chosen.contains(offer.package)) offer.package];
    if (await confirm(context,
        title: 'Tắt ${packages.length} gói?',
        text: 'Các gói chỉ bị tắt, không bị gỡ, và ứng dụng ghi lại để bạn hoàn tác. Xong rồi hãy thử remote, '
            'cổng HDMI và phần Cài đặt của TV trước khi khởi động lại TV.',
        yes: 'Tắt ${packages.length} gói')) {
      _session.turnOff(packages);
    }
  }

  Future<void> _undo() async {
    if (await confirm(context,
        title: 'Bật lại các gói đã tắt?',
        text: 'TV trở về như trước khi tối ưu bằng ứng dụng này. Quảng cáo và gợi ý có thể hiện lại.',
        yes: 'Bật lại tất cả')) {
      _session.turnBackOn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final plan = _plan;
    // The record may name more than is off: a stop halfway, or a package turned on again by hand.
    final mine = plan == null ? session.turnedOff.length : session.turnedOff.where(plan.off.contains).length;
    final free = session.connected && !session.busy && !_reading;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      if (plan == null)
        Note(_reading
            ? 'Đang nhận dạng TV và kiểm tra các gói.'
            : 'Chưa đọc được các gói của TV này nên không tắt gì cả.')
      else ...[
        PlateRow(
          title: plan.tested?.tv ?? 'Chưa có danh sách cho TV này',
          detail: plan.tested != null
              ? 'Đã có người thử danh sách này trên đúng mẫu TV của bạn'
              : 'Chưa ai thử trên mẫu này, nên chỉ gợi ý gói mà nhiều TV khác đã tắt',
          detailLines: 2,
          lead: Lamp(lit: plan.tested != null, size: 9),
        ),
        if (plan.alreadyOff > 0) Note('${plan.alreadyOff} gói trong danh sách đang tắt sẵn.'),
      ],
      if (mine > 0) ...[
        const SizedBox(height: Gap.plate),
        PlateRow(
          title: 'Đã tắt $mine gói',
          detail: 'Bằng ứng dụng này',
          trail: SmallKey('Hoàn tác', icon: Icons.undo_rounded, onTap: free ? _undo : null),
        ),
      ],
      if (plan != null) ...[
        if (plan.offers.isEmpty)
          Note(plan.alreadyOff > 0 ? 'TV đã được tối ưu, không còn gì cần tắt.' : 'Không có gói nào cần tắt trên TV này.')
        else ...[
          const SizedBox(height: Gap.plate),
          ActionBar('Tắt ${_chosen.length} gói', onTap: free && _chosen.isNotEmpty ? _start : null),
          const Note('Bấm vào từng gói để chọn hoặc bỏ chọn. Ứng dụng mà gia đình có thể đang dùng không được chọn sẵn.'),
        ],
        for (final MapEntry(key: kind, value: title) in _kinds.entries)
          if (plan.offers.where((offer) => offer.kind == kind).toList() case final offers when offers.isNotEmpty) ...[
            SectionStamp(title),
            for (final offer in offers)
              Padding(padding: const EdgeInsets.only(bottom: Gap.plate), child: _row(offer.package)),
          ],
        if (plan.held.isNotEmpty) ...[
          const SectionStamp('Giữ lại vì TV cần'),
          for (final package in plan.held)
            Padding(
                padding: const EdgeInsets.only(bottom: Gap.plate),
                child: PlateRow(title: _name(package), detail: package)),
        ],
      ],
    ]);
  }

  Widget _row(String package) {
    final chosen = _chosen.contains(package);
    return MergeSemantics(
      child: Semantics(
        toggled: chosen,
        child: PlateRow(
          title: _name(package),
          detail: package,
          lead: Lamp(lit: chosen, size: 9),
          trail: GlassChip(chosen ? 'Sẽ tắt' : 'Giữ lại'),
          onTap: () => setState(() => chosen ? _chosen.remove(package) : _chosen.add(package)),
        ),
      ),
    );
  }
}
