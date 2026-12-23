# Tối ưu dung lượng, khởi động và RAM (2026-12-22)

Phạm vi: `assets/*`, `pubspec.yaml`, `lib/data/audio_service.dart`, `lib/main.dart`, hai file mới `lib/data/startup_trace.dart`
và `lib/data/memory_pressure.dart`, `test/startup_perf_test.dart`. Không build APK, không chạy trên máy thật — số đo APK bên dưới là
**ước lượng** từ dung lượng asset.

## 1. Dung lượng asset (byte, trước → sau)

| Nhóm | Trước | Sau | Ghi chú |
|---|---:|---:|---|
| `music/` (14 file ogg) | 9 504 717 | 7 997 502 | −15,9 % (libvorbis `-q 1.0/1.5`, oldwest mono) |
| `sfx/` ogg (135 file) | 1 569 434 | 1 569 434 | không đổi (đã mono 75–86 kbps, ngắn) |
| `sfx/` wav (8 vòng lặp) | 1 669 984 | 1 181 354 | 5 file hạ 44,1 → 22,05 kHz |
| `sfx/manifest.json` | ~9 K | ~9 K | không đổi (độ dài ms giữ nguyên) |
| `vehicles/` (5 GLB) | 1 700 776 | 1 700 776 | còn cần cho `widget_test` (xem §4) |
| `fonts/` (3 ttf) | 213 932 | 213 932 | |
| `licenses/` | 4 483 | 4 483 | |
| **Tổng** | **14 672 488** | **12 676 643** | **−1 995 845 B (−13,6 %)** |

Ước lượng phần asset trong APK (ogg không nén thêm; wav/glb/ttf nén deflate ≈ 55–70 %): ~13,4 MB → ~11,6 MB (**≈ −1,8 MB**).
Phần còn lại của APK (engine, mã AOT, theo ABI) không đổi và không đo ở đây.

File lớn nhất sau nén: `play_wasteland` 1 431 K, `menu_settlement` 1 345 K, `win_trumpet` 1 259 K, `build_guitar` 945 K,
`amb_desert` 586 K, `pickup.glb` 687 K, `build_oldwest` 475 K (mono).

### Đã nén (chi tiết)

| File | Cách làm | Trước → sau |
|---|---|---|
| `build_guitar`, `win_trumpet`, `menu_settlement` | dựng lại từ nguồn CC0 (cùng kịch bản, cùng mức âm) → libvorbis `-q 1.5` stereo | 1114→945 K, 1498→1259 K, 1535→1345 K |
| `build_oldwest` | như trên, **mono** (side/mid = −23,5 dB) `-q 1.5` | 670→475 K |
| `play_wasteland` | mã hoá lại từ bản đang dùng `-q 1.5` (không tái dựng khớp được) | 1774→1431 K |
| `amb_wind_low/high`, `amb_night`, `amb_birds`, `amb_rain`, `amb_stream`, `amb_tension` | dựng lại từ nguồn, `-q 1.0` | −10…−17 % mỗi file |
| `amb_desert`, `amb_fire` | mã hoá lại từ bản đang dùng `-q 1.0` | 741→586 K, 173→159 K |
| `eng_sports/suv/truck/fire`, `roll_deck` (wav) | giảm mẫu 22,05 kHz bằng FFT vòng (mối nối vòng lặp giữ liền), cùng thời lượng | −50 % mỗi file |

Kiểm chứng: dựng lại bằng kịch bản cho file **giống từng bit** bản cũ khi dùng cùng `-q` (trừ `amb_fire`, ngẫu nhiên, và
`menu/play`, chỉ khớp xấp xỉ), nên chênh lệch chỉ là nhiễu mã hoá ở chất lượng thấp hơn (SNR từng băng giảm ~1–3 dB so với
bản cũ, đo bằng NSR theo băng Bark; không phải đo nghe). Độ dài mẫu giữ nguyên (riêng `menu_settlement` lệch +21 ms ở đầu
do cắt lại từ mp3 nguồn; vòng lặp hoà chéo nội bộ nên không nghe thấy).
Không thấy khoảng lặng dư để cắt: kịch bản gốc đã `trim_silence`, hoà chéo vòng lặp và chuẩn hoá RMS/đỉnh; mức âm giữ nguyên.

