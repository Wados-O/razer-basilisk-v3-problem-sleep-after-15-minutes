# Razer Basilisk V3 X HyperSpeed problem: the mouse goes to sleep after 15 minutes

[Инструкция на русском](README.ru.md)

RazerNeverSleep is a small free program for Windows 11. It sets the sleep timer of the **Razer Basilisk V3 X HyperSpeed** to about 18 hours, so the mouse stays awake when you step away from your desk.

## The problem

Razer Synapse lets you set the sleep timer to 15 minutes at most, and there is no "Never" option. Every time I got up, the mouse was asleep when I came back, and it took about 2 minutes to reconnect. People have been asking Razer about this [since 2020](https://insider.razer.com/razer-support-45/razer-basilisk-hyperspeed-power-saving-mode-20106), and [the question keeps coming back](https://insider.razer.com/mice-and-surfaces-9/prevent-mouse-from-sleep-45644).

The limit turned out to be in Synapse, not in the mouse. The mouse accepts a much longer timer.

## How to use it

1. Click `RazerNeverSleep.cmd` in the file list above, then click the **Download raw file** button.
2. Double-click the downloaded file. If Windows shows a warning, click **More info**, then **Run anyway**. It is a plain text file, so you can open it in Notepad and read it first.
3. Type `1` and press Enter.

You should see something like this:

```
Sleep timer in the mouse now: 15 min
Battery: 99%

Done. The mouse accepted the new timer: 18.2 h
```

To check it, leave the mouse alone for 20 minutes, then move it. The cursor should respond right away. Synapse may still show 15 minutes, and that is fine.

You only need to do this once. The program is in English and Russian; type `3` to switch.

**To undo everything,** run the file again and type `2`.

## What it works with

| Setup | Status |
|---|---|
| Basilisk V3 X HyperSpeed, USB dongle, Windows 11 | Works on my PC |
| Windows 10 | Not tested |
| Bluetooth | Does not work, because the program talks to the dongle |
| Other Razer mice | Not supported yet, the program won't touch them |

Have another Razer mouse with the same problem? Open an issue and tell me the model.

## What it changes on your PC

- It creates the folder `%LOCALAPPDATA%\RazerNeverSleep` with two small text files.
- It adds a `RazerNeverSleep` entry to `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, so it starts when you sign in. A window may flash for a moment.
- It runs a hidden PowerShell process that reads the timer once a minute. It writes to the mouse only if the timer has changed, for example because Synapse reset it.

It does not change the firmware, ask for admin rights or go online. Option `2` removes all of this and sets the timer back to 15 minutes.

## Good to know

- **Battery:** the mouse stays awake, so the battery will run down faster. I haven't measured by how much.
- **The mouse drops after only a few minutes:** try a fresh battery first. Mine was low when that happened, and I changed it the same day I set the new timer.

## How it works

The mouse keeps its sleep timer as a number of seconds. Synapse never goes above 900. The program sends the mouse the largest number that fits in the command, 65,535 seconds (18.2 hours), then reads the timer back and reports success only if the numbers match. If the mouse refuses, the program tries smaller values.

The command is a 90-byte HID feature report:

| Field | Value |
|---|---|
| Vendor ID / product ID | `0x1532` / `0x00B9` |
| Transaction ID | `0x1F` |
| Command class | `0x07` |
| Command ID | `0x03` sets the timer, `0x83` reads it |
| Data | 2 bytes, seconds, high byte first |
| Checksum | XOR of bytes 2 to 87 |

## Credits

- [OpenRazer](https://github.com/openrazer/openrazer) documented the command. A [report about Razer Nommo V2 X speakers](https://github.com/openrazer/openrazer/issues/2758) showed that Razer firmware can accept more than Synapse offers.
- [freenapse](https://github.com/MatthewSaintBull/freenapse) showed how to talk to a Razer dongle from Windows.
- The program and this page were made with help from Claude, an AI assistant.

MIT License. Not affiliated with Razer. Use at your own risk.
