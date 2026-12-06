; =============================================================================
; File:        src/ui_console.asm
; Module:      M2 - Console Text User Interface (TUI), Receipt & Statement View
; Description: Handles all visual presentation using Irvine32 console procedures
;              (SetTextColor, Clrscr, WriteString, WriteDec, WriteChar, Delay)
;              and Win32 GetLocalTime for live receipt timestamps.
;              Kept strictly separate from src/tx_engine.asm.
; =============================================================================

.data
    gSysTime            SYSTEMTIME <>

    ; Window title
    szConsoleTitle      BYTE "DUET CS-3110 COAL | Advanced ATM Machine Simulator", 0

    ; Frame & Banner Strings
    szLineDouble        BYTE " +====================================================================+", 0
    szLineSingle        BYTE " +--------------------------------------------------------------------+", 0
    szBannerTitle       BYTE " |     DAWOOD BANK ATM   |   CS-3110 COAL BANKING TERMINAL  v2.0      |", 0

    ; Session Header Labels
    szCardPrefix        BYTE " |  Card: #", 0
    szHolderPrefix      BYTE "   Holder: ", 0
    szPersistBadgeOn    BYTE "   [DiskSync: ON]", 0
    szPersistBadgeOff   BYTE "   [Session Mode]", 0

    ; Main Menu Layout (Preserves Proposal Choices 1-4 + Advanced Choices 5-8)
    szMenuHeader        BYTE " |                        SELECT A TRANSACTION                        |", 0
    szMenuRow1          BYTE " |   [1] Balance Inquiry          [5] Fast Cash (Instant Presets)     |", 0
    szMenuRow2          BYTE " |   [2] Deposit Cash             [6] Fund Transfer (Inter-Account)   |", 0
    szMenuRow3          BYTE " |   [3] Withdraw Cash            [7] Mini-Statement & Last Receipt   |", 0
    szMenuRow4          BYTE " |   [4] Exit / Eject Card        [8] Account, PIN & Disk Settings    |", 0
    szPromptChoice      BYTE "   Enter choice: ", 0

    ; Processing Animation Strings
    szProcPrefix        BYTE "   Processing ", 0
    szProcDone          BYTE " [OK]", 0
    szPausePrompt       BYTE "   Press any key to continue...", 0

    ; Currency & Formatting
    szPKR               BYTE "PKR ", 0
    szNoteSection       BYTE "   Dispensed Cash Denominations:", 0
    szNote5000          BYTE "     - Rs. 5000 x ", 0
    szNote1000          BYTE "     - Rs. 1000 x ", 0
    szNote500           BYTE "     - Rs.  500 x ", 0
    szNote100           BYTE "     - Rs.  100 x ", 0
    szNote50            BYTE "     - Rs.   50 x ", 0
    szNote10            BYTE "     - Rs.   10 x ", 0
    szNote1             BYTE "     - Rs.    1 x ", 0

    ; Thermal Receipt Strings
    szRcptTop           BYTE "   +--------------------------------------------+", 0
    szRcptHdr           BYTE "   |       DAWOOD BANK - OFFICIAL RECEIPT       |", 0
    szRcptSep           BYTE "   +--------------------------------------------+", 0
    szRcptDate          BYTE "     Date/Time   : ", 0
    szRcptRef           BYTE "     Receipt Ref : #", 0
    szRcptCard          BYTE "     Card Number : #", 0
    szRcptHolder        BYTE "     Account Name: ", 0
    szRcptType          BYTE "     Transaction : ", 0
    szRcptTarget        BYTE "     Recipient   : Card #", 0
    szRcptAmount        BYTE "     Amount      : PKR ", 0
    szRcptBalance       BYTE "     New Balance : PKR ", 0
    szRcptFooter        BYTE "   |     Thank you for banking with DUET!       |", 0

    ; Transaction Type Labels
    szTypeDeposit       BYTE "CASH DEPOSIT   ", 0
    szTypeWithdraw      BYTE "CASH WITHDRAWAL", 0
    szTypeFastCash      BYTE "FAST CASH      ", 0
    szTypeTransferOut   BYTE "TRANSFER SENT  ", 0
    szTypeTransferIn    BYTE "TRANSFER RECVD ", 0

    ; Mini-Statement Table Strings
    szStmtTitle         BYTE " |               RECENT TRANSACTIONS (MINI-STATEMENT)                 |", 0
    szStmtCols          BYTE "   REF#   | CARD  | TRANSACTION     | AMOUNT (PKR) | BALANCE AFTER", 0
    szStmtRule          BYTE "   -------+-------+-----------------+--------------+--------------", 0
    szStmtEmpty         BYTE "   No transactions recorded in this session yet.", 0
    szColSep            BYTE " | ", 0
    szHash              BYTE "   #", 0
    szCardHash          BYTE "#", 0

    ; Status & Validation Error Messages (Aligned with Proposal Section 13)
    szErrInvalidInput   BYTE "   [ERROR] Invalid input! Please enter numeric digits only.", 0
    szErrInvalidChoice  BYTE "   [ERROR] Invalid choice! Please select a valid menu option (1-8).", 0
    szErrZeroAmount     BYTE "   [ERROR] Invalid amount! Transaction amount must be greater than 0.", 0
    szErrMaxTx          BYTE "   [ERROR] Amount exceeds maximum single transaction limit (PKR 500,000).", 0
    szErrMaxBal         BYTE "   [ERROR] Deposit rejected! Would exceed maximum account balance ceiling.", 0
    szErrInsufficient   BYTE "   [ERROR] Insufficient balance! Withdrawal exceeds available funds.", 0
    szErrDailyLimit     BYTE "   [ERROR] Daily withdrawal limit (PKR 100,000) exceeded for this card.", 0
    szErrSameAcct       BYTE "   [ERROR] Cannot transfer funds to the same active card.", 0
    szErrAcctNotFound   BYTE "   [ERROR] Recipient card number not found (Valid cards: 1001-1005).", 0
    szErrPinMismatch    BYTE "   [ERROR] Incorrect PIN entered.", 0
    szErrPinRange       BYTE "   [ERROR] New PIN must be a 4-digit number between 1000 and 9999.", 0
    szErrCardLocked     BYTE "   [ALERT] Card locked! Maximum (3) incorrect PIN attempts reached.", 0

