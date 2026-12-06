# System Architecture, Flowcharts, DFDs & UML Diagrams
## Advanced ATM Banking Management System (32-bit MASM + Irvine32)

---

## 1. System Architecture Diagram

```mermaid
flowchart TB
    subgraph UI["Presentation & I/O Layer (Windows Console)"]
        UI_CON["src/ui_console.asm\n(Banners, Menus, Tables, Receipts)"]
        I18N["include/strings_i18n.inc\n(English & Roman Urdu Strings)"]
        AUTH["src/auth.asm\n(Masked PIN Pad, Card Switch, Re-Auth)"]
        ADM_UI["src/admin.asm\n(Admin Login & 20-Feature Dashboard)"]
    end

    subgraph CTRL["Application Controllers"]
        MAIN["src/main.asm\n(Session Loop, Deposit, Withdraw, FastCash, Transfer, Hub)"]
        VAL["src/validator.asm\n(Safe Uint, String, Y/N, Inactivity Timeout)"]
    end

    subgraph CORE["Pure Business Logic & Security Engines"]
        TX["src/tx_engine.asm\n(Zero-I/O Banking Rules, Fees, MinBal)"]
        ACCT["src/account_manager.asm\n(CRUD, Search, Freeze, Status Flags)"]
        SEC["src/security.asm\n(Bitwise Flags, PIN History, Audit, Suspicious Rules)"]
        CASH["src/cash_dispenser.asm\n(Inventory-Aware Note Breakdown & Cassettes)"]
        CL["src/cardless.asm\n(OTP Gen, Expiry, 3-Try Redeem)"]
        QR["src/qr_engine.asm\n(ATMQR Payload Builder, Parser, ASCII Matrix)"]
        AN["src/analytics.asm\n(12+ Metrics, Tx Search, TXT/CSV Export)"]
    end

    subgraph DATA["Persistence & Recovery Layer (data/)"]
        HIST["src/history_store.asm\n(16B FILE_HEADER, XOR/ROL Checksum, .tmp->.dat, .bak, v1 Migration)"]
        FILES[("accounts.dat / .bak\ntransactions.dat / .bak\ncash_inventory.dat / .bak\nsecurity.dat / .bak\naudit_logs.dat / .bak\nsys_config.dat / .bak")]
    end

    MAIN --> UI_CON
    MAIN --> AUTH
    MAIN --> VAL
    MAIN --> ADM_UI
    UI_CON --> I18N
    MAIN --> TX
    MAIN --> ACCT
    MAIN --> CL
    MAIN --> QR
    MAIN --> AN
    ADM_UI --> ACCT
    ADM_UI --> CASH
    ADM_UI --> AN
    ADM_UI --> SEC
    TX --> CASH
    TX --> SEC
    TX --> HIST
    CL --> CASH
    CL --> SEC
    CL --> HIST
    QR --> SEC
    QR --> HIST
    HIST --> FILES
```

---

## 2. Main Transaction & Security Flowchart

```mermaid
flowchart TD
    START([Start: UI_InitConsole + Load Stores]) --> MIG{v1 / Corrupt Check}
    MIG -->|v1 240B| MIGRATE[Migrate v1 -> v2 + Backup v1]
    MIG -->|Primary Corrupt| BAKREC[Recover from .bak]
    MIG -->|Clean / New| AUTH[CheckPin Terminal\nTAB:Switch | C:OTP | A:Admin | L:Lang]
    MIGRATE --> AUTH
    BAKREC --> AUTH

    AUTH -->|3 Wrong PINs| LOCK[Set ACCT_FLAG_LOCKED + Temp Expiry\nLog SEC_EVT_FAILED_PIN_LOCK]
    LOCK --> EXIT([Exit Cleanly])
    AUTH -->|Admin 'A'| ADMIN[Admin_LoginAndDashboard]
    ADMIN --> AUTH
    AUTH -->|Cardless 'C'| CLRED[Cardless_UI_RedeemFlow]
    CLRED --> AUTH
    AUTH -->|Valid PIN| MENU[Main Menu 1..8, 0]

    MENU -->|Timeout| TMO[Log Timeout + Clear Session]
    TMO --> AUTH
    MENU -->|1..3,5,6| VALID[Validate Input + Limits + Status Flags]
    VALID -->|Error| ERR[Show Error & Unchanged Balance]
    ERR --> MENU
    VALID -->|Valid| CFM{Confirm Y/N?}
    CFM -->|N| CANCEL[Cancel Safely - No State Change]
    CANCEL --> MENU
    CFM -->|Y| EXEC[Atomic Update + Inventory + Suspicious Check\n+ Audit + Receipt + AutoSave]
    EXEC --> MENU
    MENU -->|0| HUB[Digital Banking, Statements & Admin Hub]
    HUB --> MENU
    MENU -->|4| SUMMARY[Session Summary + Clear Auth State]
    SUMMARY --> EXIT
```

---

## 3. Data Flow Diagram — Level 0 (Context Diagram)

