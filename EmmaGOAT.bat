<# : ---- batch part: hands this same file to PowerShell, then stops ----
@echo off
set "EMMA_SELF=%~f0"
set "EMMA_MODE=%~1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "iex ([IO.File]::ReadAllText($env:EMMA_SELF))"
echo.
pause
exit /b
#>
# ---- PowerShell part ----------------------------------------------------
# Emma is the GOAT! printer
#   Double-click EmmaGOAT.bat  -> install (or, if already installed, remove / test)
#   Every day at 11:00 AM the Epson receipt printer prints the message below.
#   Remove: the "Remove Emma GOAT printer" desktop shortcut, or run this file again.

$Message  = 'Emma is the GOAT! '
$PrintAt  = '11:00'
$TaskName = 'EmmaIsTheGOAT'
$AppDir   = Join-Path $env:LOCALAPPDATA 'EmmaGOAT'
$AppFile  = Join-Path $AppDir 'EmmaGOAT.ps1'
$LogFile  = Join-Path $AppDir 'log.txt'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Remove Emma GOAT printer.lnk'
# Print-now hotkey. Windows only honours .lnk hotkeys for Desktop / Start Menu shortcuts,
# so this one lives in the Start Menu (no extra desktop icon).
$Hotkey   = 'CTRL+ALT+G'
$PrintLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Print Emma is the GOAT.lnk'

function Write-Log($text) {
    if (Test-Path $AppDir) { Add-Content -LiteralPath $LogFile -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text) }
}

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
public static class EmmaRawPrinter {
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
            DOCINFO di = new DOCINFO(); di.pDocName = "Emma is the GOAT"; di.pDataType = "RAW";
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

function Get-ReceiptBytes {
    $b = New-Object System.Collections.Generic.List[byte]
    $b.AddRange([byte[]](0x1B,0x40))          # ESC @   reset
    $b.AddRange([byte[]](0x1B,0x61,0x01))     # ESC a 1 centre
    $b.AddRange([byte[]](0x1B,0x45,0x01))     # ESC E 1 bold
    $b.AddRange([byte[]](0x1D,0x21,0x11))     # GS ! 17 double width + height
    $b.AddRange([Text.Encoding]::ASCII.GetBytes($Message + "`n"))
    $b.AddRange([byte[]](0x1D,0x21,0x00,0x1B,0x45,0x00))  # normal size, bold off
    $b.AddRange([byte[]](0x1B,0x64,0x05))     # ESC d 5 feed 5 lines
    $b.AddRange([byte[]](0x1D,0x56,0x42,0x00))# GS V B 0 feed + cut (ignored if no cutter)
    return ,$b.ToArray()
}

function Send-Print {
    $printer = Find-Printer
    if (-not $printer) { Write-Log 'No Epson printer found. Nothing printed.'; Write-Host 'No Epson printer found. Nothing printed.'; return }
    try {
        if (-not ('EmmaRawPrinter' -as [type])) { Add-Type -TypeDefinition $RawPrinterCode }
        [EmmaRawPrinter]::Send($printer, (Get-ReceiptBytes))
        Write-Log "Printed receipt on '$printer'."
        Write-Host "Sent to receipt printer: $printer"
    } catch {
        Write-Log "Receipt print failed on '$printer': $($_.Exception.Message). Trying a normal print job."
        Write-Host "Receipt mode failed ($($_.Exception.Message)); trying a normal print job."
        Add-Type -AssemblyName System.Drawing
        $doc = New-Object System.Drawing.Printing.PrintDocument
        $doc.PrinterSettings.PrinterName = $printer
        $doc.DocumentName = 'Emma is the GOAT'
        $w = $doc.DefaultPageSettings.PaperSize.Width
        $doc.DefaultPageSettings.PaperSize = New-Object System.Drawing.Printing.PaperSize('Emma', $w, 150)
        $doc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(5, 5, 10, 10)
        $msg = $Message
        $doc.add_PrintPage({
            param($sender, $e)
            $font = New-Object System.Drawing.Font('Arial', 20, [System.Drawing.FontStyle]::Bold)
            $fmt  = New-Object System.Drawing.StringFormat
            $fmt.Alignment = [System.Drawing.StringAlignment]::Center
            $b = $e.MarginBounds
            $rect = New-Object System.Drawing.RectangleF($b.X, $b.Y, $b.Width, $b.Height)
            $e.Graphics.DrawString($msg, $font, [System.Drawing.Brushes]::Black, $rect, $fmt)
            $e.HasMorePages = $false
        }.GetNewClosure())
        $doc.Print()
        Write-Log "Printed normal job on '$printer'."
    }
}

function Install-Emma {
    New-Item -ItemType Directory -Force -Path $AppDir | Out-Null
    [IO.File]::WriteAllText($AppFile, [IO.File]::ReadAllText($env:EMMA_SELF))

    $action   = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" print"
    $trigger  = New-ScheduledTaskTrigger -Daily -At $PrintAt
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings `
        -Description "Prints '$Message' every day at $PrintAt." -Force | Out-Null

    $ws = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut($Shortcut)
    $lnk.TargetPath = 'powershell.exe'
    $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$AppFile`" uninstall"
    $lnk.IconLocation = 'shell32.dll,31'
    $lnk.Description = 'Removes the Emma is the GOAT daily print'
    $lnk.Save()

    $pl = $ws.CreateShortcut($PrintLnk)
    $pl.TargetPath = 'powershell.exe'
    $pl.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" print"
    $pl.IconLocation = 'shell32.dll,16'
    $pl.Description = 'Print Emma is the GOAT now'
    $pl.Hotkey = $Hotkey
    $pl.WindowStyle = 7
    $pl.Save()

    Write-Log 'Installed.'
    $p = Find-Printer
    Write-Host ''
    Write-Host "Installed! '$Message' will print every day at $PrintAt."
    if ($p) { Write-Host "Printer: $p" } else { Write-Host 'Warning: no Epson printer found right now. Installed printers:'; Get-CimInstance Win32_Printer | ForEach-Object { Write-Host "  $($_.Name)" } }
    Write-Host "Print it any time: press $Hotkey (or Start menu > Print Emma is the GOAT)."
    Write-Host 'To remove it: double-click "Remove Emma GOAT printer" on the desktop.'
    if ((Read-Host 'Print a test page now? (y/n)') -match '^y') { Send-Print }
}

function Uninstall-Emma {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Shortcut -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $PrintLnk -Force -ErrorAction SilentlyContinue
    Set-Location $env:TEMP
    Remove-Item -LiteralPath $AppDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'Removed. Emma will no longer be printed daily (she is still the GOAT).'
    Start-Sleep -Seconds 4
}

$mode = if ($args.Count -gt 0) { [string]$args[0] } else { [string]$env:EMMA_MODE }
switch ($mode.ToLower()) {
    'print'     { Send-Print; break }
    'uninstall' { Uninstall-Emma; break }
    'install'   { Install-Emma; break }
    default {
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Write-Host 'Emma GOAT printer is already installed.'
            Write-Host '  U = update to this version    R = remove it    T = print a test page    anything else = quit'
            $c = Read-Host 'Choice'
            if ($c -match '^u') { Install-Emma } elseif ($c -match '^r') { Uninstall-Emma } elseif ($c -match '^t') { Send-Print }
        } else {
            Install-Emma
        }
    }
}
