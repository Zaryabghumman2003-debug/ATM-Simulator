; =============================================================================
; File:        include/config.inc
; Project:     Advanced ATM Banking Management System (32-bit MASM + Irvine32)
; Course:      CS-3110 Computer Organization & Assembly Language (COAL)
; University:  Dawood University of Engineering & Technology (DUET), Karachi
; Description: Shared symbolic constants (EQU), bitwise flags, versioned file
;              headers, data structures (STRUCT), and engine status codes.
; =============================================================================

IFNDEF CONFIG_INC_GUARD
CONFIG_INC_GUARD EQU 1

; -----------------------------------------------------------------------------
; System & Security Constants
; -----------------------------------------------------------------------------
MAX_PIN_ATTEMPTS            EQU 3           ; Lock card after 3 wrong PIN entries
MIN_PIN_VALUE               EQU 1000        ; 4-digit PIN lower bound
MAX_PIN_VALUE               EQU 9999        ; 4-digit PIN upper bound
PIN_HISTORY_LEN             EQU 3           ; Prevent reuse of last 3 PINs

DEFAULT_ACCOUNT_COUNT       EQU 5           ; 5 pre-configured accounts
ACCOUNT_COUNT               EQU 5           ; Legacy alias for compatibility
MAX_ACCOUNTS                EQU 20          ; Dynamic table capacity
NAME_MAX_LEN                EQU 28          ; Customer name buffer size
ACCT_TYPE_LEN               EQU 12          ; "Savings" / "Current"

; Account Status Bitwise Flags (Demonstrates AND, OR, TEST, XOR)
ACCT_FLAG_ACTIVE            EQU 00000001h   ; Bit 0: 1 = Active, 0 = Deactivated
ACCT_FLAG_FROZEN            EQU 00000002h   ; Bit 1: 1 = Frozen by admin/user
ACCT_FLAG_LOCKED            EQU 00000004h   ; Bit 2: 1 = Locked by failed PINs
ACCT_FLAG_REVIEW            EQU 00000008h   ; Bit 3: 1 = Flagged for security review

; -----------------------------------------------------------------------------
; Financial Safeguard Limits (Safe Unsigned 32-Bit Arithmetic)
; -----------------------------------------------------------------------------
DEFAULT_START_BALANCE       EQU 5000        ; Proposal default starting balance
DEFAULT_MAX_TX_AMOUNT       EQU 500000      ; Maximum single transaction ceiling
MAX_TX_AMOUNT               EQU 500000      ; Compile-time fallback ceiling
MAX_ACCOUNT_BALANCE         EQU 10000000    ; Maximum allowed balance (10M PKR)
DEFAULT_DAILY_WD_LIMIT      EQU 100000      ; Daily withdrawal limit
DAILY_WITHDRAW_LIMIT        EQU 100000
DEFAULT_DAILY_DEP_LIMIT     EQU 500000      ; Daily deposit limit
DEFAULT_DAILY_TF_LIMIT      EQU 200000      ; Daily transfer limit
DEFAULT_MIN_BALANCE         EQU 0           ; Configurable min balance (0 preserves TC8)
DEFAULT_TRANSFER_FEE        EQU 0           ; Configurable flat transfer fee (PKR)

; -----------------------------------------------------------------------------
; Security, Timeout & Simulation Defaults (Educational Controls)
; -----------------------------------------------------------------------------
DEFAULT_LOCK_DURATION_SEC   EQU 120         ; Temporary card lock duration (seconds)
DEFAULT_SESSION_TIMEOUT_SEC EQU 180         ; Inactivity timeout (seconds)
DEFAULT_OTP_EXPIRY_SEC      EQU 120         ; Cardless OTP expiry (seconds)
MAX_OTP_ATTEMPTS            EQU 3           ; Max OTP verification tries
MAX_ACTIVE_OTPS             EQU 10          ; Active cardless OTP slots
LOW_CASH_THRESHOLD_DEFAULT  EQU 50000       ; Low ATM cash warning threshold (PKR)
SUSP_LARGE_TX_DEFAULT       EQU 50000       ; Large transaction threshold (PKR)
SUSP_RAPID_WINDOW_DEFAULT   EQU 60          ; Rapid tx window (seconds)
SUSP_REPEAT_LIMIT_DEFAULT   EQU 3           ; Repeated tx trigger count

; -----------------------------------------------------------------------------
; Persistence File Format & Capacity Constants
; -----------------------------------------------------------------------------
FILE_FORMAT_VERSION         EQU 2
LEGACY_V1_ACCT_SIZE         EQU 48          ; Original 48-byte ACCOUNT struct
LEGACY_V1_FILE_SIZE         EQU 240         ; 5 * 48 bytes

