# AGENTS.md — instructions for AI agents

`tela-oneclick` is a **Windows-only** one-click installer for
[sfumato tela](https://github.com/sfumato-ai/tela), a C++/CUDA CLI inference
engine for MiniMax-H3 (video + audio), Ideogram 4.6 and upscalers.
This repository contains only the installer, the model manifest and prompts —
not tela's source code and not its weights.

## Read first

- This file.
- `README.md` (Vietnamese) — user-facing docs, parameters, troubleshooting.
- `skills/tela/SKILL.md` — how to USE the installed tela CLI (assumes setup is done).
- **Upstream tela Agent Skill** — the source of truth for models, prompts and
  CLI flags: <https://github.com/sfumato-ai/tela/blob/main/skills/tela/SKILL.md>.
  For any render you compose, first read its model guide
  (`models/<model>.md`) and task playbook (`tasks/<model>/<task>.md`).
  CLI reference: <https://github.com/sfumato-ai/tela/blob/main/docs/cli.md>.
  If the tela repo is cloned locally, use `skills/tela/` in that clone.

## Repo map

| Path | Purpose |
|---|---|
| `install.ps1` | Orchestrator: pre-flight → tela → VC++ runtime → ffmpeg → models → `tela doctor` → demo |
| `OneClick.cmd`, `Run-Demo.cmd` | Double-click wrappers for humans. They end in `pause`; **do not** call them from an agent. |
| `models.json` | Weight manifest for tier `t2v-turbo-int8`: HF repo, subdir, name, size, sha256, pinned revision |
| `prompts/t2v_demo.txt` | Prompt for the built-in demo |
| `skills/tela/SKILL.md` | Usage skill for the installed tela CLI (name/description frontmatter) |
| `prompts/examples/` | Prompt library for all task types (T2V/T2I/I2I/I2V/Ref2V/V2V/long-video, Ideogram 4.6) + README index |
| `assets/` | Synthetic reference inputs (images, guide videos, masks, voice WAVs) + README + manifest.json with sha256 |
| `tests/smoke.ps1` | Smoke test: doctor + T2V + I2V 22-frame renders (exit 0 = pass) |
| `tools/` | Created by the installer: `tela\bin\tela.exe`, `ffmpeg\`, `downloads\`, `cache\` |
| `logs\setup-*.log`, `out\` | Run logs and renders (both gitignored) |

## Agent workflow (non-interactive)

Pass `-NoPrompt` whenever you run `install.ps1` from an agent: otherwise it
calls `Read-Host` (demo question) and blocks forever.

1. **Plan — no side effects except a log file.**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -DryRun -NoPrompt
   ```
   Prints GPU/CC, CUDA variant, VC++ runtime state, model status, demo command.
2. **Install (idempotent; safe to re-run).**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -NoPrompt
   ```
   Exit `0` = success. Check `logs\setup-*.log` otherwise.
   It installs the pinned tela release into `tools\tela`, ensures the VC++
   runtime, ffmpeg and the ~49.8 GiB model set, then `doctor` must report
   `ok: true`. With `-NoPrompt` it stops after doctor and prints the demo
   command (it does not render).
3. **Render the demo.**
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -RunDemo -NoPrompt
   ```
   → `out\t2v_demo.mp4` (1280x704, 73 frames ≈ 3.0 s, with audio, seed 42).
   On an RTX 3090 it took 75.5 s and peaked at 22.34 GiB VRAM.
4. **Custom render** — call the installed binary directly:
   ```powershell
   $env:TELA_CACHE = Join-Path $PWD 'tools\cache'   # the installer sets this for its own process only
   .\tools\tela\bin\tela.exe render `
     --models "$env:USERPROFILE\.tela\models" `
     --checkpoint minimax_h3_fl2va_pruned_int8_convrot.safetensors `
     --quant dit=int8 --quant text=int8 --spark on `
     --lora minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1.0:fold `
     --sampler euler --cfg 1.0 --shift 6/3 `
     --knots 1.0,0.976744,0.947368,0.909091,0.857143,0.782609,0.666667,0.461538,0.0 `
     --size 1280x704 --frames 73 --audio generate --seed 42 `
     --prompt @prompts\t2v_demo.txt -o out\my_video.mp4
   ```
   Change `--prompt`, `--seed`, `--size`, `--frames`, `-o` as needed; the rest
   is the verified 8-step turbo recipe. Read the upstream skill before
   changing the prompt/format.
5. **Verify** at any time:
   ```powershell
   .\tools\tela\bin\tela.exe doctor --json --models <ModelsDir>
   ```
   Success = exit 0 and `"ok": true`. The installer's own `doctor` run is the
   gate before the demo.

## Flags an agent is likely to use

| Flag | Effect |
|---|---|
| `-NoPrompt` | Never prompt (required for automation). |
| `-DryRun` | Print the plan only; no downloads/installs. |
| `-ModelsDir <dir>` | Model root (may be an existing ComfyUI models folder). Default: `$env:TELA_MODELS` else `%USERPROFILE%\.tela\models`. |
| `-SkipTela` / `-SkipFfmpeg` / `-SkipVcRuntime` / `-SkipModels` / `-SkipDemo` | Skip that stage. |
| `-RunDemo` | Render without asking (combine with `-NoPrompt`). |
| `-Tier t2v-turbo-int8` | Default (the only tier in models.json). |
| `-TelaVersion 0.5.23` | Pinned tela release (default). |
| `-TelaExe <path>` | Use an existing tela.exe. |
| `-CudaVariant cu128\|cu134` | Override the auto choice. |
| `-Force` | Re-download models; ignore the GPU arch check. |
| `-VerifyHash` | SHA256-check existing model files (slow; reads ~50 GB). |

Quick health check without downloads: add
`-SkipTela -SkipFfmpeg -SkipModels -SkipDemo -NoPrompt`.

Smoke test after setup (reads `assets/` + `prompts/examples/`):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke.ps1 -ModelsDir <ModelsDir>
# cheap only: add -DoctorOnly ; skip I2V: add -SkipI2V
```

## Rules

- **Windows 10/11 x64 only.** This repo has no Ubuntu installer (upstream tela
  has `install.sh` for Linux; Ubuntu 22.04+ is required because of glibc 2.35).
- **No Python, no venv, no pip.** tela is a C++/CUDA executable. Do not create
  a virtualenv for it. The Python scripts in the tela repo are maintainer tooling.
- **Do not install or automate the NVIDIA driver.** The user installs their own
  driver. The installer only checks `nvidia-smi` / driver CUDA UMD ≥ 12.8 and
  prints a link when it is missing.
- GPU compute capability must be **8.6 (RTX 30xx), 8.9 (RTX 40xx) or 12.0
  (RTX 50xx)**; RTX 20xx (7.5) and A100 (8.0) need a source build.
  The installer picks `cu134` when the driver reports CUDA ≥ 13, else `cu128`.
- **VRAM:** tier `t2v-turbo-int8` recommends 24 GB. If the GPU has less, the
  installer appends `--vram-budget <90% of VRAM>mb` to the demo automatically
  (streaming; slower). Do not copy the 24 GB demo command verbatim to a
  16 GB card without a `--vram-budget`.
- **Never commit** weights (`*.safetensors`), `tools/`, `logs/`, `out/` — they
  are gitignored. Never redistribute weights; they come from Hugging Face
  `Comfy-Org/MiniMax-H3` at the pinned revision in `models.json`.
- tela's golden rules (from the upstream skill): keep the preview on
  (`--preview auto`, never `off`); never pass `--steps` and `--knots` together;
  sizes are positive multiples of 32; default quant is INT8; existing outputs
  are auto-renamed unless `TELA_OVERWRITE=1`.
- `install.ps1` sets `TELA_CACHE` to `tools\cache` for its own process only.
  Set it yourself before direct `tela` calls, or `doctor` may show
  `cache.writable=false` / `ok=false` on hosts where `~/.cache/tela` is not writable.
- Do not silently drop stages the user asked for; the `-Skip*` flags are there
  for deliberate reuse.

## After changing install.ps1

- Parse it with PowerShell 5.1 syntax, then run
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -DryRun -NoPrompt`.
- A real (cheap) flow test: add `-SkipTela -SkipFfmpeg -SkipModels -SkipDemo -NoPrompt`
  when tela/models already exist (exit 0 + doctor OK).
- Keep the script ASCII-only so Windows PowerShell 5.1 (ANSI file reading) is safe.
