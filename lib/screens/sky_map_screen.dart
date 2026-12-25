import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import '../app/theme.dart';
import '../astronomy/astronomy_engine.dart';
import '../astronomy/celestial_details_helper.dart';
import '../astronomy/spherical_geometry.dart';
import '../data/asterism_catalogue.dart';
import '../data/constellation_repository.dart';
import '../data/deep_sky_catalogue_repository.dart';
import '../data/meteor_shower_catalogue.dart';
import '../data/star_catalogue_repository.dart';
import '../models/constellation.dart';
import '../models/deep_sky_object.dart';
import '../models/meteor_shower.dart';
import '../models/observation_time.dart';
import '../models/observer_location.dart';
import '../models/planet.dart';
import '../models/sky_position.dart';
import '../models/star.dart';
import '../rendering/sky_projection.dart';
import '../rendering/star_map_painter.dart';
import '../rendering/star_rendering_style.dart';
import '../sensors/device_orientation_service.dart';
import '../sensors/magnetic_declination.dart';
import '../services/constellation_asset_service.dart';
import '../services/jpl_horizons_service.dart';
import '../services/location_service.dart';
import '../services/planet_data_service.dart';
import '../services/preferences_service.dart';
import '../services/star_sprite_service.dart';
import '../widgets/location_indicator.dart';
import '../widgets/orientation_indicator.dart';
import '../widgets/sky_map_controls.dart';
import '../widgets/star_information_card.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'star_details_screen.dart';
import 'time_selection_screen.dart';

typedef _SkyViewPose = ({double azimuth, double altitude, double roll});

/// Primary interactive star-tracking canvas screen.
class SkyMapScreen extends StatefulWidget {
  final bool isActive;
  final StarCatalogueRepository starRepository;
  final ConstellationRepository constellationRepository;
  final AstronomyEngine astronomyEngine;
  final DeviceOrientationService orientationService;
  final PreferencesService? preferencesService;

  const SkyMapScreen({
    super.key,
    this.isActive = true,
    required this.starRepository,
    required this.constellationRepository,
    required this.astronomyEngine,
    required this.orientationService,
    this.preferencesService,
  });

  @override
  State<SkyMapScreen> createState() => SkyMapScreenState();
}

