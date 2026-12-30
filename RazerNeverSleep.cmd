<# : RazerNeverSleep
@echo off
chcp 65001 >nul
title RazerNeverSleep
set "RNS_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:RNS_SELF))"
echo.
pause
exit /b
#>

# RazerNeverSleep
# Sets the sleep timer of the Razer Basilisk V3 X HyperSpeed above Synapse's 15-minute limit.
# It sends the mouse its "set idle time" command (class 0x07, id 0x03, time in seconds)
# with a bigger number. No firmware changes, no admin rights, no network access.
# To undo everything, run it again and choose 2.
# MIT License. Not affiliated with Razer.

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$code = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class RazerIdle
{
    const int MousePid = 0x00B9;   // Basilisk V3 X HyperSpeed, 2.4 GHz dongle
    const int Len = 91;            // report id + 90 bytes
    static readonly IntPtr Bad = new IntPtr(-1);

    public const int NoDongle = -1;
    public const int NoAnswer = -2;
    public const int Refused = -3;

    public static string Seen = "";

    [StructLayout(LayoutKind.Sequential)]
    struct IfData { public int Size; public Guid Class; public int Flags; public IntPtr Reserved; }

    [StructLayout(LayoutKind.Sequential)]
    struct Attr { public int Size; public ushort Vid; public ushort Pid; public ushort Ver; }

    [DllImport("hid.dll")]
    static extern void HidD_GetHidGuid(out Guid g);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_GetAttributes(IntPtr h, ref Attr a);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_GetPreparsedData(IntPtr h, out IntPtr pp);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_FreePreparsedData(IntPtr pp);
    [DllImport("hid.dll")]
    static extern int HidP_GetCaps(IntPtr pp, [Out] ushort[] caps);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_SetFeature(IntPtr h, [In] byte[] b, int len);
    [DllImport("hid.dll")] [return: MarshalAs(UnmanagedType.U1)]
    static extern bool HidD_GetFeature(IntPtr h, [In, Out] byte[] b, int len);

    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr SetupDiGetClassDevsW(ref Guid g, IntPtr e, IntPtr hwnd, int flags);
    [DllImport("setupapi.dll")]
    static extern bool SetupDiEnumDeviceInterfaces(IntPtr set, IntPtr di, ref Guid g, int index, ref IfData d);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)]
    static extern bool SetupDiGetDeviceInterfaceDetailW(IntPtr set, ref IfData d, IntPtr detail, int size, out int need, IntPtr di);
    [DllImport("setupapi.dll")]
    static extern bool SetupDiDestroyDeviceInfoList(IntPtr set);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr template);
    [DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr h);

    static string PathOf(IntPtr set, ref IfData d)
    {
        int need;
        SetupDiGetDeviceInterfaceDetailW(set, ref d, IntPtr.Zero, 0, out need, IntPtr.Zero);
        if (need <= 0) return null;
        IntPtr buf = Marshal.AllocHGlobal(need);
        try
        {
            Marshal.WriteInt32(buf, IntPtr.Size == 8 ? 8 : 6);
            if (!SetupDiGetDeviceInterfaceDetailW(set, ref d, buf, need, out need, IntPtr.Zero)) return null;
            return Marshal.PtrToStringUni(new IntPtr(buf.ToInt64() + 4));
        }
        finally { Marshal.FreeHGlobal(buf); }
    }

    static int Ask(IntPtr h, byte cmd, byte a0, byte a1, byte[] reply)
    {
        byte[] q = new byte[Len];
        q[2] = 0x1F;      // transaction id of this mouse
        q[6] = 2;         // data size
        q[7] = 0x07;      // class: power
        q[8] = cmd;
        q[9] = a0;
        q[10] = a1;
        byte crc = 0;
        for (int i = 3; i <= 88; i++) crc ^= q[i];
        q[89] = crc;

        for (int attempt = 0; attempt < 5; attempt++)
        {
            if (attempt > 0) Thread.Sleep(100 * attempt);
            if (!HidD_SetFeature(h, q, Len)) continue;
            for (int n = 0; n < 6; n++)
            {
                Thread.Sleep(n == 0 ? 120 : 40);
                byte[] r = new byte[Len];
                if (!HidD_GetFeature(h, r, Len)) continue;
                if (r[2] != q[2] || r[7] != q[7] || r[8] != q[8]) continue;  // reply to somebody else (Synapse)
                if (r[1] == 2) { Array.Copy(r, reply, Len); return 0; }
                if (r[1] == 4) break;                                         // the mouse is asleep
                if (r[1] == 3 || r[1] == 5) return Refused;
            }
        }
        return NoAnswer;
    }

    static int Run(byte cmd, byte a0, byte a1, byte[] reply)
    {
        int best = NoDongle;
        StringBuilder seen = new StringBuilder();
        Guid g;
        HidD_GetHidGuid(out g);
        IntPtr set = SetupDiGetClassDevsW(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
        if (set == Bad) return NoDongle;
        try
        {
            for (int i = 0; ; i++)
            {
                IfData d = new IfData();
                d.Size = Marshal.SizeOf(typeof(IfData));
                if (!SetupDiEnumDeviceInterfaces(set, IntPtr.Zero, ref g, i, ref d)) break;
                string path = PathOf(set, ref d);
                if (path == null || path.IndexOf("vid_1532", StringComparison.OrdinalIgnoreCase) < 0) continue;
                IntPtr h = CreateFileW(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                if (h == Bad) h = CreateFileW(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
                if (h == Bad) continue;
                try
                {
                    Attr a = new Attr();
                    a.Size = Marshal.SizeOf(typeof(Attr));
                    if (!HidD_GetAttributes(h, ref a)) continue;
                    ushort[] caps = new ushort[64];
                    IntPtr pp;
                    if (HidD_GetPreparsedData(h, out pp)) { HidP_GetCaps(pp, caps); HidD_FreePreparsedData(pp); }
                    if (caps[4] < Len) continue;
                    seen.Append(a.Pid.ToString("X4")).Append(' ');
                    if (a.Pid != MousePid) continue;
                    int res = Ask(h, cmd, a0, a1, reply);
                    if (res == 0) return 0;
                    if (best == NoDongle || res == Refused) best = res;
                }
                finally { CloseHandle(h); }
            }
        }
        finally
        {
            SetupDiDestroyDeviceInfoList(set);
            Seen = seen.ToString().Trim();
        }
        return best;
    }

    // Seconds, or a negative code.
    public static int GetIdle()
    {
        byte[] r = new byte[Len];
        int e = Run(0x83, 0, 0, r);
        return e == 0 ? ((r[9] << 8) | r[10]) : e;
    }

    public static int SetIdle(int seconds)
    {
        return Run(0x03, (byte)((seconds >> 8) & 0xFF), (byte)(seconds & 0xFF), new byte[Len]);
    }

    // Percent, or a negative code.
    public static int GetBattery()
    {
        byte[] r = new byte[Len];
        int e = Run(0x80, 0, 0, r);
        return e == 0 ? (int)Math.Round(r[10] * 100.0 / 255.0) : e;
    }
}
'@

# Background part: reads the timer once a minute, writes it only if something changed it.
$keeperText = @'
param([int]$Target = 65535)
Add-Type -Path (Join-Path $PSScriptRoot 'RazerIdle.cs')
$first = $false
$lock = New-Object System.Threading.Mutex($true, 'Local\RazerNeverSleepKeeper', [ref]$first)
if (-not $first) { exit }
while ($true) {
    try {
        $v = [RazerIdle]::GetIdle()
        if ($v -ge 0 -and $v -ne $Target) { [void][RazerIdle]::SetIdle($Target) }
    } catch {}
    Start-Sleep -Seconds 60
}
'@

$dir     = Join-Path $env:LOCALAPPDATA 'RazerNeverSleep'
$keeper  = Join-Path $dir 'keeper.ps1'
$runKey  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'RazerNeverSleep'
$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'

# Interface language: Russian if the Windows display language is Russian, otherwise English. 3 in the menu switches it.
$ru = (Get-UICulture).TwoLetterISOLanguageName -eq 'ru'
function Tr([string]$en, [string]$rus) { if ($ru) { $rus } else { $en } }

function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }

function Span([int]$s) {
    if ($s -eq 0)    { return (Tr 'never' 'никогда') }
    if ($s -ge 3600) { return ((Tr '{0:0.#} h' '{0:0.#} ч') -f ($s / 3600)) }
    return ((Tr '{0:0.#} min' '{0:0.#} мин') -f ($s / 60))
}

function Read-Idle {
    while ($true) {
        $v = [RazerIdle]::GetIdle()
        if ($v -ge 0) { return $v }
        if ($v -eq -1) {
            Say (Tr 'Basilisk V3 X HyperSpeed dongle not found.' 'Донгл Basilisk V3 X HyperSpeed не найден.') 'Red'
            Say (Tr 'Check that it is plugged into a USB port.' 'Проверьте, что он вставлен в USB.')
            if ([RazerIdle]::Seen) { Say ((Tr 'Other Razer devices found (product IDs): ' 'Другие устройства Razer: ') + [RazerIdle]::Seen) }
        } elseif ($v -eq -2) {
            Say (Tr 'The dongle is there, but the mouse is not answering. Move it, then press Enter.' 'Донгл есть, но мышь не отвечает. Подвигайте её и нажмите Enter.') 'Yellow'
            Say (Tr 'The switch under the mouse must be set to 2.4 GHz, not Bluetooth.' 'Переключатель снизу мыши должен стоять на 2.4, не на Bluetooth.')
        } else {
            Say (Tr 'The mouse refused to report its sleep timer.' 'Мышь не отдаёт таймер сна.') 'Red'
        }
        $a = Read-Host (Tr 'Enter = try again, 0 = exit' 'Enter = ещё раз, 0 = выход')
        if ($a -eq '0') { exit }
    }
}

function Set-Idle([int]$seconds) {
    for ($i = 0; $i -lt 3; $i++) {
        $r = [RazerIdle]::SetIdle($seconds)
        Start-Sleep -Milliseconds 300
        if ((Read-Idle) -eq $seconds) { return $true }
        if ($r -ne -2) { return $false }    # the mouse answered but did not take the value
    }
    return $false
}

function Stop-Keeper {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -like '*RazerNeverSleep*keeper.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Remove-Keeper {
    Stop-Keeper
    Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Install-Keeper([int]$seconds) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding($true)
    [IO.File]::WriteAllText((Join-Path $dir 'RazerIdle.cs'), $code, $utf8)
    [IO.File]::WriteAllText($keeper, $keeperText, $utf8)
    $arg = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Target {1}' -f $keeper, $seconds
    Set-ItemProperty -Path $runKey -Name $runName -Value ('"{0}" {1}' -f $conhost, $arg)
    Start-Process -FilePath $conhost -ArgumentList $arg -WindowStyle Hidden
}

while ($true) {
    Say ''
    Say (Tr 'Razer Basilisk V3 X HyperSpeed: sleep timer' 'Razer Basilisk V3 X HyperSpeed: таймер сна') 'Green'
    Say ''
    Say (Tr '1 = keep the mouse awake (also starts with Windows, in case Synapse resets the timer)' '1 = не давать мыши засыпать (добавится в автозапуск на случай, если Synapse сбросит таймер)')
    Say (Tr '2 = undo: back to 15 minutes, remove from startup' '2 = вернуть как было: 15 минут, из автозапуска убрать')
    Say (Tr '3 = по-русски' '3 = in English')
    Say ''
    $mode = (Read-Host (Tr 'Type a number and press Enter' 'Цифра и Enter')).Trim()
    Say ''
    if ($mode -ne '3') { break }
    $ru = -not $ru
}

try { Add-Type -TypeDefinition $code -Language CSharp }
catch {
    Say (Tr 'Windows blocked the script:' 'Windows не дала запустить скрипт:') 'Red'
    Say $_.Exception.Message
    exit
}

if ($mode -eq '2') {
    Remove-Keeper
    if (Set-Idle 900) { Say (Tr 'Done: back to 15 minutes and removed from startup.' 'Готово: снова 15 минут, из автозапуска убрано.') 'Green' }
    else { Say (Tr 'Removed from startup. To reset the timer, move the sleep slider in Synapse.' 'Из автозапуска убрано. Чтобы сбросить таймер, передвиньте ползунок сна в Synapse.') 'Yellow' }
    exit
}
if ($mode -ne '1') { Say (Tr 'Please type 1 or 2. Run the file again.' 'Нужна цифра 1 или 2. Запустите файл ещё раз.') 'Yellow'; exit }

Stop-Keeper
$was = Read-Idle
Say ((Tr 'Sleep timer in the mouse now: ' 'Таймер сна в мыши сейчас: ') + (Span $was))
$battery = [RazerIdle]::GetBattery()
if ($battery -ge 0) {
    $c = 'Gray'
    if ($battery -le 25) { $c = 'Yellow' }
    Say ((Tr 'Battery: ' 'Заряд батарейки: ') + "$battery%") $c
}

$got = -1
foreach ($t in 65535, 43200, 28800, 14400, 7200, 3600, 1800) {
    if (Set-Idle $t) { $got = $t; break }
    Say ('  ' + (Span $t) + (Tr ': rejected' ': не приняла'))
}

if ($got -lt 0) {
    Say (Tr 'Trying 0, which means "never" on some other Razer devices.' 'Пробую 0, у другой техники Razer это «никогда».')
    if (Set-Idle 0) {
        Say (Tr 'Accepted. Checking: do not touch the mouse for 20 seconds.' 'Приняла. Идёт проверка: 20 секунд не трогайте мышь.')
        Start-Sleep -Seconds 20
        if ([RazerIdle]::GetIdle() -eq 0) { $got = 0 }
        else { Say (Tr 'With 0 it falls asleep right away. Going back to 15 minutes.' 'С нулём она засыпает сразу. Возвращаю 15 минут.') 'Yellow' }
    } else { Say (Tr '  0: rejected' '  0: не приняла') }
}

if ($got -lt 0) {
    $held = Set-Idle 900
    Say ''
    Say (Tr 'This firmware does not allow more than 15 minutes.' 'Выше 15 минут прошивка не пускает.') 'Red'
    if ($held) {
        Install-Keeper 900
        Say (Tr 'Set 15 minutes directly in the mouse. A background check keeps it there.' 'В мышь записаны 15 минут. Фоновая проверка следит, чтобы Synapse их не сбросил.')
    }
    Say (Tr 'Please open an issue on GitHub with a screenshot of this window.' 'Сделайте скриншот этого окна и создайте issue на GitHub.')
    exit
}

Install-Keeper $got
Say ''
Say ((Tr 'Done. The mouse accepted the new timer: ' 'Готово. Мышь приняла новый таймер: ') + (Span $got)) 'Green'
Say (Tr 'To test: leave the mouse alone for 20 minutes, then move it. The cursor should respond right away.' 'Проверка: не трогайте мышь 20 минут, потом двиньте её. Курсор должен ожить сразу.')
