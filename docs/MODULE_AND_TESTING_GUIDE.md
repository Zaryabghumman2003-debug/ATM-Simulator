# Module-Wise Reference & Testing Guide
## Advanced ATM Banking Management System (32-bit MASM + Irvine32)

---

## 1. Module-Wise Documentation

### 1.1 `include/config.inc`
- **Role:** Shared symbolic constants (`EQU`), bitwise status/transaction/OTP flags, status codes (`STATUS_OK`, `STATUS_ERR_*` 1..27), console color themes, and memory-aligned `STRUCT` layouts.
- **Key Structures:**
  - `FILE_HEADER` (16B): `magic`, `version`, `recordCount`, `checksum`
  - `ACCOUNT` (112B): `cardNumber`, `pin`, `pinHistory[3]`, `balance`, `dailyWithdrawn`, `dailyDeposited`, `dailyTransferred`, `lastTxDate`, `failedAttempts`, `isLocked`, `lockUntilEpoch`, `statusFlags`, `lastTxEpoch`, `lastTransferTarget`, `repeatTransferCount`, `repeatWithdrawCount`, `holderName[28]`, `accountType[12]`
  - `LEGACY_ACCOUNT_V1` (48B): Original v1 struct for safe automated migration
  - `TX_RECORD` (48B): `txId`, `cardNumber`, `targetCard`, `txType`, `txStatus`, `amount`, `fee`, `balanceBefore`, `balanceAfter`, `datePacked`, `timePacked`, `txFlags`
  - `ATM_INVENTORY` (48B), `OTP_RECORD` (24B), `SECURITY_EVENT` (36B), `AUDIT_RECORD` (32B), `SYS_CONFIG` (84B)

### 1.2 `include/strings_i18n.inc`
- **Role:** Dual-language string repository (**English** and **Roman Urdu**) and formatting helpers.
- **Procedures:**
  - `UI_WriteL`: Prints English (`EDX`) or Roman Urdu (`ESI`) depending on `gSysConfig.languageMode`.
  - `UI_ToggleLanguage`: Flips language mode using `XOR` and persists to `sys_config.dat` if `DiskSync` is active.
  - `UI_WriteCommaUint`: Formats unsigned 32-bit integers with comma separators (e.g., `12,500`).

### 1.3 `src/validator.asm`
- **Role:** Input validation shield, console mode detector, and inactivity timeout monitor.
- **Procedures:**
  - `Val_DetectConsoleMode`: Checks `GetConsoleMode` on `STD_INPUT_HANDLE` to distinguish live console vs redirected stdin.
  - `Val_TouchActivity` / `Val_CheckSessionTimeout`: Uses Win32 `GetTickCount` unsigned delta to enforce `sessionTimeoutSec`.
  - `Val_ReadKeyNoFlush`: Non-flushing `ReadConsoleInput` reader with `GetNumberOfConsoleInputEvents` polling for real-time inactivity timeout.
  - `Val_ReadSafeUint`: Strict base-10 parser verifying `'0'..'9'`, checking `MUL` overflow (`EDX != 0`) and `ADD` Carry Flag (`JC`), plus `C` cancel detection (`gInputWasCancel`).
  - `Val_ReadStringLine`: Reads and trims non-empty ASCII strings.
  - `Val_ReadConfirmYN`: Parses `Y`/`y`/`1` vs `N`/`n`/`0` confirmations.

### 1.4 `src/history_store.asm`
- **Role:** Persistent storage engine across 6 logical `.dat` stores with `.bak` backups, `.tmp` atomic writes, and v1->v2 migration.
- **Procedures:**
  - `Sys_GetPackedDateTime` / `Sys_GetEpochSeconds`: Converts Win32 `SYSTEMTIME` to `YYYYMMDD`, `HHMMSS`, and monotonic seconds since `2020-01-01`.
  - `Hist_ComputeChecksum` / `Hist_ComputeStringHash`: Rolling `XOR`/`ROL`/`ADD` file checksum and FNV-1a string hash.
  - `Hist_WriteVersionedFile` / `Hist_ReadVersionedFile`: Writes 16B `FILE_HEADER` + payload to `data\_atm_write.tmp` and atomically replaces `.dat` via `MoveFileExA` after copying previous valid `.dat` to `.bak`.
  - `Hist_MigrateV1Accounts`: Detects 240-byte legacy `accounts.dat`, validates all 5 records, backs up to `accounts.v1.bak`, and upgrades to v2.
  - `Hist_RefreshAccountDailyLimits`: Resets `dailyWithdrawn`, `dailyDeposited`, `dailyTransferred` automatically when `todayPacked != lastTxDate`.
  - `Hist_RecordTransactionEx` / `Hist_SaveAccountsToFile` / `Hist_SaveAll` / `Hist_LoadAccountsFromFile`.

