import 'package:flutter/widgets.dart';

import '../../scene/build_camera.dart';
import '../theme/western_theme.dart';
import 'phase_safe_builder.dart';

/// Chuyển góc nhìn xây cầu giữa 2D và 3D.
class ViewAngleControl extends StatelessWidget {
  const ViewAngleControl({super.key, required this.controller});

  final BuildCameraController controller;

  @override
  Widget build(BuildContext context) {
    return PhaseSafeListenableBuilder(
      listenable: controller,
      builder: (context) {
        final current = controller.currentPreset;
        return SizedBox(
          width: 2 * kTouch + 3 * Space.xs,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: kCommand,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kBrassLo, width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(Space.xs),
              child: Row(
                children: [
                  _PresetButton(
                    key: const ValueKey('view-2d'),
                    controller: controller,
                    preset: ViewPreset.flat2D,
                    label: '2D',
                    hint: 'Góc nhìn 2D vuông góc',
                    selected: current == ViewPreset.flat2D,
                  ),
                  const SizedBox(width: Space.xs),
                  _PresetButton(
                    key: const ValueKey('view-3d'),
                    controller: controller,
                    preset: ViewPreset.tilt3D,
                    label: '3D',
                    hint: 'Góc nhìn 3D nghiêng',
                    selected: current == ViewPreset.tilt3D,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PresetButton extends StatelessWidget {
  const _PresetButton({
    super.key,
    required this.controller,
    required this.preset,
    required this.label,
    required this.hint,
    required this.selected,
  });

  final BuildCameraController controller;
  final ViewPreset preset;
  final String label;
  final String hint;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: hint,
        child: ExcludeSemantics(
          child: SkinBox(
            kind: selected ? SkinKind.lit : SkinKind.wood,
            onTap: () => controller.applyPreset(preset),
            minWidth: kTouch,
            minHeight: kTouch,
            corner: 9,
            padding: EdgeInsets.zero,
            child: Center(
              child: WesternLabel(
                label,
                color: selected ? kBrassHi : kCream,
                size: 15,
                bold: true,
                maxLines: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
