; =============================================================================
; File:        src/tx_engine.asm
; Module:      M5 - Pure Banking Transaction & Authentication Engine
; Description: Implements all core ATM rules using pure x86 ALU, Flag, Bitwise
;              (TEST, AND, OR), and Conditional Jump instructions.
;              STRICT ARCHITECTURAL SEPARATION: Contains ZERO console I/O calls.
; =============================================================================

.data
    gLastTxAmount       DWORD   0               ; Cached amount for receipt UI
    gLastTxType         DWORD   0               ; Cached TX_TYPE_* for receipt UI
    gLastTargetCard     DWORD   0               ; Cached target card for transfers
    gLastTxFee          DWORD   0               ; Cached fee for receipt UI

.code

; -----------------------------------------------------------------------------
; Eng_CheckAccountUsable (Internal)
; Inspects bitwise statusFlags & temp lock expiration on ACCOUNT at ESI.
; Receives: ESI = Pointer to ACCOUNT
; Returns:  EAX = STATUS_OK | STATUS_ERR_INACTIVE | STATUS_ERR_FROZEN | STATUS_ERR_LOCKED
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Eng_CheckAccountUsable PROC
    push ebx
    push edx

    ; Check Bit 0: ACCT_FLAG_ACTIVE
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
    jz AcctIsInactive

    ; Check Bit 1: ACCT_FLAG_FROZEN
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_FROZEN
    jnz AcctIsFrozen

    ; Check Bit 2: ACCT_FLAG_LOCKED (or legacy isLocked == 1)
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_LOCKED
    jnz CheckTempLockExpiry
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    jne AcctUsableOk

CheckTempLockExpiry:
    mov eax, (ACCOUNT PTR [esi]).lockUntilEpoch
    cmp eax, 0
    je AcctIsLocked
    cmp eax, 0FFFFFFFFh
    je AcctIsLocked

    ; Compare current epoch seconds against lockUntilEpoch
    mov ebx, eax
    call Sys_GetEpochSeconds
    cmp eax, ebx
    jb AcctIsLocked

    ; Temporary lock duration expired -> auto-unlock using bitwise AND NOT
    and (ACCOUNT PTR [esi]).statusFlags, NOT ACCT_FLAG_LOCKED
    mov (ACCOUNT PTR [esi]).isLocked, 0
    mov (ACCOUNT PTR [esi]).failedAttempts, 0
    mov (ACCOUNT PTR [esi]).lockUntilEpoch, 0
    cmp gAutoSaveEnabled, 1
    jne AcctUsableOk
    call Hist_SaveAccountsToFile

AcctUsableOk:
    mov eax, STATUS_OK
    jmp UsableDone

AcctIsInactive:
    mov eax, STATUS_ERR_INACTIVE
    jmp UsableDone

AcctIsFrozen:
    mov eax, STATUS_ERR_FROZEN
    jmp UsableDone

AcctIsLocked:
    mov eax, STATUS_ERR_LOCKED

UsableDone:
    pop edx
    pop ebx
    ret
Eng_CheckAccountUsable ENDP

; -----------------------------------------------------------------------------
; Eng_VerifyPin
; Compares entered PIN against active account's stored PIN and enforces the
; 3-attempt card lock rule with configurable temporary lock duration.
;
; Receives: EAX = Entered PIN value
; Returns:  EAX = STATUS_OK | STATUS_ERR_PIN_MISMATCH | STATUS_ERR_LOCKED |
;                 STATUS_ERR_FROZEN | STATUS_ERR_INACTIVE
;           EDX = Remaining attempts (when STATUS_ERR_PIN_MISMATCH)
; Preserves: EBX, ECX, ESI
; -----------------------------------------------------------------------------
Eng_VerifyPin PROC
    push ebx
    push ecx
    push esi

    mov ebx, eax                                ; EBX = entered PIN
    call Acct_GetActivePtr                      ; ESI = &activeAccount

    ; Check account status flags (Active / Frozen / Locked + Temp Lock Expiry)
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne StatusBlocked

    ; Compare entered PIN with stored PIN in memory
    cmp ebx, (ACCOUNT PTR [esi]).pin
    jne PinMismatch

    ; --- PIN Matched: Reset failure counter ---
    cmp (ACCOUNT PTR [esi]).failedAttempts, 0
    je SkipResetSave
    mov (ACCOUNT PTR [esi]).failedAttempts, 0
    cmp gAutoSaveEnabled, 1
    jne SkipResetSave
    call Hist_SaveAccountsToFile
