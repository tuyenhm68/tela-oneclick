# Prompt mẫu cho mọi loại task của tela

Thư viện prompt mẫu cho các loại đầu ra mà **tela 0.5.23** hỗ trợ, theo
skill trong repo [sfumato-ai/tela](https://github.com/sfumato-ai/tela/tree/main/skills/tela).

Cách dùng: `tela render ... --prompt @prompts\examples\<file>.txt`
(prompt là tiếng Anh — theo cả hai model guide).

Quy ước chung:

- `<Picture K>`, `<Video K>`, `<Audio K>`: tham chiếu **1-based theo thứ tự `--ref`**
  (soundtrack của video cũng tính là `<Audio K>`).
- `(S1)`, `(S2)`: ID người nói; `<d>[English] ... </d>`: lời thoại giữ nguyên từng chữ.
- `[Shot N]`: shot; `[Shot 1]` không có timestamp, `[Shot N] At MM:SS.mmm,` cho shot sau.
- 6-section (`subject_definitions:`, `summary:`, `retention_analysis:`,
  `detailed_description:`, `overall_soundscape:`, `non_diegetic_music:`) dùng cho
  Ref2VA và T2VA có thoại; prompt ngắn 1–3 câu cho FL2VA / H3-Image / facefix.

---

## MiniMax-H3 — video / audio

| Loại | Prompt file | Input cần | Ghi chú |
|---|---|---|---|
| T2V compact (không thoại) | [`h3-t2v-compact.txt`](h3-t2v-compact.txt) | không | FL2VA + turbo 8-step; `<Picture>` không xuất hiện |
| T2V có thoại (6-section) | [`h3-t2v-speech.txt`](h3-t2v-speech.txt) | không | dùng `--frames 124 --audio generate`; ~15 từ |
| T2I — H3-Image still | [`h3-t2i-portrait.txt`](h3-t2i-portrait.txt) | không | `--checkpoint minimax_h3_image_...` `--frames 1` |
| I2I — face-ref still | [`h3-i2i-face-ref.txt`](h3-i2i-face-ref.txt) | `--ref face.png:640x768` | H3-Image `--size 3552x4736` |
| I2I — multi-ref still | [`h3-i2i-multi-ref.txt`](h3-i2i-multi-ref.txt) | `--ref bottle.png --ref plinth.png` | `<Picture 1>`, `<Picture 2>` |
| I2I — inpaint (`--canvas`+`--mask`) | [`h3-i2i-inpaint.txt`](h3-i2i-inpaint.txt) | canvas + mask RGB (không alpha) | `--denoise 0.85 --frames 1` |
| I2I — facefix | [`h3-i2i-facefix.txt`](h3-i2i-facefix.txt) | canvas + mask + `--facefix` + `--ref face_sheet.png` | prompt nhắc `<Picture 1>` |
| I2V — first/last frame | [`h3-i2v-transition.txt`](h3-i2v-transition.txt) | `--first-frame start.png` (+ `--last-frame`) | **không** viết `<Picture 1>` |
| I2V — loop | [`h3-i2v-loop.txt`](h3-i2v-loop.txt) | cùng file cho cả `--first-frame` & `--last-frame` | `--frames 124` = 5.2 s |
| Ref2V — character swap | [`h3-ref2v-swap.txt`](h3-ref2v-swap.txt) | `--ref sheet.png:0.92mp --ref guide.mp4 --audio forced` | 6-section, `<Video 1>` + `<Audio 1>` |
| Ref2V — multi-video | [`h3-ref2v-multi-video.txt`](h3-ref2v-multi-video.txt) | `--ref sheet.png --ref motion.mp4 --ref camera_scene.mp4` | tự chuyển `--audio generate` |
| Ref2V — multi-speaker | [`h3-ref2v-multi-speaker.txt`](h3-ref2v-multi-speaker.txt) | 2 ảnh + 2 wav | cần `(S1)`/`(S2)` + `<Audio 1..2>` |
| V2V edit — Viggle Remake | [`h3-v2v-edit.txt`](h3-v2v-edit.txt) | `--preset viggle-remake` + checkpoint edit + source + edited frames | mô tả cảnh cuối, không nhắc thứ bị xoá |
| V2V — inpaint video | [`h3-v2v-inpaint.txt`](h3-v2v-inpaint.txt) | `--canvas clip.mp4 --mask mask.mp4` | `--audio clip.mp4` để giữ tiếng gốc |
| V2V — facefix video | [`h3-v2v-facefix.txt`](h3-v2v-facefix.txt) | canvas + mask + `--facefix --ref face_sheet.png` | |
| V2V — dub | [`h3-v2v-dub.txt`](h3-v2v-dub.txt) | `--dub clip.mp4` | chỉ sinh audio, video giữ nguyên bitstream |
| Long video — cửa sổ `\|\|` | [`h3-long-video-beats.txt`](h3-long-video-beats.txt) | prompt có `\|\|` giữa các window | `--window-frames 124 --window-overlap 22 --window-blend warmup:4:5 --frames 209` |
| Long video — extend | [`h3-extend.txt`](h3-extend.txt) | `--extend clip.mp4:39` | nối tiếp video+audio |
| Long video — storyboard | [`h3-storyboard.json`](h3-storyboard.json) | `--shots @prompts\examples\h3-storyboard.json` | 3 shot: frames/seconds/chain |

### Ví dụ nhanh (T2V turbo 8-step trên tier `t2v-turbo-int8`)

```powershell
$env:TELA_CACHE = Join-Path $PWD 'tools\cache'
.\tools\tela\bin\tela.exe render `
  --models "$env:USERPROFILE\.tela\models" `
  --checkpoint minimax_h3_fl2va_pruned_int8_convrot.safetensors `
  --quant dit=int8 --quant text=int8 --spark on `
  --lora minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1.0:fold `
  --sampler euler --cfg 1.0 --shift 6/3 `
  --knots 1.0,0.976744,0.947368,0.909091,0.857143,0.782609,0.666667,0.461538,0.0 `
  --size 1280x704 --frames 73 --audio generate --seed 42 `
  --prompt @prompts\examples\h3-t2v-compact.txt -o out\my_video.mp4
```

Đổi `h3-t2v-compact.txt` sang `h3-t2v-speech.txt` (nhớ `--frames 124`) cho video có thoại.
Các loại khác cần input riêng (ảnh/video/mask): xem cột "Input cần" và task playbook.

---

## Ideogram 4.6 dev — ảnh (T2I + sửa ảnh)

| Loại | Prompt file | Input cần | Ghi chú |
|---|---|---|---|
| T2I poster 1K | [`ideogram-t2i-poster.txt`](ideogram-t2i-poster.txt) | không | `--size 1024x1024 --steps 12` |
| T2I poster 2K | [`ideogram-t2i-2k-campaign.txt`](ideogram-t2i-2k-campaign.txt) | không | `--size 2048x2048` |
| Edit đổi đồ uống | [`ideogram-edit-aperol.txt`](ideogram-edit-aperol.txt) | `--ref portrait.png` | `--snapback on` (mặc định khi cùng size) |
| Edit đổi biểu cảm | [`ideogram-edit-laugh.txt`](ideogram-edit-laugh.txt) | `--ref portrait.png` | |
| Relight toàn cảnh | [`ideogram-edit-relight.txt`](ideogram-edit-relight.txt) | `--ref portrait.png` | **`--snapback off`** `--size 1024x1408` |
| 2-ref outfit transfer | [`ideogram-edit-outfit-2ref.txt`](ideogram-edit-outfit-2ref.txt) | ảnh nhân vật TRƯỚC, outfit SAU | "the first image" = subject |
| Turnaround sheet đổi outfit | [`ideogram-edit-sheet.txt`](ideogram-edit-sheet.txt) | sheet TRƯỚC, outfit SAU | nêu rõ front/back/close-up |
| 3-ref fusion (người + đồ + cảnh) | [`ideogram-edit-3ref.txt`](ideogram-edit-3ref.txt) | 3 ảnh theo thứ tự | dùng "the first/second/third image" |
| Chain bước 1 — wardrobe | [`ideogram-chain-01-wardrobe.txt`](ideogram-chain-01-wardrobe.txt) | `--ref portrait.png` | → `e01.png` |
| Chain bước 2 — sunglasses | [`ideogram-chain-02-sunglasses.txt`](ideogram-chain-02-sunglasses.txt) | `--ref e01.png` | → `e02.png` |
| Chain bước 3 — espresso + chữ | [`ideogram-chain-03-espresso.txt`](ideogram-chain-03-espresso.txt) | `--ref e02.png` | → `e03.png` |
| Edit mug (demo low-VRAM) | [`ideogram-edit-mug.txt`](ideogram-edit-mug.txt) | `--ref portrait.png` | thêm `--vram-budget 8gb` cho card nhỏ |

```powershell
.\tools\tela\bin\tela.exe render `
  --checkpoint ideogram_4.6_int8_convrot.safetensors `
  --quant dit=int8 --quant text=int8 `
  --ref portrait.png --snapback on --steps 12 --seed 42 `
  --prompt @prompts\examples\ideogram-edit-aperol.txt -o out\edit_aperol.png
```

Ideogram dùng câu tiếng Anh tự nhiên, **không** dùng 6-section / `<Picture 1>`;
tên người/đồ dùng "the woman from the first image", chữ hiển thị đặt trong dấu ngoặc kép.
Không dùng `--prompt-neg` (model CFG-free, sẽ fail fast).

---

## Asset mapping — input tham chiếu (`assets/`)

Bộ media mẫu nằm trong [`assets/`](../../assets/README.md) (tạo riêng cho repo này, không
phải ảnh/video bên thứ ba). Input gợi ý cho từng prompt file:

| Prompt file | Asset dùng |
|---|---|
| `h3-i2i-face-ref.txt` | `--ref assets\portrait_cafe.png:640x768` |
| `h3-i2i-multi-ref.txt` | `--ref assets\bottle.png --ref assets\plinth.png` |
| `h3-i2i-inpaint.txt` | `--canvas assets\portrait_cafe.png --mask assets\mask_coat.png:grow=8:feather=12 --denoise 0.85 --frames 1` |
| `h3-i2i-facefix.txt` | `--canvas assets\portrait_cafe.png --mask assets\mask_face.png:grow=16:feather=12 --facefix --denoise 0.65 --ref assets\character_sheet.png:0.92mp --frames 1` |
| `h3-i2v-transition.txt` | `--first-frame assets\frame_start.png --last-frame assets\frame_end.png` |
| `h3-i2v-smoke-demo.txt` | `--first-frame assets\frame_start.png` (prompt khớp frame này; dùng trong `tests\smoke.ps1`) |
| `h3-i2v-loop.txt` | `--first-frame assets\rainy_cafe.png --last-frame assets\rainy_cafe.png` |
| `h3-ref2v-swap.txt` | `--ref assets\character_sheet.png:0.92mp --ref assets\guide_walk.mp4 --audio forced` |
| `h3-ref2v-multi-video.txt` | `--ref assets\character_sheet.png:0.92mp --ref assets\guide_walk.mp4 --ref assets\guide_demo.mp4:0.23mp` |
| `h3-ref2v-multi-speaker.txt` | `--ref assets\portrait_cafe.png:0.92mp --ref assets\speaker2_man.png:0.92mp --ref assets\voice1.wav --ref assets\voice2.wav` |
| `h3-v2v-edit.txt` | `--ref assets\source_226.mp4 --ref assets\edited_f12.png --ref assets\edited_f190.png --pins 12,190 --frames 226` |
| `h3-v2v-inpaint.txt` | `--canvas assets\guide_demo.mp4 --mask assets\mask_coat.mp4:grow=8:feather=12 --denoise 0.85 --audio assets\guide_demo.mp4` |
| `h3-v2v-facefix.txt` | `--canvas assets\guide_demo.mp4 --mask assets\mask_face.mp4:grow=8:feather=12 --facefix --denoise 0.65 --ref assets\character_sheet.png:0.92mp --audio assets\guide_demo.mp4` |
| `h3-v2v-dub.txt` | `--dub assets\guide_demo.mp4` |
| `h3-extend.txt` | `--extend assets\guide_demo.mp4:39` |
| `ideogram-edit-*.txt` (aperol, laugh, relight, mug) | `--ref assets\portrait_cafe.png` |
| `ideogram-edit-outfit-2ref.txt` | `--ref assets\portrait_cafe.png --ref assets\outfit.png` |
| `ideogram-edit-sheet.txt` | `--ref assets\character_sheet.png --ref assets\outfit.png` |
| `ideogram-edit-3ref.txt` | `--ref assets\portrait_cafe.png --ref assets\outfit.png --ref assets\courtyard.png` |
| `ideogram-chain-01..03` | `portrait_cafe.png` → `e01.png` → `e02.png` (output trước làm `--ref` bước sau) |
| upscale (không prompt) | `-i assets\guide_demo.mp4 --upscaler relayvsr` hoặc `-i assets\portrait_cafe.png ...` |

Lưu ý: một số prompt được trích theo ví dụ tài liệu nên chữ không khớp 100% với asset
(dùng cho smoke test); muốn kết quả đẹp hãy sửa prompt cho khớp nội dung asset.
Chi tiết từng file (kích thước, nội dung, nguồn tạo): [`assets/README.md`](../../assets/README.md).

---

## Không cần prompt (không phải text-to-X)

- **Upscale** (`--upscaler relayvsr|seedvr2|seedvr2-7b`): standalone không cần `--prompt`
  và `--checkpoint` — chỉ `tela render -i clip.mp4 --upscaler relayvsr -o clip_2x.mp4`.
  Chained (sinh rồi upscale) dùng prompt của task sinh như bình thường.
- **`tela refmod`**: chỉ có metadata (`--concept`, `--description`, `--retention`),
  không phải prompt.
- **`tela quantize`**, **`tela doctor`**, **`/free`**: không có prompt.
- **`tela serve`**: cùng các prompt này, gửi trong JSON body tới `/v1/*` endpoints.
- **ControlNet** (`--controlnet` / `--control`): dùng prompt của task gốc (T2V/I2V/...).

---

## Nhắc nhanh khi viết prompt (từ skill tela)

- Không nhắc tới mask / guide / overlay / thứ bị xoá — kể cả để phủ định.
- Không ghi độ phân giải / aspect ratio vào prompt — dùng `--size`.
- Luôn để preview mặc định (`--preview auto`), không dùng `--preview off`.
- Không truyền `--steps` và `--knots` cùng lúc.
- Size phải là bội số của 32; frame theo nhịp `17k+5` (22, 39, 56, 73, 90, ...).
- Thoại: `(S1)` + `<d>[Language] ... </d>`; ~2–3 từ/giây; không viết `<Picture 1>`
  trong prompt của `--first-frame`/`--last-frame`.
- Trước khi đổi prompt cho task mới: đọc model guide + task playbook upstream
  ([skills/tela](https://github.com/sfumato-ai/tela/tree/main/skills/tela)).
