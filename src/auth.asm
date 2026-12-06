; =============================================================================
; File:        src/auth.asm
; Module:      M4 - Masked PIN Pad, Multi-Account Card Selector & Auth Flow
; Description: Implements hardware-style masked 4-digit PIN entry (****) with
;              Backspace & Escape (CLEAR) support, Tab-key multi-account card
;              switching (Cards 1001..1005), 3-attempt card lock enforcement,
;              and authenticated PIN change UI.
; =============================================================================

.data
    szAuthHeader        BYTE " |                   CARD AUTHENTICATION TERMINAL                     |", 0
    szInsertedCard      BYTE "   Inserted Card : #", 0
    szInsertedHolder    BYTE " (", 0
    szCloseParen        BYTE ")", 0
    szTabHint           BYTE "   [Tip] Press TAB before typing to insert another card (1001-1005)", 0
    szKeypadHint        BYTE "   [Keypad] Digits 0-9 | BACKSPACE: Erase | ESC: Clear | ENTER: Submit", 0
    szEnterPinPrompt    BYTE "   Enter 4-Digit PIN: ", 0
    szAttemptsLeft      BYTE "   Remaining attempts before card lock: ", 0
    szPinLenErr         BYTE "   [ERROR] PIN must be a 4-digit number.", 0
    szMaskedEcho        BYTE "****", 0

    ; Card Switcher Dialog Strings
    szCardListHdr       BYTE " |                  AVAILABLE DEMO BANKING CARDS                      |", 0
    szCardRowPrefix     BYTE "     Card #", 0
    szCardDash          BYTE "  -  ", 0
    szBadgeActive       BYTE "  [ACTIVE]", 0
    szBadgeLocked       BYTE "  [LOCKED]", 0
    szPromptCardNo      BYTE "   Enter Card Number to insert (1001-1005): ", 0
    szCardSwitched      BYTE "   [OK] Card inserted successfully.", 0

    ; Change PIN Dialog Strings
    szChgPinHdr         BYTE " |                        CHANGE ACCOUNT PIN                          |", 0
    szPromptOldPin      BYTE "   Enter Current 4-Digit PIN : ", 0
    szPromptNewPin      BYTE "   Enter New 4-Digit PIN     : ", 0
    szPromptCfmPin      BYTE "   Confirm New 4-Digit PIN   : ", 0
    szErrConfirmMis     BYTE "   [ERROR] New PIN confirmation did not match!", 0
    szOkPinChanged      BYTE "   [SUCCESS] Account PIN updated successfully!", 0

.code

; -----------------------------------------------------------------------------
; Auth_ReadMaskedPin
; Reads a 4-digit PIN from the user. In interactive console mode, masks each
; digit as '*', supports Backspace (08h), Escape/Clear (1Bh), and optional
; TAB (09h) to switch cards when EBX = 1.
;
; Receives: EBX = 1 to allow TAB card-switch shortcut, 0 otherwise
; Returns:  If TAB pressed:  CF = 0, EDX = 1, EAX = 0
;           If valid 4-dig:  CF = 0, EDX = 0, EAX = 4-digit PIN value
;           If invalid fmt:  CF = 1, EDX = 0, EAX = 0
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Auth_ReadMaskedPin PROC
    push ebx
    push ecx
    push esi
    push edi

    ; Use line-based parser when stdin is redirected (automated testing)
    cmp gIsInteractiveConsole, 1
    jne PipedPinRead

    xor ecx, ecx                                ; ECX = entered digit count (0..4)
    xor edi, edi                                ; EDI = numeric accumulator

KeyReadLoop:
    call Val_ReadKeyNoFlush                     ; Returns non-zero ASCII char in AL
    cmp al, 0E0h                                ; Extended arrow/nav prefix?
    je KeyReadLoop

    ; Check TAB (09h) for switching card when 0 digits typed
    cmp al, 09h
    jne CheckEnterKey
    cmp ebx, 1
    jne KeyReadLoop
    cmp ecx, 0
    jne KeyReadLoop
    call Crlf
    xor eax, eax
    mov edx, 1                                  ; EDX = 1 signals TAB card switch
    clc
    jmp MaskedDone

