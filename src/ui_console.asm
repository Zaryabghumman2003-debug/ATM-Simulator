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
    szMenuRow5          BYTE " |   [0] Digital Banking, Statements, Account Info & Admin Hub        |", 0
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
    szRcptFee           BYTE "     Charges/Fee : PKR ", 0
    szRcptBalance       BYTE "     New Balance : PKR ", 0
    szRcptFooter        BYTE "   |     Thank you for banking with DUET!       |", 0

    ; Warnings, Notices & Session Summary
    szLowCashWarn       BYTE "   [LOW CASH WARNING] ATM cash inventory is below configured threshold!", 0
    szSuspNotice        BYTE "   [SECURITY NOTICE] Unusual activity detected & logged for admin review.", 0
    szSumTitle          BYTE "   --- SESSION SUMMARY ---", 0
    szSumCard           BYTE "   Card Number       : #", 0
    szSumTxCount        BYTE "   Completed Txns    : ", 0
    szSumCashOut        BYTE "   Cash Dispensed    : PKR ", 0
    szSumMode           BYTE "   Storage Mode      : ", 0
    szModeDisk          BYTE "Persistent DiskSync", 0
    szModeSession       BYTE "Session RAM Mode", 0

    ; Transaction Type Labels
    szTypeDeposit       BYTE "CASH DEPOSIT   ", 0
    szTypeWithdraw      BYTE "CASH WITHDRAWAL", 0
    szTypeFastCash      BYTE "FAST CASH      ", 0
    szTypeTransferOut   BYTE "TRANSFER SENT  ", 0
    szTypeTransferIn    BYTE "TRANSFER RECVD ", 0
    szTypeCardlessWd    BYTE "CARDLESS W/DRAW", 0
    szTypeQrPay         BYTE "QR PAYMENT SENT", 0
    szTypeQrRecv        BYTE "QR PAYMENT RECV", 0

    ; Mini-Statement Table Strings
    szStmtTitle         BYTE " |               RECENT TRANSACTIONS (MINI-STATEMENT)                 |", 0
    szStmtCols          BYTE "   REF#   | CARD  | TRANSACTION     | AMOUNT (PKR) | BALANCE AFTER", 0
    szStmtRule          BYTE "   -------+-------+-----------------+--------------+--------------", 0
    szStmtEmpty         BYTE "   No transactions recorded for this card yet.", 0
    szColSep            BYTE " | ", 0
    szHash              BYTE "   #", 0
    szCardHash          BYTE "#", 0
    gMiniIdxBuf         DWORD MINI_STATEMENT_COUNT DUP(0)

    ; Status & Validation Error Messages
    szErrInvalidInput   BYTE "   [ERROR] Invalid input! Please enter numeric digits only.", 0
    szErrInvalidChoice  BYTE "   [ERROR] Invalid choice! Please select a valid option from the menu.", 0
    szErrZeroAmount     BYTE "   [ERROR] Invalid amount! Transaction amount must be greater than 0.", 0
    szErrMaxTx          BYTE "   [ERROR] Amount exceeds maximum single transaction limit.", 0
    szErrMaxBal         BYTE "   [ERROR] Deposit rejected! Would exceed maximum account balance ceiling.", 0
    szErrInsufficient   BYTE "   [ERROR] Insufficient balance! Amount exceeds available funds.", 0
    szErrDailyLimit     BYTE "   [ERROR] Daily withdrawal limit exceeded for this card.", 0
    szErrSameAcct       BYTE "   [ERROR] Cannot transfer funds to the same active card.", 0
    szErrAcctNotFound   BYTE "   [ERROR] Card/Account number not found.", 0
    szErrPinMismatch    BYTE "   [ERROR] Incorrect PIN entered.", 0
    szErrPinRange       BYTE "   [ERROR] PIN must be a 4-digit number between 1000 and 9999.", 0
    szErrCardLocked     BYTE "   [ALERT] Card locked! Maximum (3) incorrect PIN attempts reached.", 0
    szErrFrozen         BYTE "   [ALERT] Account is FROZEN! Contact administrator to unfreeze.", 0
    szErrInactive       BYTE "   [ALERT] Account is DEACTIVATED! Contact administrator.", 0
    szErrMinBal         BYTE "   [ERROR] Transaction rejected! Would breach minimum required balance.", 0
    szErrAtmCash        BYTE "   [ERROR] ATM cash inventory insufficient for requested denomination/amount.", 0
    szErrPinReused      BYTE "   [ERROR] Cannot reuse current or recent 3 PINs.", 0
    szErrDupAcct        BYTE "   [ERROR] Duplicate card/account number already exists.", 0
    szErrAcctFull       BYTE "   [ERROR] Maximum account table capacity reached.", 0
    szErrInvalidName    BYTE "   [ERROR] Invalid or empty customer name.", 0
    szErrOtpInvalid     BYTE "   [ERROR] Invalid cardless OTP code.", 0
    szErrOtpExpired     BYTE "   [ERROR] Cardless OTP has expired.", 0
    szErrOtpUsed        BYTE "   [ERROR] Cardless OTP has already been redeemed.", 0
    szErrOtpAttempts    BYTE "   [ALERT] Cardless OTP invalidated after maximum wrong attempts.", 0
    szErrQrInvalid      BYTE "   [ERROR] Invalid QR payment payload format.", 0
    szErrCancelled      BYTE "   [INFO] Transaction cancelled before confirmation.", 0
    szErrTimeout        BYTE "   [ALERT] Session timed out due to inactivity. Logged out safely.", 0
    szErrDailyDepLimit  BYTE "   [ERROR] Daily deposit limit exceeded for this card.", 0
    szErrDailyTfLimit   BYTE "   [ERROR] Daily fund transfer limit exceeded for this card.", 0
    szWarnBakRecovered  BYTE "   [RECOVERY] Primary data file was repaired from valid backup (.bak).", 0
    szWarnMigratedV1    BYTE "   [UPGRADE] Legacy v1 accounts.dat safely migrated to v2 format.", 0
    szWarnCorrupt       BYTE "   [WARNING] Corrupted data file detected with no valid backup!", 0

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
    mov esi, OFFSET szUrBannerTitle
    call UI_WriteL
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
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szLangBadgeEn
    mov esi, OFFSET szLangBadgeUr
    call UI_WriteL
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
    mov esi, OFFSET szUrMenuHeader
    call UI_WriteL
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szMenuRow1
    mov esi, OFFSET szUrMenuRow1
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szMenuRow2
    mov esi, OFFSET szUrMenuRow2
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szMenuRow3
    mov esi, OFFSET szUrMenuRow3
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szMenuRow4
    mov esi, OFFSET szUrMenuRow4
    call UI_WriteL
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szMenuRow5
    mov esi, OFFSET szUrMenuRow5
    call UI_WriteL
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
    mov esi, OFFSET szUrPromptChoice
    call UI_WriteL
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
    mov esi, OFFSET szUrPausePrompt
    call UI_WriteL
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
    cmp eax, TX_TYPE_TRANSFER_IN
    je LblTfIn
    cmp eax, TX_TYPE_CARDLESS_WD
    je LblClWd
    cmp eax, TX_TYPE_QR_PAY
    je LblQrPay
    mov edx, OFFSET szTypeQrRecv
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
LblTfIn:
    mov edx, OFFSET szTypeTransferIn
    ret
