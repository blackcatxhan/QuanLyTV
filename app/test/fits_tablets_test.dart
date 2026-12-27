import 'dart:ui';

import 'fits.dart';

void main() => everyPageFits(const {
    'small tablet': Size(600, 960), 'open foldable': Size(700, 840), 'iPad': Size(834, 1194), //
    'large iPad': Size(1024, 1366), 'iPad on its side': Size(1194, 834),
  });
