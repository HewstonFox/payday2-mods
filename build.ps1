<#
.SYNOPSIS
  Validates the mods (every mods/<Mod> with a mod.txt) and installs them into PAYDAY 2's mods folder.

.EXAMPLE
  ./build.ps1                      # validate + install every mod
  ./build.ps1 -Mods ChatTweaks     # only one mod
  ./build.ps1 -NoInstall           # validate only
  ./build.ps1 -Uninstall           # remove the installed copies
#>
param(
    [string]$GameDir = "C:\Program Files (x86)\Steam\steamapps\common\PAYDAY 2",
    [string[]]$Mods = @(Get-ChildItem (Join-Path $PSScriptRoot "mods") -Directory | Where-Object { Test-Path (Join-Path $_.FullName "mod.txt") } | ForEach-Object Name),
    [switch]$NoInstall,
    [switch]$SkipTests,
    [switch]$Uninstall
)

$ErrorActionPreference = "Stop"
$ModsDir = Join-Path $GameDir "mods"

function Fail($msg) { Write-Host "ERROR: $msg" -ForegroundColor Red; exit 1 }

# 1. SuperBLT must be installed: the DLL hook next to the exe and the base Lua mod.
function Test-SuperBLT {
    if (-not (Test-Path (Join-Path $GameDir "PAYDAY2.exe"))) { Fail "PAYDAY 2 not found at '$GameDir'. Pass -GameDir." }
    $hook = @("WSOCK32.dll", "IPHLPAPI.dll") | Where-Object { Test-Path (Join-Path $GameDir $_) }
    if (-not $hook) { Fail "SuperBLT DLL (WSOCK32.dll or IPHLPAPI.dll) not found in the game folder. Install SuperBLT: https://superblt.znix.xyz" }
    $baseTxt = Join-Path $ModsDir "base\mod.txt"
    if (-not (Test-Path $baseTxt)) { Fail "mods\base is missing. Start the game once so SuperBLT downloads it." }
    $base = Get-Content $baseTxt -Raw | ConvertFrom-Json
    if ($base.name -ne "SuperBLT") { Fail "mods\base\mod.txt is '$($base.name)', expected SuperBLT." }
    Write-Host "SuperBLT $($base.version) found ($hook)." -ForegroundColor Green
}

# 2. Validate every JSON file (mod.txt included) so a typo doesn't silently disable the mod in game.
function Test-ModFiles {
    $files = @(Get-Item (Join-Path $Src "mod.txt")) + @(Get-ChildItem $Src -Recurse -Filter *.json)
    foreach ($f in $files) {
        try { Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json | Out-Null }
        catch { Fail "Invalid JSON in $($f.FullName): $($_.Exception.Message)" }
    }
    # supermod.xml: must parse, and every <file name=...> must exist under its base_path.
    $smPath = Join-Path $Src "supermod.xml"
    if (Test-Path $smPath) {
        try { [xml]$sm = Get-Content $smPath -Raw -Encoding UTF8 } catch { Fail "Invalid XML in supermod.xml: $($_.Exception.Message)" }
        foreach ($a in $sm.mod.assets) {
            foreach ($f in $a.file) {
                if (-not (Test-Path (Join-Path $Src ($a.base_path + $f.name)))) { Fail "Asset missing: $($a.base_path)$($f.name)" }
            }
        }
    }
    $mod = Get-Content (Join-Path $Src "mod.txt") -Raw | ConvertFrom-Json
    foreach ($h in $mod.hooks) {
        if (-not (Test-Path (Join-Path $Src $h.script_path))) { Fail "Hook script missing: $($h.script_path)" }
    }
    foreach ($h in @($mod.pre_hooks)) {
        if ($h -and -not (Test-Path (Join-Path $Src $h.script_path))) { Fail "Pre-hook script missing: $($h.script_path)" }
    }
    # Lua syntax check with the dev venv (tools/pyenv, pip install luaparser lupa) when it exists.
    $py = Join-Path $PSScriptRoot "tools\pyenv\Scripts\python.exe"
    if (Test-Path $py) {
        & $py -I (Join-Path $PSScriptRoot "scripts\lua_check.py") $Src
        if ($LASTEXITCODE -ne 0) { Fail "Lua syntax error in $Src" }
    } else {
        Write-Host "No tools\pyenv, skipping Lua syntax check." -ForegroundColor Yellow
    }
    Write-Host "$ModName files OK (v$($mod.version))." -ForegroundColor Green
}

Test-SuperBLT

# Offline Lua tests (dev/<Mod>/tests/*_test.lua of the selected mods) when the dev venv exists.
$py = Join-Path $PSScriptRoot "tools\pyenv\Scripts\python.exe"
if (-not $Uninstall -and -not $SkipTests -and (Test-Path $py) -and (Test-Path (Join-Path $PSScriptRoot "tests\run_lua_tests.py"))) {
    & $py -I (Join-Path $PSScriptRoot "tests\run_lua_tests.py") @Mods
    if ($LASTEXITCODE -ne 0) { Fail "Lua tests failed" }
}

foreach ($ModName in $Mods) {
    $Src = Join-Path $PSScriptRoot "mods\$ModName"
    $Target = Join-Path $ModsDir $ModName
    if (-not (Test-Path (Join-Path $Src "mod.txt"))) { Fail "No mod at $Src" }

    if ($Uninstall) {
        if (Test-Path $Target) { Remove-Item $Target -Recurse -Force; Write-Host "Removed $Target" }
        else { Write-Host "$ModName not installed." }
        continue
    }

    Test-ModFiles
    if ($NoInstall) { continue }

    # 3. Install: replace the previous copy completely so deleted files don't linger.
    if (Test-Path $Target) { Remove-Item $Target -Recurse -Force }
    Copy-Item $Src $Target -Recurse
    Write-Host "Installed to $Target" -ForegroundColor Green
}
if (-not $Uninstall -and -not $NoInstall) { Write-Host "Restart the game to load the changes. Log: $ModsDir\logs" }
