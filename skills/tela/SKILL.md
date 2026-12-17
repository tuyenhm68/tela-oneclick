---
name: tela
description: Use an already-installed sfumato tela CLI on Windows to render MiniMax-H3 text-to-video clips with audio, check tela health, and compose custom renders. Assumes tela-oneclick setup is complete (tools\tela\bin\tela.exe and the t2v-turbo-int8 weights exist) — installation is out of scope. Includes the verified 8-step T2V recipe, prompt-file conventions and CLI guardrails, and points to the upstream model/task playbooks.
---

# tela — using the installed CLI

This skill is for **using** tela after setup. Installation is out of scope:
assume `tela-oneclick` already installed `tools\tela\bin\tela.exe` and the
`t2v-turbo-int8` weights. (If tela is missing, stop and let the user run the
installer; do not reinstall from this skill.)

Default layout from tela-oneclick (run commands from the repo root):

| What | Where |
|---|---|
| Binary | `tools\tela\bin\tela.exe` (or `tela` if it is on PATH) |
| Models | `%USERPROFILE%\.tela\models` (or the `-ModelsDir` used at install) |
| Cache | `$env:TELA_CACHE = "$PWD\tools\cache"` — set before direct calls |
| Output | `out\` |

## Check first (cheap)

```powershell
$env:TELA_CACHE = Join-Path $PWD 'tools\cache'
.\tools\tela\bin\tela.exe --version
.\tools\tela\bin\tela.exe doctor --json --models "$env:USERPROFILE\.tela\models"
```

Pass = exit 0 and `"ok": true`. `doctor` also reports GPU name, VRAM, CUDA
variant, model lists (`checkpoints`, `text_encoders`, `vaes`, `loras`) and
`missing_components`.

## Text-to-video — the verified recipe

3.0 s at 1280x704 with generated stereo audio, seed 42. On an RTX 3090:
75.5 s total, peak VRAM 22.34 GiB. 73 frames at 24 fps; use the 17k+5 frame
cadence (22, 39, 56, 73, 90, ...).

```powershell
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

What to change vs. what to keep for this tier:

- Change: `--prompt` (inline text or `@path\to\prompt.txt`), `--seed`, `--size`
  (multiples of 32), `--frames`, `-o`, `--audio generate|none`.
- Keep: `--checkpoint`, `--quant dit=int8 --quant text=int8`, the `:fold` LoRA,
  `--sampler euler --cfg 1.0 --shift 6/3`, the `--knots` ladder, `--spark on`.
- Never pass `--steps` and `--knots` together (mutually exclusive, last wins).
- Existing output files are never overwritten; tela auto-renames them
  (`my_video_00001.mp4`) unless `TELA_OVERWRITE=1`.

## Prompt rules (short form)

- Ready-made prompt files for every tela task (T2V, T2I, I2I, I2V, Ref2V, V2V, long
  video, Ideogram 4.6, ...) live in `prompts/examples/` — index in
  `prompts/examples/README.md`.
- Write prompts in **English** (except verbatim dialogue and visible text).
- Use `--prompt @prompts\your.txt` for multi-line/long prompts; a quoted
  one-line string works too.
- Simple non-speech T2V: one compact paragraph covering subject, action,
  camera move, light, lens/film look and the ambient sound (for example
  "Ambient sound of waves breaking on rocks and a low engine hum, no music.").
- Talking-head / speech: use the upstream 6-section prompt
  (`subject_definitions:`, `summary:`, `retention_analysis:`,
  `detailed_description:`, `overall_soundscape:`, `non_diegetic_music:`), with
  `(S1)` speaker ids and `<d>[English] ... </d>` around the verbatim words.
  Budget ~2–3 spoken words per second (a 73-frame / 3 s clip fits 6–9 words).
- Before composing anything non-trivial, read the upstream model guide and the
  task playbook (links below).

## Useful flags

| Flag | Notes |
|---|---|
| `--checkpoint <file>` | Bare name resolves in `<models>\diffusion_models`. |
| `--lora <file>:<strength>:fold` | INT8 checkpoints use `:fold` (0 ms). `:branch` is for INT4/NVFP4. |
| `--quant dit=int8 --quant text=int8` | Default full-fidelity INT8 stack. |
| `--size 1280x704` | WxH, multiples of 32. |
| `--frames 73` | 17k+5 cadence. |
| `--audio generate` | Synchronized 32 kHz stereo audio. |
| `--seed 42` | `-1` = random. |
| `--vram-budget 14745mb` | Example: 90% of a 16 GB card; tela streams, slower. |
| `--offline` | Forbid URL downloads. |
| `-o out\file.mp4` | Missing directories are auto-created. |
| `--metadata embed\|sidecar\|none` | Replay metadata (default `embed`). |
| `--from <file>` | Recreate an earlier render 1:1. |

Full flag list: `tela render --help` or the upstream `docs/cli.md`.

## Guardrails

- Do not run the installer again to "check". Use `tela doctor` (above).
- Do not pass `--preview off`; leave the default `auto`.
- Keep the sampler/LoRA/quant recipe above for tier `t2v-turbo-int8`. Do not
  switch to `lcm` or drop the turbo LoRA: the undistilled base checkpoint
  needs ~25 Euler steps without it.
- VRAM: the recipe peaked at 22.34 GiB on a 24 GB card. On <24 GB, add
  `--vram-budget <90% VRAM>mb` (the installer's own demo does this
  automatically; a manual render must add it yourself).
- Other model families (Ref2VA, Ideogram 4.6, upscalers, pi-H3, ...) are not
  part of this tier. If a checkpoint for them exists in the model root, read
  the matching upstream model guide + task playbook before using it.
- Never download or commit weights; the model root is the source of truth.

## If something fails

- `doctor` exit != 0 or `"ok": false`: read `missing_components`, then
  `cache.writable` / `spill.writable`. Setting `$env:TELA_CACHE` to a writable
  directory (e.g. `tools\cache`) fixes the cache/spill case.
- CUDA out of memory: lower `--size` or `--frames`, add `--vram-budget`, or
  close other GPU apps.
- Model not found: make sure `--models` points at the installed root (it needs
  `diffusion_models\`, `text_encoders\`, `vae\`, `loras\`).

## Read next (upstream, authoritative)

- Skill: <https://github.com/sfumato-ai/tela/blob/main/skills/tela/SKILL.md>
- MiniMax-H3 model guide: <https://github.com/sfumato-ai/tela/blob/main/skills/tela/models/minimax-h3.md>
- T2V task playbook: <https://github.com/sfumato-ai/tela/blob/main/skills/tela/tasks/minimax-h3/t2v.md>
- CLI + server docs: <https://github.com/sfumato-ai/tela/blob/main/docs/cli.md>
- Repo-level agent notes: `../../AGENTS.md`
