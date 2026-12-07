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

; Win32 API prototypes from Kernel32.Lib for safe atomic storage & reset
DeleteFileA PROTO, lpFileName:PTR BYTE
CopyFileA PROTO, lpExistingFileName:PTR BYTE, lpNewFileName:PTR BYTE, bFailIfExists:DWORD
MoveFileExA PROTO, lpExistingFileName:PTR BYTE, lpNewFileName:PTR BYTE, dwFlags:DWORD
GetFileAttributesA PROTO, lpFileName:PTR BYTE
CreateDirectoryA PROTO, lpPathName:PTR BYTE, lpSecurityAttributes:DWORD

; Include modular source units (each maintains isolated .data and .code blocks)
INCLUDE validator.asm
INCLUDE cash_dispenser.asm
INCLUDE history_store.asm
INCLUDE security.asm
INCLUDE tx_engine.asm
INCLUDE account_manager.asm
INCLUDE cardless.asm
INCLUDE qr_engine.asm
INCLUDE strings_i18n.inc
INCLUDE ui_console.asm
INCLUDE auth.asm
INCLUDE analytics.asm
INCLUDE admin.asm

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
    szRemDailyDep       BYTE "   Remaining Daily Deposit      : PKR ", 0
    szRemDailyTf        BYTE "   Remaining Daily Transfer     : PKR ", 0
    szMinBalNote        BYTE "   Minimum Required Balance     : PKR ", 0
    szUnchangedBalance  BYTE "   Current Balance (Unchanged)  : PKR ", 0

    ; Transaction Prompts & Confirmations
    szPromptDeposit     BYTE "   Enter deposit amount (PKR, or C to cancel)   : ", 0
    szPromptWithdraw    BYTE "   Enter withdrawal amount (PKR, or C to cancel): ", 0
    szPromptConfirmTx   BYTE "   Confirm transaction? (Y/N)   : ", 0
    szConfirmAmtLine    BYTE "   Transaction Amount           : PKR ", 0
    szConfirmFeeLine    BYTE "   Applicable Fee / Charges     : PKR ", 0
    szConfirmTotalLine  BYTE "   Total Account Debit          : PKR ", 0
    szConfirmRecipLine  BYTE "   Verified Recipient           : ", 0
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
    szPromptSet         BYTE "   Select setting option (0-5): ", 0
    szSavedOk           BYTE "   [SUCCESS] Accounts saved to data\accounts.dat (Auto-Sync ON).", 0
    szSaveFailed        BYTE "   [ERROR] Could not write data\accounts.dat.", 0
    szResetOk           BYTE "   [SUCCESS] Factory defaults restored (Card #1001 PIN=1234, Bal=5000).", 0

    ; Exit Screen
    szGoodbyeBox        BYTE "   Thank you for banking with Dawood Bank ATM! Please take your card.", 0

    ; Fast Cash Lookup Table (DWORD array indexed 1..6)
    gFastCashPresets    DWORD 0, 500, 1000, 2000, 5000, 10000, 25000

    ; Flag set if card gets locked after switching accounts inside Settings
    gSessionTerminated  DWORD 0
    gSessionLogoutReq   DWORD 0

    ; Digital Banking & Hub Submenu Strings
    szHubHdr            BYTE " |               DIGITAL BANKING, STATEMENTS & ADMIN HUB              |", 0
    szHubOpt1           BYTE "     [1] Cardless Withdrawal (OTP Simulation)", 0
    szHubOpt2           BYTE "     [2] QR Transaction Simulation (Generate / Pay QR)", 0
    szHubOpt3           BYTE "     [3] Full Statement, Tx ID Search & Export (TXT/CSV)", 0
    szHubOpt4           BYTE "     [4] My Account Details & Self-Freeze Card", 0
    szHubOpt5           BYTE "     [5] Administrator Dashboard (Admin Login Required)", 0
    szHubOpt6           BYTE "     [6] Logout & Return to Welcome Terminal", 0
    szHubOpt0           BYTE "     [0] Return to Main Menu", 0
    szPromptHub         BYTE "   Select hub option (0-6): ", 0
    szPromptFreezeSelf  BYTE "   Freeze your own card now? (Admin required to unfreeze) (Y/N): ", 0
    szSelfFrozenOk      BYTE "   [ALERT] Your card has been frozen. Logging out safely.", 0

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
    mov esi, OFFSET szUrBalHdr
    call UI_WriteL
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    call Eng_GetBalance                         ; EAX = balance
    mov edx, OFFSET szAvailBalance
    mov esi, OFFSET szUrAvailBalance
    push eax
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call UI_WriteL
    mov eax, THEME_SUCCESS
    call SetTextColor
    pop eax
    push eax
    call WriteDec
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szFmtBalLabel
    call WriteString
    mov eax, THEME_SUCCESS
    call SetTextColor
    pop eax
    call UI_WriteCommaUint
    call Crlf

    call Eng_GetAllRemainingLimits            ; EAX=wdRem, EBX=depRem, ECX=tfRem
    push ecx
    push ebx
    push eax

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szRemDailyLimit
    mov esi, OFFSET szUrRemDailyLimit
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    mov edx, OFFSET szRemDailyDep
    mov esi, OFFSET szUrRemDailyDep
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    mov edx, OFFSET szRemDailyTf
    mov esi, OFFSET szUrRemDailyTf
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    mov edx, OFFSET szMinBalNote
    mov esi, OFFSET szUrMinBalNote
    call UI_WriteL
    mov eax, gSysConfig.minAccountBalance
    call WriteDec
    call Crlf

    call UI_ShowLowCashWarningIfNeeded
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
    push esi

    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szUnchangedBalance
    mov esi, OFFSET szUrUnchangedBalance
    call UI_WriteL
    call Eng_GetBalance
    call WriteDec
    call Crlf

    mov eax, THEME_NORMAL
    call SetTextColor
    pop esi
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
    mov esi, OFFSET szUrDepHdr
    call UI_WriteL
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
    mov esi, OFFSET szUrAvailBalance
    call UI_WriteL
    call Eng_GetBalance
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptDeposit
    mov esi, OFFSET szUrPromptDeposit
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Validate raw numeric input via Carry Flag
    call Val_ReadSafeUint
    jc DepCheckCancelOrErr
    cmp eax, 0
    je DepZeroFast
    cmp eax, gSysConfig.maxSingleTxAmount
    ja DepMaxFast

    ; Confirmation screen before committing deposit
    push eax
    call Crlf
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szConfirmAmtLine
    mov esi, OFFSET szUrConfirmAmtLine
    call UI_WriteL
    pop eax
    push eax
    call WriteDec
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    mov esi, OFFSET szUrPromptConfirmTx
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc DepCancelPop
    cmp eax, 1
    jne DepCancelPop
    pop eax

    ; Execute pure engine deposit logic
    call Eng_Deposit                            ; EAX = status, EDX = new balance
    cmp eax, STATUS_OK
    jne DepEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkDeposit
    mov esi, OFFSET szUrOkDeposit
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    call UI_ShowSuspiciousWarningIfNeeded
    call UI_PrintLastReceipt
    call UI_Pause
    jmp DepDone