Không nén lại SFX một lần (1,57 MB): kịch bản chỉ sinh được 57/135 file và ít nhất 10 trong số đó không tái dựng giống từng bit; nén lần hai làm xấu transient để lấy ~0,15 MB.
Vòng lặp `eng_delivery`, `roll_dirt` (năng lượng > 11 kHz là −37/−39 dB) và `piston` (−21 dB) giữ 44,1 kHz.

### Không tham chiếu / trùng
* Không có file trùng (so băm MD5) và không có asset mồ côi: mọi cue trong manifest được `lib/` gọi (qua tên cue hoặc đường dẫn
  `sfx/eng_*.wav`, `roll_*`, `piston`), 14/14 file nhạc nằm trong `_trackAssets/_layerAssets`.
* Phông: 3 file Rokkitt (`900` → RokkittSlab 900/400, `650` → RokkittBody 500/600, `750` → 700) đều dùng; gộp lại sẽ đổi hình chữ.
  Cắt tập ký tự (Latin + tiếng Việt) bằng `pyftsubset` chỉ còn ~60 KB tổng (−150 KB) — chưa làm vì máy không có fonttools và không tải công cụ.

### GLB cũ (`assets/vehicles/`, 1,70 MB)
`GlbVehicleCache.enabled = false` nên không được nạp, nhưng `test/widget_test.dart:91` bật cờ và đọc cả 5 file qua `rootBundle`, và
`CREDITS` ghi giấy phép (CC0, Kenney) → **giữ**. Để bỏ khỏi gói: (1) xoá `assets/vehicles/` khỏi `pubspec.yaml`, (2) trong
`widget_test.dart` bỏ khối "Verify all 5 .glb" (hoặc đọc từ `File('assets/vehicles/..')`), (3) `integration_test/play_through_test.dart:78` bỏ
`preloadAll()`. Cả ba nằm ngoài phần việc của phiên này; tiết kiệm ~1,7 MB cài đặt (~1,2 MB APK).

## 2. Âm thanh trong lúc chạy (`lib/data/audio_service.dart`)

* **Nhạc / lớp nền tải lười**: đã là kiến trúc cũ (player chỉ tạo khi lớp/bản nhạc cần, giải phóng sau thời gian yên lặng); nay thời gian
  này và số player tối đa phụ thuộc cấp thiết bị. Giữ `positionUpdater = null`.
* **Hồ SFX tạo lười**: trước đây khởi động tạo + cấu hình 10 `AudioPlayer`. Nay chỉ 3 player nóng ở `init()`; player thứ 4…N chỉ tạo khi
  âm chồng nhau (ưu tiên dùng lại slot rảnh đã có). `poolSize` = sức chứa (10), `livePlayers` = số đã tạo.
* **Bộ nhớ đệm mẫu SFX (SoundPool) có giới hạn**: audioplayers (Android, chế độ `lowLatency`) giữ **mọi** mẫu đã nạp trong SoundPool đến khi
  player được `release`. Ước ~9 MB PCM sau một phiên dài; nay cue dài ≥ 1 s (gust, thunder, groan, hawk, vulture, whistle, win/lose,
  rope_creak…, ~60 % bộ nhớ đó) được `release()` ngay sau khi phát xong (và khi slot đổi sang mẫu khác); cue ngắn (UI, va chạm) vẫn đệm
  để không tăng độ trễ. Cần `ReleasableChannel` (đã có trong `_PlayerChannel`; kênh giả của test không có thì bỏ qua).
