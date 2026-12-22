# Nguồn âm thanh và giấy phép

Mọi file âm thanh trong `assets/{sfx,music}` (trước đây `app/src/main/assets/{sfx,music}`) thuộc **CC0 / public domain** hoặc do dự án tự tổng hợp. Ngày xem trang nguồn và trang giấy phép: **2026-12-21**. Không dùng tài khoản/đăng nhập/biểu mẫu để lấy file; không dùng nguồn mirror. Với từng trang nguồn, nội dung trang giấy phép đã được đọc và lưu thành ghi chú trong `docs/audio_license_evidence/` (cột "Bằng chứng").

CC0 không bắt buộc ghi công; vẫn ghi đầy đủ theo thông lệ. Quy trình xử lý chung (`tools/` trong thư mục làm việc; đợt nâng cấp âm thanh Viễn Tây 2026-12-22 dùng `assets_dl/tools/audiolib.py`, `build_music.py`, `build_sfx.py` — chỉ dùng nguồn CC0 có bằng chứng bên dưới + âm tự tổng hợp): cắt khoảng lặng, ghép lớp, đổi cao độ/tốc độ nhẹ, lọc, chuẩn hoá độ to theo nhóm, giới hạn đỉnh, mã hoá mono 44,1 kHz Ogg Vorbis (vòng lặp SFX giữ WAV 16-bit để mối nối chính xác từng mẫu).

**Nén lại 2026-12-22 (tối ưu dung lượng, giấy phép/nguồn không đổi):** nhạc và lớp âm nền `music/*.ogg` được dựng lại từ đúng các nguồn CC0 ở trên (cùng kịch bản `build_music.py`, cùng đoạn cắt/hoà chéo/mức âm) rồi mã hoá lại bằng libvorbis với chất lượng thấp hơn: nhạc có giai điệu `-q 1.5` (trước đây 2,0–2,5), lớp nền kiểu tiếng ồn (gió, mưa, suối, đêm, chim, lửa, sa mạc, căng thẳng) `-q 1.0`; `build_oldwest.ogg` chuyển mono (kênh hiệu side/mid = −23,5 dB, gần như đã là mono). `amb_desert`, `amb_fire`, `play_wasteland` không tái dựng được từ kịch bản nên được mã hoá lại từ bản đang dùng. Vòng lặp WAV `eng_sports/eng_suv/eng_truck/eng_fire/roll_deck` hạ từ 44,1 kHz xuống 22,05 kHz (năng lượng trên 11 kHz thấp hơn −45 dB; giảm mẫu theo FFT vòng nên mối nối vòng lặp vẫn liền). SFX một lần không đổi. Kịch bản: `tool/audio/` (xem `docs/performance-assets.md`).

## 1. Nhạc và âm nền

