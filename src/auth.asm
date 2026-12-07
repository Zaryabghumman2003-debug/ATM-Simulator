; =============================================================================
; File:        src/auth.asm
; Module:      M4 - Masked PIN Pad, Multi-Account Card Selector & Auth Flow
; Description: Implements hardware-style masked 4-digit PIN entry (****) with
;              Backspace & Escape (CLEAR) support, Tab-key multi-account card
;              switching, 3-attempt card lock enforcement, re-authentication,
;              and authenticated PIN change UI with PIN history verification.
; =============================================================================

.data
    szAuthHeader        BYTE " |                   CARD AUTHENTICATION TERMINAL                     |", 0
    szInsertedCard      BYTE "   Inserted Card : #", 0
    szInsertedHolder    BYTE " (", 0
    szCloseParen        BYTE ")", 0
    szTabHint           BYTE "   [Shortcuts] TAB: Switch Card | C: Cardless OTP | A: Admin | L: Language", 0
    szLockedHint        BYTE "   [Options] TAB: Switch Card | A: Admin Unlock | ENTER: Exit", 0
    szKeypadHint        BYTE "   [Keypad] Digits 0-9 | BACKSPACE: Erase | ESC: Clear | ENTER: Submit", 0
    szEnterPinPrompt    BYTE "   Enter 4-Digit PIN: ", 0
    szAttemptsLeft      BYTE "   Remaining attempts before card lock: ", 0
    szPinLenErr         BYTE "   [ERROR] PIN must be a 4-digit number (1000-9999).", 0
    szMaskedEcho        BYTE "****", 0

    ; Card Switcher & Startup Welcome Card List Strings
    szCardListHdr       BYTE " |            AVAILABLE BANKING CARDS (INSERT YOUR CARD)              |", 0
    szCardRowPrefix     BYTE "     Card #", 0
    szCardDash          BYTE "  -  ", 0
    szBadgeActive       BYTE "  [ACTIVE]", 0
    szBadgeLocked       BYTE "  [LOCKED]", 0
    szBadgeFrozen       BYTE "  [FROZEN]", 0
    szBadgeInactive     BYTE "  [INACTIVE]", 0
    szStartupHint       BYTE "   [Options] Enter Card# | A: Admin Portal | C: Cardless OTP | L: Lang | 0: Exit", 0
    szPromptCardNo      BYTE "   Enter Card Number to insert: ", 0
    szCardSwitched      BYTE "   [OK] Card inserted successfully.", 0

    ; Change PIN Dialog Strings
    szChgPinHdr         BYTE " |                        CHANGE ACCOUNT PIN                          |", 0
    szPromptOldPin      BYTE "   Enter Current 4-Digit PIN : ", 0
    szPromptNewPin      BYTE "   Enter New 4-Digit PIN     : ", 0
    szPromptCfmPin      BYTE "   Confirm New 4-Digit PIN   : ", 0
    szErrConfirmMis     BYTE "   [ERROR] New PIN confirmation did not match!", 0
    szOkPinChanged      BYTE "   [SUCCESS] Account PIN updated successfully!", 0
    szReauthHdr         BYTE "   [SECURITY] Re-authentication required for sensitive operation.", 0

.code

; -----------------------------------------------------------------------------
; Auth_ReadMaskedPin
; Reads a 4-digit PIN (1000..9999) from the user. In interactive console mode,
; masks each digit as '*', supports Backspace (08h), Escape (1Bh), and optional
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

    cmp gIsInteractiveConsole, 1
    jne PipedPinRead

    xor ecx, ecx
    xor edi, edi

KeyReadLoop:
    call Val_ReadKeyNoFlush                     ; AL = ASCII char, CF=1 if timeout
    jc PinFormatFail
    cmp al, 0E0h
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
    mov edx, 1
    clc
    jmp MaskedDone

CheckEnterKey:
    cmp al, 0Dh
    jne CheckBackspace
    call Crlf
    cmp ecx, 4
    jne PinFormatFail
    cmp edi, MIN_PIN_VALUE                      ; Enforce 1000..9999 range
    jb PinFormatFail
    cmp edi, MAX_PIN_VALUE
    ja PinFormatFail
    mov eax, edi
    xor edx, edx
    clc
    jmp MaskedDone

