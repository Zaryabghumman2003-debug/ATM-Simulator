; =============================================================================
; File:        src/account_manager.asm
; Module:      M9 - Customer Account Management Engine & UI
; Description: Implements full account lifecycle management:
;              - Create customer account with unique card# & validation
;              - Duplicate card number prevention
;              - Activate / Deactivate / Freeze / Unfreeze / Admin Unlock
;              - Delete account with confirmation & array compaction
;              - Search accounts by Card Number or Customer Name (case-insens.)
;              - Detailed account inspector (no PINs exposed)
; =============================================================================

.data
    szAcctDetHdr        BYTE " |                        ACCOUNT DETAILS                             |", 0
    szAcctCardLbl       BYTE "   Card Number        : #", 0
    szAcctNameLbl       BYTE "   Account Holder     : ", 0
    szAcctTypeLbl       BYTE "   Account Type       : ", 0
    szAcctBalLbl        BYTE "   Current Balance    : PKR ", 0
    szAcctStatLbl       BYTE "   Account Status     : ", 0
    szAcctFailLbl       BYTE "   Failed PIN Tries   : ", 0
    szAcctWdLbl         BYTE "   Daily Withdrawn    : PKR ", 0
    szAcctDepLbl        BYTE "   Daily Deposited    : PKR ", 0
    szAcctTfLbl         BYTE "   Daily Transferred  : PKR ", 0
    szAcctFlagReview    BYTE " [FLAGGED FOR REVIEW]", 0

    szStatActiveStr     BYTE "ACTIVE", 0
    szStatInactiveStr   BYTE "INACTIVE", 0
    szStatFrozenStr     BYTE "FROZEN", 0
    szStatLockedStr     BYTE "LOCKED", 0

    ; Account Creation & Search Strings
    szAcctNewHdr        BYTE " |                     CREATE NEW CUSTOMER ACCOUNT                    |", 0
    szPromptNewName     BYTE "   Enter Customer Full Name     : ", 0
    szPromptNewType     BYTE "   Account Type [1=Savings, 2=Current]: ", 0
    szPromptNewInitPin  BYTE "   Set Initial 4-Digit PIN      : ", 0
    szPromptNewInitBal  BYTE "   Initial Opening Deposit (PKR): ", 0
    szOkAcctCreated     BYTE "   [SUCCESS] Account created! Assigned Card Number: #", 0

    szPromptSearchName  BYTE "   Enter Name Query (partial)   : ", 0
    szSearchHdr         BYTE " |                      ACCOUNT SEARCH RESULTS                        |", 0
    szNoAcctMatch       BYTE "   No matching accounts found.", 0
    szAllAcctsHdr       BYTE " |                     ALL REGISTERED ACCOUNTS                        |", 0
    szAllAcctsCols      BYTE "   CARD# | HOLDER NAME                  | TYPE    | BALANCE   | STATUS", 0
    szAllAcctsRule      BYTE "   ------+------------------------------+---------+-----------+---------", 0

    szTempNameBuf       BYTE NAME_MAX_LEN DUP(0)
    szTempSearchBuf     BYTE NAME_MAX_LEN DUP(0)

.code

; -----------------------------------------------------------------------------
; AcctMgr_StrContainsInsensitive (Internal)
; Checks if substring at EDI appears inside string at ESI (case-insensitive).
; Returns: CF = 0 if match found, CF = 1 if no match
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
AcctMgr_StrContainsInsensitive PROC
    push eax
    push ebx
    push ecx
    push edx
    push esi
    push edi

    cmp BYTE PTR [edi], 0
    je SubFound

OuterScan:
    cmp BYTE PTR [esi], 0
    je SubNotFound

    mov ebx, esi
    mov edx, edi
InnerMatch:
    mov al, BYTE PTR [edx]
    cmp al, 0
    je SubFound

    mov cl, BYTE PTR [ebx]
    cmp cl, 0
    je SubNotFound

    ; Normalize AL and CL to uppercase
    cmp al, 'a'
    jb NoUpA
    cmp al, 'z'
    ja NoUpA
    sub al, 32
NoUpA:
    cmp cl, 'a'
    jb NoUpC
    cmp cl, 'z'
    ja NoUpC
    sub cl, 32
NoUpC:
    cmp al, cl
    jne NextOuter
    inc ebx
    inc edx
    jmp InnerMatch

NextOuter:
    inc esi
    jmp OuterScan

SubFound:
    clc
    jmp SubDone
SubNotFound:
    stc
