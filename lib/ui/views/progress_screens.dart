// Lớp tiến trình: Sổ thành tích, Hồ sơ, giấy thăng cấp và điện tín mở huy hiệu.
// Tất cả dùng bộ giao diện Viễn Tây (giấy da, đinh, tem, huy hiệu đồng) và
// không có đường kẻ ngang; mọi nút bấm cao tối thiểu 48dp.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../../core/api.dart';
import '../../data/achievements.dart';
import '../../data/audio_service.dart';
import '../../data/store.dart';
import '../theme/western_hud_widgets.dart';
import '../theme/western_theme.dart';
import '../view_models/game_view_model.dart';

// ---------------------------------------------------------------------------
// Định dạng
// ---------------------------------------------------------------------------

String formatMoney(int v) {
  final s = v.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '${v < 0 ? '-' : ''}\$$b';
}

String formatDuration(int seconds) {
  if (seconds < 60) return '$seconds giây';
  final m = seconds ~/ 60;
  if (m < 60) return '$m phút';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0
      ? '$h giờ'
      : '$h giờ ${rest.toString().padLeft(2, '0')} phút';
}

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String formatStress(double v) => '${(v * 100).round()}%';

WesternIconId achievementIcon(AchievementDef d) {
  for (final i in WesternIconId.values) {
    if (i.name == d.icon) return i;
  }
  return WesternIconId.emojiEvents;
}

MedalTier medalTier(AchievementTier t) => switch (t) {
  AchievementTier.bronze => MedalTier.bronze,
  AchievementTier.silver => MedalTier.silver,
  AchievementTier.gold => MedalTier.gold,
};

// ---------------------------------------------------------------------------
// Chip cấp bậc (menu chính, bản đồ)
// ---------------------------------------------------------------------------

/// Huy hiệu + tên cấp. Nếu có [onTap] thì là một nút bấm (cao ≥ 48dp).
class RankChip extends StatelessWidget {
  const RankChip({
    super.key,
    required this.service,
    this.onTap,
    this.badgeSize = 34.0,
    this.dark = true,
    this.showProgress = true,
  });

