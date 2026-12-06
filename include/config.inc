; =============================================================================
; File:        include/config.inc
; Project:     Advanced Modular ATM Machine Simulator
; Course:      CS-3110 Computer Organization & Assembly Language (COAL)
; University:  Dawood University of Engineering & Technology (DUET), Karachi
; Description: Symbolic constants (EQU), data structures (STRUCT), and status
;              codes shared across all ATM simulator modules.
; =============================================================================

IFNDEF CONFIG_INC_GUARD
CONFIG_INC_GUARD EQU 1

; -----------------------------------------------------------------------------
; System & Security Constants
; -----------------------------------------------------------------------------
MAX_PIN_ATTEMPTS        EQU 3           ; Lock card after 3 wrong PIN entries
MIN_PIN_VALUE           EQU 1000        ; 4-digit PIN lower bound
MAX_PIN_VALUE           EQU 9999        ; 4-digit PIN upper bound

ACCOUNT_COUNT           EQU 5           ; 5 pre-configured accounts (group members)
NAME_MAX_LEN            EQU 24          ; Fixed buffer size for account holder name

; -----------------------------------------------------------------------------
; Financial Safeguard Limits (Safe Unsigned 32-Bit Arithmetic)
; -----------------------------------------------------------------------------
DEFAULT_START_BALANCE   EQU 5000        ; Proposal default starting balance
MAX_TX_AMOUNT           EQU 500000      ; Maximum single transaction ceiling
MAX_ACCOUNT_BALANCE     EQU 10000000    ; Maximum allowed account balance (10M)
DAILY_WITHDRAW_LIMIT    EQU 100000      ; Daily cumulative withdrawal limit

; -----------------------------------------------------------------------------
; Mini-Statement Circular Buffer Configuration
; -----------------------------------------------------------------------------
MAX_HISTORY_RECORDS     EQU 10          ; Ring buffer capacity per session

TX_TYPE_DEPOSIT         EQU 1
TX_TYPE_WITHDRAW        EQU 2
TX_TYPE_FASTCASH        EQU 3
TX_TYPE_TRANSFER_OUT    EQU 4
TX_TYPE_TRANSFER_IN     EQU 5

; -----------------------------------------------------------------------------
; Engine Status Return Codes (Returned in EAX by Pure Logic Procedures)
; -----------------------------------------------------------------------------
STATUS_OK               EQU 0           ; Operation succeeded
STATUS_ERR_ZERO         EQU 1           ; Amount is zero
STATUS_ERR_MAX_TX       EQU 2           ; Exceeds single transaction limit
STATUS_ERR_MAX_BAL      EQU 3           ; Deposit would exceed balance ceiling
STATUS_ERR_INSUFFICIENT EQU 4           ; Withdrawal/transfer exceeds balance
STATUS_ERR_DAILY_LIMIT  EQU 5           ; Exceeds daily withdrawal limit
STATUS_ERR_SAME_ACCT    EQU 6           ; Cannot transfer to own account
STATUS_ERR_ACCT_NOT_FND EQU 7           ; Target card/account number not found
STATUS_ERR_LOCKED       EQU 8           ; Account card is locked
STATUS_ERR_PIN_MISMATCH EQU 9           ; Entered PIN does not match
STATUS_ERR_PIN_RANGE    EQU 10          ; New PIN is not 4 digits (1000..9999)

; -----------------------------------------------------------------------------
; Console Color Theme Constants (Irvine32 Fore + Back*16)
; -----------------------------------------------------------------------------
THEME_HEADER            EQU (white + (blue * 16))
THEME_BORDER            EQU (lightCyan + (black * 16))
THEME_TITLE             EQU (yellow + (black * 16))
THEME_NORMAL            EQU (lightGray + (black * 16))
THEME_HIGHLIGHT         EQU (white + (black * 16))
THEME_SUCCESS           EQU (lightGreen + (black * 16))
THEME_ERROR             EQU (lightRed + (black * 16))
THEME_WARNING           EQU (yellow + (black * 16))
THEME_MUTED             EQU (gray + (black * 16))

; -----------------------------------------------------------------------------
; Data Structures (COAL Memory Organization)
; -----------------------------------------------------------------------------

; ACCOUNT Struct (48 bytes aligned)
ACCOUNT STRUCT
    cardNumber      DWORD   ?                       ; 4-digit Card ID (1001..1005)
    pin             DWORD   ?                       ; 4-digit PIN (default 1234)
    balance         DWORD   ?                       ; Current account balance
    dailyWithdrawn  DWORD   ?                       ; Cumulative withdrawals today
    failedAttempts  DWORD   ?                       ; Wrong PIN attempt counter
    isLocked        DWORD   ?                       ; 0 = Active, 1 = Card Locked
    holderName      BYTE    NAME_MAX_LEN DUP(0)     ; Null-terminated owner name
ACCOUNT ENDS

; TX_RECORD Struct (20 bytes per transaction entry)
TX_RECORD STRUCT
    txId            DWORD   ?                       ; Sequential transaction #
    cardNumber      DWORD   ?                       ; Account Card ID
    txType          DWORD   ?                       ; TX_TYPE_* constant
    amount          DWORD   ?                       ; Transaction amount
    balanceAfter    DWORD   ?                       ; Resulting balance
TX_RECORD ENDS

; NOTE_BREAKDOWN Struct (Dispensed currency note counts)
NOTE_BREAKDOWN STRUCT
    notes5000       DWORD   0
    notes1000       DWORD   0
    notes500        DWORD   0
    notes100        DWORD   0
    notes50         DWORD   0
    notes10         DWORD   0
    coins1          DWORD   0
NOTE_BREAKDOWN ENDS

ENDIF

