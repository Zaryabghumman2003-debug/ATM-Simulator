; =============================================================================
; File:        src/cardless.asm
; Module:      M10 - Cardless OTP Withdrawal Simulation
; Description: Local simulation of cardless ATM cash withdrawal using 6-digit
;              one-time passcodes (OTP) with expiry timestamps, 3-attempt limits,
;              single-use invalidation, balance/daily-limit checks, and ATM
;              cash inventory verification. Never logs OTPs in audit files.
; =============================================================================

.data
    szClHdr             BYTE " |             CARDLESS WITHDRAWAL (LOCAL OTP SIMULATION)             |", 0
    szClSimNote         BYTE "   [Simulation] Local OTP workflow (no SMS/telecom network used).", 0
    szClOpt1            BYTE "     [1] Generate Temporary Cardless Withdrawal OTP", 0
    szClOpt2            BYTE "     [2] Redeem Cardless OTP & Dispense Cash", 0
    szClOpt0            BYTE "     [0] Return", 0
    szPromptClOpt       BYTE "   Select option (0-2): ", 0

    szPromptClAmt       BYTE "   Enter Cardless Withdrawal Amount (PKR): ", 0
    szClOtpGenOk        BYTE "   [OTP GENERATED] Temporary 6-Digit OTP : ", 0
    szClOtpExpiryLbl    BYTE "   Valid For (seconds)                   : ", 0
    szClOtpCardLbl      BYTE "   Bound Account Card                    : #", 0
    szClOtpWarn         BYTE "   [Security] Single-use only. Never stored in audit logs.", 0
    szClNoSlotErr       BYTE "   [ERROR] Maximum active OTP slots reached. Redeem or wait.", 0

    szPromptClCard      BYTE "   Enter Account Card Number : ", 0
    szPromptClOtp       BYTE "   Enter 6-Digit OTP Code    : ", 0
    szClRedeemOk        BYTE "   [SUCCESS] Cardless OTP verified! Dispensing cash...", 0
    szClAttLeft         BYTE "   Remaining OTP verification attempts: ", 0

    gOtpEntropySeed     DWORD 37A91C55h

.code

; -----------------------------------------------------------------------------
; Cardless_GenerateOtpCode (Internal)
; Generates a 6-digit OTP (100000..999999) using GetTickCount + XOR/SHL mix.
; Returns: EAX = 6-digit OTP
; -----------------------------------------------------------------------------
Cardless_GenerateOtpCode PROC
    push ebx
    push ecx
    push edx

    INVOKE GetTickCount
    xor eax, gOtpEntropySeed
    mov ebx, eax
    shl ebx, 7
    xor eax, ebx
    shr ebx, 3
    add eax, ebx
    add gOtpEntropySeed, 9E3779B9h
    xor eax, gOtpEntropySeed

    xor edx, edx
    mov ecx, 900000
    div ecx
    mov eax, edx
    add eax, 100000                             ; 100000..999999

    pop edx
    pop ecx
    pop ebx
    ret
Cardless_GenerateOtpCode ENDP

; -----------------------------------------------------------------------------
; Cardless_CreateOtp (Pure Logic)
; Validates account, balance, daily limit, and ATM cash before issuing OTP.
;
; Receives: EAX = cardNumber, EBX = amount
; Returns:  EAX = STATUS_OK | STATUS_ERR_*, EDX = generated OTP code (on OK)
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Cardless_CreateOtp PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ecx, eax                                ; ECX = cardNumber
    call Acct_FindByCardNumber                  ; ESI = &account
    jc ClCrNotFnd

    call Hist_RefreshAccountDailyLimits
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne ClCrFail

    cmp ebx, 0
    je ClCrZero
    cmp ebx, gSysConfig.maxSingleTxAmount
    ja ClCrMaxTx
    cmp ebx, (ACCOUNT PTR [esi]).balance
    ja ClCrInsuff

    mov eax, (ACCOUNT PTR [esi]).balance
    sub eax, ebx
    cmp eax, gSysConfig.minAccountBalance
    jb ClCrMinBal

    mov eax, gSysConfig.dailyWithdrawLimit
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, eax
    jae ClCrDaily
    sub eax, (ACCOUNT PTR [esi]).dailyWithdrawn
    cmp ebx, eax
    ja ClCrDaily

    mov eax, ebx
    call Cash_CanDispenseAmount
    jc ClCrAtmCash

    ; Find free or expired/used slot in gOtpTable
    call Sys_GetEpochSeconds
    mov edi, eax                                ; EDI = nowEpoch
    xor edx, edx
    mov esi, OFFSET gOtpTable
