# Starts the title (or prepares its pipelines) with Amethyst's settings. The launcher window
# (scripts\amethyst.ps1, Amethyst.cmd) builds this command for you; it also works by hand:
#   scripts\amethyst-play.ps1 -Exe <path of your own copy's executable> [options]
#   scripts\amethyst-play.ps1 -Warm      pipelines earlier runs used, made ahead (game closed)
#   scripts\amethyst-play.ps1 -WarmAll   every pipeline the title creates that a run wrote down
#
# -Build diag|release|native   target\diag (default), target\release, or target-native\diag
#                              (your own CPU-tuned build, see README.md)
# -Ports           the renderer patches (VICTORY_PORT_*): faster, still experimental
# -Safe            without the newer, faster ways (the first thing to try when something is wrong)
# -Console series-s  the Series S profile (1080p, faster, softer picture)
# -Output WxH      the title's output resolution (render scale 1.0 when it is 2560x1440)
# -RayTracing      the title's own ray-traced indirect light: lit interiors, about a third slower
# -LowVram         streamed textures up to 512 instead of 1024 a side
# -Fsr4K quality|balanced|performance   AMD FSR 4 to 3840x2160 (needs AMD's DLLs, README.md)
# -Adapter <name>  pick the D3D12 adapter by (part of) its name, e.g. 'RX 9070'
# -NoPanel         no F3 performance panel
# -More            other settings: -More @{VICTORY_BORDERLESS='1'}
# Run it from a normal window, not as administrator: the driver then keeps its shader cache elsewhere.
param(
    [string]$Exe,
    [ValidateSet('diag', 'release', 'native')][string]$Build = 'diag',
    [switch]$Warm,
    [switch]$WarmAll,
    [switch]$Ports,
    [switch]$Safe,
    [ValidateSet('series-x', 'series-s')][string]$Console,
    [ValidateSet('3840x2160', '2560x1440', '1920x1080', '1664x936', '1280x720')][string]$Output,
    [switch]$RayTracing,
    [switch]$LowVram,
    [ValidateSet('quality', 'balanced', 'performance')][string]$Fsr4K,
    [string]$Adapter,
    [switch]$NoPanel,
    [hashtable]$More = @{}
)
if ($WarmAll) { $Warm = $true }
$settings = @{
    VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_RELAY = '2'; VICTORY_WIDE_BACK = '1'; VICTORY_CARD_REHASH_RUNS = '1'
    VICTORY_JOIN_COPIES = '1'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_RELAY_COPY = '1'; VICTORY_CARD_STEPS = '2'
    VICTORY_INDIRECT_BATCH = '2'; VICTORY_MAP_THREADS = '1'; VICTORY_TITLE_PRIORITIES = '0'; VICTORY_CARD_AWAKE = '1'
    VICTORY_SHOW_AFTER = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_D3D12_DRED = 'light'
    # Pipelines the title creates are written down (known-pipelines.bin), so that -Warm has something to make.
    VICTORY_PIPELINE_BOOK = '1'
    # The performance panel (FPS, native vs generated frames, GPU, VRAM, CPU, RAM); F3 hides/shows it.
    VICTORY_PANEL = '1'
    # Memory budgets for PCs with 32 GB of RAM: trims preloads and caches when RAM runs low.
    VICTORY_RESIDENCY = '1'
    # No walk over the whole address space every 5 minutes (a stall of about a second, diagnostics only).
    VICTORY_MEMORY_MAP = '0'
    # The title's memory in sections of 16 MiB, so that Windows rebuilding large pages does not stall it.
    VICTORY_SECTION_MB = '16'
}
if ($NoPanel) { $settings.VICTORY_PANEL = '0' }
if ($Safe) {
    $settings.VICTORY_UNDER_WIDE = '0'; $settings.VICTORY_LAND_ECHO = '0'
} else {
    $settings.VICTORY_THIN = '1'; $settings.VICTORY_JOIN_PARTS = '8'; $settings.VICTORY_UPLOAD_AHEAD = '1'
}
if ($Ports -and -not $Safe) {
    foreach ($p in 'CONSTANTS', 'DESCRIPTORS', 'CBV', 'GUARD', 'JOURNAL') { $settings["VICTORY_PORT_$p"] = '1' }
}
if ($Adapter) { $settings.VICTORY_D3D12_ADAPTER = $Adapter }
if ($LowVram) { $settings.VICTORY_TEXTURE_MAX = '512' }
if ($RayTracing) { $settings.VICTORY_BVH_BUILDER = '1' }
if ($Fsr4K) { $settings.VICTORY_FSR_4K = $Fsr4K.ToLowerInvariant() }
# The output resolution (not with FSR 4 or the Series S profile). At 2560x1440 the title renders that
# and shows it as it is, without scaling up to 4K and back down into the window.
if ($Output -and -not $Fsr4K -and $Console -ne 'series-s') {
    $settings.VICTORY_OUTPUT = $Output
    if ($Output -eq '2560x1440') { $settings.VICTORY_RENDER_SCALE = '1.0' }
}
foreach ($k in $More.Keys) { $settings[$k] = $More[$k] }

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$victory = Join-Path $root $(switch ($Build) { 'release' { 'target\release\victory.exe' } 'native' { 'target-native\diag\victory.exe' } default { 'target\diag\victory.exe' } })
if (-not (Test-Path $victory)) { Write-Host "No $victory. Build it first (README.md)."; exit 1 }
if (-not $Warm -and (-not $Exe -or -not (Test-Path $Exe))) { Write-Host "No -Exe given, or no $Exe."; exit 1 }
# Other settings left over in this window go; where your files are stays.
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR', 'VICTORY_FIDELITYFX_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }
Write-Host "victory: $victory"
if ($Warm) {
    [string[]]$runArgs = if ($WarmAll) { @('warm') } else { @('warm', '--used') }
} else {
    $runArgs = @('run', (Resolve-Path $Exe).Path, '--execute')
    if ($Console) { $runArgs += @('--console', $Console) }
}
Push-Location $root   # victory.toml is looked for here
try {
    if ($Warm) { & $victory @runArgs } else {
        # The run's log to %LOCALAPPDATA%\victory\run-<time>.log.
        $logDir = Join-Path $env:LOCALAPPDATA 'victory'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $log = Join-Path $logDir ('run-' + (Get-Date -Format 'yyyyMMdd-HHmm') + '.log')
        Write-Host "log: $log"
        $quoted = $runArgs | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }
        Start-Process -FilePath $victory -ArgumentList $quoted -NoNewWindow -Wait -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    }
} finally {
    Pop-Location
}