LblClWd:
    mov edx, OFFSET szTypeCardlessWd
    ret
LblQrPay:
    mov edx, OFFSET szTypeQrPay
    ret
UI_GetTxTypeLabel ENDP

; -----------------------------------------------------------------------------
; UI_PrintLastReceipt
; Prints a formatted thermal ATM receipt for the active account's last tx.
; -----------------------------------------------------------------------------
UI_PrintLastReceipt PROC
    push eax
    push edx
    push esi

    cmp gLastTxId, 0
    je NoReceiptYet

    call Acct_GetActivePtr                      ; ESI = &activeAccount
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    cmp eax, gLastTxCardNumber                  ; Fix Bug #4: bind receipt to active card
    jne NoReceiptYet
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptTop
    call WriteString
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szRcptHdr
    mov esi, OFFSET szUrRcptHdr
    call UI_WriteL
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
    mov esi, OFFSET szUrRcptDate
    call UI_WriteL
    call UI_PrintTimestamp
    call Crlf

    ; Receipt Ref #
    mov edx, OFFSET szRcptRef
    mov esi, OFFSET szUrRcptRef
    call UI_WriteL
    mov eax, gLastTxId
    call WriteDec
    call Crlf

    call Acct_GetActivePtr
    ; Card # & Holder
    mov edx, OFFSET szRcptCard
    mov esi, OFFSET szUrRcptCard
    call UI_WriteL
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    mov edx, OFFSET szRcptHolder
    mov esi, OFFSET szUrRcptHolder
    call UI_WriteL
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    call Crlf

    ; Transaction Type
    mov edx, OFFSET szRcptType
    mov esi, OFFSET szUrRcptType
    call UI_WriteL
    mov eax, gLastTxType
    call UI_GetTxTypeLabel
    call WriteString
    call Crlf

    ; Recipient Card (if Fund Transfer)
    cmp gLastTargetCard, 0
    je SkipTargetLine
    mov edx, OFFSET szRcptTarget
    push esi
    mov esi, OFFSET szUrRcptTarget
    call UI_WriteL
    pop esi
    mov eax, gLastTargetCard
    call WriteDec
    call Crlf
