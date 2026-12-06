# ATM Machine Simulator — Final Project Report & System Specification

**Institution:** Dawood University of Engineering & Technology (DUET), Karachi  
**Department:** Department of Computer Science  
**Course:** Computer Organization and Assembly Language (COAL), `CS-3110`  
**Instructor:** Ma'am Dinar Khawaja  
**Semester / Session:** 5th Semester, Fall 2026  

### Group Members (5)
1. **Muhammad Arham** (`24F-CS-116`) — Card `#1001` (Default PIN `1234`, Starting Balance `PKR 5,000`)
2. **Saad Shamsi** (`24F-CS-148`) — Card `#1002` (Default PIN `4321`, Starting Balance `PKR 12,000`)
3. **Zaryab Naveed** (`24F-CS-106`) — Card `#1003` (Default PIN `5678`, Starting Balance `PKR 8,500`)
4. **Laiba Ayaz** (`24F-CS-132`) — Card `#1004` (Default PIN `2468`, Starting Balance `PKR 15,000`)
5. **Filza Talat** (`24F-CS-133`) — Card `#1005` (Default PIN `1357`, Starting Balance `PKR 9,500`)

---

## 1. Abstract & Project Evolution

This project implements an **Advanced Modular ATM Machine Simulator** in **32-bit x86 MASM Assembly** using the **Irvine32** library and Win32 API. While preserving 100% compatibility with the initial project proposal (default Card `#1001` with PIN `1234`, starting balance `5000`, 3-attempt lock, Carry-flag validation, and strict logic/UI separation), the final implementation upgrades the system from a single-account transient prototype into a multi-module banking terminal featuring:

- **Five-Account `ACCOUNT` Struct Table (`1001..1005`)** with `TAB` card switching and inter-account fund transfers.
- **Hardware-Style Masked PIN Keypad (`****`)** with `Backspace` erase, `Escape` clear, and persistent 3-attempt lock when Disk Sync is enabled.
- **Pure Logic Banking Engine (`src/tx_engine.asm`)** containing zero console I/O calls, enabling future reuse under a Windows GUI.
- **Carry-Flag (`CF`) & `MUL` Overflow Numeric Shield (`src/validator.asm`)** rejecting non-numeric, empty, mixed alphanumeric (`"123abc"`), and 32-bit overflow entries.
- **Smart Currency Note Dispenser (`src/cash_dispenser.asm`)** using 32-bit unsigned division (`DIV`) to calculate optimal denominations (`Rs. 5000, 1000, 500, 100, 50, 10, 1`).
- **Circular Mini-Statement Ring Buffer & Binary File Persistence (`src/history_store.asm`)** supporting last-10 transaction history, live `GetLocalTime` thermal receipts, and disk storage in `data\accounts.dat`.

---

## 2. Scope & Feature Summary

### Included in Final Build
- **Authentication & Security:** 4-digit masked PIN (`****`), up to 3 attempts, card lock enforcement (transient in Session Mode; **persistent across program restarts** when `DiskSync` is enabled via `8 -> 3`), and authenticated PIN Change (`1000..9999`).
- **Core Transactions (Proposal 1–4):** Balance Inquiry (plus remaining daily withdrawal quota), Cash Deposit (max `500,000` per tx, max `10,000,000` balance ceiling), Cash Withdrawal (with `CMP`-before-`SUB` safeguard and `100,000` daily limit), and Clean Exit.
- **Extended Banking Features (Options 5–8):**
  - `[5] Fast Cash`: Indexed DWORD lookup table (`500`, `1000`, `2000`, `5000`, `10000`, `25000`).
  - `[6] Fund Transfer`: Atomic debit/credit across any two cards in `1001..1005` with self-transfer and ceiling protection.
  - `[7] Mini-Statement & Receipt`: Chronological traversal of the 10-entry circular `TX_RECORD` buffer plus formatted receipt.
  - `[8] Account, PIN & Disk Settings`: Change PIN, Switch Card, Save/Sync to `data\accounts.dat`, and Factory Reset.

### Not Included (Future Work)
- Physical ATM hardware integration (magnetic card reader, physical cash cassette).
- Networked multi-terminal database server and encrypted/hashed PIN storage.
- Native Win32 graphical window layer (prepared for via pure `src/tx_engine.asm` separation).

---

## 3. Modular Architecture

