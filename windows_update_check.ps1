# Tries the update button on a real Windows, with two builds and a small server in place of GitHub:
#   windows_update_check.ps1 <folder made by tools/windows_update_check.sh> <empty folder for the results>
# Runs with PowerShell 7. Every line of summary.txt says OK or WRONG.
param([string]$From, [string]$Out)
$ErrorActionPreference = 'Stop'
$clock = [Diagnostics.Stopwatch]::StartNew(); $script:wrong = 0
$null = New-Item -ItemType Directory -Force $Out; $From = (Resolve-Path $From).Path; $Out = (Resolve-Path $Out).Path
$exe = if ($IsWindows) { 'Tanks.exe' } else { 'Tanks.x86_64' }; $temp = [IO.Path]::GetTempPath()
# A machine without a graphics card draws a picture or two a second, so everything takes its time.
$few = if ($IsWindows) { @('--resolution', '640x360') } else { @('--audio-driver', 'Dummy') }
function Say($text) { $line = '{0,6:0.0} s  {1}' -f $clock.Elapsed.TotalSeconds, $text; Write-Host $line; Add-Content "$Out/summary.txt" $line }
function Check($good, $what) { if ($good) { Say "OK     $what" } else { $script:wrong++; Say "WRONG  $what"; if ($script:wrong -ge 3) { throw 'Too much is wrong.' } } }
function Games { @(Get-Process Tanks* -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($script:at) }) }
function Await($what, $seconds = 90) { for ($i = 0; $i -lt $seconds * 5; $i++) { if (& $what) { return $true }; Start-Sleep -Milliseconds 200 }; $false }
function Log { if (Test-Path "$script:at/log.txt") { "$(Get-Content -Raw "$script:at/log.txt")" } else { '' } }
function Logged($text, $times = 1, $seconds = 120) { Await { [regex]::Matches((Log), $text).Count -ge $times } $seconds }
# Not with Start-Process: for a file with the mark of a download that asks "Run anyway?" and waits, as Windows does with a
# friend the first time.
function Run($file, $options) { $i = [Diagnostics.ProcessStartInfo]::new($file); $options | ForEach-Object { $i.ArgumentList.Add($_) }; $i.WorkingDirectory = $script:at; $i.UseShellExecute = $false; [Diagnostics.Process]::Start($i) }
function Open-Game { $null = Run "$script:at/$exe" $few; Say '       (opened)' }
function Close-Game {
    foreach ($g in Games) { if ($IsWindows) { $null = $g.CloseMainWindow() } else { $g.Kill() } }
    if (-not (Await { (Games).Count -eq 0 } 60)) { Say 'It did not close, so it is ended.'; Games | Stop-Process -Force; Start-Sleep 2 }
}
# Everything of the program, without what the game itself keeps there.
function State { $all = Get-ChildItem $script:at -Recurse -File | Where-Object { $_.FullName -notmatch '[\\/](update|music|custom)[\\/]' -and $_.Name -notin 'log.txt', 'override.cfg', 'trying.txt', 'release.key', 'release.json', 'release.sig' -and $_.Name -notlike 'places_*' } | Sort-Object FullName
    ($all | ForEach-Object { "$($_.Name) $((Get-FileHash $_.FullName).Hash)" }) -join "`n" }