  final AchievementService service;
  final VoidCallback? onTap;
  final double badgeSize;
  final bool dark;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final p = service.rankProgress;
    final ink = dark ? kCream : kInk;
    final body = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        RankBadge(rank: p.rank.index, size: badgeSize),
        const SizedBox(width: Space.s),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.rank.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: dark ? kActionGold : kInk,
                  fontFamily: 'RokkittSlab',
                  fontSize: 15,
                  height: 1.15,
                ),
              ),
              if (showProgress) ...[
                const SizedBox(height: 3),
                SizedBox(
                  width: 96,
                  child: WesternProgress(
                    fraction: p.fraction,
                    track: dark
                        ? const Color(0x66000000)
                        : const Color(0x33000000),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  p.next == null
                      ? 'Cấp cao nhất'
                      : 'Còn ${p.starsToNext} sao tới ${p.next!.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.78),
                    fontFamily: 'RokkittBody',
                    fontSize: 11,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      label: 'Cấp bậc: ${p.rank.name}. Mở hồ sơ',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          UiSound.tap();
          onTap!();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kTouch),
          child: Center(child: body),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Khung chứa Sổ thành tích / Hồ sơ
// ---------------------------------------------------------------------------

enum ProgressSection { ledger, profile }

/// Lớp phủ toàn màn: Sổ thành tích hoặc Hồ sơ, chuyển qua lại được.
class ProgressOverlay extends StatelessWidget {
  const ProgressOverlay({
    super.key,
    required this.game,
    required this.section,
    required this.onSection,
    required this.onClose,
  });

  final GameViewModel game;
  final ProgressSection section;
  final ValueChanged<ProgressSection> onSection;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final service = AchievementService.forStore(game.store);
    return LayoutBuilder(
      builder: (context, cons) {
        final w = math.min(cons.maxWidth - 24, 900.0);
        final h = math.max(200.0, cons.maxHeight - 28);
        return WesternScrim(
          onDismiss: onClose,
          child: SizedBox(
            width: w,
            height: h,
            child: switch (section) {
              ProgressSection.ledger => LedgerBook(
                service: service,
                onClose: onClose,
                onProfile: () => onSection(ProgressSection.profile),
              ),
              ProgressSection.profile => ProfileBook(
                game: game,
                service: service,
                onClose: onClose,
                onLedger: () => onSection(ProgressSection.ledger),
              ),
            },
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Trang trái dùng chung: huy hiệu cấp bậc
// ---------------------------------------------------------------------------

class _RankPage extends StatelessWidget {
  const _RankPage({
    required this.service,
    required this.title,
    required this.children,
  });

  final AchievementService service;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = service.rankProgress;
    return LedgerPage(
      seed: 7,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WesternHeading(
              title,
              size: 21,
              maxLines: 1,
              align: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Center(child: RankBadge(rank: p.rank.index, size: 84)),
            const SizedBox(height: 4),
            WesternHeading(
              p.rank.name,
              color: kStampRed,
              size: 20,
              maxLines: 1,
              align: TextAlign.center,
            ),
            const SizedBox(height: 2),
            Text(
              '${p.stars}/${p.maxStars} sao',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittBody',
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            WesternProgress(
              fraction: p.fraction,
              track: const Color(0x40000000),
            ),
            const SizedBox(height: 4),
            Text(
              p.next == null
                  ? 'Cấp cao nhất miền Tây'
                  : 'Còn ${p.starsToNext} sao tới "${p.next!.name}"',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kMute,
                fontFamily: 'RokkittBody',
                fontSize: 12,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _BookHeaderButtons extends StatelessWidget {
  const _BookHeaderButtons({required this.children, required this.onClose});
  final List<Widget> children;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ...children,
      const Spacer(),
      SquareButton(
        icon: WesternIconId.close,
        label: 'Đóng',
        onClick: onClose,
        skin: SkinKind.leather,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Sổ thành tích
// ---------------------------------------------------------------------------

enum _LedgerFilter { all, unlocked, locked }

class LedgerBook extends StatefulWidget {
  const LedgerBook({
    super.key,
    required this.service,
    required this.onClose,
    required this.onProfile,
  });

  final AchievementService service;
  final VoidCallback onClose;
  final VoidCallback onProfile;

  @override
  State<LedgerBook> createState() => _LedgerBookState();
}

class _LedgerBookState extends State<LedgerBook> {
  _LedgerFilter _filter = _LedgerFilter.all;
  late final List<AchievementStatus> _statuses;

  @override
  void initState() {
    super.initState();
    widget.service.evaluate();
    // Chụp trạng thái lúc mở để nhãn "MỚI" còn hiện suốt phiên xem sổ.
    _statuses = widget.service.statuses();
  }

  @override
  void dispose() {
    // Không báo người nghe ngay giữa lúc cây widget đang bị gỡ.
    final service = widget.service;
    Future<void>.microtask(service.markAllSeen);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final shown = _statuses.where((s) {
      return switch (_filter) {
        _LedgerFilter.all => true,
        _LedgerFilter.unlocked => s.unlocked,
        _LedgerFilter.locked => !s.unlocked,
      };
    }).toList();
    final got = _statuses.where((s) => s.unlocked).length;
    final byTier = {
      for (final t in AchievementTier.values)
        t: _statuses.where((s) => s.unlocked && s.def.tier == t).length,
    };
    final rows = <Widget>[];
    for (final g in AchievementGroup.values) {
      final inGroup = shown.where((s) => s.def.group == g).toList();
      if (inGroup.isEmpty) continue;
      final all = _statuses.where((s) => s.def.group == g);
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: BrassPlate(
              '${g.label.toUpperCase()}  ·  ${all.where((s) => s.unlocked).length}/${all.length}',
            ),
          ),
        ),
      );
      for (final s in inGroup) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AchievementTile(status: s),
          ),
        );
      }
    }
    if (rows.isEmpty) {
      rows.add(
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: WesternLabel(
              'Chưa có huy hiệu nào ở mục này.',
              color: kMute,
              size: 15,
              bold: true,
            ),
          ),
        ),
      );
    }

    return LeatherLedger(
      left: _RankPage(
        service: service,
        title: 'Sổ thành tích',
        children: [
          Center(
            child: Text(
              '$got/${_statuses.length} huy hiệu',
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittSlab',
                fontSize: 18,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final t in AchievementTier.values) ...[
                AchievementMedallion(
                  icon: WesternIconId.check,
                  tier: medalTier(t),
                  unlocked: true,
                  size: 24,
                ),
                const SizedBox(width: 3),
                Text(
                  '${byTier[t]}',
                  style: const TextStyle(
                    color: kInk,
                    fontFamily: 'RokkittBody',
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 10),
              ],
            ],
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            text: 'Hồ sơ',
            icon: WesternIconId.barChart,
            onClick: widget.onProfile,
          ),
        ],
      ),
      right: LedgerPage(
        seed: 5,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BookHeaderButtons(
              onClose: widget.onClose,
              children: [
                for (final f in _LedgerFilter.values) ...[
                  WesternChip(
                    text: switch (f) {
                      _LedgerFilter.all => 'Tất cả',
                      _LedgerFilter.unlocked => 'Đã mở',
                      _LedgerFilter.locked => 'Chưa mở',
                    },
                    selected: _filter == f,
                    onClick: () => setState(() => _filter = f),
                  ),
                  const SizedBox(width: Space.s),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Expanded(
              // Danh sách 35+ huy hiệu: chỉ dựng dòng đang hiện, mỗi dòng một
              // lớp vẽ riêng để cuộn không vẽ lại các huy chương.
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 10),
                itemCount: rows.length,
                itemBuilder: (context, i) => RepaintBoundary(child: rows[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Một dòng huy hiệu: huy chương, tên, mô tả, điều kiện, trạng thái.
class AchievementTile extends StatelessWidget {
  const AchievementTile({super.key, required this.status});
  final AchievementStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final d = s.def;
    final on = s.unlocked;
    return Semantics(
      label:
          '${d.name}. ${d.description}. Điều kiện: ${d.condition}. '
          '${on ? 'Đã mở' : 'Chưa mở'}',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF8EED2) : const Color(0x26000000),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: on
                ? kBrassLo.withValues(alpha: 0.55)
                : const Color(0x336B4724),
            width: 1.2,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            children: [
              AchievementMedallion(
                icon: achievementIcon(d),
                tier: medalTier(d.tier),
                unlocked: on,
                size: 54,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      d.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? kInk : kMute,
                        fontFamily: 'RokkittSlab',
                        fontSize: 16,
                        height: 1.2,
                      ),
                    ),
                    Text(
                      d.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kMute,
                        fontFamily: 'RokkittBody',
                        fontStyle: FontStyle.italic,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Điều kiện: ${d.condition}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? kInk : kBurn,
                        fontFamily: 'RokkittBody',
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(width: 92, child: _TileStatus(status: s)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TileStatus extends StatelessWidget {
  const _TileStatus({required this.status});
  final AchievementStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    if (s.unlocked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.isNew)
            const Padding(
              padding: EdgeInsets.only(bottom: 3),
              child: BountyStamp(text: 'MỚI', fontSize: 12, angle: -0.1),
            ),
          Transform.rotate(
            angle: -0.12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: kStampRed, width: 1.8),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                child: Text(
                  'ĐÃ MỞ',
                  style: TextStyle(
                    color: kStampRed,
                    fontFamily: 'RokkittSlab',
                    fontSize: 13,
                    letterSpacing: 1,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            formatDate(s.unlockedAt!),
            style: const TextStyle(
              color: kMute,
              fontFamily: 'RokkittBody',
              fontSize: 11,
              height: 1.2,
            ),
          ),
        ],
      );
    }
    if (s.def.counted) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${_short(s.progress)}/${_short(s.def.target)}',
            style: const TextStyle(
              color: kInk,
              fontFamily: 'RokkittBody',
              fontWeight: FontWeight.w700,
              fontSize: 14,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          WesternProgress(fraction: s.fraction, track: const Color(0x40000000)),
        ],
      );
    }
    return const Text(
      'CHƯA MỞ',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: kMute,
        fontFamily: 'RokkittSlab',
        fontSize: 12,
        letterSpacing: 1.5,
      ),
    );
  }

  static String _short(int v) {
    if (v >= 3600 && v % 3600 == 0) return '${v ~/ 3600}h';
    if (v >= 10000) return '${(v / 1000).round()}k';
    return '$v';
  }
}

// ---------------------------------------------------------------------------
// Hồ sơ
// ---------------------------------------------------------------------------

class ProfileBook extends StatelessWidget {
  const ProfileBook({
    super.key,
    required this.game,
    required this.service,
    required this.onClose,
    required this.onLedger,
  });

  final GameViewModel game;
  final AchievementService service;
  final VoidCallback onClose;
  final VoidCallback onLedger;

  @override
  Widget build(BuildContext context) {
    final store = game.store;
    final stats = store.stats;
    final snap = service.snapshot();
    final levels = Levels.all;
    final tiles = <(String, String, WesternIconId)>[
      ('Cầu đã xây', '${stats.bridgesBuilt}', WesternIconId.build),
      ('Thanh đã đặt', '${stats.beamsPlaced}', WesternIconId.straighten),
      ('Tiền đã tiêu', formatMoney(stats.moneySpent), WesternIconId.inventory2),
      (
        'Thời gian chơi',
        formatDuration(stats.playSeconds),
        WesternIconId.timer,
      ),
      (
        'Mục tiêu phụ',
        '${snap.questsDone}/${snap.questsTotal}',
        WesternIconId.checkCircle,
      ),
      ('Cầu đã sập', '${stats.failures}', WesternIconId.warning),
    ];

    return LeatherLedger(
      left: _RankPage(
        service: service,
        title: 'Hồ sơ',
        children: [
          if (store.profileName case final name?) ...[
            Center(
              child: Text(
                name,
                key: const ValueKey<String>('profile-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kInk,
                  fontFamily: 'RokkittSlab',
                  fontSize: 17,
                ),
              ),
            ),
            const SizedBox(height: 2),
          ],
          Center(
            child: Text(
              'Qua ${snap.levelsDone}/${levels.length} màn',
              style: const TextStyle(
                color: kInk,
                fontFamily: 'RokkittBody',
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            text: 'Thành tích',
            icon: WesternIconId.emojiEvents,
            trailing: '${service.unlockedCount}/${service.total}',
            onClick: onLedger,
          ),
        ],
      ),
      right: LedgerPage(
        seed: 9,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BookHeaderButtons(
              onClose: onClose,
              children: const [
                Expanded(
                  child: WesternHeading(
                    'Hồ sơ cảnh sát trưởng',
                    size: 21,
                    maxLines: 1,
                  ),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 10, top: 2),
                children: [
                  LayoutBuilder(
                    builder: (context, cons) {
                      const gap = 8.0;
                      final w = (cons.maxWidth - gap * 2) / 3;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final t in tiles)
                            SizedBox(
                              width: w,
                              child: _StatTile(
                                label: t.$1,
                                value: t.$2,
                                icon: t.$3,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: BrassPlate('KỶ LỤC TỪNG MÀN'),
                    ),
                  ),
                  const _RecordHeader(),
                  for (var i = 0; i < levels.length; i++)
                    _RecordRow(store: store, level: levels[i], zebra: i.isEven),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label;
  final String value;
  final WesternIconId icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFF8EED2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kBrassLo.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
        child: Row(
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: kLeather,
              ),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: WesternIcon(icon: icon, size: 18, tint: kBrassHi),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      maxLines: 1,
                      style: const TextStyle(
                        color: kInk,
                        fontFamily: 'RokkittSlab',
                        fontSize: 19,
                        height: 1.15,
                      ),
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kMute,
                      fontFamily: 'RokkittBody',
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _kRecCols = [34.0, 62.0, 86.0, 76.0];

class _RecordHeader extends StatelessWidget {
  const _RecordHeader();

  Widget _h(String t, double w, {TextAlign a = TextAlign.center}) => SizedBox(
    width: w,
    child: Text(
      t,
      textAlign: a,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: kMute,
        fontFamily: 'RokkittBody',
        fontWeight: FontWeight.w700,
        fontSize: 11,
        letterSpacing: 0.6,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    child: Row(
      children: [
        _h('MÀN', _kRecCols[0]),
        const SizedBox(width: 6),
        Expanded(child: _h('TÊN', 40, a: TextAlign.left)),
        _h('SAO', _kRecCols[1]),
        _h('CHI PHÍ THẤP', _kRecCols[2]),
        _h('ỨNG SUẤT', _kRecCols[3]),
      ],
    ),
  );
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.store,
    required this.level,
    required this.zebra,
  });
  final Store store;
  final Level level;
  final bool zebra;

  @override
  Widget build(BuildContext context) {
    final p = store.progress(level.id);
    final stress = store.lowestStress(level.id);
    final done = p.isCompleted;
    TextStyle cell({bool strong = false}) => TextStyle(
      color: done ? kInk : kMute.withValues(alpha: 0.7),
      fontFamily: 'RokkittBody',
      fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
      fontSize: 13,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: zebra ? const Color(0x1A6B4724) : const Color(0x00000000),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: _kRecCols[0],
              child: Text(
                '${level.id}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kStampRed,
                  fontFamily: 'RokkittSlab',
                  fontSize: 16,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                level.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: cell(strong: true),
              ),
            ),
            SizedBox(
              width: _kRecCols[1],
              child: Center(
                child: StarsRow(
                  count: p.starsEarned,
                  size: 16,
                  empty: const Color(0x403B2A1E),
                ),
              ),
            ),
            SizedBox(
              width: _kRecCols[2],
              child: Text(
                done && p.lowestCost != null ? formatMoney(p.lowestCost!) : '-',
                textAlign: TextAlign.center,
                style: cell(),
              ),
            ),
            SizedBox(
              width: _kRecCols[3],
              child: Text(
                stress != null ? formatStress(stress) : '-',
                textAlign: TextAlign.center,
                style: cell(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Điện tín mở huy hiệu
// ---------------------------------------------------------------------------

/// Dải điện tín nhỏ báo huy hiệu mới. Không nhận chạm (không cản màn chơi).
class AchievementToast extends StatelessWidget {
  const AchievementToast({super.key, required this.def});
  final AchievementDef def;

  @override
  Widget build(BuildContext context) {
    return TelegramPaper(
      tag: 'ĐIỆN TÍN',
      maxWidth: 420,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AchievementMedallion(
            icon: achievementIcon(def),
            tier: medalTier(def.tier),
            unlocked: true,
            size: 34,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'HUY HIỆU MỚI',
                  maxLines: 1,
                  style: TextStyle(
                    color: kStampRed,
                    fontFamily: 'RokkittSlab',
                    fontSize: 10,
                    letterSpacing: 1.4,
                    height: 1.15,
                  ),
                ),
                Text(
                  '${def.name.toUpperCase()}. STOP',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kInk,
                    fontFamily: 'RokkittBody',
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    letterSpacing: 0.8,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Giấy thăng cấp
// ---------------------------------------------------------------------------

/// Tờ giấy bổ nhiệm: lên cấp mới thì đóng dấu đỏ lên huy hiệu.
class PromotionCertificate extends StatelessWidget {
  const PromotionCertificate({
    super.key,
    required this.rank,
    required this.onDone,
  });

  final SheriffRank rank;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return WesternScrim(
      opacity: 0.92,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            AgedPaperBox(
              seed: 11,
              scorch: false,
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'GIẤY BỔ NHIỆM',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: kMute,
                      fontFamily: 'RokkittSlab',
                      fontSize: 13,
                      letterSpacing: 5,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const WesternHeading(
                    'THĂNG CẤP!',
                    size: 30,
                    maxLines: 1,
                    align: TextAlign.center,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      RankBadge(rank: rank.index, size: 96),
                      const SizedBox(width: 14),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            WesternHeading(
                              rank.name,
                              color: kStampRed,
                              size: 26,
                              maxLines: 2,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              rank.blurb,
                              style: const TextStyle(
                                color: kInk,
                                fontFamily: 'RokkittBody',
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: SizedBox(
                      width: 220,
                      child: PrimaryButton(
                        text: 'Nhận huy hiệu',
                        icon: WesternIconId.check,
                        onClick: onDone,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 6,
              top: 36,
              child: StampDrop(
                delay: const Duration(milliseconds: 450),
                tilt: -14,
                child: BountyStamp(
                  text: 'ĐÃ PHÊ DUYỆT',
                  fontSize: 19,
                  angle: -0.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Host: nối dịch vụ thành tích vào ván chơi mà không đụng màn chơi
// ---------------------------------------------------------------------------

/// Bọc quanh AppShell (trong main.dart). Làm 4 việc:
///  1. Bắt kết quả mỗi lượt thử từ [GameViewModel.outcome] và gọi
///     [AchievementService.recordRun].
///  2. Đếm thanh đặt và thời gian ở màn chơi.
///  3. Hiện điện tín khi mở huy hiệu (ở mọi màn).
///  4. Hiện giấy thăng cấp khi người chơi quay ra menu/bản đồ.
class AchievementHost extends StatefulWidget {
  const AchievementHost({
    super.key,
    required this.game,
    required this.child,
    this.tickSeconds = 5,
  });

  final GameViewModel game;
  final Widget child;

  /// Chu kỳ đếm thời gian chơi (giây); đặt nhỏ trong test.
  final int tickSeconds;

  @override
  State<AchievementHost> createState() => _AchievementHostState();
}

class _AchievementHostState extends State<AchievementHost>
    with WidgetsBindingObserver {
  late final AchievementService _service = AchievementService.forStore(
    widget.game.store,
  );
  StreamSubscription<AchievementDef>? _sub;
  Timer? _clock;
  Timer? _toastTimer;
  final List<AchievementDef> _queue = [];
  AchievementDef? _toast;

  Outcome? _lastOutcome;
  AppScreen? _screen;
  int? _levelId;
  Set<int> _completedBefore = {};
  List<Beam>? _beamsRef;
  Set<String> _beamIds = {};
  int _customCount = 0;
  int _pendingSeconds = 0;
  bool _foreground = true;

  GameViewModel get _game => widget.game;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sub = _service.unlocks.listen(_enqueue);
    _service.addListener(_rebuild);
    _game.addListener(_onGame);
    _customCount = _game.customLevels.length;
    _refreshBaseline();
    _clock = Timer.periodic(Duration(seconds: widget.tickSeconds), (_) {
      if (_foreground && _game.screen == AppScreen.play) {
        _pendingSeconds += widget.tickSeconds;
        if (_pendingSeconds >= 30) _flushTime();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushTime();
    _clock?.cancel();
    _toastTimer?.cancel();
    _sub?.cancel();
    _service.removeListener(_rebuild);
    _game.removeListener(_onGame);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _flushTime();
  }

  void _flushTime() {
    if (_pendingSeconds <= 0) return;
    _service.addPlayTime(_pendingSeconds);
    _pendingSeconds = 0;
    _service.evaluate();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _refreshBaseline() {
    _completedBefore = {
      for (final l in _service.levels)
        if (_game.store.progress(l.id).isCompleted) l.id,
    };
  }

  void _onGame() {
    // Mỗi bước mô phỏng chỉ đổi khung hình; không có gì để theo dõi ở đây.
    if (_game.sim != null &&
        _game.screen == _screen &&
        _game.outcome == null &&
        identical(_game.beams, _beamsRef)) {
      return;
    }
    final screen = _game.screen;
    final levelId = _game.level.id;
    if (screen != _screen || levelId != _levelId) {
      _screen = screen;
      _levelId = levelId;
      _refreshBaseline();
      _beamsRef = null;
      _beamIds = screen == AppScreen.play
          ? _game.beams.map((b) => b.id).toSet()
          : {};
      _beamsRef = _game.beams;
    }
    final outcome = _game.outcome;
    if (outcome != null && !identical(outcome, _lastOutcome)) {
      _lastOutcome = outcome;
      _recordOutcome(outcome);
      return;
    }
    if (screen == AppScreen.play && outcome == null) {
      final beams = _game.beams;
      if (!identical(beams, _beamsRef)) {
        _beamsRef = beams;
        final ids = beams.map((b) => b.id).toSet();
        final added = ids.difference(_beamIds).length;
        _beamIds = ids;
        if (added > 0) _service.addBeamsPlaced(math.min(added, 12));
      }
    }
    final customs = _game.customLevels.length;
    if (customs != _customCount) {
      _customCount = customs;
      _service.evaluate();
    }
    // Giấy thăng cấp chờ người chơi quay ra khỏi màn chơi.
    if (_service.pendingPromotion != null && screen != AppScreen.play) {
      _rebuild();
    }
  }

  void _recordOutcome(Outcome o) {
    final level = _game.level;
    final run = RunRecord(
      level: level,
      passed: o.passed,
      cost: o.cost,
      beams: List<Beam>.of(_game.beams),
      stars: o.stars,
      peakStress: o.peakStress,
      brokenBeams: o.broken,
      newRecord: o.record,
      firstClear: o.passed && !_completedBefore.contains(level.id),
      questsDone: {
        for (final q in o.quests)
          if (q.done) q.quest.id,
      },
    );
    _service.recordRun(run);
    _refreshBaseline();
  }

  void _enqueue(AchievementDef def) {
    _queue.add(def);
    _nextToast();
  }

  void _nextToast() {
    if (_toast != null || _queue.isEmpty || !mounted) return;
    setState(() => _toast = _queue.removeAt(0));
    _toastTimer = Timer(const Duration(milliseconds: 3600), () {
      if (!mounted) return;
      setState(() => _toast = null);
      _toastTimer = Timer(const Duration(milliseconds: 350), _nextToast);
    });
  }

  @override
  Widget build(BuildContext context) {
    final promo = _service.pendingPromotion;
    final showPromo =
        promo != null &&
        _game.screen != AppScreen.play &&
        _game.levelEntry == null;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_toast != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: IgnorePointer(
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(_toast!.id),
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      builder: (context, t, child) => Opacity(
                        opacity: t.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, (1 - t) * -24),
                          child: child,
                        ),
                      ),
                      child: AchievementToast(def: _toast!),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (showPromo)
          Positioned.fill(
            child: PromotionCertificate(
              rank: promo,
              onDone: () {
                UiSound.confirm();
                _service.acknowledgePromotion();
              },
            ),
          ),
      ],
    );
  }
}
