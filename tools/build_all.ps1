# Exports Cheeky Chase into ..\builds. The browser is the only supported way to play:
#   builds\web\index.html (+ .wasm/.pck/.js)       browser game (WebGL 2, served by server\gateway.js)
#   builds\server\cheeky_server.x86_64 (+ .pck)    Linux dedicated room server (for the Docker image)
# Usage:  powershell -NoProfile -File tools\build_all.ps1 [-Only Web|Server]
# The old desktop build is only made when asked for by name: -Only Windows
param([string]$Only = "")

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$godot = Join-Path $root "_tools\godot\Godot_v4.7.2-stable_win64_console.exe"
$game = Join-Path $root "game"
if (-not (Test-Path $godot)) { throw "Godot 4.7.2 not found at $godot" }

$targets = @(
    @{ Name = "Windows"; Preset = "Windows Desktop"; Out = "builds\windows\CheekyChase.exe" },
    @{ Name = "Web"; Preset = "Web"; Out = "builds\web\index.html" },
    @{ Name = "Server"; Preset = "LinuxServer"; Out = "builds\server\cheeky_server.x86_64" }
)

Write-Host "Importing assets..."
& $godot --headless --path $game --import | Out-Null

foreach ($t in $targets) {
    if ($Only -and $Only -ne $t.Name) { continue }
    if (-not $Only -and $t.Name -eq "Windows") { continue }
    $out = Join-Path $root $t.Out
    New-Item -ItemType Directory -Force (Split-Path -Parent $out) | Out-Null
    Write-Host "Exporting $($t.Name) -> $out"
    $log = & $godot --headless --path $game --export-release $t.Preset $out 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out)) {
        Write-Host $log
        throw "Export $($t.Name) failed"
    }
    if ($t.Name -eq "Web") {
        # pictures and fonts of the web loader (game\web\shell.html), shared with the in-game art
        $loader = Join-Path (Split-Path -Parent $out) "loader"
        New-Item -ItemType Directory -Force $loader | Out-Null
        foreach ($f in "benny_phone", "benny_hop", "hand", "sleeve") { Copy-Item (Join-Path $game "assets\ui\$f.webp") $loader -Force }
        foreach ($f in "BarlowCondensed-Black", "Barlow-SemiBold") { Copy-Item (Join-Path $game "assets\fonts\$f.ttf") $loader -Force }
    }
    $errors = ($log -split "`n") | Where-Object { $_ -match "^(ERROR|SCRIPT ERROR)" }
    if ($errors) { $errors | ForEach-Object { Write-Warning $_ } }
}

Get-ChildItem (Join-Path $root "builds") -Recurse -File |
    Select-Object @{ n = "File"; e = { $_.FullName.Substring($root.Length + 1) } }, @{ n = "MB"; e = { [math]::Round($_.Length / 1MB, 1) } } |
    Format-Table -AutoSize
