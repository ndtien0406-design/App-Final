# Ghi công tài nguyên

Mỗi phiên bản thêm tài nguyên ngoài vào đây (mục riêng cho từng nhóm).

## Xe cộ (`lib/scene/vehicle_models.dart`, `assets/vehicles/`)

* **Đội xe Viễn Tây** (roadster, bán tải, xe thồ mui bạt, xe tải, xe cứu hỏa, đầu máy hơi nước, toa): mô hình tự viết bằng code
  (tam giác sinh thủ tục), không dùng tài nguyên ngoài.
* **Kenney Car Kit 3.1** (`assets/vehicles/*.glb`: pickup, sedan-sports, delivery, truck, firetruck) — © Kenney (www.kenney.nl),
  giấy phép **CC0 1.0** (https://creativecommons.org/publicdomain/zero/1.0/). Nguồn: `assets_dl/kenney_car-kit_3.1/License.txt`.
  Từ đợt này các file GLB không còn được nạp mặc định (`GlbVehicleCache.enabled = false`); giữ lại làm đường lui và vì
  `test/widget_test.dart` còn nạp chúng qua `rootBundle`. Muốn bỏ khỏi gói (~1,7 MB, ~1,2 MB trong APK) xem
  `docs/performance-assets.md` mục "GLB cũ".

## Phông chữ

* **Rokkitt** (`assets/fonts/rokkitt_*.ttf`) — SIL Open Font License 1.1, văn bản kèm theo: `assets/licenses/OFL-Rokkitt.txt`.

## Âm thanh

* Đợt nén lại 2026-12-22 (libvorbis -q 1.0/1.5, giảm mẫu vòng lặp WAV): xem [nguồn âm thanh và giấy phép](AUDIO-CREDITS.md) và
  `docs/performance-assets.md`; nguồn/giấy phép không đổi.
* Xem `docs/audio-api.md` và [bằng chứng giấy phép](audio_license_evidence/) (bằng chứng giấy phép CC0 của Freesound và các gói âm thanh).
