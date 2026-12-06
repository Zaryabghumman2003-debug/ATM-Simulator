; =============================================================================
; Project:      ATM Machine Simulator (Advanced Modular Edition)
; Course:       Computer Organization and Assembly Language (COAL), CS-3110
; Institution:  Dawood University of Engineering & Technology (DUET), Karachi
; Instructor:   Ma'am Dinar Khawaja
; Semester:     5th Semester, Fall 2026
; Group:        1. Muhammad Arham (24F-CS-116)
;               2. Saad Shamsi    (24F-CS-148)
;               3. Zaryab Naveed  (24F-CS-106)
;               4. Laiba Ayaz     (24F-CS-132)
;               5. Filza Talat    (24F-CS-133)
;
; Architecture:
;   - include/config.inc     : Symbolic EQU constants & STRUCT definitions
;   - src/validator.asm      : Carry-Flag safe uint parser & console detector
;   - src/cash_dispenser.asm : DIV-based currency denomination engine
;   - src/history_store.asm  : 5-Account table, ring buffer & file persistence
;   - src/tx_engine.asm      : Pure banking & PIN logic (zero I/O, GUI-ready)
;   - src/ui_console.asm     : Multi-color TUI, thermal receipt & statement
;   - src/auth.asm           : Masked (****) PIN pad, card switcher & PIN change
;   - src/main.asm           : Top-level controller & Proposal 9.3 procedures
; =============================================================================

INCLUDE Irvine32.inc
INCLUDE config.inc

; Win32 API prototype from Kernel32.Lib for removing saved snapshot on reset
DeleteFileA PROTO, lpFileName:PTR BYTE

; Include modular source units (each maintains isolated .data and .code blocks)
INCLUDE validator.asm
INCLUDE cash_dispenser.asm
INCLUDE history_store.asm
INCLUDE tx_engine.asm
INCLUDE ui_console.asm
INCLUDE auth.asm

.data
    ; Screen Section Titles
    szBalHdr            BYTE " |                         BALANCE INQUIRY                            |", 0
    szDepHdr            BYTE " |                           CASH DEPOSIT                             |", 0
    szWdHdr             BYTE " |                         CASH WITHDRAWAL                            |", 0
    szFcHdr             BYTE " |                     FAST CASH (INSTANT PRESETS)                    |", 0
    szTfHdr             BYTE " |                   INTER-ACCOUNT FUND TRANSFER                      |", 0
    szSetHdr            BYTE " |                  ACCOUNT, PIN & STORAGE SETTINGS                   |", 0

    ; Balance Inquiry Labels
    szAvailBalance      BYTE "   Current Available Balance    : PKR ", 0
    szRemDailyLimit     BYTE "   Remaining Daily Withdrawal   : PKR ", 0
    szUnchangedBalance  BYTE "   Current Balance (Unchanged)  : PKR ", 0

    ; Transaction Prompts & Confirmations
    szPromptDeposit     BYTE "   Enter deposit amount (PKR)   : ", 0
    szPromptWithdraw    BYTE "   Enter withdrawal amount (PKR): ", 0
    szOkDeposit         BYTE "   [SUCCESS] Cash deposited! Updated Balance: PKR ", 0
    szOkWithdraw        BYTE "   [SUCCESS] Please collect your cash! Updated Balance: PKR ", 0
    szOkTransfer        BYTE "   [SUCCESS] Funds transferred! Updated Balance: PKR ", 0

    ; Fast Cash Menu
    szFcRow1            BYTE "     [1] PKR 500               [4] PKR 5,000", 0
    szFcRow2            BYTE "     [2] PKR 1,000             [5] PKR 10,000", 0
    szFcRow3            BYTE "     [3] PKR 2,000             [6] PKR 25,000", 0
    szFcRow0            BYTE "     [0] Cancel / Return to Main Menu", 0
    szPromptFc          BYTE "   Select Fast Cash option (0-6): ", 0

    ; Fund Transfer Prompts
    szTfDirectory       BYTE "   Directory of Registered DUET Accounts:", 0
    szTfRowPrefix       BYTE "     -> Card #", 0
    szTfRowMid          BYTE " : ", 0
    szTfSelfTag         BYTE " (Your Active Card)", 0
    szPromptTargetCard  BYTE "   Enter Recipient Card Number (1001-1005): ", 0
    szPromptTfAmount    BYTE "   Enter Transfer Amount (PKR)            : ", 0

    ; Settings Submenu
    szSetOpt1           BYTE "     [1] Change 4-Digit Account PIN", 0
    szSetOpt2           BYTE "     [2] Switch Card / Login Another Account (1001-1005)", 0
    szSetOpt3           BYTE "     [3] Save Balances & PINs to Disk (data\accounts.dat)", 0
    szSetOpt4           BYTE "     [4] Factory Reset All Accounts (PIN=1234, Balance=5000)", 0
    szSetOpt0           BYTE "     [0] Return to Main Menu", 0
    szPromptSet         BYTE "   Select setting option (0-4): ", 0
    szSavedOk           BYTE "   [SUCCESS] Accounts saved to data\accounts.dat (Auto-Sync ON).", 0
    szSaveFailed        BYTE "   [ERROR] Could not write data\accounts.dat.", 0
    szResetOk           BYTE "   [SUCCESS] Factory defaults restored (Card #1001 PIN=1234, Bal=5000).", 0

    ; Exit Screen
    szGoodbyeBox        BYTE "   Thank you for banking with Dawood Bank ATM! Please take your card.", 0

    ; Fast Cash Lookup Table (DWORD array indexed 1..6)
    gFastCashPresets    DWORD 0, 500, 1000, 2000, 5000, 10000, 25000

    ; Flag set if card gets locked after switching accounts inside Settings
    gSessionTerminated  DWORD 0