* **Cấp thiết bị**: `AudioService.setPerformanceTier('low' | 'medium' | 'high')` (hoặc `AudioPerformanceTier`; mặc định `high` = hành vi cũ).

  | Cấp | SFX đồng thời | Nhạc | Lớp nền | Giải phóng sau |
  |---|---:|---:|---:|---:|
  | low | 6 | 2 | 4 (chỉ 4 lớp to nhất) | 12 s |
  | medium | 8 | 3 | 6 | 20 s |
  | high | 10 | 3 | 7 | 25 s |

  `main.dart` đã nối với `SceneQualitySettings.current` (tên `low/medium/high`) và theo dõi khi người chơi đổi chất lượng.
* **Bộ nhớ thấp**: `AudioService.trimMemory({critical})` — nhẹ: giải phóng mẫu SFX của player rảnh + mọi player nhạc/nền đang im;
  `critical`: thêm huỷ hồ SFX ngoài 3 player nóng và player động cơ/bánh xe không phát. Tự gọi qua `MemoryPressure` (§4).

## 3. Khởi động (`lib/main.dart`)

Trước: `await` tuần tự orientation → UI mode → `Store.open()` → `GlbVehicleCache.preloadAll()` (no-op) →
`DepthRasterizer.initialize()` (nạp shader bundle + tạo pipeline) → mới `runApp`. Màn trắng đến khi xong tất cả.

Nay:
1. `runApp(BootApp)` ngay sau `ensureInitialized()`: màn khởi động Viễn Tây (nền gỗ `kWood`, tiêu đề Rokkitt, hai vạch vàng; không ảnh, không
   animation; đồng thời làm ấm 2 họ phông). Native `launch_background.xml` cùng màu `#2F241C` → không còn nháy trắng.
2. `bootGame()` chạy **song song**: orientation + UI mode, `Store.open()`, `DepthRasterizer.initialize()`; rồi dựng `GameViewModel`.
3. Ứng dụng thật thay màn khởi động. Sau khung hình đầu của nó (`afterFirstFrame`): cài `MemoryPressure`, `PerfHarness.start`, rồi mới khởi tạo
   phiên âm thanh native và chạy `sfx.init()` cùng `music.init()` song song, ngoài đường găng. Nhạc menu vào ngay khi `music.init()` xong (`setScene(menu)` đã đặt sẵn).
4. Vẫn `await` shader bundle trước khi hiện app thật (cảnh 3D dùng `DepthRasterizer.available` mỗi khung; thiếu thì rơi về đường vẽ CPU).

Đo: `StartupTrace` ghi `[startup] +NNNms nhãn` (debug/profile; release thêm `--dart-define=XC_STARTUP=true`):
`binding → splash → store → game → gpu → chrome → app-frame → interactive → sfx/music`. Đọc bằng `flutter run --profile` hoặc
`adb logcat -s flutter | findstr startup`. Chưa có số đo trên máy thật (không build/cài theo quy định).
Test: `test/startup_perf_test.dart` (`bootGame` < 3 s và không tạo player âm thanh; splash hiện trước, được thay bằng app, `onFirstFrame` gọi đúng một lần).

Chưa làm / ghi chú: làm ấm shader Impeller cần chạy trên máy thật (không đo được ở đây); `Store` chỉ đọc đồng bộ từ bộ nhớ sau `getInstance()`
nên không cần sửa `store.dart`.

## 4. RAM — các cache toàn cục và móc `MemoryPressure`

`lib/data/memory_pressure.dart`: `MemoryPressure.register(name, (critical) {...})`; `install()` (gọi trong `afterFirstFrame`) gắn
`didHaveMemoryPressure` → `trim(critical: true)` và `hidden/paused` → `trim()` (nhẹ). Đã đăng ký: `audio`, `decor` (xoá `DecorCache` khi `critical`).
Flutter tự xoá `imageCache` khi có áp lực bộ nhớ.

