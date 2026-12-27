import 'dart:ui';

import 'fits.dart';

void main() => everyPageFits(const {
    'small window': Size(360, 480), 'square window': Size(900, 900), 'low window': Size(1200, 480), //
    'laptop': Size(1366, 700), 'desktop': Size(1920, 1040), 'large desktop': Size(2560, 1400),
  });
