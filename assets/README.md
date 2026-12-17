# Assets — input tham chiếu cho prompt mẫu

Toàn bộ media ở đây được tạo riêng cho repo này (không lấy từ bên thứ ba):
ảnh do **tela H3-Image INT8** sinh, video do **tela FL2VA INT8 turbo 8-step** sinh,
mask làm bằng PIL, cắt/ghép bằng ffmpeg, giọng nói bằng Windows SAPI TTS.

Dùng với `prompts/examples/` — copy đường dẫn vào các flag tương ứng
(`--ref`, `--first-frame`, `--last-frame`, `--canvas`, `--mask`, `--audio`, `--dub`...).

`manifest.json` (cùng thư mục) liệt kê mọi file: kích thước, width/height, frames,
sha256 — dùng để kiểm tra tính toàn vẹn.

## Ảnh (1024×1024 PNG)

| File | Nội dung | Dùng cho |
|---|---|---|
| `portrait_cafe.png` | Phụ nữ ~30 tuổi tóc nâu, áo len charcoal, ngồi bàn cafe cạnh **tách espresso trắng + đĩa** | `h3-i2i-face-ref`, `h3-i2i-inpaint`, `h3-i2i-facefix` (canvas), các prompt Ideogram edit (aperol, laugh, relight, outfit-2ref, 3ref, chain, mug) |
| `character_sheet.png` | Character turnaround 3 panel: full-body front, back, close-up portrait; cùng cô gái áo charcoal | `h3-ref2v-swap` (Picture 1), `h3-i2i-facefix` (Picture 1), `ideogram-edit-sheet` (ref 1) |
| `outfit.png` | Flat-lay: tank top đen + mini skirt da đen | `ideogram-edit-outfit-2ref` (ref 2), `ideogram-edit-sheet` (ref 2), `ideogram-edit-3ref` (ref 2) |
| `courtyard.png` | Sân đá yên tĩnh, đài phun nước nhỏ, cửa vòm | `ideogram-edit-3ref` (ref 3) |
| `rainy_cafe.png` | Mưa trên cửa kính quán cafe lúc chạng vạng | `h3-i2v-loop` (first == last frame) |
| `bottle.png` | Chai nước hoa thuỷ tinh hổ phách | `h3-i2i-multi-ref` (Picture 1) |
| `plinth.png` | Bệ đá travertine | `h3-i2i-multi-ref` (Picture 2) |
| `speaker2_man.png` | Nam ~30 tuổi, tóc ngắn, áo sơ mi xanh, ngồi cafe | `h3-ref2v-multi-speaker` (Picture 2; Picture 1 = `portrait_cafe.png`) |

## Video

| File | Thông số | Nội dung / dùng cho |
|---|---|---|
| `guide_demo.mp4` | 1280×704, 73 frame, 24 fps, 3.04 s, H.264 + AAC stereo | Clip "xe mui trần đỏ ven biển" (từ `prompts/t2v_demo.txt`). Dùng làm guide cho `h3-ref2v-swap`, `h3-v2v-dub`, `h3-v2v-inpaint`, `h3-extend`; cũng là video test upscale |
| `guide_walk.mp4` | 1280×704, 73 frame, 24 fps, 3.04 s, H.264 + AAC | Người phụ nữ váy linen đi trong sân đá (guide thứ 2) — cho `h3-ref2v-multi-video` |
| `source_226.mp4` | 1280×704, **226 frame**, 9.42 s, H.264 + AAC | Loop của `guide_demo.mp4` (3 lần) — source dài cho ví dụ `h3-v2v-edit` (`--frames 226 --pins 12,190`) |
| `edited_f12.png`, `edited_f190.png` | 1280×704 | Frame 12 & 190 của `source_226.mp4` — "edited keyframes" placeholder cho ví dụ Viggle Remake edit |
| `frame_start.png`, `frame_end.png` | 1280×704 | Frame đầu / cuối của `guide_demo.mp4` — cho `h3-i2v-transition` |
| `mask_coat.mp4`, `mask_face.mp4` | 1024×1024, 73 frame, grayscale | Mask video tĩnh — cho `h3-v2v-inpaint` / `h3-v2v-facefix` |

## Mask (PNG, 1024×1024, ảnh xám — KHÔNG phải alpha)

| File | Vùng trắng (255 = regenerate) | Dùng cho |
|---|---|---|
| `mask_coat.png` | Vùng áo len (polygon ~35% ảnh) trên `portrait_cafe.png` | `h3-i2i-inpaint` (canvas = `portrait_cafe.png`) |
| `mask_face.png` | Vùng mặt (ellipse ~6% ảnh) | `h3-i2i-facefix` |

Đã chừa vùng cho `:grow=8:feather=12` (hoặc `:grow=16:feather=12` cho facefix).

## Audio

| File | Nội dung | Dùng cho |
|---|---|---|
| `voice1.wav` | Giọng nữ — "Did you bring the map?" | `h3-ref2v-multi-speaker` (Audio 1) |
| `voice2.wav` | Giọng nam — "It is in my bag." | `h3-ref2v-multi-speaker` (Audio 2) |

## Ghi chú về định dạng

- Ảnh PNG 1024×1024 (bội số 32), video 1280×704, 24 fps, frame theo nhịp `17k+5`.
- Mask trắng = vùng cần sửa (như `--mask` của tela); dùng ảnh xám **RGB luminance**, không dùng alpha.
- `guide_demo.mp4` có audio → dùng `--audio forced` được; `guide_walk.mp4` cũng có audio.
- Có thể dùng `assets/portrait_cafe.png` làm canvas + `mask_coat.png` để test inpaint;
  `character_sheet.png` + `guide_demo.mp4` cho swap; `rainy_cafe.png` cho loop...