**Cần nối thêm bởi chủ các file đó** (không sửa trong phiên này, thuộc `lib/scene|core|ui`):

| Cache | Hiện trạng | Đề xuất |
|---|---|---|
| `SceneCache._entries` (`quarry_scene.dart`) | giữ tối đa 5 màn (terrain + props) | thêm `SceneCache.trim({keep})`; `register('scene', (c) => SceneCache.trim(keep: c ? 0 : 1))` (giữ màn đang chơi) |
| `parts_gen.dart` `_ropes/_decks/_splitDecks`, `scenery.dart` `_bents/_cradles/_playShips`, `mesh_data.dart` `_cylCache` | không giới hạn nhưng khoá thưa | xoá khi `critical`, hoặc giới hạn ~64 mục LRU |
| `DecorCache` | đã có ngân sách 24 MB + `clear()` | đã nối (critical). Có thể hạ ngân sách theo cấp thiết bị (low: 12 MB) |
| `GlbVehicleCache._loaded` | rỗng khi tắt | không cần |

Gọi `AudioService.trimMemory()` (hoặc `MemoryPressure.trim()`) khi rời màn chơi về menu là một cách giải phóng chủ động.

## 5. `pubspec.yaml`

Không đổi khai báo: `assets/music/`, `assets/sfx/`, `assets/vehicles/` (xem §1), `assets/licenses/`, shader bundle (Android) và hook giữ nguyên.
Không có thư mục thừa (`assets_dl/` không nằm trong gói). `flutter pub get` và `flutter analyze` sạch với phần mới (còn 7 `info` ở test/tool của phiên khác).

## 6. Rủi ro / cần nghe thử

* Nhạc và nền nén `-q` thấp hơn; không nghe được trong môi trường này. Cần nghe `menu_settlement`, `play_wasteland`, `win_trumpet` (tiếng kèn, thang âm cao) và `amb_birds`.
  Muốn an toàn hơn đặt `Q_MUSIC = 2.0` trong `tool/audio/recompress_music.py` (≈ +7 % dung lượng).
* `build_oldwest` giờ mono: mất độ rộng stereo rất nhỏ (side −23,5 dB).
* Vòng lặp động cơ 22,05 kHz: mất băng > 11 kHz (≤ −45 dB so với tổng) — không nghe thấy trên loa điện thoại.
* Cue dài nạp lại từ đĩa mỗi lần phát (vài ms độ trễ lần đầu sau khi được giải phóng); chỉ ảnh hưởng gust/thunder/groan… không cần đồng bộ chính xác.
* Cấp `low` (suy ra từ `SceneQuality.low` = màn dài cạnh < 1700 px) chỉ cho 4 lớp nền; vẫn nghe đủ gió + chim/đêm + suối/lửa.
* Native splash đổi sang nền gỗ tối: cần build lại để thấy.

## 7. Chạy lại quy trình nén

Cần: Python có numpy, ffmpeg có libvorbis (đặt `FFMPEG`), nguồn ở `assets_dl/`.
```powershell
$env:FFMPEG = 'C:\đường\dẫn\ffmpeg.exe'
$env:OUTDIR = 'D:\ra\assets'          # tạo sẵn thư mục music\
$env:SRC_MUSIC = 'D:\ban_sao\music'   # bản gốc cho 3 file mã hoá lại (amb_desert, amb_fire, play_wasteland)
python tool\audio\recompress_music.py
python tool\audio\downsample_loops.py <thư-mục-wav-gốc> <thư-mục-ra> eng_sports.wav eng_suv.wav eng_truck.wav eng_fire.wav roll_deck.wav
```
Máy này dùng `ffmpeg.exe` 9.0.2 (gyan.dev essentials, có libvorbis) mà phiên trước đã để sẵn trong thư mục scratchpad; bản trong CapCut chỉ có bộ mã hoá
Vorbis thử nghiệm nên không dùng.