DepCancelPop:
    pop eax
    mov eax, STATUS_ERR_CANCELLED
    jmp DepEngineErr
DepZeroFast:
    mov eax, STATUS_ERR_ZERO
    jmp DepEngineErr
DepMaxFast:
    mov eax, STATUS_ERR_MAX_TX
    jmp DepEngineErr
DepCheckCancelOrErr:
    cmp gInputWasCancel, 1
    jne DepInputErr
    mov eax, STATUS_ERR_CANCELLED
    jmp DepEngineErr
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
    mov esi, OFFSET szUrWdHdr
    call UI_WriteL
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
    mov esi, OFFSET szUrAvailBalance
    call UI_WriteL
    call Eng_GetBalance
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptWithdraw
    mov esi, OFFSET szUrPromptWithdraw
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    ; Validate raw numeric input via Carry Flag
    call Val_ReadSafeUint
    jc WdCheckCancelOrErr
    cmp eax, 0
    je WdZeroFast

    ; Pre-check balance before asking confirmation so insufficient fails fast
    push eax
    call Eng_GetBalance                         ; EAX = balance
    pop ecx                                     ; ECX = requested amount
    cmp ecx, eax
    ja WdInsuffFast
    mov eax, ecx

    ; Confirmation screen before dispensing cash
    push eax
    call Crlf
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szConfirmAmtLine
    mov esi, OFFSET szUrConfirmAmtLine
    call UI_WriteL
    pop eax
    push eax
    call WriteDec
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    mov esi, OFFSET szUrPromptConfirmTx
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc WdCancelPop
    cmp eax, 1
    jne WdCancelPop
    pop eax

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
    mov esi, OFFSET szUrOkWithdraw
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    call UI_ShowSuspiciousWarningIfNeeded
    call UI_ShowLowCashWarningIfNeeded
    call UI_PrintNoteBreakdown
    call UI_PrintLastReceipt
    call UI_Pause
    jmp WdDone

