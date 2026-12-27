import 'dart:ui';

import 'fits.dart';

void main() => everyPageFits(const {
    'small phone': Size(320, 568), 'iPhone': Size(402, 874), 'small phone on its side': Size(568, 320), //
    'older iPhone on its side': Size(667, 375), 'phone on its side': Size(874, 402),
  });