SkipTargetLine:

    ; Amount & Resulting Balance
    mov edx, OFFSET szRcptAmount
    push esi
    mov esi, OFFSET szUrRcptAmount
    call UI_WriteL
    pop esi
    mov eax, gLastTxAmount
    call UI_WriteCommaUint
    call Crlf

    cmp gLastTxFee, 0
    je SkipRcptFee
    mov edx, OFFSET szRcptFee
    push esi
    mov esi, OFFSET szUrRcptFee
    call UI_WriteL
    pop esi
    mov eax, gLastTxFee
    call UI_WriteCommaUint
    call Crlf
SkipRcptFee:

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szRcptBalance
    push esi
    mov esi, OFFSET szUrRcptBalance
    call UI_WriteL
    pop esi
    mov eax, (ACCOUNT PTR [esi]).balance
    call UI_WriteCommaUint
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szRcptSep
    call WriteString
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szRcptFooter
    mov esi, OFFSET szUrRcptFooter
    call UI_WriteL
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

EmptyHistoryMsg:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStmtEmpty
    call WriteString
    call Crlf
    jmp StmtDone

HasHistory:
    ; Collect up to last 10 transactions for active card (walking newest -> oldest)
    call Acct_GetActivePtr
    mov esi, (ACCOUNT PTR [esi]).cardNumber     ; ESI = active cardNumber

    xor edi, edi                                ; EDI = matched count (0..10)
    mov ecx, gHistoryCount                      ; ECX = remaining records to inspect
    mov ebx, gHistoryWriteIdx                   ; Start 1 before writeIdx

CollectLoop:
    cmp ecx, 0
    je DoneCollect
    cmp edi, MINI_STATEMENT_COUNT
    jae DoneCollect

    cmp ebx, 0
    jne DecIdxOk
    mov ebx, MAX_HISTORY_RECORDS
DecIdxOk:
    dec ebx

    push eax
    push edx
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    add eax, OFFSET gHistoryBuffer
    cmp (TX_RECORD PTR [eax]).cardNumber, esi
    pop edx
    pop eax
    jne NextCollect

    mov gMiniIdxBuf[edi * 4], ebx
    inc edi

NextCollect:
    dec ecx
    jmp CollectLoop

DoneCollect:
    cmp edi, 0
    je EmptyHistoryMsg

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

    ; Print collected indices in reverse order (oldest -> newest)
    mov ecx, edi

