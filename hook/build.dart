import 'package:flutter_gpu_shaders/build.dart';
import 'package:hooks/hooks.dart';

Future<void> main(List<String> args) => build(args, (input, output) async {
  await buildShaderBundleJson(
    buildInput: input,
    buildOutput: output,
    manifestFileName: 'depth_scene.shaderbundle.json',
  );
});
