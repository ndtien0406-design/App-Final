// Ô nhập chữ trên giấy da, hiện lỗi hợp lệ NGAY dưới ô (không chặn ngầm).
//
// Dùng ở trình chỉnh màn (tên, mô tả) và Cài đặt (tên cậu thợ). Luật kiểm nằm
// ở `core/validation.dart`; widget này chỉ vẽ lỗi, bộ đếm ký tự và viền đỏ.
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/western_theme.dart';

class PaperTextField extends StatefulWidget {
  const PaperTextField({
    super.key,
    required this.label,
    required this.controller,
    this.error,
    this.singleLine = true,
    this.maxChars,
    this.hint,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;

  /// Lỗi hiện dưới ô (null = hợp lệ).
  final String? error;
  final bool singleLine;

  /// Hiện bộ đếm "n/max" (không chặn gõ: vượt thì báo lỗi, không cắt ngầm).
  final int? maxChars;
  final String? hint;
  final VoidCallback? onSubmitted;

  @override
  State<PaperTextField> createState() => _PaperTextFieldState();
}

class _PaperTextFieldState extends State<PaperTextField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant PaperTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    final max = widget.maxChars;
    final used = InputRules.length(widget.controller.text);
    final over = max != null && used > max;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Eyebrow(widget.label)),
            if (max != null)
              Text(
                '$used/$max',
                key: ValueKey<String>('count-${widget.label}'),
                style: TextStyle(
                  color: over ? kDanger : kMute,
                  fontFamily: 'RokkittBody',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _focusNode.requestFocus,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: kRaised,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: error == null ? kRule : kDanger,
                width: error == null ? 1.0 : 2.0,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: EditableText(
              controller: widget.controller,
              focusNode: _focusNode,
              minLines: widget.singleLine ? 1 : 2,
              maxLines: widget.singleLine ? 1 : 2,
              cursorColor: kLeather,
              backgroundCursorColor: kRule,
              autocorrect: false,
              textInputAction: widget.singleLine
                  ? TextInputAction.done
                  : TextInputAction.newline,
              onSubmitted: widget.onSubmitted == null
                  ? null
                  : (_) => widget.onSubmitted!(),
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittBody',
                fontSize: 14,
                height: 19 / 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                key: ValueKey<String>('error-${widget.label}'),
                style: const TextStyle(
                  color: kDanger,
                  fontFamily: 'RokkittBody',
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        else if (widget.hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              widget.hint!,
              style: const TextStyle(
                color: kMute,
                fontFamily: 'RokkittBody',
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ),
      ],
    );
  }
}
