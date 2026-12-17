#requires -Version 5.1
<#
.SYNOPSIS
    tela-oneclick installer for Windows.

.DESCRIPTION
    One-click setup for sfumato tela (C++/CUDA inference engine):
      1. checks 64-bit Windows, NVIDIA GPU / driver / disk
      2. installs the pinned tela release binary into .\tools\tela
      3. ensures the MSVC 2015-2022 x64 runtime that tela.exe/tela.dll import
      4. installs ffmpeg + ffprobe into .\tools\ffmpeg when missing
      5. downloads the pinned model weights into the model directory
      6. runs `tela doctor` and offers to render the demo video

    GPU detection is automatic: nvidia-smi compute capability must be
    8.6 (RTX 30xx), 8.9 (RTX 40xx) or 12.0 (RTX 50xx); the CUDA variant
    (cu128 / cu134) follows the driver CUDA version. When the GPU has less
    VRAM than the tier recommends, the demo command automatically gets
    --vram-budget <90% of total VRAM> (streaming mode, slower).

    tela is a single C++/CUDA binary: no Python, no virtualenv and no pip
    are needed.

.PARAMETER Tier
    Model tier from models.json. Default: t2v-turbo-int8.

.PARAMETER ModelsDir
    Model root directory (diffusion_models/, text_encoders/, vae/, loras/).
    Default: $env:TELA_MODELS, else %USERPROFILE%\.tela\models.
    Point this at an existing ComfyUI models folder to reuse files you have.

.PARAMETER TelaVersion
    GitHub release tag to install. Default: 0.5.23.

.PARAMETER TelaDir
    Where to install tela (contains bin\tela.exe). Default: .\tools\tela.

.PARAMETER TelaExe
    Path to an existing tela.exe to use instead of downloading.

.PARAMETER CudaVariant
    cu128 or cu134. Default: auto from the driver CUDA version.

.PARAMETER SkipTela
    Do not download tela; use an existing tela.exe if found.

.PARAMETER SkipFfmpeg
    Do not download ffmpeg even if missing from PATH.

.PARAMETER SkipVcRuntime
    Do not try to install the Microsoft Visual C++ 2015-2022 x64 runtime
    (tela.exe / tela.dll import MSVCP140.dll, MSVCP140_ATOMIC_WAIT.dll,
    VCRUNTIME140.dll and VCRUNTIME140_1.dll).

.PARAMETER SkipModels
    Do not check/download model weights.

.PARAMETER SkipDemo
    Never run the demo render (still prints the command).

.PARAMETER RunDemo
    Run the demo render without asking.

.PARAMETER DryRun
    Print the plan (GPU, model status, demo command) and exit.
    Nothing is downloaded, extracted or executed.

.PARAMETER Force
    Re-download models that already exist and ignore the GPU arch check.

.PARAMETER NoPrompt
    Never ask interactive questions (no Read-Host).

.PARAMETER VerifyHash
    Also SHA256-check model files that already exist (slow, reads the files).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -ModelsDir "F:\Comfy-Desktop\ComfyUI-Shared\models"

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -DryRun

.NOTES
    tela is (c) sfumato-ai and licensed under BUSL-1.1. This wrapper is MIT.
    Model weights are downloaded from their original Hugging Face repos and
    are governed by their own licenses. Nothing is redistributed here.
#>
[CmdletBinding()]
param(
    [string]$Tier = 't2v-turbo-int8',
    [string]$ModelsDir = '',
    [string]$TelaVersion = '0.5.23',
    [string]$TelaDir = '',
    [string]$TelaExe = '',
    [ValidateSet('', 'cu128', 'cu134')]
    [string]$CudaVariant = '',
    [switch]$SkipTela,
    [switch]$SkipFfmpeg,
    [switch]$SkipVcRuntime,
    [switch]$SkipModels,
    [switch]$SkipDemo,
    [switch]$RunDemo,
    [switch]$DryRun,
    [switch]$Force,
    [switch]$NoPrompt,
    [switch]$VerifyHash
)

$ErrorActionPreference = 'Stop'

