# Project Proposal (Updated): Advanced ATM Banking Management System
## CS-3110 Computer Organization & Assembly Language (COAL) — Fall 2026

**Institution:** Dawood University of Engineering & Technology (DUET), Karachi  
**Department:** Department of Computer Science  
**Instructor:** Ma'am Dinar Khawaja  
**Group Members:**
1. Muhammad Arham (`24F-CS-116`)
2. Saad Shamsi (`24F-CS-148`)
3. Zaryab Naveed (`24F-CS-106`)
4. Laiba Ayaz (`24F-CS-132`)
5. Filza Talat (`24F-CS-133`)

---

## 1. Problem Statement & Motivation

Conventional introductory Assembly Language ATM programs are typically single-account, single-file prototypes with volatile memory balances, minimal input checking, and no administrative or security intelligence. Upgrading our baseline 32-bit MASM ATM Machine Simulator into a full **ATM Banking Management System** demonstrates how low-level x86 Assembly (`Irvine32` + Win32 APIs) can power a modular, fault-tolerant, multi-account financial terminal with persistent checksummed storage, role separation, security heuristics, and dual-language support.

---

## 2. Objectives

1. **Preserve 100% Baseline Compatibility:** Maintain all 17 original ATM Simulator features (`#1001` default card, PIN `1234`, `PKR 5,000` starting balance, masked `****` PIN pad, 3-strike lock, Carry-flag validation, note breakdown, Fast Cash, Fund Transfer, Mini-Statement, Thermal Receipt, and DiskSync).
2. **Modular 32-Bit MASM Architecture:** Expand the codebase across clean, single-responsibility `.asm`/`.inc` modules with strict register preservation and logic/UI separation.
3. **Enterprise-Style Banking Workflows (Educational Simulation):**
   - Full Customer Account Lifecycle Management (Create, Search by ID/Name, Activate/Deactivate, Freeze/Unfreeze, Admin Unlock, Delete).
   - Multi-Rule Daily Limits (`YYYYMMDD` real-date automatic reset), configurable Transfer/QR Fees, Minimum Balance enforcement, and Pre-Transaction Confirmation & Cancellation.
   - Inventory-Aware ATM Cash Cassette Management with low-cash warnings and Admin replenishment.
   - Cardless Withdrawal Simulation (6-digit temporary OTP with expiry & attempt limits) and QR Transaction Simulation (textual `ATMQR|...` payload + ASCII matrix).
   - Educational Security & Suspicious Activity Engine (PIN history, session inactivity timeout, temporary lock duration, rapid withdrawal/large tx/repeated transfer heuristics, audit trail).
   - Separate Administrator Dashboard (20 administrative operations + analytics + TXT/CSV report export).
   - Bilingual Console Interface (**English** & **Roman Urdu**).
   - Versioned, Checksummed Persistence (`FILE_HEADER` + atomic `.tmp` replacement + `.bak` recovery + safe v1-to-v2 migration).

---

## 3. Technology Stack & Constraints

- **Language:** 32-bit x86 Assembly (MASM syntax)
- **Assembler / Linker:** Microsoft Macro Assembler (`ml.exe` + `link.exe`) with portable `UASM v2.57` + `JWlink v2.0` fallback
- **Libraries:** `Irvine32.lib`, `Kernel32.Lib`, `User32.Lib`
- **Platform:** Windows (`x86` / `Win32` Console)
- **Verification:** PowerShell Win32 Console Driver (`tests/run_tests.ps1`)

---

## 4. Educational Scope & Limitations

- All security controls (PIN history, OTP generation, suspicious heuristics, admin passcode hashing) are **educational simulation controls** demonstrating Assembly engineering principles, not production-grade cryptographic or PCI-DSS banking infrastructure.
- Cardless OTP and QR transactions operate locally on-device without telecom SMS gateways, camera hardware, or networked payment rails.
- Urdu language support uses **Roman Urdu** so text renders reliably without glyph corruption on standard Windows `conhost.exe` codepages.