SubDone:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
AcctMgr_StrContainsInsensitive ENDP

; -----------------------------------------------------------------------------
; AcctMgr_CreateAccount (Pure Logic)
; Creates a new customer account, generating a unique cardNumber if EAX = 0
; or validating uniqueness if EAX != 0.
;
; Receives: EAX = Desired cardNumber (0 = auto-generate unique)
;           EBX = Initial 4-digit PIN (1000..9999)
;           ECX = Initial deposit (PKR)
;           EDX = Pointer to null-terminated holderName
;           EDI = Account type flag (1 = Savings, 2 = Current)
; Returns:  EAX = STATUS_OK | STATUS_ERR_*, EDX = Assigned cardNumber on OK
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
AcctMgr_CreateAccount PROC
    push ebx
    push ecx
    push esi
    push edi

    cmp gAccountCount, MAX_ACCOUNTS
    jae ErrFull

    ; Validate name non-empty
    cmp edx, 0
    je ErrBadName
    cmp BYTE PTR [edx], 0
    je ErrBadName

    ; Validate PIN range
    cmp ebx, MIN_PIN_VALUE
    jb ErrPinRng
    cmp ebx, MAX_PIN_VALUE
    ja ErrPinRng

    ; Validate initial balance bounds
    cmp ecx, gSysConfig.minAccountBalance
    jb ErrMinBal
    cmp ecx, MAX_ACCOUNT_BALANCE
    ja ErrMaxBal

    ; Determine card number
    cmp eax, 0
    jne CheckExplicitCard

AutoGenLoop:
    mov eax, gSysConfig.nextCardNo
    inc gSysConfig.nextCardNo
    push eax
    call Acct_FindByCardNumber
    pop eax
    jnc AutoGenLoop                             ; Keep incrementing if already used
    jmp GotUniqueCard

CheckExplicitCard:
    cmp eax, 1000
    jb ErrBadName
    push eax
    call Acct_FindByCardNumber
    pop eax
    jnc ErrDupCard                              ; Duplicate prevented!

