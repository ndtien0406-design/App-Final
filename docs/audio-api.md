# Hợp đồng âm thanh (`lib/data/audio_service.dart`)

Âm thanh gồm 3 phần: `SfxService` (hiệu ứng một lần + vòng lặp xe), `MusicService` (nhạc nền + âm môi trường, hoà chéo, ducking) và
`AudioService` (cổng tĩnh cho code không giữ view-model, ví dụ `quarry_scene.dart`). Mọi lời gọi đều **an toàn khi không có plugin/chưa `init`**
(kiểm thử hoặc thiếu plugin native): không ném lỗi, không tạo player, không tạo `Timer`.

Mã nguồn/giấy phép từng file: `docs/CREDITS.md` (gốc repo). Tài nguyên: `assets/music/*` (nhạc + lớp môi trường lặp), `assets/sfx/*` (+ `manifest.json`).

## 1. Cổng tĩnh `AudioService` (dùng trong scene)

Các service tự đăng ký vào `AudioService.sfx / AudioService.music` khi được tạo và tự gỡ khi `release()`; không cần truyền tham chiếu.

```dart
// Mỗi frame (hoặc khi đổi) — rẻ: giá trị được lượng tử hoá, không đổi thì không làm gì.
AudioService.setAmbience(
  biome: level.biome,            // 'daylight' | 'sunset' | 'alpine' | 'desert' | 'river' (hoặc AmbienceBiome)
  timeOfDay: timeOfDay,          // giờ 0..24 (LightRig.timeOfDay)
  weather: weatherKind,          // WeatherKind.day/night/rain/storm — nhận enum/chuỗi có tên day|night|rain|storm|clear
  wind: weather.wind,            // 0..1 (WeatherLight.wind)
  water: null,                   // 0..1 độ to suối/sông; null = theo biome
  fire: nearFire,                // 0..1 độ gần lửa trại (0 = không nghe thấy)
);
AudioService.setFire(proximity);           // chỉ đổi lửa trại (khoảng cách camera → 0..1, vd 1 - dist/12)
AudioService.thunder(distance: 0.35, intensity: 1);   // gọi đúng lúc nháy sét
AudioService.setStrain(0.0..1.0, material: BridgeMaterial.steel); // ứng suất cầu → cọt kẹt
AudioService.play('coin');                 // cue bất kỳ trong manifest
AudioService.pauseAll(); AudioService.resumeAll();
```

Tham số bỏ trống (`null`) giữ nguyên giá trị trước. Có thể gọi từng phần (`setAmbience(wind: .8)`).

### Đồng bộ sấm với nháy sét
`WeatherEffects.lightning(clock)` / `AmbientLife.flash` là hàm của thời gian. Cách nối gọn: giữ `bool _wasFlashing`; khi `flash` vượt ngưỡng 0.5 từ dưới lên
gọi một lần `AudioService.thunder(distance: d, intensity: flash)`; `d` = `0.1` nếu chớp sáng cả màn hình, `0.5–0.9` nếu nhỏ/xa.
`thunder` tự trễ theo `distance` (0 → ~0,12 s, 1 → ~3,3 s), chọn biến thể gần (1–2) / vừa (3–4) / xa (5–6), hạ nhạc ×0,5 và nền ×0,78 trong 3 s, và **im lặng nếu công tắc nhạc/âm môi trường tắt**.
**Giãn cách:** sau mỗi lần nhận, 8–15 s (ngẫu nhiên) kế tiếp mọi lời gọi bị bỏ qua và không bao giờ hai sấm chồng nhau, nên scene cứ gọi ở mỗi cạnh lên của chớp là được (không cần tự lọc). Chi tiết: `docs/audio-mix.md`.
Tuỳ chọn: `AudioService.music?.autoThunder = true` để âm thanh tự phát sấm ngẫu nhiên khi `storm` (không đồng bộ chớp — chỉ dùng khi không nối được).

### Ứng suất cầu
`setStrain` không dùng Timer: gọi mỗi frame (hoặc khi đổi) là đủ; có làm mượt (lên nhanh, xuống chậm). Dưới 0.18 im lặng; 0.2–0.5 kẽo kẹt gỗ/dây thưa, 0.55–0.85 thêm
tiếng rên kim loại dài, ≥0.88 xen tiếng gỗ nứt; tần suất 1,7 s → 0,26 s. `material` chọn âm (cable → dây, steel → kim loại, còn lại → gỗ).
Đồng thời `setStrain` đẩy lớp nhạc căng thẳng (`amb_tension.ogg`: nhịp tim + trầm) vào khi đang chạy thử, mạnh dần từ 0.45 đến 0.95.
`SfxService.wheels(...)` **đã tự gọi** logic này từ `stress` (`maxStressRatio`) khi xe đang trên cầu, nên không cần làm gì thêm; nếu gọi `setStrain` tường minh
thì nó được ưu tiên 0,6 s.

