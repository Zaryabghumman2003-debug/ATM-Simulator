; =============================================================================
; File:        src/tx_engine.asm
; Module:      M5 - Pure Banking Transaction & Authentication Engine
; Description: Implements all core ATM rules using pure x86 ALU, Flag, and
;              Conditional Jump instructions (CMP, ADD, SUB, JE, JNE, JA, JB).
;              STRICT ARCHITECTURAL SEPARATION: Contains ZERO console I/O calls
;              so a Windows GUI layer can reuse this engine without changes.
; =============================================================================

.data
    gLastTxAmount       DWORD   0               ; Cached amount for receipt UI
    gLastTxType         DWORD   0               ; Cached TX_TYPE_* for receipt UI
    gLastTargetCard     DWORD   0               ; Cached target card for transfers

.code

; -----------------------------------------------------------------------------
; Eng_VerifyPin
; Compares entered PIN against active account's stored PIN and enforces the
; 3-attempt card lock rule.
;
; Receives: EAX = Entered PIN value
; Returns:  EAX = STATUS_OK | STATUS_ERR_PIN_MISMATCH | STATUS_ERR_LOCKED
;           EDX = Remaining attempts (when STATUS_ERR_PIN_MISMATCH)
; Preserves: EBX, ECX, ESI
; -----------------------------------------------------------------------------
Eng_VerifyPin PROC
    push ebx
    push ecx
    push esi

    mov ebx, eax                                ; EBX = entered PIN
    call Acct_GetActivePtr                      ; ESI = &activeAccount

    ; Check if card is already locked
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    je CardAlreadyLocked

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
    mov eax, STATUS_OK
    xor edx, edx
    jmp VerifyExit

PinMismatch:
    ; Increment wrong attempt counter and check against MAX_PIN_ATTEMPTS (3)
    inc (ACCOUNT PTR [esi]).failedAttempts
    mov ecx, (ACCOUNT PTR [esi]).failedAttempts
    cmp ecx, MAX_PIN_ATTEMPTS
    jae LockCardNow

    ; Persist failed attempt count when DiskSync is active
    cmp gAutoSaveEnabled, 1
    jne SkipAttemptSave
    call Hist_SaveAccountsToFile
SkipAttemptSave:

    ; Compute remaining attempts: EDX = MAX_PIN_ATTEMPTS - failedAttempts
    mov edx, MAX_PIN_ATTEMPTS
    sub edx, ecx
    mov eax, STATUS_ERR_PIN_MISMATCH
    jmp VerifyExit

LockCardNow:
    mov (ACCOUNT PTR [esi]).isLocked, 1
    cmp gAutoSaveEnabled, 1
    jne CardAlreadyLocked
    call Hist_SaveAccountsToFile
CardAlreadyLocked:
    xor edx, edx
    mov eax, STATUS_ERR_LOCKED

VerifyExit:
    pop esi
    pop ecx
    pop ebx
    ret
Eng_VerifyPin ENDP

