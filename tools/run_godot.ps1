# Run Godot with a hard timeout; prints stdout+stderr (optionally filtered).
# usage: powershell -File tools/run_godot.ps1 -Timeout 300 -Filter "regex" -GArgs "<godot args>"
param([int]$Timeout = 300, [string]$Filter = "", [string]$GArgs = "")
$g = "C:\Users\ASUS\CheekyChase\_tools\godot\Godot_v4.7.2-stable_win64_console.exe"
$tmp = [System.IO.Path]::GetTempPath()
$out = Join-Path $tmp ("godot_out_" + [guid]::NewGuid() + ".txt")
$err = Join-Path $tmp ("godot_err_" + [guid]::NewGuid() + ".txt")
$argline = $GArgs
$p = Start-Process -FilePath $g -ArgumentList $argline -WorkingDirectory "C:\Users\ASUS\CheekyChase\game" -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
if (-not $p.WaitForExit($Timeout * 1000)) { try { $p.Kill() } catch {}; Write-Output "!!! TIMEOUT after $Timeout s - killed" }
$lines = @(Get-Content $out -ErrorAction SilentlyContinue) + @(Get-Content $err -ErrorAction SilentlyContinue)
if ($Filter -ne "") { $lines = $lines | Where-Object { $_ -match $Filter } }
$lines
Remove-Item $out, $err -ErrorAction SilentlyContinue