CheckEnterKey:
    cmp al, 0Dh                                 ; ENTER key?
    jne CheckBackspace
    call Crlf
    cmp ecx, 4                                  ; Require exactly 4 digits
    jne PinFormatFail
    mov eax, edi
    xor edx, edx
    clc
    jmp MaskedDone

CheckBackspace:
    cmp al, 08h                                 ; BACKSPACE key?
    jne CheckEscapeKey
    cmp ecx, 0
    je KeyReadLoop

    ; Remove last digit: EDI = EDI / 10
    dec ecx
    mov eax, edi
    xor edx, edx
    mov esi, 10
    div esi
    mov edi, eax

    ; Erase '*' from console
    mov al, 08h
    call WriteChar
    mov al, ' '
    call WriteChar
    mov al, 08h
    call WriteChar
    jmp KeyReadLoop

CheckEscapeKey:
    cmp al, 1Bh                                 ; ESCAPE = Clear all typed digits
    jne CheckDigitKey
ClearLoop:
    cmp ecx, 0
    je KeyReadLoop
    dec ecx
    mov al, 08h
    call WriteChar
    mov al, ' '
    call WriteChar
    mov al, 08h
    call WriteChar
    xor edi, edi
    jmp ClearLoop

CheckDigitKey:
    cmp al, '0'
    jb KeyReadLoop                              ; Ignore non-numeric keys on keypad
    cmp al, '9'
    ja KeyReadLoop
    cmp ecx, 4                                  ; Max 4 digits allowed
    jae KeyReadLoop

    ; Accumulate digit: EDI = (EDI * 10) + (AL - '0')
    movzx esi, al
    sub esi, '0'
    mov eax, edi
    mov edx, 10
    mul edx
    add eax, esi
    mov edi, eax
    inc ecx

    ; Echo masked '*' in yellow
    push eax
    mov eax, THEME_TITLE
    call SetTextColor
    mov al, '*'
    call WriteChar
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    pop eax
    jmp KeyReadLoop

PipedPinRead:
    call Val_ReadSafeUint                       ; EAX = parsed uint, CF = 1 if invalid
    jc PinFormatFail
    cmp eax, 9999                               ; Reject > 4 digits
    ja PinFormatFail
    push eax
    mov edx, OFFSET szMaskedEcho
    call WriteString
    call Crlf
    pop eax
    xor edx, edx
    clc
    jmp MaskedDone

PinFormatFail:
    xor eax, eax
    xor edx, edx
    stc

MaskedDone:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Auth_ReadMaskedPin ENDP

; -----------------------------------------------------------------------------
; Auth_SelectCardDialog
; Displays all 5 accounts in the ACCOUNT table and lets the user insert a
; different card by entering its 4-digit card number (1001..1005).
; -----------------------------------------------------------------------------
Auth_SelectCardDialog PROC
    pushad

    call UI_ClearAndBanner

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szCardListHdr
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    ; Iterate through all 5 accounts in gAccounts
    xor ecx, ecx
    mov esi, OFFSET gAccounts

ListCardsLoop:
    cmp ecx, ACCOUNT_COUNT
    jae AskCardPrompt

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szCardRowPrefix
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec

    mov edx, OFFSET szCardDash
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString

    cmp (ACCOUNT PTR [esi]).isLocked, 1
    je ShowLockedTag
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szBadgeActive
    call WriteString
    jmp NextCardRow

ShowLockedTag:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szBadgeLocked
    call WriteString

NextCardRow:
    call Crlf
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp ListCardsLoop

AskCardPrompt:
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptCardNo
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc InvalidCardEntry

    call Acct_FindByCardNumber                  ; EAX = matched index if CF=0
    jc InvalidCardEntry

    mov gActiveAccountIdx, eax
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szCardSwitched
    call WriteString
    call Crlf
    call UI_Pause
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    clc                                         ; CF = 0 -> card switched
    ret

InvalidCardEntry:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    call UI_ShowEngineError
    call UI_Pause
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    stc                                         ; CF = 1 -> switch cancelled/invalid
    ret
Auth_SelectCardDialog ENDP

