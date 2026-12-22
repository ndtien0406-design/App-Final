# Bản trộn âm thanh theo thời tiết (mưa / bão)

Cập nhật 2026-12-22 (phiên `audio-western`). Mục tiêu: màn **mưa và bão hết "loạn"** — ít lớp hơn, mỗi lớp có chỗ riêng trong phổ tần, sấm thưa và không chồng, xe/cầu kêu vẫn nghe rõ khi chạy thử.
Đo bằng bộ công cụ ngoại tuyến (không cần máy thật): `test/audio_mix_probe_test.dart` (chạy `MusicService` thật với player giả, xuất JSON mọi player đang phát + âm lượng) → `tool/audio/mix_analyze.py` (dựng lại tín hiệu 48 kHz, đo LUFS K-weighted, đỉnh, độ "chen" phổ, tỉ lệ xe/nền) và `tool/audio/asset_profile.py` (phổ từng file, chu kỳ lặp).

```powershell
$env:XC_AUDIO_PROBE="build/mix_after.json"; flutter test test/audio_mix_probe_test.dart
python -X utf8 tool/audio/mix_analyze.py build/mix_after.json after
```

## 1. Chẩn đoán (trước khi sửa)

Mọi số ở âm lượng nhạc mặc định 0,7. "LUFS" là K-weighted toàn đoạn (không gating).

| Lớp / hiện tượng | Phát hiện | Hậu quả |
|---|---|---|
| Số lớp cùng lúc | mưa 5 lớp nền + nhạc (`desert, windLow, birds, stream, rain`); bão 5 lớp (`desert, windLow, stream, windHigh, rain`), bão đêm 6; thêm vòng lặp xe/lăn/căng thẳng khi chạy = 9–10 player | 4–5 lớp ồn cùng dải 250 Hz–4 kHz ⇒ "bùn" |
| `amb_rain` | sáng gắt (1–4 kHz ở −7/−3 dB tương đối); **lặp đúng chu kỳ 6,6 s** (tương quan đường bao 0,71 — file 31 s = 5 × vòng 6,8 s) | nghe như nhịp "xoẹt xoẹt" đều đặn |
| `amb_stream` | lặp 6,8 s (tương quan 0,56) | như trên |
| `amb_desert` (nền) | siêu trầm 20–60 Hz ở −3 dB tương đối | ù/rung loa, ăn headroom |
| `amb_wind_high` | dồn ở 250–500 Hz ("ùùù" liên tục), không có nhịp lên/xuống | đục, đơn điệu |
| `thunder_1..4` | 20–60 Hz ở −3 dB (sub nặng), không có dải giữa/cao, RMS −15,5 dB cho cả 4, chỉ 1 sample stereo-mono | sấm "ục" đục, chìm vào mưa |
| Mưa | **chim vẫn phát khi mưa** (birds 0,26), dế đêm trộn với mưa (rain_night: night 0,40) | lẫn tiếng |
| Bão | nhạc guitar chỉ bị hạ 0,55 trong 2,6 s mỗi tiếng sấm, còn lại giữ nguyên mức | nhạc + 5 lớp ồn tranh nhau |
| Sấm (code) | scene gọi `AudioService.thunder` ở **mỗi cạnh lên** của `flash>0,3`: 2 đỉnh/chu kỳ sét + nguồn sét thứ hai (`AmbientLife`) ⇒ 2–4 lần/19 s; limiter `(2, 300 ms)` cho phép 2 sấm chồng; trễ chỉ `d·2,2 s` (không có khoảng cách tối thiểu) | sấm dày, chồng lên nhau |
| Tương quan xe/nền | xe (engine+roll) **thấp hơn nền 8–9,5 dB mọi thời tiết** (kể cả ngày) | động cơ gần như không nghe thấy khi chạy thử; tiếng kẽo kẹt (RMS −26 × gain 0,3–0,95) cũng chìm |
| Độ to tổng | −23,9 LUFS (ngày) … −21,6 (bão): bão to hơn ngày +2 LU; đỉnh bão −4,5 dBFS | nhảy mức khi đổi thời tiết |
| Chuyển thời tiết | fade 2,6 s, đường cong sin (tăng vọt ở mức thấp) | nghe thấy "bật" lớp mới |