## 2. `SfxService` (qua `game.sfx` hoặc `UiSound`)

| Nhóm | Phương thức |
|---|---|
| UI | `tap() confirm() back() toggle(on) select() page() popup(open) tick() error() preview()` + mới: `trigger()` (lên cò súng), `woodKnock()` |
| Chọn / đặt | `selectBeam(BridgeMaterial)` (gỗ / thép / dây khác nhau), `snap({pitch})` (bắt dính), `place(m)`, `remove([m])`, `lever()` (cần gạt) |
| Mô phỏng | `breakBeam(m)`, `splash(big)`, `enterBridge()`, `impact(k)`, `strain()` (cảnh báo một lần), `wheels(...)`, `horn()` (còi tàu thuỷ), `whistle({kind})` (còi tàu hơi nước 0 đầy đủ / 1 trầm / 2 ngắn) |
| Kết quả | `stamp(success)` (đóng dấu), `coin()`, `coins({count})`, `hammer()`, `star(i)`, `result(passed, stars)` (đóng dấu + nhạc hiệu + tiền xu theo số sao) |
| Môi trường | `thunder({distance, intensity})`, `hawk(vol)`, `vulture(vol)`, `gust(vol)`; `setStrain(v, {material})` |
| Tiện ích | `playCue(name, {gain, rate})`, `stopLoops()`, `pause()/resume()`, `muted`, `volume`, `release()` |

Biến thể ngẫu nhiên: mỗi cue có 1–5 file `name_N`, không bao giờ lặp lại biến thể ngay trước; thêm cao độ ±2–8 %, âm lượng ±10 %. `UiSound` có thêm
`trigger() wood() coin() stamp(bool)`.

Giới hạn: 10 player một lần dùng (`_poolSize`), bộ giới hạn theo nhóm (số tiếng đồng thời + khoảng cách tối thiểu), ưu tiên: âm cao (đóng dấu, nhạc hiệu, gãy thanh,
sấm, còi) không bị âm UI cắt. Tiếng quan trọng tự **ducking** nhạc: gãy thanh −50 % 0,9 s, sấm −50 % 3 s (nền −22 %), còi 0,6–0,65 1,8–2,2 s, đóng dấu −50 % 1,1 s, splash lớn −30 %.

## 3. `MusicService` (qua `game.music`)

`setScene(MusicScene)`, `setEnabled`, `setVolume`, `duck(bool)`, `clearDuck()`, `result(passed)`, `pause()/resume()`, `release()` — **giữ nguyên chữ ký cũ** — cộng
`setAmbience(...)`, `setFire()`, `setTension()`, `beginRun()`, `endRun(passed)`, `autoThunder`.

`MusicScene { none, menu, play, build, run, win, lose }`. Code hiện tại chỉ cần `setScene(MusicScene.play)` khi vào màn: `play` **tự chuyển pha** nhờ sự kiện đã có sẵn:

| Sự kiện (đã được view-model gọi) | Pha nhạc trong màn |
|---|---|
| vào màn (`setScene(play)`), `clearDuck()` (thoát chạy thử/đổi màn) | **build**: ghi-ta nylon `build_guitar` (ban ngày/đêm hạ 20 %), hoàng hôn (giờ 16,5–19,8 hoặc biome sunset) → `build_oldwest` |
| `sfx.countdown(0)` ("Go!") | **run**: `play_wasteland` căng thẳng + lớp tim đập theo `setStrain` |
| `sfx.result(true, …)` | **win**: kèn trumpet kiểu Spaghetti Western `win_trumpet` |
| `sfx.result(false, …)` | **lose**: ghi-ta đơn độc `build_guitar` nhỏ 60 % |
| `setScene(menu)` | **menu**: `menu_settlement` |

Muốn tự điều khiển thì dùng thẳng `MusicScene.build/run/win/lose`. Hoà chéo (equal-power) 1,8 s giữa các bản; mỗi bản đã được xử lý thành vòng lặp liền mạch.