; -----------------------------------------------------------------------------
; Eng_GetBalance
; Retrieves current account balance and remaining daily withdrawal allowance.
;
; Receives: Nothing
; Returns:  EAX = Current balance
;           EDX = Remaining daily withdrawal limit
; Preserves: ESI
; -----------------------------------------------------------------------------
Eng_GetBalance PROC
    push esi

    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).balance

    mov edx, DAILY_WITHDRAW_LIMIT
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
; Eng_Deposit
; Validates deposit amount against zero, max transaction, and balance ceiling
; (preventing 32-bit unsigned overflow), updates balance, and logs history.
;
; Receives: EAX = Deposit amount
; Returns:  EAX = STATUS_OK | STATUS_ERR_*
;           EDX = Updated balance (unchanged on error)
; Preserves: EBX, ECX, ESI
; -----------------------------------------------------------------------------
Eng_Deposit PROC
    push ebx
    push ecx
    push esi

    mov ebx, eax                                ; EBX = deposit amount
    call Acct_GetActivePtr                      ; ESI = &activeAccount
    mov edx, (ACCOUNT PTR [esi]).balance        ; Default EDX = current balance

    ; Rule 1: Reject zero amount
    cmp ebx, 0
    je DepErrZero

    ; Rule 2: Reject above single-transaction ceiling
    cmp ebx, MAX_TX_AMOUNT
    ja DepErrMaxTx

    ; Rule 3: Overflow-safe ceiling check: ebx <= (MAX_ACCOUNT_BALANCE - balance)
    mov ecx, MAX_ACCOUNT_BALANCE
    sub ecx, edx                                ; ECX = max additional room
    cmp ebx, ecx
    ja DepErrMaxBal

    ; --- Safe Arithmetic: Update Balance via ADD ---
    add (ACCOUNT PTR [esi]).balance, ebx
    mov edx, (ACCOUNT PTR [esi]).balance

    ; Cache receipt metadata & record in Mini-Statement buffer
    mov gLastTxAmount, ebx
    mov gLastTxType, TX_TYPE_DEPOSIT
    mov gLastTargetCard, 0

    push edx
    mov eax, edx                                ; EAX = balanceAfter
    mov edx, ebx                                ; EDX = amount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber     ; EBX = cardNumber
    mov ecx, TX_TYPE_DEPOSIT                    ; ECX = txType
    call Hist_RecordTransaction
    pop edx

    mov eax, STATUS_OK
    jmp DepExit

DepErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp DepExit

DepErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp DepExit

DepErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL

DepExit:
    pop esi
    pop ecx
    pop ebx
    ret
Eng_Deposit ENDP

; -----------------------------------------------------------------------------
; Eng_Withdraw
; Enforces positive amount, max transaction limit, non-negative balance check
; (CMP before SUB), and daily withdrawal limit; triggers note breakdown.
;
; Receives: EAX = Withdrawal amount
;           ECX = Transaction type (TX_TYPE_WITHDRAW or TX_TYPE_FASTCASH)
; Returns:  EAX = STATUS_OK | STATUS_ERR_*
;           EDX = Updated balance (unchanged on error)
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
    mov edx, (ACCOUNT PTR [esi]).balance        ; EDX = current balance

    ; Rule 1: Reject zero amount
    cmp ebx, 0
    je WdErrZero

    ; Rule 2: Reject above single-transaction ceiling
    cmp ebx, MAX_TX_AMOUNT
    ja WdErrMaxTx

    ; Rule 3: CRITICAL SAFEGUARD ? Compare amount with available balance first
    cmp ebx, edx
    ja WdErrInsufficient

    ; Rule 4: Check cumulative daily withdrawal limit
    mov eax, DAILY_WITHDRAW_LIMIT
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, eax
    jae WdErrDaily
    sub eax, (ACCOUNT PTR [esi]).dailyWithdrawn ; EAX = remaining daily quota
    cmp ebx, eax
    ja WdErrDaily

    ; --- Safe Arithmetic: Deduct Balance via SUB ---
    sub (ACCOUNT PTR [esi]).balance, ebx
    add (ACCOUNT PTR [esi]).dailyWithdrawn, ebx
    mov edx, (ACCOUNT PTR [esi]).balance        ; EDX = updated balance

    ; Compute currency note denominations via DIV engine
    mov eax, ebx
    call Cash_DispenseForWithdrawal

    ; Cache receipt metadata & record in Mini-Statement buffer
    mov gLastTxAmount, ebx
    mov gLastTxType, edi
    mov gLastTargetCard, 0

    push edx
    mov eax, edx                                ; EAX = balanceAfter
    mov edx, ebx                                ; EDX = amount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber     ; EBX = cardNumber
    mov ecx, edi                                ; ECX = txType
    call Hist_RecordTransaction
    pop edx

    mov eax, STATUS_OK
    jmp WdExit

WdErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp WdExit

WdErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp WdExit

WdErrInsufficient:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp WdExit

WdErrDaily:
    mov eax, STATUS_ERR_DAILY_LIMIT

WdExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Eng_Withdraw ENDP