function Serve($site) {
    if ($script:server) { Stop-Process $script:server -Force; $script:server.WaitForExit() }
    $script:server = Start-Process python @('-m', 'http.server', '8123', '--bind', '127.0.0.1', '-d', "`"$From/$site`"") -PassThru -RedirectStandardError "$Out/server_$site.txt" -RedirectStandardOutput "$Out/server_out.txt"
    Start-Sleep 2
}
# A folder as a friend has it: from a downloaded zip, whose mark Windows puts on every file.
function Unpack($name, $marked) {
    $script:at = Join-Path $temp "tanks $name"
    Expand-Archive "$From/old.zip" $script:at -Force
    if ($IsWindows -and $marked) { Get-ChildItem $script:at -Recurse -File | ForEach-Object { Set-Content -LiteralPath $_.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3`r`nHostUrl=https://github.com/" } }
    $script:at = (Resolve-Path $script:at).Path
    if (-not $IsWindows) { chmod +x "$script:at/$exe" }
}
function Own-Files($what) { Check ((Get-Content "$script:at/music/mine.txt") -eq 'the player''s own' -and (Get-Content "$script:at/custom/mine.txt") -eq 'the player''s own') "$what the player's own files are as before" }

try {
    if ($IsWindows) {
        try { Set-MpPreference -DisableRealtimeMonitoring $false; Remove-MpPreference -ExclusionPath 'C:\', 'D:\' -ErrorAction SilentlyContinue; Start-Sleep 5 } catch { Say "Defender: $_" }
        $d = Get-MpComputerStatus; Say "Defender: on $($d.AntivirusEnabled), watches files $($d.RealTimeProtectionEnabled), leaves out '$((Get-MpPreference).ExclusionPath -join ', ')'"
        Say "$((Get-CimInstance Win32_OperatingSystem).Caption) $([Environment]::OSVersion.Version)"
    }

    Serve 'site'; Say '       (server)'
    Unpack 'update' $true; $old = State; Say '       (unpacked)'
    Open-Game
    Check (Logged 'waits until the game closes' 1 240) 'the new build is found and fetched'
    Check ((State) -eq $old) 'nothing changes while the game is open'
    Close-Game
    if ($IsWindows) { Check (Logged 'was put in place') 'after closing the new build is put in place'; Start-Sleep 3 }
    Open-Game
    Check (Logged 'after an update went well' 1 240) 'the next start is the new build'
    Check ((Log) -match 'START Build 1922') 'and it says so'
    $new = State; Check ($new -ne $old) 'the files are the new ones'
    Own-Files 'After the update'
    Close-Game; Start-Sleep 3
    Copy-Item "$script:at/log.txt" "$Out/log_update.txt"

    # A swap that is cut off, again and again. A second game with everything fetched is copied each time.
    Unpack 'cut' $false; $base = $script:at; Open-Game
    Check (Logged 'waits until the game closes' 1 240) 'fetched once more for the swaps that are cut off'
    Games | Stop-Process -Force; Start-Sleep 2
    $rng = [Random]::new(5); $between = 0
    foreach ($i in 1..8) {
        $script:at = Join-Path $temp "tanks cut $i"; Copy-Item $base $script:at -Recurse; $script:at = (Resolve-Path $script:at).Path
        $p = Run "$script:at/update/new/$exe" @('--headless', '--', '--put-in-place')
        # Half of them while the files are copied, and half while they change places, which takes only a moment.
        $sign = if ($i % 2) { 'old' } else { 'swapping' }; $since = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-Path "$script:at/update/$sign") -and $since.Elapsed.TotalSeconds -lt 60) { }
        if ($i % 2) { Start-Sleep -Milliseconds $rng.Next(0, 300) }; if (-not $p.HasExited) { $p.Kill() }; $p.WaitForExit(); Start-Sleep 1
        $s = State; $what = if ($s -eq $old) { 'old' } elseif ($s -eq $new) { 'new' } else { 'between' }; if ($what -eq 'between') { $between++ }
        Open-Game; $good = Logged 'after an update went well' 1 240; Games | Stop-Process -Force; Start-Sleep 2
        Check ($good -and (State) -eq $new) "cut off $i, with the files ${what}: the next start is the whole new build"
        Remove-Item -LiteralPath $script:at -Recurse -Force
    }
    Say "$between of 8 were cut off between the first and the last file"

    # A build that never gets to its first picture.
    Serve 'site-bad'
    Unpack 'bad' $true; Open-Game
    Check (Logged 'waits until the game closes' 1 240) 'the broken build is fetched'
    Close-Game; if ($IsWindows) { $null = Logged 'was put in place' }; Start-Sleep 3
    foreach ($i in 1..4) { if ((Log) -match 'the one from before is back') { break }; Open-Game; Start-Sleep 20; if ($IsWindows) { Get-Process WerFault -ErrorAction SilentlyContinue | Stop-Process -Force }; if ((Log) -notmatch 'the one from before is back') { Games | Stop-Process -Force; Start-Sleep 2 } }
    Check (Logged 'the one from before is back' 1 60) 'after two starts without a picture the old build comes back'
    Check (Await { [regex]::Matches((Log), 'Everything was drawn once').Count -ge 2 } 240) 'and it opens'
    Check ((State) -eq $old) 'with all its files'
    Own-Files 'After going back'
    Start-Sleep 10; Check ([regex]::Matches((Log), 'Getting build').Count -eq 1) 'the broken build is not fetched again'
    Games | Stop-Process -Force
    Copy-Item "$script:at/log.txt" "$Out/log_bad.txt"
    if ($IsWindows) { $t = @(Get-MpThreatDetection -ErrorAction SilentlyContinue); Check ($t.Count -eq 0) "Defender found nothing ($($t.Count))" }
}
catch { $script:wrong++; Say "WRONG  $_ (line $($_.InvocationInfo.ScriptLineNumber))"; if (Test-Path "$script:at/log.txt") { Copy-Item "$script:at/log.txt" "$Out/log_last.txt" } }
finally { Games | Stop-Process -Force -ErrorAction SilentlyContinue; if ($script:server) { Stop-Process $script:server -Force -ErrorAction SilentlyContinue }; Say "$script:wrong wrong" }
exit [Math]::Min(1, $script:wrong)
