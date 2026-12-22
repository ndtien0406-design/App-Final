# Đối chiếu đề bài – Topic 25: Bridge-Building Puzzle Game ("Xưởng Cầu")

Mỗi dòng dưới đây nối **yêu cầu của đề → mã thật → test chứng minh → thao tác tự kiểm trên máy**.
Số liệu trong các ví dụ lấy từ chính mã (`Geometry.beamCost`, `Terrain.boltFee`, `Levels.all`),
không phải số ước chừng. Test nằm trong [`test/spec_requirements_test.dart`](../test/spec_requirements_test.dart)
(38 test, mỗi nhóm mang số yêu cầu, ví dụ `REQ-3 từ chối thanh trùng và hiện lý do`).
Chạy riêng: `flutter test test/spec_requirements_test.dart`. Toàn bộ dự án: `flutter test` (479 test xanh), `flutter analyze` sạch (chỉ còn 7 cảnh báo `info` có sẵn trong `test/` và `tool/prof_static.dart`).

Ảnh xem trước dựng bằng test (không phải ảnh máy thật) nằm ở `docs/previews/spec/`; ảnh máy thật do
`tool/run_spec_walkthrough.ps1` chụp vào `tool/screenshots/spec/` (xem mục 6).
Chữ trong ảnh dựng bằng test hiện thành ô vuông vì môi trường test không nạp phông; trên máy thật chữ hiển thị bình thường.

## 1. Bảng tổng hợp