$ScriptDir     = $PSScriptRoot
if (-not $ScriptDir) { $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$ToolsDir      = Join-Path $ScriptDir 'tools'
$LogsDir       = Join-Path $ScriptDir 'logs'
$OutDir        = Join-Path $ScriptDir 'out'
$DownloadsDir  = Join-Path $ToolsDir 'downloads'
$PromptFile    = Join-Path $ScriptDir 'prompts\t2v_demo.txt'
$ManifestPath  = Join-Path $ScriptDir 'models.json'

New-Item -ItemType Directory -Force -Path $LogsDir | Out-Null
$script:LogFile = Join-Path $LogsDir ('setup-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$script:DemoVramBudget = ''

# ---------------------------------------------------------------------------
# logging helpers
# ---------------------------------------------------------------------------

function Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $Message
    Write-Host $line
    try { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 } catch { }
}

function Section {
    param([string]$Title)
    Write-Host ''
    Write-Host ('=== ' + $Title + ' ===') -ForegroundColor Cyan
    try { Add-Content -LiteralPath $script:LogFile -Value ('=== ' + $Title + ' ===') -Encoding UTF8 } catch { }
}

function Format-Bytes {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N1} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} KB' -f ($Bytes / 1KB)) }
    return ('{0:N0} B' -f $Bytes)
}

# ---------------------------------------------------------------------------
# small system helpers
# ---------------------------------------------------------------------------

function Get-AvailableBytes {
    param([string]$Path)
    $full = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($full)
    $di = New-Object System.IO.DriveInfo($root)
    return $di.AvailableFreeSpace
}

function Get-NvidiaInfo {
    $smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if (-not $smi) { return $null }

    $raw = ''
    try { $raw = (& $smi.Source 2>$null | Out-String) } catch { return $null }
    if ($LASTEXITCODE -ne 0) { return $null }

    $cudaMajor = -1
    $cudaMinor = -1
    if ($raw -match 'CUDA(?:\s+UMD)?\s+Version:\s*(\d+)\.(\d+)') {
        $cudaMajor = [int]$Matches[1]
        $cudaMinor = [int]$Matches[2]
    }

    $name = ''
    $vramMiB = 0
    $driver = ''
    $cc = ''

    try {
        $q = (& $smi.Source --query-gpu=name,memory.total,driver_version,compute_cap --format=csv,noheader 2>$null | Out-String)
        if ($LASTEXITCODE -eq 0 -and $q.Trim()) {
            $row = @($q.Trim() -split "`r?`n")[0]
            $p = @($row -split ',')
            if ($p.Count -ge 3) {
                $name = $p[0].Trim()
                $vramMiB = [int]($p[1] -replace '[^\d]', '')
                $driver = $p[2].Trim()
            }
            if ($p.Count -ge 4) { $cc = $p[3].Trim() }
        }
    } catch { }

    if (-not $name) {
        try {
            $q = (& $smi.Source --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>$null | Out-String)
            if ($LASTEXITCODE -eq 0 -and $q.Trim()) {
                $row = @($q.Trim() -split "`r?`n")[0]
                $p = @($row -split ',')
                if ($p.Count -ge 3) {
                    $name = $p[0].Trim()
                    $vramMiB = [int]($p[1] -replace '[^\d]', '')
                    $driver = $p[2].Trim()
                }
            }
        } catch { }
    }

    return [pscustomobject]@{
        Name       = $name
        VramMiB    = $vramMiB
        Driver     = $driver
        ComputeCap = $cc
        CudaMajor  = $cudaMajor
        CudaMinor  = $cudaMinor
    }
}

function Get-CurlExe {
    $c = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $sys = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (Test-Path -LiteralPath $sys) { return $sys }
    return ''
}

# ---------------------------------------------------------------------------
# download with resume
# ---------------------------------------------------------------------------

