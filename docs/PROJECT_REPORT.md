# Advanced ATM Banking Management System — Final Project Report
## CS-3110 Computer Organization & Assembly Language (COAL)

**Institution:** Dawood University of Engineering & Technology (DUET), Karachi  
**Department:** Department of Computer Science  
**Instructor:** Ma'am Dinar Khawaja | **Semester:** 5th Semester, Fall 2026  

### Group Members (5)
1. **Muhammad Arham** (`24F-CS-116`) — Card `#1001` (Default PIN `1234`, Starting Balance `PKR 5,000`)
2. **Saad Shamsi** (`24F-CS-148`) — Card `#1002` (Default PIN `4321`, Starting Balance `PKR 12,000`)
3. **Zaryab Naveed** (`24F-CS-106`) — Card `#1003` (Default PIN `5678`, Starting Balance `PKR 8,500`)
4. **Laiba Ayaz** (`24F-CS-132`) — Card `#1004` (Default PIN `2468`, Starting Balance `PKR 15,000`)
5. **Filza Talat** (`24F-CS-133`) — Card `#1005` (Default PIN `1357`, Starting Balance `PKR 9,500`)

---

## 1. Executive Summary

This project upgrades the original 32-bit MASM **ATM Machine Simulator** into a full **Advanced ATM Banking Management System** written purely in **32-bit x86 MASM Assembly** with **Irvine32** and **Win32 APIs** (`Kernel32.Lib`, `User32.Lib`). All 17 baseline features and Proposal Section 9.3/13 requirements are preserved while expanding the architecture to 14 modular assembly files covering account CRUD, versioned atomic persistence with `.bak` recovery and v1-to-v2 migration, inventory-aware cash cassettes, real-date daily limits, cardless OTP and QR transaction simulations, educational security/suspicious activity controls, a 20-feature Administrator Dashboard, banking analytics, TXT/CSV report exports, and **English / Roman Urdu** language switching.

---

## 2. Modular Architecture (14 Source Files)

| Module | File | Responsibility |
| :--- | :--- | :--- |
| **Config & Structs** | `include/config.inc` | `EQU` constants, `ACCT_FLAG_*`/`TX_FLAG_*`/`OTP_FLAG_*` bitmasks, `FILE_HEADER`, v2 `ACCOUNT` (112B), `TX_RECORD` (48B), `ATM_INVENTORY`, `OTP_RECORD`, `SECURITY_EVENT`, `AUDIT_RECORD`, `SYS_CONFIG` |
| **Bilingual Strings** | `include/strings_i18n.inc` | English & Roman Urdu string pairs, `UI_WriteL`, `UI_ToggleLanguage`, `UI_WriteCommaUint` |
| **Input & Timeout** | `src/validator.asm` | `Val_ReadSafeUint` (`MUL`/`ADD` overflow shield), `Val_ReadStringLine`, `Val_ReadConfirmYN`, `GetTickCount` inactivity timeout |
| **Cash Dispenser** | `src/cash_dispenser.asm` | Inventory-aware greedy note allocator (`5000..1`), `Cash_CanDispenseAmount`, `Cash_IsLowCash`, `Cash_ReplenishDenomination` |
| **Storage & Migration** | `src/history_store.asm` | 6 versioned/checksummed `.dat` stores, `.tmp` -> `MoveFileExA` atomic save, `.bak` backup/recovery, v1 240B -> v2 migration, `YYYYMMDD` daily reset |
| **Security & Audit** | `src/security.asm` | Audit logger (no PINs/OTPs), security events, suspicious tx heuristics (large tx, rapid withdrawal, repeated transfer), `Sec_ClearSessionState` |
| **Pure Tx Engine** | `src/tx_engine.asm` | Zero-I/O rules: PIN verification + temp lock expiry, PIN history check, Deposit, Withdraw, Atomic Transfer with fee & min balance |
| **Account Manager** | `src/account_manager.asm` | Create unique accounts, duplicate prevention, case-insensitive name search, freeze/unfreeze, activate/deactivate, admin unlock, delete |
| **Cardless OTP** | `src/cardless.asm` | Local 6-digit OTP generator, expiry timestamp, 3-attempt limit, single-use invalidation, inventory verification |
| **QR Simulation** | `src/qr_engine.asm` | `ATMQR|REF=...|TO=...|AMT=...|CUR=PKR` builder, parser, 9x9 ASCII QR matrix, atomic payment execution |
| **Analytics & Export** | `src/analytics.asm` | 12+ system & daily statistics, Tx ID search, date-range filtered full statements, TXT/CSV export |
| **Authentication** | `src/auth.asm` | Masked `****` keypad, `[TAB]`/`[C]`/`[A]`/`[L]` shortcuts, re-authentication (`Auth_VerifySensitiveOp`), PIN change |
| **Admin Dashboard** | `src/admin.asm` | Separate hashed-passcode Admin auth & 20-feature dashboard (CRUD, controls, logs, inventory, policies, reset) |
| **UI & Controller** | `src/ui_console.asm`, `src/main.asm` | Colored console TUI, confirmations, receipts, per-account Mini-Statement, session summary, menu controller |

---

## 3. File Storage & Recovery Design (`data/`)

| Store | Primary & Backup | Contents |
| :--- | :--- | :--- |
| Accounts | `data\accounts.dat` / `.bak` | Up to 20 `ACCOUNT` v2 structs (migrates 240B v1 to `accounts.v1.bak`) |
| Transactions | `data\transactions.dat` / `.bak` | Persistent 200-record `TX_RECORD` ledger with `YYYYMMDD`/`HHMMSS` |
| ATM Inventory | `data\cash_inventory.dat` / `.bak` | Cassette note counts (`5000..1`), low-cash threshold, replenish totals |
| Security Events | `data\security.dat` / `.bak` | Suspicious/security event log (`MAX_SEC_EVENTS = 100`) |
| Audit Trail | `data\audit_logs.dat` / `.bak` | Immutable-style operation log (`MAX_AUDIT_RECORDS = 200`, zero secrets) |
| System Config | `data\sys_config.dat` / `.bak` | Limits, fees, min balance, lock/timeout/OTP durations, `nextTxId`, language, admin hash |

Every file uses a 16-byte `FILE_HEADER` (`magic`, `version=2`, `recordCount`, XOR/ROL `checksum`), atomic `.tmp` replacement, and automatic `.bak` recovery on corruption.

---

## 4. Educational Security Controls & Limitations

- All security mechanisms (PIN history, OTP generation, hashed educational admin passcode, suspicious transaction thresholds, inactivity timeout) are **educational simulation controls** demonstrating low-level Assembly systems programming—not production PCI-DSS or cryptographic banking controls.
- Cardless OTP and QR transactions run locally without telecom SMS gateways, cameras, or network servers.
- Urdu mode uses **Roman Urdu** for reliable ASCII rendering across standard Windows `conhost.exe` environments.

---

## 5. Additional Documentation

- Pre-Implementation Audit & Plan: [docs/AUDIT_AND_PLAN.md](AUDIT_AND_PLAN.md)
- Updated Project Proposal: [docs/PROJECT_PROPOSAL.md](PROJECT_PROPOSAL.md)
- Architecture, Flowcharts, DFDs (Level 0 & 1) & UML Diagrams: [docs/SYSTEM_DIAGRAMS.md](SYSTEM_DIAGRAMS.md)
- Module-Wise Reference & Verification Matrix: [docs/MODULE_AND_TESTING_GUIDE.md](MODULE_AND_TESTING_GUIDE.md)
