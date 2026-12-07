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
            if ($step.SleepBeforeMs) {
                Start-Sleep -Milliseconds $step.SleepBeforeMs
            }
            $keysToSend = $step.Keys
            if ($step.DynamicKeys) {
                $keysToSend = & $step.DynamicKeys $screens
            }
            if ($keysToSend) {
                [ConsoleDriver]::SendKeysToConsole($hIn, $keysToSend)
            }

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
        @{ Label = "SelectCard1001";     Keys = "1001`r";  WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "TC2a_WrongPin";      Keys = "1111`r";  WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack1";               Keys = "`r";      WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "MaskedPinBackspace"; Keys = "1239`b4"; WaitMs = 200; WaitFor = "Enter 4-Digit PIN: \*\*\*\*" },
        @{ Label = "TC1_TC2b_Login";     Keys = "`r";      WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "TC4_Balance";        Keys = "1`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "Ack2";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenDeposit";        Keys = "2`r";     WaitMs = 250; WaitFor = "Enter deposit amount" },
        @{ Label = "CfmDeposit1000";     Keys = "1000`r";  WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "TC5_Deposit1000";    Keys = "y`r";     WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack3";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw1";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "CfmWithdraw2000";    Keys = "2000`r";  WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "TC6_Withdraw2000";   Keys = "y`r";     WaitMs = 500; WaitFor = "Press any key" },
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
        @{ Label = "OpenWithdrawCancel"; Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "CfmWithdrawCancel";  Keys = "500`r";   WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "CancelWithdraw";     Keys = "n`r";     WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckCancel";          Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenWithdraw4";      Keys = "3`r";     WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "CfmWithdraw4000";    Keys = "4000`r";  WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "TC8_ExactBalance";   Keys = "y`r";     WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack9";               Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "MiniStatement";      Keys = "7`r";     WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "BackFromStmt";       Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";         Keys = "4`r";     WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";               Keys = "`r";      WaitMs = 350 }
    )
    $resA = Run-AtmSession -Steps $stepsA
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_a.log"), $resA.LogText) }

    Assert-StepContains $resA.Screens "INITIAL"            "AVAILABLE BANKING CARDS"               "Startup shows Card List with no account auto-opened"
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
    Assert-StepContains $resA.Screens "CancelWithdraw"     "Transaction cancelled before confirmation" "Tx Cancel: Declining confirmation cancels safely"
    Assert-StepContains $resA.Screens "CancelWithdraw"     "Current Balance \(Unchanged\)\s+:\s+PKR 4000" "Tx Cancel: Balance stays 4000 after cancel"
    Assert-StepContains $resA.Screens "TC8_ExactBalance"   "Updated Balance:\s+PKR 0"               "TC8: Exact-balance withdrawal reduces balance to 0"
    Assert-StepContains $resA.Screens "MiniStatement"      "RECENT TRANSACTIONS \(MINI-STATEMENT\)" "Mini-Statement renders transaction history"
    Assert-StepContains $resA.Screens "MiniStatement"      "CASH DEPOSIT"                           "Mini-Statement logs Cash Deposit"
    if ($resA.Exited) { $script:Passed++; Log-TestLine "  [PASS] Suite A exited cleanly on Choice 4" }
    else { $script:Failed++; Log-TestLine "  [FAIL] Suite A did not exit cleanly" }

    # =========================================================================
    # SUITE B: Proposal Section 13 (TC3 - Three Wrong PINs Lock Card)
    # =========================================================================
    Log-TestLine "`n>>> Suite B: Three-Strike Card Lock (TC3) <<<"
    Get-ChildItem (Join-Path $ProjectRoot "data") -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $stepsB = @(
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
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
    Get-ChildItem (Join-Path $ProjectRoot "data") -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $stepsC = @(
        @{ Label = "SelectCard1001"; Keys = "1001`r";  WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "LoginArham";     Keys = "1234`r";  WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenFastCash";   Keys = "5`r";     WaitMs = 250; WaitFor = "Select Fast Cash option" },
        @{ Label = "CfmFastCash";    Keys = "1`r";     WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "FastCash500";    Keys = "y`r";     WaitMs = 500; WaitFor = "Press any key" },
        @{ Label = "Ack1";           Keys = "`r";      WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenTransfer";   Keys = "6`r";     WaitMs = 250; WaitFor = "Enter Recipient Card Number" },
        @{ Label = "Target1002";     Keys = "1002`r";  WaitMs = 200; WaitFor = "Enter Transfer Amount" },
        @{ Label = "CfmTransfer";    Keys = "1500`r";  WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "Transfer1500";   Keys = "y`r";     WaitMs = 500; WaitFor = "Press any key" },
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
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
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
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN:" },
        @{ Label = "LockStrike1"; Keys = "9999`r"; WaitMs = 250 },
        @{ Label = "Ack1";        Keys = "`r";     WaitMs = 200 },
        @{ Label = "LockStrike2"; Keys = "8888`r"; WaitMs = 250 },
        @{ Label = "Ack2";        Keys = "`r";     WaitMs = 200 },
        @{ Label = "LockStrike3"; Keys = "7777`r"; WaitMs = 300 },
        @{ Label = "Exit";        Keys = "`r";     WaitMs = 350 }
    )
    $resD2 = Run-AtmSession -Steps $stepsD2
    Assert-StepContains $resD2.Screens "LockStrike3" "Card locked!" "Persisted account locks after 3 wrong PINs"

    # Restart again: #1001 shows [LOCKED] on Card List and rejects immediately when selected
    $stepsD3 = @(
        @{ Label = "SelectLocked1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Card locked!" },
        @{ Label = "AckImmediateLock"; Keys = "`r"; WaitMs = 350 }
    )
    $resD3 = Run-AtmSession -Steps $stepsD3
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_d3.log"), $resD3.LogText) }

    Assert-StepContains $resD3.Screens "INITIAL"          "Card #1001\s+-\s+Muhammad Arham\s+\[LOCKED\]" "Card #1001 displays [LOCKED] on startup Card List"
    Assert-StepContains $resD3.Screens "SelectLocked1001" "Card locked!" "Card #1001 stays locked across program restarts"
    if ($resD3.Exited) { $script:Passed++; Log-TestLine "  [PASS] Locked card session terminates cleanly on restart" }
    else { $script:Failed++; Log-TestLine "  [FAIL] Locked card session did not exit on restart" }

    # =========================================================================
    # SUITE E: Admin Dashboard, Account CRUD, Freeze, Fees, MinBal, PIN History, Inventory
    # =========================================================================
    Log-TestLine "`n>>> Suite E: Admin Account CRUD, Security Policies, Inventory & Analytics <<<"
    $stepsE = @(
        @{ Label = "OpenAdmin";       Keys = "a`r";        WaitMs = 250; WaitFor = "Enter Administrator ID" },
        @{ Label = "AdminId";         Keys = "9999`r";     WaitMs = 200; WaitFor = "Enter Administrator Passcode" },
        @{ Label = "AdminAuth";       Keys = "24680`r";    WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckAuth";         Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Admin unlock #1001 from Suite D
        @{ Label = "OpenCtrls1";      Keys = "4`r";        WaitMs = 250; WaitFor = "Enter choice" },
        @{ Label = "PickUnlock";      Keys = "5`r";        WaitMs = 200; WaitFor = "Enter Target Card Number" },
        @{ Label = "AdminUnlock1001"; Keys = "1001`r";     WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckUnlock";       Keys = "`r";         WaitMs = 250; WaitFor = "ACCOUNT STATUS" },
        @{ Label = "BackCtrls1";      Keys = "0`r";        WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Create new customer account #1006
        @{ Label = "OpenCreate";      Keys = "1`r";        WaitMs = 250; WaitFor = "Customer Full Name" },
        @{ Label = "NewName";         Keys = "Ali Raza`r"; WaitMs = 200; WaitFor = "Account Type" },
        @{ Label = "NewType";         Keys = "1`r";        WaitMs = 200; WaitFor = "Initial 4-Digit PIN" },
        @{ Label = "NewPin";          Keys = "5555`r";     WaitMs = 200; WaitFor = "Initial Opening Deposit" },
        @{ Label = "Create1006";      Keys = "10000`r";    WaitMs = 400; WaitFor = "Press any key" },
        @{ Label = "AckCreate";       Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Search by name
        @{ Label = "OpenSearch";      Keys = "3`r";        WaitMs = 200; WaitFor = "Search by" },
        @{ Label = "PickNameSrch";    Keys = "2`r";        WaitMs = 200; WaitFor = "Name Query" },
        @{ Label = "SearchAli";       Keys = "Ali`r";      WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckSearch";       Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Freeze #1006
        @{ Label = "OpenCtrls2";      Keys = "4`r";        WaitMs = 250; WaitFor = "Enter choice" },
        @{ Label = "PickFreeze";      Keys = "3`r";        WaitMs = 200; WaitFor = "Enter Target Card Number" },
        @{ Label = "Freeze1006";      Keys = "1006`r";     WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckFreeze";       Keys = "`r";         WaitMs = 250; WaitFor = "ACCOUNT STATUS" },
        @{ Label = "BackCtrls2";      Keys = "0`r";        WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Configure Fee=50 and MinBalance=500
        @{ Label = "OpenCfg1";        Keys = "12`r";       WaitMs = 250; WaitFor = "Select policy to modify" },
        @{ Label = "PickFee";         Keys = "5`r";        WaitMs = 200; WaitFor = "Enter new value" },
        @{ Label = "SetFee50";        Keys = "50`r";       WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckFee";          Keys = "`r";         WaitMs = 250; WaitFor = "SYSTEM & SECURITY POLICY" },
        @{ Label = "PickMinBal";      Keys = "4`r";        WaitMs = 200; WaitFor = "Enter new value" },
        @{ Label = "SetMinBal500";    Keys = "500`r";      WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckMinBal";       Keys = "`r";         WaitMs = 250; WaitFor = "SYSTEM & SECURITY POLICY" },
        @{ Label = "BackCfg";         Keys = "0`r";        WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Replenish ATM Cash (+10 x 1000 = +10000)
        @{ Label = "OpenRep";         Keys = "9`r";        WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckInv";          Keys = "`r";         WaitMs = 250; WaitFor = "Select Denomination" },
        @{ Label = "RepDenom";        Keys = "2`r";        WaitMs = 200; WaitFor = "Quantity to Add" },
        @{ Label = "RepOk";           Keys = "10`r";       WaitMs = 400; WaitFor = "replenished by PKR" },
        @{ Label = "AckRep";          Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        # Analytics & Export Report
        @{ Label = "Analytics";       Keys = "10`r";       WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckAnalytics";    Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "ExportSys";       Keys = "11`r";       WaitMs = 350; WaitFor = "Press any key" },
        @{ Label = "AckExportSys";    Keys = "`r";         WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "ExitAdmin";       Keys = "0`r";        WaitMs = 250; WaitFor = "Enter Card Number" },
        # Select unlocked #1001 from Card List & login
        @{ Label = "Pick1001";        Keys = "1001`r";     WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Login1001";       Keys = "1234`r";     WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenTfFrz";       Keys = "6`r";        WaitMs = 250; WaitFor = "Enter Recipient Card Number" },
        @{ Label = "TfCard1006";      Keys = "1006`r";     WaitMs = 200; WaitFor = "Enter Transfer Amount" },
        @{ Label = "TfAmtFrz";        Keys = "100`r";      WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "TfFrozenBlock";   Keys = "y`r";        WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckTfFrz";        Keys = "`r";         WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Test Transfer Fee (1000 + 50 = 1050 total debit from 3000 -> 1950)
        @{ Label = "OpenTfFee";       Keys = "6`r";        WaitMs = 250; WaitFor = "Enter Recipient Card Number" },
        @{ Label = "TfCard1002";      Keys = "1002`r";     WaitMs = 200; WaitFor = "Enter Transfer Amount" },
        @{ Label = "TfAmt1000";       Keys = "1000`r";     WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "TfFeeOk";         Keys = "y`r";        WaitMs = 400; WaitFor = "Press any key" },
        @{ Label = "AckTfFee";        Keys = "`r";         WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Test MinBalance=500 blocks withdrawing 1600 from 1950 (would leave 350 < 500)
        @{ Label = "OpenWdMin";       Keys = "3`r";        WaitMs = 250; WaitFor = "Enter withdrawal amount" },
        @{ Label = "WdMinCfm";        Keys = "1600`r";     WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "WdMinBlocked";    Keys = "y`r";        WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckWdMin";        Keys = "`r";         WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Test PIN Change (1234 -> 4567) & PIN Reuse Prevention (4567 -> 1234)
        @{ Label = "OpenSet1";        Keys = "8`r";        WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "OpenChgPin1";     Keys = "1`r";        WaitMs = 250; WaitFor = "Enter Current 4-Digit PIN" },
        @{ Label = "OldPin1";         Keys = "1234`r";     WaitMs = 200; WaitFor = "Enter New 4-Digit PIN" },
        @{ Label = "NewPin1";         Keys = "4567`r";     WaitMs = 200; WaitFor = "Confirm New 4-Digit PIN" },
        @{ Label = "PinChangedOk";    Keys = "4567`r";     WaitMs = 400; WaitFor = "Press any key" },
        @{ Label = "AckChg1";         Keys = "`r";         WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenSet2";        Keys = "8`r";        WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "OpenChgPin2";     Keys = "1`r";        WaitMs = 250; WaitFor = "Enter Current 4-Digit PIN" },
        @{ Label = "OldPin2";         Keys = "4567`r";     WaitMs = 200; WaitFor = "Enter New 4-Digit PIN" },
        @{ Label = "ReusePin";        Keys = "1234`r";     WaitMs = 200; WaitFor = "Confirm New 4-Digit PIN" },
        @{ Label = "PinReuseBlock";   Keys = "1234`r";     WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckChg2";         Keys = "`r";         WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";      Keys = "4`r";        WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";            Keys = "`r";         WaitMs = 350 }
    )
    $resE = Run-AtmSession -Steps $stepsE
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_e.log"), $resE.LogText) }

    Assert-StepContains $resE.Screens "AdminAuth"     "Administrator authenticated"         "Admin: Separate Admin authentication succeeds"
    Assert-StepContains $resE.Screens "AdminUnlock1001" "Administrative operation completed" "Admin: Unlocks locked Card #1001"
    Assert-StepContains $resE.Screens "Create1006"    "Assigned Card Number: #1006"       "Account Mgmt: Creates #1006 with auto card#"
    Assert-StepContains $resE.Screens "SearchAli"     "Ali Raza"                          "Account Mgmt: Case-insensitive name search finds Ali Raza"
    Assert-StepContains $resE.Screens "Freeze1006"    "Administrative operation completed" "Account Mgmt: Freezes Card #1006"
    Assert-StepContains $resE.Screens "RepOk"         "replenished by PKR 10000"          "Inventory: Admin replenishes ATM cash (+10,000)"
    Assert-StepContains $resE.Screens "Analytics"     "Total Registered Accounts\s+:\s+6" "Analytics: Reports 6 registered accounts"
    Assert-StepContains $resE.Screens "ExportSys"     "Exported file: data\\system_report\.txt" "Admin: Exports system report"
    Assert-StepContains $resE.Screens "TfFrozenBlock" "Account is FROZEN"                 "Transfer: Blocks transfer to frozen recipient #1006"
    Assert-StepContains $resE.Screens "TfFeeOk"       "Updated Balance:\s+PKR 1950"       "Transfer Fee: Deducts 1000 + 50 fee (3000->1950)"
    Assert-StepContains $resE.Screens "WdMinBlocked"  "breach minimum required balance"   "Min Balance: Enforces 500 PKR minimum balance rule"
    Assert-StepContains $resE.Screens "PinChangedOk"  "Account PIN updated successfully"  "PIN Change: Updates PIN 1234 -> 4567"
    Assert-StepContains $resE.Screens "PinReuseBlock" "Cannot reuse current or recent 3 PINs" "PIN History: Prevents reusing old PIN 1234"
    $sysRepTxt = Join-Path $ProjectRoot "data\system_report.txt"
    if ((Test-Path $sysRepTxt) -and ((Get-Content $sysRepTxt -Raw) -notmatch "4567|24680")) {
        $script:Passed++; Log-TestLine "  [PASS] System Report: Exists on disk and leaks zero PINs/passcodes"
    } else {
        $script:Failed++; Log-TestLine "  [FAIL] System Report missing or leaked secret"
    }

    # =========================================================================
    # SUITE F: Cardless OTP, QR Simulation, Statement Export, Roman Urdu & Suspicious Review
    # =========================================================================
    Log-TestLine "`n>>> Suite F: Cardless OTP, QR Pay, TXT/CSV Export, Roman Urdu & Suspicious Alerts <<<"
    $stepsF = @(
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Login4567";      Keys = "4567`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        # Cardless OTP Generate 500
        @{ Label = "OpenHub1";       Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        @{ Label = "OpenCl";         Keys = "1`r";    WaitMs = 250; WaitFor = "CARDLESS WITHDRAWAL" },
        @{ Label = "PickGenOtp";     Keys = "1`r";    WaitMs = 200; WaitFor = "Withdrawal Amount" },
        @{ Label = "GenOtp500";      Keys = "500`r";  WaitMs = 350; WaitFor = "Press any key" },
        @{ Label = "AckGenOtp";      Keys = "`r";     WaitMs = 250; WaitFor = "CARDLESS WITHDRAWAL" },
        # Redeem OTP
        @{ Label = "PickRedOtp";     Keys = "2`r";    WaitMs = 200; WaitFor = "Enter Account Card Number" },
        @{ Label = "RedCard";        Keys = "1001`r"; WaitMs = 200; WaitFor = "Enter 6-Digit OTP" },
        @{ Label = "RedeemOk";       WaitMs = 450; WaitFor = "Press any key"; DynamicKeys = {
            param($scr)
            if ($scr["GenOtp500"] -match "Temporary 6-Digit OTP\s+:\s+(\d{6})") { return ($Matches[1] + "`r") }
            return "000000`r"
        }},
        @{ Label = "AckRedeem";      Keys = "`r";     WaitMs = 250; WaitFor = "CARDLESS WITHDRAWAL" },
        # Attempt OTP reuse
        @{ Label = "PickRedReuse";   Keys = "2`r";    WaitMs = 200; WaitFor = "Enter Account Card Number" },
        @{ Label = "RedReuseCard";   Keys = "1001`r"; WaitMs = 200; WaitFor = "Enter 6-Digit OTP" },
        @{ Label = "RedeemReuse";    WaitMs = 300; WaitFor = "Press any key"; DynamicKeys = {
            param($scr)
            if ($scr["GenOtp500"] -match "Temporary 6-Digit OTP\s+:\s+(\d{6})") { return ($Matches[1] + "`r") }
            return "000000`r"
        }},
        @{ Label = "AckReuse";       Keys = "`r";     WaitMs = 250; WaitFor = "CARDLESS WITHDRAWAL" },
        @{ Label = "BackFromCl";     Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        # QR Generate 1000 for #1001
        @{ Label = "OpenQr1";        Keys = "2`r";    WaitMs = 250; WaitFor = "QR TRANSACTION" },
        @{ Label = "PickGenQr";      Keys = "1`r";    WaitMs = 200; WaitFor = "Requested QR Amount" },
        @{ Label = "GenQr1000";      Keys = "1000`r"; WaitMs = 350; WaitFor = "Press any key" },
        @{ Label = "AckGenQr";       Keys = "`r";     WaitMs = 250; WaitFor = "QR TRANSACTION" },
        @{ Label = "BackFromQr1";    Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        @{ Label = "BackToMain1";    Keys = "0`r";    WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Switch to #1002 (PIN 4321) and pay via QR payload
        @{ Label = "OpenSetSw";      Keys = "8`r";    WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "PickSw";         Keys = "2`r";    WaitMs = 250; WaitFor = "Enter Card Number" },
        @{ Label = "Sw1002";         Keys = "1002`r"; WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckSw";          Keys = "`r";     WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Login1002";      Keys = "4321`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenHub2";       Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        @{ Label = "OpenQr2";        Keys = "2`r";    WaitMs = 250; WaitFor = "QR TRANSACTION" },
        @{ Label = "PickPayQr";      Keys = "2`r";    WaitMs = 200; WaitFor = "Paste/Enter QR Payload" },
        @{ Label = "CfmPayQr";       WaitMs = 250; WaitFor = "Confirm transaction"; DynamicKeys = {
            param($scr)
            if ($scr["GenQr1000"] -match "(ATMQR\|REF=QR\d+\|TO=\d+\|AMT=\d+\|CUR=PKR)") { return ($Matches[1] + "`r") }
            return "INVALID`r"
        }},
        @{ Label = "QrPayOk";        Keys = "y`r";    WaitMs = 450; WaitFor = "Press any key" },
        @{ Label = "AckQrPay";       Keys = "`r";     WaitMs = 250; WaitFor = "QR TRANSACTION" },
        @{ Label = "BackFromQr2";    Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        # Export Customer Statement TXT & CSV
        @{ Label = "OpenStmts";      Keys = "3`r";    WaitMs = 250; WaitFor = "STATEMENTS, SEARCH" },
        @{ Label = "PickExpTxt";     Keys = "3`r";    WaitMs = 200; WaitFor = "Start Date" },
        @{ Label = "ExpTxtS";        Keys = "0`r";    WaitMs = 200; WaitFor = "End Date" },
        @{ Label = "ExpTxtOk";       Keys = "0`r";    WaitMs = 350; WaitFor = "Press any key" },
        @{ Label = "AckExpTxt";      Keys = "`r";     WaitMs = 250; WaitFor = "STATEMENTS, SEARCH" },
        @{ Label = "PickExpCsv";     Keys = "4`r";    WaitMs = 200; WaitFor = "Start Date" },
        @{ Label = "ExpCsvS";        Keys = "0`r";    WaitMs = 200; WaitFor = "End Date" },
        @{ Label = "ExpCsvOk";       Keys = "0`r";    WaitMs = 350; WaitFor = "Press any key" },
        @{ Label = "AckExpCsv";      Keys = "`r";     WaitMs = 250; WaitFor = "STATEMENTS, SEARCH" },
        @{ Label = "BackFromSt";     Keys = "0`r";    WaitMs = 250; WaitFor = "DIGITAL BANKING" },
        @{ Label = "BackToMain2";    Keys = "0`r";    WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Suspicious Large Deposit (55000 >= 50000 threshold)
        @{ Label = "OpenDepBig";     Keys = "2`r";    WaitMs = 250; WaitFor = "Enter deposit amount" },
        @{ Label = "CfmDepBig";      Keys = "55000`r"; WaitMs = 200; WaitFor = "Confirm transaction" },
        @{ Label = "DepBigOk";       Keys = "y`r";    WaitMs = 450; WaitFor = "Press any key" },
        @{ Label = "AckDepBig";      Keys = "`r";     WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        # Language Toggle -> Roman Urdu & back to English
        @{ Label = "OpenSetLang1";   Keys = "8`r";    WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "ToggleUrdu";     Keys = "5`r";    WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "RomanUrduMenu";  Keys = "`r";     WaitMs = 300; WaitFor = "MUAMLA MUNTAKHIB KAREIN" },
        @{ Label = "OpenSetLang2";   Keys = "8`r";    WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "ToggleEnglish";  Keys = "5`r";    WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "EnglishMenu";    Keys = "`r";     WaitMs = 300; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";     Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";           Keys = "`r";     WaitMs = 350 }
    )
    $resF = Run-AtmSession -Steps $stepsF
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_f.log"), $resF.LogText) }

    Assert-StepContains $resF.Screens "GenOtp500"     "Temporary 6-Digit OTP\s+:\s+\d{6}" "Cardless: Generates 6-digit OTP"
    Assert-StepContains $resF.Screens "RedeemOk"      "Cardless OTP verified"             "Cardless: Redeems valid OTP & dispenses cash"
    Assert-StepContains $resF.Screens "RedeemReuse"   "already been redeemed"             "Cardless: Prevents OTP reuse"
    Assert-StepContains $resF.Screens "GenQr1000"     "ATMQR\|REF=QR\d+\|TO=1001\|AMT=1000\|CUR=PKR" "QR: Generates valid payload + ASCII matrix"
    Assert-StepContains $resF.Screens "QrPayOk"       "QR Payment completed"              "QR: Executes atomic QR payment (#1002->#1001)"
    Assert-StepContains $resF.Screens "ExpTxtOk"      "statement_export\.txt"             "Export: Writes TXT account statement"
    Assert-StepContains $resF.Screens "ExpCsvOk"      "statement_export\.csv"             "Export: Writes CSV account statement"
    Assert-StepContains $resF.Screens "DepBigOk"      "\[SECURITY NOTICE\]"               "Suspicious: Flags large 55,000 PKR deposit"
    Assert-StepContains $resF.Screens "RomanUrduMenu" "MUAMLA MUNTAKHIB KAREIN"           "i18n: Switches UI cleanly to Roman Urdu"
    Assert-StepContains $resF.Screens "EnglishMenu"   "SELECT A TRANSACTION"              "i18n: Switches UI cleanly back to English"

    # =========================================================================
    # SUITE G: Security Timeout, Temp Lock Expiry, Backup Recovery & V1 Migration
    # =========================================================================
    Log-TestLine "`n>>> Suite G: Temp Lock Expiry, Session Timeout, Backup Recovery & V1 Migration <<<"

    # G1: Configure 2s lock duration & 2s session timeout, do 2 saves so .bak exists, then test timeout
    $stepsG1 = @(
        @{ Label = "OpenAdmin";   Keys = "a`r";   WaitMs = 250; WaitFor = "Enter Administrator ID" },
        @{ Label = "AdminId";     Keys = "9999`r"; WaitMs = 200; WaitFor = "Enter Administrator Passcode" },
        @{ Label = "AdminAuth";   Keys = "24680`r"; WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckAuth";     Keys = "`r";    WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "OpenCfg";     Keys = "12`r";  WaitMs = 250; WaitFor = "Select policy" },
        @{ Label = "PickLockD";   Keys = "6`r";   WaitMs = 200; WaitFor = "Enter new value" },
        @{ Label = "SetLock2";    Keys = "2`r";   WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckLock";     Keys = "`r";    WaitMs = 250; WaitFor = "SYSTEM & SECURITY POLICY" },
        @{ Label = "PickTmo";     Keys = "7`r";   WaitMs = 200; WaitFor = "Enter new value" },
        @{ Label = "SetTmo2";     Keys = "2`r";   WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckTmo";      Keys = "`r";    WaitMs = 250; WaitFor = "SYSTEM & SECURITY POLICY" },
        @{ Label = "BackCfg";     Keys = "0`r";   WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "SaveAll1";    Keys = "13`r";  WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckSave1";    Keys = "`r";    WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "SaveAll2";    Keys = "13`r";  WaitMs = 300; WaitFor = "Press any key" },
        @{ Label = "AckSave2";    Keys = "`r";    WaitMs = 250; WaitFor = "ADMINISTRATOR DASHBOARD" },
        @{ Label = "ExitAdmin";   Keys = "0`r";   WaitMs = 250; WaitFor = "Enter Card Number" },
        @{ Label = "Pick1001";    Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Login4567";   Keys = "4567`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "TimeoutHit";  Keys = "";       SleepBeforeMs = 2600; WaitMs = 400; WaitFor = "Session timed out" },
        @{ Label = "AckTimeout";  Keys = "`r";     WaitMs = 250; WaitFor = "Enter Card Number" },
        @{ Label = "Pick1001Lck"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Lock1";       Keys = "9999`r"; WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckL1";       Keys = "`r";    WaitMs = 200; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Lock2";       Keys = "8888`r"; WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckL2";       Keys = "`r";    WaitMs = 200; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Lock3";       Keys = "7777`r"; WaitMs = 300 },
        @{ Label = "Exit";        Keys = "`r";    WaitMs = 350 }
    )
    $resG1 = Run-AtmSession -Steps $stepsG1
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_g1.log"), $resG1.LogText) }

    Assert-StepContains $resG1.Screens "TimeoutHit" "Session timed out due to inactivity" "Security: Inactivity session timeout triggers auto-logout"
    Assert-StepContains $resG1.Screens "Lock3"      "Card locked!"                       "Security: 3 strikes trigger 2-second temporary lock"

    # Wait 3 seconds for 2s temp lock to expire, and ALSO corrupt primary accounts.dat to test .bak recovery!
    Start-Sleep -Seconds 3
    $bakPath = Join-Path $ProjectRoot "data\accounts.bak"
    [System.IO.File]::WriteAllBytes($DataFile, [byte[]](1,2,3,4,5,6,7,8,9,10))

    $stepsG2 = @(
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "LoginAfterExp";  Keys = "4567`r"; WaitMs = 500; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "BalAfterRec";   Keys = "1`r";    WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckBal";        Keys = "`r";     WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";    Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";          Keys = "`r";     WaitMs = 350 }
    )
    $resG2 = Run-AtmSession -Steps $stepsG2
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_g2.log"), $resG2.LogText) }

    Assert-StepContains $resG2.Screens "INITIAL"       "repaired from valid backup"  "File Recovery: Corrupt accounts.dat auto-recovered from .bak"
    Assert-StepContains $resG2.Screens "LoginAfterExp" "SELECT A TRANSACTION"        "Security: Temp lock auto-expired after lockDurationSec"

    # G3: Legacy v1 (240-byte) accounts.dat safe migration test
    Get-ChildItem (Join-Path $ProjectRoot "data") -File | Remove-Item -Force -ErrorAction SilentlyContinue
    $v1Bytes = New-Object byte[] 240
    $ms = New-Object System.IO.MemoryStream(,$v1Bytes)
    $bw = New-Object System.IO.BinaryWriter($ms)
    $v1Cards = @(
        @{ Card=1001; Pin=1234; Bal=7777; Name="Muhammad Arham" },
        @{ Card=1002; Pin=4321; Bal=12000; Name="Saad Shamsi" },
        @{ Card=1003; Pin=5678; Bal=8500; Name="Zaryab Naveed" },
        @{ Card=1004; Pin=2468; Bal=15000; Name="Laiba Ayaz" },
        @{ Card=1005; Pin=1357; Bal=9500; Name="Filza Talat" }
    )
    foreach ($c in $v1Cards) {
        $bw.Write([uint32]$c.Card)
        $bw.Write([uint32]$c.Pin)
        $bw.Write([uint32]$c.Bal)
        $bw.Write([uint32]0)
        $bw.Write([uint32]0)
        $bw.Write([uint32]0)
        $nb = New-Object byte[] 24
        $rawName = [System.Text.Encoding]::ASCII.GetBytes($c.Name)
        [Array]::Copy($rawName, $nb, [Math]::Min($rawName.Length, 23))
        $bw.Write($nb)
    }
    $bw.Flush(); $bw.Dispose(); $ms.Dispose()
    [System.IO.File]::WriteAllBytes($DataFile, $v1Bytes)

    $stepsG3 = @(
        @{ Label = "SelectCard1001"; Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "LoginMigrated";  Keys = "1234`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "BalMigrated";   Keys = "1`r";    WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckBalMig";     Keys = "`r";     WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ChoiceExit";    Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";          Keys = "`r";     WaitMs = 350 }
    )
    $resG3 = Run-AtmSession -Steps $stepsG3
    if ($KeepLogs) { [System.IO.File]::WriteAllText((Join-Path $BuildDir "test_suite_g3.log"), $resG3.LogText) }

    Assert-StepContains $resG3.Screens "INITIAL"     "migrated to v2 format"                      "Migration: Legacy 240-byte v1 accounts.dat auto-migrated"
    Assert-StepContains $resG3.Screens "BalMigrated" "Current Available Balance\s+:\s+PKR 7777"  "Migration: Preserves legacy v1 balance PKR 7777"

    # G4: Verify PIN change on fresh start persists automatically across restart
    Get-ChildItem (Join-Path $ProjectRoot "data") -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $stepsG4a = @(
        @{ Label = "Select1001";    Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "Login1234";     Keys = "1234`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "OpenSet";       Keys = "8`r";    WaitMs = 250; WaitFor = "Select setting option" },
        @{ Label = "OpenChgPin";    Keys = "1`r";    WaitMs = 250; WaitFor = "Enter Current 4-Digit PIN" },
        @{ Label = "OldPin";        Keys = "1234`r"; WaitMs = 200; WaitFor = "Enter New 4-Digit PIN" },
        @{ Label = "NewPin";        Keys = "6789`r"; WaitMs = 200; WaitFor = "Confirm New 4-Digit PIN" },
        @{ Label = "CfmPin";        Keys = "6789`r"; WaitMs = 400; WaitFor = "Press any key" },
        @{ Label = "AckChg";        Keys = "`r";     WaitMs = 250; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ExitG4a";       Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";          Keys = "`r";     WaitMs = 350 }
    )
    $resG4a = Run-AtmSession -Steps $stepsG4a
    Assert-StepContains $resG4a.Screens "CfmPin" "Account PIN updated successfully" "PIN Change: Updates 1234 -> 6789 on fresh run"

    $stepsG4b = @(
        @{ Label = "Select1001";    Keys = "1001`r"; WaitMs = 250; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "TryOldPin";     Keys = "1234`r"; WaitMs = 250; WaitFor = "Press any key" },
        @{ Label = "AckOldFail";    Keys = "`r";     WaitMs = 200; WaitFor = "Enter 4-Digit PIN" },
        @{ Label = "LoginNewPin";   Keys = "6789`r"; WaitMs = 400; WaitFor = "SELECT A TRANSACTION" },
        @{ Label = "ExitG4b";       Keys = "4`r";    WaitMs = 250; WaitFor = "Thank you for banking" },
        @{ Label = "Exit";          Keys = "`r";     WaitMs = 350 }
    )
    $resG4b = Run-AtmSession -Steps $stepsG4b
    Assert-StepContains $resG4b.Screens "TryOldPin"   "Incorrect PIN entered" "PIN Persistence: Old PIN 1234 rejected after restart"
    Assert-StepContains $resG4b.Screens "LoginNewPin" "SELECT A TRANSACTION"  "PIN Persistence: New PIN 6789 logs in after restart"
} finally {
    # Always restore clean factory state after test run
    Get-ChildItem (Join-Path $ProjectRoot "data") -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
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
