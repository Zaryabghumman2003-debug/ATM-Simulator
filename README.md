# Advanced ATM Banking Management System (32-bit MASM + Irvine32)

**Dawood University of Engineering & Technology (DUET), Karachi**  
**Department of Computer Science**  
**Course:** Computer Organization and Assembly Language (COAL), `CS-3110`  
**Instructor:** Ma'am Dinar Khawaja | **Semester:** 5th Semester, Fall 2026

---

## Pre-Loaded Demo Accounts & Educational Admin Access

| Card # | Account Holder | Roll No | Default PIN | Starting Balance |
| :---: | :--- | :---: | :---: | :---: |
| **`1001`** *(Default)* | **Muhammad Arham** | `24F-CS-116` | **`1234`** | **`PKR 5,000`** |
| **`1002`** | **Saad Shamsi** | `24F-CS-148` | `4321` | `PKR 12,000` |
| **`1003`** | **Zaryab Naveed** | `24F-CS-106` | `5678` | `PKR 8,500` |
| **`1004`** | **Laiba Ayaz** | `24F-CS-132` | `2468` | `PKR 15,000` |
| **`1005`** | **Filza Talat** | `24F-CS-133` | `1357` | `PKR 9,500` |

- **Educational Administrator Portal:** Press **`A`** at the Welcome/PIN Terminal (or select `0 -> 5` in the Main Menu). Default educational demo credentials: ID **`9999`**, Passcode **`24680`** (stored hashed in `sys_config.dat` and changeable inside Admin Policy Settings `12 -> 9`).
- **Dual Language:** Press **`L`** at the Welcome/PIN Terminal or `8 -> 5` in Settings to toggle between **English** and **Roman Urdu**.

---

## Key Capabilities

- **Core ATM Banking (All 17 Original Features Preserved):** Masked `****` PIN pad (`Backspace`/`ESC`), 3-strike card lock (with configurable temp lock expiry), Balance Inquiry + remaining daily limits, Deposit, Withdraw, Fast Cash, Atomic Inter-Account Transfer, Per-Account Mini-Statement (last 10), Thermal Receipt (`GetLocalTime`), PIN Change (with 3-PIN reuse prevention), Card Switch (`TAB`), Note Breakdown (`DIV`), and Persistent DiskSync.
- **Digital Banking & Statements:** Local Cardless Withdrawal OTP simulation (6-digit OTP, expiry, 3-attempt limit, single-use), QR Transaction simulation (`ATMQR|...` payload + ASCII matrix), Full Account Statement, Transaction Search by Reference ID, and Date-Range Filtered **TXT/CSV Export**.
- **Account Management & ATM Inventory:** Create unique accounts (`1006+`), case-insensitive name search, freeze/unfreeze, activate/deactivate, admin unlock, delete with confirmation, inventory-aware cash cassettes, low-cash warnings, and admin replenishment.
- **Security, Analytics & Resilient Storage:** Inactivity session timeout (`GetTickCount`), suspicious activity rules (large tx, rapid withdrawals, repeated transfers), separate `audit_logs.dat` & `security.dat` (zero PINs/OTPs logged), 12+ system analytics metrics, 16-byte `FILE_HEADER` checksums, `.tmp` atomic replacement, `.bak` auto-recovery, and safe legacy v1 (240B) -> v2 migration.

---

## Quick Build & Run

### Option 1: Visual Studio (Recommended on Lab PCs)
1. Double-click `ATM_Simulator.sln`.
2. Ensure platform at the top toolbar is **`x86` (`Win32`)**.
3. Press **`Ctrl + F5`** (Start Without Debugging) — `Irvine32`, `include`, and all 14 source files are pre-configured.

### Option 2: Command Line / VS Code
```bat
:: Build only (outputs build\atm.exe)
build.bat

:: Build and run immediately
build.bat run
```
> `build.bat` auto-detects **Microsoft MASM (`ml.exe` + `link.exe`)** via `PATH` or `vswhere.exe`, and falls back to the bundled MASM-compatible **`UASM` + `JWlink`** toolchain in `tools\` when Visual Studio is absent.

### Option 3: Run Automated Verification Suite (64 Assertions Across Suites A–G)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run_tests.ps1
```
- Dynamically locates `build\atm.exe` relative to the project root.
- Runs and asserts **Suites A–G**: all 11 proposal test cases, confirmation/cancel flows, persistent 3-strike lock, Admin CRUD/freeze/fees/min-balance/replenishment/analytics, Cardless OTP, QR payments, TXT/CSV exports, Roman Urdu toggle, suspicious activity detection, session timeout, temp lock expiry, `.bak` corruption recovery, and v1-to-v2 migration.

---

## Documentation & Project Structure

- [docs/PROJECT_REPORT.md](docs/PROJECT_REPORT.md) — Complete final project report
- [docs/PROJECT_PROPOSAL.md](docs/PROJECT_PROPOSAL.md) — Updated project proposal
- [docs/AUDIT_AND_PLAN.md](docs/AUDIT_AND_PLAN.md) — Baseline audit, bug inventory & upgrade plan
- [docs/SYSTEM_DIAGRAMS.md](docs/SYSTEM_DIAGRAMS.md) — Architecture, Flowchart, DFD Level 0 & 1, UML Use Case & Activity diagrams
- [docs/MODULE_AND_TESTING_GUIDE.md](docs/MODULE_AND_TESTING_GUIDE.md) — Module-wise reference & test matrix

```text
├── ATM_Simulator.sln
├── ATM_Simulator.vcxproj
├── build.bat
├── include\
│   ├── config.inc               # v2 structs, bitwise flags, status codes, limits
│   └── strings_i18n.inc         # English & Roman Urdu dual-language engine
├── src\
│   ├── main.asm                 # Session controller, menus & Digital/Admin Hub
│   ├── auth.asm                 # Masked PIN pad, shortcuts, card switch, re-auth
│   ├── validator.asm            # Overflow-safe uint, string, Y/N & timeout monitor
│   ├── tx_engine.asm            # Zero-I/O pure banking logic & limits
│   ├── account_manager.asm      # Account CRUD, search & status controls
│   ├── cash_dispenser.asm       # Inventory-aware note dispenser & cassettes
│   ├── history_store.asm        # Versioned/checksummed .dat/.bak & v1 migration
│   ├── security.asm             # Audit logger, suspicious rules & session wipe
│   ├── cardless.asm             # Cardless OTP simulation engine & UI
│   ├── qr_engine.asm            # Textual QR payload, ASCII matrix & QR pay
│   ├── analytics.asm            # 12+ metrics, Tx search & TXT/CSV exporter
│   ├── admin.asm                # Admin authentication & 20-feature dashboard
│   └── ui_console.asm           # Console TUI, thermal receipts & Mini-Statement
└── tests\
    └── run_tests.ps1            # Portable Win32 console test suite (64 checks)
```
