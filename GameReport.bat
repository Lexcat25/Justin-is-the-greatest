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
$UpdateUrl = 'https://raw.githubusercontent.com/Lexcat25/Justin-is-the-greatest/main/GameReport.bat'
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

# Tuesday recap: every game still off, longest first, with its work order status.
function Get-RecapLines($report) {
    $lines = @()
    $off = @($report.still_off | Where-Object { $_ })
    $lines += ''
    $lines += "{HEAD} ALL GAMES STILL OFF ($($off.Count)) "
    $lines += ''
    if ($off.Count -eq 0) { $lines += Split-Lines 'Every game is up and running!' $Width ''; return $lines }
    foreach ($g in $off) {
        $tag = if ($g.days -eq 1) { '1 day' } else { "$($g.days) days" }
        $name = @(Split-Lines $g.name ($Width - $tag.Length - 2) '')
        $name[0] = $name[0].PadRight($Width - $tag.Length) + $tag
        $lines += $name
        $wo = if ($g.wo) { "WO $($g.wo): " } else { '' }
        $lines += Split-Lines ($wo + $g.status) $Width '  '
        if ($g.parts) { $lines += Split-Lines ('Part ' + $g.parts) $Width '  ' }
        if ($g.note)  { $lines += Split-Lines ('Note: ' + $g.note) $Width '  ' }
        $lines += ''
    }
    return $lines
}

function Test-RecapDay([datetime]$day) { return $day.AddDays(1).DayOfWeek -eq [DayOfWeek]::Tuesday }

