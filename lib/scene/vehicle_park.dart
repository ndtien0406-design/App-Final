// Where a vehicle is drawn before (and just after) the test run starts.
//
// The simulation starts every vehicle at `SceneGrid.spawn`, a fixed distance
// behind the start anchor. A long vehicle (the steam locomotive with tender
// and cars is ~9 units long) would then overhang the gorge: its nose pokes
// over the bank lip before any bridge exists. The scene therefore draws the
// vehicle pushed back along the road by [vehicleParkShift] so that all of it
// stands on the bank, and lets it catch up with the simulated position during
// the first moments of the run ([vehicleParkBlend]). The simulation itself is
// untouched.
import 'dart:math' as math;

import 'terrain_gen.dart';
import 'vehicle_models.dart';

/// How much of the parked offset is still applied [t] seconds into the run
/// (1 before the run, easing to 0).
double vehicleParkBlend(double t) {
  const settle = 1.6;
  final u = (t / settle).clamp(0.0, 1.0);
  return 1.0 - u * u * (3 - 2 * u);
}

/// Distance (world units, >= 0) the vehicle of [look] is moved back from the
/// simulated spawn point so that its nose stays [margin] behind the lip of
/// the start bank.
double vehicleParkShift(SceneGrid g, VehicleLook look, {double margin = 0.2}) {
  final m = vehicleModel(look.kind);
  final vx = g.x(g.spawn);
  return math.max(0.0, vx + m.frontOverhang - (g.left - margin));
}