CheckBackspace:
    cmp al, 08h
    jne CheckEscapeKey
    cmp ecx, 0
    je KeyReadLoop

    dec ecx
    mov eax, edi
    xor edx, edx
    mov esi, 10
    div esi
    mov edi, eax

    mov al, 08h
    call WriteChar
    mov al, ' '
    call WriteChar
    mov al, 08h
    call WriteChar
    jmp KeyReadLoop

CheckEscapeKey:
    cmp al, 1Bh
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
    ; Allow portal shortcuts when EBX=1 and 0 digits typed
    cmp ebx, 1
    jne NotShortcutKey
    cmp ecx, 0
    jne NotShortcutKey
    cmp al, 'c'
    je ShortcutCardless
    cmp al, 'C'
    je ShortcutCardless
    cmp al, 'a'
    je ShortcutAdmin
    cmp al, 'A'
    je ShortcutAdmin
    cmp al, 'l'
    je ShortcutLang
    cmp al, 'L'
    je ShortcutLang
    jmp NotShortcutKey

ShortcutCardless:
    call Crlf
    xor eax, eax
    mov edx, 2
    clc
    jmp MaskedDone
ShortcutAdmin:
    call Crlf
    xor eax, eax
    mov edx, 3
    clc
    jmp MaskedDone
ShortcutLang:
    call Crlf
    xor eax, eax
    mov edx, 4
    clc
    jmp MaskedDone

NotShortcutKey:
    cmp al, '0'
    jb KeyReadLoop
    cmp al, '9'
    ja KeyReadLoop
    cmp ecx, 4
    jae KeyReadLoop

    movzx esi, al
    sub esi, '0'
    mov eax, edi
    mov edx, 10
    mul edx
    add eax, esi
    mov edi, eax
    inc ecx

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
    call Val_ReadSafeUint
    jc PinFormatFail
    cmp eax, MIN_PIN_VALUE                      ; Fix Bug #1: Enforce 1000..9999
    jb PinFormatFail
    cmp eax, MAX_PIN_VALUE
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
; Auth_RenderCardListHelper (Internal)
; Clears screen, prints banner/warnings, and lists all registered cards.
; -----------------------------------------------------------------------------
Auth_RenderCardListHelper PROC
    pushad

    call UI_ClearAndBanner
    call UI_ShowStorageWarnings

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szCardListHdr
    mov esi, OFFSET szUrCardListHdr
    call UI_WriteL
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    xor ecx, ecx
    mov esi, OFFSET gAccounts

ListCardsLoop:
    cmp ecx, gAccountCount
    jae ListCardsDone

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

    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
    jz ShowInactiveTag
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_FROZEN
    jnz ShowFrozenTag
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_LOCKED
    jnz ShowLockedTag
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    je ShowLockedTag

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szBadgeActive
    call WriteString
    jmp NextCardRow

ShowInactiveTag:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szBadgeInactive
    call WriteString
    jmp NextCardRow

ShowFrozenTag:
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szBadgeFrozen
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

ListCardsDone:
    popad
    ret
Auth_RenderCardListHelper ENDP

; -----------------------------------------------------------------------------
; Auth_StartupCardSelect
; Displays all available cards on startup (no account auto-opened!) and lets
; the user insert a card by number, or open Admin [A], Cardless [C], Lang [L],
; or Exit [0].
; Returns: CF = 0 (gActiveAccountIdx set) to proceed to CheckPin;
;          CF = 1 to exit program cleanly.
; -----------------------------------------------------------------------------
Auth_StartupCardSelect PROC
    pushad

StartupSelectLoop:
    call Auth_RenderCardListHelper

    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStartupHint
    mov esi, OFFSET szUrStartupHint
    call UI_WriteL
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptCardNo
    mov esi, OFFSET szUrPromptCardNo
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    mov BYTE PTR [valInputBuf], 0
    mov edx, OFFSET valInputBuf
    mov ecx, (SIZEOF valInputBuf - 1)
    call Val_ReadLineWithTimeout
    jc StartupBadInput

    ; Handle EOF in piped mode
    cmp eax, 0
    jne StartupCheckCmd
    cmp gIsInteractiveConsole, 0
    je StartupExitApp
    jmp StartupBadInput

