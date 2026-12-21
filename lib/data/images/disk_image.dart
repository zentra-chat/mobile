import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'image_cache.dart';

/// Network image backed by [ImageDiskCache].
///
/// A cached copy is painted immediately and revalidated in the background. If
/// the copy changed it is evicted from the in-memory cache, so the next build
/// of the widget shows the new image instead of the old one.
class DiskImage extends ImageProvider<DiskImage> {
  const DiskImage(this.url, {this.scale = 1.0});

  final String url;
  final double scale;

  @override
  Future<DiskImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<DiskImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(DiskImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: scale,
      debugLabel: url,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final cache = ImageDiskCache.instance;
    var file = await cache.cached(url);
    if (file == null) {
      file = await cache.download(url);
    } else {
      unawaited(
        cache.refresh(url).then((changed) {
          if (!changed) return;
          PaintingBinding.instance.imageCache.evict(this);
        }),
      );
    }
    if (file == null) {
      throw StateError('Failed to load image: $url');
    }
    final bytes = await file.readAsBytes();
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) {
    return other is DiskImage && other.url == url && other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() => 'DiskImage("$url", scale: $scale)';
}
