# Minh chứng Topic 25 — Xưởng Cầu

Ảnh chụp từ bản Flutter hiện tại trong kiểm thử giao diện ở kích thước màn hình ngang 904 × 407 dp, có nạp phông chữ của game. Kết quả lưu và nạp lại dùng bộ kiểm thử SQLite. Xem [bảng đối chiếu đề bài](../spec-compliance.md) để có các bước tái tạo chi tiết.

## Ba màn đầu

| Màn | Điểm đầu → điểm cuối | Ngân sách | Ảnh |
|---|---|---:|---|
| 1 · Khe Vực Hẹp | (0, 2) → (4, 2) | $1180 | [Màn 1](req1_man_01.png) |
| 2 · Vách Đá Lệch Tầng | (0, 3) → (5, 2) | $1270 | [Màn 2](req1_man_02.png) |
| 3 · Cầu Treo Qua Sông | (0, 2) → (5, 2) | $1240 | [Màn 3](req1_man_03.png) |

## Xây và kiểm tra cầu

- Chạm hai neo để nối thanh, bật Tháo dầm rồi chạm thanh cần xóa, và bấm Hoàn tác để lấy lại thanh. [Nối thanh](req2_them_thanh_cham_hai_neo.png) · [Tháo dầm](req2_thao_dam.png) · [Hoàn tác](req2_hoan_tac.png)
- Lý do từ chối hiện trên màn xây. [Thanh trùng](req3_tu_choi_thanh_trung.png) · [Thanh quá dài](req3_tu_choi_thanh_qua_dai.png)
- Kiểm tra ba thiết kế ở màn 1 với ngân sách $1180.

| Kịch bản | Tổng chi phí | Kết quả |
|---|---:|---|
| Đứt đoạn | $200 | [Mặt đường chưa nối liền hai bờ](req5_i_khong_noi_lien.png) |
| Nối liền, vượt ngân sách | $1304 | [Vượt $124](req5_ii_noi_lien_vuot_ngan_sach.png) |
| Nối liền, trong ngân sách | $984 | [Đường hợp lệ sáng xanh](req5_iii_thanh_cong_duong_to_sang.png) |

Bảng kê của thiết kế đạt có bốn thanh mặt đường giá $100 mỗi thanh, hai thanh gỗ giá $113 mỗi thanh và hai thanh gỗ giá $179 mỗi thanh. Tổng là **4 × $100 + 2 × $113 + 2 × $179 = $984**, còn **$196**. [Bảng kê và hàng Tổng](req7_bang_ke_vat_tu_thanh_cong.png) · [Các thanh cuối danh sách](req7_bang_ke_cac_thanh_cuoi.png)

## Chạy thử và lưu dữ liệu

- Xe chạy theo đường đã kiểm tra. Người chơi kéo để xoay cảnh trong lúc xe chạy. [Trước khi xoay](req8_xe_chay_truoc_khi_xoay.png) · [Sau khi xoay](req8_xoay_cau_khi_xe_dang_chay.png)
- Kiểm thử mở lại cùng tệp SQLite, kiểm tra bản nháp, màn đã qua và phương án thành công có chi phí thấp nhất. [Mã kiểm thử lưu trữ](../../test/spec_requirements_test.dart#L677)