.code

; -----------------------------------------------------------------------------
; UI_InitConsole
; Configures console window title and detects interactive vs scripted mode.
; -----------------------------------------------------------------------------
UI_InitConsole PROC
    INVOKE SetConsoleTitle, ADDR szConsoleTitle
    call Val_DetectConsoleMode
    ret
UI_InitConsole ENDP

; -----------------------------------------------------------------------------
; UI_SetColor
; Wrapper around Irvine32 SetTextColor that preserves EAX.
; Receives: EAX = Color attribute
; -----------------------------------------------------------------------------
UI_SetColor PROC
    call SetTextColor
    ret
UI_SetColor ENDP

; -----------------------------------------------------------------------------
; UI_ClearAndBanner
; Clears screen (in interactive mode) and renders the main ATM header frame.
; -----------------------------------------------------------------------------
UI_ClearAndBanner PROC
    push eax
    push edx

    cmp gIsInteractiveConsole, 1
    jne SkipCls
    call Clrscr
SkipCls:
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineDouble
    call WriteString
    call Crlf

    mov eax, THEME_HEADER
    call SetTextColor
    mov edx, OFFSET szBannerTitle
    call WriteString
    mov eax, THEME_NORMAL
    call SetTextColor
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineDouble
    call WriteString
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor

    pop edx
    pop eax
    ret
UI_ClearAndBanner ENDP

; -----------------------------------------------------------------------------
; UI_DrawSessionBar
; Renders the active Card Number, Holder Name, and Persistence Mode indicator.
; -----------------------------------------------------------------------------
UI_DrawSessionBar PROC
    push eax
    push edx
    push esi

    call Acct_GetActivePtr                      ; ESI = &activeAccount

    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    mov edx, OFFSET szCardPrefix
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec

    mov edx, OFFSET szHolderPrefix
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString

    cmp gAutoSaveEnabled, 1
    jne ShowSessionBadge
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szPersistBadgeOn
    call WriteString
    jmp FinishBar

ShowSessionBadge:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szPersistBadgeOff
    call WriteString

FinishBar:
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor

    pop esi
    pop edx
    pop eax
    ret
UI_DrawSessionBar ENDP

; -----------------------------------------------------------------------------
; UI_ShowMainMenu
; Displays the 8-option ATM menu (preserving Proposal 1-4 layout).
; -----------------------------------------------------------------------------
UI_ShowMainMenu PROC
    push eax
    push edx

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szMenuHeader
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szMenuRow1
    call WriteString
    call Crlf
    mov edx, OFFSET szMenuRow2
    call WriteString
    call Crlf
    mov edx, OFFSET szMenuRow3
    call WriteString
    call Crlf
    mov edx, OFFSET szMenuRow4
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineDouble
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptChoice
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    pop edx
    pop eax
    ret
UI_ShowMainMenu ENDP

