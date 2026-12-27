import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// How the window is divided. Every size-dependent choice of the shell is made here, from the space there is and
/// never from the kind of device: a phone on its side, a split iPad and a small desktop window are the same case.
class Frame {
  const Frame._({required this.size, required this.split});

  factory Frame.of(Size size) => Frame._(size: size, split: size.width >= 560 && size.width >= size.height * 1.15);

  final Size size;

  /// The TV and the knobs on the left, the page on the right. Otherwise everything is stacked, knobs at the bottom.
  final bool split;

  /// Room for the picture on every page. Without it, the pages that are lists show one line about the TV instead.
  bool get tall => size.width >= 600 && size.height >= 1000;

  double leftWidth({required bool screen}) =>
      size.width * (size.width < 760 ? .45 : screen ? .58 : size.width > 1000 ? .52 : .47);

  /// The picture's width when stacked: as wide as it can be while the page below keeps most of the height.
  double glassWidth({required bool screen, required double margin}) {
    final across = size.width - margin * 2;
    final byHeight = size.height * (screen ? .55 : tall ? .36 : .3) * 16 / 9;
    return byHeight < 220 ? (across < 220 ? across : 220) : (byHeight < across ? byHeight : across);
  }
}

/// A height at which a page has to fit the remote beside its keys instead of above them.
bool isShort(BuildContext context) => MediaQuery.sizeOf(context).height < 560;

/// Rows of equal plates, in as many columns as fit.
class PlateGrid extends StatelessWidget {
  const PlateGrid({super.key, required this.children, this.minWidth = 320});
  final List<Widget> children;

  /// The narrowest a column may be at the normal text size.
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final least = MediaQuery.textScalerOf(context).scale(minWidth);
        final columns = max(1, min(min(3, children.length), ((box.maxWidth + Gap.plate) / (least + Gap.plate)).floor()));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i += columns)
            Padding(
              padding: EdgeInsets.only(bottom: i + columns < children.length ? Gap.plate : 0),
              child: columns == 1
                  ? children[i]
                  : IntrinsicHeight(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (var column = 0; column < columns; column++) ...[
                          if (column > 0) const SizedBox(width: Gap.plate),
                          Expanded(
                              child: i + column < children.length ? children[i + column] : const SizedBox.shrink()),
                        ],
                      ]),
                    ),
            ),
        ]);
      });
}

/// Two groups of sections: side by side where both have room, one after the other where not.
class TwoUp extends StatelessWidget {
  const TwoUp({super.key, required this.first, required this.second, this.from = 640});
  final List<Widget> first, second;
  final double from;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        Widget column(List<Widget> children) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(from)) return column([...first, ...second]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: column(first)),
          const SizedBox(width: 24),
          Expanded(child: column(second)),
        ]);
      });
}
