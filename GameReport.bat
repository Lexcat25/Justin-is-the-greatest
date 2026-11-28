<# : ---- batch part: hands this same file to PowerShell, then stops ----
@echo off
set "GAMES_SELF=%~f0"
set "GAMES_MODE=%~1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ([IO.File]::ReadAllText($env:GAMES_SELF))"
echo.
pause
exit /b
#>
# ---- PowerShell part ----------------------------------------------------
# Games Turned Off report
#   Double-click GameReport.bat  -> set up (or, if already set up: print / update / remove)
#   Every day at 8:00 AM the Epson receipt printer lists the games switched off yesterday.
# This file holds NO address or key. Setup asks for them and stores them on this PC only.

$PrintAt     = '08:00'
$NoticeAfter = 30    # minutes of waiting before a "no report yet" slip prints
$GiveUpAfter = 240   # minutes of waiting before giving up for the day
$RetryEvery  = 5     # minutes between checks
$Width       = 42    # characters per line (80 mm paper)

$TaskName = 'GattiGamesReport'
$AppDir   = Join-Path $env:LOCALAPPDATA 'GattiGames'
$AppFile  = Join-Path $AppDir 'GameReport.ps1'
$Config   = Join-Path $AppDir 'config.json'
$LogFile  = Join-Path $AppDir 'log.txt'
$PrintLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Print games turned off.lnk'

function Write-Log($text) {
    if (Test-Path $AppDir) { Add-Content -LiteralPath $LogFile -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text) }
}

# ---- building the slip --------------------------------------------------

# The receipt printer only gets plain ASCII; swap the usual "smart" characters first.
function ConvertTo-Plain([string]$s) {
    $s = $s -replace '[‘’]', "'" -replace '[“”]', '"' -replace '[–—]', '-'
    return ($s -replace '[\x00-\x1F\x7F]', ' ' -replace '[^\x20-\x7E]', '?')
}

function Split-Lines([string]$text, [int]$width, [string]$indent) {
    $out = @()
    $line = ''
    $max = $width - $indent.Length
    foreach ($word in ((ConvertTo-Plain $text) -split ' +' | Where-Object { $_ })) {
        while ($word.Length -gt $max) {
            if ($line) { $out += $indent + $line; $line = '' }
            $out += $indent + $word.Substring(0, $max)
            $word = $word.Substring($max)
        }
        if (-not $line) { $line = $word }
        elseif ($line.Length + 1 + $word.Length -le $max) { $line = "$line $word" }
        else { $out += $indent + $line; $line = $word }
    }
    if ($line) { $out += $indent + $line }
    return $out
}

function Format-Time([string]$hhmm) {
    return [datetime]::ParseExact($hhmm, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture).ToString('h:mm tt', [Globalization.CultureInfo]::InvariantCulture)
}

function Format-Day([datetime]$day) {
    return $day.ToString('ddd M/d', [Globalization.CultureInfo]::InvariantCulture).ToUpper()
}

# A slip is a headline, a date, plain text lines and a footer.
$Border = ('*=' * [Math]::Ceiling($Width / 2)).Substring(0, $Width)
$Cheers = @(
    'Fix it and they will play.',
    'Every token counts.',
    'Lights on, tickets out.',
    'Go get em, tech.',
    'A fixed game is a happy game.',
    'Coffee first. Then the claw machines.',
    'No game left behind.'
)

function Get-Cheer([datetime]$day) { return $Cheers[$day.DayOfYear % $Cheers.Count] }

function New-ReportSlip($report, [datetime]$day) {
    $lines = @()
    $games = @($report.games)
    if ($games.Count -eq 0) {
        $lines += Split-Lines 'No games turned off yesterday!' $Width ''
        $lines += Split-Lines 'Enjoy the quiet morning.' $Width ''
        $footer = @('*** PERFECT DAY ***')
    } else {
        foreach ($g in $games) {
            # A two-line box to tick off sits left of the first two lines;
            # Get-ReceiptBytes draws it where it sees the {BOX1}/{BOX2} marks.
            $block = @(Split-Lines ("{0}  {1}" -f (Format-Time $g.time), $g.name) $Width '     ')
            if ($g.reason) { $block += Split-Lines $g.reason $Width '     ' }
            if ($g.by)     { $block += Split-Lines ("Off by " + $g.by) $Width '     ' }
            if ($block.Count -lt 2) { $block += '' }
            $block[0] = '{BOX1}' + $block[0].Substring(5)
            $block[1] = '{BOX2}' + $block[1].TrimStart()
            $lines += $block
            $lines += ''
        }
        $noun = if ($games.Count -eq 1) { 'game' } else { 'games' }
        $footer = @("$($games.Count) $noun to fix", (Get-Cheer $day))
    }
    return @{ Title = 'GAMES TURNED OFF'; Day = (Format-Day $day); Lines = $lines; Footer = $footer }
}