```mermaid
flowchart LR
    CUST([Customer]) -->|Card#, PIN, Tx Amount, OTP, QR Payload| SYS["Advanced ATM Banking\nManagement System\n(32-bit MASM)"]
    SYS -->|Balances, Receipts, Notes, Statements, TXT/CSV Exports| CUST

    ADMIN([Bank Administrator]) -->|Admin ID, Passcode, Account Controls, Replenishment, Policies| SYS
    SYS -->|Account Lists, Analytics, Audit/Security Logs, System Reports| ADMIN

    SYS <-->|Read/Write Versioned .dat & .bak Files| STORE[(Local File Storage\ndata/*.dat)]
```

---

## 4. Data Flow Diagram — Level 1

```mermaid
flowchart TB
    CUST([Customer])
    ADMIN([Administrator])

    P1["1.0 Authentication &\nSession Security"]
    P2["2.0 Core & Digital Tx\nProcessing (Cash/TF/OTP/QR)"]
    P3["3.0 Account Lifecycle\nManagement"]
    P4["4.0 ATM Cash Inventory\nManagement"]
    P5["5.0 Analytics, Audit &\nReport Export"]

    D1[(D1: Accounts Store)]
    D2[(D2: Transactions Ledger)]
    D3[(D3: Cash Inventory)]
    D4[(D4: Security & Audit Logs)]
    D5[(D5: System Config)]

    CUST -->|PIN / Card Switch| P1
    P1 <-->|Read/Update Lock & Flags| D1
    P1 -->|Login Audit & Lock Events| D4
    P1 -->|Authenticated Session| P2

    CUST -->|Deposit/Withdraw/Transfer/OTP/QR| P2
    P2 <-->|Validate & Update Balances/Limits| D1
    P2 -->|Append TX_RECORD| D2
    P2 <-->|Check & Deduct Notes| D3
    P2 -->|Audit & Suspicious Events| D4
    P2 <-->|Read Limits, Fees, Next IDs| D5

    ADMIN -->|Create/Freeze/Unlock/Delete| P3
    P3 <-->|Update Accounts| D1
    P3 -->|Account Audit Events| D4

    ADMIN -->|Replenish Cassettes| P4
    P4 <-->|Update Note Counts| D3
    P4 -->|Replenish Audit| D4

    CUST -->|Statement / Export Request| P5
    ADMIN -->|Analytics / Report Request| P5
    P5 <--|Read Accounts| D1
    P5 <--|Read Transactions| D2
    P5 <--|Read Cash Totals| D3
    P5 <--|Read Events/Logs| D4
```

---

## 5. UML Use Case Diagram

```mermaid
flowchart LR
    CUST((Customer))
    ADMIN((Administrator))

    subgraph ATM["Advanced ATM Banking Management System"]
        UC1([Authenticate via Masked PIN / Switch Card])
        UC2([Balance Inquiry & Daily Limits])
        UC3([Cash Deposit / Withdrawal / Fast Cash])
        UC4([Inter-Account Fund Transfer])
        UC5([Cardless OTP Generate & Redeem])
        UC6([QR Receive Payload & QR Pay])
        UC7([Mini-Statement, Full Statement & TXT/CSV Export])
        UC8([Change PIN & Self-Freeze Card])
        UC9([Switch Language: EN / Roman Urdu])
        UC10([Admin Login & Policy Config])
        UC11([Manage Accounts: Create/Search/Freeze/Unlock/Delete])
        UC12([View & Replenish ATM Cash Inventory])
        UC13([Review Suspicious Events & Audit Logs])
        UC14([View Analytics & Export System Reports])
        UC15([Authorized System Reset])
    end

    CUST --- UC1
    CUST --- UC2
    CUST --- UC3
    CUST --- UC4
    CUST --- UC5
    CUST --- UC6
    CUST --- UC7
    CUST --- UC8
    CUST --- UC9

    ADMIN --- UC10
    ADMIN --- UC11
    ADMIN --- UC12
    ADMIN --- UC13
    ADMIN --- UC14
    ADMIN --- UC15
```

---

## 6. UML Activity Diagram (Fund Transfer & QR Payment Flow)

```mermaid
flowchart TD
    A([Start Transfer / QR Payment]) --> B[Read Recipient Card / Parse ATMQR Payload]
    B --> C{Recipient Exists & Active & Not Frozen/Locked?}
    C -->|No| ERR1[Return STATUS_ERR_ACCT_NOT_FND / FROZEN / LOCKED]
    ERR1 --> Z([End - Balances Untouched])
    C -->|Yes| D[Display Verified Recipient Name, Amount, Fee & Total Debit]
    D --> E{User Confirms Y/N?}
    E -->|No| ERR2[Return STATUS_ERR_CANCELLED]
    ERR2 --> Z
    E -->|Yes| F{Daily Transfer Limit & Balance + Fee >= MinBal & Recip Ceiling OK?}
    F -->|No| ERR3[Log OP_TX_FAILED & Return Error]
    ERR3 --> Z
    F -->|Yes| G[Atomic Debit Sender & Credit Receiver]
    G --> H[Evaluate Suspicious Heuristics & Update LastTxEpoch]
    H --> I[Record Linked TRANSFER_OUT & TRANSFER_IN / QR Records]
    I --> J[Log OP_TX_SUCCESS Audit & AutoSave .dat/.bak]
    J --> K[Print Thermal Receipt]
    K --> Z2([End - Success])
```