MAGIC_ACCOUNTS              EQU 414D5441h   ; 'ATMA'
MAGIC_TRANSACTIONS          EQU 544D5441h   ; 'ATMT'
MAGIC_INVENTORY             EQU 434D5441h   ; 'ATMC'
MAGIC_SECURITY              EQU 534D5441h   ; 'ATMS'
MAGIC_AUDIT                 EQU 4C4D5441h   ; 'ATML'
MAGIC_CONFIG                EQU 474D5441h   ; 'ATMG'

MAX_HISTORY_RECORDS         EQU 200         ; Persistent transaction log capacity
MINI_STATEMENT_COUNT        EQU 10          ; Last 10 transactions for Mini-Stmt
MAX_SEC_EVENTS              EQU 100         ; Suspicious/security event log capacity
MAX_AUDIT_RECORDS           EQU 200         ; Audit trail capacity

; -----------------------------------------------------------------------------
; Transaction Types, Statuses & Flags
; -----------------------------------------------------------------------------
TX_TYPE_DEPOSIT             EQU 1
TX_TYPE_WITHDRAW            EQU 2
TX_TYPE_FASTCASH            EQU 3
TX_TYPE_TRANSFER_OUT        EQU 4
TX_TYPE_TRANSFER_IN         EQU 5
TX_TYPE_CARDLESS_WD         EQU 6
TX_TYPE_QR_PAY              EQU 7
TX_TYPE_QR_RECV             EQU 8

TX_STAT_SUCCESS             EQU 0
TX_STAT_FAILED              EQU 1
TX_STAT_CANCELLED           EQU 2

TX_FLAG_SUSPICIOUS          EQU 00000001h
TX_FLAG_CARDLESS            EQU 00000002h
TX_FLAG_QR                  EQU 00000004h
TX_FLAG_FEE_APPLIED         EQU 00000008h

; -----------------------------------------------------------------------------
; Audit & Security Event Operation Codes
; -----------------------------------------------------------------------------
OP_TX_SUCCESS               EQU 1
OP_TX_FAILED                EQU 2
OP_LOGIN_SUCCESS            EQU 3
OP_LOGIN_FAILED             EQU 4
OP_PIN_CHANGE               EQU 5
OP_ACCT_CREATE              EQU 6
OP_ACCT_DELETE              EQU 7
OP_ACCT_FREEZE              EQU 8
OP_ACCT_UNFREEZE            EQU 9
OP_ADMIN_UNLOCK             EQU 10
OP_CASH_REPLENISH           EQU 11
OP_ADMIN_OP                 EQU 12
OP_SUSPICIOUS_EVENT         EQU 13
OP_SYSTEM_RESET             EQU 14
OP_ACCT_STATUS              EQU 15
OP_CARDLESS_OTP             EQU 16
OP_QR_TX                    EQU 17
OP_MIGRATION                EQU 18

SEC_EVT_RAPID_WD            EQU 1
SEC_EVT_LARGE_TX            EQU 2
SEC_EVT_FAILED_PIN_LOCK     EQU 3
SEC_EVT_REPEAT_TRANSFER     EQU 4
SEC_EVT_OTP_FAIL            EQU 5
SEC_EVT_ADMIN_FREEZE        EQU 6
SEC_EVT_SESSION_TIMEOUT     EQU 7

; -----------------------------------------------------------------------------
; OTP State Flags
; -----------------------------------------------------------------------------
OTP_FLAG_ACTIVE             EQU 00000001h
OTP_FLAG_USED               EQU 00000002h
OTP_FLAG_EXPIRED            EQU 00000004h

; -----------------------------------------------------------------------------
; Language Modes
; -----------------------------------------------------------------------------
LANG_ENGLISH                EQU 0
LANG_ROMAN_URDU             EQU 1