StmtRowLoop:
    dec ecx
    push ecx

    mov ebx, gMiniIdxBuf[ecx * 4]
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

    pop ecx
    cmp ecx, 0
    jne StmtRowLoop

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
    push esi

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
    cmp edx, STATUS_ERR_FROZEN
    je MsgFrozen
    cmp edx, STATUS_ERR_INACTIVE
    je MsgInactive
    cmp edx, STATUS_ERR_MIN_BAL
    je MsgMinBal
    cmp edx, STATUS_ERR_ATM_CASH
    je MsgAtmCash
    cmp edx, STATUS_ERR_PIN_REUSED
    je MsgPinReused
    cmp edx, STATUS_ERR_DUPLICATE_ACCT
    je MsgDupAcct
    cmp edx, STATUS_ERR_ACCT_FULL
    je MsgAcctFull
    cmp edx, STATUS_ERR_INVALID_NAME
    je MsgBadName
    cmp edx, STATUS_ERR_OTP_INVALID
    je MsgOtpInv
    cmp edx, STATUS_ERR_OTP_EXPIRED
    je MsgOtpExp
    cmp edx, STATUS_ERR_OTP_USED
    je MsgOtpUsed
    cmp edx, STATUS_ERR_OTP_ATTEMPTS
    je MsgOtpAtt
    cmp edx, STATUS_ERR_QR_INVALID
    je MsgQrInv
    cmp edx, STATUS_ERR_CANCELLED
    je MsgCancel
    cmp edx, STATUS_ERR_TIMEOUT
    je MsgTimeout
    cmp edx, STATUS_ERR_DAILY_DEP_LIMIT
    je MsgDailyDep
    cmp edx, STATUS_ERR_DAILY_TF_LIMIT
    je MsgDailyTf

    mov edx, OFFSET szErrInvalidInput
    mov esi, OFFSET szUrErrInvalidInput
    jmp PrintErrNow

MsgZero:
    mov edx, OFFSET szErrZeroAmount
    mov esi, OFFSET szUrErrZeroAmount
    jmp PrintErrNow
MsgMaxTx:
    mov edx, OFFSET szErrMaxTx
    mov esi, OFFSET szUrErrMaxTx
    jmp PrintErrNow
MsgMaxBal:
    mov edx, OFFSET szErrMaxBal
    mov esi, OFFSET szUrErrMaxBal
    jmp PrintErrNow
MsgInsuff:
    mov edx, OFFSET szErrInsufficient
    mov esi, OFFSET szUrErrInsufficient
    jmp PrintErrNow
MsgDaily:
    mov edx, OFFSET szErrDailyLimit
    mov esi, OFFSET szUrErrDailyLimit
    jmp PrintErrNow
MsgSame:
    mov edx, OFFSET szErrSameAcct
    mov esi, OFFSET szUrErrSameAcct
    jmp PrintErrNow
MsgNotFnd:
    mov edx, OFFSET szErrAcctNotFound
    mov esi, OFFSET szUrErrAcctNotFound
    jmp PrintErrNow
MsgLocked:
    mov edx, OFFSET szErrCardLocked
    mov esi, OFFSET szUrErrCardLocked
    jmp PrintErrNow
MsgPinMis:
    mov edx, OFFSET szErrPinMismatch
    mov esi, OFFSET szUrErrPinMismatch
    jmp PrintErrNow
MsgPinRng:
    mov edx, OFFSET szErrPinRange
    mov esi, OFFSET szUrErrPinRange
    jmp PrintErrNow
MsgFrozen:
    mov edx, OFFSET szErrFrozen
    mov esi, OFFSET szUrErrFrozen
    jmp PrintErrNow
MsgInactive:
    mov edx, OFFSET szErrInactive
    mov esi, OFFSET szUrErrInactive
    jmp PrintErrNow
MsgMinBal:
    mov edx, OFFSET szErrMinBal
    mov esi, OFFSET szUrErrMinBal
    jmp PrintErrNow
MsgAtmCash:
    mov edx, OFFSET szErrAtmCash
    mov esi, OFFSET szUrErrAtmCash
    jmp PrintErrNow
MsgPinReused:
    mov edx, OFFSET szErrPinReused
    mov esi, OFFSET szUrErrPinReused
    jmp PrintErrNow
MsgDupAcct:
    mov edx, OFFSET szErrDupAcct
    mov esi, OFFSET szUrErrDupAcct
    jmp PrintErrNow
MsgAcctFull:
    mov edx, OFFSET szErrAcctFull
    mov esi, OFFSET szUrErrAcctFull
    jmp PrintErrNow
MsgBadName:
    mov edx, OFFSET szErrInvalidName
    mov esi, OFFSET szUrErrInvalidName
    jmp PrintErrNow
MsgOtpInv:
    mov edx, OFFSET szErrOtpInvalid
    mov esi, OFFSET szUrErrOtpInvalid
    jmp PrintErrNow
MsgOtpExp:
    mov edx, OFFSET szErrOtpExpired
    mov esi, OFFSET szUrErrOtpExpired
    jmp PrintErrNow
MsgOtpUsed:
    mov edx, OFFSET szErrOtpUsed
    mov esi, OFFSET szUrErrOtpUsed
    jmp PrintErrNow