.code

; -----------------------------------------------------------------------------
; ShowMenu (Proposal Section 9.3 Standard Procedure)
; Renders the ATM transaction menu.
; -----------------------------------------------------------------------------
ShowMenu PROC
    call UI_ShowMainMenu
    ret
ShowMenu ENDP

; -----------------------------------------------------------------------------
; ShowBalance (Proposal Section 9.3 Standard Procedure)
; Queries pure engine for balance and daily limit and displays them clearly.
; -----------------------------------------------------------------------------
ShowBalance PROC
    push eax
    push edx

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szBalHdr
    call WriteString
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    call Eng_GetBalance                         ; EAX = balance, EDX = daily rem
    push edx                                    ; Save daily remaining limit

    mov edx, OFFSET szAvailBalance
    push eax
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call WriteString
    mov eax, THEME_SUCCESS
    call SetTextColor
    pop eax
    call WriteDec
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szRemDailyLimit
    call WriteString
    pop eax                                     ; EAX = daily remaining limit
    call WriteDec
    call Crlf

    call UI_Pause

    pop edx
    pop eax
    ret
ShowBalance ENDP

; -----------------------------------------------------------------------------
; PrintUnchangedBalanceHelper (Internal UI Helper)
; Confirms to the user that the stored balance was untouched after an error.
; -----------------------------------------------------------------------------
PrintUnchangedBalanceHelper PROC
    push eax
    push edx

    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szUnchangedBalance
    call WriteString
    call Eng_GetBalance
    call WriteDec
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
PrintUnchangedBalanceHelper ENDP

; -----------------------------------------------------------------------------
; Deposit (Proposal Section 9.3 Standard Procedure)
; Reads, validates, and deposits an amount into the active account.
; -----------------------------------------------------------------------------
Deposit PROC
    push eax
    push edx

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szDepHdr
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
    mov edx, OFFSET szAvailBalance
    call WriteString
    call Eng_GetBalance
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptDeposit
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Validate raw numeric input via Carry Flag
    call Val_ReadSafeUint
    jc DepInputErr

    ; Execute pure engine deposit logic
    call Eng_Deposit                            ; EAX = status, EDX = new balance
    cmp eax, STATUS_OK
    jne DepEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkDeposit
    call WriteString
    pop eax
    call WriteDec
    call Crlf

    call UI_PrintLastReceipt
    call UI_Pause
    jmp DepDone

DepInputErr:
    mov eax, 99                                 ; Generic non-numeric input code
DepEngineErr:
    call UI_ShowEngineError
    call PrintUnchangedBalanceHelper
    call UI_Pause

DepDone:
    pop edx
    pop eax
    ret
Deposit ENDP