; -----------------------------------------------------------------------------
; UI_Pause
; Waits for keypress in interactive console mode; non-blocking in piped tests.
; -----------------------------------------------------------------------------
UI_Pause PROC
    push eax
    push edx

    call Crlf
    cmp gIsInteractiveConsole, 1
    jne SkipWait

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szPausePrompt
    call WriteString
    call Val_ReadKeyNoFlush
    call Crlf

SkipWait:
    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
UI_Pause ENDP

; -----------------------------------------------------------------------------
; UI_AnimateProcessing
; Displays a brief visual progress bar when executing a banking transaction.
; -----------------------------------------------------------------------------
UI_AnimateProcessing PROC
    push eax
    push ecx
    push edx

    cmp gIsInteractiveConsole, 1
    jne SkipAnim

    call Crlf
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szProcPrefix
    call WriteString

    mov ecx, 8
AnimLoop:
    mov al, '.'
    call WriteChar
    mov eax, 25
    call Delay
    loop AnimLoop

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szProcDone
    call WriteString
    call Crlf

SkipAnim:
    mov eax, THEME_NORMAL
    call SetTextColor

    pop edx
    pop ecx
    pop eax
    ret
UI_AnimateProcessing ENDP

; -----------------------------------------------------------------------------
; UI_PrintTwoDigits
; Prints EAX (0..99) with a leading zero if < 10 (e.g., 04, 09, 15).
; -----------------------------------------------------------------------------
UI_PrintTwoDigits PROC
    push eax
    push ebx
    push edx

    xor edx, edx
    mov ebx, 10
    div ebx                                     ; EAX = tens, EDX = ones
    add al, '0'
    call WriteChar
    mov al, dl
    add al, '0'
    call WriteChar

    pop edx
    pop ebx
    pop eax
    ret
UI_PrintTwoDigits ENDP

; -----------------------------------------------------------------------------
; UI_PrintTimestamp
; Queries Win32 GetLocalTime and prints YYYY-MM-DD HH:MM:SS.
; -----------------------------------------------------------------------------
UI_PrintTimestamp PROC
    push eax

    INVOKE GetLocalTime, ADDR gSysTime

    movzx eax, gSysTime.wYear
    call WriteDec
    mov al, '-'
    call WriteChar

    movzx eax, gSysTime.wMonth
    call UI_PrintTwoDigits
    mov al, '-'
    call WriteChar

    movzx eax, gSysTime.wDay
    call UI_PrintTwoDigits
    mov al, ' '
    call WriteChar

    movzx eax, gSysTime.wHour
    call UI_PrintTwoDigits
    mov al, ':'
    call WriteChar

    movzx eax, gSysTime.wMinute
    call UI_PrintTwoDigits
    mov al, ':'
    call WriteChar

    movzx eax, gSysTime.wSecond
    call UI_PrintTwoDigits

    pop eax
    ret
UI_PrintTimestamp ENDP

; -----------------------------------------------------------------------------
; UI_PrintNoteBreakdown
; Displays non-zero currency note counts computed by Cash_ComputeBreakdown.
; -----------------------------------------------------------------------------
UI_PrintNoteBreakdown PROC
    push eax
    push edx

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szNoteSection
    call WriteString
    call Crlf

    mov eax, THEME_SUCCESS
    call SetTextColor

    cmp gLastBreakdown.notes5000, 0
    je Chk1000
    mov edx, OFFSET szNote5000
    call WriteString
    mov eax, gLastBreakdown.notes5000
    call WriteDec
    call Crlf

Chk1000:
    cmp gLastBreakdown.notes1000, 0
    je Chk500
    mov edx, OFFSET szNote1000
    call WriteString
    mov eax, gLastBreakdown.notes1000
    call WriteDec
    call Crlf

Chk500:
    cmp gLastBreakdown.notes500, 0
    je Chk100
    mov edx, OFFSET szNote500
    call WriteString
    mov eax, gLastBreakdown.notes500
    call WriteDec
    call Crlf

Chk100:
    cmp gLastBreakdown.notes100, 0
    je Chk50
    mov edx, OFFSET szNote100
    call WriteString
    mov eax, gLastBreakdown.notes100
    call WriteDec
    call Crlf

Chk50:
    cmp gLastBreakdown.notes50, 0
    je Chk10
    mov edx, OFFSET szNote50
    call WriteString
    mov eax, gLastBreakdown.notes50
    call WriteDec
    call Crlf

Chk10:
    cmp gLastBreakdown.notes10, 0
    je Chk1
    mov edx, OFFSET szNote10
    call WriteString
    mov eax, gLastBreakdown.notes10
    call WriteDec
    call Crlf