### Bảng "trước"

| kịch bản | player | nền | nhạc | LUFS tổng | nền | nhạc | xe/cầu | đỉnh dBFS | xe − nền (dB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ngày / dựng | 5 | 4 | 1 | −23,8 | −29,1 | −25,3 | — | −10,0 | — |
| ngày / chạy | 8 | 4 | 2 | −23,6 | −29,1 | −25,8 | −32,5 | −10,3 | −8,4 |
| đêm / dựng | 5 | 4 | 1 | −24,2 | −29,4 | −25,8 | — | −7,5 | — |
| mưa / dựng | 6 | 5 | 1 | −23,2 | −27,2 | −25,3 | — | −9,9 | — |
| mưa / chạy | 9 | 5 | 2 | −22,9 | −27,2 | −25,8 | −32,5 | −10,5 | −8,2 |
| mưa đêm / dựng | 6 | 5 | 1 | −23,5 | −27,5 | −25,8 | — | −10,7 | — |
| bão / dựng | 6 | 5 | 1 | **−21,8** | −24,3 | −25,3 | — | **−4,5** | — |
| bão / chạy | 9 | 5 | 2 | −21,6 | −24,2 | −25,9 | −32,5 | −5,4 | **−9,5** |
| bão đêm / dựng | 7 | 6 | 1 | −22,0 | −24,4 | −25,8 | — | −4,9 | — |
| bão đêm / chạy | 10 | 6 | 2 | −21,7 | −24,4 | −25,9 | −32,5 | −5,2 | −9,4 |

## 2. Thiết kế mới

### 2.1 Phân chia phổ tần (mỗi lớp một "chỗ")

| Lớp | Dải (−6 dB) | Nội dung | Ghi chú |
|---|---|---|---|
| `rain` (mưa nhẹ) | 200 Hz – 4,3 kHz | mưa rơi trên đá/cát + giọt tự tổng hợp thưa (~26 tick/s, ~3,5 "tõm"/s) | ghép ngẫu nhiên đoạn 1,8–3,4 s ⇒ **hết chu kỳ lặp** (tương quan 0,11) |
| `rainHeavy` (mưa bão) | 110 Hz – 5,6 kHz | mưa dày, thêm thân 350–1100 Hz, không giọt | file mới `amb_rain_heavy.ogg`, kênh đảo, seed khác |
| `windHigh` | 120 Hz – 3,5 kHz | gió hẻm núi, 2 dải: dải thấp 120–700 Hz gần như đều, dải trên 700–3500 Hz **nướng nhịp giật 3 + 5 chu kỳ/vòng** (≈ 6–12 s) | lên/xuống chậm, không "flicker" |
| `windLow` | 70 Hz – 2,8 kHz | gió xa, nhịp nhẹ 2 chu kỳ/vòng | |
| `bed` (sa mạc) | > 80 Hz | nền gió + dế nhẹ | bỏ siêu trầm, chỉ ban ngày/đêm quang |
| `night` | 450 Hz – 12 kHz | dế/côn trùng | chỉ trời quang; không bao giờ cùng mưa |
| `stream` | 120 Hz – 6 kHz | suối | ghép ngẫu nhiên, hết lặp 6,8 s; trong mưa/bão **chỉ khi gần nước** (biome river/alpine hoặc `water` ≥ 0,45 — Màn 12) |
| sấm `thunder_1..6` | từ 55 Hz | 6 biến thể stereo, quét trái→phải hoặc phải→trái | gần ×2 (có tiếng nổ), vừa ×2, xa ×2 (thuần gầm, đuôi dài 8–10 s); RMS −16 dBFS |

### 2.2 Bảng mức MỘT chỗ — `MusicService.mixDay / mixNight / mixRain / mixStorm` (`lib/data/audio_service.dart`)

Giá trị là gain của player (0..1, trước âm lượng nhạc chủ và duck). Trời quang nội suy `mixNight → mixDay` theo giờ.

| Hàng | bed | windLow | windHigh | night | birds | rain | rainHeavy | stream | nhạc dựng | nhạc chạy | tối đa lớp dựng | tối đa lớp chạy |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `mixDay` | 0,55 | 0,42 | 0,25 (chỉ gió ≥ 0,4) | — | 0,80 | — | — | 0,50 | 1,0 | 1,0 | 4 | 3 |
| `mixNight` | 0,45 | 0,40 | — | 0,60 | — | — | — | 0,45 | 0,80 | 0,90 | 4 | 3 |
| `mixRain` | — | 0,50 | — | — | — | 0,65 | — | 0,30 (chỉ gần nước) | 0,50 | 0,70 | 3 | 2 |
| `mixStorm` | — | — | 0,62 | — | — | — | 0,58 | 0,30 (chỉ gần nước) | 0,12 | 0,30 | 3 | 2 |

* Thứ tự ưu tiên khi vượt ngân sách: `fire > rainHeavy > rain > windHigh > bed > night > birds > windLow > stream`. Menu tối đa 2 lớp; tier `low` tối đa 2, `medium` 3, `high` 4 (lớp lửa tính trong ngân sách).
* Nhạc: hệ số riêng (`musicScale`, trượt 2,5 s) nhân với bus nhạc; thắng/thua/menu luôn 1,0.
* Công thức hệ số phụ (gió, biome, nước) nằm cạnh `_recomputeTargets`; không đổi mục tiêu khi lệch < 0,02 (tránh crossfade vặt).

### 2.3 Bus, duck, chuyển cảnh

* Lớp môi trường dùng biên độ **tuyến tính** (cũ: đường cong sin làm lớp nhỏ to vọt), fade **3,5 s** (đổi thời tiết, WeatherCycle…); nhạc 1,8 s. Thời gian fade tỉ lệ theo mức đích nên mọi lớp mất cùng ≈3,5 s.
* **Duck** chung cho nhạc và nền: sấm (nhạc ×0,5 trong 3 s ⇒ nền ×0,78), cue quan trọng (`breakBeam` 0,5, `whistle/horn` 0,6–0,65, stamp 0,5…), kết quả. Nền chỉ xuống một nửa độ sâu của nhạc, không dưới 0,5.
* **Xe đang chạy** (`SfxService.wheels` → `MusicService.setVehicle`): nền ×(1 − 0,38), nhạc ×(1 − 0,20), trượt 0,7 s; dừng xe/`stopLoops` thì trả lại.
* Xe/cầu to hơn: động cơ `0,90·(0,6…1)` (cũ 0,42), lăn bánh `0,55 + 0,50·tốc độ` (cũ 0,30 + 0,55), kẽo kẹt `0,55 + 0,45·s^1,1` (cũ 0,30 + 0,65·s^1,2).

### 2.4 Sấm

`SfxService.thunder` (một cửa duy nhất, kể cả `autoThunder`):

1. Sau mỗi lần nhận, **khoảng lặng ngẫu nhiên 8–15 s** (`thunderMinGapMs/MaxGapMs`) — các nháy sét trong khoảng đó im lặng; và không bao giờ trước khi tiếng sấm trước kết thúc + 1,5 s. Không bao giờ hai sấm chồng, không "đạp" nhau.
2. Trễ nháy→sấm `0,12 + d·3,2 s`; biến thể: gần (d < 0,3) `thunder_1/2`, vừa `thunder_3/4`, xa (d ≥ 0,65) `thunder_5/6`, không lặp lại biến thể vừa phát; âm lượng `(0,70 + 0,30·k)·(1 − 0,3·d)`; hướng trái/phải nướng sẵn vào file.
3. Hạ nhạc ×0,5 và nền ×0,78 trong 3 s. Im lặng khi công tắc nhạc/nền tắt. Hẹn giờ bằng `Timer` (thay được trong test: `SfxService(timerFactory: …)`), huỷ khi `pause/release`.

## 3. Bảng thời tiết × ngữ cảnh (kết quả, âm lượng nhạc 0,7)

Mức "LUFS lớp" là độ to của riêng lớp đó.

| Thời tiết / ngữ cảnh | Lớp có tiếng (player vol, LUFS lớp) | Nhạc |
|---|---|---|
| **Ngày / dựng** | bed 0,39 (−31,6) · birds 0,56 (−34,9) · stream 0,29 (−33,6) · windLow 0,16 (−38,4) | guitar 0,38 (−25,3) |
| Ngày / chạy | bed 0,24 (−35,7) · birds 0,35 (−39,0) · windLow 0,10 (−42,2) | `play_wasteland` 0,31 (−28,0) · tim đập 0,19 (−41,9) · xe: động cơ 0,66 (−28,9) · lăn 0,75 (−33,0) |
| **Đêm / dựng** | night 0,42 (−32,4) · bed 0,32 (−33,3) · stream 0,26 (−34,5) · windLow 0,15 (−38,8) | guitar 0,31 (−27,3) |
| Đêm / chạy | night 0,26 (−36,4) · bed 0,20 (−37,5) · windLow 0,10 (−42,7) | wasteland 0,28 (−28,9) |
| **Mưa (Màn 1) / dựng** | rain 0,46 (−26,3) · windLow 0,23 (−35,2) | guitar 0,19 (−31,3) |
| Mưa / chạy | rain 0,28 (−30,5) · windLow 0,14 (−39,1) | wasteland 0,22 (−31,0) · xe (động cơ 0,66 −28,9 · lăn 0,75 −33,0) |
| Mưa đêm | như mưa (không dế, không chim, không nền sa mạc) | như mưa |
| **Bão (Màn 5) / dựng** | rainHeavy 0,41 (−26,2) · windHigh 0,43 (−29,5) | guitar 0,05 (−43,7 ≈ gần tắt) |
| Bão / chạy (Màn 11 tàu hoả…) | rainHeavy 0,25 (−30,4) · windHigh 0,27 (−33,5) | wasteland 0,09 (−38,4) · xe (như trên) |
| **Bão đêm (Màn 12)** | như bão; + stream nhỏ (nước chảy xiết, `water` 0,95) | như bão |

### Kết quả "sau" (đo ngoại tuyến)

| kịch bản | player | nền | nhạc | LUFS tổng | nền | nhạc | xe/cầu | đỉnh dBFS | xe − nền (dB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ngày / menu | 3 | 2 | 1 | −24,4 | −33,5 | −24,9 | — | −12,4 | — |
| ngày / dựng | 5 | 4 | 1 | −23,4 | −27,9 | −25,3 | — | −11,0 | — |
| ngày / chạy | 7 | 3 | 2 | −24,1 | −33,4 | −27,8 | −27,5 | −12,8 | −2,6 |
| đêm / dựng | 5 | 4 | 1 | −24,7 | −28,1 | −27,3 | — | −11,3 | — |
| đêm / chạy | 7 | 3 | 2 | −24,4 | −33,3 | −28,7 | −27,5 | −13,4 | −1,7 |
| mưa / dựng | **3** | 2 | 1 | −24,7 | −25,8 | −31,3 | — | −9,6 | — |
| mưa / chạy | 6 | 2 | 2 | −24,4 | −29,9 | −30,9 | −27,5 | −11,8 | **+0,5** |
| bão / dựng | **3** | 2 | 1 | −24,5 | −24,5 | −43,7 | — | −7,6 | — |
| bão / chạy | 6 | 2 | 2 | −24,8 | −28,7 | −38,2 | −27,5 | −10,5 | **+3,1** |
| bão đêm / dựng, chạy | = bão | | | | | | | | |

So với trước: số player mưa/bão 6–10 → 3–6; độ to tổng mọi thời tiết trong −23,4…−25,4 LUFS (cũ −21,6…−24,2: bão lệch +2 LU, nay ≤ 1,3 LU); đỉnh bão −4,5 → −7,6 dBFS (còn chừa chỗ cho sấm); xe − nền từ −8…−9,5 dB lên −2,6…+3,1 dB. Tất cả thấp xa mức giới hạn −14 LUFS tổng / −1 dBFS đỉnh. Sấm (lớn nhất 3 s): −16 … −20 LUFS, tức cao hơn nền bão (−24,5) 5–8 LU, nền hạ thêm ≈2 dB trong lúc sấm.
Chỉ số `crowd` (độ chen phổ) 2,4–2,8 → 1,4 trong mưa/bão.

## 4. Kiểm thử tự động (`test/audio_service_test.dart`)

* Ngân sách lớp theo thời tiết × ngữ cảnh × biome × giờ × lửa × tier.
* Mưa/bão sạch: chỉ `rain+windLow` / `rainHeavy+windHigh` (+`stream` gần nước); đêm quang có dế nhưng không có mưa.
* Nhạc gần tắt trong bão (hệ số 0,12 dựng / 0,30 chạy) và trả lại 1,0 khi thắng.
* Sấm: gần trễ ~120 ms/xa ~3,3 s, biến thể theo khoảng cách, cách nhau ≥ 8 s và không chồng (mô phỏng sét 19 s × 2 nguồn trong 200 s), 2 lần gọi cùng lúc = 1 sấm, duck/nhả duck nhạc + nền, `release` huỷ timer.
* Chuyển thời tiết: fade ≥ 3 s, bước < 0,02/40 ms; gọi `setAmbience` lặp không đánh thức mixer; không bao giờ có hai player cùng một vòng lặp; 400 lần đổi thời tiết không rò player/timer; xe chạy hạ nền nhẹ rồi trả; động cơ/lăn bánh to hơn mưa bão.

## 5. Rủi ro cần nghe trên máy thật (không build lên điện thoại trong đợt này)

1. **Mưa nhẹ (Màn 1)**: giọt mưa tổng hợp có thể nghe "nhân tạo" nếu tai nhạy; hạ bằng hằng `rate_hz/plop_hz` trong `build_weather.py` (`drops`).
2. **Bão (Màn 5, 12)**: nhịp gió giật 6–12 s đủ thấy chưa; nhạc gần như tắt (0,12) — nếu thấy "trống" có thể nâng `mixStorm.musicBuild` lên 0,2.
3. **Sấm mới**: tổng hợp, dải 55 Hz trở lên; trên loa điện thoại phần gầm thấp bị mất, chủ yếu nghe phần thân 150–700 Hz và tiếng nổ. Khoảng 8–15 s có thể thấy "thưa" so với nháy sét (sét của scene 2–4 lần/19 s chỉ một số lần có sấm).
4. **Chạy thử trong bão (Màn 11 tàu hơi nước)**: xe hơi lớn hơn so với bản cũ (+5…+7 dB động cơ); kiểm tra không "ồn" khi xe đứng yên ở vạch xuất phát.
5. Chuyển thời tiết `WeatherCycle` 3,5 s: nghe thử xem có cảm giác "trễ" khi trời đột ngột chuyển bão.
6. Thiết bị yếu (tier `low`): chỉ 2 lớp (mưa: rain + windLow; bão: rainHeavy + windHigh).

### Cảnh nên nghe

* **Màn 1 (mưa)** — rain + gió xa, không chim/dế.
* **Màn 5 (bão)** — mưa dày + gió giật lên/xuống, sấm thưa, nhạc gần như tắt.
* **Màn 12 (bão đêm)** — như Màn 5 + nước chảy xiết nhỏ; không có tiếng dế.
* **Màn 11 (tàu hơi nước, chạy thử)** — còi tàu (hạ nền), động cơ/bánh/kẽo kẹt cầu phải rõ trên mưa/bão.