; -----------------------------------------------------------------------------
; Withdraw (Proposal Section 9.3 Standard Procedure)
; Reads, validates, checks balance & limits, deducts amount, and displays
; currency note denominations and receipt.
; -----------------------------------------------------------------------------
Withdraw PROC
    push eax
    push ecx
    push edx

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szWdHdr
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
    mov edx, OFFSET szAvailBalance
    call WriteString
    call Eng_GetBalance
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptWithdraw
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Validate raw numeric input via Carry Flag
    call Val_ReadSafeUint
    jc WdInputErr

    ; Execute pure engine withdrawal logic
    mov ecx, TX_TYPE_WITHDRAW
    call Eng_Withdraw                           ; EAX = status, EDX = new balance
    cmp eax, STATUS_OK
    jne WdEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkWithdraw
    call WriteString
    pop eax
    call WriteDec
    call Crlf

    call UI_PrintNoteBreakdown
    call UI_PrintLastReceipt
    call UI_Pause
    jmp WdDone

WdInputErr:
    mov eax, 99
WdEngineErr:
    call UI_ShowEngineError
    call PrintUnchangedBalanceHelper
    call UI_Pause

WdDone:
    pop edx
    pop ecx
    pop eax
    ret
Withdraw ENDP

; -----------------------------------------------------------------------------
; FastCash
; Instant withdrawal using indexed preset lookup table (gFastCashPresets).
; -----------------------------------------------------------------------------
FastCash PROC
    push eax
    push ecx
    push edx

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szFcHdr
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
    mov edx, OFFSET szFcRow1
    call WriteString
    call Crlf
    mov edx, OFFSET szFcRow2
    call WriteString
    call Crlf
    mov edx, OFFSET szFcRow3
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szFcRow0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptFc
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc FcInvalidChoice

    cmp eax, 0
    je FcExit                                   ; 0 = Cancel
    cmp eax, 6
    ja FcInvalidChoice

    ; Indexed Addressing: Fetch preset amount from DWORD table [eax * 4]
    mov eax, gFastCashPresets[eax * 4]
    mov ecx, TX_TYPE_FASTCASH
    call Eng_Withdraw
    cmp eax, STATUS_OK
    jne FcEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkWithdraw
    call WriteString
    pop eax
    call WriteDec
    call Crlf

    call UI_PrintNoteBreakdown
    call UI_PrintLastReceipt
    call UI_Pause
    jmp FcExit

FcInvalidChoice:
    call Crlf
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp FcExit

FcEngineErr:
    call UI_ShowEngineError
    call PrintUnchangedBalanceHelper
    call UI_Pause

FcExit:
    pop edx
    pop ecx
    pop eax
    ret
FastCash ENDP

; -----------------------------------------------------------------------------
; FundTransfer
; Transfers funds between accounts in the 5-member ACCOUNT struct array.
; -----------------------------------------------------------------------------
FundTransfer PROC
    pushad

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szTfHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    ; Display directory of accounts so user can see valid card numbers
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szTfDirectory
    call WriteString
    call Crlf

    call Acct_GetActivePtr
    mov edi, (ACCOUNT PTR [esi]).cardNumber     ; EDI = active cardNumber

    xor ecx, ecx
    mov esi, OFFSET gAccounts
TfDirLoop:
    cmp ecx, ACCOUNT_COUNT
    jae AskTargetCard

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szTfRowPrefix
    call WriteString
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call WriteDec
    mov edx, OFFSET szTfRowMid
    call WriteString
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString

    cmp (ACCOUNT PTR [esi]).cardNumber, edi
    jne NotSelfRow
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szTfSelfTag
    call WriteString
NotSelfRow:
    call Crlf
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp TfDirLoop

AskTargetCard:
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTargetCard
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc TfInputErr
    mov ebx, eax                                ; EBX = target cardNumber

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTfAmount
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc TfInputErr                               ; EAX = transfer amount

    call Eng_TransferFunds                      ; EAX = status, EDX = new balance
    cmp eax, STATUS_OK
    jne TfEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkTransfer
    call WriteString
    pop eax
    call WriteDec
    call Crlf

    call UI_PrintLastReceipt
    call UI_Pause
    jmp TfDone

TfInputErr:
    mov eax, 99
TfEngineErr:
    call UI_ShowEngineError
    call PrintUnchangedBalanceHelper
    call UI_Pause

TfDone:
    popad
    ret
FundTransfer ENDP