Chk1:
    cmp gLastBreakdown.coins1, 0
    je NotesDone
    mov edx, OFFSET szNote1
    call WriteString
    mov eax, gLastBreakdown.coins1
    call WriteDec
    call Crlf

NotesDone:
    mov eax, THEME_NORMAL
    call SetTextColor

    pop edx
    pop eax
    ret
UI_PrintNoteBreakdown ENDP

; -----------------------------------------------------------------------------
; UI_GetTxTypeLabel
; Maps TX_TYPE_* in EAX to string pointer in EDX.
; -----------------------------------------------------------------------------
UI_GetTxTypeLabel PROC
    cmp eax, TX_TYPE_DEPOSIT
    je LblDep
    cmp eax, TX_TYPE_WITHDRAW
    je LblWd
    cmp eax, TX_TYPE_FASTCASH
    je LblFc
    cmp eax, TX_TYPE_TRANSFER_OUT
    je LblTfOut
    mov edx, OFFSET szTypeTransferIn
    ret
LblDep:
    mov edx, OFFSET szTypeDeposit
    ret
LblWd:
    mov edx, OFFSET szTypeWithdraw
    ret
LblFc:
    mov edx, OFFSET szTypeFastCash
    ret
LblTfOut:
    mov edx, OFFSET szTypeTransferOut
    ret
UI_GetTxTypeLabel ENDP

; -----------------------------------------------------------------------------
; UI_PrintLastReceipt
; Prints a formatted thermal ATM receipt for the most recent transaction.
; -----------------------------------------------------------------------------
UI_PrintLastReceipt PROC
    push eax
    push edx
    push esi

    cmp gLastTxId, 0
    je NoReceiptYet

    call Acct_GetActivePtr                      ; ESI = &activeAccount
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptTop
    call WriteString
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szRcptHdr
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptSep
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Date/Time
    mov edx, OFFSET szRcptDate
    call WriteString
    call UI_PrintTimestamp
    call Crlf

    ; Receipt Ref #
    mov edx, OFFSET szRcptRef
    call WriteString
    mov eax, gLastTxId
    call WriteDec
    call Crlf

    ; Card # & Holder
    mov edx, OFFSET szRcptCard
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    mov edx, OFFSET szRcptHolder
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    call Crlf

    ; Transaction Type
    mov edx, OFFSET szRcptType
    call WriteString
    mov eax, gLastTxType
    call UI_GetTxTypeLabel
    call WriteString
    call Crlf

    ; Recipient Card (if Fund Transfer)
    cmp gLastTargetCard, 0
    je SkipTargetLine
    mov edx, OFFSET szRcptTarget
    call WriteString
    mov eax, gLastTargetCard
    call WriteDec
    call Crlf
SkipTargetLine:

    ; Amount & Resulting Balance
    mov edx, OFFSET szRcptAmount
    call WriteString
    mov eax, gLastTxAmount
    call WriteDec
    call Crlf

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szRcptBalance
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).balance
    call WriteDec
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptSep
    call WriteString
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szRcptFooter
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptTop
    call WriteString
    call Crlf

NoReceiptYet:
    mov eax, THEME_NORMAL
    call SetTextColor
    pop esi
    pop edx
    pop eax
    ret
UI_PrintLastReceipt ENDP

; -----------------------------------------------------------------------------
; UI_PrintPaddedUint
; Prints unsigned integer in EAX right-padded to ECX characters for clean tables.
; -----------------------------------------------------------------------------
UI_PrintPaddedUint PROC
    push eax
    push ebx
    push ecx
    push edx
    push esi

    call WriteDec

    ; Count digits of EAX to pad remaining spaces
    mov ebx, 10
    xor edx, edx
    mov esi, 1                                  ; At least 1 digit
CntDigits:
    cmp eax, 10
    jb PadSpaces
    xor edx, edx
    div ebx
    inc esi
    jmp CntDigits

PadSpaces:
    cmp esi, ecx
    jae DonePad
    mov al, ' '
    call WriteChar
    inc esi
    jmp PadSpaces

DonePad:
    pop esi
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
UI_PrintPaddedUint ENDP

; -----------------------------------------------------------------------------
; UI_ShowMiniStatement
; Traverses the circular ring buffer in chronological order and displays
; recent session transactions.
; -----------------------------------------------------------------------------
UI_ShowMiniStatement PROC
    pushad

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szStmtTitle
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    cmp gHistoryCount, 0
    jne HasHistory

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStmtEmpty
    call WriteString
    call Crlf
    jmp StmtDone