StartupCheckCmd:
    ; Skip leading whitespace
    mov esi, OFFSET valInputBuf
StartupSkipWs:
    mov al, BYTE PTR [esi]
    cmp al, ' '
    je StartupNextWs
    cmp al, 09h
    je StartupNextWs
    jmp StartupInspectCmd
StartupNextWs:
    inc esi
    jmp StartupSkipWs

StartupInspectCmd:
    mov al, BYTE PTR [esi]
    cmp al, 0
    je StartupBadInput

    ; Check single-letter portal shortcuts (when followed by 0 or space)
    mov ah, BYTE PTR [esi + 1]
    cmp ah, 0
    je ChkShortcutChar
    cmp ah, ' '
    je ChkShortcutChar
    jmp ParseStartupCardNo

ChkShortcutChar:
    cmp al, 'a'
    je GoStartupAdmin
    cmp al, 'A'
    je GoStartupAdmin
    cmp al, 'c'
    je GoStartupCardless
    cmp al, 'C'
    je GoStartupCardless
    cmp al, 'l'
    je GoStartupLang
    cmp al, 'L'
    je GoStartupLang
    cmp al, '0'
    je StartupExitApp
    jmp ParseStartupCardNo

GoStartupAdmin:
    call Admin_LoginAndDashboard
    jmp StartupSelectLoop

GoStartupCardless:
    call Cardless_UI_RedeemFlow
    jmp StartupSelectLoop

GoStartupLang:
    call UI_ToggleLanguage
    call UI_Pause
    jmp StartupSelectLoop

ParseStartupCardNo:
    call Val_ParseUintFromBuf
    jc StartupBadInput
    cmp eax, 0
    je StartupExitApp

    call Acct_FindByCardNumber
    jc StartupBadInput

    mov gActiveAccountIdx, eax
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    clc
    ret

StartupBadInput:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    call UI_ShowEngineError
    call UI_Pause
    jmp StartupSelectLoop

StartupExitApp:
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    stc
    ret
Auth_StartupCardSelect ENDP

; -----------------------------------------------------------------------------
; Auth_SelectCardDialog
; Displays all accounts in gAccounts with status badges and lets the user
; switch the active card.
; -----------------------------------------------------------------------------
Auth_SelectCardDialog PROC
    pushad

    call Auth_RenderCardListHelper

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptCardNo
    mov esi, OFFSET szUrPromptCardNo
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc InvalidCardEntry

    call Acct_FindByCardNumber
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
    clc
    ret

InvalidCardEntry:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    call UI_ShowEngineError
    call UI_Pause
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    stc
    ret
Auth_SelectCardDialog ENDP

; -----------------------------------------------------------------------------
; Auth_VerifySensitiveOp
; Prompts active user to re-enter their 4-digit PIN before sensitive actions.
; Returns: EAX = STATUS_OK if verified, else STATUS_ERR_*
; -----------------------------------------------------------------------------
Auth_VerifySensitiveOp PROC
    push ebx
    push edx

    call Crlf
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szReauthHdr
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szEnterPinPrompt
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ReauthBadFmt

    call Eng_VerifyPin
    pop edx
    pop ebx
    ret

ReauthBadFmt:
    mov eax, STATUS_ERR_PIN_RANGE
    pop edx
    pop ebx
    ret
Auth_VerifySensitiveOp ENDP

; -----------------------------------------------------------------------------
; CheckPin (Proposal Section 9.3 Standard Procedure)
; Authenticates the user with a 4-digit PIN, allowing up to 3 attempts before
; locking the card. Supports pressing TAB to switch cards.
;
; Returns: EAX = STATUS_OK (0) if authenticated, STATUS_ERR_LOCKED / etc.
; Preserves: EBX, ECX, EDX, ESI
; -----------------------------------------------------------------------------
CheckPin PROC
    push ebx
    push ecx
    push edx
    push esi

