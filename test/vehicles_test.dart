// Wild West vehicle fleet: geometry budgets, mapping, animation and previews.
// Writes docs/previews/vehicles_*.png (flutter test test/vehicles_test.dart).
@Tags(['fast'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/lighting.dart';
import 'package:xuong_cau_flutter/scene/math3d.dart';
import 'package:xuong_cau_flutter/scene/mesh_data.dart';
import 'package:xuong_cau_flutter/scene/quality.dart';
import 'package:xuong_cau_flutter/core/api.dart';
import 'package:xuong_cau_flutter/scene/parts_gen.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';
import 'package:xuong_cau_flutter/scene/terrain_gen.dart';
import 'package:xuong_cau_flutter/scene/vehicle_models.dart';
import 'package:xuong_cau_flutter/scene/vehicle_render.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';
import 'support/test_env.dart';

const _cw = 560, _ch = 340;

class _View {
  const _View(this.name, this.eye, this.look);
  final String name;
  final Vec3 eye;
  final Vec3 look;
}

const _views = [
  _View('side', Vec3(0.3, 1.1, 7.2), Vec3(0, 0.55, 0)),
  _View('front34', Vec3(4.6, 1.7, 5.6), Vec3(0, 0.5, 0)),
  _View('rear34', Vec3(-4.6, 1.7, 5.6), Vec3(0, 0.5, 0)),
];

MeshData _ground() => MeshData()
  ..tri(
    const Vec3(-60, 0, 30),
    const Vec3(60, 0, 30),
    const Vec3(60, 0, -80),
    const Vec3(0, 1, 0),
  )
  ..tri(
    const Vec3(-60, 0, 30),
    const Vec3(60, 0, -80),
    const Vec3(-60, 0, -80),
    const Vec3(0, 1, 0),
  );

Future<void> _sheet(
  String file,
  List<(VehicleLook, double, double)> rows, {
  double night = 0.0,
  SceneQuality quality = SceneQuality.high,
  double timeOfDay = 15.8,
  List<_View> views = _views,
  double spin = 0.5,
  double slope = 0.0,
  double strain = 0.0,
  double speedSpinPerSec = 0.0,
  int warmFrames = 0,
  bool beams = false,
}) async {
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  final renderer = SoftwareRenderer3D();
  final ground = _ground();
  final rig = LightRig.at(
    timeOfDay: night > 0.5 ? 22.0 : timeOfDay,
    weather: night > 0.5 ? WeatherKind.night : WeatherKind.day,
    biomeSky: SceneStyle.sky('daylight'),
  );
  for (var row = 0; row < rows.length; row++) {
    final (look, dist, lookX) = rows[row];
    final vr = VehicleRig();
    for (var col = 0; col < views.length; col++) {
      final v = views[col];
      final cam = Camera3D()
        ..setPerspective(30, _cw / _ch, nearPlane: 0.5, farPlane: 300);
      final k = dist / 7.2;
      final eye = Vec3(
        v.eye.x * k + lookX,
        v.eye.y * (0.6 + 0.4 * k),
        v.eye.z * k,
      );
      final look2 = Vec3(v.look.x + lookX, v.look.y, v.look.z);
      cam.lookAt(eye, look2);
      cam.applyRig(rig);
      canvas.save();
      canvas.translate(col * _cw.toDouble(), row * _ch.toDouble());
      canvas.clipRect(ui.Rect.fromLTWH(0, 0, _cw.toDouble(), _ch.toDouble()));
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, _cw.toDouble(), _ch.toDouble()),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            ui.Offset.zero,
            ui.Offset(0, _ch * 0.5),
            [for (final c in rig.sky) ui.Color(c)],
            const [0, 0.55, 1],
          ),
      );
      final simR = vehicleModel(look.kind).simWheelRadius;
      var clock = 10.0;
      double wxAt(double c) => speedSpinPerSec * simR * (c - 10.0);
      for (var f = 0; f < warmFrames; f++) {
        clock += 1 / 30;
        final tmp = SoftwareRenderer3D()..beginFrame(8, 8);
        drawVehicle(
          tmp,
          cam,
          look,
          wxAt(clock),
          0,
          slope,
          spin + speedSpinPerSec * (clock - 10.0),
          night: night,
          clock: clock,
          strain: strain,
          quality: quality,
          rig: vr,
          beams: beams,
        );
      }
      final wx = wxAt(clock);
      cam.lookAt(
        Vec3(eye.x + wx, eye.y, eye.z),
        Vec3(look2.x + wx, look2.y, look2.z),
      );
      renderer.beginFrame(_cw.toDouble(), _ch.toDouble());
      renderer.submitBackdrop(
        cam,
        ground,
        night > 0.5 ? 0xFF6E5A44 : 0xFFC9A06A,
      );
      drawVehicle(
        renderer,
        cam,
        look,
        wx,
        0,
        slope,
        spin + speedSpinPerSec * (clock - 10.0),
        night: night,
        clock: clock,
        strain: strain,
        quality: quality,
        rig: vr,
        beams: beams,
      );
      renderer.flush(canvas);
      canvas.restore();
    }
  }
  final img = await rec.endRecording().toImage(
    _cw * views.length,
    _ch * rows.length,
  );
  final png = (await img.toByteData(format: ui.ImageByteFormat.png))!;
  File(previewPath(file)).writeAsBytesSync(png.buffer.asUint8List());
  img.dispose();
}