HasHistory:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szStmtCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStmtRule
    call WriteString
    call Crlf

    ; Determine oldest slot index: 0 if count < MAX, else gHistoryWriteIdx
    xor ebx, ebx                                ; EBX = start index = 0
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jb StartStmtLoop
    mov ebx, gHistoryWriteIdx

StartStmtLoop:
    mov ecx, gHistoryCount                      ; ECX = number of rows to print

StmtRowLoop:
    push ecx

    ; Calculate record pointer: EDI = OFFSET gHistoryBuffer + (EBX * SIZEOF TX_RECORD)
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    mov edi, OFFSET gHistoryBuffer
    add edi, eax

    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Col 1: #txId
    mov edx, OFFSET szHash
    call WriteString
    mov eax, (TX_RECORD PTR [edi]).txId
    push esi
    mov ecx, 5
    call UI_PrintPaddedUint
    pop esi

    mov edx, OFFSET szColSep
    call WriteString

    ; Col 2: #cardNumber
    mov edx, OFFSET szCardHash
    call WriteString
    mov eax, (TX_RECORD PTR [edi]).cardNumber
    call WriteDec

    mov edx, OFFSET szColSep
    call WriteString

    ; Col 3: Type
    mov eax, (TX_RECORD PTR [edi]).txType
    call UI_GetTxTypeLabel
    call WriteString

    mov edx, OFFSET szColSep
    call WriteString

    ; Col 4: Amount
    mov eax, (TX_RECORD PTR [edi]).amount
    push esi
    mov ecx, 12
    call UI_PrintPaddedUint
    pop esi

    mov edx, OFFSET szColSep
    call WriteString

    ; Col 5: Balance After
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov eax, (TX_RECORD PTR [edi]).balanceAfter
    call WriteDec
    call Crlf

    ; Advance circular index: EBX = (EBX + 1) % MAX_HISTORY_RECORDS
    inc ebx
    cmp ebx, MAX_HISTORY_RECORDS
    jb NextRow
    xor ebx, ebx

NextRow:
    pop ecx
    dec ecx
    jnz StmtRowLoop

    ; Also offer viewing the last formatted receipt below the statement
    call UI_PrintLastReceipt

StmtDone:
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    ret
UI_ShowMiniStatement ENDP

; -----------------------------------------------------------------------------
; UI_ShowEngineError
; Displays a clear, color-coded error message corresponding to STATUS_ERR_* in EAX.
; -----------------------------------------------------------------------------
UI_ShowEngineError PROC
    push eax
    push edx

    call Crlf
    mov edx, eax                                ; Save status code in EDX
    mov eax, THEME_ERROR
    call SetTextColor

    cmp edx, STATUS_ERR_ZERO
    je MsgZero
    cmp edx, STATUS_ERR_MAX_TX
    je MsgMaxTx
    cmp edx, STATUS_ERR_MAX_BAL
    je MsgMaxBal
    cmp edx, STATUS_ERR_INSUFFICIENT
    je MsgInsuff
    cmp edx, STATUS_ERR_DAILY_LIMIT
    je MsgDaily
    cmp edx, STATUS_ERR_SAME_ACCT
    je MsgSame
    cmp edx, STATUS_ERR_ACCT_NOT_FND
    je MsgNotFnd
    cmp edx, STATUS_ERR_LOCKED
    je MsgLocked
    cmp edx, STATUS_ERR_PIN_MISMATCH
    je MsgPinMis
    cmp edx, STATUS_ERR_PIN_RANGE
    je MsgPinRng

    mov edx, OFFSET szErrInvalidInput
    jmp PrintErrNow

MsgZero:
    mov edx, OFFSET szErrZeroAmount
    jmp PrintErrNow
MsgMaxTx:
    mov edx, OFFSET szErrMaxTx
    jmp PrintErrNow
MsgMaxBal:
    mov edx, OFFSET szErrMaxBal
    jmp PrintErrNow
MsgInsuff:
    mov edx, OFFSET szErrInsufficient
    jmp PrintErrNow
MsgDaily:
    mov edx, OFFSET szErrDailyLimit
    jmp PrintErrNow
MsgSame:
    mov edx, OFFSET szErrSameAcct
    jmp PrintErrNow
MsgNotFnd:
    mov edx, OFFSET szErrAcctNotFound
    jmp PrintErrNow
MsgLocked:
    mov edx, OFFSET szErrCardLocked
    jmp PrintErrNow
MsgPinMis:
    mov edx, OFFSET szErrPinMismatch
    jmp PrintErrNow
MsgPinRng:
    mov edx, OFFSET szErrPinRange

PrintErrNow:
    call WriteString
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor

    pop edx
    pop eax
    ret
UI_ShowEngineError ENDP
