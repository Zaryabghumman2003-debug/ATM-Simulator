# Pre-Implementation Audit, Gap Analysis & Upgrade Plan
## ATM Machine Simulator -> Advanced ATM Banking Management System (32-bit MASM + Irvine32)

**Baseline Reference:** `v1.0-baseline` / `backup/original-v1` (verified against `D:\Coal.zip` and `D:\Atm Simulator`)  
**Baseline Build & Test Verification:** Built with `UASM v2.57` + `JWlink v2.0` (`0 warnings, 0 errors`); `tests\run_tests.ps1` executed (`32 PASSED, 0 FAILED`).

---

## 1. Existing Project Architecture

The baseline project is structured as a single-entry 32-bit x86 MASM translation unit (`src/main.asm`) that `INCLUDE`s six modular `.asm` units and one shared header (`include/config.inc`), linked against `Irvine32.lib`, `Kernel32.Lib`, and `User32.Lib`.

| File | Role | Key Data Structures & Procedures |
| :--- | :--- | :--- |
| `include/config.inc` | Shared constants & structs | `ACCOUNT` (48B), `TX_RECORD` (20B), `NOTE_BREAKDOWN` (28B), `STATUS_ERR_*` (0..10), `TX_TYPE_*` (1..5), `THEME_*` |
| `src/validator.asm` | Numeric input & console mode | `Val_DetectConsoleMode`, `Val_ReadKeyNoFlush` (`ReadConsoleInput`), `Val_ReadSafeUint` (`MUL` + `JC` overflow shield) |
| `src/cash_dispenser.asm` | Note denomination calculator | `gLastBreakdown`, `gTotalDispensedCash`, `Cash_ComputeBreakdown` (`DIV`), `Cash_DispenseForWithdrawal` |
| `src/history_store.asm` | 5-account table, ring buffer, binary file | `gAccounts` (5x48=240B), `gHistoryBuffer` (10x20=200B), `Acct_*`, `Hist_RecordTransaction`, `Hist_SaveAccountsToFile`, `Hist_LoadAccountsFromFile` |
| `src/tx_engine.asm` | Zero-I/O pure banking rules | `Eng_VerifyPin`, `Eng_GetBalance`, `Eng_Deposit`, `Eng_Withdraw`, `Eng_TransferFunds`, `Eng_ChangePin` |
| `src/ui_console.asm` | Console TUI, receipt, statement | `UI_InitConsole`, `UI_ClearAndBanner`, `UI_DrawSessionBar`, `UI_ShowMainMenu`, `UI_PrintLastReceipt`, `UI_ShowMiniStatement`, `UI_ShowEngineError` |
| `src/auth.asm` | Masked keypad, card switch, PIN change | `Auth_ReadMaskedPin`, `Auth_SelectCardDialog`, `CheckPin`, `Auth_ChangePinDialog` |
| `src/main.asm` | Controller & Proposal 9.3 entry | `ShowMenu`, `ShowBalance`, `Deposit`, `Withdraw`, `FastCash`, `FundTransfer`, `AccountSettings`, `main` |
| `build.bat` | Auto-detecting build script | Detects `ml.exe` (PATH / `vswhere`) or falls back to `tools\bin\uasm64.exe` + `JWlink.exe` |
| `ATM_Simulator.sln/.vcxproj` | Visual Studio Win32 MASM project | Targets `x86` (`Win32`), includes `tools\irvine\Irvine` and `C:\Irvine` |
| `tests/run_tests.ps1` | Win32 `conhost.exe` test harness | Automates Suites A, B, C, D (32 assertions) |

### Comparison: `D:\Coal.zip` vs `D:\Atm Simulator`
- `D:\Atm Simulator` matches `D:\Coal.zip` across `build.bat`, `config.inc`, `main.asm`, `auth.asm`, `validator.asm`, `ui_console.asm`, `cash_dispenser.asm`, `.sln`, `.vcxproj`.
- `D:\Atm Simulator` adds `.gitignore`, `docs/PROJECT_REPORT.md`, persistent card-lock flushing in `tx_engine.asm`/`history_store.asm`, and portable relative-path Suite D tests in `tests/run_tests.ps1`.

---

## 2. Existing 17-Feature Audit

