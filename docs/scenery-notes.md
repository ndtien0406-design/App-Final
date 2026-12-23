# Cảnh quan của chiến dịch

Cả 10 màn trong game dùng cảnh ban ngày. Giờ chiếu sáng lấy từ cấu hình của từng màn và giới hạn trong khoảng 07:00–16:00. Cảnh 2D và 3D dùng cùng cấu hình ánh sáng.

| File | Vai trò |
|---|---|
| `scenery.dart` | Bố trí cây, cỏ, động vật và lốc bụi. `SceneCache` giữ dữ liệu để dùng lại khi vẽ. |
| `scenery_meshes.dart` | Mesh cho cây, động vật và tàu buồm ở thử thách qua luồng tàu. |
| `scene_style.dart` | Bảng màu theo vùng và nền trời sáng. |
| `terrain_gen.dart` | Dựng địa hình, hai bờ cầu và vùng đã có vật cản để cảnh quan tránh. |
| `western_scene.dart` | Đạo cụ theo màn, gồm chuồng, lều, xe ngựa và trạm mỏ. |
| `sky_postfx.dart`, `side_view.dart` | Phông xa theo vùng, mặt nước và phản chiếu. |
| `effects.dart` | Bụi bánh xe, nước bắn và mảnh vỡ. |
| `quarry_scene.dart` | Nối cấu hình ánh sáng, cảnh quan và âm thanh nền. |

Số cụm cây và cỏ được vẽ theo mức đồ họa. Lốc bụi được vẽ ở mức Vừa và Cao. Phép thử dựng cảnh trực tiếp có thể truyền giờ và thời tiết riêng để kiểm tra bộ vẽ.

Có thể xuất ảnh kiểm tra bằng `flutter test test/scenery_preview_test.dart --dart-define=XC_SHOTS=true`.
