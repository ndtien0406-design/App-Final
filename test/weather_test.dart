@Tags(['fast'])
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuong_cau_flutter/scene/scene_style.dart';
import 'package:xuong_cau_flutter/scene/weather.dart';

void main() {
  testWidgets('each weather lasts its own time: rain and storm are short', tags: 'widget', (
    tester,
  ) async {
    // Before: every phase lasted 5 minutes.
    expect(
      WeatherCycle.durationOf(WeatherKind.day),
      const Duration(minutes: 5),
    );
    expect(
      WeatherCycle.durationOf(WeatherKind.night),
      const Duration(minutes: 4),
    );
    expect(
      WeatherCycle.durationOf(WeatherKind.rain),
      const Duration(seconds: 150),
    );
    expect(
      WeatherCycle.durationOf(WeatherKind.storm),
      const Duration(seconds: 100),
    );
    final cycle = WeatherCycle(random: math.Random(7));
    expect(cycle.value, WeatherKind.day);
    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(cycle.value, WeatherKind.day);
    await tester.pump(const Duration(seconds: 1));
    expect(cycle.value, isNot(WeatherKind.day));
    // Each following phase ends exactly after its own length.
    for (var i = 0; i < 12; i++) {
      final kind = cycle.value;
      final len = WeatherCycle.durationOf(kind);
      await tester.pump(len - const Duration(seconds: 1));
      expect(cycle.value, kind);
      await tester.pump(const Duration(seconds: 1));
      expect(cycle.value, isNot(kind));
    }
    cycle.dispose();
  });

  test('rain and storm are rarer than day and night, never repeat', () {
    final random = math.Random(3);
    final counts = {for (final k in WeatherKind.values) k: 0};
    var previous = WeatherKind.day;
    // Drive many rounds through the public timer-free path: new cycles.
    for (var seed = 0; seed < 400; seed++) {
      final c = WeatherCycle(random: math.Random(random.nextInt(1 << 30)));
      var last = c.value;
      for (var i = 0; i < 6; i++) {
        c.debugAdvance();
        expect(c.value, isNot(last));
        last = c.value;
        counts[last] = counts[last]! + 1;
      }
      previous = last;
      c.dispose();
    }
    expect(previous, isNotNull);
    expect(counts[WeatherKind.rain]!, lessThan(counts[WeatherKind.day]!));
    expect(counts[WeatherKind.storm]!, lessThan(counts[WeatherKind.rain]!));
    expect(counts[WeatherKind.night]!, greaterThan(counts[WeatherKind.rain]!));
  });

  testWidgets('a pinned interval still visits all four weathers per round', tags: 'widget', (
    tester,
  ) async {
    final cycle = WeatherCycle(
      interval: const Duration(minutes: 5),
      random: math.Random(7),
    );
    final round = {cycle.value};
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(minutes: 5));
      round.add(cycle.value);
    }
    expect(round, unorderedEquals(WeatherKind.values));
    cycle.dispose();
  });

  test('light, sky and precipitation ease between weather profiles', () {
    final sky = SceneStyle.sky('alpine');
    final from = WeatherLight.of(WeatherKind.day);
    final to = WeatherLight.of(WeatherKind.storm);
    WeatherLight at(double t) =>
        WeatherLight.blend(WeatherKind.day, WeatherKind.storm, t, sky);
    expect(at(0).sky, sky);
    expect(at(0).direct, from.direct);
    expect(at(0).rain, 0);
    expect(at(0.25).rain, lessThan(0.25));
    expect(at(0.5).rain, closeTo(0.5, 1e-7));
    expect(at(0.75).rain, greaterThan(0.75));
    expect(at(0.5).direct, inExclusiveRange(to.direct, from.direct));
    expect(at(0.5).sky, isNot(sky));
    expect(at(0.5).sky, isNot(to.sky));
    expect(at(1).sky, to.sky);
    expect(at(1).rain, 1);
  });
}