WdCancelPop:
    pop eax
    mov eax, STATUS_ERR_CANCELLED
    jmp WdEngineErr
WdZeroFast:
    mov eax, STATUS_ERR_ZERO
    jmp WdEngineErr
WdInsuffFast:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp WdEngineErr
WdCheckCancelOrErr:
    cmp gInputWasCancel, 1
    jne WdInputErr
    mov eax, STATUS_ERR_CANCELLED
    jmp WdEngineErr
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
    mov esi, OFFSET szUrFcHdr
    call UI_WriteL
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

    ; Confirmation screen
    push eax
    call Crlf
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szConfirmAmtLine
    call WriteString
    pop eax
    push eax
    call WriteDec
    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc FcCancelPop
    cmp eax, 1
    jne FcCancelPop
    pop eax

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

    call UI_ShowSuspiciousWarningIfNeeded
    call UI_ShowLowCashWarningIfNeeded
    call UI_PrintNoteBreakdown
    call UI_PrintLastReceipt
    call UI_Pause
    jmp FcExit

FcCancelPop:
    pop eax
    mov eax, STATUS_ERR_CANCELLED
    jmp FcEngineErr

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
    mov esi, OFFSET szUrTfHdr
    call UI_WriteL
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
    cmp ecx, gAccountCount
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
    jc TfCheckCancelOrErr
    mov ebx, eax                                ; EBX = target cardNumber

    ; Verify target card exists & show recipient details before amount/confirmation
    cmp ebx, edi
    je TfSameFast
    mov eax, ebx
    call Acct_FindByCardNumber                  ; ESI = &recipient
    jc TfNotFndFast

    call Crlf
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szConfirmRecipLine
    push esi
    mov esi, OFFSET szUrConfirmRecipLine
    call UI_WriteL
    pop esi
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTfAmount
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc TfCheckCancelOrErr                       ; EAX = transfer amount
    cmp eax, 0
    je TfZeroFast

    ; Show fee & total debit confirmation screen
    push eax
    call Crlf
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szConfirmAmtLine
    mov esi, OFFSET szUrConfirmAmtLine
    call UI_WriteL
    pop eax
    push eax
    call WriteDec
    call Crlf

    mov edx, OFFSET szConfirmFeeLine
    mov esi, OFFSET szUrConfirmFeeLine
    call UI_WriteL
    mov eax, gSysConfig.transferFeeFlat
    call WriteDec
    call Crlf

    mov edx, OFFSET szConfirmTotalLine
    mov esi, OFFSET szUrConfirmTotalLine
    call UI_WriteL
    pop eax
    push eax
    add eax, gSysConfig.transferFeeFlat
    call WriteDec
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    mov esi, OFFSET szUrPromptConfirmTx
    call UI_WriteL
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc TfCancelPop
    cmp eax, 1
    jne TfCancelPop
    pop eax

    call Eng_TransferFunds                      ; EAX = status, EDX = new balance
    cmp eax, STATUS_OK
    jne TfEngineErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szOkTransfer
    mov esi, OFFSET szUrOkTransfer
    call UI_WriteL
    pop eax
    call WriteDec
    call Crlf

    call UI_ShowSuspiciousWarningIfNeeded
    call UI_PrintLastReceipt
    call UI_Pause
    jmp TfDone