| Module | Path | Responsibility | Key COAL / x86 Concepts |
| :--- | :--- | :--- | :--- |
| **Config & Structs** | `include/config.inc` | `EQU` constants, status return codes, `ACCOUNT`, `TX_RECORD`, `NOTE_BREAKDOWN` structs | Symbolic constants, `STRUCT` memory alignment |
| **Input Validator** | `src/validator.asm` | Strict ASCII-to-uint32 parser & non-flushing console key reader (`ReadConsoleInput`) | `MUL` overflow (`EDX != 0`), `ADD` Carry Flag (`JC`), `STC`/`CLC` |
| **Cash Dispenser** | `src/cash_dispenser.asm` | Optimal currency denomination calculator | Unsigned 32-bit `DIV` (`EDX:EAX / EBX`), quotient/remainder |
| **History & Storage** | `src/history_store.asm` | 5-account array, 10-slot ring buffer, binary file load/save (`accounts.dat`) | Scaled struct indexing, circular modulo wrap, Irvine32 file APIs |
| **Pure Tx Engine** | `src/tx_engine.asm` | Zero-I/O verification, deposit, withdraw, transfer, PIN update | `CMP`/`JE`/`JA`/`JB`, `ADD`/`SUB`, `PUSH`/`POP`, `EAX` status codes |
| **Console TUI** | `src/ui_console.asm` | Multi-color screens, animated progress bar, `GetLocalTime` receipt, statement table | `SetTextColor`, `Clrscr`, `Delay`, Win32 `SYSTEMTIME` |
| **Auth Module** | `src/auth.asm` | Masked `****` keypad (`08h`/`1Bh`/`09h`), card selector, 3-strike flow, PIN change | Character-level console I/O, ASCII manipulation, stack preservation |
| **Main Controller** | `src/main.asm` | Entry point, menu dispatch loop, Proposal 9.3 procedures | `CALL`/`RET` modular orchestration, indexed lookup tables |

---

## 4. Data Structures & Memory Organization (`include/config.inc`)

- **`ACCOUNT` Struct (48 bytes per record × 5 = 240 bytes):**
  - `cardNumber` (`DWORD`), `pin` (`DWORD`), `balance` (`DWORD`), `dailyWithdrawn` (`DWORD`), `failedAttempts` (`DWORD`), `isLocked` (`DWORD`), `holderName` (`BYTE 24 DUP(0)`).
- **`TX_RECORD` Struct (20 bytes per record × 10 = 200 bytes):**
  - `txId` (`DWORD`), `cardNumber` (`DWORD`), `txType` (`DWORD`), `amount` (`DWORD`), `balanceAfter` (`DWORD`).
- **`NOTE_BREAKDOWN` Struct (28 bytes):**
  - Counts for `5000`, `1000`, `500`, `100`, `50`, `10`, and `1`.

---

## 5. Persistence & Card-Lock Security Model

1. **Session Mode (Default when `data\accounts.dat` does not exist):**
   - Starts at factory defaults (Card `#1001`, PIN `1234`, Balance `PKR 5,000`).
   - Three wrong PINs lock the card and terminate the session; restarting begins a fresh session (matching Proposal Section 13 & 14).
2. **DiskSync Mode (`Settings -> [3] Save Balances & PINs to Disk`):**
   - Writes the 240-byte `gAccounts` table to `data\accounts.dat` and enables automatic syncing (`gAutoSaveEnabled = 1`).
   - Subsequent transactions, PIN changes, failed PIN attempts, and **3-attempt card locks (`isLocked = 1`)** are flushed immediately to `data\accounts.dat`.
   - On restart, `Hist_LoadAccountsFromFile` restores balances, PINs, `failedAttempts`, and `isLocked` intact — making the 3-attempt lock **persistent across restarts** until reset via Factory Reset (`8 -> 4`) or deletion of `data\accounts.dat`.

---

## 6. Automated Verification Matrix (`tests/run_tests.ps1`)

Running `powershell -NoProfile -ExecutionPolicy Bypass -File tests\run_tests.ps1` dynamically locates `build\atm.exe` relative to the repository root and automatically asserts all 4 suites:

| Suite | Coverage | Verified Assertions |
| :--- | :--- | :--- |
| **Suite A** | Proposal TC1–TC2, TC4–TC11 + Masked PIN + Mini-Statement | Wrong PIN countdown, Backspace `****`, Login `1234`, Bal `5000`, Deposit `+1000 -> 6000`, Withdraw `-2000 -> 4000` (`2 x Rs. 1000`), Insufficient `9000` rejected, Choice `9` rejected, `"abc"` rejected, `0` rejected, Exact `4000 -> 0`, Mini-Statement display, Clean exit |
| **Suite B** | Proposal TC3 (3-Strike Lock) | `1111` (2 left), `2222` (1 left), `3333` (`Card locked!` + immediate program exit) |
| **Suite C** | Extended Banking | Fast Cash `PKR 500` (`1 x Rs. 500`), Fund Transfer `1500` (`#1001 -> #1002`), Disk Save (`accounts.dat`), Switch Card to `#1002` & verify `PKR 13500` |
| **Suite D** | Restart Persistence & Permanent Lock | Restart preserves `[DiskSync: ON]` and `#1001` balance `PKR 3000`; locking `#1001` persists across subsequent restarts (`Card locked!` on startup) |