; -----------------------------------------------------------------------------
; Eng_TransferFunds
; Atomically transfers funds from active account to another account in the
; ACCOUNT struct table, validating both sender balance and receiver ceiling.
;
; Receives: EAX = Amount to transfer
;           EBX = Target Card Number (e.g., 1002)
; Returns:  EAX = STATUS_OK | STATUS_ERR_*
;           EDX = Sender's updated balance
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Eng_TransferFunds PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ecx, eax                                ; ECX = transfer amount
    call Acct_GetActivePtr
    mov edi, esi                                ; EDI = &senderAccount
    mov edx, (ACCOUNT PTR [edi]).balance

    ; Validate amount bounds
    cmp ecx, 0
    je TfErrZero
    cmp ecx, MAX_TX_AMOUNT
    ja TfErrMaxTx

    ; Reject self-transfer
    cmp ebx, (ACCOUNT PTR [edi]).cardNumber
    je TfErrSameAcct

    ; Locate recipient account by card number
    mov eax, ebx
    call Acct_FindByCardNumber                  ; ESI = &recipientAccount, CF=1 if missing
    jc TfErrNotFound

    ; Check sender sufficient funds
    cmp ecx, (ACCOUNT PTR [edi]).balance
    ja TfErrInsufficient

    ; Check recipient balance ceiling (overflow-safe)
    mov eax, MAX_ACCOUNT_BALANCE
    sub eax, (ACCOUNT PTR [esi]).balance
    cmp ecx, eax
    ja TfErrMaxBal

    ; --- Atomic Balance Update ---
    sub (ACCOUNT PTR [edi]).balance, ecx
    add (ACCOUNT PTR [esi]).balance, ecx

    mov gLastTxAmount, ecx
    mov gLastTxType, TX_TYPE_TRANSFER_OUT
    mov gLastTargetCard, ebx

    ; Log outgoing entry for sender
    push esi
    mov eax, (ACCOUNT PTR [edi]).balance
    mov edx, ecx
    mov ebx, (ACCOUNT PTR [edi]).cardNumber
    mov ecx, TX_TYPE_TRANSFER_OUT
    call Hist_RecordTransaction
    pop esi

    ; Log incoming entry for recipient
    mov eax, (ACCOUNT PTR [esi]).balance
    mov edx, gLastTxAmount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber
    mov ecx, TX_TYPE_TRANSFER_IN
    call Hist_RecordTransaction

    mov edx, (ACCOUNT PTR [edi]).balance        ; Return sender's new balance in EDX
    mov eax, STATUS_OK
    jmp TfExit

TfErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp TfExit
TfErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp TfExit
TfErrSameAcct:
    mov eax, STATUS_ERR_SAME_ACCT
    jmp TfExit
TfErrNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp TfExit
TfErrInsufficient:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp TfExit
TfErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL

TfExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Eng_TransferFunds ENDP

; -----------------------------------------------------------------------------
; Eng_ChangePin
; Verifies current PIN and updates the active account's PIN if within 4-digit
; bounds (1000..9999).
;
; Receives: EAX = Current PIN, EBX = New PIN
; Returns:  EAX = STATUS_OK | STATUS_ERR_PIN_MISMATCH | STATUS_ERR_PIN_RANGE
; Preserves: ESI
; -----------------------------------------------------------------------------
Eng_ChangePin PROC
    push esi

    call Acct_GetActivePtr

    ; Verify current PIN
    cmp eax, (ACCOUNT PTR [esi]).pin
    jne CpMismatch

    ; Enforce 4-digit PIN range (1000..9999)
    cmp ebx, MIN_PIN_VALUE
    jb CpOutOfRange
    cmp ebx, MAX_PIN_VALUE
    ja CpOutOfRange

    mov (ACCOUNT PTR [esi]).pin, ebx

    cmp gAutoSaveEnabled, 1
    jne CpSuccess
    call Hist_SaveAccountsToFile

CpSuccess:
    mov eax, STATUS_OK
    jmp CpExit

CpMismatch:
    mov eax, STATUS_ERR_PIN_MISMATCH
    jmp CpExit

CpOutOfRange:
    mov eax, STATUS_ERR_PIN_RANGE

CpExit:
    pop esi
    ret
Eng_ChangePin ENDP
