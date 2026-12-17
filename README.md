# tela-oneclick

Bộ cài "một cú nhấp" cho [sfumato tela](https://github.com/sfumato-ai/tela) trên Windows:
tự cài binary `tela`, `ffmpeg`, tải weights theo manifest có SHA256, chạy `tela doctor`
và mời bạn render video demo Text-to-Video + audio. Tự nhận diện GPU 30/40/50 series,
tự cài VC++ runtime nếu thiếu và tự thêm `--vram-budget` khi VRAM thấp hơn yêu cầu tier.

> Đây là dự án bên ngoài, không chính thức và không liên kết với sfumato-ai.
> Script chỉ tải bản phát hành và weights từ nguồn gốc của họ; không phân phối lại weights.

## Yêu cầu

- Windows 10/11 **64-bit**, PowerShell 5.1 (có sẵn trong Windows).
- GPU NVIDIA RTX 30/40/50 (sm_86 / sm_89 / sm_120). RTX 20 (sm_75) cần build tela từ source.
- NVIDIA driver có CUDA UMD >= 12.8 (cu128), hoặc >= 13.0 (cu134, tự chọn).
  **Phải cài driver NVIDIA trước** (installer không cài driver); CUDA Toolkit không cần.
- Khoảng 65 GB đĩa trống (weights ~49.8 GiB + tools ~1.5 GB).
- Có Internet. Tier demo khuyên dùng GPU 24 GB VRAM trở lên; nếu VRAM thấp hơn, installer
  tự thêm `--vram-budget` = 90% VRAM (chạy streaming, chậm hơn; chưa test trên card <24 GB).
- Runtime MSVC 2015-2022 x64 (`MSVCP140.dll`, `MSVCP140_ATOMIC_WAIT.dll`, `VCRUNTIME140*.dll`)
  được installer tự kiểm tra và tải `vc_redist.x64.exe` từ Microsoft khi thiếu (sẽ hiện UAC).

## Bắt đầu nhanh

1. `git clone` repo này, hoặc tải ZIP (GitHub → Code → Download ZIP) rồi giải nén.
2. Double-click **`OneClick.cmd`**.
3. Đợi script chạy: tải tela → ffmpeg → weights (~50 GiB) → `tela doctor` → hỏi
   "Run the T2V demo now?" → bấm Enter (Yes).

Kết thúc: video nằm ở `out\t2v_demo.mp4` (1280x704, 73 frame ≈ 3.0 s, có tiếng, seed 42).

Muốn render demo lần nữa: double-click **`Run-Demo.cmd`**.

## Cho AI agent

Repo có sẵn hướng dẫn cho coding agent / Agent Skills:

- [`AGENTS.md`](AGENTS.md) — quy trình non-interactive (`-NoPrompt`), flag, guardrail.
- [`skills/tela/SKILL.md`](skills/tela/SKILL.md) — **skill sử dụng tela** (giả định đã cài xong):
  doctor, recipe T2V đã kiểm chứng, prompt, flag, guardrail.
- `CLAUDE.md` trỏ về `AGENTS.md`.

Cài skill (tuỳ chọn): copy thư mục `skills/tela` vào `.claude/skills/` (Claude Code,
project) hoặc `~/.agents/skills/` (agent đọc Agent Skills). Hướng dẫn model/prompt/CLI chi
tiết vẫn là skill chính thức của tela:
[skills/tela/SKILL.md](https://github.com/sfumato-ai/tela/blob/main/skills/tela/SKILL.md).

## Prompt mẫu

[`prompts/examples/README.md`](prompts/examples/README.md) — thư viện prompt mẫu cho mọi
loại task tela hỗ trợ:

- **MiniMax-H3**: T2V (compact & thoại 6-section), T2I, I2I (face-ref, multi-ref, inpaint,
  facefix), I2V (first/last frame, loop), Ref2V (swap, multi-video, multi-speaker),
  V2V edit (Viggle Remake, inpaint, facefix, dub), long-video (`||` beats, extend,
  storyboard JSON).
- **Ideogram 4.6**: T2I poster 1K/2K, sửa ảnh local (`--snapback on`), relight
  (`--snapback off`), 2-ref outfit, turnaround sheet, 3-ref fusion, chain 3 bước.
- **Upscale / refmod / quantize / serve**: không cần prompt (ghi rõ trong README đó).

Dùng: `--prompt @prompts\examples\<file>.txt`.

## Input tham chiếu & smoke test

- [`assets/`](assets/README.md) — bộ input tham chiếu mẫu (ảnh, video guide, mask,
  audio voice) khớp với các prompt trong `prompts/examples/`; có `manifest.json`
  (kích thước + sha256) và bảng mapping trong README prompt.
- [`tests/smoke.ps1`](tests/smoke.ps1) — smoke test sau khi cài:
  `doctor` → T2V 22 frame → I2V 22 frame (736×416, dùng `assets\frame_start.png`).
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke.ps1
  # chỉ check nhanh: thêm -DoctorOnly
  ```
  Exit 0 = pass; log ở `logs\smoke-*.log`, video ở `out\smoke\`.

## Dùng với weights có sẵn (ví dụ thư mục ComfyUI)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -ModelsDir "F:\Comfy-Desktop\ComfyUI-Shared\models"
```

Thư mục đó phải có dạng:

```text
<ModelsDir>/
├─ diffusion_models/
├─ text_encoders/
├─ vae/
└─ loras/
```

Installer đối chiếu từng file theo tên + kích thước: file nào có đủ thì giữ nguyên (không tải),
file nào thiếu thì tải bổ sung đúng tên vào thư mục đó. Thêm `-VerifyHash` nếu muốn kiểm
SHA256 cả những file đã có (đọc toàn bộ ~50 GiB, chậm hơn).

## Các tham số

| Tham số | Ý nghĩa |
|---|---|
| `-ModelsDir <dir>` | Thư mục model. Mặc định `$env:TELA_MODELS`, nếu không có thì `%USERPROFILE%\.tela\models`. |
| `-Tier <name>` | Tier trong `models.json`. Mặc định `t2v-turbo-int8`. |
| `-TelaVersion <tag>` | Bản tela cần cài. Mặc định `0.5.23`. |
| `-TelaDir <dir>` | Nơi cài tela (chứa `bin\tela.exe`). Mặc định `.\tools\tela`. |
| `-TelaExe <path>` | Dùng `tela.exe` có sẵn (ví dụ bản bạn tự build) thay vì tải. |
| `-CudaVariant cu128\|cu134` | Chọn biến thể release; mặc định tự suy ra từ driver. |
| `-SkipTela` / `-SkipFfmpeg` / `-SkipVcRuntime` / `-SkipModels` / `-SkipDemo` | Bỏ qua bước tương ứng. |
| `-RunDemo` | Chạy demo luôn, không hỏi. |
| `-DryRun` | In kế hoạch (GPU, trạng thái model, lệnh demo) rồi thoát; không tải/cài gì. |
| `-Force` | Tải lại model đã có; bỏ qua kiểm tra kiến trúc GPU. |
| `-NoPrompt` | Không hỏi gì (dùng khi chạy tự động). |
| `-VerifyHash` | Kiểm SHA256 cả file đã tồn tại. |

Ví dụ:

```powershell
.\install.ps1 -DryRun
.\install.ps1 -SkipModels -SkipDemo
.\install.ps1 -RunDemo -NoPrompt
```

## Script làm gì

1. **Pre-flight**: kiểm tra Windows 64-bit/10+, GPU (nvidia-smi), driver CUDA UMD,
   compute capability (chỉ nhận 8.6 = RTX 30xx, 8.9 = RTX 40xx, 12.0 = RTX 50xx), dung lượng đĩa.
2. **tela**: tải release GitHub đã pin (`tela-windows-x86_64-<variant>.zip`) vào `.\tools\tela`,
   chạy `tela --version`. Không cần CUDA Toolkit hay MSVC — chỉ cần driver.
3. **VC++ runtime**: kiểm tra 4 DLL `MSVCP140.dll`, `MSVCP140_ATOMIC_WAIT.dll`, `VCRUNTIME140.dll`,
   `VCRUNTIME140_1.dll` trong `System32`; thiếu thì tải `vc_redist.x64.exe` từ aka.ms và cài
   im lặng (`/install /quiet /norestart`, cần UAC).
4. **ffmpeg/ffprobe**: có trên PATH thì dùng; không có thì tải bản static gyan.dev vào
   `.\tools\ffmpeg`.
5. **Models**: đọc `models.json` (repo + size + sha256 + revision HF), tải từng file bằng
   `curl.exe --continue-at -` vào `<ModelsDir>/<subdir>/<name>`; tạo `.part` để resume,
   kiểm kích thước + SHA256 trước khi đổi tên.
6. **tela doctor**: gọi `tela doctor --json --models <ModelsDir>`; phải ra `"ok": true`.
7. **Demo**: gọi `tela render` với recipe T2V 8-step turbo INT8 (FL2VA + Qwen3-VL 32B INT8),
   73 frame, 1280x704, `--audio generate`, seed 42, prompt trong `prompts\t2v_demo.txt`.
   Nếu VRAM thực < `minVramGb` của tier (24 GB), installer tự thêm
   `--vram-budget <90% VRAM>mb` (ví dụ card 16 GB → `14745mb`) — streaming, chậm hơn.
8. Luôn ghi log vào `logs\setup-<timestamp>.log`.

Installer tự đặt `TELA_CACHE` vào `.\tools\cache` (nếu biến này chưa có) để cache prompt/spill nằm gọn trong repo.
Nếu `TELA_CACHE` bạn đặt sẵn mà không ghi được, `tela doctor` sẽ báo `ok=false` — bỏ biến đó rồi chạy lại.

Chạy lại installer nhiều lần an toàn (idempotent): file nào đúng thì bỏ qua.

## Model weights — tier `t2v-turbo-int8`

| Kind | File | Dung lượng | SHA256 |
|---|---|---|---|
| checkpoint | `diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors` | 20,970,379,616 | `e889202c…d03c47a` |
| text_encoder | `text_encoders/qwen3vl_32b_minimax_h3_int8_convrot.safetensors` | 27,141,342,152 | `bc2ced0f…be283923` |
| video_vae | `vae/minimax_h3_video_vae_int8_convrot.safetensors` | 2,811,065,184 | `52a2c8c7…c8e60c0e` |
| audio_vae | `vae/minimax_h3_audio_vae_fp32.safetensors` | 605,254,808 | `8e505d95…6ae4db48` |
| lora | `loras/minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` | 1,956,193,000 | `2339acdf…a5b2b111e` |

Tổng: 53,484,234,760 bytes (≈ 49.8 GiB).

- Nguồn: Hugging Face **Comfy-Org/MiniMax-H3**, pin revision `4b53a35191437de05370da548e59aeabe2a5a09a`
  (`https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/<revision>/<subdir>/<file>`).
- SHA256 lấy từ HF API (`lfs.oid`) — manifest có đủ hash đầy đủ; bảng trên rút gọn.
- Weights thuộc giấy phép của chủ sở hữu (xem model card trên Hugging Face). Repo này
  **không chứa weights** trong Git.

## Vì sao không có venv?

`tela` là **binary C++/CUDA**, không dùng Python khi chạy — không có venv, pip,
torch hay thư viện Python nào cần cài. Toàn bộ installer dùng PowerShell 5.1 + `curl.exe`
có sẵn trong Windows. Nếu sau này bạn tự thêm tool Python (ví dụ ComfyUI nodes trong repo
tela), hãy tạo venv riêng cho phần đó.

## Cấu trúc repo

```text
tela-oneclick/
├─ OneClick.cmd        # double-click: cài tất cả, hỏi chạy demo
├─ Run-Demo.cmd        # double-click: render lại demo
├─ install.ps1         # orchestrator chính
├─ models.json         # manifest weights (repo, size, sha256, revision)
├─ AGENTS.md           # hướng dẫn cho AI coding agent
├─ CLAUDE.md           # pointer → AGENTS.md
├─ skills/
│  └─ tela/SKILL.md   # skill sử dụng tela (giả định đã cài xong)
├─ prompts/
│  ├─ t2v_demo.txt     # prompt demo
│  └─ examples/        # thư viện prompt mẫu (mọi loại task) + README
├─ assets/             # input tham chiếu mẫu (ảnh/video/mask/wav) + README, manifest.json
├─ tests/
│  └─ smoke.ps1        # smoke test: doctor + T2V + I2V (22 frame)
├─ LICENSE             # MIT (chỉ cho script)
└─ .gitignore          # tools/, logs/, out/, models/ ...
```

Thư mục sinh ra khi chạy (đã gitignore): `tools/` (tela, ffmpeg, downloads),
`logs/`, `out/`.

## Xử lý sự cố

- **"nvidia-smi was not found"** — chưa có driver NVIDIA hoặc driver quá cũ; cài driver mới từ
  https://www.nvidia.com/Download/index.aspx (CUDA Toolkit không cần).
- **Thiếu DLL (`MSVCP140.dll` / `VCRUNTIME140.dll` …)** — installer tự tải và cài VC++ runtime;
  nếu UAC bị từ chối: cài tay từ https://aka.ms/vs/17/release/vc_redist.x64.exe rồi chạy lại.
- **Card < 24 GB VRAM** — installer tự thêm `--vram-budget` = 90% VRAM cho lệnh demo;
  chậm hơn do streaming. Chưa được test thực tế trên card <24 GB trong repo này.
- **"Compute capability … not covered"** — release chỉ có fatbin sm_86/89/120. RTX 20 (7.5),
  A100 (8.0)… cần build từ source (xem README tela) hoặc dùng `-Force` để thử.
- **Tải lỗi giữa chừng** — chạy lại `install.ps1`: file `.part` được `curl -C -` resume;
  file đã xong không tải lại. Có thể chạy lại bất cứ lúc nào.
- **`tela doctor` ok=false** — xem `missing_components`; chạy lại installer để tải bù.
  Nếu model đủ mà vẫn false, kiểm tra `cache.writable` / `spill.writable`: installer đặt
  `TELA_CACHE=.\tools\cache`; hãy chắc biến này (nếu bạn tự set) trỏ tới thư mục ghi được.
- **Không đủ đĩa** — installer báo chính xác còn thiếu bao nhiêu; dùng ổ khác qua `-ModelsDir`.
- **Windows Defender quét file 20 GB** — có thể chậm lần đầu; cân nhắc thêm thư mục models
  vào ngoại lệ (chỉ khi bạn tin nguồn nguồn tải).
- **Đường dẫn dài / có khoảng trắng** — đặt repo ở thư mục ngắn, ví dụ `C:\tela-oneclick`.
  Script đã quote đường dẫn, nhưng đường dẫn ngắn an toàn hơn.
- **HF 401/403** — repo `Comfy-Org/MiniMax-H3` là public; nếu Hugging Face yêu cầu token,
  đặt `$env:HF_TOKEN`. Các model gated (ví dụ Ideogram 4.6) phải tự accept license trên web.

## Ghi công

- `tela` — © sfumato-ai, [sfumato-ai/tela](https://github.com/sfumato-ai/tela), BUSL-1.1
  (miễn phí cho nghiên cứu/cá nhân và thương mại dưới 1M USD doanh thu; xem LICENSE của tela).
- Weights — theo giấy phép của chủ sở hữu trên Hugging Face.
- Script trong repo này — [MIT](LICENSE).

## Ghi chú phát triển

- Đã test trên: Windows 11, RTX 3090 24 GB, driver 610.88, CUDA UMD 13.3, PowerShell 5.1.
- Manifest đã đối chiếu với HF API ngày 2026-12-17 (size + sha256 + revision).
- Muốn thêm tier khác (ví dụ INT4 cho VRAM thấp hơn): thêm vào `models.json`, truyền
  `-Tier <name>`, nhớ dùng đúng tên file mà tela tự nhận diện.

### Đã kiểm chứng end-to-end (2026-12-17)

- `install.ps1` tải release `tela-windows-x86_64-cu134.zip` (tela 0.5.23), giải nén vào
  `tools\tela` và `tela --version` chạy OK.
- `tela doctor --json --models <thư mục ComfyUI-Shared>` → `"ok": true` (sau khi installer
  đặt `TELA_CACHE=.\tools\cache`).
- Demo chạy thật: 73 frame, 1280x704, `--audio generate` → `out\t2v_demo.mp4`
  (h264 1280x704 24 fps + AAC stereo, 3.04 s, 2.18 MB).
- Thời gian render: 75.5 s (DiT 49.4 s · encode 11.1 s · decode 5.4 s), peak VRAM 22.34 GiB.
- `-DryRun` hoạt động; các cờ `-SkipTela` / `-SkipModels` / `-SkipDemo` đã thử.
- Đã giả lập tier yêu cầu 32 GB (tạm sửa `minVramGb`) trên 3090 24 GB → installer tự thêm
  `--vram-budget 22118mb` và `tela --dry-run` chấp nhận (`vram_budget_bytes` đặt đúng).
  Việc cài VC++ runtime chỉ được kiểm tra khi runtime **đã có** (máy test không thiếu DLL).