function New-NoticeSlip([string]$headline, [string]$detail, [datetime]$day) {
    return @{ Title = $headline; Day = (Format-Day $day); Lines = @(Split-Lines $detail $Width ''); Footer = @() }
}

# ---- fetching -----------------------------------------------------------

function Get-Settings {
    $c = Get-Content -LiteralPath $Config -Raw | ConvertFrom-Json
    $secure = ConvertTo-SecureString $c.key
    $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
    return @{ Url = $c.url; Key = $key }
}

# Returns @{ Status = 'ok' | 'missing' | 'badkey' | 'error'; Report; Detail }
function Get-Report($settings, [datetime]$day) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $date = $day.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    try {
        $r = Invoke-RestMethod -Uri "$($settings.Url)/api/report?date=$date" -TimeoutSec 30 `
             -Headers @{ Authorization = "Bearer $($settings.Key)" }
        # A wrong address can answer 200 with a web page; only a real report counts.
        if ($r.off_date -ne $date) { return @{ Status = 'error'; Detail = 'The address did not return a report.' } }
        return @{ Status = 'ok'; Report = $r }
    } catch {
        $code = 0
        if ($_.Exception.Response) { $code = [int]$_.Exception.Response.StatusCode }
        if ($code -eq 404) { return @{ Status = 'missing'; Detail = 'No report yet.' } }
        if ($code -eq 401) { return @{ Status = 'badkey'; Detail = 'The key was not accepted.' } }
        return @{ Status = 'error'; Detail = $_.Exception.Message }
    }
}

# ---- printing -----------------------------------------------------------

function Find-Printer {
    # Epson only: on a POS the default printer may be something else entirely.
    $all = @(Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue |
             Where-Object { $_.Name -match 'epson' -and $_.Name -notmatch 'fax' })
    $pick = $all | Where-Object { $_.Name -match 'TM|receipt' } | Select-Object -First 1
    if (-not $pick) { $pick = $all | Select-Object -First 1 }
    if ($pick) { return $pick.Name }
    return $null
}

$RawPrinterCode = @"
using System;
using System.Runtime.InteropServices;
public static class GamesRawPrinter {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public class DOCINFO { public string pDocName; public string pOutputFile; public string pDataType; }
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool OpenPrinter(string name, out IntPtr h, IntPtr d);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool ClosePrinter(IntPtr h);
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool StartDocPrinter(IntPtr h, int level, [In] DOCINFO di);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool EndDocPrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool StartPagePrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool EndPagePrinter(IntPtr h);
    [DllImport("winspool.drv", SetLastError = true)] static extern bool WritePrinter(IntPtr h, byte[] b, int n, out int w);
    public static void Send(string printer, byte[] data) {
        IntPtr h;
        if (!OpenPrinter(printer, out h, IntPtr.Zero)) throw new Exception("OpenPrinter failed, error " + Marshal.GetLastWin32Error());
        try {
            DOCINFO di = new DOCINFO(); di.pDocName = "Games turned off"; di.pDataType = "RAW";
            if (!StartDocPrinter(h, 1, di)) throw new Exception("StartDocPrinter failed, error " + Marshal.GetLastWin32Error());
            try {
                StartPagePrinter(h);
                int w;
                if (!WritePrinter(h, data, data.Length, out w) || w != data.Length) throw new Exception("WritePrinter failed, error " + Marshal.GetLastWin32Error());
                EndPagePrinter(h);
            } finally { EndDocPrinter(h); }
        } finally { ClosePrinter(h); }
    }
}
"@

function Get-ReceiptBytes($slip) {
    $b = New-Object System.Collections.Generic.List[byte]
    $text = { param($t) $b.AddRange([Text.Encoding]::ASCII.GetBytes((ConvertTo-Plain $t) + "`n")) }
    $b.AddRange([byte[]](0x1B,0x40,0x1B,0x74,0x00))       # reset, code page 437 (box lines)
    $b.AddRange([byte[]](0x1B,0x61,0x01,0x1B,0x45,0x01))  # centre, bold
    & $text $Border
    $b.AddRange([byte[]](0x1B,0x64,0x01))                 # feed 1
    $b.AddRange([byte[]](0x1D,0x21,0x11,0x1D,0x42,0x01))  # double size, white on black
    & $text (" " + $slip.Title + " ")
    $b.AddRange([byte[]](0x1D,0x42,0x00,0x1D,0x21,0x01))  # normal colours, double height
    & $text $slip.Day
    $b.AddRange([byte[]](0x1D,0x21,0x00))                 # normal size
    & $text $Border
    $b.AddRange([byte[]](0x1B,0x45,0x00,0x1B,0x61,0x00))  # bold off, left
    $b.AddRange([byte[]](0x1B,0x64,0x01))
    foreach ($l in $slip.Lines) {
        if ($l.StartsWith('{BOX1}')) {
            # Line spacing = font height (24 dots) so the box's two halves join up.
            $b.AddRange([byte[]](0x1B,0x33,24,0xDA,0xC4,0xC4,0xBF,0x20))   # top of box
            & $text $l.Substring(6)
        } elseif ($l.StartsWith('{BOX2}')) {
            $b.AddRange([byte[]](0xC0,0xC4,0xC4,0xD9,0x20))                # bottom of box
            & $text $l.Substring(6)
            $b.AddRange([byte[]](0x1B,0x32))                               # normal spacing
        } else { & $text $l }
    }
    $b.AddRange([byte[]](0x1B,0x61,0x01,0x1B,0x45,0x01))  # centre, bold
    & $text $Border
    foreach ($f in $slip.Footer) { & $text $f }
    if ($slip.Footer.Count) { & $text $Border }
    $b.AddRange([byte[]](0x1B,0x64,0x05,0x1D,0x56,0x42,0x00))  # feed, cut
    return ,$b.ToArray()
}

