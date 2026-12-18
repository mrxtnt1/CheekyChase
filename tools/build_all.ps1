# Exports every Cheeky Chase build into ..\builds:
#   builds\windows\CheekyChase.exe (+ .pck)        desktop game
#   builds\web\index.html (+ .wasm/.pck/.js)       browser game (WebGL 2, served by server\gateway.js)
#   builds\server\cheeky_server.x86_64 (+ .pck)    Linux dedicated room server (for the Docker image)
# Usage:  powershell -NoProfile -File tools\build_all.ps1 [-Only Windows|Web|Server]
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
    $out = Join-Path $root $t.Out
    New-Item -ItemType Directory -Force (Split-Path -Parent $out) | Out-Null
    Write-Host "Exporting $($t.Name) -> $out"
    $log = & $godot --headless --path $game --export-release $t.Preset $out 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $out)) {
        Write-Host $log
        throw "Export $($t.Name) failed"
    }
    $errors = ($log -split "`n") | Where-Object { $_ -match "^(ERROR|SCRIPT ERROR)" }
    if ($errors) { $errors | ForEach-Object { Write-Warning $_ } }
}

Get-ChildItem (Join-Path $root "builds") -Recurse -File |
    Select-Object @{ n = "File"; e = { $_.FullName.Substring($root.Length + 1) } }, @{ n = "MB"; e = { [math]::Round($_.Length / 1MB, 1) } } |
    Format-Table -AutoSize