ClFindSlot:
    cmp edx, MAX_ACTIVE_OTPS
    jae ClNoSlot

    test (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_ACTIVE
    jz ClSlotFound
    ; Reclaim if expired
    cmp edi, (OTP_RECORD PTR [esi]).expiryEpoch
    ja ClSlotFound

    add esi, SIZEOF OTP_RECORD
    inc edx
    jmp ClFindSlot

ClSlotFound:
    call Cardless_GenerateOtpCode               ; EAX = 6-digit OTP
    mov (OTP_RECORD PTR [esi]).otpCode, eax
    mov (OTP_RECORD PTR [esi]).cardNumber, ecx
    mov (OTP_RECORD PTR [esi]).amount, ebx
    add edi, gSysConfig.otpExpirySec
    mov (OTP_RECORD PTR [esi]).expiryEpoch, edi
    mov (OTP_RECORD PTR [esi]).attemptsLeft, MAX_OTP_ATTEMPTS
    mov (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_ACTIVE

    ; Audit OTP generation (NEVER passes OTP code!)
    push eax
    mov eax, ecx
    mov esi, ebx
    mov ebx, OP_CARDLESS_OTP
    mov ecx, STATUS_OK
    xor edx, edx
    call Sec_LogAuditEvent
    pop edx                                     ; EDX = OTP code for caller UI

    mov eax, STATUS_OK
    jmp ClCrExit

ClCrNotFnd:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp ClCrFail
ClCrZero:
    mov eax, STATUS_ERR_ZERO
    jmp ClCrFail
ClCrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp ClCrFail
ClCrInsuff:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp ClCrFail
ClCrMinBal:
    mov eax, STATUS_ERR_MIN_BAL
    jmp ClCrFail
ClCrDaily:
    mov eax, STATUS_ERR_DAILY_LIMIT
    jmp ClCrFail
ClCrAtmCash:
    mov eax, STATUS_ERR_ATM_CASH
    jmp ClCrFail
ClNoSlot:
    mov eax, STATUS_ERR_ACCT_FULL
ClCrFail:
    xor edx, edx
ClCrExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Cardless_CreateOtp ENDP

; -----------------------------------------------------------------------------
; Cardless_RedeemOtp (Pure Logic)
; Validates OTP, expiry, attempt limit, single-use, balance, and ATM cash;
; executes cardless withdrawal and invalidates OTP.
;
; Receives: EAX = cardNumber, EBX = enteredOtp
; Returns:  EAX = STATUS_OK | STATUS_ERR_*
;           EDX = amount withdrawn (on OK) OR attemptsLeft (on OTP mismatch)
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Cardless_RedeemOtp PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ecx, eax                                ; ECX = cardNumber
    call Sys_GetEpochSeconds
    mov edi, eax                                ; EDI = nowEpoch

    ; Search gOtpTable for latest matching cardNumber slot
    xor edx, edx
    mov esi, OFFSET gOtpTable
    xor eax, eax                                ; Best match ptr = 0
ClSearchOtp:
    cmp edx, MAX_ACTIVE_OTPS
    jae ClSearchDone
    cmp (OTP_RECORD PTR [esi]).cardNumber, ecx
    jne ClNextSearch
    mov eax, esi                                ; Found slot for this card
    test (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_ACTIVE
    jnz ClSlotPicked
ClNextSearch:
    add esi, SIZEOF OTP_RECORD
    inc edx
    jmp ClSearchOtp

ClSearchDone:
    cmp eax, 0
    je ClErrOtpNotFnd
    mov esi, eax

ClSlotPicked:
    ; Check already used?
    test (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_USED
    jnz ClErrUsed
    test (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_EXPIRED
    jnz ClErrExpired
    test (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_ACTIVE
    jz ClErrOtpNotFnd

    ; Check expiry time
    cmp edi, (OTP_RECORD PTR [esi]).expiryEpoch
    jbe ClCheckAttempts
    and (OTP_RECORD PTR [esi]).stateFlags, NOT OTP_FLAG_ACTIVE
    or (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_EXPIRED
    jmp ClErrExpired

ClCheckAttempts:
    cmp (OTP_RECORD PTR [esi]).attemptsLeft, 0
    je ClErrAttempts

    ; Compare entered OTP (EBX) against stored otpCode
    cmp ebx, (OTP_RECORD PTR [esi]).otpCode
    je ClOtpMatched

    dec (OTP_RECORD PTR [esi]).attemptsLeft
    push (OTP_RECORD PTR [esi]).attemptsLeft
    mov eax, ecx
    mov ebx, SEC_EVT_OTP_FAIL
    mov ecx, 2
    xor edx, edx
    call Sec_LogSecurityEvent
    pop edx                                     ; EDX = attemptsLeft

    cmp edx, 0
    jne ClErrOtpBadCode
    and (OTP_RECORD PTR [esi]).stateFlags, NOT OTP_FLAG_ACTIVE
    or (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_EXPIRED
    jmp ClErrAttempts

ClOtpMatched:
    mov ebx, (OTP_RECORD PTR [esi]).amount      ; EBX = withdrawal amount
    push esi                                    ; Save &OTP_RECORD

    ; Lookup account and re-validate balance, status, daily limit, ATM cash
    mov eax, ecx
    call Acct_FindByCardNumber                  ; ESI = &account
    jc ClRedeemMissingAcct
    call Hist_RefreshAccountDailyLimits
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne ClRedeemBlocked

    cmp ebx, (ACCOUNT PTR [esi]).balance
    ja ClRedeemInsuff
    mov eax, (ACCOUNT PTR [esi]).balance
    sub eax, ebx
    cmp eax, gSysConfig.minAccountBalance
    jb ClRedeemMinBal

    mov eax, gSysConfig.dailyWithdrawLimit
    cmp (ACCOUNT PTR [esi]).dailyWithdrawn, eax
    jae ClRedeemDaily
    sub eax, (ACCOUNT PTR [esi]).dailyWithdrawn
    cmp ebx, eax
    ja ClRedeemDaily

    mov eax, ebx
    call Cash_CanDispenseAmount
    jc ClRedeemAtmCash

    ; Execute withdrawal atomically
    mov edi, (ACCOUNT PTR [esi]).balance        ; EDI = balanceBefore
    sub (ACCOUNT PTR [esi]).balance, ebx
    add (ACCOUNT PTR [esi]).dailyWithdrawn, ebx
    mov edx, (ACCOUNT PTR [esi]).balance        ; EDX = balanceAfter

    mov eax, ebx
    call Cash_DispenseForWithdrawal

    ; Update receipt globals & record transaction
    mov gLastTxAmount, ebx
    mov gLastTxType, TX_TYPE_CARDLESS_WD
    mov gLastTargetCard, 0
    mov gLastTxFee, 0

    push edx
    mov eax, TX_TYPE_CARDLESS_WD
    xor ecx, ecx
    call Sec_EvaluateSuspiciousTx
    mov gTxTempFlags, TX_FLAG_CARDLESS
    cmp eax, 1
    jne ClNoSusp
    or gTxTempFlags, TX_FLAG_SUSPICIOUS
ClNoSusp:
    pop eax                                     ; EAX = balanceAfter
    push ebx                                    ; Save amount
    mov edx, ebx                                ; amount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber     ; cardNumber
    mov ecx, TX_TYPE_CARDLESS_WD
    xor esi, esi
    call Hist_RecordTransactionEx
    mov gLastTxId, eax
    mov gLastTxCardNumber, ebx
    inc gSessionTxCount

    ; Audit log (never logs OTP!)
    push eax
    mov edx, eax
    mov eax, ebx
    mov ebx, OP_TX_SUCCESS
    mov ecx, STATUS_OK
    mov esi, gLastTxAmount
    call Sec_LogAuditEvent
    pop eax
    pop edx                                     ; EDX = amount withdrawn

    ; Invalidate OTP (single-use)
    pop esi                                     ; Restore &OTP_RECORD
    and (OTP_RECORD PTR [esi]).stateFlags, NOT OTP_FLAG_ACTIVE
    or (OTP_RECORD PTR [esi]).stateFlags, OTP_FLAG_USED
    mov (OTP_RECORD PTR [esi]).otpCode, 0       ; Wipe secret from RAM

    mov eax, STATUS_OK
    jmp ClRedExit

ClRedeemMissingAcct:
    pop esi
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp ClRedFail
ClRedeemBlocked:
    pop esi
    jmp ClRedFail
ClRedeemInsuff:
    pop esi
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp ClRedFail
ClRedeemMinBal:
    pop esi
    mov eax, STATUS_ERR_MIN_BAL
    jmp ClRedFail
ClRedeemDaily:
    pop esi
    mov eax, STATUS_ERR_DAILY_LIMIT
    jmp ClRedFail
ClRedeemAtmCash:
    pop esi
    mov eax, STATUS_ERR_ATM_CASH
    jmp ClRedFail

ClErrOtpNotFnd:
    mov eax, STATUS_ERR_OTP_INVALID
    jmp ClRedFail
ClErrUsed:
    mov eax, STATUS_ERR_OTP_USED
    jmp ClRedFail
ClErrExpired:
    mov eax, STATUS_ERR_OTP_EXPIRED
    jmp ClRedFail
ClErrAttempts:
    mov eax, STATUS_ERR_OTP_ATTEMPTS
    jmp ClRedFail
ClErrOtpBadCode:
    mov eax, STATUS_ERR_OTP_INVALID
    jmp ClRedExit
ClRedFail:
    xor edx, edx
ClRedExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Cardless_RedeemOtp ENDP

; -----------------------------------------------------------------------------
; Cardless_UI_RedeemFlow
; Standalone redeem flow (usable from both logged-in Hub and Welcome screen).
; -----------------------------------------------------------------------------
Cardless_UI_RedeemFlow PROC
    pushad

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szClHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szClSimNote
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptClCard
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc ClRedBadInp
    mov ebx, eax                                ; EBX = cardNumber

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptClOtp
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc ClRedBadInp

    push eax
    mov eax, ebx                                ; cardNumber
    pop ebx                                     ; enteredOtp
    push eax                                    ; Save cardNumber
    call Cardless_RedeemOtp
    pop ecx                                     ; ECX = cardNumber
    cmp eax, STATUS_OK
    jne ClRedErr

    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szClRedeemOk
    call WriteString
    call Crlf
    call UI_ShowLowCashWarningIfNeeded
    call UI_PrintNoteBreakdown

    ; Print receipt temporarily binding active index if redeemed from login screen
    push gActiveAccountIdx
    mov eax, ecx
    call Acct_FindByCardNumber
    jc SkipClRcpt
    mov gActiveAccountIdx, eax
    call UI_PrintLastReceipt
SkipClRcpt:
    pop gActiveAccountIdx
    call UI_Pause
    jmp ClRedUiDone

ClRedBadInp:
    mov eax, 99
ClRedErr:
    push edx
    call UI_ShowEngineError
    pop edx
    cmp eax, STATUS_ERR_OTP_INVALID
    jne SkipOtpAttLine
    cmp edx, 0
    je SkipOtpAttLine
    mov eax, THEME_WARNING
    call SetTextColor
    push edx
    mov edx, OFFSET szClAttLeft
    call WriteString
    pop eax
    call WriteDec
    call Crlf
SkipOtpAttLine:
    call UI_Pause
ClRedUiDone:
    popad
    ret
Cardless_UI_RedeemFlow ENDP

; -----------------------------------------------------------------------------
; Cardless_UI_Menu
; Logged-in Customer Cardless Withdrawal submenu.
; -----------------------------------------------------------------------------
Cardless_UI_Menu PROC
    pushad

ClMenuLoop:
    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szClHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szClSimNote
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szClOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szClOpt2
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szClOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptClOpt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc ClMenuInv
    cmp eax, 0
    je ClMenuDone
    cmp eax, 1
    je DoGenOtp
    cmp eax, 2
    je DoRedOtp

ClMenuInv:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp ClMenuLoop

DoGenOtp:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptClAmt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc ClGenBadInp
    mov ebx, eax

    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call Cardless_CreateOtp
    cmp eax, STATUS_OK
    jne ClGenErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szClOtpGenOk
    call WriteString
    pop eax
    call WriteDec
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szClOtpCardLbl
    call WriteString
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    mov edx, OFFSET szClOtpExpiryLbl
    call WriteString
    mov eax, gSysConfig.otpExpirySec
    call WriteDec
    call Crlf

    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szClOtpWarn
    call WriteString
    call Crlf
    call UI_Pause
    jmp ClMenuLoop

ClGenBadInp:
    mov eax, 99
ClGenErr:
    call UI_ShowEngineError
    call UI_Pause
    jmp ClMenuLoop

DoRedOtp:
    call Cardless_UI_RedeemFlow
    jmp ClMenuLoop

ClMenuDone:
    popad
    ret
Cardless_UI_Menu ENDP
