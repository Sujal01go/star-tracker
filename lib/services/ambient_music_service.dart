import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import 'preferences_service.dart';

/// Plays AstroTrack's original, softly mixed ambient loop while the app is open.
class AmbientMusicService with WidgetsBindingObserver {
  static const assetPath = 'audio/quiet_orbit.wav';
  static const volume = 0.035;

  final PreferencesService? _preferencesService;
  final AudioPlayer _player = AudioPlayer();
  Future<void> _playbackQueue = Future<void>.value();
  bool _enabled = true;
  bool _isForeground = true;
  bool _disposed = false;

  AmbientMusicService(this._preferencesService);

  bool get isEnabled => _enabled;

  Future<void> initialize() async {
    _enabled = _preferencesService?.loadAmbientMusicEnabled() ?? true;
    WidgetsBinding.instance.addObserver(this);
    await _enqueue(() async {
      try {
        await _player.setReleaseMode(ReleaseMode.loop);
        await _player.setVolume(volume);
      } catch (error) {
        debugPrint('Could not prepare ambient music: $error');
      }
      await _syncPlayback();
    });
  }

  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    try {
      await _preferencesService?.saveAmbientMusicEnabled(enabled);
    } catch (error) {
      debugPrint('Could not save ambient music setting: $error');
    }
    await _enqueue(_syncPlayback);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    unawaited(_enqueue(_syncPlayback));
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    final next = _playbackQueue.then((_) => operation());
    _playbackQueue = next.catchError((Object error, StackTrace stackTrace) {
      debugPrint('Ambient music playback failed: $error');
    });
    return _playbackQueue;
  }

  Future<void> _syncPlayback() async {
    if (_disposed) return;

    final state = _player.state;
    if (!_enabled) {
      if (state == PlayerState.playing || state == PlayerState.paused) {
        await _player.stop();
      }
      return;
    }

    if (!_isForeground) {
      if (state == PlayerState.playing) await _player.pause();
      return;
    }

    await _player.setVolume(volume);
    if (_player.state == PlayerState.paused) {
      await _player.resume();
    } else if (_player.state != PlayerState.playing) {
      await _player.play(AssetSource(assetPath), volume: volume);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    await _playbackQueue;
    await _player.dispose();
  }
}

class AmbientMusicScope extends InheritedWidget {
  final AmbientMusicService service;

  const AmbientMusicScope({
    super.key,
    required this.service,
    required super.child,
  });

  static AmbientMusicService of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AmbientMusicScope>();
    assert(scope != null, 'AmbientMusicScope is missing above this context.');
    return scope!.service;
  }

  @override
  bool updateShouldNotify(AmbientMusicScope oldWidget) =>
      service != oldWidget.service;
}
