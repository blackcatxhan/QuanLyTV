import 'package:flutter/services.dart';

import 'tv/live.dart';

/// The decoder of iPhone and iPad, in ios/Runner/TvVideo.swift.
class AppleVideo implements VideoDecoder {
  static const _channel = MethodChannel('quanlytv/video');
  Future<int>? _texture;

  @override
  Future<int> open() => _texture ??= _channel.invokeMethod<int>('open').then((id) => id!);

  @override
  Future<void> show(Uint8List picture) => _channel.invokeMethod<void>('show', picture);

  @override
  void close() {
    _texture = null;
    _channel.invokeMethod<void>('close').ignore();
  }
}