SkipResetSave:
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, OP_LOGIN_SUCCESS
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent
    mov eax, STATUS_OK
    xor edx, edx
    jmp VerifyExit

PinMismatch:
    inc (ACCOUNT PTR [esi]).failedAttempts
    mov ecx, (ACCOUNT PTR [esi]).failedAttempts
    cmp ecx, MAX_PIN_ATTEMPTS
    jae LockCardNow

    ; Log failed login attempt (never logs PIN!)
    push ecx
    push esi
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, OP_LOGIN_FAILED
    mov ecx, STATUS_ERR_PIN_MISMATCH
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent
    pop esi
    pop ecx

    cmp gAutoSaveEnabled, 1
    jne SkipAttemptSave
    call Hist_SaveAccountsToFile
SkipAttemptSave:

    mov edx, MAX_PIN_ATTEMPTS
    sub edx, ecx
    mov eax, STATUS_ERR_PIN_MISMATCH
    jmp VerifyExit

LockCardNow:
    mov (ACCOUNT PTR [esi]).isLocked, 1
    or (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_LOCKED
    mov eax, gSysConfig.lockDurationSec
    cmp eax, 0
    je PermanentPinLock
    push eax
    call Sys_GetEpochSeconds
    pop edx
    add eax, edx
    mov (ACCOUNT PTR [esi]).lockUntilEpoch, eax
    jmp PersistLockState

PermanentPinLock:
    mov (ACCOUNT PTR [esi]).lockUntilEpoch, 0FFFFFFFFh

PersistLockState:
    ; Log 3-strike security lock event
    push esi
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, SEC_EVT_FAILED_PIN_LOCK
    mov ecx, 3
    xor edx, edx
    call Sec_LogSecurityEvent
    pop esi

    cmp gAutoSaveEnabled, 1
    jne CardAlreadyLocked
    call Hist_SaveAccountsToFile

CardAlreadyLocked:
    mov eax, STATUS_ERR_LOCKED
StatusBlocked:
    xor edx, edx

VerifyExit:
    pop esi
    pop ecx
    pop ebx
    ret
Eng_VerifyPin ENDP

; -----------------------------------------------------------------------------
; Eng_GetBalance
; Refreshes daily date limits and returns current balance + daily withdrawal rem.
; Returns: EAX = Current balance, EDX = Remaining daily withdrawal limit
; Preserves: ESI
; -----------------------------------------------------------------------------
Eng_GetBalance PROC
    push esi

    call Acct_GetActivePtr
    call Hist_RefreshAccountDailyLimits
    mov eax, (ACCOUNT PTR [esi]).balance

    mov edx, gSysConfig.dailyWithdrawLimit
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, edx
    jae ZeroRemaining
    sub edx, (ACCOUNT PTR [esi]).dailyWithdrawn
    jmp BalDone

ZeroRemaining:
    xor edx, edx

BalDone:
    pop esi
    ret
Eng_GetBalance ENDP

; -----------------------------------------------------------------------------
; Eng_GetAllRemainingLimits
; Returns remaining daily limits for the active account.
; Returns: EAX = wdRem, EBX = depRem, ECX = tfRem
; Preserves: EDX, ESI
; -----------------------------------------------------------------------------
Eng_GetAllRemainingLimits PROC
    push edx
    push esi

    call Acct_GetActivePtr
    call Hist_RefreshAccountDailyLimits

    mov eax, gSysConfig.dailyWithdrawLimit
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, eax
    jb CalcWdRem
    xor eax, eax
    jmp DoneWdRem
CalcWdRem:
    sub eax, (ACCOUNT PTR [esi]).dailyWithdrawn
DoneWdRem:

    mov ebx, gSysConfig.dailyDepositLimit
    cmp (ACCOUNT PTR [esi]).dailyDeposited, ebx
    jb CalcDepRem
    xor ebx, ebx
    jmp DoneDepRem
CalcDepRem:
    sub ebx, (ACCOUNT PTR [esi]).dailyDeposited
DoneDepRem:

    mov ecx, gSysConfig.dailyTransferLimit
    cmp (ACCOUNT PTR [esi]).dailyTransferred, ecx
    jb CalcTfRem
    xor ecx, ecx
    jmp DoneTfRem
CalcTfRem:
    sub ecx, (ACCOUNT PTR [esi]).dailyTransferred
DoneTfRem:

    pop esi
    pop edx
    ret
Eng_GetAllRemainingLimits ENDP

; -----------------------------------------------------------------------------
; Eng_Deposit
; Validates deposit amount against zero, max tx, daily deposit limit, and
; balance ceiling; updates balance and records transaction.
;
; Receives: EAX = Deposit amount
; Returns:  EAX = STATUS_OK | STATUS_ERR_*, EDX = Updated balance
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Eng_Deposit PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ebx, eax                                ; EBX = deposit amount
    call Acct_GetActivePtr                      ; ESI = &activeAccount
    call Hist_RefreshAccountDailyLimits
    mov edx, (ACCOUNT PTR [esi]).balance        ; Default EDX = current balance

    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne DepExit

    cmp ebx, 0
    je DepErrZero

    cmp ebx, gSysConfig.maxSingleTxAmount
    ja DepErrMaxTx

    ; Check daily deposit limit
    mov eax, gSysConfig.dailyDepositLimit
    cmp (ACCOUNT PTR [esi]).dailyDeposited, eax
    jae DepErrDaily
    sub eax, (ACCOUNT PTR [esi]).dailyDeposited
    cmp ebx, eax
    ja DepErrDaily

    ; Overflow-safe ceiling check
    mov ecx, MAX_ACCOUNT_BALANCE
    sub ecx, edx
    cmp ebx, ecx
    ja DepErrMaxBal

    mov edi, edx                                ; EDI = balanceBefore
    add (ACCOUNT PTR [esi]).balance, ebx
    add (ACCOUNT PTR [esi]).dailyDeposited, ebx
    mov edx, (ACCOUNT PTR [esi]).balance

    mov gLastTxAmount, ebx
    mov gLastTxType, TX_TYPE_DEPOSIT
    mov gLastTargetCard, 0
    mov gLastTxFee, 0

    ; Evaluate suspicious heuristics (large deposit)
    mov eax, TX_TYPE_DEPOSIT
    xor ecx, ecx
    call Sec_EvaluateSuspiciousTx
    mov gTxTempFlags, 0
    cmp eax, 1
    jne DepNoSusp
    or gTxTempFlags, TX_FLAG_SUSPICIOUS
DepNoSusp:
    push edx
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    call Acct_GetActivePtr
    push (ACCOUNT PTR [esi]).cardNumber
    xor esi, esi
    mov eax, edx                                ; balanceAfter
    mov edx, ebx                                ; amount
    pop ebx                                     ; cardNumber
    mov ecx, TX_TYPE_DEPOSIT
    call Hist_RecordTransactionEx
    mov gLastTxId, eax
    mov gLastTxCardNumber, ebx
    inc gSessionTxCount

    ; Audit log success
    push eax
    mov edx, eax                                ; refTxId
    mov eax, ebx                                ; cardNumber
    mov ebx, OP_TX_SUCCESS
    mov ecx, STATUS_OK
    mov esi, gLastTxAmount
    call Sec_LogAuditEvent
    pop eax
    pop edx

    mov eax, STATUS_OK
    jmp DepExit

DepErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp DepAuditFail
DepErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp DepAuditFail
DepErrDaily:
    mov eax, STATUS_ERR_DAILY_DEP_LIMIT
    jmp DepAuditFail
DepErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL
DepAuditFail:
    push eax
    push edx
    mov ecx, eax
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov esi, ebx
    mov ebx, OP_TX_FAILED
    xor edx, edx
    call Sec_LogAuditEvent
    pop edx
    pop eax

DepExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Eng_Deposit ENDP

; -----------------------------------------------------------------------------
; Eng_Withdraw
; Enforces account status, positive amount, max tx, non-negative balance,
; configurable min balance, and daily withdrawal limit; dispenses notes.
;
; Receives: EAX = Withdrawal amount, ECX = TX_TYPE_*
; Returns:  EAX = STATUS_OK | STATUS_ERR_*, EDX = Updated balance
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Eng_Withdraw PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ebx, eax                                ; EBX = withdrawal amount
    mov edi, ecx                                ; EDI = txType
    call Acct_GetActivePtr                      ; ESI = &activeAccount
    call Hist_RefreshAccountDailyLimits
    mov edx, (ACCOUNT PTR [esi]).balance

    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne WdExit

    cmp ebx, 0
    je WdErrZero

    cmp ebx, gSysConfig.maxSingleTxAmount
    ja WdErrMaxTx

    cmp ebx, edx
    ja WdErrInsufficient

    ; Enforce configurable minimum balance (balance - amount >= minAccountBalance)
    mov eax, edx
    sub eax, ebx
    cmp eax, gSysConfig.minAccountBalance
    jb WdErrMinBal

    ; Check cumulative daily withdrawal limit
    mov eax, gSysConfig.dailyWithdrawLimit
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, eax
    jae WdErrDaily
    sub eax, (ACCOUNT PTR [esi]).dailyWithdrawn
    cmp ebx, eax
    ja WdErrDaily

    ; Check ATM cash inventory can dispense requested amount
    mov eax, ebx
    call Cash_CanDispenseAmount
    jc WdErrAtmCash

    ; --- Safe Arithmetic: Deduct Balance via SUB ---
    push edx                                    ; Save balanceBefore
    sub (ACCOUNT PTR [esi]).balance, ebx
    add (ACCOUNT PTR [esi]).dailyWithdrawn, ebx
    mov edx, (ACCOUNT PTR [esi]).balance        ; EDX = balanceAfter

    ; Deduct from ATM cassettes & compute breakdown
    mov eax, ebx
    call Cash_DispenseForWithdrawal

    mov gLastTxAmount, ebx
    mov gLastTxType, edi
    mov gLastTargetCard, 0
    mov gLastTxFee, 0

    ; Evaluate suspicious heuristics (large / rapid withdrawal)
    mov eax, edi
    xor ecx, ecx
    call Sec_EvaluateSuspiciousTx
    mov gTxTempFlags, 0
    cmp eax, 1
    jne WdNoSusp
    or gTxTempFlags, TX_FLAG_SUSPICIOUS
WdNoSusp:
    pop eax                                     ; EAX = balanceBefore
    push edx                                    ; Save balanceAfter
    push edi                                    ; Save txType
    mov edi, eax                                ; EDI = balanceBefore
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov eax, edx                                ; EAX = balanceAfter
    mov edx, ebx                                ; EDX = amount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber     ; EBX = cardNumber
    pop ecx                                     ; ECX = txType
    xor esi, esi                                ; targetCard = 0
    call Hist_RecordTransactionEx
    mov gLastTxId, eax
    mov gLastTxCardNumber, ebx
    inc gSessionTxCount

    push eax
    mov edx, eax                                ; refTxId
    mov eax, ebx                                ; cardNumber
    mov ebx, OP_TX_SUCCESS
    mov ecx, STATUS_OK
    mov esi, gLastTxAmount
    call Sec_LogAuditEvent
    pop eax
    pop edx                                     ; EDX = balanceAfter

    mov eax, STATUS_OK
    jmp WdExit

WdErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp WdAuditFail
WdErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp WdAuditFail
WdErrInsufficient:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp WdAuditFail
WdErrMinBal:
    mov eax, STATUS_ERR_MIN_BAL
    jmp WdAuditFail
WdErrDaily:
    mov eax, STATUS_ERR_DAILY_LIMIT
    jmp WdAuditFail
WdErrAtmCash:
    mov eax, STATUS_ERR_ATM_CASH
WdAuditFail:
    push eax
    push edx
    mov ecx, eax
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov esi, ebx
    mov ebx, OP_TX_FAILED
    xor edx, edx
    call Sec_LogAuditEvent
    pop edx
    pop eax

WdExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Eng_Withdraw ENDP

; -----------------------------------------------------------------------------
; Eng_TransferFunds
; Atomically transfers funds from active account to target card, validating
; both accounts' status flags, transfer limits, configurable fee, and ceilings.
;
; Receives: EAX = Amount to transfer, EBX = Target Card Number
; Returns:  EAX = STATUS_OK | STATUS_ERR_*, EDX = Sender's updated balance
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Eng_TransferFunds PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ecx, eax                                ; ECX = transfer amount
    call Acct_GetActivePtr
    call Hist_RefreshAccountDailyLimits
    mov edi, esi                                ; EDI = &senderAccount
    mov edx, (ACCOUNT PTR [edi]).balance

    ; Check sender account status
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne TfExit

    cmp ecx, 0
    je TfErrZero
    cmp ecx, gSysConfig.maxSingleTxAmount
    ja TfErrMaxTx

    cmp ebx, (ACCOUNT PTR [edi]).cardNumber
    je TfErrSameAcct

    ; Locate recipient & check recipient status flags
    mov eax, ebx
    call Acct_FindByCardNumber                  ; ESI = &recipientAccount
    jc TfErrNotFound
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne TfExit

    call Hist_RefreshAccountDailyLimits

    ; Check daily transfer limit
    mov eax, gSysConfig.dailyTransferLimit
    cmp (ACCOUNT PTR [edi]).dailyTransferred, eax
    jae TfErrDaily
    sub eax, (ACCOUNT PTR [edi]).dailyTransferred
    cmp ecx, eax
    ja TfErrDaily

    ; Compute total debit = amount + transferFeeFlat (overflow-safe)
    mov eax, gSysConfig.transferFeeFlat
    mov edx, ecx
    add edx, eax
    jc TfErrMaxTx
    cmp edx, (ACCOUNT PTR [edi]).balance
    ja TfErrInsufficient

    ; Enforce sender minimum balance
    mov eax, (ACCOUNT PTR [edi]).balance
    sub eax, edx
    cmp eax, gSysConfig.minAccountBalance
    jb TfErrMinBal

    ; Check recipient balance ceiling
    mov eax, MAX_ACCOUNT_BALANCE
    sub eax, (ACCOUNT PTR [esi]).balance
    cmp ecx, eax
    ja TfErrMaxBal

    ; --- Atomic Balance Update ---
    push (ACCOUNT PTR [edi]).balance            ; Save sender balanceBefore
    push (ACCOUNT PTR [esi]).balance            ; Save recipient balanceBefore

    sub (ACCOUNT PTR [edi]).balance, edx        ; Deduct amount + fee
    add (ACCOUNT PTR [edi]).dailyTransferred, ecx
    add (ACCOUNT PTR [esi]).balance, ecx        ; Credit amount

    mov gLastTxAmount, ecx
    mov gLastTxType, TX_TYPE_TRANSFER_OUT
    mov gLastTargetCard, ebx
    mov eax, gSysConfig.transferFeeFlat
    mov gLastTxFee, eax

    ; Evaluate suspicious heuristics (large / repeated transfer)
    push esi
    push ebx
    mov esi, edi                                ; &sender
    mov eax, TX_TYPE_TRANSFER_OUT
    push ecx
    mov ebx, ecx                                ; amount
    mov ecx, gLastTargetCard
    call Sec_EvaluateSuspiciousTx
    pop ecx
    pop ebx
    pop esi

    ; Record outgoing entry for sender (save sender's txId for receipt!)
    pop eax                                     ; Temporarily pop recip balBefore
    pop edx                                     ; EDX = sender balanceBefore
    push eax                                    ; Push recip balBefore back

    push esi                                    ; Preserve &recipient
    push edi                                    ; Preserve &sender
    mov eax, gSysConfig.transferFeeFlat
    mov gTxTempFee, eax
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, 0
    cmp eax, 0
    je NoFeeFlag
    or gTxTempFlags, TX_FLAG_FEE_APPLIED
NoFeeFlag:
    cmp gLastSuspiciousWarn, 1
    jne NoTfSuspFlag
    or gTxTempFlags, TX_FLAG_SUSPICIOUS
NoTfSuspFlag:
    mov eax, (ACCOUNT PTR [edi]).balance        ; balanceAfter
    mov esi, ebx                                ; targetCard = recipient
    mov ebx, (ACCOUNT PTR [edi]).cardNumber     ; sender cardNumber
    mov edi, edx                                ; balanceBefore
    mov edx, ecx                                ; amount
    mov ecx, TX_TYPE_TRANSFER_OUT
    call Hist_RecordTransactionEx
    mov gLastTxId, eax                          ; Preserve SENDER txId!
    mov gLastTxCardNumber, ebx
    inc gSessionTxCount

    push eax
    mov edx, eax
    mov eax, ebx
    mov ebx, OP_TX_SUCCESS
    mov ecx, STATUS_OK
    mov esi, gLastTxAmount
    call Sec_LogAuditEvent
    pop eax
    pop edi                                     ; Restore &sender
    pop esi                                     ; Restore &recipient

    ; Record incoming entry for recipient (DO NOT overwrite gLastTxId!)
    pop eax                                     ; EAX = recipient balanceBefore
    push edi
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, 0
    mov edx, gLastTxAmount                      ; amount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber     ; recipient cardNumber
    mov ecx, TX_TYPE_TRANSFER_IN
    push (ACCOUNT PTR [edi]).cardNumber         ; sender as targetCard
    mov edi, eax                                ; recipient balanceBefore
    mov eax, (ACCOUNT PTR [esi]).balance        ; recipient balanceAfter
    pop esi                                     ; ESI = sender cardNumber
    call Hist_RecordTransactionEx
    pop edi

    mov edx, (ACCOUNT PTR [edi]).balance
    mov eax, STATUS_OK
    jmp TfExit

TfErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp TfAuditFail
TfErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp TfAuditFail
TfErrSameAcct:
    mov eax, STATUS_ERR_SAME_ACCT
    jmp TfAuditFail
TfErrNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp TfAuditFail
TfErrDaily:
    mov eax, STATUS_ERR_DAILY_TF_LIMIT
    jmp TfAuditFail
TfErrInsufficient:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp TfAuditFail
TfErrMinBal:
    mov eax, STATUS_ERR_MIN_BAL
    jmp TfAuditFail
TfErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL
TfAuditFail:
    push eax
    push ecx
    push esi
    mov esi, ecx                                ; amount
    mov ecx, eax                                ; status
    mov eax, (ACCOUNT PTR [edi]).cardNumber
    mov ebx, OP_TX_FAILED
    xor edx, edx
    call Sec_LogAuditEvent
    pop esi
    pop ecx
    pop eax

TfExit:
    mov edx, (ACCOUNT PTR [edi]).balance
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Eng_TransferFunds ENDP

; -----------------------------------------------------------------------------
; Eng_ChangePin
; Verifies current PIN, enforces 4-digit range (1000..9999), and prevents
; reusing any of the last PIN_HISTORY_LEN (3) PINs.
;
; Receives: EAX = Current PIN, EBX = New PIN
; Returns:  EAX = STATUS_OK | STATUS_ERR_PIN_MISMATCH | STATUS_ERR_PIN_RANGE | STATUS_ERR_PIN_REUSED
; Preserves: ECX, ESI
; -----------------------------------------------------------------------------
Eng_ChangePin PROC
    push ecx
    push esi

    call Acct_GetActivePtr

    cmp eax, (ACCOUNT PTR [esi]).pin
    jne CpMismatch

    cmp ebx, MIN_PIN_VALUE
    jb CpOutOfRange
    cmp ebx, MAX_PIN_VALUE
    ja CpOutOfRange

    ; Prevent reuse of current or recent PINs in pinHistory[0..2]
    cmp ebx, (ACCOUNT PTR [esi]).pin
    je CpPinReused
    cmp ebx, (ACCOUNT PTR [esi]).pinHistory[0]
    je CpPinReused
    cmp ebx, (ACCOUNT PTR [esi]).pinHistory[4]
    je CpPinReused
    cmp ebx, (ACCOUNT PTR [esi]).pinHistory[8]
    je CpPinReused

    ; Shift PIN history: [2] <- [1], [1] <- [0], [0] <- new PIN
    mov ecx, (ACCOUNT PTR [esi]).pinHistory[4]
    mov (ACCOUNT PTR [esi]).pinHistory[8], ecx
    mov ecx, (ACCOUNT PTR [esi]).pinHistory[0]
    mov (ACCOUNT PTR [esi]).pinHistory[4], ecx
    mov (ACCOUNT PTR [esi]).pinHistory[0], ebx
    mov (ACCOUNT PTR [esi]).pin, ebx

    ; Log PIN change audit BEFORE saving so audit_logs.dat captures it too
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, OP_PIN_CHANGE
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    ; Always persist PIN change to disk so new PIN works across restarts
    mov gAutoSaveEnabled, 1
    mov gSysConfig.autoSaveEnabled, 1
    call Hist_SaveAccountsToFile

CpSuccess:
    mov eax, STATUS_OK
    jmp CpExit

CpMismatch:
    mov eax, STATUS_ERR_PIN_MISMATCH
    jmp CpExit
CpOutOfRange:
    mov eax, STATUS_ERR_PIN_RANGE
    jmp CpExit
CpPinReused:
    mov eax, STATUS_ERR_PIN_REUSED

CpExit:
    pop esi
    pop ecx
    ret
Eng_ChangePin ENDP
