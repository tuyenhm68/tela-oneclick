#requires -Version 5.1
<#
.SYNOPSIS
    Smoke-test an installed tela-oneclick setup (tier t2v-turbo-int8).

.DESCRIPTION
    Runs, in order:
      1. tela --version
      2. tela doctor --json --models <ModelsDir>   (must report ok=true)
      3. T2V  : 22 frames @ 736x416, 8-step turbo recipe, prompt h3-t2v-compact.txt
      4. I2V  : same, --first-frame assets\frame_start.png, prompt h3-i2v-smoke-demo.txt

    Exit 0 = all checks passed. Logs: logs\smoke-*.log, outputs: out\smoke\*.

    Requires the installed default tier (FL2VA INT8 + Qwen3-VL INT8 + VAEs + LoRA).

.PARAMETER ModelsDir
    Model root. Default: $env:TELA_MODELS, else %USERPROFILE%\.tela\models.

.PARAMETER TelaExe
    tela executable. Default: .\tools\tela\bin\tela.exe.

.PARAMETER DoctorOnly
    Run only the cheap checks (version + doctor), no renders.

.PARAMETER SkipI2V
    Skip the I2V render (only the T2V render is run).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke.ps1 -ModelsDir "F:\Comfy-Desktop\ComfyUI-Shared\models"
#>
[CmdletBinding()]
param(
    [string]$ModelsDir = '',
    [string]$TelaExe = '',
    [switch]$DoctorOnly,
    [switch]$SkipI2V
)

# PowerShell 5.1 turns a native program's stderr into ErrorRecords; with
# 'Stop' + redirection that would abort on tela's normal progress output.
# Use 'Continue' here; explicit checks below decide pass/fail.
$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot

if (-not $ModelsDir) {
    if ($env:TELA_MODELS) { $ModelsDir = $env:TELA_MODELS }
    else { $ModelsDir = Join-Path $env:USERPROFILE '.tela\models' }
}
if (-not $TelaExe) { $TelaExe = Join-Path $repo 'tools\tela\bin\tela.exe' }
if (-not (Test-Path -LiteralPath $TelaExe)) {
    throw ('tela.exe not found: ' + $TelaExe + ' — run install.ps1 first (or pass -TelaExe)')
}
if (-not (Test-Path -LiteralPath $ModelsDir)) { throw ('ModelsDir not found: ' + $ModelsDir) }
if (-not $env:TELA_CACHE) { $env:TELA_CACHE = Join-Path $repo 'tools\cache' }
New-Item -ItemType Directory -Force -Path $env:TELA_CACHE | Out-Null

$outDir = Join-Path $repo 'out\smoke'
$logDir = Join-Path $repo 'logs'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$script:failures = 0

function Step([string]$Name) { Write-Host ''; Write-Host ('== ' + $Name) -ForegroundColor Cyan }
function Pass([string]$Name) { Write-Host ('[PASS] ' + $Name) -ForegroundColor Green }
function Fail([string]$Name, [string]$Why) {
    $script:failures++
    Write-Host ('[FAIL] ' + $Name + ' — ' + $Why) -ForegroundColor Red
}
function Show-LogTail([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        Write-Host ('--- tail of ' + $Path + ' ---')
        Get-Content -LiteralPath $Path -Tail 15 | ForEach-Object { Write-Host $_ }
    }
}

Write-Host ('tela-oneclick smoke test — models: ' + $ModelsDir)
Write-Host ('tela: ' + $TelaExe)

# ----- 1. version ---------------------------------------------------------
Step 'tela --version'
$ver = (& $TelaExe --version 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -eq 0 -and $ver) { Pass ('version: ' + $ver) }
else { Fail 'version' ('exit ' + $LASTEXITCODE + ' ' + $ver) }

# ----- 2. doctor ----------------------------------------------------------
Step 'tela doctor --json'
$doc = $null
try {
    $doc = ((& $TelaExe doctor --json --models $ModelsDir 2>$null) | Out-String) | ConvertFrom-Json
} catch { }
if ($doc -and $doc.ok -eq $true) {
    $gpuName = $doc.gpu.name
    $vramGb = [math]::Round($doc.gpu.vram_total_mb / 1024.0, 1)
    Pass ('doctor ok — ' + $gpuName + ' / ' + $vramGb + ' GB')
} else {
    Fail 'doctor' ('ok != true (run: tela doctor --json --models "' + $ModelsDir + '")')
}

# ----- 3/4. quick renders -------------------------------------------------
if (-not $DoctorOnly -and $script:failures -eq 0) {
    $common = @(
        'render', '--models', $ModelsDir,
        '--checkpoint', 'minimax_h3_fl2va_pruned_int8_convrot.safetensors',
        '--quant', 'dit=int8', '--quant', 'text=int8', '--spark', 'on',
        '--lora', 'minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1.0:fold',
        '--sampler', 'euler', '--cfg', '1.0', '--shift', '6/3',
        '--knots', '1.0,0.976744,0.947368,0.909091,0.857143,0.782609,0.666667,0.461538,0.0',
        '--size', '736x416', '--frames', '22', '--audio', 'generate', '--seed', '42'
    )

    # --- T2V ---
    Step 'T2V smoke: 22 frames, 736x416, 8-step turbo'
    $t2vOut = Join-Path $outDir 't2v_smoke.mp4'
    $t2vLog = Join-Path $logDir 'smoke-t2v.log'
    $t2vArgs = $common + @('--prompt', ('@' + (Join-Path $repo 'prompts\examples\h3-t2v-compact.txt')), '-o', $t2vOut)
    Write-Host ('log: ' + $t2vLog)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & $TelaExe @t2vArgs *> $t2vLog
    $code = $LASTEXITCODE
    $sw.Stop()
    if ($code -eq 0 -and (Test-Path -LiteralPath $t2vOut) -and (Get-Item -LiteralPath $t2vOut).Length -gt 0) {
        Pass ('T2V render (' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s) -> ' + $t2vOut)
    } else {
        Fail 'T2V render' ('exit ' + $code + ' (log: ' + $t2vLog + ')')
        Show-LogTail $t2vLog
    }

    # --- I2V ---
    if (-not $SkipI2V -and $script:failures -eq 0) {
        Step 'I2V smoke: --first-frame assets\frame_start.png, 22 frames, 736x416'
        $i2vOut = Join-Path $outDir 'i2v_smoke.mp4'
        $i2vLog = Join-Path $logDir 'smoke-i2v.log'
        $i2vArgs = $common + @(
            '--first-frame', (Join-Path $repo 'assets\frame_start.png'),
            '--prompt', ('@' + (Join-Path $repo 'prompts\examples\h3-i2v-smoke-demo.txt')),
            '-o', $i2vOut
        )
        Write-Host ('log: ' + $i2vLog)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        & $TelaExe @i2vArgs *> $i2vLog
        $code = $LASTEXITCODE
        $sw.Stop()
        if ($code -eq 0 -and (Test-Path -LiteralPath $i2vOut) -and (Get-Item -LiteralPath $i2vOut).Length -gt 0) {
            Pass ('I2V render (' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' s) -> ' + $i2vOut)
        } else {
            Fail 'I2V render' ('exit ' + $code + ' (log: ' + $i2vLog + ')')
            Show-LogTail $i2vLog
        }
    }
}

Write-Host ''
if ($script:failures -eq 0) {
    Write-Host 'SMOKE TEST PASSED' -ForegroundColor Green
    exit 0
}
Write-Host ('SMOKE TEST FAILED (' + $script:failures + ' check(s))') -ForegroundColor Red
exit 1