GotUniqueCard:
    push eax                                    ; Save assigned cardNumber
    push edx                                    ; Save holderName ptr
    push edi                                    ; Save acctType flag

    mov eax, gAccountCount
    call Acct_GetPtrByIndex                     ; ESI = &gAccounts[gAccountCount]

    ; Zero struct
    push edi
    push ecx
    mov edi, esi
    mov ecx, SIZEOF ACCOUNT
    xor al, al
    cld
    rep stosb
    pop ecx
    pop edi

    pop edi                                     ; acctType flag
    pop edx                                     ; holderName ptr
    pop eax                                     ; assigned cardNumber

    mov (ACCOUNT PTR [esi]).cardNumber, eax
    mov (ACCOUNT PTR [esi]).pin, ebx
    mov (ACCOUNT PTR [esi]).pinHistory[0], ebx
    mov (ACCOUNT PTR [esi]).balance, ecx
    mov (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE

    push eax
    push edx
    call Sys_GetPackedDateTime
    mov (ACCOUNT PTR [esi]).lastTxDate, eax
    pop edx
    pop eax

    push eax
    INVOKE Str_copy, edx, ADDR (ACCOUNT PTR [esi]).holderName
    cmp edi, 2
    je UseCurrentType
    INVOKE Str_copy, ADDR szTypeSavings, ADDR (ACCOUNT PTR [esi]).accountType
    jmp TypeCopied
UseCurrentType:
    INVOKE Str_copy, ADDR szTypeCurrent, ADDR (ACCOUNT PTR [esi]).accountType
TypeCopied:
    pop eax

    inc gAccountCount

    ; Audit log account creation (never logs PIN!)
    push eax
    push ecx
    mov ebx, OP_ACCT_CREATE
    mov esi, ecx                                ; amount = initial deposit
    mov ecx, STATUS_OK
    xor edx, edx
    call Sec_LogAuditEvent
    pop ecx
    pop eax

    cmp gAutoSaveEnabled, 1
    jne CreateRetOk
    push eax
    call Hist_SaveAccountsToFile
    pop eax

CreateRetOk:
    mov edx, eax                                ; Return assigned cardNumber in EDX
    mov eax, STATUS_OK
    jmp CreateExit

ErrFull:
    mov eax, STATUS_ERR_ACCT_FULL
    jmp CreateFail
ErrBadName:
    mov eax, STATUS_ERR_INVALID_NAME
    jmp CreateFail
ErrPinRng:
    mov eax, STATUS_ERR_PIN_RANGE
    jmp CreateFail
ErrMinBal:
    mov eax, STATUS_ERR_MIN_BAL
    jmp CreateFail
ErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL
    jmp CreateFail
ErrDupCard:
    mov eax, STATUS_ERR_DUPLICATE_ACCT
CreateFail:
    xor edx, edx
CreateExit:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
AcctMgr_CreateAccount ENDP

; -----------------------------------------------------------------------------
; AcctMgr_SetFreezeState (Pure Logic)
; Receives: EAX = cardNumber, EBX = 1 (Freeze) or 0 (Unfreeze)
; Returns:  EAX = STATUS_OK | STATUS_ERR_ACCT_NOT_FND
; -----------------------------------------------------------------------------
AcctMgr_SetFreezeState PROC
    push ebx
    push ecx
    push edx
    push esi

    push ebx
    call Acct_FindByCardNumber
    pop ebx
    jc FrzNotFound

    cmp ebx, 1
    je DoFreezeBit

    and (ACCOUNT PTR [esi]).statusFlags, NOT ACCT_FLAG_FROZEN
    mov ebx, OP_ACCT_UNFREEZE
    jmp FrzAudit

DoFreezeBit:
    or (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_FROZEN
    push eax
    mov ebx, SEC_EVT_ADMIN_FREEZE
    mov ecx, 2
    xor edx, edx
    call Sec_LogSecurityEvent
    pop eax
    mov ebx, OP_ACCT_FREEZE

FrzAudit:
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    cmp gAutoSaveEnabled, 1
    jne FrzOk
    call Hist_SaveAccountsToFile
FrzOk:
    mov eax, STATUS_OK
    jmp FrzExit

FrzNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
FrzExit:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
AcctMgr_SetFreezeState ENDP

; -----------------------------------------------------------------------------
; AcctMgr_SetActiveState (Pure Logic)
; Receives: EAX = cardNumber, EBX = 1 (Activate) or 0 (Deactivate)
; Returns:  EAX = STATUS_OK | STATUS_ERR_ACCT_NOT_FND
; -----------------------------------------------------------------------------
AcctMgr_SetActiveState PROC
    push ebx
    push ecx
    push edx
    push esi

    push ebx
    call Acct_FindByCardNumber
    pop ebx
    jc ActNotFound

    cmp ebx, 1
    je DoActBit
    and (ACCOUNT PTR [esi]).statusFlags, NOT ACCT_FLAG_ACTIVE
    jmp ActAudit
DoActBit:
    or (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
ActAudit:
    mov ebx, OP_ACCT_STATUS
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    cmp gAutoSaveEnabled, 1
    jne ActOk
    call Hist_SaveAccountsToFile
ActOk:
    mov eax, STATUS_OK
    jmp ActExit
ActNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
ActExit:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
AcctMgr_SetActiveState ENDP

; -----------------------------------------------------------------------------
; AcctMgr_AdminUnlock (Pure Logic)
; Clears PIN lock, temp lock epoch, failedAttempts, and review flag.
; Receives: EAX = cardNumber
; Returns:  EAX = STATUS_OK | STATUS_ERR_ACCT_NOT_FND
; -----------------------------------------------------------------------------
AcctMgr_AdminUnlock PROC
    push ebx
    push ecx
    push edx
    push esi

    call Acct_FindByCardNumber
    jc UnlNotFound

    and (ACCOUNT PTR [esi]).statusFlags, NOT (ACCT_FLAG_LOCKED OR ACCT_FLAG_REVIEW)
    mov (ACCOUNT PTR [esi]).isLocked, 0
    mov (ACCOUNT PTR [esi]).failedAttempts, 0
    mov (ACCOUNT PTR [esi]).lockUntilEpoch, 0

    mov ebx, OP_ADMIN_UNLOCK
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    cmp gAutoSaveEnabled, 1
    jne UnlOk
    call Hist_SaveAccountsToFile
UnlOk:
    mov eax, STATUS_OK
    jmp UnlExit
UnlNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
UnlExit:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
AcctMgr_AdminUnlock ENDP

; -----------------------------------------------------------------------------
; AcctMgr_DeleteAccount (Pure Logic)
; Removes account at cardNumber EAX (must have > 1 account remaining).
; Receives: EAX = cardNumber
; Returns:  EAX = STATUS_OK | STATUS_ERR_ACCT_NOT_FND | STATUS_ERR_CANCELLED
; -----------------------------------------------------------------------------
AcctMgr_DeleteAccount PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    cmp gAccountCount, 1
    jbe DelDenied

    mov ebx, eax                                ; Save cardNumber
    call Acct_FindByCardNumber                  ; EAX = idx, ESI = ptr
    jc DelNotFound

    ; Shift remaining records left by 1 slot
    mov ecx, gAccountCount
    dec ecx
    sub ecx, eax                                ; ECX = slots after deleted index
    cmp ecx, 0
    je DelNoShift

    push eax
    mov edi, esi                                ; Dest = &gAccounts[idx]
    add esi, SIZEOF ACCOUNT                     ; Src  = &gAccounts[idx+1]
    mov eax, SIZEOF ACCOUNT
    mul ecx
    mov ecx, eax                                ; ECX = bytes to shift
    cld
    rep movsb
    pop eax

DelNoShift:
    dec gAccountCount
    ; Adjust gActiveAccountIdx if needed
    cmp gActiveAccountIdx, eax
    jb DelIdxOk
    cmp gActiveAccountIdx, 0
    je DelIdxOk
    dec gActiveAccountIdx
DelIdxOk:
    ; Zero trailing vacated slot
    mov eax, gAccountCount
    call Acct_GetPtrByIndex
    mov edi, esi
    mov ecx, SIZEOF ACCOUNT
    xor al, al
    cld
    rep stosb

    mov eax, ebx                                ; cardNumber
    mov ebx, OP_ACCT_DELETE
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    cmp gAutoSaveEnabled, 1
    jne DelOk
    call Hist_SaveAccountsToFile
DelOk:
    mov eax, STATUS_OK
    jmp DelExit

DelDenied:
    mov eax, STATUS_ERR_CANCELLED
    jmp DelExit
DelNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
DelExit:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
AcctMgr_DeleteAccount ENDP

; -----------------------------------------------------------------------------
; AcctMgr_PrintStatusBadge (Internal UI)
; Receives: ESI = Pointer to ACCOUNT struct
; -----------------------------------------------------------------------------
AcctMgr_PrintStatusBadge PROC
    push eax
    push edx

    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
    jz PrInact
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_FROZEN
    jnz PrFroz
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_LOCKED
    jnz PrLock
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    je PrLock

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szStatActiveStr
    call WriteString
    jmp ChkRevBadge
PrInact:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStatInactiveStr
    call WriteString
    jmp ChkRevBadge
PrFroz:
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szStatFrozenStr
    call WriteString
    jmp ChkRevBadge
PrLock:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szStatLockedStr
    call WriteString
ChkRevBadge:
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_REVIEW
    jz DonePrBadge
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szAcctFlagReview
    call WriteString
DonePrBadge:
    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
AcctMgr_PrintStatusBadge ENDP

; -----------------------------------------------------------------------------
; AcctMgr_UI_PrintAccountRow (Internal)
; Receives: ESI = Pointer to ACCOUNT struct
; -----------------------------------------------------------------------------
AcctMgr_UI_PrintAccountRow PROC
    push eax
    push ecx
    push edx
    push esi

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szHash
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ecx, 5
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString

    ; Print holderName padded to 28 chars
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    INVOKE Str_length, edx
    mov ecx, 28
    sub ecx, eax
    jbe SkipNamePad
NamePadLoop:
    mov al, ' '
    call WriteChar
    loop NamePadLoop
SkipNamePad:

    mov edx, OFFSET szColSep
    call WriteString

    lea edx, (ACCOUNT PTR [esi]).accountType
    call WriteString
    mov al, ' '
    call WriteChar
    mov edx, OFFSET szColSep
    call WriteString

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov eax, (ACCOUNT PTR [esi]).balance
    mov ecx, 9
    call UI_PrintPaddedUint

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szColSep
    call WriteString
    call AcctMgr_PrintStatusBadge
    call Crlf

    pop esi
    pop edx
    pop ecx
    pop eax
    ret
AcctMgr_UI_PrintAccountRow ENDP

; -----------------------------------------------------------------------------
; AcctMgr_UI_ViewDetails
; Displays complete details of account at ESI (never shows PIN).
; Receives: ESI = Pointer to ACCOUNT
; -----------------------------------------------------------------------------
AcctMgr_UI_ViewDetails PROC
    push eax
    push edx

    call Hist_RefreshAccountDailyLimits
    call UI_ClearAndBanner

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAcctDetHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szAcctCardLbl
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    mov edx, OFFSET szAcctNameLbl
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    call Crlf

    mov edx, OFFSET szAcctTypeLbl
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).accountType
    call WriteString
    call Crlf

    mov edx, OFFSET szAcctBalLbl
    call WriteString
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov eax, (ACCOUNT PTR [esi]).balance
    call WriteDec
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szAcctStatLbl
    call WriteString
    call AcctMgr_PrintStatusBadge
    call Crlf

    mov edx, OFFSET szAcctFailLbl
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).failedAttempts
    call WriteDec
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAcctWdLbl
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).dailyWithdrawn
    call WriteDec
    call Crlf

    mov edx, OFFSET szAcctDepLbl
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).dailyDeposited
    call WriteDec
    call Crlf

    mov edx, OFFSET szAcctTfLbl
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).dailyTransferred
    call WriteDec
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
AcctMgr_UI_ViewDetails ENDP

