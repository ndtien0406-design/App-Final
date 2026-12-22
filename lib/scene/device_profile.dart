// What the phone is: cores, RAM, screen, Android version, refresh rate.
// [DeviceProfile.recommend] maps it to a [SceneQuality] (pure function, unit
// tested with made-up devices). Details come from the Android side through the
// `xc/device` channel; without it (tests, desktop) the Dart-side facts are used.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'quality.dart';

class DeviceProfile {
  const DeviceProfile({
    this.cores = 8,
    this.ramMb = 6144,
    this.longEdgePx = 2400,
    this.shortEdgePx = 1080,
    this.sdk = 33,
    this.refreshHz = 60,
    this.maxRefreshHz = 60,
    this.lowRamFlag = false,
    this.soc = '',
    this.model = '',
  });

  final int cores;
  final int ramMb;
  final double longEdgePx;
  final double shortEdgePx;

  /// Android API level (0 = unknown).
  final int sdk;
  final double refreshHz;
  final double maxRefreshHz;

  /// `ActivityManager.isLowRamDevice()`.
  final bool lowRamFlag;
  final String soc;
  final String model;

  /// Dart-side facts only (screen size, core count); RAM and SDK unknown.
  factory DeviceProfile.fromView() {
    var long = 2400.0, short = 1080.0, hz = 60.0;
    final views = ui.PlatformDispatcher.instance.views;
    if (views.isNotEmpty) {
      final v = views.first;
      long = v.physicalSize.longestSide;
      short = v.physicalSize.shortestSide;
      hz = v.display.refreshRate;
    }
    return DeviceProfile(
      cores: Platform.numberOfProcessors,
      longEdgePx: long,
      shortEdgePx: short,
      refreshHz: hz,
      maxRefreshHz: hz,
    );
  }

  /// Reads everything available. Never throws.
  static Future<DeviceProfile> detect() async {
    final base = DeviceProfile.fromView();
    try {
      final info = await _channel
          .invokeMapMethod<String, Object?>('info')
          .timeout(const Duration(milliseconds: 150));
      if (info == null) return base;
      num n(String k, num d) => (info[k] as num?) ?? d;
      return DeviceProfile(
        cores: n('cores', base.cores).toInt(),
        ramMb: n('totalMemMb', base.ramMb).toInt(),
        longEdgePx: base.longEdgePx,
        shortEdgePx: base.shortEdgePx,
        sdk: n('sdk', 0).toInt(),
        refreshHz: n('refreshHz', base.refreshHz).toDouble(),
        maxRefreshHz: n('maxRefreshHz', base.maxRefreshHz).toDouble(),
        lowRamFlag: (info['lowRam'] as bool?) ?? false,
        soc: (info['soc'] as String?) ?? '',
        model: (info['model'] as String?) ?? '',
      );
    } on Object {
      return base;
    }
  }

  static const _channel = MethodChannel('xc/device');

  /// Battery saver and thermal state, polled by the governor. Null when the
  /// platform side is absent.
  static Future<DeviceStatus?> status() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      if (m == null) return null;
      return DeviceStatus(
        powerSave: (m['powerSave'] as bool?) ?? false,
        thermal: ((m['thermal'] as num?) ?? 0).toInt(),
      );
    } on Object {
      return null;
    }
  }

  /// Points: RAM 0-4, cores 0-2, Android version -2..+1. The renderer runs on
  /// the CPU, so memory and cores matter far more than screen size.
  int get score {
    final ram = ramMb < 2800
        ? 0
        : ramMb < 3800
        ? 1
        : ramMb < 5800
        ? 2
        : ramMb < 7800
        ? 3
        : 4;
    final core = cores <= 4
        ? 0
        : cores < 8
        ? 1
        : 2;
    final os = sdk == 0
        ? 0
        : sdk < 24
        ? -2
        : sdk < 28
        ? -1
        : sdk >= 31
        ? 1
        : 0;
    return ram + core + os;
  }

  /// True for chips known to be fast single-thread (flagship Snapdragon,
  /// Dimensity 9000, Exynos 2200+, Tensor). RAM and core count say little about
  /// CPU speed: a 12 GB / 8-core Snapdragon 7s still only manages Vừa.
  bool get fastSoc => isFastSoc(soc);

  static bool isFastSoc(String soc) {
    final s = soc.toUpperCase().replaceAll(RegExp(r'[\s_-]'), '');
    final sm = RegExp(r'^SM(\d{4})$').firstMatch(s);
    if (sm != null) return int.parse(sm.group(1)!) >= 8250; // 865 .. 8 Elite
    final mt = RegExp(r'^MT(\d{4})$').firstMatch(s);
    if (mt != null) return int.parse(mt.group(1)!) >= 6983; // Dimensity 9000+
    return s.contains('TENSOR') || RegExp(r'^GS\d{3}$').hasMatch(s) ||
        s.startsWith('ZUMA') || RegExp(r'^S5E99[2-9]\d').hasMatch(s);
  }

  /// Default level for this device. Cao is only picked automatically on a fast
  /// chip with 7 GB+ and Android 12+; everything else tops out at Vừa.
  SceneQuality recommend() {
    if (lowRamFlag || ramMb < 2800 || cores <= 2) return SceneQuality.veryLow;
    final s = score;
    if (s <= 1) return SceneQuality.veryLow;
    if (s <= 4) return SceneQuality.low;
    if (fastSoc && ramMb >= 7000 && sdk >= 31 && cores >= 8) {
      return SceneQuality.high;
    }
    return SceneQuality.medium;
  }

  @override
  String toString() =>
      'DeviceProfile($model/$soc cores=$cores ram=${ramMb}MB sdk=$sdk '
      '${refreshHz.round()}Hz score=$score -> ${recommend().name})';
}

/// Battery saver / heat, as reported by Android.
class DeviceStatus {
  const DeviceStatus({required this.powerSave, required this.thermal});
  final bool powerSave;

  /// `PowerManager.THERMAL_STATUS_*`: 0 none, 1 light, 2 moderate, 3 severe...
  final int thermal;
}