; -----------------------------------------------------------------------------
; Engine Status Return Codes (Returned in EAX by Pure Logic Procedures)
; -----------------------------------------------------------------------------
STATUS_OK                   EQU 0
STATUS_ERR_ZERO             EQU 1
STATUS_ERR_MAX_TX           EQU 2
STATUS_ERR_MAX_BAL          EQU 3
STATUS_ERR_INSUFFICIENT     EQU 4
STATUS_ERR_DAILY_LIMIT      EQU 5
STATUS_ERR_SAME_ACCT        EQU 6
STATUS_ERR_ACCT_NOT_FND     EQU 7
STATUS_ERR_LOCKED           EQU 8
STATUS_ERR_PIN_MISMATCH     EQU 9
STATUS_ERR_PIN_RANGE        EQU 10
STATUS_ERR_FROZEN           EQU 11
STATUS_ERR_INACTIVE         EQU 12
STATUS_ERR_MIN_BAL          EQU 13
STATUS_ERR_ATM_CASH         EQU 14
STATUS_ERR_PIN_REUSED       EQU 15
STATUS_ERR_DUPLICATE_ACCT   EQU 16
STATUS_ERR_ACCT_FULL        EQU 17
STATUS_ERR_INVALID_NAME     EQU 18
STATUS_ERR_OTP_INVALID      EQU 19
STATUS_ERR_OTP_EXPIRED      EQU 20
STATUS_ERR_OTP_USED         EQU 21
STATUS_ERR_OTP_ATTEMPTS     EQU 22
STATUS_ERR_QR_INVALID       EQU 23
STATUS_ERR_CANCELLED        EQU 24
STATUS_ERR_TIMEOUT          EQU 25
STATUS_ERR_DAILY_DEP_LIMIT  EQU 26
STATUS_ERR_DAILY_TF_LIMIT   EQU 27

; -----------------------------------------------------------------------------
; Console Color Theme Constants (Irvine32 Fore + Back*16)
; -----------------------------------------------------------------------------
THEME_HEADER                EQU (white + (blue * 16))
THEME_ADMIN_HEADER          EQU (white + (red * 16))
THEME_BORDER                EQU (lightCyan + (black * 16))
THEME_TITLE                 EQU (yellow + (black * 16))
THEME_NORMAL                EQU (lightGray + (black * 16))
THEME_HIGHLIGHT             EQU (white + (black * 16))
THEME_SUCCESS               EQU (lightGreen + (black * 16))
THEME_ERROR                 EQU (lightRed + (black * 16))
THEME_WARNING               EQU (yellow + (black * 16))
THEME_MUTED                 EQU (gray + (black * 16))

; -----------------------------------------------------------------------------
; Data Structures (COAL Memory Organization)
; -----------------------------------------------------------------------------

; 16-Byte Integrity Header for all v2 Persistent Storage Files
FILE_HEADER STRUCT
    magic               DWORD   0
    version             DWORD   FILE_FORMAT_VERSION
    recordCount         DWORD   0
    checksum            DWORD   0
FILE_HEADER ENDS

; ACCOUNT Struct (v2 - 112 bytes aligned)
ACCOUNT STRUCT
    cardNumber          DWORD   0
    pin                 DWORD   0
    pinHistory          DWORD   PIN_HISTORY_LEN DUP(0)
    balance             DWORD   0
    dailyWithdrawn      DWORD   0
    dailyDeposited      DWORD   0
    dailyTransferred    DWORD   0
    lastTxDate          DWORD   0               ; YYYYMMDD
    failedAttempts      DWORD   0
    isLocked            DWORD   0               ; Kept in sync with ACCT_FLAG_LOCKED
    lockUntilEpoch      DWORD   0               ; Epoch seconds when temp lock expires
    statusFlags         DWORD   ACCT_FLAG_ACTIVE ; Bitwise ACCT_FLAG_*
    lastTxEpoch         DWORD   0               ; Last transaction timestamp (epoch sec)
    lastTransferTarget  DWORD   0               ; Last recipient card#
    repeatTransferCount DWORD   0
    repeatWithdrawCount DWORD   0
    holderName          BYTE    NAME_MAX_LEN DUP(0)
    accountType         BYTE    ACCT_TYPE_LEN DUP(0)
ACCOUNT ENDS

; Legacy v1 ACCOUNT Struct (48 bytes) for safe migration from old accounts.dat
LEGACY_ACCOUNT_V1 STRUCT
    cardNumber          DWORD   ?
    pin                 DWORD   ?
    balance             DWORD   ?
    dailyWithdrawn      DWORD   ?
    failedAttempts      DWORD   ?
    isLocked            DWORD   ?
    holderName          BYTE    24 DUP(0)
LEGACY_ACCOUNT_V1 ENDS

; TX_RECORD Struct (48 bytes per transaction entry)
TX_RECORD STRUCT
    txId                DWORD   0
    cardNumber          DWORD   0
    targetCard          DWORD   0
    txType              DWORD   0
    txStatus            DWORD   0               ; TX_STAT_*
    amount              DWORD   0
    fee                 DWORD   0
    balanceBefore       DWORD   0
    balanceAfter        DWORD   0
    datePacked          DWORD   0               ; YYYYMMDD
    timePacked          DWORD   0               ; HHMMSS
    txFlags             DWORD   0               ; Bitwise TX_FLAG_*