function Invoke-Download {
    param(
        [string]$Url,
        [string]$Destination,
        [int64]$ExpectedBytes = -1,
        [string]$Label = ''
    )
    if (-not $Label) { $Label = Split-Path -Leaf $Destination }
    $dir = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

    if (Test-Path -LiteralPath $Destination) {
        if ($ExpectedBytes -lt 0 -or (Get-Item -LiteralPath $Destination).Length -eq $ExpectedBytes) { return }
    }

    $part = $Destination + '.part'
    if (Test-Path -LiteralPath $part) {
        if ($ExpectedBytes -gt 0 -and (Get-Item -LiteralPath $part).Length -eq $ExpectedBytes) {
            Move-Item -LiteralPath $part -Destination $Destination -Force
            Log ('Using completed download: ' + $Label)
            return
        }
    }

    $sizeNote = ''
    if ($ExpectedBytes -gt 0) { $sizeNote = ' (' + (Format-Bytes $ExpectedBytes) + ')' }
    Log ('Downloading ' + $Label + $sizeNote + ' ...')
    Log ('  ' + $Url)

    $curl = Get-CurlExe
    if ($curl) {
        $curlArgs = @('--fail', '--location', '--retry', '3', '--retry-delay', '5', '--continue-at', '-', '--output', $part)
        if ($Host.Name -eq 'ConsoleHost' -and -not $NoPrompt) { $curlArgs += '--progress-bar' }
        & $curl @curlArgs $Url
        $code = $LASTEXITCODE
        if ($code -ne 0) { throw ('Download failed (curl exit ' + $code + '): ' + $Url) }
    } else {
        Log 'curl.exe not found; falling back to Invoke-WebRequest (no resume).'
        Invoke-WebRequest -Uri $Url -OutFile $part -UseBasicParsing
    }

    if (-not (Test-Path -LiteralPath $part)) { throw ('Download did not produce a file: ' + $part) }
    $got = (Get-Item -LiteralPath $part).Length
    if ($ExpectedBytes -gt 0 -and $got -ne $ExpectedBytes) {
        throw ('Size mismatch for ' + $Label + ': expected ' + $ExpectedBytes + ' bytes, got ' + $got + '. Re-run to resume.')
    }
    Move-Item -LiteralPath $part -Destination $Destination -Force
    Log ('Saved ' + $Label + ' -> ' + $Destination)
}

# ---------------------------------------------------------------------------
# tela binary
# ---------------------------------------------------------------------------

function Find-TelaExe {
    $cands = @()
    if ($TelaExe) { $cands += $TelaExe }
    if ($TelaDir) { $cands += (Join-Path $TelaDir 'bin\tela.exe') }
    $cands += (Join-Path $ToolsDir 'tela\bin\tela.exe')
    $cmd = Get-Command tela.exe -ErrorAction SilentlyContinue
    if ($cmd) { $cands += $cmd.Source }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    return ''
}

function Get-TelaVersionString {
    param([string]$Exe)
    $out = ''
    try { $out = (& $Exe --version 2>$null | Out-String).Trim() } catch { return '' }
    if ($LASTEXITCODE -ne 0) { return '' }
    return $out
}

function ConvertTo-ReleaseUrl {
    param([string]$Variant)
    $v = $TelaVersion.TrimStart('v')
    if ($TelaVersion -eq 'latest') {
        return ('https://github.com/sfumato-ai/tela/releases/latest/download/tela-windows-x86_64-' + $Variant + '.zip')
    }
    return ('https://github.com/sfumato-ai/tela/releases/download/v' + $v + '/tela-windows-x86_64-' + $Variant + '.zip')
}

function Install-Tela {
    param([string]$Variant)
    $v = $TelaVersion.TrimStart('v')
    $url = ConvertTo-ReleaseUrl -Variant $Variant
    $dest = $TelaDir
    if (-not $dest) { $dest = Join-Path $ToolsDir 'tela' }
    $zip = Join-Path $DownloadsDir ('tela-windows-x86_64-' + $Variant + '-' + $v + '.zip')

    Invoke-Download -Url $url -Destination $zip -Label ('tela ' + $v + ' (' + $Variant + ' release zip)')
    if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Force -Path $dest | Out-Null }
    Log ('Extracting ' + $zip + ' -> ' + $dest)
    Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force

    $exe = Join-Path $dest 'bin\tela.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        $found = Get-ChildItem -LiteralPath $dest -Recurse -Filter 'tela.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { $exe = $found.FullName } else { throw ('tela.exe not found after extraction in ' + $dest) }
    }
    Log ('Installed tela: ' + $exe)
    return $exe
}

# ---------------------------------------------------------------------------
# ffmpeg
# ---------------------------------------------------------------------------

function Find-FfmpegBinDir {
    $toolRoot = Join-Path $ToolsDir 'ffmpeg'
    if (Test-Path -LiteralPath $toolRoot) {
        $f = Get-ChildItem -LiteralPath $toolRoot -Recurse -Filter 'ffmpeg.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { return (Split-Path -Parent $f.FullName) }
    }
    return ''
}

