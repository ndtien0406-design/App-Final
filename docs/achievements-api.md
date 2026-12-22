# Cấp bậc, thành tích và thống kê (API cho màn chơi)

Mã nguồn: `lib/data/achievements.dart` (logic), `lib/data/store.dart` (lưu),
`lib/ui/views/progress_screens.dart` (Sổ thành tích, Hồ sơ, điện tín, giấy thăng cấp).

## Mặc định: không cần sửa màn chơi

`main.dart` bọc `AppShell` bằng `AchievementHost`. Host tự:

1. Nghe `GameViewModel`: khi `outcome` mới xuất hiện (xe qua cầu hoặc sập) thì gọi
   `AchievementService.recordRun` (thống kê, kỷ lục ứng suất, chấm huy hiệu).
   Mỗi `Outcome` chỉ được ghi một lần (so sánh theo `identical`).
2. Đếm thanh dầm đã đặt (cộng khi tập id thanh của màn đang chơi tăng, tối đa 12 mỗi lần)
   và thời gian ở màn chơi (chỉ khi `screen == AppScreen.play` và app ở foreground).
3. Hiện **điện tín** nhỏ ở mép trên màn hình, ở mọi màn (kể cả màn chơi), khi mở huy hiệu.
   Điện tín không nhận chạm nên không cản thao tác xây cầu; nhiều huy hiệu xếp hàng,
   mỗi cái ~3,6 giây.
4. Hiện **giấy thăng cấp** có đóng dấu khi người chơi lên cấp mới, nhưng chỉ khi đã
   ra khỏi màn chơi (menu/bản đồ), để không che bảng kết quả.

`play_screen.dart` / `game_view_model.dart` không phải sửa gì.

## API gọi tay (nếu muốn nối rõ ràng từ `play_screen`)

```dart
final service = AchievementService.forStore(game.store); // mỗi Store một dịch vụ

// Khi một lượt thử kết thúc. Trả về danh sách huy hiệu vừa mở.
final fresh = service.recordRun(RunRecord(
  level: game.level,
  passed: outcome.passed,
  cost: outcome.cost,
  beams: game.beams,
  stars: outcome.stars,
  peakStress: outcome.peakStress,   // 1.0 = 100%
  brokenBeams: outcome.broken,
  newRecord: outcome.record,
  firstClear: outcome.passed && !wasCompletedBefore,
  questsDone: {for (final q in outcome.quests) if (q.done) q.quest.id},
));

service.unlocks;            // Stream<AchievementDef>: mỗi lần mở một huy hiệu
service.rank;               // SheriffRank hiện tại
service.rankProgress;       // cấp kế tiếp, số sao còn thiếu, tỷ lệ 0-1
service.pendingPromotion;   // SheriffRank? chưa xem giấy thăng cấp
service.acknowledgePromotion();
service.statuses();         // List<AchievementStatus> (tiến độ, ngày mở, nhãn MỚI)
```

**Đừng gọi tay song song với `AchievementHost` cho cùng một lượt thử**, vì sẽ ghi hai lần.
Nếu muốn tự gọi, bỏ `AchievementHost` khỏi `main.dart` (mất điện tín/giấy thăng cấp) hoặc
chỉ dùng phần hiển thị: `AchievementToast(def:)`, `PromotionCertificate(rank:, onDone:)`.

## Cờ sự kiện trong `Store`

| Khóa SharedPreferences | Ý nghĩa |
| --- | --- |
| `stat_bridges`, `stat_beams`, `stat_spent`, `stat_play`, `stat_runs`, `stat_fails`, `stat_custom` | thống kê cộng dồn (`Store.stats`) |
| `runs_<id>`, `fails_<id>`, `low_stress_<id>` | số lượt thử, số lần sập, ứng suất đỉnh thấp nhất của từng màn |
| `mats_used` | vật liệu đã dùng trong cầu qua được |
| `ach_unlocked` | JSON `{id: epochMs}` huy hiệu đã mở |
| `ach_unseen` | huy hiệu mới mở chưa xem trong Sổ (hiện chấm đỏ ở menu) |
| `rank_seen` | cấp đã được "đóng dấu" cho người chơi; `rank > rank_seen` nghĩa là còn giấy thăng cấp chờ |

Mọi khóa là MỚI, đọc an toàn khi thiếu hoặc sai kiểu. Khóa cũ (`p2_*`, `progress_*`, `quests_*`,
`split_*`, ...) không đổi. Lần đầu mở trên dữ liệu cũ, dịch vụ ghi nhận cấp hiện tại và mở lặng lẽ
các huy hiệu suy ra từ tiến độ cũ (không điện tín, không giấy thăng cấp).

## Cấp bậc (theo tổng sao của các màn chính)

Mốc theo tỷ lệ trên tổng sao tối đa (36 sao với 12 màn): Thợ học việc 0 · Thợ cầu 3 · Quản đốc 9 ·
Cảnh sát trưởng 18 · Huyền thoại 30 · Thần cầu Viễn Tây 36.

## Thêm huy hiệu mới

Thêm một `AchievementDef` vào `buildAchievements` (id duy nhất, `icon` là tên `WesternIconId`,
`measure` trả mức đạt, mở khi `measure >= target`). Dữ liệu cần dùng nằm trong
`ProgressSnapshot` (`run` là lượt vừa chơi, `store`, `stats`, tiến độ các màn).