function Send-Slip($slip) {
    $printer = Find-Printer
    if (-not $printer) { Write-Log 'No Epson printer found. Nothing printed.'; Write-Host 'No Epson printer found.'; return $false }
    try {
        if (-not ('GamesRawPrinter' -as [type])) { Add-Type -TypeDefinition $RawPrinterCode }
        [GamesRawPrinter]::Send($printer, (Get-ReceiptBytes $slip))
        Write-Log "Printed '$($slip.Title) $($slip.Day)' on '$printer'."
        Write-Host "Sent to receipt printer: $printer"
        return $true
    } catch {
        Write-Log "Print failed on '$printer': $($_.Exception.Message)"
        Write-Host "Print failed: $($_.Exception.Message)"
        return $false
    }
}

# ---- the two ways to print ----------------------------------------------

# The 8:00 run: wait for the report, say so if it is late, never print it twice.
function Invoke-Daily {
    $day = (Get-Date).Date.AddDays(-1)
    $stamp = $day.ToString('yyyy-MM-dd')
    $done = Join-Path $AppDir 'last-printed.txt'
    if ((Test-Path $done) -and ((Get-Content -LiteralPath $done -Raw).Trim() -eq $stamp)) {
        Write-Log "Already printed $stamp."; return
    }
    $start = Get-Date
    $noticed = $false
    while ($true) {
        try { $result = Get-Report (Get-Settings) $day }
        catch { $result = @{ Status = 'error'; Detail = "Settings problem: $($_.Exception.Message)" } }
        if ($result.Status -eq 'ok') {
            if (Send-Slip (New-ReportSlip $result.Report $day)) { Set-Content -LiteralPath $done -Value $stamp; return }
        } else {
            Write-Log "Waiting ($($result.Status)): $($result.Detail)"
        }
        $waited = ((Get-Date) - $start).TotalMinutes
        if ($result.Status -ne 'ok' -and -not $noticed -and ($waited -ge $NoticeAfter -or $result.Status -eq 'badkey')) {
            $why = switch ($result.Status) {
                'missing' { "No report has been received. This does NOT mean no games are off. Still checking." }
                'badkey'  { "The report key was not accepted. Run GameReport.bat and choose U." }
                default   { "Could not reach the report. Check the internet. Still checking." }
            }
            $noticed = Send-Slip (New-NoticeSlip 'NO GAME REPORT' $why $day)
        }
        if ($waited -ge $GiveUpAfter) { Write-Log "Gave up on $stamp."; return }
        Start-Sleep -Seconds ($RetryEvery * 60)
    }
}

