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
# Print-now hotkey: handled by the background listener (Start-HotkeyListener), NOT by a
# shortcut's "Shortcut key" box, which stops working while the POS program has the screen.
# To change the keys, edit the mods/vk numbers in EmmaHotkey.Register() below.
$Hotkey   = 'Ctrl+Alt+G'
$HotkeyTask = 'EmmaIsTheGOAT-Hotkey'
$StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Emma GOAT hotkey.lnk'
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

$HotkeyCode = @"
using System;
using System.Runtime.InteropServices;
public static class EmmaHotkey {
    [StructLayout(LayoutKind.Sequential)]
    struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32.dll", SetLastError = true)] static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint min, uint max);
    // Ctrl (2) + Alt (1) + no auto-repeat (0x4000), key G (0x47)
    public static bool Register() { return RegisterHotKey(IntPtr.Zero, 1, 0x4003, 0x47); }
    public static void Unregister() { UnregisterHotKey(IntPtr.Zero, 1); }
    public static int LastError() { return Marshal.GetLastWin32Error(); }
    public static bool Wait() {
        MSG m;
        while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { if (m.message == 0x0312) return true; }
        return false;
    }
}
"@

# Runs in the background for as long as the user is signed in. Uses Windows'
# RegisterHotKey, which works even when the POS program has the screen
# (shortcut-file hotkeys only work while Explorer has the screen).
function Start-HotkeyListener {
    $created = $false
    $mutex = New-Object System.Threading.Mutex($false, 'Local\EmmaGOATHotkey', [ref]$created)
    if (-not $created) { return }   # already running
    Add-Type -TypeDefinition $HotkeyCode
    if (-not [EmmaHotkey]::Register()) {
        Write-Log "Hotkey Ctrl+Alt+G could not be registered (error $([EmmaHotkey]::LastError())). Another program may already use it."
        $mutex.Dispose()
        return
    }
    Write-Log 'Hotkey listener started (Ctrl+Alt+G).'
    try {
        while ([EmmaHotkey]::Wait()) {
            try { Send-Print } catch { Write-Log "Hotkey print failed: $($_.Exception.Message)" }
        }
    } finally {
        # Only reached if Wait() legitimately returns false (practically never) or an
        # unhandled exception escapes the loop. Releases the OS-level hotkey + mutex
        # cleanly instead of relying solely on process-exit teardown.
        [EmmaHotkey]::Unregister()
        $mutex.Dispose()
        Write-Log 'Hotkey listener stopped.'
    }
}

function Stop-HotkeyListener {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*EmmaGOAT.ps1*hotkey*' } |
        ForEach-Object { Invoke-CimMethod -InputObject $_ -MethodName Terminate | Out-Null }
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
    $pl.WindowStyle = 7
    $pl.Save()

    # Hotkey listener: start at every sign-in, and right now.
    Stop-HotkeyListener
    $hkArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$AppFile`" hotkey"
    try {
        $hkAction   = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $hkArgs
        $hkTrigger  = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        # Also retry every 5 min for the rest of the session, so a listener that died comes
        # back without waiting for the next sign-in. A still-running listener is unaffected
        # (IgnoreNew, and the mutex makes any extra copy exit at once). An -AtLogOn trigger
        # has NO Repetition object of its own (setting .Interval on it throws), so borrow
        # one from a -Once trigger. Its own try: if this fails we still want the task.
        try {
            $hkTrigger.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)).Repetition
        } catch {
            Write-Log "Hotkey 5-minute retry not set: $($_.Exception.Message)"
        }
        $hkSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $HotkeyTask -Action $hkAction -Trigger $hkTrigger -Settings $hkSettings `
            -Description 'Listens for Ctrl+Alt+G to print Emma is the GOAT.' -Force -ErrorAction Stop | Out-Null
    } catch {
        # Some PCs only let admins make sign-in tasks; fall back to the Startup folder.
        Write-Log "Sign-in task failed: $($_.Exception.Message)"
        $sl = $ws.CreateShortcut($StartupLnk)
        $sl.TargetPath = 'powershell.exe'
        $sl.Arguments = $hkArgs
        $sl.WindowStyle = 7
        $sl.Save()
        Write-Log 'Hotkey will start from the Startup folder instead.'
    }
    Start-Sleep -Seconds 1   # let a just-stopped listener release its mutex first
    Start-Process powershell.exe -ArgumentList $hkArgs -WindowStyle Hidden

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
    Unregister-ScheduledTask -TaskName $HotkeyTask -Confirm:$false -ErrorAction SilentlyContinue
    Stop-HotkeyListener
    Remove-Item -LiteralPath $StartupLnk -Force -ErrorAction SilentlyContinue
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
    'hotkey'    { Start-HotkeyListener; break }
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
