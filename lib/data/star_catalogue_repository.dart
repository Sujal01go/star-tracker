import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/star.dart';
import 'default_stars_data.dart';
import 'local_star_catalogue.dart';

/// Repository for managing and querying astronomical star catalogues.
/// Keeps the 232 curated landmark/constellation stars separate from the
/// 15,326 fainter Hipparcos star-hopping stars (mag <= 7.0) shown progressively
/// as you zoom in on the Sky Map.
class StarCatalogueRepository {
  List<Star> _stars = _initAllCatalogueStars();
  List<Star> _starHoppingStars = const [];
  Map<String, Star> _starsById = {};
  Map<String, Star> _hoppingStarsById = {};
  bool _isLoaded = true;
  bool _hoppingLoaded = false;

  StarCatalogueRepository() {
    _indexStars();
  }

  static List<Star> _initAllCatalogueStars() {
    try {
      final List<dynamic> jsonList =
          jsonDecode(allCatalogueStarsJson) as List<dynamic>;
      return jsonList
          .map((item) => Star.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return LocalStarCatalogue.defaultStars;
    }
  }

  bool get isLoaded => _isLoaded;
  bool get isStarHoppingLoaded => _hoppingLoaded;
  List<Star> get allStars => _stars;
  List<Star> get starHoppingStars => _starHoppingStars;

  void _indexStars() {
    _starsById = {for (final star in _stars) star.id: star};
  }

  /// Loads the curated bright-star catalogue and the faint star-hopping subset
  /// from local asset storage.
  Future<void> loadCatalogue([
    String assetPath = 'assets/catalogues/stars.json',
  ]) async {
    try {
      final jsonString = await rootBundle.loadString(assetPath);
      final List<dynamic> jsonList = jsonDecode(jsonString) as List<dynamic>;
      _stars = jsonList
          .map((item) => Star.fromJson(item as Map<String, dynamic>))
          .toList();
      _indexStars();
      _isLoaded = true;
    } catch (e) {
      _isLoaded = true;
    }
    await loadStarHoppingCatalogue();
  }

  /// Loads compact Hipparcos star-hopping reference stars (mag <= 6.0)
  /// formatted as `[hipId, raDeg, decDeg, mag, bv]`.
  Future<void> loadStarHoppingCatalogue([
    String assetPath = 'assets/catalogues/star_hopping.json',
  ]) async {
    if (_hoppingLoaded) return;
    try {
      final jsonString = await rootBundle.loadString(assetPath);
      final List<dynamic> rows = jsonDecode(jsonString) as List<dynamic>;
      final loaded = <Star>[];
      final byId = <String, Star>{};
      for (final raw in rows) {
        if (raw is! List || raw.length < 4) continue;
        final hipInt = (raw[0] as num).toInt();
        final id = 'HIP $hipInt';
        if (_starsById.containsKey(id) || byId.containsKey(id)) continue;
        final ra = (raw[1] as num).toDouble();
        final dec = (raw[2] as num).toDouble();
        final mag = (raw[3] as num).toDouble();
        final bv = raw.length >= 5 && raw[4] != null
            ? (raw[4] as num).toDouble()
            : null;
        final star = Star(
          id: id,
          name: id,
          rightAscension: ra,
          declination: dec,
          apparentMagnitude: mag,
          colorIndexBv: bv,
          coordinateEpoch: 2000.0,
        );
        loaded.add(star);
        byId[id] = star;
      }
      _starHoppingStars = List.unmodifiable(loaded);
      _hoppingStarsById = byId;
      _hoppingLoaded = true;
    } catch (_) {
      _hoppingLoaded = true;
    }
  }

  /// Retrieves a star by its stable catalogue ID (e.g. "HIP 32349"), checking
  /// curated bright stars first, then star-hopping reference stars.
  Star? getStarById(String id) => _starsById[id] ?? _hoppingStarsById[id];

  /// Filters stars by maximum visual magnitude (brighter than or equal to [maxMagnitude]).
  List<Star> getStarsWithMagnitudeLimit(double maxMagnitude) {
    return _stars.where((s) => s.apparentMagnitude <= maxMagnitude).toList();
  }

  /// Searches for stars matching a query against common name, Bayer designation,
  /// constellation, or catalogue identifier (including star-hopping HIP IDs).
  List<Star> search(String query) {
    final clean = query.trim().toLowerCase();
    if (clean.isEmpty) return _stars;

    final matches = _stars.where((star) {
      if (star.id.toLowerCase().contains(clean)) {
        return true;
      }
      if (star.commonName != null &&
          star.commonName!.toLowerCase().contains(clean)) {
        return true;
      }
      if (star.bayerDesignation != null &&
          star.bayerDesignation!.toLowerCase().contains(clean)) {
        return true;
      }
      if (star.aliases.any((alias) => alias.toLowerCase().contains(clean)) ||
          star.name.toLowerCase().contains(clean)) {
        return true;
      }
      if (star.constellationId != null &&
          star.constellationId!.toLowerCase() == clean) {
        return true;
      }
      return false;
    }).toList();

    // Allow searching the 15,326 star-hopping reference stars by HIP identifier.
    if (clean.startsWith('hip') || RegExp(r'^\d{3,}$').hasMatch(clean)) {
      var added = 0;
      for (final star in _starHoppingStars) {
        if (star.id.toLowerCase().contains(clean)) {
          matches.add(star);
          added++;
          if (added >= 25) break;
        }
      }
    }
    return matches;
  }
}