### 1.5 `src/security.asm`
- **Role:** Educational security controls, audit trail, suspicious activity heuristics, and session cleanup.
- **Procedures:**
  - `Sec_ClearSessionState`: Zeroes temporary auth, receipt, and session counters via `XOR`.
  - `Sec_LogAuditEvent`: Logs operations into `gAuditLogs` (never accepts or stores PINs/OTPs).
  - `Sec_LogSecurityEvent`: Logs security events into `gSecurityEvents` and mirrors to audit trail.
  - `Sec_EvaluateSuspiciousTx`: Checks large tx threshold, rapid repeated withdrawals, and repeated transfers to same recipient.

### 1.6 `src/cash_dispenser.asm`
- **Role:** Inventory-aware currency denomination engine (`5000, 1000, 500, 100, 50, 10, 1`).
- **Procedures:** `Cash_ComputeBreakdown`, `Cash_SimulateWithInventory`, `Cash_CanDispenseAmount`, `Cash_DispenseForWithdrawal`, `Cash_GetTotalAvailableCash`, `Cash_IsLowCash`, `Cash_ReplenishDenomination`.

### 1.7 `src/tx_engine.asm`
- **Role:** Pure zero-I/O banking rules engine.
- **Procedures:** `Eng_CheckAccountUsable` (uses `TEST`/`AND NOT` for `ACTIVE`, `FROZEN`, `LOCKED` + temp lock expiry), `Eng_VerifyPin`, `Eng_GetBalance`, `Eng_GetAllRemainingLimits`, `Eng_Deposit`, `Eng_Withdraw`, `Eng_TransferFunds` (atomic debit/credit, fee, min balance, linked sender/receiver records), `Eng_ChangePin` (PIN history check).

### 1.8 `src/account_manager.asm`
- **Role:** Account CRUD, search, and lifecycle status controls.
- **Procedures:** `AcctMgr_CreateAccount`, `AcctMgr_SetFreezeState`, `AcctMgr_SetActiveState`, `AcctMgr_AdminUnlock`, `AcctMgr_DeleteAccount`, `AcctMgr_UI_ListAllAccounts`, `AcctMgr_UI_SearchByName`, `AcctMgr_UI_ViewDetails`, `AcctMgr_UI_CreateAccountDialog`.

### 1.9 `src/cardless.asm`
- **Role:** Local cardless OTP withdrawal simulation.
- **Procedures:** `Cardless_GenerateOtpCode`, `Cardless_CreateOtp`, `Cardless_RedeemOtp` (expiry, 3-attempt limit, single-use invalidation, inventory check), `Cardless_UI_RedeemFlow`, `Cardless_UI_Menu`.

### 1.10 `src/qr_engine.asm`
- **Role:** Textual QR payload & ASCII matrix simulation.
- **Procedures:** `Qr_BuildPayload`, `Qr_RenderAsciiMatrix`, `Qr_ParsePayload`, `Qr_ExecutePayment`, `Qr_UI_Menu`.

### 1.11 `src/analytics.asm`
- **Role:** System analytics aggregator, transaction search, full statement viewer, and TXT/CSV exporter.
- **Procedures:** `Analyt_ComputeStats`, `Analyt_FindTxById`, `Analyt_UI_SearchTxById`, `Analyt_UI_ShowFullStatement`, `Analyt_ExportStatementFile`, `Analyt_ExportSystemReport`, `Analyt_UI_ShowSystemDashboard`, `Analyt_UI_CustomerStatementMenu`.

### 1.12 `src/auth.asm`
- **Role:** Masked `****` PIN keypad, card switcher, re-authentication (`Auth_VerifySensitiveOp`), `CheckPin` with `[TAB]`/`[C]`/`[A]`/`[L]` shortcuts, and `Auth_ChangePinDialog`.

