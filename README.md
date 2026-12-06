# ATM Machine Simulator — Advanced Modular Edition (32-bit MASM + Irvine32)

**Dawood University of Engineering & Technology (DUET), Karachi**  
**Department of Computer Science**  
**Course:** Computer Organization and Assembly Language (COAL), `CS-3110`  
**Instructor:** Ma'am Dinar Khawaja | **Semester:** 5th Semester, Fall 2026

### Group Members & Pre-Loaded Demo Accounts

| Card # | Account Holder | Roll No | Default PIN | Starting Balance | Suggested Viva Module |
| :---: | :--- | :---: | :---: | :---: | :--- |
| **`1001`** *(Default)* | **Muhammad Arham** | `24F-CS-116` | **`1234`** | **`PKR 5,000`** | `src/main.asm` & `src/ui_console.asm` |
| **`1002`** | **Saad Shamsi** | `24F-CS-148` | `4321` | `PKR 12,000` | `src/validator.asm` |
| **`1003`** | **Zaryab Naveed** | `24F-CS-106` | `5678` | `PKR 8,500` | `src/auth.asm` |
| **`1004`** | **Laiba Ayaz** | `24F-CS-132` | `2468` | `PKR 15,000` | `src/tx_engine.asm` |
| **`1005`** | **Filza Talat** | `24F-CS-133` | `1357` | `PKR 9,500` | `src/cash_dispenser.asm` & `src/history_store.asm` |

---

## Quick Build & Run

### Option 1: Visual Studio (Recommended on Lab PCs)
1. Double-click `ATM_Simulator.sln`.
2. Ensure platform at the top toolbar is **`x86` (`Win32`)**.
3. Press **`Ctrl + F5`** (Start Without Debugging) — `Irvine32`, `include`, and all 7 modules are pre-configured.

### Option 2: Command Line / VS Code
```bat
:: Build only (outputs build\atm.exe)
build.bat

:: Build and run immediately
build.bat run
```
> `build.bat` auto-detects **Microsoft MASM (`ml.exe` + `link.exe`)** via `PATH` or `vswhere.exe`, and falls back to the bundled MASM-compatible **`UASM` + `JWlink`** toolchain in `tools\` when Visual Studio is absent.

### Option 3: Run Automated Test Suite (Portable, Self-Asserting)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run_tests.ps1
```
- Resolves paths dynamically relative to the extracted folder (no hardcoded drive letters).
- Executes and asserts **Suites A, B, C, and D** (all 11 proposal test cases, masked PIN, note breakdown, fund transfer, disk persistence, and persistent 3-strike card lock across restarts).

---

## Documentation & Folder Structure

See [docs/PROJECT_REPORT.md](docs/PROJECT_REPORT.md) for the updated system specification, memory layout, persistence/locking model, and full test matrix.

```text
├── ATM_Simulator.sln          # Visual Studio solution (Win32)
├── ATM_Simulator.vcxproj      # Pre-configured MASM + Irvine32 project
├── build.bat                  # One-command build & run script
├── docs\
│   └── PROJECT_REPORT.md      # Updated specification matching 5-account implementation
├── include\
│   └── config.inc             # EQU constants, status codes, ACCOUNT/TX_RECORD STRUCTs
├── src\
│   ├── main.asm               # Session controller & Proposal 9.3 standard procedures
│   ├── ui_console.asm         # Multi-color ATM TUI, live timestamp receipt & statement
│   ├── validator.asm          # Carry-Flag (CF) safe numeric parser & overflow shield
│   ├── auth.asm               # Hardware-style **** masked PIN pad, TAB card switcher
│   ├── tx_engine.asm          # Pure banking & PIN logic (Zero I/O — GUI-ready!)
│   ├── cash_dispenser.asm     # DIV-based currency denomination breakdown engine
│   └── history_store.asm      # 10-slot circular Mini-Statement & data\accounts.dat I/O
└── tests\
    └── run_tests.ps1          # Portable Win32 console verification & assertion suite
```