function New-ReportSlip($report, [datetime]$day, [switch]$Recap) {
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
    if ($Recap -or (Test-RecapDay $day)) {
        $lines += Get-RecapLines $report
        $footer = @($footer | Where-Object { $_ -ne '*** PERFECT DAY ***' }) + "$(@($report.still_off | Where-Object { $_ }).Count) still off in total"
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

# Gattitown logo, 1-bit raster for ESC/POS (GS v 0): 1 = black, rows of $LogoBytesPerRow bytes.
$LogoBytesPerRow = 60
$LogoRows = 159
$LogoB64 = @'
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAeAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAH/wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
Af/8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB///AAAAAAAAP//w
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD///gAAAAAAAf//wAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/gAH///wAAAAAAAf//gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAP//gAP///4AAAAAAA///gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAf//gAf///8AAAAAAB///gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIAAAf//gA
//j/+AAAAAAB///gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/4AAAf//gA/+Af+AAAAAAD///g
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA//4AAA///gB/4AP/AAAAAAD///gAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//4AAA///gB/4AH/AAAAAAH/j/gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAH//4AAB///gB/wAH/AAAAAAP/D/gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAH//4AAB/5/wD/gAD/AAAAAAP/D/gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//8AAB/x/wD
/gAD/gAAAAAf+D/gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP//8AAD/h/wD/gAD/gAAAAA/8D/g
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP//8AAD/h/wD/gAD/gAAAAB/8D/AAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP/f8AAH/B/wD/gAD/gAAAAD/4D/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAA/8AAAAAAAAAf8P8AAH/A/wD/gAD/gAAAAH/wD/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD//AAAAA
AAAAf8P8AAP/A/wD/wAH/AAAAAP/gD/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP//wAAAAAAAA/8P+AAf+A/wD
/wAH/AAAAA//gD/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA///4AAAAAAAA/4P+AA/+A/wD/4AP/AAAAD//AH//
4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB///8AAAAAAAA/4P+AA/8A////8Af/AAAAf/+AH//4AAP//gAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAD///+AAAAAAAB/wP+AB/4A/////D//AAAB//8AH//4AB///8AAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAH////AAAAAAAB/wH+AD/4A////////AAAD//wAH//4AH////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAf4H/8//AAAA
AAAD/wH+B//wA////////AAAD//gAH//4A/////4A8AAAAAAAAAAAAAAAAAAAAAAAAAAf////gH/gAAAAAAH/gH////gA///
/////AAAD//AAH//4D/////+A/8AAAAAAAAAAAAAAAAAAAAAAAAD/////AD/gAAAAAAP/gH////AA////////AAAD/8AAH//
4P//////A//4AAAAAAAAAAAAAAAAAAAAAAAP////+AD/gAAAAAAP/AH///+AA/////+H/AAAD/wAAD//4f//////w///gAAA
AAAAAAAAAAAAAAAAAAB/////8AB/gAAAAAAf+AH///8AA///+AAD/AAAD/AAAAA/4///4f//4////gAAAAAAAAAAAAAAAAAA
AAH/////8AB/gAAAAAB/+AH///4AA/3/gAAD/AAAH/AAAAA/z//4AAf/9/////gAAAAAAAAAAAAAAAAAAAP/////4AB/wAAA
AAD/8AH///wAAAD/gAAD/AAAH//wAH1////AAAH////////AAAAAAAAAAAAAAAAAAA//////4AB/wAAAAAH/4AD///gAAAD/
zwAD/AAAH//wAP////8AHwB////////8AAAAAAAAAAAAAAAAAB///gH/4AB/gAf/gAf/wAD//+AAAB///wAD/AAAH//wAP//
//wAf+Af////////4AAAAAAAAAAAAAAAAD//wAAfxgD/gP//+B//gADwf8AAAf///wAD/AAAH//gAP////gB//AP//j/////
/4AAAAAAAAAAAAAAAH/+AAADxwD/h////z//AAAAf8fAAf///wAD/AB8H//gAP///+AD//gD//AD//////8AAAAAAAAAAAAA
AP/4AAAAz4P/n//////+AAAAf//AAf///wAD/AP/n//gAP///8AH//wB//AAH//////wAAAAAAAAAAAAAf/gH/AAD///////
///8AAA////AAf///wAD/A/////gAP///4AH//wA//4AAf//////AAAAAAAAAAAAA//AP/gAD//////////wAAB////AAf//
/wAD/B/////gAP///wAP//4A///AAAf//////AAAAAAAAAAAB/8Af/wAD//////////wAAB////AAf///wAD/D/////gAP//
/gAP//4Af//AAAH///////AAAAAAAAAAD/4Af/4AB///////////8AB////AAf///wAD/H/////gAP///AAf//4AP//AAAH/
///////AAAAAAAAAD/wA//4AA/////gAf///8AB////AAf///wAD/P/////gAP///AAf//4AP//AADH////////8AAAAAAAA
H/wA//8AAf///4AAD///8AB////AAf///wAD///////gAP//+AAf//4AH//gAD//8P//////4AAAAAAAH/gA//8AAf///gAA
A///8AB////AAf///wAD///////gAP//8AA///4AH//gAD//4P///////4AAAAAAH/AA//8AAP//+A+AAf//8AB////AAf//
/4AD///////AAf//8AA///4AH//gAD//4P////////4AAAAAP+AA//+AAP//4H/AAP//8AB////gAf///4AD///H///AAf//
8AA///4AH//gAD//wH/gf//////gAAAAP+AA//+AAP//wf/gAP//8AA////gAP///4AD//8B///AAf//4AA///4AD//gAD//
gH/gA///////AAAAP+AA//+AAH//gf/wAH//+AA////gAP///4AD//8B///AAf//4AB///wAD//gAD//gH/gAB///////AAA
f8AA//+AAH//A//wAH//+AA////gAP///4AD//4A///AAf//4AB///wAD//wAD//AH/+AA///////4AAf8AA//+AAH/+Af/4
AD//+AA////gAP///4AD//4A///AAf//wAB///wAD//wAB/+AH//gA8P//////AAf8AA///AAD/+AP/4AD//+AA////gAP//
/4AD//4A///AAf//wAB///wAD//wAB/+AD//g/4Af/////wAf8AA///AAD/8AH/4AD//+AA////gAP///4AD//4B///AAf//
wAB///wAD//wAB/8AD//h/4AAf////8Af4AAf//AAD/8AH/4AD//+AA////gAP///4AD//8B///AAf//wAB///wAD//wAB/4
AD//D//gAB////+Af4AAf//AAD/8AD/8AB//+AAf///gAP///4AD//+H///AAf//wAD///wAD//4AB/4AD//D//4AB/////A
f4AAf//AAD/8AD/8AB///AAf///gAP///4AD///////AAf//wAD///gAD//4AB/wAB/+H//4AB/////gf8AAf//AAD/8AD/8
AB///AAf///gAP///4AD//////+AA///wAD///gAD//4AB/gAB/+P//4AD/gP//wf8AAf//gAD/8AD/8AB///AAf///gAP//
/4AD//////+AA///wAD///gAD//4AA/gAB/8P//wAD4AA//wf8AAP//gAH/8AH/8AB///AAf///gAP///4AD//////+AA///
wAD///gAH//4AA/AAB/8f//wADgAAP/4f8AAP//gAH/+AH/+AA///AAf///gAP///4AD//////+AA///wAD///gAH//8AA+A
AA/4f//gAGAAAD/4f8AAP//gAH//AP/8AA///AAf///gAP///4AD//////+AA///wAD///AAH//8AA8IAA/w///gAAD8AB/8
f+AAP//gAP//w//AAA///AAP///gAH///4AD//////+AA///wAH///AAP//8AA8YAA/x///gAAP+AA/8P+AAH//gAP////4A
AA///gAP///gAH///4AD//////+AA/8/4AH///AAP//8AA4cAA/h///AAA//AAf+P/AAH//gAP////gCAA///gAP///wAH//
/4AD//////+AA/4/4AH///AAP//8AAQ8AA/j///AAD//gAf+P/AAH//gAf///+AfAAf//gAP///wAH/H/4AD//////+AA/4/
4AH//+AAf//8AAR8AAfD//+AAH//gAf+H/gAD//gA////4D/AAf//gAP///wAH/H/4AD//////+AA/w/8AH//+AA///+AAB8
AAfH//+AAP//gAP+H/wAD//gA////gH/AAf//gAP///wAH/H/4AD//////+AA/x/8AH//+AA///+AAD+AAeP//+AAf//gAP+
H/4AB//AB////Af/AAf//gAP/H/wAH+H/4AD//////+AA/h/+AH//8AB///+AAH+AAcP//8AA///AAP+D/8AB//AH///8A//
gAP//gAP/H/wAH+P/4AD//////+AAfD//AD//8AD///+AAH+AAMf//8AA///AAf+D/+AA/8AP///4A//gAP//gAH/H/wAD8P
/4AD//////+AAMH//AD//4AH///+AAP+AAIf//4AB///AAf+B//gAPwAf///wB//gAP//wAH+H/wAD8P/4AD//////+AAAP/
/gD//4AP////AAf/AAA///4AB//+AAf+A//4AAAB////wB//gAP//wAH+P/4ABwf/4AAB//////AAAP//wB//wAf////AAf/
AAB///wAD//+AAf+Af/4AAAH////gB//gAP//wAH+P/4AAA/wAAAB//////gAA///4A//gA/////AA//AAB///wAD//+AA/+
Af/gAAA/////gB//wAH//wAD8P/4AAA/wAAAB//////wAB///+Af/AD/////AB//AAD///wAH//8AA/8Af/B8Af/////AB//
wAH//wAB4f/8AAB/wAA////////8AP////gH8AH/////AB//gAD///gAH//8AB/8A/+D////////AB//wAH//4AAAf/+AAH/
//////////////////4AAA//////AD//gAH///gAH//4AB/8B/8P////////AB//wAD//4AAA///AAP/////////////////
///AAD//////gD//gAP///AAP//4AB/4B/4f///////+AA//wADz/8AAB///wB//////////////////////////////gH//
gAP///AAP//wAD/4D/w////////+AA//gABh/8AAD///////////////////////////////////gP//wAf///AAf//wAD/4
D/g////////+AAf/gAAB/+AAH///////////////////////////////////gP//wAf//+AAf//wAH/wH/h////////+AAP/
AAAD//AAf///////////////////////////////////gf//wA///+AAf//gAH/wH/B/////////AAH+MAAD//4H////////
////////////////////////////w///wA///8AA///gAP/wH/B/////gAf/AAB4OAAH////////////////////////////
////////////w///4B///8AA///AAP/gH/B////AAAD/AAAAfAAf////////////////////////////////////////x///
4D///4AB///AAP/gH+A//+AAAAB/gAAA/wA/////////////////////////////////////////////4D///4AB///AAf/A
H+A/+AAAAAA/gAAB/8H/////////////////////////////////////////////8H///4AD//+AAf/AH+AGAAAAAAAfwAAD
////////////////////////////////////////////////8H///wAD//+AA/+AP+AAAAAAAAAP4AAH////////////////
////////////////////////////////8P///wAD//8AA/+AP+AAAAAAAAAH8AAf////////////////////////////////
////////////////8f///gAH//8AA/+AP+AAAAAAAAAD/AD/////////////////////////////////////////////////
/////gAH//8AB/8AH+AAAAAAAAAD///////////////////////////////////////////////////////+PgAH//4AB/8A
H/AAAAAAAAAB///////////////////////////////////////////////////////+AAAP//4AD/4AH/AAAAAAAAAB////
///////////////////////////////////////////////////+AAAP//wAD/4AH/AAAAAAAAAB////////////////////
////////////////////////////////////wAAf//wAD/4AH/gAAAAAAAAA////////////////////////////////////
/////////////////////AAP//wAH/wAD/gAAAAAAAAA////////////////////////////////////////////////////
/////+AB//gAH/wAD/wAAAAAAAAA//////////////////////////////////////////////////////////4Af/gAP/8A
D/4AAAAAA/4A///////////////////////////////////////////////////////////gfPAAP//wB/8AAAAA//+A////
///////////////////////////////////////////////////////+/AAAP//wB//AAAB////A////////////////////
//wf/wP/g/A+AH+H////////////////////////+AAAf//gA//wAD/////A/////////////////////+AD/wH/A/A+AD4A
/////////////////////////wAAf//gA//+D//////A/////////////////////8AB/wH/AeA+ADwA////////////////
//////////AAf//AAf/8H//////g/////////////////////4AA/gH/AeA+ADgA//////////////////////////8AA//A
AP/wP//////g/////////////////////wAA/gD/AeA+DHgB///////////////////////////4Af/AAP/gf//////g////
/////////////////wPg/gD/AMA+D/A9//////wH////////////////////g/+AAP/Af//////g/////////////gf/////
/gf3/AB/AMAeD/A///////wAf/////////////////////+AAP+Af//////g///////////+/gP//////g///BB+AEAeAHgP
//////wAP/////////////////////8AAP+A///////A//////////8A/gP//+H//g+AODA+AAAeAHgD//8H//wAH8D/////
//////////////8AAf8A///////B/////////+AB/AH//8D//g8AODg+CAQeAHwB//4D//wQH4D///////////////////8A
Af8A///////B////////+YAB/AH//4B//g8AODg+CAQeAH4A//4D//gcH4D/B/////////////////4AAf8A//////+D////
///+AYAB/AD//4B//g8AMAAeCAQeD/+Af/4D//g8HwD/AH////////////////4AAf8Af/////8D///////AA4AD/AD//4B/
/gfwcAAeDA4eD//gf/4D//g8HgB/AB////////////////wAAf8Af/////8H//////8AA8cD+DB//8D//wPgcAAcHA4OD/vg
f/8D//gAHgB+AA4P//////////////wAAf8Af/////4P/////4eAA/8H+DB//+D//wHAcAAMHh4OAHDgf/+H//gAHAB+AA4A
f/////////////gAAf8AP/////gP/////weAB/4H+Dg//////4AA4P4MHh4OAHAA//////gAPBB+DgYAD/////////////gA
Af+AH/////Af////DwOOB/4P+Dg//////8AB4P4EHj4OAGAA//////gAeBh+DgYAGD//////////H/gAAP+AH////+A////g
B4P+D/4P8AAf/////+AD4P8MPz8OAHAB//////gx+Dg+DgfAGD3/////////APAAAP/AD////4D///8AA4P+D/wP8AAf////
//gP//////////wH//////A/8Dg+AA/AGDgf/////wOeAAAAAP/AA////AH///8AAYP8D/wf8AAP////////////////////
//////B/4AA8AA/B8DgB/////7keAAAAAP/gAP//8AP///+AAYP8H/gf8A4H//////////////////////////B/4AA8AB/B
8HgA/////7keAAAAAH/4AD/+AA////+DwYH8H/g4cH8H//////////////////////////B/wAAcAH+D8HgA/P///7geAAAA
AH/8AAAAAD////+DwcH4H/gAYP8P//////////////////////////h/weAcAP+D8HAB8B///7KeAAAAAD//AAAAAP////+B
wcH4P/AAIP//////////////////////////////gfwcEH+D8HB54Af//778AAAAAB//wAAAB//////BAcHwIHAAI///////
////////////////////////8/wcEH+D4HB/wAP////8AAAAAB//+AAAf//////AAcHwAGAB////////////////////////
//////////wYOD8D4PAfwAP////8AAAAAA///8A////////AA8DwAGB///////////////////////////////////+YOD8H
4OADgcf////8AAAAAAf////////////AD+DgAH/////////////////////////////////////8OB8H4OADge/////4AAAA
AAP////////////gf+DgB////////////////////////////////////////B8HwOADwP/////4AAAAAAH////////////g
/+Dg/////////////////////////////////////////98HweCHwD/////4AAAAAAB////////////g/+D/////////////
//////////////////////////////8PwcD/4B/////4AAAAAAAf///////////g//H/////////////////////////////
///////////////vwcD/8A/////wAAAAAAAH///////////gf///////////////////////////////////////////////
wcAf/A/////wAAAAAAAB///////////wf///////////////////////////////////////////////+8AHPg/////wAAAA
AAAAP//////////wf////////////////////////////////////////////////8AOHg/////wAAAAAAAAAf//////////
//////////////////////////////////////////////////gOBA/////gAAAAAAAAAAH/////////////////////////
//////////////////////////////////+OAA/////gAAAAAAAAAAD/////////////////////////////////////////
////////////////////AB/////gAAAAAAAAAAD/////////////////////////////////////////////////////////
////gB/////gAAAAAAAAAAB/////////////////////////////////////////////////////////////4H/////gAAAA
AAAAAAB////////////////////////////4AAAAAAAAAAP////////////////////////////AAAAAAAAAAAB/////////
////////////////4AAAAAAAAAAAAAAAAP/////////////////////////AAAAAAAAAAAA///////////////////////wA
AAAAAAAAAAAAAAAAAAAH//////////////////////+AAAAAAAAAAAA/////////////////////8AAAAAAAAAAAAAAAAAAA
AAAAAP////////////////////+AAAAAAAAAAAAf///////////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAD/////////
//////////8AAAAAAAAAAAAf/////////////////8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAf/////////////////8AAAAA
AAAAAAAP////////////////wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH////////////////4AAAAAAAAAAAAH////////
///////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH///////////////4AAAAAAAAAAAAD//////////////gAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAD//////////////wAAAAAAAAAAAAD/////////////gAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAD/////////////gAAAAAAAAAAAAB////////////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAB//
//////////AAAAAAAAAAAAAA///////////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD//////////+AAAAAA
AAAAAAAAf/////////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH/////////8AAAAAAAAAAAAAAP///////
/wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH////////4AAAAAAAAAAAAAAH///////4AAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP///////wAAAAAAAAAAAAAAB//////8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAA///////AAAAAAAAAAAAAAAA//////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAB/////+AAAAAAAAAAAAAAAAP////gAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD////4AAAAAAA
AAAAAAAAAD///4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP///AAAAAAAAAAAAAAAAAAf/8AAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAf/4AAAAAAAAAAAAAAAAAAD/AAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
'@

function Get-ReceiptBytes($slip) {
    $b = New-Object System.Collections.Generic.List[byte]
    $text = { param($t) $b.AddRange([Text.Encoding]::ASCII.GetBytes((ConvertTo-Plain $t) + "`n")) }
    $b.AddRange([byte[]](0x1B,0x40,0x1B,0x74,0x00))       # reset, code page 437 (box lines)
    $b.AddRange([byte[]](0x1B,0x61,0x01,0x1B,0x45,0x01))  # centre, bold
    $logo = [Convert]::FromBase64String(($LogoB64 -replace '\s', ''))
    $b.AddRange([byte[]](0x1D,0x76,0x30,0x00,($LogoBytesPerRow % 256),[Math]::Floor($LogoBytesPerRow / 256),($LogoRows % 256),[Math]::Floor($LogoRows / 256)))
    $b.AddRange($logo)                                     # GS v 0: logo picture
    $b.AddRange([byte[]](0x1B,0x64,0x01))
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
        } elseif ($l.StartsWith('{HEAD}')) {
            $b.AddRange([byte[]](0x1B,0x61,0x01,0x1B,0x45,0x01,0x1D,0x42,0x01))  # centre, bold, white on black
            & $text $l.Substring(6)
            $b.AddRange([byte[]](0x1D,0x42,0x00,0x1B,0x45,0x00,0x1B,0x61,0x00))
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

# "Print now": one try, and say what happened. -Recap adds the still-off list any day.
function Invoke-PrintNow([switch]$Recap) {
    $day = (Get-Date).Date.AddDays(-1)
    try { $result = Get-Report (Get-Settings) $day }
    catch { $result = @{ Status = 'error'; Detail = "Settings problem: $($_.Exception.Message)" } }
    if ($result.Status -eq 'ok') { [void](Send-Slip (New-ReportSlip $result.Report $day -Recap:$Recap)) }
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

# Fetch the newest GameReport.bat from GitHub and swap it in (the installed copy the
# 8:00 task runs, and the .bat that was double-clicked). The address and key stay.
# NOTE: never change the batch lines at the top of this file. cmd keeps reading the
# .bat after PowerShell exits, so replacing it mid-run is only safe while they match.
function Update-FromGitHub {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host 'Checking GitHub for a newer version...'
    try {
        $bytes = (Invoke-WebRequest -Uri ($UpdateUrl + '?t=' + [DateTime]::UtcNow.Ticks) -UseBasicParsing -TimeoutSec 30).Content
        if ($bytes -is [string]) { $bytes = [Text.Encoding]::UTF8.GetBytes($bytes) }
    } catch { Write-Host "Could not download the update: $($_.Exception.Message)"; return }
    $new = [Text.Encoding]::UTF8.GetString($bytes)
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($new, [ref]$null, [ref]$errs)
    if (-not $new.StartsWith('<# :') -or $new -notmatch "TaskName = 'GattiGamesReport'" -or $errs.Count) {
        Write-Host 'The download does not look like a working GameReport.bat. Nothing was changed.'
        return
    }
    $old = if (Test-Path $AppFile) { [IO.File]::ReadAllBytes($AppFile) } else { @() }
    if ([Convert]::ToBase64String($old) -eq [Convert]::ToBase64String($bytes)) { Write-Host 'Already up to date.'; return }
    [IO.File]::WriteAllBytes($AppFile, $bytes)
    if ($env:GAMES_SELF -and (Test-Path $env:GAMES_SELF) -and ($env:GAMES_SELF -ne $AppFile)) {
        try { [IO.File]::WriteAllBytes($env:GAMES_SELF, $bytes) } catch { Write-Host "Note: could not update $env:GAMES_SELF itself." }
    }
    Write-Log 'Updated from GitHub.'
    Write-Host 'Updated. The 8:00 print uses the new version from now on.'
    if ((Read-Host 'Print it now to check? (y/n)') -match '^y') {
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" print" -Wait
    }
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
    'recap'     { Invoke-PrintNow -Recap; break }
    'update'    { Update-FromGitHub; break }
    'uninstall' { Uninstall-Report; break }
    'install'   { Install-Report; break }
    'load'      { break }   # for tests: define the functions only
    default {
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Write-Host 'The game report is already set up.'
            Write-Host '  P = print now'
            Write-Host '  T = print now with the still-off recap (prints by itself on Tuesdays)'
            Write-Host '  U = update from GitHub'
            Write-Host '  K = change web address or key'
            Write-Host '  R = remove it'
            Write-Host '  anything else = quit'
            $c = Read-Host 'Choice'
            if ($c -match '^p') { Invoke-PrintNow }
            elseif ($c -match '^t') { Invoke-PrintNow -Recap }
            elseif ($c -match '^u') { Update-FromGitHub }
            elseif ($c -match '^k') { Install-Report }
            elseif ($c -match '^r') { Uninstall-Report }
        } else {
            Install-Report
        }
    }
}