| # | Existing Feature | Status | Code Location & Baseline Evidence |
| :-: | :--- | :--- | :--- |
| 1 | PIN authentication | **Pass** | `CheckPin` (`auth.asm`) + `Eng_VerifyPin` (`tx_engine.asm`); verified by Suite A `TC1/TC2b` |
| 2 | Masked PIN entry | **Pass (with bug in piped mode)** | `Auth_ReadMaskedPin` (`auth.asm`) masks `*`, supports Backspace/ESC; verified by Suite A `MaskedPinBackspace` |
| 3 | Three-attempt card lock | **Pass** | `MAX_PIN_ATTEMPTS = 3` in `Eng_VerifyPin`; verified by Suite B (32-bit lock + exit) & Suite D (persistent lock) |
| 4 | Five preconfigured user accounts | **Pass** | `Acct_ResetDefaults` (`history_store.asm`): Cards `1001..1005` (`Muhammad Arham`, `Saad Shamsi`, `Zaryab Naveed`, `Laiba Ayaz`, `Filza Talat`) |
| 5 | Balance inquiry | **Pass** | `ShowBalance` + `Eng_GetBalance`; displays balance + remaining daily withdrawal limit (Suite A `TC4`) |
| 6 | Cash deposit | **Pass** | `Deposit` + `Eng_Deposit`; checks `>0`, `<=500,000`, `<=10,000,000` ceiling (Suite A `TC5`) |
| 7 | Cash withdrawal | **Pass** | `Withdraw` + `Eng_Withdraw`; `CMP`-before-`SUB`, daily limit `100,000` (Suite A `TC6`, `TC7`, `TC8`) |
| 8 | Fast Cash with preset amounts | **Pass** | `FastCash` indexed table `500..25000` (Suite C `FastCash500`) |
| 9 | Fund transfer between registered accounts | **Pass** | `FundTransfer` + `Eng_TransferFunds`; atomic debit/credit across `1001..1005` (Suite C `Transfer1500`) |
| 10 | Mini statement (last 10 transactions) | **Pass (global, RAM-only)** | `UI_ShowMiniStatement` traverses 10-slot circular `gHistoryBuffer` (Suite A `MiniStatement`) |
| 11 | Transaction receipt generation | **Pass (cross-card leak bug)** | `UI_PrintLastReceipt` uses `GetLocalTime` + `gLastTxId` (Suite C `Transfer1500` receipt) |
| 12 | PIN change | **Pass (basic)** | `Auth_ChangePinDialog` + `Eng_ChangePin`; checks old PIN and `1000..9999` range |
| 13 | Card/account switching | **Pass** | `TAB` in `CheckPin` and `8 -> 2` in `AccountSettings` (`Auth_SelectCardDialog`, Suite C) |
| 14 | Cash denomination breakdown | **Pass** | `Cash_ComputeBreakdown` (`5000, 1000, 500, 100, 50, 10, 1`) via `DIV` (Suite A & C) |
| 15 | Persistent account data | **Pass (raw 240B, no header)** | `Hist_SaveAccountsToFile` / `Hist_LoadAccountsFromFile` via `data\accounts.dat` (Suite C & D) |
| 16 | Account reset functionality | **Pass (unprotected)** | `DoFactoryReset` (`8 -> 4`) deletes `data\accounts.dat` and resets `gAccounts` |
| 17 | Input validation and error handling | **Pass** | `Val_ReadSafeUint` rejects `"abc"`, `"12abc"`, `"-50"`, overflow; UI prints `Invalid choice!` on `9` |

---

## 3. Identified Bugs & Technical Risks in Baseline Code

1. **Piped PIN Range Bypass (`src/auth.asm:163-167`)**: `PipedPinRead` only checks `cmp eax, 9999; ja PinFormatFail`, omitting `cmp eax, MIN_PIN_VALUE; jb PinFormatFail`. Thus `"0"` or `"12"` is accepted as a valid PIN format in non-interactive runs, and `"0000"` (`ecx=4`, `edi=0`) is accepted in interactive mode despite `MIN_PIN_VALUE = 1000`.
2. **Cross-Account Receipt Leakage (`src/ui_console.asm:527`, `src/tx_engine.asm:345`)**:
   - `gLastTxId`, `gLastTxType`, and `gLastTxAmount` are global, not bound to the card that performed the transaction. Switching from Card `#1001` to `#1002` and opening `[7] Mini-Statement` prints `#1001`'s last transaction receipt with `#1002`'s card number, name, and balance.
   - During `Eng_TransferFunds`, logging `TRANSFER_OUT` then `TRANSFER_IN` overwrites `gLastTxId` with the recipient's `txId`, so the sender's receipt shows the recipient's transaction ID.
