// Sổ mục tiêu phụ (3 mục tiêu mỗi màn) ngay trên HUD: thu gọn thành một thẻ
// "Mục tiêu 1/3" với ba ô tích, chạm để mở danh sách có dấu tích.
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';
import 'menu_screens.dart' show compactQuest, questIcon;

enum ObjectiveState { done, violated, pending }

/// Trạng thái hiện tại của một mục tiêu: đã đạt ở lượt trước (lưu trong hồ sơ),
/// đang vi phạm (chỉ biết trước với mục "chỉ dùng vật liệu"), hay chưa thử.
ObjectiveState objectiveState(GameViewModel game, SideQuest quest) {
  if (game.store.quests(game.level.id).contains(quest.id)) {
    return ObjectiveState.done;
  }
  if (quest.type == QuestType.onlyMaterials &&
      game.beams.any((b) => !quest.materials.contains(b.material))) {
    return ObjectiveState.violated;
  }
  return ObjectiveState.pending;
}

class ObjectivesChip extends StatefulWidget {
  const ObjectivesChip({super.key, required this.game});
  final GameViewModel game;

  @override
  State<ObjectivesChip> createState() => _ObjectivesChipState();
}

class _ObjectivesChipState extends State<ObjectivesChip> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final quests = game.level.sideQuests;
    if (quests.isEmpty) return const SizedBox.shrink();
    final states = [for (final q in quests) objectiveState(game, q)];
    final done = states.where((s) => s == ObjectiveState.done).length;

    Widget box(ObjectiveState s) => WesternIcon(
      icon: s == ObjectiveState.done
          ? WesternIconId.checkBox
          : WesternIconId.checkBoxOutlineBlank,
      size: 18,
      tint: switch (s) {
        ObjectiveState.done => kGood,
        ObjectiveState.violated => const Color(0xFFE9A98F),
        ObjectiveState.pending => kCommandMute,
      },
    );

    return Semantics(
      container: true,
      label: 'Mục tiêu phụ $done trên ${quests.length}',
      child: GestureDetector(
        key: const ValueKey<String>('objectives-chip'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          game.sfx.tick();
          setState(() => _open = !_open);
        },
        child: PlankBox(
          fill: kWood,
          rivets: false,
          corner: 10,
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: _open ? 196 : 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: kTouch,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const WesternIcon(
                        icon: WesternIconId.emojiEvents,
                        size: 20,
                        tint: kBrassHi,
                      ),
                      const SizedBox(width: 6),
                      const WesternLabel(
                        'Mục tiêu',
                        color: kCream,
                        size: 12,
                        bold: true,
                      ),
                      const SizedBox(width: 6),
                      WesternLabel(
                        '$done/${quests.length}',
                        color: done == quests.length ? kBrassHi : kCommandMute,
                        size: 12,
                        bold: true,
                      ),
                      if (!_open) ...[
                        const SizedBox(width: 6),
                        for (final s in states) box(s),
                      ] else
                        const Spacer(),
                      if (_open)
                        const WesternIcon(
                          icon: WesternIconId.close,
                          label: 'Thu gọn mục tiêu',
                          size: 16,
                          tint: kCommandMute,
                        ),
                    ],
                  ),
                ),
                if (_open)
                  for (var i = 0; i < quests.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          box(states[i]),
                          const SizedBox(width: 6),
                          WesternIcon(
                            icon: questIcon(quests[i].type),
                            size: 14,
                            tint: kCommandMute,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              compactQuest(quests[i]),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: states[i] == ObjectiveState.done
                                    ? kBrassHi
                                    : (states[i] == ObjectiveState.violated
                                          ? const Color(0xFFE9A98F)
                                          : kCream),
                                fontFamily: 'RokkittBody',
                                fontSize: 12,
                                height: 15 / 12,
                                fontWeight: FontWeight.w700,
                                decoration: states[i] == ObjectiveState.violated
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