| File trong app | Gói / file gốc | Tác giả | Trang | Giấy phép | Xem ngày | Bằng chứng giấy phép |
|---|---|---|---|---|---|---|
| music/play_wasteland.ogg | "Wasteland Caravan" (wasteland_caravan.mp3), cắt đoạn 39,25–195,56 s, hoà chéo 3 s thành vòng lặp liền mạch | Vitalezzz (OpenGameArt, đăng 2022-06-09) | https://opengameart.org/content/wasteland-caravan | CC0 (mục License(s): CC0) | 2026-12-21 | `oga_wasteland-caravan.txt` |
| music/menu_settlement.ogg | "Desert Settlement" (desert_settlement.mp3), cắt đoạn 54,75–192,73 s, hoà chéo 3 s | Vitalezzz (OpenGameArt, đăng 2022-08-17) | https://opengameart.org/content/desert-settlement | CC0 | 2026-12-21 | `oga_desert-settlement.txt` |
| music/amb_desert.ogg | "wind light desert day steady eerie with crickets.flac" (Freesound #454361), chọn đoạn êm, hoà chéo thành vòng lặp 59 s | kyles | https://freesound.org/s/454361/ | CC0 1.0 | 2026-12-21 | `freesound_454361.txt` |
| music/build_guitar.ogg | "Etirwer" (etirwer.ogg), bỏ khoảng lặng, hoà chéo 3 s thành vòng lặp liền mạch, chuẩn hoá độ to | Kistol (OpenGameArt, đăng 2013-12-18) | https://opengameart.org/content/etirwer | CC0 (mục License(s): CC0) | 2026-12-21 | `oga_etirwer.txt` |
| music/build_oldwest.ogg | "Old West Style" (old_west_style.ogg), hoà chéo 2,5 s, nâng độ to | Tozan (OpenGameArt, đăng 2015-09-09) | https://opengameart.org/content/old-west-style | CC0 | 2026-12-21 | `oga_old-west-style.txt` |
| music/win_trumpet.ogg | "Spaghetti Western" (spaghetti_western.ogg), hoà chéo 2,5 s, hạ độ to | Spring Spring (OpenGameArt, đăng 2017-03-08) | https://opengameart.org/content/spaghetti-western | CC0 | 2026-12-21 | `oga_spaghetti-western.txt` |
| music/amb_wind_low.ogg | "Desert wind stereo" (#402710), đoạn êm nhất 36 s, hoà chéo thành vòng lặp | KasDonatov | https://freesound.org/s/402710/ | CC0 1.0 | 2026-12-21 | `freesound_402710.txt` |
| music/amb_wind_high.ogg | "Wind blowing through canyon" (#848732), đoạn êm 34 s, lọc thông cao 140 Hz, vòng lặp | tedmasterweb | https://freesound.org/s/848732/ | CC0 1.0 | 2026-12-21 | `freesound_848732.txt` |
| music/amb_night.ogg | "desert insects.wav" (#528081), đoạn đều 40 s, vòng lặp (côn trùng/dế đêm) | bruno.auzet | https://freesound.org/s/528081/ | CC0 1.0 | 2026-12-21 | `freesound_528081.txt` |
| music/amb_birds.ogg | "Silent breeze, insect noises and birds slightly singing … Arivaca canyon" (#649866), chọn đoạn nhiều chim nhất 40 s, vòng lặp | felix.blume | https://freesound.org/s/649866/ | CC0 1.0 | 2026-12-21 | `freesound_649866.txt` |
| music/amb_rain.ogg | `loop_rain.ogg` (gói 40 CC0 water / splash / slime SFX), lặp 5 lần có hoà chéo 0,25 s, ~31 s | rubberduck (OpenGameArt) | https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 | 2026-12-21 | `oga_40-cc0-water-splash-slime-sfx.txt` |
| music/amb_stream.ogg | `loop_water_02.ogg` (cùng gói 40 CC0), lặp 4 lần có hoà chéo, ~25 s (suối/sông) | rubberduck (OpenGameArt) | https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 | 2026-12-21 | `oga_40-cc0-water-splash-slime-sfx.txt` |
| music/amb_fire.ogg | **Tự tổng hợp** (`build_music.py`): tiếng lửa gầm (nhiễu nâu lọc dải) + lách tách/nổ ngẫu nhiên, 18 s lặp tuần hoàn | dự án | — | không dùng mẫu của bên thứ ba | 2026-12-22 | — |
| music/amb_tension.ogg | **Tự tổng hợp** (`build_music.py`): nhịp tim trống trầm 75 bpm + nền thấp A1/E2 + dây rung, 19,2 s lặp tuần hoàn (lớp căng thẳng khi cầu chịu tải) | dự án | — | không dùng mẫu của bên thứ ba | 2026-12-22 | — |

## 2. Vòng lặp hiệu ứng (động cơ, bánh xe, pít-tông) — file `.wav`

| File trong app | Bản ghi gốc (Freesound) | Tác giả | Trang | Giấy phép | Xem ngày | Bằng chứng |
|---|---|---|---|---|---|---|
| sfx/eng_sports.wav (động cơ xe thể thao) | "Hyundai Elantra Sport Idle Exhaust Loop Medium" (#874840) | loganzsound | https://freesound.org/s/874840/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_874840.txt` |
| sfx/eng_suv.wav (động cơ SUV) | "djeep_idle.wav" (#840649) | Mihacappy | https://freesound.org/s/840649/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_840649.txt` |
| sfx/eng_delivery.wav (động cơ xe van) | "engine_idle_loop.wav" (#186935) | ReadeOnly | https://freesound.org/s/186935/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_186935.txt` |
| sfx/eng_truck.wav (động cơ xe tải (diesel)) | "idling diesel loop.wav" (#21187) | cognito perceptu | https://freesound.org/s/21187/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_21187.txt` |
| sfx/eng_fire.wav (động cơ xe cứu hoả) | "Fire Truck - Idle 2" (#865753) | Filmscore | https://freesound.org/s/865753/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_865753.txt` |
| sfx/roll_dirt.wav (bánh xe trên đường đất) | "Tires on Gravel Road 1" (#251661) | OBXJohn | https://freesound.org/s/251661/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_251661.txt` |
| sfx/roll_deck.wav (bánh xe trên ván (lọc thấp)) | "Tires on Gravel Road 2" (#251662) | OBXJohn | https://freesound.org/s/251662/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_251662.txt` |
| sfx/piston.wav (pít-tông thuỷ lực (khí nén, lọc dải giữa)) | "Compressed Air Pressure Release Valve Loop (Synthetic)" (#861613) | kkenny101 | https://freesound.org/s/861613/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_861613.txt` |

## 3. Hiệu ứng một lần — theo từng file trong app

Mỗi cue có nhiều biến thể `_1.._N`; mỗi biến thể trộn 1–3 lớp lấy từ các file gốc liệt kê ở cột "File gốc" (tên đúng như trong gói tải về). Pack/tác giả/trang/giấy phép của từng gói ở bảng mục 4.

| File trong app | Nhóm | File gốc (gói) |
|---|---|---|
| sfx/ui_tap_N.ogg (3 biến thể) | ui | wood_hit_07.ogg (100 CC0 metal and wood SFX); click2.ogg (UI Audio); wood_hit_05.ogg (100 CC0 metal and wood SFX); click4.ogg (UI Audio); wood_hit_09.ogg (100 CC0 metal and wood SFX) |
| sfx/ui_confirm_N.ogg (2 biến thể) | ui | metalLatch.ogg (RPG Audio); impactPlank_medium_001.ogg (Impact Sounds 1.0); impactPlank_medium_002.ogg (Impact Sounds 1.0) |
| sfx/ui_back_N.ogg (2 biến thể) | ui | impactWood_light_001.ogg (Impact Sounds 1.0); wood_hit_05.ogg (100 CC0 metal and wood SFX); impactWood_light_002.ogg (Impact Sounds 1.0) |
| sfx/popup_open_N.ogg (1 biến thể) | ui | cloth2.ogg (RPG Audio); handleSmallLeather.ogg (RPG Audio) |
| sfx/popup_close_N.ogg (1 biến thể) | ui | cloth2.ogg (RPG Audio) |
| sfx/page_N.ogg (2 biến thể) | ui | bookFlip3.ogg (RPG Audio); cloth3.ogg (RPG Audio); bookFlip2.ogg (RPG Audio); cloth4.ogg (RPG Audio) |
| sfx/toggle_N.ogg (2 biến thể) | ui | metalLatch.ogg (RPG Audio) |
| sfx/select_N.ogg (1 biến thể) | ui | wood_hit_05.ogg (100 CC0 metal and wood SFX); click4.ogg (UI Audio) |
| sfx/tick_N.ogg (2 biến thể) | ui | impactWood_light_001.ogg (Impact Sounds 1.0); impactWood_light_003.ogg (Impact Sounds 1.0) |
| sfx/reject_N.ogg (1 biến thể) | ui | impactWood_heavy_000.ogg (Impact Sounds 1.0) |
| sfx/place_road_N.ogg (3 biến thể) | build | impactPlank_medium_NNN.ogg (Impact Sounds 1.0); wood_hit_08.ogg (100 CC0 metal and wood SFX) |
| sfx/place_wood_N.ogg (3 biến thể) | build | wood_hit_03.ogg (100 CC0 metal and wood SFX); impactWood_medium_000.ogg (Impact Sounds 1.0); wood_hit_04.ogg (100 CC0 metal and wood SFX); impactWood_medium_001.ogg (Impact Sounds 1.0); wood_hit_08.ogg (100 CC0 metal and wood SFX); impactWood_medium_002.ogg (Impact Sounds 1.0) |
| sfx/place_steel_N.ogg (3 biến thể) | build | impactMetal_medium_NNN.ogg (Impact Sounds 1.0); metal_hit_04.ogg (100 CC0 metal and wood SFX) |
| sfx/place_cable_N.ogg (3 biến thể) | build | metal_spring_01.ogg (100 CC0 metal and wood SFX); beltHandle1.ogg (RPG Audio); metal_spring_02.ogg (100 CC0 metal and wood SFX); clothBelt2.ogg (RPG Audio) |
| sfx/place_hydraulic_N.ogg (2 biến thể) | build | impactMetal_heavy_000.ogg (Impact Sounds 1.0); 513304.mp3 (Freesound #513304); impactMetal_heavy_001.ogg (Impact Sounds 1.0) |
| sfx/remove_N.ogg (2 biến thể) | build | chop.ogg (RPG Audio); wood_falling_04.ogg (100 CC0 metal and wood SFX); wood_falling_02.ogg (100 CC0 metal and wood SFX) |
| sfx/deck_joint_N.ogg (3 biến thể) | impact | footstep_wood_NNN.ogg (Impact Sounds 1.0); impactPlank_medium_003.ogg (Impact Sounds 1.0) |
| sfx/break_wood_N.ogg (4 biến thể) | brk | bfh1_wood_breaking_03.ogg (75 CC0 breaking / falling / hit sfx); wood_cracking_04.ogg (100 CC0 metal and wood SFX); wood_breaking_01.ogg (100 CC0 metal and wood SFX); bfh1_wood_breaking_04.ogg (75 CC0 breaking / falling / hit sfx); wood_breaking_02.ogg (100 CC0 metal and wood SFX); wood_cracking_02.ogg (100 CC0 metal and wood SFX); bfh1_wood_breaking_02.ogg (75 CC0 breaking / falling / hit sfx); wood_cracking_03.ogg (100 CC0 metal and wood SFX); bfh1_wood_falling_02.ogg (75 CC0 breaking / falling / hit sfx) |
| sfx/break_steel_N.ogg (3 biến thể) | brk | bfh1_metal_falling_02.ogg (75 CC0 breaking / falling / hit sfx); impactMetal_heavy_002.ogg (Impact Sounds 1.0); bfh1_metal_falling_03.ogg (75 CC0 breaking / falling / hit sfx); impactMetal_heavy_003.ogg (Impact Sounds 1.0); metal_falling_02.ogg (100 CC0 metal and wood SFX); impactMetal_heavy_004.ogg (Impact Sounds 1.0) |
| sfx/break_cable_N.ogg (2 biến thể) | brk | 667382.mp3 (Freesound #667382); metal_spring_02.ogg (100 CC0 metal and wood SFX); 138096.mp3 (Freesound #138096); metal_spring_01.ogg (100 CC0 metal and wood SFX); beltHandle1.ogg (RPG Audio) |
| sfx/debris_N.ogg (4 biến thể) | debris | bfh1_rock_falling_05.ogg (75 CC0 breaking / falling / hit sfx); bfh1_rock_falling_06.ogg (75 CC0 breaking / falling / hit sfx); bfh1_rock_falling_02.ogg (75 CC0 breaking / falling / hit sfx); bfh1_wood_falling_02.ogg (75 CC0 breaking / falling / hit sfx) |
| sfx/splash_big_N.ogg (3 biến thể) | splash | splash_04.ogg (40 CC0 water / splash / slime SFX); splash_07.ogg (40 CC0 water / splash / slime SFX); splash_11.ogg (40 CC0 water / splash / slime SFX) |
| sfx/splash_small_N.ogg (3 biến thể) | splash | splash_06.ogg (40 CC0 water / splash / slime SFX); splash_10.ogg (40 CC0 water / splash / slime SFX); splash_14.ogg (40 CC0 water / splash / slime SFX) |
| sfx/bump_N.ogg (2 biến thể) | impact | impactPlank_medium_003.ogg (Impact Sounds 1.0); impactPlank_medium_004.ogg (Impact Sounds 1.0) |
| sfx/impact_N.ogg (3 biến thể) | impact | impactSoft_heavy_000.ogg (Impact Sounds 1.0); impactPlate_heavy_001.ogg (Impact Sounds 1.0); impactSoft_heavy_001.ogg (Impact Sounds 1.0); impactPlate_heavy_002.ogg (Impact Sounds 1.0); impactSoft_heavy_002.ogg (Impact Sounds 1.0); impactMining_001.ogg (Impact Sounds 1.0) |
| sfx/creak_N.ogg (5 biến thể) | creak | creak1.ogg (RPG Audio); creak2.ogg (RPG Audio); creak3.ogg (RPG Audio); 506665.mp3 (Freesound #506665); tree_creak.ogg (OpenGameArt) |
| sfx/warn_N.ogg (2 biến thể) | warn | 878048.mp3 (Freesound #878048); metal_spring_01.ogg (100 CC0 metal and wood SFX); creak3.ogg (RPG Audio); 861827.mp3 (Freesound #861827) |
| sfx/hammer_N.ogg (1 biến thể) | hammer | wood_hammer_01.ogg (100 CC0 metal and wood SFX); impactBell_heavy_002.ogg (Impact Sounds 1.0) |
| sfx/count_N.ogg (1 biến thể) | cue | impactWood_light_004.ogg (Impact Sounds 1.0); click2.ogg (UI Audio) |
| sfx/go_N.ogg (1 biến thể) | horn | steam_whistle.wav (OpenGameArt) |
| sfx/horn_N.ogg (1 biến thể) | horn | 346108.mp3 (Freesound #346108) |
| sfx/hawk_1.ogg, hawk_2.ogg | hawk | Eagle Cry (Freesound #381200), Bald Eagle (Freesound #350753) |
| sfx/star_1.ogg, win_1.ogg, win_2.ogg, win_3.ogg, lose.ogg | pluck / stinger | **Tự tổng hợp** (Karplus-Strong guitar/banjo, mã `tools/synth.py` + `build_sfx.py`), không dùng mẫu của bên thứ ba |

| sfx/select_wood_N.ogg (3 biến thể) | ui | wood_hit_01.ogg, wood_hit_02.ogg, wood_hit_06.ogg (100 CC0 metal and wood SFX) |
| sfx/select_steel_N.ogg (3 biến thể) | ui | impactMetal_light_000/001/002.ogg (Impact Sounds 1.0) |
| sfx/select_cable_N.ogg (2 biến thể) | ui | beltHandle2.ogg (RPG Audio); metal_spring_01.ogg, metal_spring_02.ogg (100 CC0 metal and wood SFX) |
| sfx/snap_N.ogg (3 biến thể) | build | click2.ogg, click3.ogg, click5.ogg (UI Audio); wood_hit_09.ogg (100 CC0 metal and wood SFX) |
| sfx/ui_trigger_N.ogg (3 biến thể, tiếng lên cò súng) | ui | metalClick.ogg, metalLatch.ogg (RPG Audio); lock_open_01.ogg (100 CC0 metal and wood SFX) |
| sfx/ui_wood_N.ogg (2 biến thể) | ui | impactPlank_medium_000.ogg, impactPlank_medium_001.ogg (Impact Sounds 1.0) |
| sfx/lever_N.ogg (3 biến thể, cần gạt) | build | metal_close_01.ogg, metal_slam_01.ogg (100 CC0 metal and wood SFX); 513304.mp3 (Freesound #513304) |
| sfx/whistle_N.ogg (3 biến thể, còi tàu hơi nước) | horn | steam_whistle.wav (OpenGameArt, bart) — nguyên bản / hạ cao độ / đoạn ngắn |
| sfx/coin_N.ogg, sfx/coins_N.ogg (tiền xu) | coin | handleCoins.ogg, handleCoins2.ogg (RPG Audio) |
| sfx/stamp_ok_N.ogg (2 biến thể, đóng dấu thành công) | stinger | wood_slam_01/02.ogg (100 CC0 metal and wood SFX); impactBell_heavy_001/002.ogg (Impact Sounds 1.0); tiếng đập trầm tự tổng hợp |
| sfx/stamp_fail_N.ogg (2 biến thể, đóng dấu thất bại) | stinger | wood_slam_03/04.ogg, metal_slam_01.ogg (100 CC0 metal and wood SFX); tiếng đập trầm tự tổng hợp |
| sfx/plank_N.ogg (4 biến thể, bánh xe qua ván) | impact | wood_hit_03/04/07/08.ogg (100 CC0 metal and wood SFX) |
| sfx/crack_N.ogg (3 biến thể, gỗ nứt khi sắp gãy) | creak | wood_cracking_01.ogg, wood_squeak_01/02.ogg, wood_hit_09.ogg (100 CC0 metal and wood SFX); creak3.ogg (RPG Audio) |
| sfx/groan_N.ogg (3 biến thể, kim loại rên khi chịu tải) | creak | 878048.mp3 (Freesound #878048) — 3 đoạn cắt khác nhau |
| sfx/rope_creak_N.ogg (3 biến thể, dây cót két) | creak | 861827.mp3 (Freesound #861827) |
| sfx/wood_groan_N.ogg (3 biến thể, gỗ rên) | creak | tree_creak.ogg (OpenGameArt, Department64/AntumDeluge), hạ cao độ |
| sfx/vulture_N.ogg (3 biến thể, kền kền/chim săn mồi) | hawk | 437968.mp3 (Freesound #437968, craigsmith), cắt 3 tiếng kêu, hạ cao độ, lọc thấp |
| sfx/gust_N.ogg (3 biến thể, gió giật cuốn cỏ lăn) | amb | 666249.mp3 (Freesound #666249, felix.blume), 3 đoạn êm, lọc dải |
| sfx/thunder_N.ogg (4 biến thể: gần/vừa/xa/xa) | amb | **Tự tổng hợp** (`build_sfx.py`): nhiễu nâu lọc thấp + chuỗi đợt gầm suy giảm + tiếng nổ "crack" (gần/vừa), không dùng mẫu của bên thứ ba |

## 4. Các gói nguồn (tra cứu)

| Gói | Tác giả | Trang | Giấy phép | Xem ngày | Bằng chứng |
|---|---|---|---|---|---|
| Impact Sounds 1.0 | Kenney Vleugels (Kenney.nl) | https://kenney.nl/assets/impact-sounds | CC0 1.0 | 2026-12-21 | `kenney_impact-sounds.txt` |
| RPG Audio | Kenney Vleugels (Kenney.nl) | https://kenney.nl/assets/rpg-audio | CC0 1.0 | 2026-12-21 | `kenney_rpg-audio.txt` |
| UI Audio | Kenney Vleugels (Kenney.nl) | https://kenney.nl/assets/ui-audio | CC0 1.0 | 2026-12-21 | `kenney_ui-audio.txt` |
| 100 CC0 metal and wood SFX | rubberduck (OpenGameArt) | https://opengameart.org/content/100-cc0-metal-and-wood-sfx | CC0 | 2026-12-21 | `oga_100-cc0-metal-and-wood-sfx.txt` |
| 40 CC0 water / splash / slime SFX | rubberduck (OpenGameArt) | https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 | 2026-12-21 | `oga_40-cc0-water-splash-slime-sfx.txt` |
| 75 CC0 breaking / falling / hit sfx | rubberduck (OpenGameArt) | https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx | CC0 | 2026-12-21 | `oga_75-cc0-breaking-falling-hit-sfx.txt` |
| Steam whistle — file steam_whistle.wav | bart (OpenGameArt; tác giả ghi "Attribution appreciated") | https://opengameart.org/content/steam-whistle | CC0 | 2026-12-21 | `oga_steam-whistle.txt` |
| Tree Creaking — file tree_creak.ogg | Department64 (ghi âm); AntumDeluge (làm sạch, đăng lên OpenGameArt) | https://opengameart.org/content/tree-creaking | CC0 | 2026-12-21 | `oga_tree-creaking.txt` |
| Freesound #21187 "idling diesel loop.wav" | cognito perceptu | https://freesound.org/s/21187/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_21187.txt` |
| Freesound #138096 "tang1.wav" | escortmarius | https://freesound.org/s/138096/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_138096.txt` |
| Freesound #186935 "engine_idle_loop.wav" | ReadeOnly | https://freesound.org/s/186935/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_186935.txt` |
| Freesound #251661 "Tires on Gravel Road 1" | OBXJohn | https://freesound.org/s/251661/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_251661.txt` |
| Freesound #251662 "Tires on Gravel Road 2" | OBXJohn | https://freesound.org/s/251662/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_251662.txt` |
| Freesound #346108 "Boat Horn" | PearceWilsonKing | https://freesound.org/s/346108/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_346108.txt` |
| Freesound #350753 "Bald Eagle.wav" | CCCanary | https://freesound.org/s/350753/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_350753.txt` |
| Freesound #381200 "Eagle Cry.wav" | kaydinhamby | https://freesound.org/s/381200/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_381200.txt` |
| Freesound #454361 "wind light desert day steady eerie with crickets.flac" | kyles | https://freesound.org/s/454361/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_454361.txt` |
| Freesound #506665 "Wood Creak Single V10" | Rudmer_Rotteveel | https://freesound.org/s/506665/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_506665.txt` |
| Freesound #513304 "pop n hiss.wav" | charlesart | https://freesound.org/s/513304/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_513304.txt` |
| Freesound #667382 "wire snap / clothespin" | MasterSuite | https://freesound.org/s/667382/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_667382.txt` |
| Freesound #840649 "djeep_idle.wav" | Mihacappy | https://freesound.org/s/840649/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_840649.txt` |
| Freesound #861613 "Compressed Air Pressure Release Valve Loop (Synthetic)" | kkenny101 | https://freesound.org/s/861613/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_861613.txt` |
| Freesound #861827 "Creaking Metal Wire of Wooden Gate" | qubodup | https://freesound.org/s/861827/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_861827.txt` |
| Freesound #865753 "Fire Truck - Idle 2" | Filmscore | https://freesound.org/s/865753/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_865753.txt` |
| Freesound #874840 "Hyundai Elantra Sport Idle Exhaust Loop Medium" | loganzsound | https://freesound.org/s/874840/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_874840.txt` |
| Freesound #878048 "Long Metal creaking" | AyaDrevis | https://freesound.org/s/878048/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_878048.txt` |

| Etirwer — etirwer.ogg | Kistol | https://opengameart.org/content/etirwer | CC0 | 2026-12-21 | `oga_etirwer.txt` |
| Old West Style — old_west_style.ogg | Tozan | https://opengameart.org/content/old-west-style | CC0 | 2026-12-21 | `oga_old-west-style.txt` |
| Spaghetti Western — spaghetti_western.ogg | Spring Spring | https://opengameart.org/content/spaghetti-western | CC0 | 2026-12-21 | `oga_spaghetti-western.txt` |
| Freesound #402710 "Desert wind stereo" | KasDonatov | https://freesound.org/s/402710/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_402710.txt` |
| Freesound #437968 "G12-35a-Eagle Cries.wav" | craigsmith | https://freesound.org/s/437968/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_437968.txt` |
| Freesound #528081 "desert insects.wav" | bruno.auzet | https://freesound.org/s/528081/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_528081.txt` |
| Freesound #649866 "Silent breeze, insect noises and birds slightly singing…" | felix.blume | https://freesound.org/s/649866/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_649866.txt` |
| Freesound #666249 "Wind with tumbleweed rolling on the road and gravel…" | felix.blume | https://freesound.org/s/666249/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_666249.txt` |
| Freesound #848732 "Wind blowing through canyon" | tedmasterweb | https://freesound.org/s/848732/ | CC0 1.0 (Creative Commons 0) | 2026-12-21 | `freesound_848732.txt` |

Ghi chú: file Freesound lấy từ bản nghe thử chất lượng cao (HQ preview, mp3) công khai trên chính trang của bản ghi, cùng giấy phép CC0 của bản gốc; không cần đăng nhập. Kenney: tải qua liên kết tải chính thức của trang kenney.nl; mỗi gói kèm `License.txt` ghi CC0.

## 5. Các file âm thanh cũ đã bỏ

Đã xoá khỏi app và không còn dùng: `music/calm_track.ogg` (pmiller), `music/ambience.mp3` (Forest Ambience, rừng — không hợp chủ đề), toàn bộ `sfx/*.ogg` cũ lấy từ Kenney Interface Sounds và gói rubberduck (đã thay bằng bộ mới), và ba hiệu ứng tổng hợp cũ `gravel_roll.wav`, `deck_joint.wav`, `timber_strain.wav`. Hiện **không còn file âm thanh cũ nào** trong app.

Giao diện và icon trong game được vẽ bằng Flutter từ các đường vector trong dự án.

## Phông chữ giao diện

Rokkitt là phông slab serif của Vernon Adams và nhóm Rokkitt, phát hành theo SIL Open Font License 1.1. [Google Fonts](https://fonts.google.com/specimen/Rokkitt) · [Mã nguồn và giấy phép](https://github.com/google/fonts/blob/main/ofl/rokkitt/OFL.txt)

Tệp biến thiên từ kho Google Fonts được tách thành ba mức dùng trong app. Tiêu đề và cáo thị dùng 900, nhãn đậm dùng 750, nội dung và điều khiển dùng 650. Các bản tĩnh đều chứa dấu tiếng Việt. Bản giấy phép nằm trong `assets/licenses/OFL-Rokkitt.txt`.

## Mô hình 3D đạo cụ Viễn Tây (sinh bằng code)

Toàn bộ đạo cụ cảnh (thị trấn saloon, tháp nước, xe ngựa, thùng gỗ/phuy, thùng TNT, biển chỉ đường, bảng truy nã, hàng rào, đống rơm, sọ trâu và xương bò, đường ray và xe goòng, đèn lồng, đuốc, lều thổ dân, lửa trại, cờ rách, xương rồng, bụi gai) và chi tiết cầu (đinh, dây quấn, đai sắt, cọc neo) được dựng từ hình khối trong `lib/scene/western_props.dart`, `western_scene.dart`, `parts_gen.dart`. **Không dùng model, texture hay file nào từ `assets_dl` hoặc nguồn ngoài**, nên không có nghĩa vụ ghi công hay giấy phép riêng cho phần này.

## 5. Nguồn đã xem nhưng KHÔNG dùng (chưa có bằng chứng giấy phép trong repo)

Các file trong `assets_dl/oga_music_candidates` (banjo_something, harmonica_solo, drunken_saloon, lone_scavenger, miniature_saloon, caught_in_desert_plains, desert_loop_lofi, wildweststinger, sadending*, melon_*), `assets_dl/oga_wildwest_umplix`, `assets_dl/oga_sfx` (mild_wind, rust_wind1/2, crickets_1, birds_isaiah658, horse_trot, engine_sound…) và các bản nghe thử Freesound không có trong `freesound_cc0_previews/manifest.json` **chưa được dùng** vì chưa lưu trang giấy phép; chỉ dùng sau khi có ghi chú bằng chứng trong `docs/audio_license_evidence/`.