3. **Mini-Statement Not Per-Account & Not Persisted (`src/history_store.asm:28`)**: `gHistoryBuffer` holds only 10 global RAM records (`TX_RECORD`), is never saved to disk, and resets `gNextTxId` back to `1000` on every restart (violating unique/non-reused Transaction IDs).
4. **Daily Withdrawal Limit Never Resets by Date (`src/tx_engine.asm:225`)**: `dailyWithdrawn` is accumulated in `ACCOUNT` and saved to disk, but there is no `lastTxDate` comparison against `GetLocalTime`. Once a card reaches `100,000`, it remains blocked on future calendar days.
5. **Unsafe Raw Binary Persistence (`src/history_store.asm:276-358`)**: `data\accounts.dat` is a raw 240-byte dump with no magic signature, version number, checksum, backup file, or atomic temp-file write. Truncation or corruption triggers `Acct_ResetDefaults`, and failed mid-write overwrites destroy prior saved data.
6. **Hardcoded Menu Range in Shared Error Message (`src/ui_console.asm:83`)**: `szErrInvalidChoice` prints `(1-8)` even when invoked inside `FastCash` (`0-6`) or `AccountSettings` (`0-4`).
7. **Unbounded Infinite Cash Dispenser (`src/cash_dispenser.asm:101`)**: Withdrawal calculation assumes unlimited notes and dispenses `Rs. 1` coins without checking physical cassette inventory.
8. **Locked Startup Trap (`src/main.asm:694-696`)**: If the default card `#1001` is locked on startup, `CheckPin` returns `STATUS_ERR_LOCKED` and exits the process immediately, preventing the user from pressing `TAB` to switch to an unlocked card or entering the Admin Portal to unlock it (when in interactive mode).
9. **Unauthenticated Factory Reset (`src/main.asm:653`)**: Any logged-in customer can wipe all 5 accounts via `8 -> 4` with zero confirmation or admin verification.
10. **PIN Change UX & Security (`src/auth.asm:452-485`)**: Prompts for new & confirm PIN before validating current PIN, does not check PIN history, and does not record audit logs.

---

## 4. Existing vs. Missing Feature Matrix

| Category | Existing | Missing / To Be Implemented |
| :--- | :--- | :--- |
| **Account Management (5A)** | 5 fixed accounts, card switch | Create customer account, auto-generate unique account#, store name/type, activate/deactivate, delete with auth & confirmation, search by number, search by name, view details, freeze/unfreeze, duplicate check, status flags, field validation |
| **Transaction Management (5B)** | Bal, Deposit, Withdraw, FastCash, Transfer, Receipt, Mini-Stmt | Confirmation screens, cancel before commit, unique persistent `txId`, `date+time`, `balanceBefore+After`, `txStatus`, search by ID/account, full statement, transaction charges (configurable), min balance enforcement (configurable) |
| **Daily Limits (5C)** | Daily withdrawal counter | Daily deposit & transfer limits, max single tx check across all types, real-date automatic reset (`YYYYMMDD`), display all remaining limits, persist usage across restarts, failed tx never consumes limits |
| **ATM Cash Inventory (5D)** | Note breakdown math | Cassette note counts (`5000..1`), inventory-aware dispensing, reject withdrawals > ATM cash, low-cash warning, admin cash replenishment + records, total ATM cash display |
| **Advanced Fund Transfer (5E)** | Basic debit/credit | Pre-confirmation recipient verification screen, transfer limit + fee check, block frozen/inactive accounts, linked sender/receiver tx refs, atomic rollback-safe updates |
| **Advanced Security (6)** | 3-strike lock, masked PIN | Configurable temporary lock duration + expiry check, admin unlock, PIN history (no reuse of last 3 PINs), session inactivity timeout (`GetTickCount`), auto logout & state wipe, re-auth on sensitive ops, suspicious rules + security/audit logs |
| **Cardless Withdrawal (7)** | None | Generate 6-digit temporary OTP, expiry timestamp, max 3 attempts, single-use invalidation, balance & ATM inventory validation, tx + audit record |
| **QR Simulation (8)** | None | Generate unique QR payload (`ATMQR\|...`), ASCII QR visual matrix, parse & validate QR payload, recipient lookup, confirmation, balance/limit/fee check, tx record |
| **Suspicious Detection (9)** | None | Configurable thresholds for rapid withdrawals, large tx, repeated transfers to same recipient, failed PIN spikes; warnings, security events, admin review |
| **Admin Dashboard (10)** | None | Separate configurable Admin auth, 20-item dashboard (accounts CRUD/status/freeze/unlock, tx/suspicious/audit viewers, inventory/replenish/warnings, analytics, report export, authorized system reset) |
| **Audit & Analytics (11-12)** | None | Separate `audit_logs.dat` & `security.dat` (zero PIN/OTP secrets logged), 12+ system analytics metrics (daily & overall) |
| **Statement Export (13)** | None | Customer TXT/CSV statement export with date-range filtering; Admin system report export |
| **UI & Language (14)** | Color TUI, receipt | Welcome portal, English + Roman Urdu toggle across menus/prompts/errors/receipts, confirmation & cancel navigation, session summary, currency formatting |
| **Storage & Recovery (16)** | Raw `accounts.dat` | 6 logical `.dat` stores with 16B `FILE_HEADER` (magic, version, count, checksum), `.tmp` atomic write, `.bak` backup & auto-recovery, v1-to-v2 auto-migration |