PinPromptCycle:
    call UI_ClearAndBanner
    call UI_ShowStorageWarnings
    call Acct_GetActivePtr                      ; ESI = &activeAccount

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAuthHeader
    mov esi, OFFSET szUrAuthHeader
    call UI_WriteL
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    call Acct_GetActivePtr
    ; Check account usability (handles temp lock expiry automatically)
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne AccountBlockedOnStart

    ; Display currently inserted card
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szInsertedCard
    push esi
    mov esi, OFFSET szUrInsertedCard
    call UI_WriteL
    pop esi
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
    mov esi, OFFSET szUrEnterPinPrompt
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Read 4-digit PIN (EBX = 1 enables TAB card switcher)
    mov ebx, 1
    call Auth_ReadMaskedPin
    jc BadPinFormat

    cmp edx, 1
    jne CheckCardlessShortcut
    call Auth_SelectCardDialog
    jmp PinPromptCycle

CheckCardlessShortcut:
    cmp edx, 2
    jne CheckAdminShortcut
    call Cardless_UI_RedeemFlow
    jmp PinPromptCycle

CheckAdminShortcut:
    cmp edx, 3
    jne CheckLangShortcut
    call Admin_LoginAndDashboard
    jmp PinPromptCycle

CheckLangShortcut:
    cmp edx, 4
    jne VerifyEnteredPin
    call UI_ToggleLanguage
    call UI_Pause
    jmp PinPromptCycle

BadPinFormat:
    cmp gIsInteractiveConsole, 0
    je CountMalformedAsWrong
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szPinLenErr
    mov esi, OFFSET szUrPinLenErr
    call UI_WriteL
    call Crlf
    call UI_Pause
    jmp PinPromptCycle

CountMalformedAsWrong:
    xor eax, eax

VerifyEnteredPin:
    call Eng_VerifyPin
    cmp eax, STATUS_OK
    je PinVerifiedOk

    cmp eax, STATUS_ERR_PIN_MISMATCH
    jne AccountBlockedOnStart

    call UI_ShowEngineError
    mov eax, THEME_WARNING
    call SetTextColor
    push edx
    mov edx, OFFSET szAttemptsLeft
    mov esi, OFFSET szUrAttemptsLeft
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf
    call UI_Pause
    jmp PinPromptCycle

AccountBlockedOnStart:
    push eax
    call UI_ShowEngineError
    cmp gIsInteractiveConsole, 1
    jne BlkNonIntExit
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szLockedHint
    call WriteString
    call Crlf
    mov eax, THEME_NORMAL
    call SetTextColor
    call Val_ReadKeyNoFlush
    jc BlkNonIntExit
    cmp al, 09h
    je BlkSwitchCard
    cmp al, 'a'
    je BlkOpenAdmin
    cmp al, 'A'
    je BlkOpenAdmin
BlkNonIntExit:
    pop eax
    jmp CheckPinDone

BlkSwitchCard:
    pop eax
    call Auth_SelectCardDialog
    jmp PinPromptCycle

BlkOpenAdmin:
    pop eax
    call Admin_LoginAndDashboard
    jmp PinPromptCycle

PinVerifiedOk:
    mov gSessionActive, 1
    mov gSessionTimedOut, 0
    call Val_TouchActivity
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
; Verifies current PIN first before prompting for new PIN + confirmation.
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

    ; 1. Read & verify Current PIN first (Fix Bug #10)
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szPromptOldPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr
    mov ebx, eax                                ; EBX = entered old PIN
    push ebx
    call Acct_GetActivePtr                      ; ESI = &activeAccount
    cmp ebx, (ACCOUNT PTR [esi]).pin
    pop esi                                     ; ESI = entered old PIN
    jne ChgMismatchErr

    ; 2. Read New PIN
    mov edx, OFFSET szPromptNewPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr
    mov edi, eax

    ; 3. Confirm New PIN
    mov edx, OFFSET szPromptCfmPin
    call WriteString
    xor ebx, ebx
    call Auth_ReadMaskedPin
    jc ChgPinFmtErr

    cmp eax, edi
    jne ChgConfirmErr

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

ChgMismatchErr:
    mov eax, STATUS_ERR_PIN_MISMATCH
    call UI_ShowEngineError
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
