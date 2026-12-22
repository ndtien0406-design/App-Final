// Cụm điều khiển góc nhìn của camera xây cầu (biển gỗ Viễn Tây): nút chuyển
// nhanh 2D <-> 3D, các góc nhìn có sẵn và nút "Xoay" (giữ rồi kéo để xoay).
//
// Không xung đột với cử chỉ trên cảnh: nút "Xoay" tự nhận ngón tay đặt lên nó
// (kéo từ nút, ngón có thể đi ra ngoài nút), nên một ngón xây cầu và hai ngón
// thu phóng / kéo cảnh vẫn nguyên.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../scene/build_camera.dart';
import '../theme/western_theme.dart';
import 'phase_safe_builder.dart';

/// Chiều rộng mặc định của cụm (hai cột nút 48dp, cùng bề rộng bảng công cụ).
const double kViewAngleControlWidth = 2 * kTouch + 3 * Space.xs + 3.0;

/// Cụm góc nhìn: 4 nút góc nhìn (2D, 3D nghiêng, xéo trái, xéo phải), nút
/// "Xoay" kéo-để-xoay và dòng trạng thái hiện tại. Mọi vùng chạm đều >= 48dp.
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
          width: kViewAngleControlWidth,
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Status(controller: controller, preset: current),
                  const SizedBox(height: Space.xs),
                  Row(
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
                  const SizedBox(height: Space.xs),
                  Row(
                    children: [
                      _PresetButton(
                        key: const ValueKey('view-left'),
                        controller: controller,
                        preset: ViewPreset.diagLeft,
                        label: '◀ Xéo',
                        hint: 'Góc nhìn xéo từ bên trái',
                        selected: current == ViewPreset.diagLeft,
                      ),
                      const SizedBox(width: Space.xs),
                      _PresetButton(
                        key: const ValueKey('view-right'),
                        controller: controller,
                        preset: ViewPreset.diagRight,
                        label: 'Xéo ▶',
                        hint: 'Góc nhìn xéo từ bên phải',
                        selected: current == ViewPreset.diagRight,
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  _OrbitKnob(
                    key: const ValueKey('view-orbit'),
                    controller: controller,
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

class _Status extends StatelessWidget {
  const _Status({required this.controller, required this.preset});

  final BuildCameraController controller;
  final ViewPreset? preset;

  @override
  Widget build(BuildContext context) {
    final String text;
    if (preset != null) {
      text = preset!.label;
    } else {
      final yaw = (controller.yaw * 180 / math.pi).round();
      final pitch = (controller.pitch * 180 / math.pi).round();
      text = 'Tự do $yaw°/$pitch°';
    }
    return Semantics(
      label: 'Góc nhìn hiện tại: $text',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 22,
          child: Center(
            child: WesternLabel(
              text,
              color: kActionGold,
              size: TypeScale.label,
              bold: true,
              maxLines: 1,
            ),
          ),
        ),
      ),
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
                size: label.length > 3 ? 11.5 : 15,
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

/// Nút "Xoay": giữ rồi kéo để xoay / nghiêng camera, chạm đúp để về 2D.
class _OrbitKnob extends StatefulWidget {
  const _OrbitKnob({super.key, required this.controller});

  final BuildCameraController controller;

  @override
  State<_OrbitKnob> createState() => _OrbitKnobState();
}

class _OrbitKnobState extends State<_OrbitKnob> {
  bool _held = false;

  void _set(bool v) {
    if (_held != v) setState(() => _held = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Xoay góc nhìn: giữ và kéo, chạm đúp để về 2D',
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _set(true),
          onPanUpdate: (d) => widget.controller.orbit(d.delta),
          onPanEnd: (_) => _set(false),
          onPanCancel: () => _set(false),
          onTapDown: (_) => _set(true),
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          onDoubleTap: widget.controller.to2D,
          child: SizedBox(
            height: kTouch + 6,
            child: CustomPaint(
              painter: _KnobPainter(
                held: _held,
                yaw: widget.controller.yaw,
                pitch: widget.controller.pitch,
              ),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: 22),
                  child: WesternLabel(
                    'Xoay',
                    color: _held ? kInk : kCream,
                    size: 14,
                    bold: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KnobPainter extends CustomPainter {
  _KnobPainter({required this.held, required this.yaw, required this.pitch});

  final bool held;
  final double yaw;
  final double pitch;

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: held
              ? const [kBrassHi, Color(0xFFDDA84F)]
              : const [kWoodHi, kWood],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      body.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = held ? kBrassLo : const Color(0x61F0CB85),
    );

    // Quả cầu nhỏ bên trái: chấm vàng lệch theo góc nhìn hiện tại.
    final c = Offset(size.height * 0.5 + 6, size.height * 0.5);
    final r = size.height * 0.30;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = held ? kInk : kBrassHi;
    canvas.drawCircle(c, r, ring);
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 2, height: r * 0.8),
      ring..strokeWidth = 1.0,
    );
    final dot =
        c +
        Offset(
          (yaw / BuildCameraController.maxYaw) * r * 0.8,
          (pitch / BuildCameraController.maxPitch) * r * 0.8,
        );
    canvas.drawCircle(dot, 3.2, Paint()..color = held ? kInk : kActionGold);
  }

  @override
  bool shouldRepaint(covariant _KnobPainter old) =>
      old.held != held || old.yaw != yaw || old.pitch != pitch;
}