function Ensure-Ffmpeg {
    $ff = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    $fp = Get-Command ffprobe.exe -ErrorAction SilentlyContinue
    if ($ff -and $fp) {
        Log ('ffmpeg found on PATH: ' + $ff.Source)
        return
    }

    $bin = Find-FfmpegBinDir
    if (-not $bin) {
        if ($SkipFfmpeg) {
            Log 'WARNING: ffmpeg/ffprobe not found and -SkipFfmpeg was set.'
            return
        }
        $url = 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
        $zip = Join-Path $DownloadsDir 'ffmpeg-release-essentials.zip'
        Invoke-Download -Url $url -Destination $zip -Label 'ffmpeg static build (gyan.dev)'
        $dest = Join-Path $ToolsDir 'ffmpeg'
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        Log 'Extracting ffmpeg ...'
        Expand-Archive -LiteralPath $zip -DestinationPath $dest -Force
        $bin = Find-FfmpegBinDir
        if (-not $bin) { throw 'ffmpeg.exe not found after extracting the ffmpeg zip' }
    }

    $env:Path = $bin + ';' + $env:Path
    Log ('Using ffmpeg from ' + $bin)
}

# ---------------------------------------------------------------------------
# MSVC 2015-2022 x64 runtime (tela.exe / tela.dll import these DLLs)
# ---------------------------------------------------------------------------

function Get-MissingVcRuntimeDlls {
    $sys = Join-Path $env:SystemRoot 'System32'
    $missing = @()
    foreach ($n in @('MSVCP140.dll', 'MSVCP140_ATOMIC_WAIT.dll', 'VCRUNTIME140.dll', 'VCRUNTIME140_1.dll')) {
        if (-not (Test-Path -LiteralPath (Join-Path $sys $n))) { $missing += $n }
    }
    return $missing
}

function Ensure-VcRuntime {
    $missing = @(Get-MissingVcRuntimeDlls)
    if ($missing.Count -eq 0) {
        Log 'MSVC 2015-2022 x64 runtime: present'
        return
    }
    Log ('MSVC 2015-2022 x64 runtime is missing: ' + ($missing -join ', '))
    if ($SkipVcRuntime) {
        Log 'WARNING: -SkipVcRuntime set; tela.exe may fail to start (missing DLL).'
        return
    }

    $url = 'https://aka.ms/vs/17/release/vc_redist.x64.exe'
    $exe = Join-Path $DownloadsDir 'vc_redist.x64.exe'
    Invoke-Download -Url $url -Destination $exe -Label 'Microsoft Visual C++ 2015-2022 x64 Redistributable'

    Log 'Installing the VC++ runtime (a UAC prompt may appear) ...'
    $proc = $null
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $argList = '/install /quiet /norestart'
        if ($isAdmin) {
            $proc = Start-Process -FilePath $exe -ArgumentList $argList -Wait -PassThru -WindowStyle Hidden
        } else {
            if ($NoPrompt) { throw 'administrator rights are required to install the VC++ runtime' }
            $proc = Start-Process -FilePath $exe -ArgumentList $argList -Verb RunAs -Wait -PassThru
        }
    } catch {
        throw ('Could not install the MSVC 2015-2022 x64 runtime automatically (' + $_.Exception.Message + '). Install it manually from ' + $url + ' and re-run.')
    }

    $code = $proc.ExitCode
    Log ('vc_redist exit code: ' + $code)
    if ($code -ne 0 -and $code -ne 1638 -and $code -ne 3010) {
        throw ('VC++ runtime installer failed (exit ' + $code + '). Install it manually from ' + $url + ' and re-run.')
    }

    $stillMissing = @(Get-MissingVcRuntimeDlls)
    if ($stillMissing.Count -gt 0) {
        throw ('VC++ runtime still missing after install (' + ($stillMissing -join ', ') + '). Install it manually from ' + $url + ' and re-run.')
    }
    Log 'VC++ runtime installed.'
}

# ---------------------------------------------------------------------------
# model manifest / downloads
# ---------------------------------------------------------------------------