| # | Yêu cầu của đề | Kết quả | Mã thực hiện | Test chứng minh | Tự kiểm trên máy |
|---|---|---|---|---|---|
| G1 | Flutter/Dart, Android + iOS | **ĐẠT** | Thư mục `android/`, `ios/`, `pubspec.yaml` | `REQ-G1 dự án Flutter có thư mục android và ios…` | Máy thật Android đã chạy; iOS cần máy Mac để build |
| G2 | Điều hướng giữa các màn chính | **ĐẠT** | `AppScreen {menu, map, play}`, `GameViewModel.goTo`, `play`; bảng điều khiển `AppPanel` (Cài đặt, Tạm dừng, Bảng kê, Minh chứng, Trình tạo màn, Báo cáo) | `REQ-G2 menu -> bản đồ -> màn chơi -> menu` | Menu → *Chơi* → bản đồ 12 màn → chọn màn → nút Quay lại |
| G3 | **Kiểm tra dữ liệu người dùng nhập** | **ĐẠT** (mới bổ sung) | `lib/core/validation.dart` (`InputRules`, `InputIssue`, `InputRejected`); ô nhập `lib/ui/views/input_fields.dart` (`PaperTextField`); `level_editor.dart`; `menu_screens.dart` (`_ProfileNameField`); kiểm lại ở `Store.saveCustomLevel`, `Store.setProfileName` | 5 test `REQ-G3 …` (tên màn, mô tả/tên cậu thợ/ngân sách/lưới/điểm A–B/xe/số màn, lớp lưu trữ, trình tạo màn, cài đặt) | Menu → Cài đặt → "Tên cậu thợ": gõ 1 ký tự thấy lỗi đỏ, nút *Lưu tên* mờ. *Tạo màn*: xóa tên, gõ 55 ký tự, gõ emoji |
| G4 | Lưu cục bộ (SQLite), khôi phục bản ghi và tùy chọn sau khi khởi động lại | **ĐẠT** | `lib/data/store.dart`, `lib/data/db/sqlite_backend.dart` (12 bảng, `schema.dart`), bảng `settings` | `REQ-G4 schema có đủ bảng, tùy chọn khôi phục…`, `REQ-6 khôi phục sau khởi động lại từ CÙNG file SQLite` | Đổi âm lượng/tên, tắt hẳn app (vuốt khỏi đa nhiệm), mở lại: còn nguyên. Lượt `restore` của script chụp ảnh |
| G5 | Dữ liệu mẫu trên một thiết bị | **ĐẠT** | `Store.loadSampleProfile` (`lib/data/db/sample_profile.dart`: "Cậu thợ Mẫu", 6 màn qua, 12 lượt, 3 bản cầu), `Store.clearProgress` | `REQ-G5 nạp hồ sơ mẫu rồi xóa dữ liệu chơi` | Cài đặt → *Hồ sơ mẫu* → *Nạp dữ liệu mẫu*. **Đừng bấm trên máy đang có tiến trình thật** |
| 1 | ≥ 3 màn, khác điểm đầu/cuối, neo, vật cản, ngân sách | **ĐẠT** (12 màn) | `lib/core/levels.dart` (`Levels.all`), `Level` ở `models.dart` | `REQ-1 có ít nhất 3 màn với điểm đầu/cuối, neo, vật cản, ngân sách khác nhau`, `REQ-1 mỗi màn đều có hai đầu hợp lệ…` | Bản đồ: mở màn 1, 2, 3 và so sánh (số liệu mục 2.1) |
| 2 | Chạm hai neo thêm thanh; chọn thanh để xóa; hoàn tác thao tác gần nhất | **ĐẠT** | `GameViewModel.connect/commitConnect`, `deleteSelection`, `undo`/`redo`; cử chỉ ở `build_overlay.dart` | `REQ-2 nối hai neo thêm thanh, xóa thanh đã chọn, hoàn tác…`, `REQ-2 chạm hai neo trên cảnh thật…` | Chạm neo A rồi chạm điểm kế bên; chạm giữa thanh (sáng lên) → *Xóa phần chọn*; nút *Hoàn tác*/*Làm lại* |
| 3 | Từ chối thanh trùng, độ dài không hỗ trợ, xuyên ô bị chặn **và nêu lý do** | **ĐẠT** | `Geometry.validate` (`lib/core/geometry.dart`) → `PlacementCheck.reason`; `GameViewModel._reject` hiện điện tín; cả chạm-hai-neo lẫn kéo-từ-neo đều qua `_reject` | 6 test `REQ-3 …` (trùng, độ dài, ô bị chặn, vật liệu/neo, mọi lần từ chối có lý do, điện tín khi chạm và khi kéo) | Số liệu mục 2.3; thử từng trường hợp ở màn 1 |
| 4 | Chi phí theo độ dài; tổng và ngân sách còn lại cập nhật sau mỗi thêm/xóa/hoàn tác | **ĐẠT** | `Geometry.beamCost`, `Terrain.boltFee`, `_BudgetPill` ở `play_screen.dart` ("Còn $x" / "Vượt $x") | `REQ-4 chi phí = làm tròn(độ dài × đơn giá) + phí vít neo đất`, `REQ-4 cập nhật tổng chi phí và ngân sách còn lại…`, `REQ-4 HUD Còn và Vượt đổi ngay…` | Quan sát thanh ngân sách phía trên sau mỗi thao tác |
| 5 | Nút Test: kiểm tra đường liên tục trong ngân sách; **tô sáng đường hợp lệ hoặc nêu điều kiện chưa đạt** | **ĐẠT** (mới bổ sung nút *Kiểm tra* tĩnh) | `GameViewModel.checkBridge`, `Rules.evaluate` → `Pathfinding.evaluate` (`TestResult.unmetReason`, `deadEndAnchorIds`, `partialBeamIds`); thẻ `CheckCard` (`play_screen.dart`); vẽ đường sáng và dấu đứt ở `build_overlay.dart::_paintCheck` | `REQ-5 (i) KHÔNG nối liền…`, `(ii) NỐI LIỀN nhưng VƯỢT ngân sách…`, `vừa đứt vừa vượt…`, `(iii) THÀNH CÔNG…`, `chạy thử cầu hợp lệ giữ đường tô sáng cho cảnh 3D`, 2 test giao diện | Chip *Kiểm tra* (khay dưới) hoặc *Chạy thử*; sửa cầu thì dấu sáng biến mất |
| 6 | Lưu bản nháp, màn đã qua, **lời giải chi phí thấp nhất** mỗi màn | **ĐẠT** | `Store.saveDesign` (nháp), `Store.saveProgress` (màn qua, `LevelProgress.lowestCost`), `Store.bestSolution` (chỉ thay khi rẻ hơn), `GameViewModel._flushSave` | `REQ-6 khôi phục sau khởi động lại từ CÙNG file SQLite`, `REQ-6 bản nháp đang xây khôi phục đủ thanh…`, `REQ-6 qua màn bằng GameViewModel: lời giải rẻ nhất giữ lại` | Xây dở, thoát ra menu, tắt hẳn app, mở lại → *Chơi tiếp* |
| 7 | Minh chứng: thiết kế đứt, nối liền nhưng vượt ngân sách, thành công, và kiểm tra chi phí cuối từ **danh sách thanh** | **ĐẠT** | `Level.presetEvidence` (3 thiết kế mỗi màn), `BeamTable` ("Bảng kê vật tư", `report_panel.dart`) với cột Chi phí, Giá thanh, Phụ phí neo và hàng Tổng | `REQ-7 ba thiết kế mẫu…`, `REQ-7 tổng chi phí cuối = tổng cột chi phí của danh sách thanh (mọi màn)`, `REQ-7 Bảng kê vật tư…`, `REQ-7 bảng kê mở được ngay trên màn xây…` | Mục 3 (tái tạo tay); chip *Bảng kê* hoặc bấm vào thanh ngân sách |
| 8 | (Tùy chọn) 3D: xe chạy theo đường đã kiểm chứng; **xoay cầu khi đang chạy** | **ĐẠT** | Cảnh 3D `lib/scene/*` (`QuarrySceneWidget`, `CameraMode`), `GameViewModel.validatedRoute`/`sim`; `_GameSceneLayerState._onScenePointerMove` (app_shell.dart); gợi ý `_RunHint`; nút *Toàn cảnh / Bám xe / Ghế lái* | `REQ-8 xe chạy qua cầu hợp lệ và camera xoay được…`, `REQ-8 "Ghế lái" cố định theo xe…` | Bấm *Chạy thử*, kéo một ngón trên cảnh để xoay, hai ngón để phóng; đổi *Góc nhìn* |

"Mọi chức năng bắt buộc đều chạy được bằng giao diện 2D/chạm tiêu chuẩn": phần 3D chỉ là lớp nền; chạm neo, xóa, hoàn tác, Kiểm tra, Bảng kê đều thao tác trên lớp phủ 2D (`BuildOverlay`) và các chip.

Không còn yêu cầu nào ở trạng thái **THIẾU**. Những chỗ ghi "mới bổ sung" là phần phát hiện thiếu khi rà soát và đã sửa trong lượt này (mục 5).

## 2. Ví dụ tiêu biểu (số liệu thật từ mã)

### 2.1 Ba màn đầu (REQ-1)

| Màn | Điểm đầu A → điểm cuối B | Vật cản | Vật liệu | Ngân sách |
|---|---|---|---|---|
| 1 "Khe Vực Hẹp" | (0,2) → (4,2) | một vùng nước, lưới 5×5 | mặt đường + gỗ | **$1180** (đơn giá mặt đường $100/ô, thanh tối đa 2.3 ô, mốc sao 1180/1060/940) |
| 2 | (0,3) → (5,2) | vực sâu | xem `Levels.all[1]` | **$1270** |
| 3 | (0,2) → (5,2) | vùng nước 4.5×1.5 | có dây cáp | **$1240** |

Ngân sách 12 màn: 1180, 1270, 1240, 1630, 1200, 1320, 1250, 2220, 1160, 1740, 2700, 2230.

### 2.2 Chi phí (REQ-4)

`beamCost = làm tròn(chiều dài × đơn giá)`; mặt đường dùng đơn giá của màn, gỗ 80, thép 150, dây cáp 60, thủy lực 170.
Mỗi đầu thanh cắm xuống đất (neo `t_x_y`) tốn thêm **phí vít neo** `Terrain.boltFee(level) = max(1, làm tròn(đơn giá × 0,3))` = **$30** ở màn 1, tối đa 6 neo đất (`Terrain.maxAnchors`).

* Thanh mặt đường dài 1 ô ở màn 1 = 1 × 100 = **$100**.
* Thanh gỗ chéo 1×1 (dài 1.414) = làm tròn(1.414 × 80) = **$113**; chéo 2×1 (dài 2.236) = **$179**.
* Thanh gỗ từ khớp (0.5, 2.0) xuống neo đất (0, 2.6), dài 0.781 = $62 + $30 phí vít = **$92**.

### 2.3 Lý do từ chối (REQ-3), màn 1

| Thao tác | Mã lỗi | Lý do hiện cho người chơi |
|---|---|---|
| Chạm lại đúng hai neo đã nối | `DUPLICATE_BEAM` | "Đã có thanh ở đây." |
| Mặt đường (0,2)→(3,2) | `LENGTH_EXCEEDED` | "Tối đa 1.2 ô." |
| Gỗ a_0_3→(3,2) | `LENGTH_EXCEEDED` | "Tối đa 2.3 ô." |
| (0,2)→(0.2,2) | `LENGTH_TOO_SHORT` | "Tối thiểu 0.5 ô." |
| Mặt đường (0,2)→(0,1) | `ROAD_TOO_STEEP` | "Dốc quá đứng." |
| Gỗ (1,2)→(0.5,4) | `OBSTACLE_INTERSECTION` | "Vướng địa hình." |
| Gỗ a_0_3→(−1,1) | `OBSTACLE_INTERSECTION` | "Thanh này đâm vào đất, cậu thợ!" |
| Chọn thép khi chưa mở | `MATERIAL_LOCKED` | "Vật liệu chưa mở." |
| Chọn cùng một neo hai lần | `SELF_CONNECTION` | "Chọn hai điểm khác nhau." |
| Màn 5: gỗ (1,2)→(2.5,3.5) | `BOAT_CLEARANCE` | "Chắn luồng tàu." |

## 3. Ba thiết kế minh chứng ở màn 1 (REQ-5, REQ-7), tự tái tạo

Dữ liệu nằm trong `Levels.all.first.presetEvidence`. Nạp nhanh: mở màn 1 → *Tạm dừng* → *Minh chứng* → *Nạp ra bản vẽ*.
Tự dựng tay: chọn vật liệu *Mặt đường* rồi nối các điểm bên dưới (điểm nối `j_X_Y` là khớp tại (X/100, Y/100)).

| Kịch bản | Thanh | Tổng | Còn lại | Nút Kiểm tra / Chạy thử báo |
|---|---|---|---|---|
| **(i) Không nối liền** | 2 thanh mặt đường: `a_0_2 – j_100_200`, `j_100_200 – j_200_200` | $200 | $980 | "Mặt đường chưa nối liền hai bờ." Đầu cụt `j_200_200` đánh dấu đỏ |
| **(ii) Nối liền, vượt ngân sách** | 10 thanh = bản (iii) cộng gỗ `a_0_0 – a_0_2` và `a_4_0 – a_4_2` | **$1304** | **−$124** | "Vượt ngân sách $124." Đường nối hai bờ sáng màu hổ phách |
| **(iii) Thành công** | 8 thanh: 4 mặt đường × $100 (`a_0_2–j_100_200–j_200_200–j_300_200–a_4_2`) + 4 gỗ: `a_0_3–j_100_200` $113, `a_0_3–j_200_200` $179, `a_4_3–j_300_200` $113, `a_4_3–j_200_200` $179 | **$984** | **$196** | "Đường thông suốt: 4 thanh nối hai bờ, $984/$1180, còn $196." Đường sáng xanh |

Kiểm tra chi phí cuối từ danh sách thanh (iii): 4 × 100 + 113 + 179 + 113 + 179 = **984**, đúng bằng tổng ở hàng cuối *Bảng kê vật tư* và bằng ngân sách trừ phần còn lại trên HUD (1180 − 196).
Ở (ii): 984 + hai thanh gỗ có neo đất = 1304; phần đầu bảng kê hiện "Vượt $124" màu đỏ thay cho "Còn".

## 4. Cách nhìn các tính năng chính trên máy

* **Kiểm tra / Test (REQ-5)**: chip *Kiểm tra* ở khay dưới màn xây; thành công thì thẻ "THÔNG CẦU" + đường sáng xanh, giữ cho tới khi thêm/xóa/hoàn tác thanh; thất bại thì thẻ "CHƯA ĐẠT" liệt kê đủ điều kiện (nối liền, ngân sách, kết cấu tới bờ) kèm dấu X đỏ "Đứt ở đây".
* **Bảng kê vật tư (REQ-7)**: chip *Bảng kê* hoặc chạm vào thanh ngân sách. Cột: Điểm nối, Vật liệu, Chiều dài, Giá thanh, Phụ phí neo, Chi phí; hàng cuối "Tổng N thanh". Có sẵn trước khi chạy Test; tổng bằng số trên HUD.
* **Xoay cầu khi chạy (REQ-8)**: khi xe chạy, kéo một ngón để xoay, hai ngón để phóng. Ở chế độ *Ghế lái* kéo ngón sẽ tự về *Toàn cảnh* (có điện tín giải thích) để xoay được; *Bám xe* vẫn xoay được mà không mất theo xe.
* **Lưu trữ (REQ-6, G4)**: SQLite, ghi ngay khi có thay đổi quan trọng (`Store.flush` khi thoát màn, vào nền, qua màn).

## 5. Thay đổi trong lượt rà soát này

1. **Kiểm tra dữ liệu nhập (G3)**: mới `lib/core/validation.dart`, `lib/ui/views/input_fields.dart`. Lỗi giọng Viễn Tây hiện ngay dưới ô nhập (viền đỏ, bộ đếm n/max), nút Lưu bị khóa khi còn lỗi, và `Store` kiểm lại (ném `InputRejected`).
   Quy tắc: tên màn 3–40 ký tự (chữ, số, dấu câu thường; không emoji/ký tự điều khiển; không trùng màn khác), mô tả ≤ 160, tên cậu thợ 2–24, ngân sách $300–4500 bước 50, lưới 5–12 × 5–7, hai đầu cách nhau ≥ 2 ô, ≤ 24 neo đất, tải xe 0.3–3.0, tối đa 12 màn tự tạo. Thêm ô **"Tên cậu thợ"** ở Cài đặt, hiện trong Hồ sơ.
2. **Nút Kiểm tra tĩnh + thẻ kết quả + đường tô sáng ở màn xây** (`checkBridge`, `CheckCard`, `_paintCheck`): trước đây đường xanh chỉ có lúc xe chạy. `TestResult` có thêm `deadEndAnchorIds`, `isAnchored`, `partialBeamIds`; `unmetReason` nay liệt kê **tất cả** điều kiện chưa đạt thay vì chỉ điều kiện đầu tiên (các câu đơn lẻ giữ nguyên chữ).
3. **Bảng kê vật tư**: thêm cột Giá thanh, Phụ phí neo, hàng Tổng, số "Còn lại / Vượt" ở đầu bảng; mở được bằng chip *Bảng kê* và bằng cách chạm thanh ngân sách.
4. **Lý do từ chối không bị che** bởi điện tín hướng dẫn (`showingRejection`), cả khi chạm hai neo lẫn khi kéo từ neo.
5. **Xoay cầu khi chạy**: kéo ngón trong chế độ *Ghế lái* tự chuyển về *Toàn cảnh*; gợi ý 7 giây "Kéo một ngón để xoay cầu…" khi bắt đầu chạy.
6. Test `progression_test` đổi tên màn tự tạo để khỏi trùng tên màn có sẵn (quy tắc mới).

Chưa đụng `lib/scene/*` và `lib/main.dart`.

## 6. Ảnh minh chứng trên máy thật

```powershell
powershell -ExecutionPolicy Bypass -File tool\run_spec_walkthrough.ps1 -Serial <id máy>
```

Chi tiết (hai lượt `build` và `restore`, hồ sơ thử riêng `spec_walkthrough.db`, không đụng tiến trình thật, chế độ dự phòng `-UseScreencap`) ở `tool/README.md`. Danh sách ảnh và mô tả được ghi vào `tool/screenshots/spec/manifest-build.md` và `manifest-restore.md`; mỗi ảnh có số thứ tự, yêu cầu liên quan và mô tả, dùng thẳng cho bảng test trong báo cáo Word.

Ảnh dựng bằng test (offline) đã có sẵn ở `docs/previews/spec/`: `req2_*` (thêm thanh), `req3_*` (từ chối trùng, quá dài), `req4_*` (vượt ngân sách), `req5_i/ii/iii_*` (ba kịch bản), `req7_*` (bảng kê, có phụ phí neo), `req8_*` (xoay khi xe chạy), `reqg3_*` (lỗi nhập).
