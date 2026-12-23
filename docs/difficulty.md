# Rà soát độ khó của chiến dịch cũ (12 màn)

Các bảng dưới đây ghi lại phiên bản trước khi bỏ màn 11–12 và đổi màn 6 sang cầu treo cố định. Xem `level-notes.md` cho danh sách hiện tại.

Số liệu sinh bằng `dart run tool/audit_search.dart --iters=5000 --restarts=4 --strict`
(leo đồi có seed, xuất phát từ lời giải mẫu `presetEvidence` và các thiết kế đã tối ưu trong
`balance_test`; chạy ở cấu hình phát hành: neo đất tự do TẮT, lưới 0,05 BẬT, `BuildMode` thường).
"Tối ưu" ở đây là **chi phí thấp nhất tìm được**, không phải tối ưu toàn cục — nên là cận trên
của tối ưu thật. Dữ liệu thô: `docs/difficulty_data_strict.json` (không thanh gãy),
`docs/difficulty_data.json` (cho phép gãy), `test/golden/audit_optima.json` (được
`test/logic_audit_balance_test.dart` kiểm tra lại mỗi lần chạy test).

## Bảng 12 màn

| Màn | Tối ưu (strict) | Mẫu | Ngưỡng 3★ | Ngân sách | Tối ưu/NS | Dư địa 3★ (ngưỡng/tối ưu−1) | Đánh giá |
|---|---|---|---|---|---|---|---|
| 1 | 798 | 984 | 940 | 1180 | 0,68 | **18%** | 3★ quá dễ (V võng + dốc đất) |
| 2 | 985 | 1056 | 1060 | 1270 | 0,78 | 8% | ổn |
| 3 | 1034 | 1108 | 1110 | 1240 | 0,83 | 7% | ổn |
| 4 | 1250 | 1448 | 1270 | 1630 | 0,77 | **1,6%** | 3★ rất sát tối ưu |
| 5 | 1055 | 1108 | 1110 | 1200 | 0,88 | 5% | ổn, NS khít |
| 6 | 886 | 1222 | 1160 | 1320 | 0,67 | **31%** | 3★ quá dễ |
| 7 | 1092 | 1116 | 1120 | 1250 | 0,87 | **2,6%** | 3★ rất sát tối ưu |
| 8 | 1850 | 2056 | 1960 | 2220 | 0,83 | 5,9% | ổn |
| 9 | 1018 | 1056 | 1060 | 1160 | 0,88 | 4% | ổn, NS khít |
| 10 | 1548 | 1634 | 1640 | 1740 | 0,89 | 6% | ổn, NS khít |
| 11 | 2283 | 2554 | 2450 | 2700 | 0,85 | 7,3% | ổn |
| 12 | 1387 | 2008 | 1800 | 2230 | 0,62 | **30%** | 3★ quá dễ |

Mọi màn đều thắng được, không màn nào bất khả: tối ưu/ngân sách trong 0,62–0,89 (ngân sách luôn
> tối ưu ≥ 4%, được test canh `> 1,04`). Mỗi màn tìm được ~700–2300 thiết kế thắng khác nhau;
khoảng 7–10% đột biến hợp lệ của lời giải mẫu vẫn thắng — đủ không gian cho nhiều hướng giải.

Cho phép thanh gãy: chỉ màn 12 khác (1314, thắng nhờ 2 thanh gãy — xem "Thắng khi có thanh gãy"),
màn 8 (1894 nhưng chạy kém hội tụ, không đáng tin).

## Độ vững của lời giải mẫu (xê dịch khớp ±0,25)

Thắng/hợp lệ: L1 32/33, L2 57/57, L3 44/46, L4 24/63, L5 57/57, L6 42/70, L7 15/18, L8 42/46,
L9 42/55, L10 27/42, L11 24/45, L12 28/67. Không có ca "thua oan" nào: mọi lần thua đều có thanh
gãy thật. L4, L6, L10, L11, L12 dễ vỡ nhất khi chỉnh tay → đúng ý đồ "màn khó".
Bỏ bất kỳ thanh không phải mặt đường khỏi lời giải mẫu đều làm thua (mẫu gần tối thiểu), trừ màn 12.

## Thang sao — đề xuất (CHƯA áp dụng, cần chủ dự án quyết)

Mục tiêu: dư địa 3★ khoảng 4–10% ở mọi màn.

| Màn | Hiện tại (3★/2★/1★ = NS) | Đề xuất 3★ | Lý do |
|---|---|---|---|
| 1 | 940 | ~860 | dư địa 18% → ~8% |
| 6 | 1160 | ~1000 | dư địa 31% → ~13% (tối ưu 886 có thể khó tìm bằng tay) |
| 12 | 1800 | ~1600 | dư địa 30% → ~15% |
| 4 | 1270 | giữ, hoặc nâng 1320 | 3★ chỉ hơn tối ưu 20 xu → gần như phải tìm đúng nghiệm |
| 7 | 1120 | giữ, hoặc nâng 1150 | tương tự (28 xu) |

Nếu đổi: cập nhật `levels.dart`, `docs/level-notes.md`, `balance_test`, `audit_optima.json`
(`dart run tool/audit_search.dart --strict`) và `logic_audit_balance_test`.

## Chế độ "Khắt khe" (`collapseScale` 0,45)

- Cả 12 lời giải mẫu đều **thua** ở 0,45; ở 0,7 chỉ L1, L5, L6 còn thắng.
- Chạy tối ưu hóa (`--collapse=0.45 --strict`, 4000×3) từ lời giải mẫu: **không tìm được thiết kế
  thắng không-gãy ở màn nào** (`docs/difficulty_data_collapse0.45.json`). Có thể bất khả trong
  ngân sách, hoặc cần thiết kế rất khác (thanh thép dày + nhiều tam giác) mà leo đồi không tới.
- Nhưng chế độ này cho cùng số sao như chế độ thường → người chơi chọn nó chỉ chịu thiệt.
  Cần quyết: (a) nới `collapseScale` (≈0,7–0,8), (b) thưởng thêm (sao/huy hiệu), hoặc (c) bỏ.

## Đoàn xe (sau khi hỗ trợ cả đoàn)

Chạy lời giải mẫu với đoàn cùng một xe nhân lên: thắng ở mọi màn với ×2, **trừ** L10 (×2, ×3
thua), L11 (×2 thua, ×3 qua nhờ khoảng cách trễ), L12 (×2 thắng nhưng 1 thanh gãy; ×3 thua).
Xe nặng gấp 1,3 làm thua L2, L6, L7, L9, L10, L11, L12 — lời giải mẫu khít với tải một xe.
Màn 11 dạng "tàu" (đầu máy 3,0 + 2 toa 1,2, trễ 2,2 s) thắng được với lời giải mẫu, 0 gãy
(test `logic_audit_sim_test`), nên bật được mà không phải đổi mẫu.

## Thắng khi có thanh gãy

Luật hiện tại: chỉ cần xe tới đích, đường liền và trong ngân sách. Thanh gãy không chặn thắng.
Màn 12 với đoàn 2 xe thắng với `brokenCount = 1`. Test `logic_audit_sim_test` ghim hành vi này.
Có thể yêu cầu `brokenCount == 0` để thắng, hoặc trừ sao — chưa áp dụng.