MsgOtpAtt:
    mov edx, OFFSET szErrOtpAttempts
    mov esi, OFFSET szUrErrOtpAttempts
    jmp PrintErrNow
MsgQrInv:
    mov edx, OFFSET szErrQrInvalid
    mov esi, OFFSET szUrErrQrInvalid
    jmp PrintErrNow
MsgCancel:
    mov edx, OFFSET szErrCancelled
    mov esi, OFFSET szUrErrCancelled
    jmp PrintErrNow
MsgTimeout:
    mov edx, OFFSET szErrTimeout
    mov esi, OFFSET szUrErrTimeout
    jmp PrintErrNow
MsgDailyDep:
    mov edx, OFFSET szErrDailyDepLimit
    mov esi, OFFSET szUrErrDailyDepLimit
    jmp PrintErrNow
MsgDailyTf:
    mov edx, OFFSET szErrDailyTfLimit
    mov esi, OFFSET szUrErrDailyTfLimit

PrintErrNow:
    call UI_WriteL
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor

    pop esi
    pop edx
    pop eax
    ret
UI_ShowEngineError ENDP

; -----------------------------------------------------------------------------
; UI_ShowLowCashWarningIfNeeded
; Displays a yellow warning if ATM cash inventory is below lowCashThreshold.
; -----------------------------------------------------------------------------
UI_ShowLowCashWarningIfNeeded PROC
    push eax
    push edx
    call Cash_IsLowCash
    jnc LowCashOk
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szLowCashWarn
    call WriteString
    call Crlf
    mov eax, THEME_NORMAL
    call SetTextColor
LowCashOk:
    pop edx
    pop eax
    ret
UI_ShowLowCashWarningIfNeeded ENDP

; -----------------------------------------------------------------------------
; UI_ShowSuspiciousWarningIfNeeded
; Displays an educational security notice if last tx triggered a heuristic.
; -----------------------------------------------------------------------------
UI_ShowSuspiciousWarningIfNeeded PROC
    push eax
    push edx
    cmp gLastSuspiciousWarn, 1
    jne SuspNoticeSkip
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szSuspNotice
    call WriteString
    call Crlf
    mov eax, THEME_NORMAL
    call SetTextColor
SuspNoticeSkip:
    pop edx
    pop eax
    ret
UI_ShowSuspiciousWarningIfNeeded ENDP

; -----------------------------------------------------------------------------
; UI_ShowSessionSummary
; Displays a clean summary of transactions & cash dispensed before exit.
; -----------------------------------------------------------------------------
UI_ShowSessionSummary PROC
    push eax
    push edx
    push esi

    call Acct_GetActivePtr
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szSumTitle
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szSumCard
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    mov edx, OFFSET szSumTxCount
    call WriteString
    mov eax, gSessionTxCount
    call WriteDec
    call Crlf

    mov edx, OFFSET szSumCashOut
    call WriteString
    mov eax, gTotalDispensedCash
    call WriteDec
    call Crlf

    mov edx, OFFSET szSumMode
    call WriteString
    cmp gAutoSaveEnabled, 1
    je SumDiskLbl
    mov edx, OFFSET szModeSession
    jmp SumPrintMode
SumDiskLbl:
    mov edx, OFFSET szModeDisk
SumPrintMode:
    call WriteString
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor
    pop esi
    pop edx
    pop eax
    ret
UI_ShowSessionSummary ENDP

; -----------------------------------------------------------------------------
; UI_ShowStorageWarnings
; Displays startup recovery / migration / corruption notices if flagged.
; -----------------------------------------------------------------------------
UI_ShowStorageWarnings PROC
    push eax
    push edx

    test gStorageFlags, 1
    jz ChkMigFlag
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szWarnBakRecovered
    call WriteString
    call Crlf
ChkMigFlag:
    test gStorageFlags, 2
    jz ChkCorruptFlag
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szWarnMigratedV1
    call WriteString
    call Crlf
ChkCorruptFlag:
    test gStorageFlags, 4
    jz DoneStoWarns
    test gStorageFlags, 1
    jnz DoneStoWarns
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szWarnCorrupt
    call WriteString
    call Crlf
DoneStoWarns:
    mov gStorageFlags, 0
    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
UI_ShowStorageWarnings ENDP
