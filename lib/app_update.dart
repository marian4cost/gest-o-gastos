import 'dart:async';
import 'package:flutter/services.dart';

/// An immutable update published in this app's GitHub Releases repository.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.tag,
    required this.releaseNotes,
    required this.size,
  });

  final String version;
  final String tag;
  final String releaseNotes;
  final int size;

  factory AppUpdate.fromMap(Map<Object?, Object?> value) => AppUpdate(
    version: value['version']! as String,
    tag: value['tag']! as String,
    releaseNotes: value['releaseNotes'] as String? ?? '',
    size: value['size'] as int? ?? 0,
  );
}

/// Looks for signed Android APK updates in the stable GitHub Releases feed.
///
/// The native side validates the repository, release metadata, APK digest,
/// package id, version code, and signing certificate before showing Android's
/// own package installer.
class AppUpdates {
  AppUpdates._();

  static const _channel = MethodChannel('gastos/updates');
  static const _progressChannel = EventChannel('gastos/updates/progress');

  static Future<AppUpdate?> check() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>('check');
    if (result == null) return null;
    return AppUpdate.fromMap(result);
  }

  /// Downloads and verifies [update], then opens the Android install flow.
  ///
  /// Android may ask once to allow this app to request APK installations.
  /// The system package installer separately asks the user to confirm the
  /// update. Neither confirmation is skipped or automated.
  static Future<void> install(
    AppUpdate update, {
    void Function(double progress)? onProgress,
  }) async {
    StreamSubscription<Object?>? subscription;
    if (onProgress != null) {
      subscription = _progressChannel.receiveBroadcastStream().listen((event) {
        if (event is num) onProgress(event.toDouble().clamp(0, 1).toDouble());
      });
    }
    try {
      await _channel.invokeMethod<void>('install', {'tag': update.tag});
    } finally {
      await subscription?.cancel();
    }
  }
}
