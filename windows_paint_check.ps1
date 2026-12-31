# Shows on a real Windows, which draws through Direct3D 12, what painted tanks look like:
#   windows_paint_check.ps1 <folder of the exported program> <empty folder for the results>
# Runs with PowerShell 7. The pictures have to be looked at: the page for painting, and an arena with painted tanks.
param([string]$From, [string]$Out, [switch]$All)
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
function Begin($driver, $options) {
    Start-Process "$From/Tanks.exe" (@('--rendering-driver', $driver, '--rendering-method', $(if ($driver -eq 'opengl3') { 'gl_compatibility' } else { 'mobile' }), '--resolution', '960x540', '--position', '20,40', '--', '--sparse') + $options) -WorkingDirectory $From -PassThru
}
function Show($name, $driver, $seconds, $options) {
    Write-Host "$name with $driver"
    $game = Begin $driver $options
    $last = 0
    foreach ($s in $seconds) { Start-Sleep ($s - $last); $last = $s; Picture "$name-$driver-$s" }
    if ($game.HasExited) { Write-Host "It has ended by itself, code $($game.ExitCode)" } else { $game | Stop-Process -Force }
}
try {
    # From the lobby of an online game, as a guest and then as the host: takes the first painted tank of the list and draws a line on it.
    $draws = '--press', 'until:Paint,wait:6,click:848x130,wait:3,drag:420x180:520x200:480x230,wait:200'
    $host1 = Begin 'd3d12' @('--host', '3', '--mission', '1')
    Start-Sleep 25
    Show 'guest' 'd3d12' 80, 120 (@('--join', '127.0.0.1') + $draws)
    $host1 | Stop-Process -Force
    Show 'host' 'd3d12' 70 (@('--host', '3', '--mission', '1') + $draws)
    Show 'arena' 'd3d12' 45 @('--mission', '3', '--players', '4', '--tanks', 'paints:3,101,117,109')
    if ($All) {
        Show 'alone' 'd3d12' 60 @('--paint')
        Show 'alone' 'opengl3' 60 @('--paint')
        Show 'arena' 'opengl3' 45 @('--mission', '3', '--players', '4', '--tanks', 'paints:3,101,117,109')
    }
}
finally { if (Test-Path $log) { Copy-Item $log "$Out/log.txt" } }
