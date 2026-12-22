@Tags(['fast'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xuong_cau_flutter/core/models.dart';
import 'package:xuong_cau_flutter/data/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'existing Flutter saves keep their keys and serialized values',
    () async {
      SharedPreferences.setMockInitialValues({
        'build_mode': 'GUIDED',
        'p2_1': jsonEncode({
          'done': true,
          'low': 940,
          'stars': 3,
          'beams': [
            {
              'id': 'R:a_0_2-j_100_200',
              'from': 'a_0_2',
              'to': 'j_100_200',
              'length': 1.0,
              'cost': 100,
              'material': 'ROAD',
            },
          ],
        }),
        'split_1': '["j_100_200"]',
      });

      final store = await Store.open();
      final progress = store.progress(1);
      expect(store.buildMode, BuildMode.guided);
      expect(progress.isCompleted, isTrue);
      expect(progress.starsEarned, 3);
      expect(progress.lowestCost, 940);
      expect(progress.savedBeams.single.material, BridgeMaterial.road);
      expect(store.splitJoints(1), {'j_100_200'});

      store.buildMode = BuildMode.expert;
      store.saveDesign(1, progress, {'j_100_200'});
      await store.flush();
      final saved = store.progress(1).savedBeams.single;
      expect(saved.id, 'R:a_0_2-j_100_200');
      expect(saved.material.serializedName, 'ROAD');
      expect(store.setting('build_mode'), 'EXPERT');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('build_mode'), 'GUIDED');
      expect(store.splitJoints(1), {'j_100_200'});
      await store.close();
    },
  );
}