; -----------------------------------------------------------------------------
; AcctMgr_UI_ListAllAccounts
; Renders aligned table of all accounts in gAccounts.
; -----------------------------------------------------------------------------
AcctMgr_UI_ListAllAccounts PROC
    pushad

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAllAcctsHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAllAcctsCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAllAcctsRule
    call WriteString
    call Crlf

    xor ecx, ecx
    mov esi, OFFSET gAccounts
ListAllLoop:
    cmp ecx, gAccountCount
    jae ListAllDone
    call AcctMgr_UI_PrintAccountRow
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp ListAllLoop

ListAllDone:
    popad
    ret
AcctMgr_UI_ListAllAccounts ENDP

; -----------------------------------------------------------------------------
; AcctMgr_UI_SearchByName
; Searches accounts by partial case-insensitive customer name.
; -----------------------------------------------------------------------------
AcctMgr_UI_SearchByName PROC
    pushad

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szSearchHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    mov edx, OFFSET szPromptSearchName
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szTempSearchBuf
    mov ecx, NAME_MAX_LEN
    call Val_ReadStringLine
    jc SearchNoRes

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAllAcctsCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAllAcctsRule
    call WriteString
    call Crlf

    xor ecx, ecx
    xor ebx, ebx                                ; Match counter
    mov esi, OFFSET gAccounts
    mov edi, OFFSET szTempSearchBuf