### 1.13 `src/admin.asm`
- **Role:** Separate Admin login (`Admin_Authenticate`) and 14-option (20-feature) dashboard (`Admin_LoginAndDashboard`), account controls, suspicious/audit log viewers, cassette replenishment, policy configuration, and authorized reset.

### 1.14 `src/ui_console.asm` & `src/main.asm`
- **Role:** Console rendering, thermal receipts, per-account Mini-Statement, error mapping, and top-level controller (`ShowMenu`, `ShowBalance`, `Deposit`, `Withdraw`, `FastCash`, `FundTransfer`, `AccountSettings`, `DigitalAndAdminHub`, `main`).

---

## 2. Bitwise Operations Showcase (COAL Requirement)

| Instruction | Module & Procedure | Purpose |
| :--- | :--- | :--- |
| `TEST` | `tx_engine.asm` (`Eng_CheckAccountUsable`), `cardless.asm`, `account_manager.asm` | Non-destructive flag testing on `ACCT_FLAG_ACTIVE`, `ACCT_FLAG_FROZEN`, `ACCT_FLAG_LOCKED`, `OTP_FLAG_*`, `TX_FLAG_SUSPICIOUS` |
| `OR` | `tx_engine.asm` (`Eng_VerifyPin`), `account_manager.asm`, `history_store.asm` | Setting `ACCT_FLAG_LOCKED`, `ACCT_FLAG_FROZEN`, `ACCT_FLAG_REVIEW`, `gStorageFlags` |
| `AND` | `tx_engine.asm` (`Eng_CheckAccountUsable`), `account_manager.asm`, `history_store.asm` | Clearing individual status bits (`AND statusFlags, NOT ACCT_FLAG_FROZEN`), fast leap-year `% 4` check (`AND eax, 3`) |
| `XOR` | `security.asm`, `history_store.asm` (`Hist_ComputeChecksum`), `strings_i18n.inc` | Zeroing registers/session secrets, rolling file integrity checksum, toggling language (`XOR languageMode, 1`) |
| `SHL` / `SHR` | `cardless.asm` (`Cardless_GenerateOtpCode`) | Bitwise entropy mixing when generating 6-digit OTPs |

---

## 3. Automated Testing Architecture (`tests/run_tests.ps1`)

The automated PowerShell suite spawns `build\atm.exe` inside a real `conhost.exe` console, attaches via Win32 `AttachConsole` / `WriteConsoleInput` / `ReadConsoleOutputCharacterA`, drives interactive keystrokes (`\r`, `\b`, `\t`, `a`, `y`, `n`), and asserts screen output, exit codes, and exported/persisted files across 7 suites (**Suites A–G**).

### Verified Test Execution Results (`69 PASSED, 0 FAILED`)

| Suite | Scope | Assertions |
| :--- | :--- | :---: |
| **Suite A** | Startup Card List, Proposal TC1–TC2, TC4–TC11, Masked PIN Backspace, Tx Cancel, Exact-Balance Withdraw, Mini-Statement | 20 PASS |
| **Suite B** | Proposal TC3 (3-Strike Card Lock & Clean Termination) | 4 PASS |
| **Suite C** | Fast Cash, Atomic Fund Transfer, Thermal Receipt, Disk Save, Card Switch | 6 PASS |
| **Suite D** | Restart Persistence (`accounts.dat`), `[LOCKED]` Badge on Card List & Persistent Card Lock | 6 PASS |
| **Suite E** | Admin Auth, Admin Unlock, Create Account (`#1006`), Search by Name, Freeze Account, Frozen Transfer Block, Fee (`50 PKR`), Min Balance (`500 PKR`), PIN Change + Reuse Prevention, ATM Replenishment, Analytics, Secret-Free System Report Export | 14 PASS |
| **Suite F** | Cardless OTP Generate/Redeem/Reuse Block, QR Payload/Matrix/Pay, TXT & CSV Statement Export, Suspicious Large Deposit Warning, English <-> Roman Urdu Toggle | 10 PASS |
| **Suite G** | Session Inactivity Timeout, 2-Second Temp Lock + Auto-Expiry, Corrupt `accounts.dat` Backup Recovery (`.bak`), Legacy 240-byte v1 Migration, Fresh PIN Change Persistence | 9 PASS |
| **Total** | **All 7 Suites** | **69 PASS, 0 FAIL** |