TX_RECORD ENDS

; NOTE_BREAKDOWN Struct (Dispensed currency note counts - 28 bytes)
NOTE_BREAKDOWN STRUCT
    notes5000           DWORD   0
    notes1000           DWORD   0
    notes500            DWORD   0
    notes100            DWORD   0
    notes50             DWORD   0
    notes10             DWORD   0
    coins1              DWORD   0
NOTE_BREAKDOWN ENDS

; ATM_INVENTORY Struct (Persistent ATM Cash Cassette State - 48 bytes)
ATM_INVENTORY STRUCT
    notes5000           DWORD   0
    notes1000           DWORD   0
    notes500            DWORD   0
    notes100            DWORD   0
    notes50             DWORD   0
    notes10             DWORD   0
    coins1              DWORD   0
    lowCashThreshold    DWORD   LOW_CASH_THRESHOLD_DEFAULT
    totalDispensed      DWORD   0
    totalReplenished    DWORD   0
    lastReplenishDate   DWORD   0
    lastReplenishTime   DWORD   0
ATM_INVENTORY ENDS

; OTP_RECORD Struct (Cardless Withdrawal Token - 24 bytes)
OTP_RECORD STRUCT
    otpCode             DWORD   0
    cardNumber          DWORD   0
    amount              DWORD   0
    expiryEpoch         DWORD   0
    attemptsLeft        DWORD   0
    stateFlags          DWORD   0               ; OTP_FLAG_*
OTP_RECORD ENDS

; SECURITY_EVENT Struct (36 bytes)
SECURITY_EVENT STRUCT
    eventId             DWORD   0
    datePacked          DWORD   0
    timePacked          DWORD   0
    epochSec            DWORD   0
    cardNumber          DWORD   0
    eventType           DWORD   0               ; SEC_EVT_*
    severity            DWORD   0               ; 1=Info, 2=Warning, 3=High
    amount              DWORD   0
    reviewed            DWORD   0               ; 0=Unread, 1=Reviewed
SECURITY_EVENT ENDS

; AUDIT_RECORD Struct (32 bytes - Never stores PIN or OTP)
AUDIT_RECORD STRUCT
    auditId             DWORD   0
    datePacked          DWORD   0
    timePacked          DWORD   0
    cardNumber          DWORD   0
    opType              DWORD   0               ; OP_*
    status              DWORD   0               ; STATUS_*
    refTxId             DWORD   0
    amount              DWORD   0
AUDIT_RECORD ENDS

; SYS_CONFIG Struct (Configurable Banking & Security Parameters - 84 bytes)
SYS_CONFIG STRUCT
    nextTxId            DWORD   1000
    nextCardNo          DWORD   1006
    nextAuditId         DWORD   100
    nextSecEventId      DWORD   100
    dailyWithdrawLimit  DWORD   DEFAULT_DAILY_WD_LIMIT
    dailyDepositLimit   DWORD   DEFAULT_DAILY_DEP_LIMIT
    dailyTransferLimit  DWORD   DEFAULT_DAILY_TF_LIMIT
    maxSingleTxAmount   DWORD   DEFAULT_MAX_TX_AMOUNT
    minAccountBalance   DWORD   DEFAULT_MIN_BALANCE
    transferFeeFlat     DWORD   DEFAULT_TRANSFER_FEE
    lockDurationSec     DWORD   DEFAULT_LOCK_DURATION_SEC
    sessionTimeoutSec   DWORD   DEFAULT_SESSION_TIMEOUT_SEC
    otpExpirySec        DWORD   DEFAULT_OTP_EXPIRY_SEC
    lowCashThreshold    DWORD   LOW_CASH_THRESHOLD_DEFAULT
    suspLargeTxAmt      DWORD   SUSP_LARGE_TX_DEFAULT
    suspRapidWindowSec  DWORD   SUSP_RAPID_WINDOW_DEFAULT
    suspRepeatLimit     DWORD   SUSP_REPEAT_LIMIT_DEFAULT
    languageMode        DWORD   LANG_ENGLISH
    adminId             DWORD   9999
    adminPasscodeHash   DWORD   0               ; Computed at init (educational default)
    autoSaveEnabled     DWORD   1               ; 0=Session, 1=DiskSync (default ON)
SYS_CONFIG ENDS

ENDIF