---

## 5. Proposed Modular Architecture

All new modules remain 100% 32-bit MASM (`ml.exe` & `uasm64.exe` compatible) using `Irvine32` + Win32 APIs (`Kernel32`/`User32`), included cleanly via `src/main.asm` and registered in `ATM_Simulator.vcxproj`.

```text
include/
  config.inc             # v2 structs (ACCOUNT 104B, TX_RECORD 44B, ATM_INVENTORY, OTP_RECORD, SECURITY_EVENT, AUDIT_RECORD, SYS_CONFIG, FILE_HEADER), bitwise flags, i18n IDs
  strings_i18n.inc       # Dual-language string pairs (English + Roman Urdu) & UI_GetText dispatcher
src/
  main.asm               # Controller, menu dispatch (preserves 1..8, 9 invalid, 0 Digital/Admin Hub), session summary
  validator.asm          # Safe uint, string/name reader, Y/N confirmation, timeout-aware key reader (GetTickCount)
  security.asm           # Bitwise flag checks, PIN history, temp lock expiry, inactivity timeout, suspicious rules, audit & security loggers
  history_store.asm      # 6 versioned/checksummed .dat stores, .tmp atomic write, .bak recovery, v1->v2 migration
  cash_dispenser.asm     # Inventory-aware greedy note dispenser, low-cash detector, cassette replenishment
  tx_engine.asm          # Zero-I/O pure banking logic (Deposit, Withdraw, Transfer, Fee, MinBal, Daily Limits, Date Reset)
  account_manager.asm    # Account CRUD, auto card# generation, search by card/name, freeze/unfreeze/activate/deactivate
  cardless.asm           # Cardless OTP generation, expiry/attempt enforcement, single-use redemption
  qr_engine.asm          # QR payload generator, ASCII QR block renderer, payload parser & payment execution
  analytics.asm          # System & daily analytics aggregator + TXT/CSV statement & system report exporter
  admin.asm              # Admin login & 20-feature Administrator Dashboard
  auth.asm               # Masked PIN keypad, card selector, re-authentication, PIN change with history check
  ui_console.asm         # Multi-color TUI, dual-language frames, receipts, aligned statements, confirmations
```

---

## 6. Development Phases, Complexity & Dependencies

| Phase | Scope | Complexity | Dependencies |
| :--- | :--- | :--- | :--- |
| **Phase 1** | Core architecture, `config.inc` v2 structs, `validator.asm` extensions, `history_store.asm` v1->v2 migration + checksum/atomic/backup storage, fix baseline bugs #1-#10, verify all 17 existing features | High | Baseline (`v1.0-baseline`) |
| **Phase 2** | `security.asm` (bitwise flags, PIN history, temp lock expiry, session inactivity timeout, suspicious rules, audit/security logs), daily limits (`YYYYMMDD` auto-reset) + fees + min balance, inventory-aware `cash_dispenser.asm` + confirmation/cancel flows | High | Phase 1 |
| **Phase 3** | `account_manager.asm` (CRUD, search by ID/name, freeze/unfreeze, activate/deactivate), full transaction history search (by ID/account), full account statement & TXT/CSV export with date range | Medium-High | Phase 1, Phase 2 |
| **Phase 4** | `cardless.asm` (OTP generation, expiry, attempt limit, single-use, cash inventory check) + `qr_engine.asm` (QR payload + ASCII QR matrix + payment flow) | Medium | Phase 1, Phase 2 |
| **Phase 5** | `analytics.asm` (12+ metrics, daily/overall summaries, system report export) + `admin.asm` (Admin auth + 20-feature dashboard) | High | Phase 1–4 |
| **Phase 6** | `strings_i18n.inc` + `ui_console.asm` dual-language (English / Roman Urdu), session summary, currency formatting, UI consistency polish | Medium | Phase 1–5 |
| **Phase 7** | Expanded automated `tests/run_tests.ps1` (Functional, Boundary, Security, File/Migration/Corruption recovery + Regression), `ATM_Simulator.vcxproj` update, README, Proposal, Final Report, Architecture/Flowchart/DFD0&1/UML diagrams, module & test docs | High | Phase 1–6 |
