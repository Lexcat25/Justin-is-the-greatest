# Emma is the GOAT!

Prints **"Emma is the GOAT!"** in big bold letters on the Epson receipt printer (POS) every day at 11:00 AM.

## Install
1. Download [`EmmaGOAT.bat`](EmmaGOAT.bat) (click it, then the download button).
2. Double-click it. If Windows shows a blue "Windows protected your PC" box, click **More info → Run anyway**.
3. Say `y` to print a test page.

## Print it any time
Press **Ctrl+Alt+G**, even while the POS program is open (or use Start menu → *Print Emma is the GOAT*). A small hidden PowerShell process listens for the keys while you're signed in (about 50–80 MB of RAM, no CPU while idle). Don't add a "Shortcut key" to the Start menu entry: on the desktop it would print twice.

Already installed an older version? Run `EmmaGOAT.bat` again and pick **U** to update.

No admin rights needed. It runs as your Windows user, so the PC has to be on and you have to be signed in at 11:00.

## Remove
Double-click **Remove Emma GOAT printer** on the desktop. Running `EmmaGOAT.bat` again also offers **R = remove**.

## Details
- Sends ESC/POS commands straight to the Epson (TM-series) printer: centred, bold, double size, then feed + cut. If that fails it falls back to a normal short print job. It never prints to a non-Epson printer.
- Files: `%LOCALAPPDATA%\EmmaGOAT\` (a copy of the script + `log.txt`). Task Scheduler entry: `EmmaIsTheGOAT`.
- To change the message or time, edit `$Message` / `$PrintAt` at the top of the PowerShell part, then run it again.
- If the POS software holds the printer open, the 11:00 print can wait in the queue or fail. `log.txt` will show which.

# Games turned off report

`GameReport.bat` is separate from Emma and changes nothing about it. Every day at **8:00 AM** the Epson
receipt printer lists the games switched off **yesterday**: time, game, reason and who turned it off.
The Gattitown logo prints at the top. Each game gets a square box (drawn with box lines, two rows tall) to tick off as it's fixed, inside a `*=*=` border with a daily one-liner at the bottom.

## Set up
1. Download [`GameReport.bat`](GameReport.bat) and double-click it (**More info → Run anyway** if Windows asks).
2. Type the report web address, then paste the **read key**. Both are stored only on this PC (the key encrypted for this Windows user).
3. Say `y` to print it now.

Print it again any time with **Print games turned off** on the desktop. **Tuesdays** the slip also lists every game still off, longest first, with its work order, status, parts and latest note.

Run the file again for the menu: **P** print now, **T** print now with that recap, **U** update from GitHub (downloads the newest version and keeps the address and key), **K** change the address or key, **R** remove.

## If the report is late
It checks every 5 minutes. After 30 minutes it prints **NO GAME REPORT** (that does *not* mean no games are off),
keeps checking until noon, and prints the list if it arrives. The PC must be on and signed in (locked is fine).
Log: `%LOCALAPPDATA%\GattiGames\log.txt`. Task Scheduler entry: `GattiGamesReport`.