; -----------------------------------------------------------------------------
; CheckPin (Proposal Section 9.3 Standard Procedure)
; Authenticates the user with a 4-digit PIN, allowing up to 3 attempts before
; locking the card. Supports pressing TAB to switch cards.
;
; Receives: Nothing
; Returns:  EAX = STATUS_OK (0) if authenticated, STATUS_ERR_LOCKED (8) if locked
; Preserves: EBX, ECX, EDX, ESI
; -----------------------------------------------------------------------------
CheckPin PROC
    push ebx
    push ecx
    push edx
    push esi

PinPromptCycle:
    call UI_ClearAndBanner
    call Acct_GetActivePtr                      ; ESI = &activeAccount

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAuthHeader
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    ; Check immediately if selected card is already locked
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    je LockedImmediately

    ; Display currently inserted card (#1001 Muhammad Arham by default)
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szInsertedCard
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    mov edx, OFFSET szInsertedHolder
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    mov edx, OFFSET szCloseParen
    call WriteString
    call Crlf

    cmp gIsInteractiveConsole, 1
    jne SkipHints
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szTabHint
    call WriteString
    call Crlf
    mov edx, OFFSET szKeypadHint
    call WriteString
    call Crlf
SkipHints:
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szEnterPinPrompt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Read 4-digit PIN (EBX = 1 enables TAB card switcher)
    mov ebx, 1
    call Auth_ReadMaskedPin
    jc BadPinFormat

    ; Check if user pressed TAB to switch card
    cmp edx, 1
    jne VerifyEnteredPin
    call Auth_SelectCardDialog
    jmp PinPromptCycle

BadPinFormat:
    ; Count malformed PIN entry as a failed attempt or show format error?
    ; Showing format error without crashing keeps numeric validation clean,
    ; while still checking if stdin closed in piped mode.
    cmp gIsInteractiveConsole, 0
    je CountMalformedAsWrong
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szPinLenErr
    call WriteString
    call Crlf
    call UI_Pause
    jmp PinPromptCycle

CountMalformedAsWrong:
    mov eax, 0                                  ; 0 never matches a 4-digit PIN

VerifyEnteredPin:
    call Eng_VerifyPin                          ; EAX = status, EDX = attempts left
    cmp eax, STATUS_OK
    je PinVerifiedOk

    cmp eax, STATUS_ERR_LOCKED
    je LockedImmediately

    ; Wrong PIN with attempts remaining
    call UI_ShowEngineError
    mov eax, THEME_WARNING
    call SetTextColor
    push edx
    mov edx, OFFSET szAttemptsLeft
    call WriteString
    pop eax                                     ; EAX = remaining attempts
    call WriteDec
    call Crlf
    call UI_Pause
    jmp PinPromptCycle

LockedImmediately:
    mov eax, STATUS_ERR_LOCKED
    call UI_ShowEngineError
    mov eax, STATUS_ERR_LOCKED
    jmp CheckPinDone

PinVerifiedOk:
    call UI_AnimateProcessing
    mov eax, STATUS_OK

CheckPinDone:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
CheckPin ENDP

; -----------------------------------------------------------------------------
; Auth_ChangePinDialog
; Interactive screen to change the active account's 4-digit PIN.
; -----------------------------------------------------------------------------
Auth_ChangePinDialog PROC
    pushad

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szChgPinHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    ; 1. Read Current PIN
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szPromptOldPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr
    mov esi, eax                                ; ESI = old PIN

    ; 2. Read New PIN
    mov edx, OFFSET szPromptNewPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr
    mov edi, eax                                ; EDI = new PIN

    ; 3. Confirm New PIN
    mov edx, OFFSET szPromptCfmPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr

    cmp eax, edi
    jne ChgConfirmErr

    ; Call pure logic engine to verify & update PIN
    mov eax, esi
    mov ebx, edi
    call Eng_ChangePin
    cmp eax, STATUS_OK
    jne ChgEngineErr

    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkPinChanged
    call WriteString
    call Crlf
    call UI_Pause
    jmp ChgDone

ChgPinFmtErr:
    mov eax, STATUS_ERR_PIN_RANGE
    call UI_ShowEngineError
    call UI_Pause
    jmp ChgDone

ChgConfirmErr:
    call Crlf
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrConfirmMis
    call WriteString
    call Crlf
    call UI_Pause
    jmp ChgDone

ChgEngineErr:
    call UI_ShowEngineError
    call UI_Pause

ChgDone:
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    ret
Auth_ChangePinDialog ENDP