TfCancelPop:
    pop eax
    mov eax, STATUS_ERR_CANCELLED
    jmp TfEngineErr
TfSameFast:
    mov eax, STATUS_ERR_SAME_ACCT
    jmp TfEngineErr
TfNotFndFast:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp TfEngineErr
TfZeroFast:
    mov eax, STATUS_ERR_ZERO
    jmp TfEngineErr
TfCheckCancelOrErr:
    cmp gInputWasCancel, 1
    jne TfInputErr
    mov eax, STATUS_ERR_CANCELLED
    jmp TfEngineErr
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
    mov esi, OFFSET szUrSetHdr
    call UI_WriteL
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
    mov esi, OFFSET szUrSetOpt1
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szSetOpt2
    mov esi, OFFSET szUrSetOpt2
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szSetOpt3
    mov esi, OFFSET szUrSetOpt3
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szSetOpt4
    mov esi, OFFSET szUrSetOpt4
    call UI_WriteL
    call Crlf
    mov edx, OFFSET szSetOpt5
    mov esi, OFFSET szUrSetOpt5
    call UI_WriteL
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szSetOpt0
    mov esi, OFFSET szUrSetOpt0
    call UI_WriteL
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
    cmp eax, 5
    je DoSwitchLanguage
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
    call Auth_VerifySensitiveOp
    cmp eax, STATUS_OK
    jne ResetDenied
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc ResetDenied
    cmp eax, 1
    jne ResetDenied

    mov gAutoSaveEnabled, 0
    mov gLastTxAmount, 0
    mov gLastTxType, 0
    mov gLastTargetCard, 0
    mov gLastTxFee, 0
    mov gTotalDispensedCash, 0
    INVOKE DeleteFileA, ADDR szAccountsFile
    INVOKE DeleteFileA, ADDR szAccountsBak
    INVOKE DeleteFileA, ADDR szTxFile
    INVOKE DeleteFileA, ADDR szTxBak
    INVOKE DeleteFileA, ADDR szCashFile
    INVOKE DeleteFileA, ADDR szCashBak
    INVOKE DeleteFileA, ADDR szSecFile
    INVOKE DeleteFileA, ADDR szSecBak
    INVOKE DeleteFileA, ADDR szAuditFile
    INVOKE DeleteFileA, ADDR szAuditBak
    INVOKE DeleteFileA, ADDR szConfigFile
    INVOKE DeleteFileA, ADDR szConfigBak
    call Acct_ResetDefaults
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szResetOk
    call WriteString
    call Crlf
    call UI_Pause
    jmp SetExit

ResetDenied:
    mov eax, STATUS_ERR_CANCELLED
    call UI_ShowEngineError
    call UI_Pause
    jmp SetExit

DoSwitchLanguage:
    call UI_ToggleLanguage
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

; -----------------------------------------------------------------------------
; DigitalAndAdminHub
; Submenu for Digital Banking (Cardless/QR), Statements/Export, My Account,
; Admin Portal, and Session Logout.
; -----------------------------------------------------------------------------
DigitalAndAdminHub PROC
    pushad