# "Print now": one try, and say what happened.
function Invoke-PrintNow {
    $day = (Get-Date).Date.AddDays(-1)
    try { $result = Get-Report (Get-Settings) $day }
    catch { $result = @{ Status = 'error'; Detail = "Settings problem: $($_.Exception.Message)" } }
    if ($result.Status -eq 'ok') { [void](Send-Slip (New-ReportSlip $result.Report $day)) }
    else {
        Write-Log "Print now ($($result.Status)): $($result.Detail)"
        Write-Host "Nothing to print: $($result.Detail)"
        [void](Send-Slip (New-NoticeSlip 'NO GAME REPORT' "$($result.Detail) This does NOT mean no games are off." $day))
    }
}

# ---- setup / removal ----------------------------------------------------

function Read-Settings {
    while ($true) {
        $url = (Read-Host 'Report web address (like https://something.pages.dev)').Trim().TrimEnd('/')
        if ($url -notmatch '^https://') { $url = 'https://' + ($url -replace '^http://', '') }
        $secure = Read-Host 'Read key (right-click to paste; it stays hidden)' -AsSecureString
        New-Item -ItemType Directory -Force -Path $AppDir | Out-Null
        # The key is encrypted for this Windows user (DPAPI).
        @{ url = $url; key = (ConvertFrom-SecureString $secure) } | ConvertTo-Json | Set-Content -LiteralPath $Config
        Write-Host 'Checking...'
        $result = Get-Report (Get-Settings) ((Get-Date).Date.AddDays(-1))
        if ($result.Status -eq 'ok' -or $result.Status -eq 'missing') { Write-Host 'Address and key work.'; return }
        Write-Host "That did not work: $($result.Detail)"
        if ((Read-Host 'Try typing them again? (y/n)') -notmatch '^y') { return }
    }
}

function Install-Report {
    New-Item -ItemType Directory -Force -Path $AppDir | Out-Null
    [IO.File]::WriteAllText($AppFile, [IO.File]::ReadAllText($env:GAMES_SELF))
    $keep = $false
    if (Test-Path $Config) {
        try {
            $state = (Get-Report (Get-Settings) ((Get-Date).Date.AddDays(-1))).Status
            if ($state -eq 'ok' -or $state -eq 'missing') {
                $keep = (Read-Host 'Keep the saved web address and key? (y/n)') -match '^y'
            }
        } catch { }
    }
    if (-not $keep) { Read-Settings }

    $action   = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" daily"
    $trigger  = New-ScheduledTaskTrigger -Daily -At $PrintAt
    # StartWhenAvailable: if the PC was off or asleep at 8, run as soon as it can.
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -WakeToRun -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Minutes ($GiveUpAfter + 30))
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
        -Description "Prints yesterday's turned-off games at $PrintAt." -Force -ErrorAction Stop | Out-Null

    $ws = New-Object -ComObject WScript.Shell
    $pl = $ws.CreateShortcut($PrintLnk)
    $pl.TargetPath = 'powershell.exe'
    $pl.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" print"
    $pl.IconLocation = 'shell32.dll,16'
    $pl.Description = "Print yesterday's turned-off games now"
    $pl.Save()

    Write-Log 'Installed.'
    $p = Find-Printer
    Write-Host ''
    Write-Host "Set up. The list prints every day at $PrintAt."
    if ($p) { Write-Host "Printer: $p" } else { Write-Host 'Warning: no Epson printer found right now.' }
    Write-Host 'To print it again: double-click "Print games turned off" on the desktop.'
    if ((Read-Host 'Print it now as a test? (y/n)') -match '^y') { Invoke-PrintNow }
}

function Uninstall-Report {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $PrintLnk -Force -ErrorAction SilentlyContinue
    Set-Location $env:TEMP
    Remove-Item -LiteralPath $AppDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'Removed. The daily game list will no longer print.'
}

$mode = if ($args.Count -gt 0) { [string]$args[0] } else { [string]$env:GAMES_MODE }
switch ($mode.ToLower()) {
    'daily'     { Invoke-Daily; break }
    'print'     { Invoke-PrintNow; break }
    'uninstall' { Uninstall-Report; break }
    'install'   { Install-Report; break }
    'load'      { break }   # for tests: define the functions only
    default {
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Write-Host 'The game report is already set up.'
            Write-Host '  P = print now    U = update / change address or key    R = remove it    anything else = quit'
            $c = Read-Host 'Choice'
            if ($c -match '^p') { Invoke-PrintNow } elseif ($c -match '^u') { Install-Report } elseif ($c -match '^r') { Uninstall-Report }
        } else {
            Install-Report
        }
    }
}
