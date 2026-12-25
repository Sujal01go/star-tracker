import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/star.dart';

/// Spectral optical star sprites generated for crisp, photorealistic rendering
/// across all spectral classes (O/B, A, F, G, K, M) at 60 fps.
enum StarSpectralClass { ob, a, f, g, k, m }

class StarSpriteService {
  static const Map<StarSpectralClass, String> assetPaths = {
    StarSpectralClass.ob: 'assets/images/stars/star_ob.png',
    StarSpectralClass.a: 'assets/images/stars/star_a.png',
    StarSpectralClass.f: 'assets/images/stars/star_f.png',
    StarSpectralClass.g: 'assets/images/stars/star_g.png',
    StarSpectralClass.k: 'assets/images/stars/star_k.png',
    StarSpectralClass.m: 'assets/images/stars/star_m.png',
  };

  static final Map<StarSpectralClass, ui.Image> _uiImageCache = {};
  static Future<void>? _loadingImages;

  static Map<StarSpectralClass, ui.Image> get uiImages => _uiImageCache;

  /// Classifies a star into one of 6 optical sprite palettes using its B-V
  /// color index when available, otherwise its spectral class prefix.
  static StarSpectralClass classify(Star star) {
    final bv = star.colorIndexBv;
    if (bv != null) {
      if (bv < 0.0) return StarSpectralClass.ob;
      if (bv < 0.3) return StarSpectralClass.a;
      if (bv < 0.58) return StarSpectralClass.f;
      if (bv < 0.82) return StarSpectralClass.g;
      if (bv < 1.38) return StarSpectralClass.k;
      return StarSpectralClass.m;
    }

    final spec = (star.spectralType ?? '').trim().toUpperCase();
    if (spec.startsWith('O') || spec.startsWith('B')) {
      return StarSpectralClass.ob;
    }
    if (spec.startsWith('A')) return StarSpectralClass.a;
    if (spec.startsWith('F')) return StarSpectralClass.f;
    if (spec.startsWith('G')) return StarSpectralClass.g;
    if (spec.startsWith('K')) return StarSpectralClass.k;
    if (spec.startsWith('M') || spec.startsWith('C') || spec.startsWith('S')) {
      return StarSpectralClass.m;
    }
    return StarSpectralClass.a;
  }

  static Future<void> preloadUiImages() {
    if (_uiImageCache.length >= assetPaths.length) {
      return Future.value();
    }
    return _loadingImages ??= _loadUiImages();
  }

  static Future<void> _loadUiImages() async {
    try {
      final loaded = <StarSpectralClass, ui.Image>{};
      await Future.wait(
        assetPaths.entries.map((entry) async {
          try {
            final data = await rootBundle.load(entry.value);
            final codec = await ui.instantiateImageCodec(
              data.buffer.asUint8List(),
            );
            loaded[entry.key] = (await codec.getNextFrame()).image;
          } catch (e) {
            debugPrint('Could not load star sprite for ${entry.key}: $e');
          }
        }),
      );
      _uiImageCache.addAll(loaded);
    } finally {
      _loadingImages = null;
    }
  }
}
