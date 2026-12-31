# Shows on a real Windows, which draws through Direct3D 12, what painted tanks look like:
#   windows_paint_check.ps1 <folder of the exported program> <empty folder for the results>
# Runs with PowerShell 7. The pictures have to be looked at: the page for painting, and an arena with painted tanks.
param([string]$From, [string]$Out)
$ErrorActionPreference = 'Stop'
$null = New-Item -ItemType Directory -Force $Out; $Out = (Resolve-Path $Out).Path
$From = (Get-ChildItem $From -Recurse -Filter Tanks.exe | Select-Object -First 1).DirectoryName
$log = "$From/log.txt"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$jpeg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
$quality = [Drawing.Imaging.EncoderParameters]::new(1); $quality.Param[0] = [Drawing.Imaging.EncoderParameter]::new([Drawing.Imaging.Encoder]::Quality, [long]80)
function Picture($name) {
    $size = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $picture = [Drawing.Bitmap]::new($size.Width, $size.Height)
    [Drawing.Graphics]::FromImage($picture).CopyFromScreen(0, 0, 0, 0, $picture.Size)
    $picture.Save("$Out/$name.jpg", $jpeg, $quality)
}
# The machine has no graphics card and draws about one picture a second.
function Show($name, $driver, $seconds, $options) {
    Write-Host "$name with $driver"
    $game = Start-Process "$From/Tanks.exe" (@('--rendering-driver', $driver, '--rendering-method', $(if ($driver -eq 'opengl3') { 'gl_compatibility' } else { 'mobile' }), '--resolution', '960x540', '--position', '20,40', '--', '--sparse') + $options) -WorkingDirectory $From -PassThru
    $last = 0
    foreach ($s in $seconds) { Start-Sleep ($s - $last); $last = $s; Picture "$name-$driver-$s" }
    if ($game.HasExited) { Write-Host "It has ended by itself, code $($game.ExitCode)" } else { $game | Stop-Process -Force }
}
try {
    Show 'paint' 'd3d12' 60, 90 @('--paint', '--tanks', 'paints:3')
    Show 'arena' 'd3d12' 60, 90 @('--mission', '3', '--players', '4', '--tanks', 'paints:3,101,117,9')
    Show 'paint' 'opengl3' 60 @('--paint', '--tanks', 'paints:3')
}
finally { if (Test-Path $log) { Copy-Item $log "$Out/log.txt" } }
