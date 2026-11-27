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
#   Every day at 11:00 AM the Epson printer prints the message below.
#   Remove: the "Remove Emma GOAT printer" desktop shortcut, or run this file again.

$Message  = 'Emma is the GOAT! '
$PrintAt  = '11:00'
$TaskName = 'EmmaIsTheGOAT'
$AppDir   = Join-Path $env:LOCALAPPDATA 'EmmaGOAT'
$AppFile  = Join-Path $AppDir 'EmmaGOAT.ps1'
$LogFile  = Join-Path $AppDir 'log.txt'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Remove Emma GOAT printer.lnk'

function Write-Log($text) {
    if (Test-Path $AppDir) { Add-Content -LiteralPath $LogFile -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text) }
}

function Find-Printer {
    $all = @(Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue)
    $epson = @($all | Where-Object { $_.Name -match 'epson' -and $_.Name -notmatch 'fax' })
    $pick = $epson | Where-Object { $_.Default } | Select-Object -First 1
    if (-not $pick) { $pick = $epson | Select-Object -First 1 }
    if (-not $pick) { $pick = $all | Where-Object { $_.Default } | Select-Object -First 1 }
    if ($pick) { return $pick.Name }
    return $null
}

function Send-Print {
    $printer = Find-Printer
    if (-not $printer) { Write-Log 'No printer found.'; Write-Host 'No printer found.'; return }
    Add-Type -AssemblyName System.Drawing
    $doc = New-Object System.Drawing.Printing.PrintDocument
    $doc.PrinterSettings.PrinterName = $printer
    $doc.DocumentName = 'Emma is the GOAT'
    $msg = $Message
    $doc.add_PrintPage({
        param($sender, $e)
        $font = New-Object System.Drawing.Font('Arial', 54, [System.Drawing.FontStyle]::Bold)
        $fmt  = New-Object System.Drawing.StringFormat
        $fmt.Alignment = [System.Drawing.StringAlignment]::Center
        $fmt.LineAlignment = [System.Drawing.StringAlignment]::Center
        $b = $e.MarginBounds
        $rect = New-Object System.Drawing.RectangleF($b.X, $b.Y, $b.Width, $b.Height)
        $e.Graphics.DrawString($msg, $font, [System.Drawing.Brushes]::Black, $rect, $fmt)
        $e.HasMorePages = $false
    }.GetNewClosure())
    try {
        $doc.Print()
        Write-Log "Printed on '$printer'."
        Write-Host "Sent to printer: $printer"
    } catch {
        Write-Log "Big-text print failed on '$printer': $($_.Exception.Message). Trying plain text."
        $Message | Out-Printer -Name $printer
        Write-Log "Printed plain text on '$printer'."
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

    Write-Log 'Installed.'
    $p = Find-Printer
    Write-Host ''
    Write-Host "Installed! '$Message' will print every day at $PrintAt."
    if ($p) { Write-Host "Printer: $p" } else { Write-Host 'Warning: no printer found right now.' }
    Write-Host 'To remove it: double-click "Remove Emma GOAT printer" on the desktop.'
    if ((Read-Host 'Print a test page now? (y/n)') -match '^y') { Send-Print }
}

function Uninstall-Emma {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Shortcut -Force -ErrorAction SilentlyContinue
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
            Write-Host '  R = remove it    T = print a test page    anything else = quit'
            $c = Read-Host 'Choice'
            if ($c -match '^r') { Uninstall-Emma } elseif ($c -match '^t') { Send-Print }
        } else {
            Install-Emma
        }
    }
}