### Lớp môi trường (đều lặp liền mạch, tạo player khi cần, nhả sau 25 s im lặng)

**Mọi mức theo thời tiết nằm trong MỘT bảng**: `MusicService.mixDay / mixNight / mixRain / mixStorm` (xem `docs/audio-mix.md`), kèm ngân sách lớp tối đa (ngày/đêm 4 dựng · 3 chạy; mưa/bão 3 · 2; menu 2; tier low 2 / medium 3) và hệ số nhạc (bão 0,12 dựng · 0,30 chạy). Mưa/bão không có chim, dế, nền sa mạc; suối chỉ khi gần nước. Fade lớp 3,5 s, tuyến tính.

| Lớp | File | Khi nào |
|---|---|---|
| `bed` | `amb_desert.ogg` | nền gió + dế nhẹ (mọi biome; yếu ở alpine, giảm khi mưa) |
| `windLow` / `windHigh` | `amb_wind_low.ogg` / `amb_wind_high.ogg` | theo `wind` (+ bão, + alpine); hú hẻm núi khi gió > 0,4 |
| `night` | `amb_night.ogg` | dế/côn trùng đêm: `1 − ngày`, tắt dần khi mưa |
| `birds` | `amb_birds.ogg` | chim ban ngày (giờ 5,2–19,4), tắt khi mưa/gió mạnh |
| `rain` / `rainHeavy` | `amb_rain.ogg` / `amb_rain_heavy.ogg` | mưa nhẹ (rơi trên đá/cát + giọt) / mưa bão dày; không bao giờ cùng lúc |
| `stream` | `amb_stream.ogg` | suối/sông (alpine, river to hơn) |
| `fire` | `amb_fire.ogg` | lửa trại theo `fire` |
| `tension` | `amb_tension.ogg` | chỉ pha run, theo strain |

Một-lần (lịch ngẫu nhiên 22–67 s, chỉ khi đang phát): ban ngày trời quang → diều hâu / kền kền (`hawk`, `vulture`); gió mạnh → gió giật cuốn cỏ lăn (`gust`);
bão + `autoThunder` → sấm.

Giới hạn player: tối đa 3 player nhạc + 7 lớp môi trường (`MusicService.maxLiveVoices` = 10) + 10 player hiệu ứng + ≤3 vòng lặp xe. Nhạc không bao giờ bị lớp môi trường chiếm chỗ.

## 4. Vòng đời

* Sau khung hình đầu, `main.dart` cấu hình phiên âm thanh native rồi khởi tạo nhạc và hiệu ứng song song. Hiệu ứng Android thử lại bằng MediaPlayer nếu SoundPool gặp lỗi. Mỗi lớp nhạc đang cần phát tự thử lại một lần sau 5 giây khi khởi chạy thất bại.
* Lỗi âm thanh được ghi với tiền tố `[audio]`. Chạy `flutter run -d <device-id> --dart-define=XC_AUDIO_TRACE=true` để thấy cả các lần phát thành công. Trên bản cài mới, mở menu để kiểm tra nhạc rồi bấm một nút để kiểm tra hiệu ứng.
* Tự tạm dừng khi app xuống nền (`paused/hidden/detached`; `inactive` không tạm dừng) và tiếp tục khi quay lại — qua `WidgetsBindingObserver` nội bộ; `app_shell.dart`
  đang gọi `pause()/resume()` cũng vẫn hợp lệ (idempotent).
* `release()` dọn mọi player, huỷ mọi timer, gỡ đăng ký khỏi `AudioService`. Sau `release` mọi lời gọi là no-op.
* Công tắc: `sfx.muted/volume` điều khiển hiệu ứng; `music.setEnabled/setVolume` điều khiển nhạc **và** âm môi trường (kể cả sấm, chim, gió giật).

## 5. Đánh số cue / thêm file mới

Cue = tên file bỏ `_N.ext` (`select_wood_2.ogg` → `select_wood`). Thêm file: đặt vào `assets/sfx`, thêm `{ "ms": …, "group": … }` vào `manifest.json`,
ghi vào `docs/CREDITS.md`; `test/audio_service_test.dart` kiểm tra manifest ↔ file ↔ cue bắt buộc ↔ CREDITS. Công cụ dựng lại tài nguyên:
`assets_dl/tools/{audiolib,build_music,build_sfx}.py` (Python + numpy + ffmpeg; chỉ đọc nguồn CC0 trong `assets_dl`).