/// Soft budget per vehicle (~1.5k); the locomotive is a train and gets more.
const double _maxSegmentTris = 1520;
const double _maxLocoLead = 2300;
const double _maxLocoLeadLow = 1850;
const double _maxTrailer = 1200;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mapping', () {
    test('every simulated type has its own recognisable model', () {
      final seen = <VehicleModelKind>{};
      for (final t in VehicleType.values) {
        final look = VehicleLook.ofType(t);
        expect(look.kind.baseType, t);
        expect(seen.add(look.kind), isTrue, reason: '$t shares a model');
      }
      expect(VehicleLook.ofType(VehicleType.suv).kind, VehicleModelKind.pickup);
    });

    test('campaign vehicles resolve to the intended models', () {
      final kinds = <int, VehicleModelKind>{};
      for (final level in Levels.all) {
        for (final v in level.convoy) {
          kinds[level.id] = VehicleLook.ofSpec(v).kind;
          expect(
            kinds[level.id]!.baseType,
            v.type,
            reason: 'level ${level.id}',
          );
        }
      }
      expect(kinds[11], VehicleModelKind.locomotive);
      expect(kinds[12], VehicleModelKind.medicineTruck);
      expect(kinds[3], VehicleModelKind.hauler);
      expect(kinds[4], VehicleModelKind.fireEngine);
      expect(kinds[5], VehicleModelKind.roadster);
      expect(kinds[1], VehicleModelKind.pickup);
      expect(kinds[2], VehicleModelKind.wagonTruck);
      expect(
        VehicleLook.resolve(VehicleType.truck, name: 'Xe Thuốc Nổ').kind,
        VehicleModelKind.tntTruck,
      );
      // A heavy mass alone promotes a truck to the locomotive.
      expect(
        VehicleLook.resolve(VehicleType.truck, weight: 3.0).kind,
        VehicleModelKind.locomotive,
      );
    });
  });

  group('geometry', () {
    test('triangle budgets hold in both detail levels', () {
      for (final kind in VehicleModelKind.values) {
        for (final detail in [true, false]) {
          final m = vehicleModel(kind, detail: detail);
          for (var i = 0; i < m.segments.length; i++) {
            final t = m.segments[i].triangleCount;
            final loco = kind == VehicleModelKind.locomotive;
            final limit = !loco
                ? _maxSegmentTris
                : i > 0
                ? _maxTrailer
                : (detail ? _maxLocoLead : _maxLocoLeadLow);
            expect(
              t,
              lessThanOrEqualTo(limit),
              reason: '$kind detail=$detail segment $i = $t',
            );
          }
          if (!detail) {
            expect(
              m.segments.first.triangleCount,
              lessThan(vehicleModel(kind).segments.first.triangleCount),
              reason: '$kind low detail must be cheaper',
            );
          }
        }
      }
    });

    test('meshes are finite, packed, above the road and inside the lane', () {
      for (final kind in VehicleModelKind.values) {
        final m = vehicleModel(kind);
        for (final seg in m.segments) {
          for (final mesh in [
            seg.paint,
            seg.body,
            seg.chassis,
            seg.decal,
            if (seg.headLens != null) seg.headLens!,
            if (seg.tailLens != null) seg.tailLens!,
            if (seg.beacon != null) seg.beacon!,
          ]) {
            final p = mesh.positions;
            expect(mesh.triColors.length, mesh.triCount);
            expect(mesh.normals.length, mesh.triCount * 3);
            for (var i = 0; i < p.length; i += 3) {
              expect(
                p[i].isFinite && p[i + 1].isFinite && p[i + 2].isFinite,
                isTrue,
              );
              expect(p[i + 2].abs(), lessThan(0.75), reason: '$kind width');
              if (!identical(mesh, seg.chassis)) {
                expect(
                  p[i + 1],
                  greaterThan(-0.001),
                  reason: '$kind below road',
                );
              }
            }
          }
        }
      }
    });

    test('lamp lenses are emissive meshes', () {
      for (final kind in VehicleModelKind.values) {
        final lead = vehicleModel(kind).segments.first;
        expect(lead.headLens, isNotNull, reason: '$kind needs a headlamp');
        expect(lead.headLens!.hasEmissive, isTrue);
        expect(vehicleModel(kind).headLamps, isNotEmpty);
        final last = vehicleModel(kind).segments.last;
        expect(last.tailLens, isNotNull, reason: '$kind needs a tail light');
      }
    });
  });

  group('simulation fit', () {
    test('axles, wheel radii and spin ratios match the simulation', () {
      for (final kind in VehicleModelKind.values) {
        final m = vehicleModel(kind);
        final (wb, rad, _) = vehicleSimDims(kind.baseType);
        expect(m.wheelbase, closeTo(wb * kVehicleUnit, 1e-9), reason: '$kind');
        expect(m.simWheelRadius, closeTo(rad * kVehicleUnit, 1e-9));
        final front = m.segments.first.wheels;
        final xs = [
          for (final w in front.where((w) => w.spinRatio == 1.0)) w.x,
        ];
        expect(
          xs.reduce(math.min),
          closeTo(-m.wheelbase / 2, 1e-9),
          reason: '$kind rear',
        );
        expect(
          xs.reduce(math.max),
          closeTo(m.wheelbase / 2, 1e-9),
          reason: '$kind front',
        );
        for (final seg in m.segments) {
          for (final w in seg.wheels) {
            // No-slip: the wheel's angle times its radius is the same
            // distance as the simulated wheel's.
            expect(w.spinRatio * w.r, closeTo(m.simWheelRadius, 1e-9));
          }
        }
      }
      expect(kVehicleUnit, SceneGrid.tile);
    });

    test('wheels span both sides symmetrically and reach the road', () {
      for (final kind in VehicleModelKind.values) {
        for (final seg in vehicleModel(kind).segments) {
          for (final w in seg.wheels) {
            expect(w.z, greaterThan(0.3));
            final p = w.mesh.positions;
            var minY = 1e9, maxY = -1e9;
            for (var i = 1; i < p.length; i += 3) {
              minY = math.min(minY, p[i]);
              maxY = math.max(maxY, p[i]);
            }
            expect(minY, closeTo(-w.r, 0.02));
            expect(maxY, closeTo(w.r, 0.02));
          }
        }
      }
    });
  });

  group('emitters', () {
    test('locomotive stack, steam and headlamp points follow the pose', () {
      const look = VehicleLook(VehicleModelKind.locomotive);
      final at0 = vehicleEmitters(look, 0, 0, 0, speed: 2.0);
      VehicleEmitter? smoke;
      for (var i = 0; i < at0.count; i++) {
        if (at0.items[i].kind == VehicleEmitterKind.smoke) smoke = at0.items[i];
      }
      expect(smoke, isNotNull);
      final sx = smoke!.x, sy = smoke.y;
      expect(sy, greaterThan(1.5));
      expect(smoke.rate, greaterThan(1.2));
      expect(smoke.strength, greaterThan(0.3));
      // Moved + tilted pose: the point rotates with the chassis.
      final tilted = vehicleEmitters(
        look,
        10,
        3,
        0.3,
        speed: 2.0,
        into: VehicleEmitters(),
      );
      VehicleEmitter? s2;
      for (var i = 0; i < tilted.count; i++) {
        if (tilted.items[i].kind == VehicleEmitterKind.smoke) {
          s2 = tilted.items[i];
        }
      }
      final cs = math.cos(0.3), ss = math.sin(0.3);
      final ly = sy - kVehicleLift; // local height of the stack top
      expect(s2!.x, closeTo(10 - ss * kVehicleLift + cs * sx - ss * ly, 1e-6));
      expect(s2.y, closeTo(3 + cs * kVehicleLift + ss * sx + cs * ly, 1e-6));
    });

    test('smoke rate grows with speed; lights follow night', () {
      const look = VehicleLook(VehicleModelKind.locomotive);
      double rate(double v) {
        final e = vehicleEmitters(
          look,
          0,
          0,
          0,
          speed: v,
          into: VehicleEmitters(),
        );
        return [
          for (var i = 0; i < e.count; i++)
            if (e.items[i].kind == VehicleEmitterKind.smoke) e.items[i].rate,
        ].first;
      }

      expect(rate(2.5), greaterThan(rate(0.5)));
      final day = vehicleEmitters(
        look,
        0,
        0,
        0,
        night: 0,
        into: VehicleEmitters(),
      );
      final dark = vehicleEmitters(
        look,
        0,
        0,
        0,
        night: 1,
        into: VehicleEmitters(),
      );
      double lamp(VehicleEmitters e) => [
        for (var i = 0; i < e.count; i++)
          if (e.items[i].kind == VehicleEmitterKind.headlight)
            e.items[i].strength,
      ].first;
      expect(lamp(day), 0);
      expect(lamp(dark), 1);
    });

    test('every model has headlight, taillight and dust points', () {
      for (final kind in VehicleModelKind.values) {
        final e = vehicleEmitters(
          VehicleLook(kind),
          0,
          0,
          0,
          speed: 1,
          into: VehicleEmitters(),
        );
        final kinds = {for (var i = 0; i < e.count; i++) e.items[i].kind};
        expect(
          kinds,
          containsAll([
            VehicleEmitterKind.headlight,
            VehicleEmitterKind.taillight,
            VehicleEmitterKind.dust,
          ]),
          reason: '$kind',
        );
        expect(e.count, lessThanOrEqualTo(VehicleEmitters.capacity));
      }
    });

    test('strain mapping', () {
      expect(vehicleStrain(0.5), 0);
      expect(vehicleStrain(0.95), closeTo(0.5, 1e-9));
      expect(vehicleStrain(2.0), 1);
    });
  });

  group('animation', () {
    test(
      'rig estimates speed from the wheel angle and bounces on slope change',
      () {
        const look = VehicleLook(VehicleModelKind.pickup);
        final model = vehicleModel(look.kind);
        final rig = VehicleRig();
        final renderer = SoftwareRenderer3D();
        final cam = Camera3D()
          ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
        var clock = 5.0;
        var spin = 0.0;
        // 6 rad/s for two seconds on flat ground.
        for (var i = 0; i < 120; i++) {
          clock += 1 / 60;
          spin += 6.0 / 60;
          renderer.beginFrame(100, 100);
          drawVehicle(
            renderer,
            cam,
            look,
            spin,
            0,
            0,
            spin,
            clock: clock,
            rig: rig,
            quality: SceneQuality.high,
          );
        }
        expect(rig.speed, closeTo(6.0 * model.simWheelRadius, 0.05));
        expect(rig.pitch.abs(), lessThan(0.05));
        // A sudden slope makes the body rock relative to the chassis, then settle.
        var peak = 0.0;
        for (var i = 0; i < 20; i++) {
          clock += 1 / 60;
          spin += 6.0 / 60;
          renderer.beginFrame(100, 100);
          drawVehicle(
            renderer,
            cam,
            look,
            spin,
            0,
            0.02 * i,
            spin,
            clock: clock,
            rig: rig,
            quality: SceneQuality.high,
          );
          peak = math.max(peak, rig.pitch.abs());
        }
        expect(peak, greaterThan(0.004));
        for (var i = 0; i < 240; i++) {
          clock += 1 / 60;
          spin += 6.0 / 60;
          renderer.beginFrame(100, 100);
          drawVehicle(
            renderer,
            cam,
            look,
            spin,
            0,
            0.4,
            spin,
            clock: clock,
            rig: rig,
            quality: SceneQuality.high,
          );
        }
        expect(rig.pitch.abs(), lessThan(0.03));
        expect(rig.bounce.abs(), lessThan(0.03));
      },
    );

    test('overload sags and shakes the body but stays bounded', () {
      const look = VehicleLook(VehicleModelKind.hauler);
      final calm = VehicleRig(), loaded = VehicleRig();
      final renderer = SoftwareRenderer3D();
      final cam = Camera3D()
        ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
      var clock = 1.0;
      var minB = 1.0, maxB = -1.0, rot = 0.0;
      for (var i = 0; i < 180; i++) {
        clock += 1 / 60;
        renderer.beginFrame(100, 100);
        drawVehicle(
          renderer,
          cam,
          look,
          0,
          0,
          0,
          0,
          clock: clock,
          rig: calm,
          strain: 0,
        );
        drawVehicle(
          renderer,
          cam,
          look,
          0,
          0,
          0,
          0,
          clock: clock,
          rig: loaded,
          strain: 1,
        );
        if (i > 60) {
          minB = math.min(minB, loaded.bounce);
          maxB = math.max(maxB, loaded.bounce);
          rot = math.max(rot, loaded.shakeRot.abs());
        }
      }
      expect(loaded.bounce, lessThan(calm.bounce - 0.01));
      expect(rot, greaterThan(0.001));
      expect(minB, greaterThan(-0.1));
      expect(maxB, lessThan(0.1));
    });

    test('locomotive spawns chuff smoke by wheel angle, capped by quality', () {
      const look = VehicleLook(VehicleModelKind.locomotive);
      for (final q in SceneQuality.values) {
        final rig = VehicleRig();
        final renderer = SoftwareRenderer3D();
        final cam = Camera3D()
          ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
        var clock = 1.0;
        var spin = 0.0;
        var peak = 0;
        for (var i = 0; i < 400; i++) {
          clock += 1 / 60;
          spin += 8.0 / 60;
          renderer.beginFrame(100, 100);
          drawVehicle(
            renderer,
            cam,
            look,
            spin * 0.2625,
            0,
            0,
            spin,
            clock: clock,
            rig: rig,
            quality: q,
          );
          peak = math.max(peak, rig.livePuffs);
        }
        final cap = switch (q) {
          SceneQuality.veryLow => 3,
          SceneQuality.low => 8,
          SceneQuality.medium => 16,
          SceneQuality.high => 28,
        };
        expect(peak, greaterThan(2), reason: '$q');
        expect(peak, lessThanOrEqualTo(cap), reason: '$q');
      }
    });

    test('puffs can be handed to the scene particle system', () {
      const look = VehicleLook(VehicleModelKind.locomotive);
      final rig = VehicleRig()..ownParticles = false;
      final renderer = SoftwareRenderer3D();
      final cam = Camera3D()
        ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
      var clock = 1.0, spin = 0.0;
      for (var i = 0; i < 200; i++) {
        clock += 1 / 60;
        spin += 8.0 / 60;
        renderer.beginFrame(100, 100);
        drawVehicle(renderer, cam, look, 0, 0, 0, spin, clock: clock, rig: rig);
      }
      expect(rig.livePuffs, 0);
      expect(rig.emitters.count, greaterThan(3));
    });

    test('every model draws at every quality without throwing', () {
      final renderer = SoftwareRenderer3D();
      final cam = Camera3D()
        ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
      for (final kind in VehicleModelKind.values) {
        for (final q in SceneQuality.values) {
          renderer.beginFrame(200, 120);
          renderVehicleForTest(renderer, cam, kind, q);
        }
      }
    });

    test('renderMotorVehicle keeps the old call signature', () {
      final renderer = SoftwareRenderer3D()..beginFrame(100, 100);
      final cam = Camera3D()
        ..lookAt(const Vec3(0, 2, 8), const Vec3(0, 0.5, 0));
      for (final t in VehicleType.values) {
        renderMotorVehicle(renderer, cam, t, 0, 0, 0.1, 1.0);
      }
      final level = Levels.all.firstWhere((l) => l.id == 11);
      renderMotorVehicle(
        renderer,
        cam,
        level.testVehicle.type,
        0,
        0,
        0,
        1,
        spec: level.testVehicle,
        night: 1,
        clock: 3.0,
        strain: 0.4,
      );
    });
  });

  const fleet = [
    (VehicleLook(VehicleModelKind.roadster), 5.0, 0.0),
    (VehicleLook(VehicleModelKind.pickup), 5.4, 0.0),
    (VehicleLook(VehicleModelKind.wagonTruck), 5.8, 0.0),
    (VehicleLook(VehicleModelKind.hauler), 6.0, 0.0),
  ];
  const fleet2 = [
    (VehicleLook(VehicleModelKind.fireEngine), 6.2, 0.0),
    (VehicleLook(VehicleModelKind.tntTruck), 6.2, 0.0),
    (VehicleLook(VehicleModelKind.medicineTruck), 6.2, 0.0),
  ];

  testWidgets('preview sheets', tags: 'preview', (tester) async {
    await tester.runAsync(() async {
      SceneQualitySettings.current.value = SceneQuality.high;
      await _sheet('vehicles_fleet_a.png', fleet);
      await _sheet('vehicles_fleet_b.png', fleet2);
      await _sheet('vehicles_locomotive.png', const [
        (VehicleLook(VehicleModelKind.locomotive), 11.0, -2.2),
      ]);
      await _sheet(
        'vehicles_night.png',
        const [
          (VehicleLook(VehicleModelKind.roadster), 5.4, 0.0),
          (VehicleLook(VehicleModelKind.hauler), 6.2, 0.0),
          (VehicleLook(VehicleModelKind.locomotive), 11.0, -2.2),
        ],
        night: 1.0,
        beams: true,
      );
      await _sheet(
        'vehicles_smoke.png',
        const [
          (VehicleLook(VehicleModelKind.locomotive), 11.0, -2.2),
          (VehicleLook(VehicleModelKind.fireEngine), 6.2, 0.0),
        ],
        speedSpinPerSec: 8.0,
        warmFrames: 150,
        views: [_views[0], _views[1]],
      );
      await _sheet(
        'vehicles_strain.png',
        const [
          (VehicleLook(VehicleModelKind.hauler), 6.2, 0.0),
          (VehicleLook(VehicleModelKind.locomotive), 11.0, -2.2),
        ],
        speedSpinPerSec: 3.0,
        warmFrames: 90,
        strain: 1.0,
        views: [_views[0], _views[1]],
      );
      await _sheet('vehicles_locomotive_close.png', const [
        (VehicleLook(VehicleModelKind.locomotive), 7.0, 0.3),
      ], quality: SceneQuality.low);
    });
  });
}

void renderVehicleForTest(
  SoftwareRenderer3D r,
  Camera3D cam,
  VehicleModelKind kind,
  SceneQuality q,
) {
  drawVehicle(
    r,
    cam,
    VehicleLook(kind),
    0,
    0,
    0.1,
    1.0,
    night: 0.7,
    clock: 1.0,
    strain: 0.3,
    quality: q,
    rig: VehicleRig(),
  );
}
