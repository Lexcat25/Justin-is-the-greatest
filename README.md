# Emma is the GOAT!

Prints **"Emma is the GOAT!"** in big bold letters on the Epson receipt printer (POS) every day at 11:00 AM.

## Install
1. Download [`EmmaGOAT.bat`](EmmaGOAT.bat) (click it, then the download button).
2. Double-click it. If Windows shows a blue "Windows protected your PC" box, click **More info → Run anyway**.
3. Say `y` to print a test page.

No admin rights needed. It runs as your Windows user, so the PC has to be on and you have to be signed in at 11:00.

## Remove
Double-click **Remove Emma GOAT printer** on the desktop. Running `EmmaGOAT.bat` again also offers **R = remove**.

## Details
- Sends ESC/POS commands straight to the Epson (TM-series) printer: centred, bold, double size, then feed + cut. If that fails it falls back to a normal short print job. It never prints to a non-Epson printer.
- Files: `%LOCALAPPDATA%\EmmaGOAT\` (a copy of the script + `log.txt`). Task Scheduler entry: `EmmaIsTheGOAT`.
- To change the message or time, edit `$Message` / `$PrintAt` at the top of the PowerShell part, then run it again.
- If the POS software holds the printer open, the 11:00 print can wait in the queue or fail. `log.txt` will show which.