function Read-Manifest {
    if (-not (Test-Path -LiteralPath $ManifestPath)) { throw ('models.json not found: ' + $ManifestPath) }
    return (Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-ModelStatus {
    param([string]$ModelsDirTarget)
    $manifest = Read-Manifest
    $tierProp = $manifest.tiers.PSObject.Properties[$Tier]
    if (-not $tierProp) { throw ("Unknown tier '" + $Tier + "' in models.json") }
    $tierObj = $tierProp.Value
    $rev = $manifest.revision
    if ($tierObj.revision) { $rev = $tierObj.revision }

    $files = @($tierObj.files)
    $missing = @()
    [int64]$missingBytes = 0
    $okCount = 0

    foreach ($f in $files) {
        $dest = Join-Path (Join-Path $ModelsDirTarget $f.subdir) $f.name
        $size = [int64]$f.size
        $present = $false
        if (Test-Path -LiteralPath $dest) {
            $len = (Get-Item -LiteralPath $dest).Length
            if ($len -eq $size) {
                if ($VerifyHash) {
                    Log ('Verifying sha256: ' + $f.name)
                    $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()
                    $present = ($h -eq ([string]$f.sha256).ToLowerInvariant())
                    if (-not $present) { Log ('SHA256 mismatch, will re-download: ' + $f.name) }
                } else {
                    $present = $true
                }
            } else {
                Log ('Wrong size (' + $len + ' != ' + $size + '): ' + $f.name)
            }
        }
        if ($present -and -not $Force) {
            Log ('OK   ' + $f.subdir + '/' + $f.name)
            $okCount++
            continue
        }
        $missing += $f
        $missingBytes += $size
    }

    return [pscustomobject]@{
        Manifest     = $manifest
        TierObj      = $tierObj
        Revision     = $rev
        Files        = $files
        Missing      = $missing
        MissingBytes = $missingBytes
        OkCount      = $okCount
    }
}

function Ensure-Models {
    param([string]$ModelsDirTarget)
    $status = Get-ModelStatus -ModelsDirTarget $ModelsDirTarget
    $missing = @($status.Missing)

    Log ('Models: ' + $status.OkCount + ' ok, ' + $missing.Count + ' to download, ' + (Format-Bytes $status.MissingBytes))
    if ($missing.Count -eq 0) { return }

    $free = Get-AvailableBytes $ModelsDirTarget
    if ($free -lt ($status.MissingBytes + 1GB)) {
        throw ('Not enough free disk space on ' + $ModelsDirTarget + ': need ' + (Format-Bytes $status.MissingBytes) + ' + 1 GB headroom, have ' + (Format-Bytes $free))
    }

    $errors = 0
    foreach ($f in $missing) {
        $dest = Join-Path (Join-Path $ModelsDirTarget $f.subdir) $f.name
        $url = 'https://huggingface.co/' + $f.repo + '/resolve/' + $status.Revision + '/' + $f.subdir + '/' + $f.name
        try {
            Log ('--- ' + $f.kind + ': ' + $f.name)
            Invoke-Download -Url $url -Destination $dest -ExpectedBytes ([int64]$f.size) -Label ([string]$f.name)
            if ($f.sha256) {
                Log 'Verifying sha256 ...'
                $h = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($h -ne ([string]$f.sha256).ToLowerInvariant()) {
                    Remove-Item -LiteralPath $dest -Force
                    throw ('SHA256 mismatch for ' + $f.name + ' (got ' + $h + '). Deleted; re-run to download again.')
                }
                Log 'SHA256 OK'
            }
        } catch {
            $errors++
            Log ('ERROR: ' + $_.Exception.Message)
        }
    }

    if ($errors -gt 0) {
        throw ('Model download finished with ' + $errors + ' error(s). Re-run the installer to resume.')
    }
    Log 'All model files downloaded and verified.'
}

# ---------------------------------------------------------------------------
# doctor + demo
# ---------------------------------------------------------------------------

function Invoke-Doctor {
    param([string]$Exe, [string]$ModelsDirTarget)
    Log 'Running: tela doctor --json'
    $json = (& $Exe doctor --json --models $ModelsDirTarget | Out-String)
    $code = $LASTEXITCODE
    $doc = $null
    try { $doc = $json | ConvertFrom-Json } catch { }

    if (-not $doc) { throw ('tela doctor did not return JSON (exit ' + $code + ').') }
    if ($code -ne 0 -or -not [bool]$doc.ok) {
        $missing = ''
        if ($doc.models -and $doc.models.missing_components) { $missing = (@($doc.models.missing_components) -join ', ') }
        throw ('tela doctor reports ok=false (exit ' + $code + '). Missing components: ' + $missing)
    }
    Log ('tela doctor OK - GPU: ' + $doc.gpu.name + ', VRAM ' + [math]::Round($doc.gpu.vram_total_mb / 1024, 1) + ' GB, kernel image: ' + $doc.gpu.kernel_image_ok)
}

function Get-DemoArgs {
    param([string]$ModelsDirTarget)
    $outFile = Join-Path $OutDir 't2v_demo.mp4'
    $a = @(
        'render',
        '--models', $ModelsDirTarget,
        '--checkpoint', 'minimax_h3_fl2va_pruned_int8_convrot.safetensors',
        '--quant', 'dit=int8',
        '--quant', 'text=int8',
        '--spark', 'on',
        '--lora', 'minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors:1.0:fold',
        '--sampler', 'euler',
        '--cfg', '1.0',
        '--shift', '6/3',
        '--knots', '1.0,0.976744,0.947368,0.909091,0.857143,0.782609,0.666667,0.461538,0.0',
        '--size', '1280x704',
        '--frames', '73',
        '--audio', 'generate',
        '--seed', '42',
        '--prompt', ('@' + $PromptFile)
    )
    if ($script:DemoVramBudget) { $a += @('--vram-budget', $script:DemoVramBudget) }
    $a += @('-o', $outFile)
    return $a
}

function Format-Arg {
    param([string]$Value)
    if ($Value -match '[\s"]') { return '"' + ($Value -replace '"', '\"') + '"' }
    return $Value
}

function Format-CommandLine {
    param([string]$Exe, [string[]]$Arguments)
    $parts = @($Exe) + $Arguments
    return (($parts | ForEach-Object { Format-Arg $_ }) -join ' ')
}

# ---------------------------------------------------------------------------
# dry run plan
# ---------------------------------------------------------------------------

function Show-Plan {
    param([string]$Variant, [string]$GpuLine)

    Write-Host ''
    Write-Host 'DRY RUN - nothing will be downloaded or installed.' -ForegroundColor Yellow
    Log ('[dry-run] GPU: ' + $GpuLine)
    Log ('[dry-run] CUDA variant: ' + $Variant)

    $found = Find-TelaExe
    if ($found) {
        Log ('[dry-run] tela exe found: ' + $found + ' (' + (Get-TelaVersionString $found) + ')')
    } elseif ($SkipTela) {
        Log '[dry-run] tela not found (-SkipTela set)'
    } else {
        Log ('[dry-run] would install tela ' + $TelaVersion + ' (' + $Variant + ') -> ' + (ConvertTo-ReleaseUrl -Variant $Variant))
    }

    $ff = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
    $ffp = Get-Command ffprobe.exe -ErrorAction SilentlyContinue
    if (($ff -and $ffp) -or (Find-FfmpegBinDir)) {
        Log '[dry-run] ffmpeg: present'
    } else {
        Log '[dry-run] ffmpeg: would download https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip'
    }

    $vcMissing = @(Get-MissingVcRuntimeDlls)
    if ($vcMissing.Count -eq 0) {
        Log '[dry-run] MSVC 2015-2022 x64 runtime: present'
    } else {
        Log ('[dry-run] MSVC 2015-2022 x64 runtime: MISSING (' + ($vcMissing -join ', ') + ') -> would download vc_redist.x64.exe and install it (UAC)')
    }

    try {
        $status = Get-ModelStatus -ModelsDirTarget $ModelsDir
        foreach ($f in @($status.Files)) {
            $dest = Join-Path (Join-Path $ModelsDir $f.subdir) $f.name
            $state = 'DOWNLOAD'
            if (Test-Path -LiteralPath $dest) {
                if ((Get-Item -LiteralPath $dest).Length -eq [int64]$f.size) { $state = 'OK' }
            }
            Log ('[dry-run] ' + $state + '  ' + $f.subdir + '/' + $f.name + '  ' + (Format-Bytes $f.size))
        }
        Log ('[dry-run] models: ' + $status.OkCount + ' present, ' + @($status.Missing).Count + ' missing (' + (Format-Bytes $status.MissingBytes) + ')')
    } catch {
        Log ('[dry-run] model manifest error: ' + $_.Exception.Message)
    }

    $demoExe = 'tela.exe'
    if ($found) { $demoExe = $found }
    $demoArgs = Get-DemoArgs -ModelsDirTarget $ModelsDir
    Write-Host ''
    Write-Host 'Demo command:' -ForegroundColor Yellow
    Write-Host (Format-CommandLine -Exe $demoExe -Arguments $demoArgs)
    Log '[dry-run] complete; nothing was changed (except this log file).'
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

function Invoke-Main {
    Log ('tela-oneclick | tier=' + $Tier + ' | tela ' + $TelaVersion + ' | dry-run=' + [bool]$DryRun)
    Log ('Script dir: ' + $ScriptDir)

    if (-not [Environment]::Is64BitOperatingSystem) { throw 'tela-oneclick needs 64-bit Windows.' }
    if ([Environment]::OSVersion.Version.Major -lt 10) { throw 'tela-oneclick needs Windows 10 or newer.' }

    # ----- resolve model directory -----
    if (-not $ModelsDir) {
        if ($env:TELA_MODELS) { $ModelsDir = $env:TELA_MODELS }
        else { $ModelsDir = Join-Path $env:USERPROFILE '.tela\models' }
    }
    $ModelsDir = [System.IO.Path]::GetFullPath($ModelsDir)
    Log ('Models dir: ' + $ModelsDir)
    if (-not $DryRun -and -not (Test-Path -LiteralPath $ModelsDir)) { New-Item -ItemType Directory -Force -Path $ModelsDir | Out-Null }

    # ----- pre-flight: GPU / driver / compute capability -----
    Section 'Pre-flight'
    $gpu = Get-NvidiaInfo
    if (-not $gpu) { throw 'nvidia-smi was not found. Install the NVIDIA driver first (https://www.nvidia.com/Download/index.aspx), then re-run this installer. The CUDA Toolkit is NOT needed.' }
    if (-not $gpu.Name) { throw 'nvidia-smi returned no GPU. Install or repair the NVIDIA driver (https://www.nvidia.com/Download/index.aspx) and re-run.' }

    $vramGb = [math]::Round($gpu.VramMiB / 1024.0, 1)
    $gpuLine = $gpu.Name + ', ' + $vramGb + ' GB VRAM, driver ' + $gpu.Driver + ', compute capability ' + $gpu.ComputeCap
    Log ('GPU: ' + $gpuLine)

    if ($gpu.CudaMajor -ge 0) {
        Log ('Driver CUDA UMD version: ' + $gpu.CudaMajor + '.' + $gpu.CudaMinor)
        if ($gpu.CudaMajor -lt 12 -or ($gpu.CudaMajor -eq 12 -and $gpu.CudaMinor -lt 8)) {
            throw ('NVIDIA driver CUDA ' + $gpu.CudaMajor + '.' + $gpu.CudaMinor + ' is older than 12.8. Update the NVIDIA driver (https://www.nvidia.com/Download/index.aspx) and re-run.')
        }
    } else {
        Log 'Could not read the CUDA version from nvidia-smi; assuming cu128.'
    }

    $variant = $CudaVariant
    if (-not $variant) {
        if ($gpu.CudaMajor -ge 13) { $variant = 'cu134' } else { $variant = 'cu128' }
    }
    Log ('Release variant: ' + $variant)

    if ($gpu.ComputeCap -and $gpu.ComputeCap -match '^\d+\.\d+$') {
        $supportedCc = @('8.6', '8.9', '12.0')
        if ($supportedCc -notcontains $gpu.ComputeCap) {
            if ($Force) {
                Log ('WARNING: compute capability ' + $gpu.ComputeCap + ' is not in the prebuilt fatbin list (' + ($supportedCc -join ', ') + '); continuing because -Force was set.')
            } else {
                throw ('Compute capability ' + $gpu.ComputeCap + ' is not covered by the prebuilt release fatbins (' + ($supportedCc -join ', ') + '). RTX 20 series (7.5) and other architectures need a source build with -DCMAKE_CUDA_ARCHITECTURES. Use -Force to try anyway.')
            }
        }
    } else {
        Log 'WARNING: could not read compute capability from nvidia-smi; continuing.'
    }

    # ----- tier VRAM requirement -> automatic --vram-budget for smaller cards -----
    $script:DemoVramBudget = ''
    try {
        $mf = Read-Manifest
        $tprop = $mf.tiers.PSObject.Properties[$Tier]
        if ($tprop -and $tprop.Value.minVramGb) {
            $minVramGb = [double]$tprop.Value.minVramGb
            if ($gpu.VramMiB -gt 0 -and ($gpu.VramMiB / 1024.0) -lt $minVramGb) {
                $budgetMb = [int][math]::Floor($gpu.VramMiB * 0.9)
                $script:DemoVramBudget = ('' + $budgetMb + 'mb')
                Log ('WARNING: tier ' + $Tier + ' recommends ' + $minVramGb + ' GB VRAM, this GPU has ' + $vramGb + ' GB. Adding --vram-budget ' + $script:DemoVramBudget + ' to the demo (streaming, slower).')
            }
        }
    } catch { }

    $freeBefore = Get-AvailableBytes $ModelsDir
    Log ('Free space on models drive: ' + (Format-Bytes $freeBefore))

    if ($DryRun) {
        Show-Plan -Variant $variant -GpuLine $gpuLine
        return
    }

    # Keep the tela cache (prompt embeddings, spill files) inside the repo so
    # the install is self-contained. Also avoids hosts where ~/.cache/tela is
    # not writable (tela doctor then reports ok=false).
    if (-not $env:TELA_CACHE) { $env:TELA_CACHE = Join-Path $ToolsDir 'cache' }
    if (-not (Test-Path -LiteralPath $env:TELA_CACHE)) { New-Item -ItemType Directory -Force -Path $env:TELA_CACHE | Out-Null }
    Log ('TELA_CACHE: ' + $env:TELA_CACHE)

    # ----- VC++ runtime needed by tela.exe / tela.dll -----
    Section 'runtime'
    Ensure-VcRuntime

    # ----- tela binary -----
    Section 'tela'
    $tela = Find-TelaExe
    if ($tela) {
        $vs = Get-TelaVersionString $tela
        Log ('Found tela: ' + $tela + ' (' + $vs + ')')
        if ($SkipTela) { }
        elseif ($TelaVersion -ne 'latest' -and $vs -notmatch [regex]::Escape($TelaVersion.TrimStart('v'))) {
            Log ('Version mismatch (want ' + $TelaVersion + '); installing pinned release.')
            $tela = ''
        }
    }
    if (-not $tela) {
        if ($SkipTela) { throw 'No tela.exe found and -SkipTela was set. Run without -SkipTela or pass -TelaExe.' }
        $tela = Install-Tela -Variant $variant
    }
    $telaCheck = Get-TelaVersionString $tela
    if (-not $telaCheck) { throw ('tela.exe does not run: ' + $tela) }
    Log ('Using ' + $telaCheck)

    # ----- ffmpeg -----
    Section 'ffmpeg'
    Ensure-Ffmpeg

    # ----- models -----
    if ($SkipModels) {
        Section 'models (skipped)'
    } else {
        Section 'models'
        Ensure-Models -ModelsDirTarget $ModelsDir
    }

    # ----- doctor -----
    Section 'tela doctor'
    Invoke-Doctor -Exe $tela -ModelsDirTarget $ModelsDir

    # ----- demo -----
    Section 'demo'
    $demoArgs = Get-DemoArgs -ModelsDirTarget $ModelsDir
    Write-Host ''
    Write-Host 'Demo command:' -ForegroundColor Yellow
    Write-Host (Format-CommandLine -Exe $tela -Arguments $demoArgs)
    Write-Host ''

    if ($SkipDemo) { Log 'Skipping demo (-SkipDemo).'; return }

    if (-not $RunDemo) {
        if ($NoPrompt) { Log 'Not running the demo (-NoPrompt). Use -RunDemo to run it.'; return }
        $ans = Read-Host 'Run the T2V demo now? (it loads ~50 GB of weights and renders 73 frames) [Y/n]'
        if ($ans -and $ans.Trim() -match '^[Nn]') { Log 'Demo skipped.'; return }
    }

    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    Log 'Starting demo render (first run loads ~50 GB of weights and can be slow) ...'
    & $tela @demoArgs
    if ($LASTEXITCODE -ne 0) { throw ('Demo render failed (exit ' + $LASTEXITCODE + '). See the output above.') }
    Log ('Demo video written to ' + (Join-Path $OutDir 't2v_demo.mp4'))
}

try {
    Invoke-Main
    Log ('Done. Log: ' + $script:LogFile)
    exit 0
} catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    try { Add-Content -LiteralPath $script:LogFile -Value ('ERROR: ' + $_.Exception.Message) -Encoding UTF8 } catch { }
    try { Write-Host ('Log: ' + $script:LogFile) } catch { }
    exit 1
}