HubLoop:
    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szHubHdr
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
    mov edx, OFFSET szHubOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szHubOpt2
    call WriteString
    call Crlf
    mov edx, OFFSET szHubOpt3
    call WriteString
    call Crlf
    mov edx, OFFSET szHubOpt4
    call WriteString
    call Crlf
    mov edx, OFFSET szHubOpt5
    call WriteString
    call Crlf
    mov edx, OFFSET szHubOpt6
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szHubOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptHub
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc HubInvalid
    cmp eax, 0
    je HubExit
    cmp eax, 1
    je HubCardless
    cmp eax, 2
    je HubQr
    cmp eax, 3
    je HubStatements
    cmp eax, 4
    je HubMyAccount
    cmp eax, 5
    je HubAdmin
    cmp eax, 6
    je HubLogout

HubInvalid:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp HubLoop

HubCardless:
    call Cardless_UI_Menu
    jmp HubLoop

HubQr:
    call Qr_UI_Menu
    jmp HubLoop

HubStatements:
    call Analyt_UI_CustomerStatementMenu
    jmp HubLoop

HubMyAccount:
    call Acct_GetActivePtr
    call AcctMgr_UI_ViewDetails
    call Crlf
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szPromptFreezeSelf
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc HubLoop
    cmp eax, 1
    jne HubLoop

    call Auth_VerifySensitiveOp
    cmp eax, STATUS_OK
    jne HubLoop
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, 1
    call AcctMgr_SetFreezeState
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szSelfFrozenOk
    call WriteString
    call Crlf
    call UI_Pause
    mov gSessionLogoutReq, 1
    jmp HubExit

HubAdmin:
    call Admin_LoginAndDashboard
    jmp HubLoop

HubLogout:
    mov gSessionLogoutReq, 1
    jmp HubExit

HubExit:
    popad
    ret
DigitalAndAdminHub ENDP

; =============================================================================
; main PROC ? Program Entry Point (Proposal Section 9.3 & Section 10)
; =============================================================================
main PROC
    ; 1. Initialize Console UI & Account Memory Table
    call UI_InitConsole
    call Acct_ResetDefaults
    call Hist_LoadAccountsFromFile              ; Optional: loads data\accounts.dat if saved

LoginEntry:
    ; 2. Show Inserted / Registered Card List (No account auto-selected!)
    call Auth_StartupCardSelect
    jc EndProgramNoPause

    ; 3. Authenticate Selected Card via 4-Digit PIN (Max 3 Attempts)
    call CheckPin
    cmp eax, STATUS_OK
    jne EndProgramNoPause

    ; 3. Main Transaction Menu Loop
MenuLoop:
    cmp gSessionTerminated, 1
    je EndProgramAfterLock
    cmp gSessionTimedOut, 1
    je HandleSessionTimeout

    call ShowMenu
    call Val_ReadSafeUint
    jnc DispatchMenu

    cmp gSessionTimedOut, 1
    je HandleSessionTimeout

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

HandleSessionTimeout:
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, SEC_EVT_SESSION_TIMEOUT
    mov ecx, 1
    xor edx, edx
    call Sec_LogSecurityEvent
    call Sec_ClearSessionState
    mov eax, STATUS_ERR_TIMEOUT
    call UI_ShowEngineError
    call UI_Pause
    cmp gIsInteractiveConsole, 1
    je LoginEntry
    jmp EndProgramAfterLock

DispatchMenu:
    cmp eax, 0
    je MenuOptHub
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

MenuOptHub:
    call DigitalAndAdminHub
    cmp gSessionLogoutReq, 1
    jne MenuLoop
    mov gSessionLogoutReq, 0
    call Sec_ClearSessionState
    cmp gIsInteractiveConsole, 1
    je LoginEntry
    jmp ExitSessionClean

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
    call UI_ShowSessionSummary
    call Sec_ClearSessionState
    call Crlf
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szGoodbyeBox
    mov esi, OFFSET szUrGoodbyeBox
    call UI_WriteL
    call Crlf

EndProgramAfterLock:
    call UI_Pause
EndProgramNoPause:
    call Sec_ClearSessionState
    mov eax, THEME_NORMAL
    call SetTextColor
    exit
main ENDP

END main