class SkyMapScreenState extends State<SkyMapScreen>
    with TickerProviderStateMixin {
  // Rendering & Camera parameters
  static const double _initialFieldOfView = 110.0;
  double _fieldOfView = _initialFieldOfView; // degrees
  double _previousScaleFov = _initialFieldOfView;
  double _previousGestureScale = 1.0;
  int _lastGesturePointerCount = 1;
  Offset? _lastPanFocalPoint;
  Size _gestureViewportSize = Size.zero;
  bool _gestureHadMultiplePointers = false;
  late final Ticker _inertiaTicker;
  late final Ticker _cameraPoseTicker;
  late final Ticker _planetPositionTicker;
  late final Ticker _zoomTicker;
  late final AnimationController _reticlePulseController;
  late final ValueNotifier<_SkyViewPose> _displayedPoseNotifier;
  late final ValueNotifier<double> _fieldOfViewNotifier;
  late final ValueNotifier<Map<String, SkyPosition>>
  _displayedPlanetPositionsNotifier;
  late final ValueNotifier<int> _skyRevisionNotifier;
  late final ValueNotifier<String> _clockTextNotifier;
  late final Listenable _mapRenderListenable;
  late _SkyViewPose _displayedPose;
  _SkyViewPose? _cameraTargetPose;
  double? _targetFieldOfView;
  Duration? _lastZoomTick;
  Map<String, SkyPosition> _displayedPlanetPositions = {};
  Map<String, SkyPosition>? _planetTransitionStart;
  Map<String, SkyPosition>? _planetTransitionTarget;
  Duration? _planetTransitionStartedAt;
  Offset _inertiaVelocity = Offset.zero;
  Duration? _lastInertiaTick;
  Duration? _lastCameraPoseTick;
  static const double _trackingPoseTimeConstant = 0.09;
  static const Duration _planetPositionTransitionDuration = Duration(
    milliseconds: 550,
  );

  // Visual style state
  late StarRenderingStyle _style;

  // Selected star or planet state
  String? _selectedStarId;
  String? _cachedCardVisKey;
  String? _cachedCardVisLine;
  final DeepSkyCatalogueRepository _deepSkyRepository =
      DeepSkyCatalogueRepository();
  final JplHorizonsService _jplHorizonsService = JplHorizonsService();
  DateTime? _lastHorizonsAttemptAt;
  DateTime? _lastHorizonsObservationTime;
  bool _horizonsRequestInProgress = false;
  Timer? _horizonsRefreshTimer;
  Map<String, Offset> _renderedStarOffsets = {};

  // Cached calculated sky positions
  Map<String, SkyPosition> _computedPositions = {};
  Map<String, SkyPosition> _computedHoppingPositions = {};
  DateTime? _lastHoppingComputedAt;
  Map<String, SkyPosition> _computedConstellationPositions = {};
  List<List<SkyPosition>> _computedConstellationBoundaryPositions = [];
  Map<String, SkyPosition> _computedDeepSkyPositions = {};
  Map<String, SkyPosition> _computedMeteorPositions = {};
  List<MeteorShower> _activeMeteorShowers = [];
  List<SkyPosition> _computedMilkyWayPlane = [];

  // Timers
  Timer? _realTimeClockTimer;
  Timer? _hoppingPrewarmTimer;
  bool _mapAssetsReady = false;

  @override
  void initState() {
    super.initState();
    _inertiaTicker = createTicker(_stepInertia);
    _cameraPoseTicker = createTicker(_stepCameraPose);
    _planetPositionTicker = createTicker(_stepPlanetPositionTransition);
    _zoomTicker = createTicker(_stepZoom);
    _reticlePulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _displayedPose = _readOrientationPose();
    _cameraTargetPose = _displayedPose;
    _displayedPoseNotifier = ValueNotifier(_displayedPose);
    _fieldOfViewNotifier = ValueNotifier(_fieldOfView);
    _displayedPlanetPositionsNotifier = ValueNotifier(
      _displayedPlanetPositions,
    );
    _skyRevisionNotifier = ValueNotifier(0);
    _clockTextNotifier = ValueNotifier(_formatClock());
    _mapRenderListenable = Listenable.merge([
      _displayedPoseNotifier,
      _fieldOfViewNotifier,
      _displayedPlanetPositionsNotifier,
      _skyRevisionNotifier,
      _reticlePulseController,
    ]);
    _syncMagneticDeclination();
    _style =
        widget.preferencesService?.loadRenderingStyle() ??
        const StarRenderingStyle();

    // Start hardware sensors
    widget.orientationService.start();
    widget.orientationService.setTracking(true);
    widget.orientationService.addListener(_onOrientationUpdated);
    widget.astronomyEngine.addListener(_onAstronomyUpdated);

    // Initial astronomical computation
    _recomputeSkyPositions();
    _refreshHorizonsCoordinatesIfNeeded();

    // Setup 1-second real-time observation clock (only ticks while Sky Map is visible)
    _realTimeClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.isActive &&
          widget.astronomyEngine.time.isRealTime &&
          mounted) {
        widget.astronomyEngine.updateTime(ObservationTime.now());
      }
    });

    // Load catalogues and image assets together so the map switches from its
    // vector fallbacks to the complete sprite set in one frame.
    _prepareSkyMap();

    // Auto-acquire device GPS fix if location is still default Greenwich
    _initGpsLocation();
  }

  Future<void> _initGpsLocation() async {
    if (widget.astronomyEngine.location == ObserverLocation.greenwich) {
      final result = await LocationService.getCurrentGpsLocation();
      if (result.isSuccess && mounted) {
        widget.astronomyEngine.updateLocation(result.location!);
        widget.preferencesService?.saveLocation(result.location!);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Set observer location to ${result.location!.name}'),
            backgroundColor: AstroTrackColors.accentStrong,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  void _showLocationSelectionSheet() {
    final isNight = _style.nightMode;
    final cardBg = isNight
        ? const Color(0xF0200505)
        : AstroTrackColors.surface.withValues(alpha: 0.97);
    final borderColor = isNight
        ? const Color(0x66FF3333)
        : AstroTrackColors.line;
    final textPrimary = _style.textColor;
    final textSecondary = _style.secondaryTextColor;
    final accent = isNight ? Colors.redAccent : AstroTrackColors.accent;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          margin: const EdgeInsets.all(12.0),
          padding: const EdgeInsets.symmetric(horizontal: 18.0, vertical: 16.0),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20.0),
            border: Border.all(color: borderColor, width: 0.8),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 20.0,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.location_on, size: 20, color: accent),
                      const SizedBox(width: 8),
                      Text(
                        'Observer Location',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 16.0,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    color: textSecondary,
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Accurate star positions depend directly on your observer latitude and longitude.',
                style: TextStyle(color: textSecondary, fontSize: 11.5),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: accent.withValues(alpha: 0.18),
                  foregroundColor: accent,
                  side: BorderSide(color: accent.withValues(alpha: 0.6)),
                  padding: const EdgeInsets.symmetric(vertical: 12.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10.0),
                  ),
                ),
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text(
                  'Use Current GPS Location',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final result = await LocationService.getCurrentGpsLocation();
                  if (result.isSuccess && mounted) {
                    widget.astronomyEngine.updateLocation(result.location!);
                    widget.preferencesService?.saveLocation(result.location!);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Updated to ${result.location!.name}'),
                        backgroundColor: AstroTrackColors.accentStrong,
                      ),
                    );
                  } else if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(result.errorMessage ?? 'GPS unavailable'),
                        backgroundColor: Colors.redAccent,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 14),
              Text(
                'QUICK PRESETS',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 6),
              ...[
                ObserverLocation.newDelhi,
                ObserverLocation.tokyo,
                ObserverLocation.newYork,
                ObserverLocation.sydney,
                ObserverLocation.greenwich,
              ].map((loc) {
                final isCurrent =
                    widget.astronomyEngine.location.name == loc.name;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    isCurrent ? Icons.check_circle : Icons.circle_outlined,
                    size: 16,
                    color: isCurrent ? accent : textSecondary,
                  ),
                  title: Text(
                    loc.name,
                    style: TextStyle(
                      color: isCurrent ? accent : textPrimary,
                      fontWeight: isCurrent
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontSize: 13.0,
                    ),
                  ),
                  subtitle: Text(
                    '${loc.latitude >= 0 ? "${loc.latitude}°N" : "${-loc.latitude}°S"}, ${loc.longitude >= 0 ? "${loc.longitude}°E" : "${-loc.longitude}°W"}',
                    style: TextStyle(color: textSecondary, fontSize: 11.0),
                  ),
                  onTap: () {
                    widget.astronomyEngine.updateLocation(loc);
                    widget.preferencesService?.saveLocation(loc);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> _loadCatalogues() async {
    final loads = <Future<void>>[];
    if (!widget.starRepository.isLoaded) {
      loads.add(widget.starRepository.loadCatalogue());
    }
    if (!widget.constellationRepository.isLoaded) {
      loads.add(widget.constellationRepository.loadConstellations());
    }
    loads.add(_deepSkyRepository.loadCatalogue());
    await Future.wait(loads);
    // Pre-warm star-hopping positions off the zoom gesture path so crossing
    // FOV <= 38° never stalls a pinch or zoom animation.
    if (mounted && _computedHoppingPositions.isEmpty) {
      _hoppingPrewarmTimer?.cancel();
      _hoppingPrewarmTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _computedHoppingPositions.isEmpty) {
          _recomputeStarHoppingPositionsIfNeeded(force: true);
        }
      });
    }
    if (mounted) _recomputeSkyPositions();
  }

  Future<void> _prepareSkyMap() async {
    await Future.wait([
      _loadCatalogues(),
      PlanetDataService.preloadUiImages(),
      ConstellationAssetService.preloadUiImages(),
      StarSpriteService.preloadUiImages(),
    ]);
    if (mounted) setState(() => _mapAssetsReady = true);
  }

  void _onOrientationUpdated() {
    if (!mounted || !widget.isActive) return;

    _cameraTargetPose = _readOrientationPose();
    if (!_cameraPoseTicker.isActive) {
      _lastCameraPoseTick = null;
      _cameraPoseTicker.start();
    }
  }

  _SkyViewPose _readOrientationPose() => (
    azimuth: widget.orientationService.azimuth,
    altitude: widget.orientationService.altitude,
    roll: widget.orientationService.roll,
  );

  void _setDisplayedPose(_SkyViewPose pose) {
    _displayedPose = pose;
    _displayedPoseNotifier.value = pose;
  }

  void _setDisplayedPlanetPositions(Map<String, SkyPosition> positions) {
    _displayedPlanetPositions = positions;
    _displayedPlanetPositionsNotifier.value = positions;
  }

  void _stepCameraPose(Duration elapsed) {
    if (!mounted) return;

    final previousTick = _lastCameraPoseTick;
    _lastCameraPoseTick = elapsed;
    if (previousTick == null) return;

    final target = _cameraTargetPose;
    if (target == null) return;

    final deltaSeconds = ((elapsed - previousTick).inMicroseconds / 1000000.0)
        .clamp(0.0, 0.05)
        .toDouble();
    if (deltaSeconds <= 0.0) return;

    final baseTrackingTc = _fieldOfView >= 85.0
        ? 0.12
        : _trackingPoseTimeConstant;
    final timeConstant = widget.orientationService.isTrackingActive
        ? baseTrackingTc
        : 0.035;
    final alpha = 1.0 - math.exp(-deltaSeconds / timeConstant);
    final currentForward = _forwardForPose(_displayedPose);
    final targetForward = _forwardForPose(target);
    final forward = ((currentForward * (1.0 - alpha)) + (targetForward * alpha))
        .normalized();
    final currentRight = _rightForPose(_displayedPose);
    final targetRight = _rightForPose(target);
    final blendedRight = (currentRight * (1.0 - alpha)) + (targetRight * alpha);
    final right = (blendedRight - (forward * blendedRight.dot(forward)))
        .normalized();

    final horizontalLength = math.sqrt(
      forward.x * forward.x + forward.y * forward.y,
    );
    // Guard an ~8° cone around BOTH zenith and nadir so rocking across straight
    // up or straight down cannot flip atan2(x, y) by 180° and snap the view.
    final nearPole = horizontalLength <= 0.14;
    final azimuth = !nearPole
        ? SphericalGeometry.normalizeDegrees360(
            SphericalGeometry.toDegrees(math.atan2(forward.x, forward.y)),
          )
        : _displayedPose.azimuth;
    final altitude = SphericalGeometry.toDegrees(
      math.atan2(forward.z, horizontalLength),
    ).clamp(-89.5, 89.5);
    final azimuthRadians = SphericalGeometry.toRadians(azimuth);
    final horizonRight = Vector3(
      math.cos(azimuthRadians),
      -math.sin(azimuthRadians),
      0.0,
    );
    final horizonUp = horizonRight.cross(forward).normalized();
    final roll = !nearPole
        ? SphericalGeometry.toDegrees(
            math.atan2(right.dot(horizonUp), right.dot(horizonRight)),
          )
        : _displayedPose.roll;

    final remainingAngle = math.max(
      SphericalGeometry.toDegrees(
        math.acos(forward.dot(targetForward).clamp(-1.0, 1.0)),
      ),
      SphericalGeometry.toDegrees(
        math.acos(right.dot(targetRight).clamp(-1.0, 1.0)),
      ),
    );
    if (remainingAngle < 0.005) {
      // Avoid snapping azimuth/roll on the final settle frame inside the pole cone.
      _setDisplayedPose(
        nearPole
            ? (azimuth: azimuth, altitude: target.altitude.clamp(-89.5, 89.5), roll: roll)
            : target,
      );
      _cameraPoseTicker.stop();
      _lastCameraPoseTick = null;
    } else {
      _setDisplayedPose((azimuth: azimuth, altitude: altitude, roll: roll));
    }
  }

  Vector3 _forwardForPose(_SkyViewPose pose) =>
      SphericalGeometry.horizontalToUnitVector(
        pose.azimuth,
        pose.altitude,
      ).normalized();

  Vector3 _rightForPose(_SkyViewPose pose) {
    final azimuthRadians = SphericalGeometry.toRadians(pose.azimuth);
    final horizonRight = Vector3(
      math.cos(azimuthRadians),
      -math.sin(azimuthRadians),
      0.0,
    );
    final forward = _forwardForPose(pose);
    final horizonUp = horizonRight.cross(forward).normalized();
    final rollRadians = SphericalGeometry.toRadians(pose.roll);
    return ((horizonRight * math.cos(rollRadians)) +
            (horizonUp * math.sin(rollRadians)))
        .normalized();
  }

  void _syncDisplayedPlanetPositions() {
    final target = Map<String, SkyPosition>.of(
      widget.astronomyEngine.solarSystemPositions,
    );
    if (_displayedPlanetPositions.isEmpty) {
      _setDisplayedPlanetPositions(target);
      return;
    }

    if (_planetPositionTicker.isActive) {
      _planetTransitionTarget = target;
      return;
    }

    var largestShift = 0.0;
    for (final entry in target.entries) {
      final current = _displayedPlanetPositions[entry.key];
      if (current == null) continue;
      largestShift = math.max(
        largestShift,
        SphericalGeometry.angularDistance(
          current.azimuth,
          current.altitude,
          entry.value.azimuth,
          entry.value.altitude,
        ),
      );
    }

    // Ordinary time progression is imperceptible. Blend larger corrections,
    // such as a fresh Horizons result replacing the offline ephemeris, instead
    // of making a planet jump to a new coordinate in one frame.
    if (largestShift <= 0.08) {
      _setDisplayedPlanetPositions(target);
      return;
    }

    _planetTransitionStart = Map<String, SkyPosition>.of(
      _displayedPlanetPositions,
    );
    _planetTransitionTarget = target;
    _planetTransitionStartedAt = null;
    _planetPositionTicker.start();
  }

  void _stepPlanetPositionTransition(Duration elapsed) {
    if (!mounted) return;
    final start = _planetTransitionStart;
    final target = _planetTransitionTarget;
    if (start == null || target == null) {
      _planetPositionTicker.stop();
      return;
    }

    _planetTransitionStartedAt ??= elapsed;
    final progress =
        ((elapsed - _planetTransitionStartedAt!).inMicroseconds /
                _planetPositionTransitionDuration.inMicroseconds)
            .clamp(0.0, 1.0)
            .toDouble();
    final easedProgress = progress * progress * (3.0 - 2.0 * progress);
    _setDisplayedPlanetPositions({
      for (final entry in target.entries)
        entry.key: _interpolateSkyPosition(
          start[entry.key] ?? entry.value,
          entry.value,
          easedProgress,
        ),
    });

    if (progress >= 1.0) {
      _setDisplayedPlanetPositions(target);
      _planetTransitionStart = null;
      _planetTransitionTarget = null;
      _planetTransitionStartedAt = null;
      _planetPositionTicker.stop();
    }
  }

  SkyPosition _interpolateSkyPosition(
    SkyPosition from,
    SkyPosition to,
    double progress,
  ) {
    final fromVector = SphericalGeometry.horizontalToUnitVector(
      from.azimuth,
      from.altitude,
    ).normalized();
    final toVector = SphericalGeometry.horizontalToUnitVector(
      to.azimuth,
      to.altitude,
    ).normalized();
    final dot = fromVector.dot(toVector).clamp(-1.0, 1.0);

    Vector3 interpolated;
    if (dot > 0.9995) {
      interpolated = (fromVector * (1.0 - progress)) + (toVector * progress);
    } else if (dot < -0.9995) {
      final referenceAxis = fromVector.x.abs() < 0.8
          ? Vector3(1.0, 0.0, 0.0)
          : Vector3(0.0, 1.0, 0.0);
      final tangent = fromVector.cross(referenceAxis).normalized();
      final angle = math.pi * progress;
      interpolated =
          (fromVector * math.cos(angle)) + (tangent * math.sin(angle));
    } else {
      final angle = math.acos(dot);
      final sinAngle = math.sin(angle);
      interpolated =
          (fromVector * (math.sin((1.0 - progress) * angle) / sinAngle)) +
          (toVector * (math.sin(progress * angle) / sinAngle));
    }

    final horizontal = SphericalGeometry.unitVectorToHorizontal(
      interpolated.normalized(),
    );
    return SkyPosition(
      azimuth: horizontal.azimuth,
      altitude: horizontal.altitude,
    );
  }

  String _formatClock() {
    final localTime = widget.astronomyEngine.time.localDateTime;
    return '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}:${localTime.second.toString().padLeft(2, '0')}';
  }

  void _syncMagneticDeclination() {
    final loc = widget.astronomyEngine.location;
    widget.orientationService.setMagneticDeclination(
      MagneticDeclination.estimate(
        latitudeDeg: loc.latitude,
        longitudeDeg: loc.longitude,
        altitudeMeters: loc.altitudeMeters,
        dateTime: widget.astronomyEngine.time.utcDateTime,
      ),
    );
  }

  void _onAstronomyUpdated() {
    if (mounted) {
      _syncMagneticDeclination();
      _clockTextNotifier.value = _formatClock();
      _recomputeSkyPositions();
      _refreshHorizonsCoordinatesIfNeeded();
    }
  }

  void _refreshHorizonsCoordinatesIfNeeded() {
    // JPL does not currently allow browser cross-origin requests. The local
    // ephemeris remains active on web and whenever the network is unavailable.
    if (kIsWeb || !mounted || _horizonsRequestInProgress) return;

    final now = DateTime.now().toUtc();
    final observationTime = widget.astronomyEngine.time.utcDateTime;
    final manualTimeChanged =
        !widget.astronomyEngine.time.isRealTime &&
        _lastHorizonsObservationTime != null &&
        observationTime.difference(_lastHorizonsObservationTime!).abs() >
            const Duration(minutes: 1);
    final lastAttemptAt = _lastHorizonsAttemptAt;
    final periodicRefreshDue =
        lastAttemptAt == null ||
        now.difference(lastAttemptAt) >= const Duration(minutes: 10);
    if (manualTimeChanged &&
        !periodicRefreshDue &&
        now.difference(lastAttemptAt) < const Duration(minutes: 2)) {
      _horizonsRefreshTimer?.cancel();
      final remaining =
          const Duration(minutes: 2) - now.difference(lastAttemptAt);
      _horizonsRefreshTimer = Timer(remaining, () {
        if (mounted) _refreshHorizonsCoordinatesIfNeeded();
      });
      return;
    }
    final refreshDue = periodicRefreshDue || manualTimeChanged;
    if (!refreshDue) return;

    _lastHorizonsAttemptAt = now;
    _lastHorizonsObservationTime = observationTime;
    _horizonsRequestInProgress = true;

    _jplHorizonsService
        .fetchSolarSystemCoordinates(
          observationTime,
          allowRecentCache: widget.astronomyEngine.time.isRealTime,
        )
        .then((snapshot) {
          if (!mounted || snapshot.coordinates.isEmpty) return;
          final currentTime = widget.astronomyEngine.time.utcDateTime;
          if (currentTime.difference(observationTime).abs() >
              const Duration(minutes: 2)) {
            return;
          }
          widget.astronomyEngine.applyHorizonsCoordinates(
            snapshot.coordinates,
            observationTime: snapshot.observationTime,
          );
        })
        .catchError((Object error) {
          debugPrint('JPL Horizons update unavailable: $error');
        })
        .whenComplete(() {
          _horizonsRequestInProgress = false;
          if (mounted) _refreshHorizonsCoordinatesIfNeeded();
        });
  }

  void _recomputeStarHoppingPositionsIfNeeded({bool force = false}) {
    final hopping = widget.starRepository.starHoppingStars;
    if (hopping.isEmpty) return;
    // Skip computing 15,326 stars while in wide-field view where they are hidden.
    if (!force &&
        _fieldOfView > 38.0 &&
        _computedHoppingPositions.isNotEmpty) {
      return;
    }
    final now = widget.astronomyEngine.time.utcDateTime;
    final last = _lastHoppingComputedAt;
    if (!force &&
        last != null &&
        _computedHoppingPositions.isNotEmpty &&
        now.difference(last).abs() < const Duration(seconds: 60)) {
      return;
    }
    _computedHoppingPositions = widget.astronomyEngine.computeBatch(hopping);
    _lastHoppingComputedAt = now;
  }

  void _recomputeSkyPositions() {
    _syncDisplayedPlanetPositions();
    _computedPositions = widget.astronomyEngine.computeBatch(
      widget.starRepository.allStars,
    );
    _recomputeStarHoppingPositionsIfNeeded(
      force: _fieldOfView <= 38.0 && _computedHoppingPositions.isEmpty,
    );
    _computedConstellationPositions = widget.astronomyEngine
        .computeConstellationPositions(
          widget.constellationRepository.allConstellations,
        );
    _computedConstellationBoundaryPositions = widget.astronomyEngine
        .computeConstellationBoundaryPositions(
          widget.constellationRepository.boundaries,
        );
    _computedDeepSkyPositions = {
      for (final object in _deepSkyRepository.allObjects)
        object.id: widget.astronomyEngine.computeFixedPosition(
          object.rightAscension,
          object.declination,
          coordinateEpoch: object.coordinateEpoch,
        ),
    };
    final now = widget.astronomyEngine.time.utcDateTime;
    _activeMeteorShowers = meteorShowers
        .where((shower) => shower.isActive(now))
        .toList(growable: false);
    _computedMeteorPositions = {
      for (final shower in _activeMeteorShowers)
        shower.id: widget.astronomyEngine.computeFixedPosition(
          shower.radiantRa,
          shower.radiantDec,
        ),
    };
    _computedMilkyWayPlane = widget.astronomyEngine
        .computeGalacticPlanePositions();
    if (mounted) {
      // Trigger canvas repaint without rebuilding the entire HUD every second.
      _skyRevisionNotifier.value = _skyRevisionNotifier.value + 1;
      if (_selectedStarId != null) {
        setState(() {});
      }
    }
  }

  @override
  void didUpdateWidget(covariant SkyMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      if (widget.isActive) {
        _syncReticlePulse();
        _onAstronomyUpdated();
      } else {
        if (_reticlePulseController.isAnimating) {
          _reticlePulseController.stop();
        }
        if (_cameraPoseTicker.isActive) {
          _cameraPoseTicker.stop();
        }
      }
    }
  }

  void _syncReticlePulse() {
    if (widget.isActive && _selectedStarId != null) {
      if (!_reticlePulseController.isAnimating) {
        _reticlePulseController.repeat(reverse: true);
      }
    } else if (_reticlePulseController.isAnimating) {
      _reticlePulseController.stop();
      _reticlePulseController.value = 0.0;
    }
  }

  @override
  void dispose() {
    _realTimeClockTimer?.cancel();
    _hoppingPrewarmTimer?.cancel();
    _horizonsRefreshTimer?.cancel();
    _inertiaTicker.dispose();
    _cameraPoseTicker.dispose();
    _planetPositionTicker.dispose();
    _zoomTicker.dispose();
    _reticlePulseController.dispose();
    _displayedPoseNotifier.dispose();
    _fieldOfViewNotifier.dispose();
    _displayedPlanetPositionsNotifier.dispose();
    _skyRevisionNotifier.dispose();
    _clockTextNotifier.dispose();
    widget.orientationService.removeListener(_onOrientationUpdated);
    widget.astronomyEngine.removeListener(_onAstronomyUpdated);
    super.dispose();
  }

  // Touch Gesture Handling
  void _onScaleStart(ScaleStartDetails details, Size viewportSize) {
    _stopInertia();
    _gestureViewportSize = viewportSize;
    _lastPanFocalPoint = details.localFocalPoint;
    _previousScaleFov = _fieldOfView;
    _previousGestureScale = 1.0;
    _lastGesturePointerCount = details.pointerCount;
    _gestureHadMultiplePointers = details.pointerCount >= 2;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount != _lastGesturePointerCount) {
      // Re-anchor when a second finger is added or removed so the camera does
      // not jump between one-finger rotation and two-finger zoom.
      _lastGesturePointerCount = details.pointerCount;
      _lastPanFocalPoint = details.localFocalPoint;
      _previousScaleFov = _fieldOfView;
      _previousGestureScale = details.scale;
      _gestureHadMultiplePointers =
          _gestureHadMultiplePointers || details.pointerCount >= 2;
      return;
    }

    if (details.pointerCount >= 2) {
      _gestureHadMultiplePointers = true;
      // 2-finger pinch zoom (down to 12° for deep telescope star-hopping)
      _lastPanFocalPoint = details.localFocalPoint;
      final scaleSinceAnchor = details.scale / _previousGestureScale;
      final newFov = (_previousScaleFov / scaleSinceAnchor).clamp(10.0, 110.0);
      _fieldOfView = newFov;
      if (newFov <= 38.0) _recomputeStarHoppingPositionsIfNeeded();
      _fieldOfViewNotifier.value = newFov;
    } else if (details.pointerCount == 1 && _lastPanFocalPoint != null) {
      // Rotate the spherical camera like a trackball, keeping the patch of
      // sky under the finger attached to it throughout the drag.
      final previousPoint = _lastPanFocalPoint!;
      final currentPoint = details.localFocalPoint;
      _lastPanFocalPoint = currentPoint;

      final projection = SkyProjection(
        centerAzimuth: _displayedPose.azimuth,
        centerAltitude: _displayedPose.altitude,
        rollAngle: _displayedPose.roll,
        fieldOfView: _fieldOfView,
        viewportSize: _gestureViewportSize,
      );
      final pose = projection.panByScreenDrag(previousPoint, currentPoint);
      if (pose != null) {
        widget.orientationService.setManualViewPose(
          azimuth: pose.azimuth,
          altitude: pose.altitude,
          roll: pose.roll,
        );
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_gestureHadMultiplePointers) return;

    final velocity = details.velocity.pixelsPerSecond;
    final speed = velocity.distance;
    if (speed < 100.0) return;

    final cappedSpeed = math.min(speed, 1400.0);
    _inertiaVelocity = velocity * (cappedSpeed / speed);
    _lastInertiaTick = null;
    _inertiaTicker.start();
  }

  void _stepInertia(Duration elapsed) {
    final previousTick = _lastInertiaTick;
    _lastInertiaTick = elapsed;
    if (previousTick == null || _gestureViewportSize.isEmpty) return;

    final deltaSeconds = ((elapsed - previousTick).inMicroseconds / 1000000.0)
        .clamp(0.0, 0.05)
        .toDouble();
    if (deltaSeconds <= 0.0) return;

    final center = Offset(
      _gestureViewportSize.width / 2.0,
      _gestureViewportSize.height / 2.0,
    );
    var displacement = _inertiaVelocity * deltaSeconds;
    if (displacement.distance > 40.0) {
      displacement = displacement * (40.0 / displacement.distance);
    }
    final projection = SkyProjection(
      centerAzimuth: _displayedPose.azimuth,
      centerAltitude: _displayedPose.altitude,
      rollAngle: _displayedPose.roll,
      fieldOfView: _fieldOfView,
      viewportSize: _gestureViewportSize,
    );
    final pose = projection.panByScreenDrag(center, center + displacement);
    if (pose != null) {
      widget.orientationService.setManualViewPose(
        azimuth: pose.azimuth,
        altitude: pose.altitude,
        roll: pose.roll,
      );
    }

    _inertiaVelocity = _inertiaVelocity * math.exp(-deltaSeconds / 0.38);
    if (_inertiaVelocity.distance < 16.0) _stopInertia();
  }

  void _stopInertia() {
    if (_inertiaTicker.isActive) _inertiaTicker.stop();
    _inertiaVelocity = Offset.zero;
    _lastInertiaTick = null;
  }

  void _onTapUp(TapUpDetails details) {
    final tapPos = details.localPosition;
    const hitRadius = 28.0;

    String? hitId;
    double closestDistSq = hitRadius * hitRadius;

    // First check exact star or planet hits
    for (final entry in _renderedStarOffsets.entries) {
      final isCon =
          widget.constellationRepository.getConstellationById(entry.key) !=
          null;
      if (isCon) continue;

      final starPos = entry.value;
      final dx = starPos.dx - tapPos.dx;
      final dy = starPos.dy - tapPos.dy;
      final distSq = dx * dx + dy * dy;

      if (distSq <= closestDistSq) {
        closestDistSq = distSq;
        hitId = entry.key;
      }
    }

    // If no star or planet was tapped, check constellation artwork centers
    if (hitId == null) {
      const conHitRadius = 75.0;
      double closestConDistSq = conHitRadius * conHitRadius;
      for (final entry in _renderedStarOffsets.entries) {
        final isCon =
            widget.constellationRepository.getConstellationById(entry.key) !=
            null;
        if (!isCon) continue;

        final pos = entry.value;
        final dx = pos.dx - tapPos.dx;
        final dy = pos.dy - tapPos.dy;
        final distSq = dx * dx + dy * dy;

        if (distSq <= closestConDistSq) {
          closestConDistSq = distSq;
          hitId = entry.key;
        }
      }
    }

    setState(() {
      _selectedStarId = hitId;
    });
    _syncReticlePulse();
  }

  void _centerOnStar(Star star) {
    final pos =
        _computedPositions[star.id] ??
        _computedHoppingPositions[star.id] ??
        widget.astronomyEngine.computeStarPosition(star);
    if (!_computedPositions.containsKey(star.id) &&
        !_computedHoppingPositions.containsKey(star.id)) {
      _computedHoppingPositions[star.id] = pos;
    }
    setState(() {
      _selectedStarId = star.id;
    });
    _syncReticlePulse();
    widget.orientationService.lookAt(
      azimuth: pos.azimuth,
      altitude: pos.altitude,
    );
    if (star.apparentMagnitude > 5.0 && _fieldOfView > 24.0) {
      _animateZoomTo(22.0);
    } else if (_fieldOfView > 75.0) {
      _animateZoomTo(68.0);
    }
  }

  void centerOnStar(Star star) => _centerOnStar(star);

  void _centerOnDeepSkyObject(DeepSkyObject object) {
    final pos =
        _computedDeepSkyPositions[object.id] ??
        widget.astronomyEngine.equatorialToHorizontal(
          object.rightAscension,
          object.declination,
        );
    setState(() => _selectedStarId = object.id);
    _syncReticlePulse();
    widget.orientationService.lookAt(
      azimuth: pos.azimuth,
      altitude: pos.altitude,
    );
    final desiredFov = object.visibilityClass == 'featured' ? 58.0 : 38.0;
    if (_fieldOfView > desiredFov) {
      _animateZoomTo(desiredFov);
    }
  }

  void centerOnDeepSkyObject(DeepSkyObject object) =>
      _centerOnDeepSkyObject(object);

  void centerOnPlanet(Planet planet) => _centerOnPlanet(planet);

  void centerOnConstellation(Constellation constellation) =>
      _centerOnConstellation(constellation);

  void centerOnConstellationById(String id) {
    final con = widget.constellationRepository.getConstellationById(id);
    if (con != null) {
      _centerOnConstellation(con);
    }
  }

  void pointAtEquatorial({
    required double raDeg,
    required double decDeg,
    required String label,
  }) {
    final pos = widget.astronomyEngine.equatorialToHorizontal(raDeg, decDeg);
    setState(() {
      _selectedStarId = null;
    });
    _syncReticlePulse();
    widget.orientationService.lookAt(
      azimuth: pos.azimuth,
      altitude: pos.altitude,
    );
    if (_fieldOfView > 80.0) _animateZoomTo(68.0);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pos.isVisible
              ? 'Pointing at $label (Alt ${pos.altitude.toStringAsFixed(1)}°)'
              : 'Pointing at $label (Below horizon, Alt ${pos.altitude.toStringAsFixed(1)}°)',
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: pos.isVisible
            ? AstroTrackColors.accentStrong
            : AstroTrackColors.surfaceRaised,
      ),
    );
  }

  void _centerOnPlanet(Planet planet) {
    final pos =
        widget.astronomyEngine.solarSystemPositions[planet.id] ??
        widget.astronomyEngine.equatorialToHorizontal(
          planet.rightAscension,
          planet.declination,
        );
    setState(() {
      _selectedStarId = planet.id;
    });
    _syncReticlePulse();
    widget.orientationService.lookAt(
      azimuth: pos.azimuth,
      altitude: pos.altitude,
    );
    if (planet.isGalileanMoon && _fieldOfView > 24.0) {
      _animateZoomTo(22.0);
    } else if ((planet.type == PlanetType.asteroid ||
            planet.type == PlanetType.dwarfPlanet ||
            planet.type == PlanetType.comet) &&
        _fieldOfView > 36.0) {
      _animateZoomTo(34.0);
    } else if (_fieldOfView > 80.0) {
      _animateZoomTo(68.0);
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pos.isVisible
              ? 'Pointing at ${planet.symbol} ${planet.name} (Alt ${pos.altitude.toStringAsFixed(1)}°)'
              : 'Pointing at ${planet.symbol} ${planet.name} (Below horizon, Alt ${pos.altitude.toStringAsFixed(1)}°)',
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: pos.isVisible
            ? AstroTrackColors.accentStrong
            : AstroTrackColors.surfaceRaised,
      ),
    );
  }

  void _centerOnConstellation(Constellation constellation) {
    setState(() {
      _selectedStarId = constellation.id;
    });
    _syncReticlePulse();
    final pos = widget.astronomyEngine.equatorialToHorizontal(
      constellation.centerRa,
      constellation.centerDec,
    );
    widget.orientationService.lookAt(
      azimuth: pos.azimuth,
      altitude: pos.altitude,
    );
    if (_fieldOfView > 72.0) {
      _animateZoomTo(65.0);
    }
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pos.isVisible
              ? 'Pointing at ${constellation.name} (${constellation.englishName})'
              : 'Pointing at ${constellation.name} (Currently below horizon, Alt ${pos.altitude.toStringAsFixed(1)}°)',
        ),
        duration: const Duration(seconds: 2),
        backgroundColor: pos.isVisible
            ? AstroTrackColors.accentStrong
            : AstroTrackColors.surfaceRaised,
      ),
    );
  }

  void _animateZoomTo(double targetFov) {
    _targetFieldOfView = targetFov.clamp(10.0, 110.0);
    if (_targetFieldOfView! <= 38.0) {
      _recomputeStarHoppingPositionsIfNeeded();
    }
    if (!_zoomTicker.isActive) {
      _lastZoomTick = null;
      _zoomTicker.start();
    }
  }

  void _stepZoom(Duration elapsed) {
    if (!mounted) return;
    final prev = _lastZoomTick;
    _lastZoomTick = elapsed;
    if (prev == null) return;
    final target = _targetFieldOfView;
    if (target == null) {
      _zoomTicker.stop();
      return;
    }
    final dt = ((elapsed - prev).inMicroseconds / 1000000.0)
        .clamp(0.0, 0.05)
        .toDouble();
    final alpha = 1.0 - math.exp(-dt / 0.085);
    final next = _fieldOfView + (target - _fieldOfView) * alpha;
    if ((next - target).abs() < 0.08) {
      _fieldOfView = target;
      _fieldOfViewNotifier.value = target;
      _targetFieldOfView = null;
      _lastZoomTick = null;
      _zoomTicker.stop();
    } else {
      _fieldOfView = next;
      _fieldOfViewNotifier.value = next;
    }
  }

  void _zoomIn() => _animateZoomTo((_targetFieldOfView ?? _fieldOfView) - 12.0);

  void _zoomOut() =>
      _animateZoomTo((_targetFieldOfView ?? _fieldOfView) + 12.0);

  Future<void> _openSearch() async {
    final SearchResult? selected = await Navigator.of(context)
        .push<SearchResult>(
          MaterialPageRoute(
            builder: (_) => SearchScreen(
              repository: widget.starRepository,
              constellationRepository: widget.constellationRepository,
              astronomyEngine: widget.astronomyEngine,
              style: _style,
              deepSkyRepository: _deepSkyRepository,
            ),
          ),
        );

    if (selected != null && mounted) {
      if (selected.star != null) {
        setState(() {
          _selectedStarId = selected.star!.id;
        });
        _centerOnStar(selected.star!);
      } else if (selected.planet != null) {
        setState(() {
          _selectedStarId = selected.planet!.id;
        });
        _centerOnPlanet(selected.planet!);
      } else if (selected.constellation != null) {
        _centerOnConstellation(selected.constellation!);
      } else if (selected.deepSkyObject != null) {
        _centerOnDeepSkyObject(selected.deepSkyObject!);
      }
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          astronomyEngine: widget.astronomyEngine,
          orientationService: widget.orientationService,
          style: _style,
          preferencesService: widget.preferencesService,
          onStyleChanged: (newStyle) {
            setState(() {
              _style = newStyle;
            });
          },
        ),
      ),
    );
  }

  void _showHeadingCalibrationSheet() {
    final isNight = _style.nightMode;
    final cardBg = isNight
        ? const Color(0xF0200505)
        : AstroTrackColors.surface.withValues(alpha: 0.97);
    final borderColor = isNight
        ? const Color(0x66FF3333)
        : AstroTrackColors.line;
    final textPrimary = _style.textColor;
    final textSecondary = _style.secondaryTextColor;
    final accent = isNight ? Colors.redAccent : AstroTrackColors.accent;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final offset =
                widget.orientationService.calibration.manualHeadingOffset;
            return Container(
              margin: const EdgeInsets.all(12.0),
              padding: const EdgeInsets.symmetric(
                horizontal: 18.0,
                vertical: 16.0,
              ),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20.0),
                border: Border.all(color: borderColor, width: 0.8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 20.0,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.explore, size: 20, color: accent),
                          const SizedBox(width: 8),
                          Text(
                            'Compass Calibration',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 16.0,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        color: textSecondary,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Heading Offset: ${offset >= 0 ? "+" : ""}${offset.toStringAsFixed(1)}°',
                    style: TextStyle(
                      color: accent,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Auto magnetic declination (WMM2025): ${widget.orientationService.calibration.magneticDeclination >= 0 ? "+" : ""}${widget.orientationService.calibration.magneticDeclination.toStringAsFixed(1)}°',
                    style: TextStyle(
                      color: textSecondary.withValues(alpha: 0.8),
                      fontSize: 11.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'If objects appear shifted to the left (anticlockwise), tap -1° or -5° to shift the map right into exact alignment.',
                    style: TextStyle(color: textSecondary, fontSize: 11.5),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _calibrationNudgeButton(
                        '-5°',
                        -5.0,
                        accent,
                        textPrimary,
                        setSheetState,
                      ),
                      _calibrationNudgeButton(
                        '-1°',
                        -1.0,
                        accent,
                        textPrimary,
                        setSheetState,
                      ),
                      _calibrationResetButton(
                        '0° Reset',
                        accent,
                        textPrimary,
                        setSheetState,
                      ),
                      _calibrationNudgeButton(
                        '+1°',
                        1.0,
                        accent,
                        textPrimary,
                        setSheetState,
                      ),
                      _calibrationNudgeButton(
                        '+5°',
                        5.0,
                        accent,
                        textPrimary,
                        setSheetState,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    value: offset,
                    min: -180.0,
                    max: 180.0,
                    divisions: 720,
                    activeColor: accent,
                    onChanged: (v) {
                      setSheetState(() {
                        widget.orientationService.setManualCalibrationOffset(v);
                      });
                      widget.preferencesService?.saveHeadingOffset(v);
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.sync, size: 14, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Rotate phone in figure-8 to clear internal magnetometer bias.',
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 11.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _calibrationNudgeButton(
    String label,
    double delta,
    Color accent,
    Color textPrimary,
    StateSetter setSheetState,
  ) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: accent,
        side: BorderSide(color: accent.withValues(alpha: 0.4)),
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        minimumSize: const Size(44, 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
      ),
      onPressed: () {
        setSheetState(() {
          widget.orientationService.nudgeHeadingOffset(delta);
        });
        widget.preferencesService?.saveHeadingOffset(
          widget.orientationService.calibration.manualHeadingOffset,
        );
      },
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.0,
          fontWeight: FontWeight.bold,
          color: textPrimary,
        ),
      ),
    );
  }

  Widget _calibrationResetButton(
    String label,
    Color accent,
    Color textPrimary,
    StateSetter setSheetState,
  ) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: AstroTrackColors.textPrimary,
        side: const BorderSide(color: AstroTrackColors.line),
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
        minimumSize: const Size(60, 32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
      ),
      onPressed: () {
        setSheetState(() {
          widget.orientationService.setManualCalibrationOffset(0.0);
        });
        widget.preferencesService?.saveHeadingOffset(0.0);
      },
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
    );
  }

  Future<void> _openTimeSelection() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TimeSelectionScreen(
          initialTime: widget.astronomyEngine.time,
          style: _style,
          onTimeChanged: (newTime) {
            widget.astronomyEngine.updateTime(newTime);
          },
        ),
      ),
    );
  }

  void _openDeepSkyDetails(DeepSkyObject object) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StarDetailsScreen(
          deepSkyObject: object,
          astronomyEngine: widget.astronomyEngine,
          style: _style,
        ),
      ),
    );
  }

  void _openConstellationDetails(Constellation constellation) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StarDetailsScreen(
          constellation: constellation,
          astronomyEngine: widget.astronomyEngine,
          style: _style,
        ),
      ),
    );
  }

  String? _computeCardVisibilitySummary({
    Star? star,
    DeepSkyObject? deepSkyObject,
    Constellation? constellation,
  }) {
    final targetId = star?.id ?? deepSkyObject?.id ?? constellation?.id;
    if (targetId == null) return null;
    final engine = widget.astronomyEngine;
    final minuteBucket = engine.time.utcDateTime.millisecondsSinceEpoch ~/ 60000;
    final key =
        '$targetId|${engine.location.latitude.toStringAsFixed(2)}|${engine.location.longitude.toStringAsFixed(2)}|$minuteBucket';
    if (key == _cachedCardVisKey) return _cachedCardVisLine;

    String? line;
    if (star != null) {
      final schedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: star.id,
        name: star.displayName,
        rightAscensionDeg: star.rightAscension,
        declinationDeg: star.declination,
        apparentMagnitude: star.apparentMagnitude,
        engine: engine,
        sampleMinutes: 20,
      );
      line = CelestialDetailsHelper.compactWindowLine(
        schedule,
        darkSkyOnly: true,
      );
    } else if (deepSkyObject != null) {
      final schedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: deepSkyObject.id,
        name: deepSkyObject.name,
        rightAscensionDeg: deepSkyObject.rightAscension,
        declinationDeg: deepSkyObject.declination,
        apparentMagnitude: deepSkyObject.apparentMagnitude ?? 8.0,
        engine: engine,
        sampleMinutes: 20,
      );
      line = CelestialDetailsHelper.compactWindowLine(
        schedule,
        darkSkyOnly: true,
      );
    } else if (constellation != null) {
      final schedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: constellation.id,
        name: constellation.name,
        rightAscensionDeg: constellation.centerRa,
        declinationDeg: constellation.centerDec,
        apparentMagnitude: 2.0,
        engine: engine,
        sampleMinutes: 20,
      );
      line = CelestialDetailsHelper.compactWindowLine(
        schedule,
        darkSkyOnly: true,
      );
    }
    _cachedCardVisKey = key;
    _cachedCardVisLine = line;
    return line;
  }

  void _openStarDetails(Star star) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StarDetailsScreen(
          star: star,
          astronomyEngine: widget.astronomyEngine,
          style: _style,
        ),
      ),
    );
  }

  void _openPlanetDetails(Planet planet) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StarDetailsScreen(
          planet: planet,
          astronomyEngine: widget.astronomyEngine,
          style: _style,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncReticlePulse();
    final isNight = _style.nightMode;
    final textPrimary = _style.textColor;
    final accent = isNight ? Colors.redAccent : AstroTrackColors.accent;
    final cosmicBackgroundImage = PlanetDataService.cosmicBackgroundImage;
    final hasStaticBackground =
        !isNight && _mapAssetsReady && cosmicBackgroundImage != null;

    final selectedStar = _selectedStarId != null
        ? widget.starRepository.getStarById(_selectedStarId!)
        : null;
    final selectedPlanet = (_selectedStarId != null && selectedStar == null)
        ? widget.astronomyEngine.getPlanetById(_selectedStarId!)
        : null;
    final selectedConstellation =
        (_selectedStarId != null &&
            selectedStar == null &&
            selectedPlanet == null)
        ? widget.constellationRepository.getConstellationById(_selectedStarId!)
        : null;
    final selectedDeepSkyObject =
        (_selectedStarId != null &&
            selectedStar == null &&
            selectedPlanet == null &&
            selectedConstellation == null)
        ? _deepSkyRepository.getById(_selectedStarId!)
        : null;
    final selectedPosition = selectedStar != null
        ? (_computedPositions[selectedStar.id] ??
              _computedHoppingPositions[selectedStar.id])
        : (selectedPlanet != null
              ? widget.astronomyEngine.solarSystemPositions[selectedPlanet.id]
              : (selectedConstellation != null
                    ? _computedConstellationPositions[selectedConstellation.id]
                    : (selectedDeepSkyObject != null
                          ? _computedDeepSkyPositions[selectedDeepSkyObject.id]
                          : null)));

    return Scaffold(
      backgroundColor: AstroTrackColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final viewportSize = Size(
            constraints.maxWidth,
            constraints.maxHeight,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              if (hasStaticBackground)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RawImage(
                          image: cosmicBackgroundImage,
                          fit: BoxFit.cover,
                          color: const Color(0xCFFFFFFF),
                          colorBlendMode: BlendMode.modulate,
                          filterQuality: FilterQuality.medium,
                        ),
                        const ColoredBox(color: Color(0x4408070E)),
                      ],
                    ),
                  ),
                ),

              // 1. Interactive Star Canvas with Touch Pan & Pinch Zoom
              GestureDetector(
                onScaleStart: (details) => _onScaleStart(details, viewportSize),
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                onTapUp: _onTapUp,
                child: AnimatedBuilder(
                  animation: _mapRenderListenable,
                  builder: (context, _) {
                    final pose = _displayedPoseNotifier.value;
                    final projection = SkyProjection(
                      centerAzimuth: pose.azimuth,
                      centerAltitude: pose.altitude,
                      rollAngle: pose.roll,
                      fieldOfView: _fieldOfView,
                      viewportSize: viewportSize,
                    );
                    return RepaintBoundary(
                      child: CustomPaint(
                        size: viewportSize,
                        painter: StarMapPainter(
                          stars: widget.starRepository.allStars,
                          starPositions: _computedPositions,
                          starHoppingStars:
                              widget.starRepository.starHoppingStars,
                          starHoppingPositions: _computedHoppingPositions,
                          planets: widget.astronomyEngine.solarSystemObjects,
                          planetPositions:
                              _displayedPlanetPositionsNotifier.value,
                          planetImages: _mapAssetsReady
                              ? PlanetDataService.uiImages
                              : null,
                          planetImagesById: _mapAssetsReady
                              ? PlanetDataService.uiImagesById
                              : null,
                          starSprites: _mapAssetsReady
                              ? StarSpriteService.uiImages
                              : null,
                          paintBackground: !hasStaticBackground,
                          constellations:
                              widget.constellationRepository.allConstellations,
                          constellationPositions:
                              _computedConstellationPositions,
                          constellationBoundaryPositions:
                              _computedConstellationBoundaryPositions,
                          constellationImages: _mapAssetsReady
                              ? ConstellationAssetService.uiImages
                              : null,
                          deepSkyObjects: _deepSkyRepository.allObjects,
                          deepSkyPositions: _computedDeepSkyPositions,
                          asterisms: famousAsterisms,
                          activeMeteorShowers: _activeMeteorShowers,
                          meteorShowerPositions: _computedMeteorPositions,
                          milkyWayPlanePositions: _computedMilkyWayPlane,
                          projection: projection,
                          style: _style,
                          selectedStarId: _selectedStarId,
                          selectedTargetPosition: selectedPosition,
                          selectedTargetLabel:
                              selectedPlanet?.name ??
                              selectedStar?.displayName ??
                              selectedDeepSkyObject?.name ??
                              selectedConstellation?.name,
                          reticlePulse: _reticlePulseController.value,
                          onRenderedPositions: (positions) {
                            _renderedStarOffsets = positions;
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),

              // 2. Top Header Bar (App Title, Location, Time, Search, Settings)
              Positioned(
                top: MediaQuery.of(context).padding.top + 8.0,
                left: 12.0,
                right: 12.0,
                child: Row(
                  children: [
                    // Location Chip
                    Expanded(
                      child: LocationIndicator(
                        location: widget.astronomyEngine.location,
                        style: _style,
                        onTap: _showLocationSelectionSheet,
                      ),
                    ),

                    const SizedBox(width: 8),

                    // Time Chip (isolated listener avoids rebuilding the full screen every second)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openTimeSelection,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10.0,
                          vertical: 8.0,
                        ),
                        decoration: BoxDecoration(
                          color: isNight
                              ? const Color(0xDC160404)
                              : const Color(0xDC101318),
                          borderRadius: BorderRadius.circular(10.0),
                          border: Border.all(
                            color: isNight
                                ? const Color(0x38FF3B30)
                                : AstroTrackColors.hairline,
                            width: 0.75,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              widget.astronomyEngine.time.isRealTime
                                  ? Icons.schedule
                                  : Icons.history,
                              size: 13.0,
                              color: accent,
                            ),
                            const SizedBox(width: 5.0),
                            ValueListenableBuilder<String>(
                              valueListenable: _clockTextNotifier,
                              builder: (context, value, _) => Text(
                                value,
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    // Search Button
                    _topIconButton(
                      icon: Icons.search,
                      tooltip: 'Search celestial objects',
                      isNight: isNight,
                      accent: accent,
                      onPressed: _openSearch,
                    ),

                    const SizedBox(width: 6),

                    // Settings Button
                    _topIconButton(
                      icon: Icons.settings,
                      tooltip: 'Settings',
                      isNight: isNight,
                      accent: accent,
                      onPressed: _openSettings,
                    ),
                  ],
                ),
              ),

              // 3. Sub-header: Orientation, Altitude & FOV Readout
              Positioned(
                top: MediaQuery.of(context).padding.top + 56.0,
                left: 12.0,
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _displayedPoseNotifier,
                    _fieldOfViewNotifier,
                  ]),
                  builder: (context, _) => OrientationIndicator(
                    azimuth: _displayedPoseNotifier.value.azimuth,
                    altitude: _displayedPoseNotifier.value.altitude,
                    fieldOfView: _fieldOfViewNotifier.value,
                    isTracking: widget.orientationService.isTrackingActive,
                    accuracy: widget.orientationService.calibration.accuracy,
                    style: _style,
                    onTap: _showHeadingCalibrationSheet,
                  ),
                ),
              ),

              // 4. Compact grouped map tool rails
              Positioned(
                left: 12.0,
                top: MediaQuery.of(context).padding.top + 96.0,
                bottom: MediaQuery.of(context).padding.bottom + 84.0,
                child: SizedBox(
                  width: 44,
                  child: SingleChildScrollView(
                    child: AnimatedBuilder(
                      animation: widget.orientationService,
                      builder: (context, _) => SkyMapControls(
                        style: _style,
                        isTrackingActive:
                            widget.orientationService.isTrackingActive,
                        hasSensors: widget.orientationService.hasSensors,
                        onToggleTracking: () {
                          widget.orientationService.toggleTracking();
                          final isNowTracking =
                              widget.orientationService.isTrackingActive;
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isNowTracking
                                    ? 'Device Orientation Tracking Active (AR Mode)'
                                    : 'Manual Touch Pan Mode Active',
                              ),
                              duration: const Duration(seconds: 1),
                              backgroundColor: isNowTracking
                                  ? AstroTrackColors.accentStrong
                                  : AstroTrackColors.surfaceRaised,
                            ),
                          );
                        },
                        onZoomIn: _zoomIn,
                        onZoomOut: _zoomOut,
                        onToggleConstellations: () {
                          setState(() {
                            _style = _style.copyWith(
                              showConstellationLines:
                                  !_style.showConstellationLines,
                            );
                          });
                          widget.preferencesService?.saveRenderingStyle(_style);
                        },
                        onToggleConstellationArt: () {
                          setState(() {
                            _style = _style.copyWith(
                              showConstellationArt:
                                  !_style.showConstellationArt,
                            );
                          });
                          widget.preferencesService?.saveRenderingStyle(_style);
                        },
                        onToggleDeclutter: () {
                          setState(() {
                            _style = _style.copyWith(
                              hideLeastFamousStars:
                                  !_style.hideLeastFamousStars,
                            );
                          });
                          widget.preferencesService?.saveRenderingStyle(_style);
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                _style.hideLeastFamousStars
                                    ? 'Declutter mode: Showing famous stars only'
                                    : 'Detailed mode: Showing all stars',
                              ),
                              duration: const Duration(seconds: 1),
                              backgroundColor: AstroTrackColors.accentStrong,
                            ),
                          );
                        },
                        onToggleGrid: () {
                          setState(() {
                            _style = _style.copyWith(
                              showCelestialGrid: !_style.showCelestialGrid,
                            );
                          });
                          widget.preferencesService?.saveRenderingStyle(_style);
                        },
                        onToggleNightMode: () {
                          setState(() {
                            _style = _style.copyWith(
                              nightMode: !_style.nightMode,
                            );
                          });
                          widget.preferencesService?.saveRenderingStyle(_style);
                        },
                        onResetView: () {
                          widget.orientationService.lookAt(
                            azimuth: _displayedPose.azimuth,
                            altitude: 85.0, // Look up at zenith
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),

              // 5. Selected Star, Planet, or Constellation Information Card
              Positioned(
                left: 0,
                right: 0,
                bottom: MediaQuery.of(context).padding.bottom + 70.0,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.12),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: (selectedStar != null ||
                          selectedPlanet != null ||
                          selectedConstellation != null ||
                          selectedDeepSkyObject != null)
                      ? StarInformationCard(
                          key: ValueKey(_selectedStarId),
                          star: selectedStar,
                          planet: selectedPlanet,
                          constellation: selectedConstellation,
                          deepSkyObject: selectedDeepSkyObject,
                          position: selectedPosition,
                          visibilitySummary: _computeCardVisibilitySummary(
                            star: selectedStar,
                            deepSkyObject: selectedDeepSkyObject,
                            constellation: selectedConstellation,
                          ),
                          style: _style,
                          onCenterView: () {
                            if (selectedStar != null) {
                              _centerOnStar(selectedStar);
                            } else if (selectedPlanet != null) {
                              _centerOnPlanet(selectedPlanet);
                            } else if (selectedConstellation != null) {
                              _centerOnConstellation(selectedConstellation);
                            } else if (selectedDeepSkyObject != null) {
                              _centerOnDeepSkyObject(selectedDeepSkyObject);
                            }
                          },
                          onFullDetails: () {
                            if (selectedStar != null) {
                              _openStarDetails(selectedStar);
                            } else if (selectedPlanet != null) {
                              _openPlanetDetails(selectedPlanet);
                            } else if (selectedConstellation != null) {
                              _openConstellationDetails(selectedConstellation);
                            } else if (selectedDeepSkyObject != null) {
                              _openDeepSkyDetails(selectedDeepSkyObject);
                            }
                          },
                          onClose: () {
                            setState(() {
                              _selectedStarId = null;
                            });
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _topIconButton({
    required IconData icon,
    required String tooltip,
    required bool isNight,
    required Color accent,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isNight ? const Color(0xDC160404) : const Color(0xDC101318),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10.0),
          side: BorderSide(
            color: isNight
                ? const Color(0x38FF3B30)
                : AstroTrackColors.hairline,
            width: 0.75,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10.0),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(8.5),
            child: Icon(icon, size: 17.5, color: accent),
          ),
        ),
      ),
    );
  }
}