; -----------------------------------------------------------------------------
; AccountSettings
; Submenu for Change PIN, Multi-Account Card Switch, Disk Persistence, & Reset.
; -----------------------------------------------------------------------------
AccountSettings PROC
    pushad

    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szSetHdr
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
    mov edx, OFFSET szSetOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szSetOpt2
    call WriteString
    call Crlf
    mov edx, OFFSET szSetOpt3
    call WriteString
    call Crlf
    mov edx, OFFSET szSetOpt4
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szSetOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptSet
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc SetInvalid

    cmp eax, 0
    je SetExit
    cmp eax, 1
    je DoChangePin
    cmp eax, 2
    je DoSwitchCard
    cmp eax, 3
    je DoSaveDisk
    cmp eax, 4
    je DoFactoryReset
    jmp SetInvalid

DoChangePin:
    call Auth_ChangePinDialog
    jmp SetExit

DoSwitchCard:
    call Auth_SelectCardDialog
    jc SetExit                                  ; Stay on current card if switch failed
    call CheckPin
    cmp eax, STATUS_OK
    je SetExit
    mov gSessionTerminated, 1                   ; New card got locked -> exit main
    jmp SetExit

DoSaveDisk:
    call Hist_SaveAccountsToFile
    jc DiskSaveErr
    mov gAutoSaveEnabled, 1
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szSavedOk
    call WriteString
    call Crlf
    call UI_Pause
    jmp SetExit

DiskSaveErr:
    mov gAutoSaveEnabled, 0
    call Crlf
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szSaveFailed
    call WriteString
    call Crlf
    call UI_Pause
    jmp SetExit

DoFactoryReset:
    mov gAutoSaveEnabled, 0
    mov gLastTxAmount, 0
    mov gLastTxType, 0
    mov gLastTargetCard, 0
    mov gTotalDispensedCash, 0
    INVOKE DeleteFileA, ADDR szAccountsFile
    call Acct_ResetDefaults
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szResetOk
    call WriteString
    call Crlf
    call UI_Pause
    jmp SetExit

SetInvalid:
    call Crlf
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause

SetExit:
    popad
    ret
AccountSettings ENDP

; =============================================================================
; main PROC ? Program Entry Point (Proposal Section 9.3 & Section 10)
; =============================================================================
main PROC
    ; 1. Initialize Console UI & Account Memory Table
    call UI_InitConsole
    call Acct_ResetDefaults
    call Hist_LoadAccountsFromFile              ; Optional: loads data\accounts.dat if saved

    ; 2. Authenticate User via 4-Digit PIN (Max 3 Attempts)
    call CheckPin
    cmp eax, STATUS_OK
    jne EndProgramAfterLock

    ; 3. Main Transaction Menu Loop
MenuLoop:
    cmp gSessionTerminated, 1
    je EndProgramAfterLock

    call ShowMenu
    call Val_ReadSafeUint
    jnc DispatchMenu

    ; Handle EOF cleanly during non-interactive automated test runs
    cmp gIsInteractiveConsole, 0
    jne InvalidMenuEntry
    cmp BYTE PTR [valInputBuf], 0
    je ExitSessionClean

InvalidMenuEntry:
    call Crlf
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp MenuLoop

DispatchMenu:
    cmp eax, 1
    je MenuOptBalance
    cmp eax, 2
    je MenuOptDeposit
    cmp eax, 3
    je MenuOptWithdraw
    cmp eax, 4
    je ExitSessionClean
    cmp eax, 5
    je MenuOptFastCash
    cmp eax, 6
    je MenuOptTransfer
    cmp eax, 7
    je MenuOptStatement
    cmp eax, 8
    je MenuOptSettings
    jmp InvalidMenuEntry                        ; E.g. Choice 9 -> "Invalid choice"

MenuOptBalance:
    call ShowBalance
    jmp MenuLoop

MenuOptDeposit:
    call Deposit
    jmp MenuLoop

MenuOptWithdraw:
    call Withdraw
    jmp MenuLoop

MenuOptFastCash:
    call FastCash
    jmp MenuLoop

MenuOptTransfer:
    call FundTransfer
    jmp MenuLoop

MenuOptStatement:
    call UI_ShowMiniStatement
    call UI_Pause
    jmp MenuLoop

MenuOptSettings:
    call AccountSettings
    jmp MenuLoop

ExitSessionClean:
    call Crlf
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szGoodbyeBox
    call WriteString
    call Crlf

EndProgramAfterLock:
    call UI_Pause
    mov eax, THEME_NORMAL
    call SetTextColor
    exit
main ENDP

END main
