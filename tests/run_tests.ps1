param(
    [switch]$KeepLogs
)

$ErrorActionPreference = "Stop"

# Resolve project root dynamically relative to tests/run_tests.ps1 (no hardcoded paths)
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ExePath     = Join-Path $ProjectRoot "build\atm.exe"
$DataFile    = Join-Path $ProjectRoot "data\accounts.dat"
$BuildDir    = Join-Path $ProjectRoot "build"

if (-not (Test-Path $ExePath)) {
    throw "Executable not found at '$ExePath'. Run build.bat first."
}

Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Threading;
using System.Runtime.InteropServices;

public class ConsoleDriver {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool AttachConsole(uint dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool FreeConsole();

    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr CreateFile(
        string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition,
        uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr hObject);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool WriteConsoleInput(
        IntPtr hConsoleInput, INPUT_RECORD[] lpBuffer, uint nLength, out uint lpNumberOfEventsWritten);

    [DllImport("kernel32.dll", CharSet = CharSet.Ansi, SetLastError = true)]
    public static extern bool ReadConsoleOutputCharacterA(
        IntPtr hConsoleOutput, byte[] lpCharacter, uint nLength, COORD dwReadCoord, out uint lpNumberOfCharsRead);

    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetConsoleScreenBufferInfo(
        IntPtr hConsoleOutput, out CONSOLE_SCREEN_BUFFER_INFO lpConsoleScreenBufferInfo);

    [StructLayout(LayoutKind.Sequential)]
    public struct COORD { public short X; public short Y; }

    [StructLayout(LayoutKind.Sequential)]
    public struct SMALL_RECT { public short Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct CONSOLE_SCREEN_BUFFER_INFO {
        public COORD dwSize;
        public COORD dwCursorPosition;
        public ushort wAttributes;
        public SMALL_RECT srWindow;
        public COORD dwMaximumWindowSize;
    }

    [StructLayout(LayoutKind.Explicit)]
    public struct INPUT_RECORD {
        [FieldOffset(0)] public ushort EventType;
        [FieldOffset(4)] public KEY_EVENT_RECORD KeyEvent;
    }

    [StructLayout(LayoutKind.Explicit, CharSet = CharSet.Unicode)]
    public struct KEY_EVENT_RECORD {
        [FieldOffset(0)] public int bKeyDown;
        [FieldOffset(4)] public ushort wRepeatCount;
        [FieldOffset(6)] public ushort wVirtualKeyCode;
        [FieldOffset(8)] public ushort wVirtualScanCode;
        [FieldOffset(10)] public char UnicodeChar;
        [FieldOffset(12)] public uint dwControlKeyState;
    }

    public static void SendKeysToConsole(IntPtr hIn, string text) {
        foreach (char ch in text) {
            ushort vk = (ushort)char.ToUpperInvariant(ch);
            if (ch == '\r') vk = 0x0D;
            else if (ch == '\b') vk = 0x08;
            else if (ch == '\t') vk = 0x09;
            else if (ch == 0x1B) vk = 0x1B;

            INPUT_RECORD[] recs = new INPUT_RECORD[2];
            recs[0].EventType = 1;
            recs[0].KeyEvent.bKeyDown = 1;
            recs[0].KeyEvent.wRepeatCount = 1;
            recs[0].KeyEvent.wVirtualKeyCode = vk;
            recs[0].KeyEvent.wVirtualScanCode = 1;
            recs[0].KeyEvent.UnicodeChar = ch;

            recs[1] = recs[0];
            recs[1].KeyEvent.bKeyDown = 0;

            uint written;
            WriteConsoleInput(hIn, recs, 2, out written);
            Thread.Sleep(25);
        }
    }

    public static string ReadScreen(IntPtr hOut, int maxRows) {
        CONSOLE_SCREEN_BUFFER_INFO info;
        if (!GetConsoleScreenBufferInfo(hOut, out info)) return "";
        int width = info.dwSize.X;
        int endY = Math.Min((int)info.dwSize.Y, Math.Max((int)info.srWindow.Bottom + 1, (int)info.dwCursorPosition.Y + 3));
        endY = Math.Min(endY, maxRows);
        StringBuilder sb = new StringBuilder();
        byte[] buf = new byte[width];
        for (short y = 0; y < endY; y++) {
            uint read;
            COORD c = new COORD { X = 0, Y = y };
            if (ReadConsoleOutputCharacterA(hOut, buf, (uint)width, c, out read)) {
                string line = Encoding.ASCII.GetString(buf, 0, (int)read).TrimEnd();
                if (line.Length > 0) sb.AppendLine(line);
            }
        }
        if (sb.Length == 0) {
            return string.Format("[BLANK size=({0},{1}) cur=({2},{3}) win=({4},{5},{6},{7}) endY={8}]",
                info.dwSize.X, info.dwSize.Y, info.dwCursorPosition.X, info.dwCursorPosition.Y,
                info.srWindow.Left, info.srWindow.Top, info.srWindow.Right, info.srWindow.Bottom, endY);
        }
        return sb.ToString();
    }
}
"@

$script:Passed = 0
$script:Failed = 0
$script:ReportLines = New-Object System.Collections.Generic.List[string]

function Log-TestLine {
    param([string]$Line)
    $script:ReportLines.Add($Line)
    Write-Output $Line
}

function Assert-StepContains {
    param(
        [hashtable]$Screens,
        [string]$StepLabel,
        [string]$ExpectedPattern,
        [string]$TestName
    )
    $text = $Screens[$StepLabel]
    if ($null -ne $text -and $text -match $ExpectedPattern) {
        $script:Passed++
        Log-TestLine ("  [PASS] {0}" -f $TestName)
    } else {
        $script:Failed++
        Log-TestLine ("  [FAIL] {0} (Expected '{1}' in '{2}')" -f $TestName, $ExpectedPattern, $StepLabel)
        if ($text) {
            Log-TestLine "         Captured snippet:"
            ($text -split "`r?`n" | Select-Object -Last 6) | ForEach-Object { Log-TestLine "           $_" }
        }
    }
}

function Run-AtmSession {
    param([array]$Steps)

    # Launch inside classic conhost.exe so Windows Terminal / ConPTY does not hijack CONOUT$
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:SystemRoot\System32\conhost.exe"
    $psi.Arguments = "`"$ExePath`""
    $psi.WorkingDirectory = $ProjectRoot
    $psi.UseShellExecute = $true
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Minimized

    $hostProc = [System.Diagnostics.Process]::Start($psi)

    # Find child atm.exe process spawned by conhost.exe
    $atmProc = $null
    for ($i = 0; $i -lt 40; $i++) {
        $child = Get-CimInstance Win32_Process -Filter "ParentProcessId = $($hostProc.Id) AND Name = 'atm.exe'" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($child) {
            $atmProc = Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
            if ($atmProc) { break }
        }
        Start-Sleep -Milliseconds 50
    }
    if (-not $atmProc) {
        if (-not $hostProc.HasExited) { $hostProc.Kill() }
        throw "atm.exe child process did not start under conhost.exe"
    }

    Start-Sleep -Milliseconds 300

    [ConsoleDriver]::FreeConsole() | Out-Null
    $attached = $false
    for ($i = 0; $i -lt 30; $i++) {
        if ([ConsoleDriver]::AttachConsole([uint32]$atmProc.Id)) { $attached = $true; break }
        Start-Sleep -Milliseconds 50
    }
    if (-not $attached) {
        if (-not $atmProc.HasExited) { $atmProc.Kill() }
        if (-not $hostProc.HasExited) { $hostProc.Kill() }
        throw "Could not attach to ATM console"
    }

    $hIn  = [ConsoleDriver]::CreateFile("CONIN$",  [uint32]"0xC0000000", 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    $hOut = [ConsoleDriver]::CreateFile("CONOUT$", [uint32]"0xC0000000", 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)

    $screens = @{}
    $logLines = @()
    try {
        # Wait for initial banner to render
        $initText = ""
        for ($w = 0; $w -lt 20; $w++) {
            $initText = [ConsoleDriver]::ReadScreen($hOut, 80)
            if ($initText -match "DAWOOD BANK ATM") { break }
            Start-Sleep -Milliseconds 50
        }
        $screens["INITIAL"] = $initText
        $logLines += "=== INITIAL ===`r`n$initText"

        foreach ($step in $Steps) {
            if ($atmProc.HasExited) {
                $screens[$step.Label] = "PROCESS_ALREADY_EXITED"
                $logLines += "=== [$($step.Label)] => PROCESS ALREADY EXITED ==="
                continue
            }
            [ConsoleDriver]::SendKeysToConsole($hIn, $step.Keys)

            $snap = ""
            if ($step.WaitFor) {
                $deadline = (Get-Date).AddMilliseconds(4000)
                while ((Get-Date) -lt $deadline) {
                    if ($atmProc.HasExited) { $snap = "PROCESS_EXITED"; break }
                    $snap = [ConsoleDriver]::ReadScreen($hOut, 120)
                    if ($snap -match $step.WaitFor) { break }
                    Start-Sleep -Milliseconds 50
                }
            } else {
                Start-Sleep -Milliseconds $step.WaitMs
                if (-not $atmProc.HasExited) {
                    $snap = [ConsoleDriver]::ReadScreen($hOut, 120)
                } else {
                    $snap = "PROCESS_EXITED"
                }
            }
            $screens[$step.Label] = $snap
            $logLines += "=== [$($step.Label)] ===`r`n$snap"
        }
    } finally {
        [ConsoleDriver]::CloseHandle($hIn)  | Out-Null
        [ConsoleDriver]::CloseHandle($hOut) | Out-Null
        [ConsoleDriver]::FreeConsole()      | Out-Null
    }

    $exited = $atmProc.WaitForExit(1500)
    if (-not $atmProc.HasExited) { $atmProc.Kill() }
    if (-not $hostProc.HasExited) { $hostProc.WaitForExit(500) | Out-Null }
    if (-not $hostProc.HasExited) { $hostProc.Kill() }
    return @{
        Exited  = $exited
        Screens = $screens
        LogText = "EXITED=$exited`r`n" + ($logLines -join "`r`n")
    }
}

try {
    Remove-Item $DataFile -ErrorAction SilentlyContinue

    # =========================================================================
    # SUITE A: Proposal Section 13 (TC1, TC2, TC4..TC11) + Masked PIN + Mini-Statement
    # =========================================================================
    Log-TestLine "`n>>> Suite A: Core Proposal Test Cases + Validation + Mini-Statement <<<"
    $stepsA = @(
        @{ Label = "TC2a_WrongPin";      Keys = "1111`r";  WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack1";               Keys = "`r";      WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "MaskedPinBackspace"; Keys = "1239`b4"; WaitMs = 200; WaitFor = "Enter 4-Digit PIN: \*\*\*\*" },
        @{ Label = "TC1_TC2b_Login";     Keys = "`r";      WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "TC4_Balance";        Keys = "1`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack2";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenDeposit";        Keys = "2`r";     WaitMs = 250; WaitFor = "Enter deposit amount" },
        @{ Label = "TC5_Deposit1000";    Keys = "1000`r";  WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack3";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw1";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "TC6_Withdraw2000";   Keys = "2000`r";  WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack4";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw2";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "TC7_Insufficient";   Keys = "9000`r";  WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack5";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "TC9_InvalidMenu";    Keys = "9`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack6";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenDeposit2";       Keys = "2`r";     WaitMs = 250; WaitFor = "Enter deposit amount" },
        @{ Label = "TC10_NonNumeric";    Keys = "abc`r";   WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack7";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw3";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "TC11_ZeroAmount";    Keys = "0`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack8";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw4";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "TC8_ExactBalance";   Keys = "4000`r";  WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack9";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "MiniStatement";      Keys = "7`r";     WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "BackFromStmt";       Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";         Keys = "4`r";     WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";               Keys = "`r";      WaitMs = 350 }
    )
    $resA = Run-AtmSession -Steps $stepsA
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_a.log"), $resA.LogText) }

    Assert-StepContains $resA.Screens "TC2a_WrongPin"      "Remaining attempts before card lock: 2" "TC2a: Wrong PIN decrements attempts to 2"
    Assert-StepContains $resA.Screens "MaskedPinBackspace" "Enter 4-Digit PIN: \*\*\*\*"            "Masked PIN pad supports Backspace & **** echo"
    Assert-StepContains $resA.Screens "TC1_TC2b_Login"     "SELECT A TRANSACTION"                   "TC1/TC2b: Valid PIN 1234 opens main menu"
    Assert-StepContains $resA.Screens "TC4_Balance"        "Current Available Balance\s+:\s+PKR 5000" "TC4: Initial balance is PKR 5000"
    Assert-StepContains $resA.Screens "TC5_Deposit1000"    "Updated Balance:\s+PKR 6000"            "TC5: Deposit 1000 updates balance to 6000"
    Assert-StepContains $resA.Screens "TC6_Withdraw2000"   "Updated Balance:\s+PKR 4000"            "TC6: Withdraw 2000 updates balance to 4000"
    Assert-StepContains $resA.Screens "TC6_Withdraw2000"   "Rs\. 1000 x 2"                          "TC6: Smart note dispenser outputs 2 x Rs. 1000"
    Assert-StepContains $resA.Screens "TC7_Insufficient"   "Insufficient balance!"                  "TC7: Rejects 9000 withdrawal when balance is 4000"
    Assert-StepContains $resA.Screens "TC7_Insufficient"   "Current Balance \(Unchanged\)\s+:\s+PKR 4000" "TC7: Balance stays 4000 after insufficient funds"
    Assert-StepContains $resA.Screens "TC9_InvalidMenu"    "Invalid choice!"                        "TC9: Rejects menu choice 9 with Invalid choice"
    Assert-StepContains $resA.Screens "TC10_NonNumeric"    "Invalid input!"                         "TC10: Rejects non-numeric amount 'abc'"
    Assert-StepContains $resA.Screens "TC10_NonNumeric"    "Current Balance \(Unchanged\)\s+:\s+PKR 4000" "TC10: Balance stays 4000 after 'abc'"
    Assert-StepContains $resA.Screens "TC11_ZeroAmount"    "Invalid amount!"                        "TC11: Rejects zero amount 0"
    Assert-StepContains $resA.Screens "TC8_ExactBalance"   "Updated Balance:\s+PKR 0"               "TC8: Exact-balance withdrawal reduces balance to 0"
    Assert-StepContains $resA.Screens "MiniStatement"      "RECENT TRANSACTIONS \(MINI-STATEMENT\)" "Mini-Statement renders transaction history"
    Assert-StepContains $resA.Screens "MiniStatement"      "CASH DEPOSIT"                           "Mini-Statement logs Cash Deposit"
    if ($resA.Exited) { $script:Passed++; Log-TestLine "  [PASS] Suite A exited cleanly on Choice 4" }
    else { $script:Failed++; Log-TestLine "  [FAIL] Suite A did not exit cleanly" }

    # =========================================================================
    # SUITE B: Proposal Section 13 (TC3 - Three Wrong PINs Lock Card)
    # =========================================================================
    Log-TestLine "`n>>> Suite B: Three-Strike Card Lock (TC3) <<<"
    $stepsB = @(
        @{ Label = "Strike1"; Keys = "1111`r"; WaitMs = 250 },
        @{ Label = "Ack1";    Keys = "`r";     WaitMs = 200 },
        @{ Label = "Strike2"; Keys = "2222`r"; WaitMs = 250 },
        @{ Label = "Ack2";    Keys = "`r";     WaitMs = 200 },
        @{ Label = "Strike3"; Keys = "3333`r"; WaitMs = 250 },
        @{ Label = "Exit";    Keys = "`r";     WaitMs = 350 }
    )
    $resB = Run-AtmSession -Steps $stepsB
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_b.log"), $resB.LogText) }

    Assert-StepContains $resB.Screens "Strike1" "Remaining attempts before card lock: 2" "TC3 Strike 1: 2 attempts left"
    Assert-StepContains $resB.Screens "Strike2" "Remaining attempts before card lock: 1" "TC3 Strike 2: 1 attempt left"
    Assert-StepContains $resB.Screens "Strike3" "Card locked!"                            "TC3 Strike 3: Card locked message shown"
    if ($resB.Exited) { $script:Passed++; Log-TestLine "  [PASS] TC3: Program terminates cleanly after card lock" }
    else { $script:Failed++; Log-TestLine "  [FAIL] TC3: Program did not exit after card lock" }

    # =========================================================================
    # SUITE C: Advanced Features (Fast Cash, Fund Transfer, Disk Sync, Card Switch)
    # =========================================================================
    Log-TestLine "`n>>> Suite C: Fast Cash, Fund Transfer, Disk Save & Card Switch <<<"
    $stepsC = @(
        @{ Label = "LoginArham";     Keys = "1234`r";  WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenFastCash";   Keys = "5`r";     WaitMs = 250; WaitFor = "Select Fast Cash option" },
        @{ Label = "FastCash500";    Keys = "1`r";     WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack1";           Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenTransfer";   Keys = "6`r";     WaitMs = 250; WaitFor = "Enter Recipient Card Number" },
        @{ Label = "Target1002";     Keys = "1002`r";  WaitMs = 200; WaitFor = "Enter Transfer Amount" },
        @{ Label = "Transfer1500";   Keys = "1500`r";  WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack2";           Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenSettings1";  Keys = "8`r";     WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "SaveDisk";       Keys = "3`r";     WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack3";           Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenSettings2";  Keys = "8`r";     WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "PickSwitch";     Keys = "2`r";     WaitMs = 250; WaitFor = "Enter Card Number to insert" },
        @{ Label = "SwitchTo1002";   Keys = "1002`r";  WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckSwitch";      Keys = "`r";      WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "LoginSaad";      Keys = "4321`r";  WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "SaadBalance";    Keys = "1`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckBal";         Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";     Keys = "4`r";     WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";           Keys = "`r";      WaitMs = 350 }
    )
    $resC = Run-AtmSession -Steps $stepsC
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_c.log"), $resC.LogText) }

    Assert-StepContains $resC.Screens "FastCash500"  "Updated Balance:\s+PKR 4500"            "Fast Cash Option 1 deducts 500 -> 4500"
    Assert-StepContains $resC.Screens "FastCash500"  "Rs\.\s+500 x 1"                         "Fast Cash dispenses 1 x Rs. 500 note"
    Assert-StepContains $resC.Screens "Transfer1500" "Updated Balance:\s+PKR 3000"            "Fund Transfer 1500 updates sender balance to 3000"
    Assert-StepContains $resC.Screens "Transfer1500" "Recipient\s+:\s+Card #1002"             "Fund Transfer receipt shows Card #1002"
    Assert-StepContains $resC.Screens "SaveDisk"     "Accounts saved to data\\accounts\.dat"  "Disk Save creates accounts.dat"
    Assert-StepContains $resC.Screens "SaadBalance"  "Current Available Balance\s+:\s+PKR 13500" "Recipient #1002 balance reflects transfer (12000+1500=13500)"

    # =========================================================================
    # SUITE D: Persistence Across Restarts (Saved Balance + Persistent Card Lock)
    # =========================================================================
    Log-TestLine "`n>>> Suite D: Persistence Across Restarts & Permanent Card Lock <<<"
    $stepsD1 = @(
        @{ Label = "ReloadLogin";   Keys = "1234`r"; WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ReloadBalance"; Keys = "1`r";    WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckBal";        Keys = "`r";     WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";    Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";          Keys = "`r";     WaitMs = 350 }
    )
    $resD1 = Run-AtmSession -Steps $stepsD1
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_d1.log"), $resD1.LogText) }

    Assert-StepContains $resD1.Screens "ReloadLogin"   "\[DiskSync: ON\]"                          "Restart loads saved snapshot with DiskSync: ON"
    Assert-StepContains $resD1.Screens "ReloadBalance" "Current Available Balance\s+:\s+PKR 3000"  "Restart preserves #1001 balance PKR 3000"

    # Now lock #1001 while DiskSync is active
    $stepsD2 = @(
        @{ Label = "LockStrike1"; Keys = "9999`r"; WaitMs = 250 },
        @{ Label = "Ack1";        Keys = "`r";     WaitMs = 200 },
        @{ Label = "LockStrike2"; Keys = "8888`r"; WaitMs = 250 },
        @{ Label = "Ack2";        Keys = "`r";     WaitMs = 200 },
        @{ Label = "LockStrike3"; Keys = "7777`r"; WaitMs = 300 },
        @{ Label = "Exit";        Keys = "`r";     WaitMs = 350 }
    )
    $resD2 = Run-AtmSession -Steps $stepsD2
    Assert-StepContains $resD2.Screens "LockStrike3" "Card locked!" "Persisted account locks after 3 wrong PINs"

    # Restart again: #1001 must remain locked immediately without accepting 1234
    $stepsD3 = @(
        @{ Label = "AckImmediateLock"; Keys = "`r"; WaitMs = 350 }
    )
    $resD3 = Run-AtmSession -Steps $stepsD3
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_d3.log"), $resD3.LogText) }

    Assert-StepContains $resD3.Screens "INITIAL" "Card locked!" "Card #1001 stays locked across program restarts"
    if ($resD3.Exited) { $script:Passed++; Log-TestLine "  [PASS] Locked card session terminates cleanly on restart" }
    else { $script:Failed++; Log-TestLine "  [FAIL] Locked card session did not exit on restart" }
} finally {
    # Always restore clean factory state after test run
    Remove-Item $DataFile -ErrorAction SilentlyContinue
}

$summaryLine = "  TEST SUMMARY: {0} PASSED, {1} FAILED" -f $script:Passed, $script:Failed
Log-TestLine "`n============================================================"
Log-TestLine $summaryLine
Log-TestLine "============================================================`n"

if ($KeepLogs) {
    [System.IO.File]::WriteAllLines((Join-Path $BuildDir "test_report.txt"), $script:ReportLines)
}

if ($script:Failed -gt 0) {
    exit 1
}
exit 0