SearchLoop:
    cmp ecx, gAccountCount
    jae SearchFinish

    push esi
    lea esi, (ACCOUNT PTR [esi]).holderName
    call AcctMgr_StrContainsInsensitive
    pop esi
    jc SearchNext

    call AcctMgr_UI_PrintAccountRow
    inc ebx

SearchNext:
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp SearchLoop

SearchFinish:
    cmp ebx, 0
    jne SearchDone
SearchNoRes:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szNoAcctMatch
    call WriteString
    call Crlf
SearchDone:
    call UI_Pause
    popad
    ret
AcctMgr_UI_SearchByName ENDP

; -----------------------------------------------------------------------------
; AcctMgr_UI_CreateAccountDialog
; Interactive wizard for Admin to create a new customer account.
; -----------------------------------------------------------------------------
AcctMgr_UI_CreateAccountDialog PROC
    pushad

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAcctNewHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    mov edx, OFFSET szPromptNewName
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szTempNameBuf
    mov ecx, NAME_MAX_LEN
    call Val_ReadStringLine
    jc CreateBadName

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptNewType
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CreateBadInput
    mov edi, eax                                ; EDI = 1 or 2

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptNewInitPin
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc CreateBadPin
    mov ebx, eax                                ; EBX = initial PIN

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptNewInitBal
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CreateBadInput
    mov ecx, eax                                ; ECX = initial deposit

    xor eax, eax                                ; 0 = auto-generate unique card#
    mov edx, OFFSET szTempNameBuf
    call AcctMgr_CreateAccount
    cmp eax, STATUS_OK
    jne CreateEngErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkAcctCreated
    call WriteString
    pop eax
    call WriteDec
    call Crlf
    call UI_Pause
    jmp CreateDlgDone

CreateBadName:
    mov eax, STATUS_ERR_INVALID_NAME
    jmp CreateEngErr
CreateBadPin:
    mov eax, STATUS_ERR_PIN_RANGE
    jmp CreateEngErr
CreateBadInput:
    mov eax, 99
CreateEngErr:
    call UI_ShowEngineError
    call UI_Pause
CreateDlgDone:
    popad
    ret
AcctMgr_UI_CreateAccountDialog ENDP
