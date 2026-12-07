; =============================================================================
; File:        include/strings_i18n.inc
; Module:      Dual-Language Support (English & Roman Urdu)
; Description: Provides cleanly labeled Roman Urdu translations paired with
;              English strings for menus, prompts, confirmations, receipts,
;              session summaries, and error messages (safe for Windows console).
; =============================================================================

IFNDEF STRINGS_I18N_INC_GUARD
STRINGS_I18N_INC_GUARD EQU 1

.data
    ; Language Indicator Badges & Toggle Messages
    szLangBadgeEn           BYTE " [EN]", 0
    szLangBadgeUr           BYTE " [Roman Urdu]", 0
    szLangSwitchedEn        BYTE "   [LANGUAGE] Switched interface to English.", 0
    szLangSwitchedUr        BYTE "   [ZUBAAN] Interface ab Roman Urdu mein hai.", 0

    ; Roman Urdu Menu & Banner Strings
    szUrBannerTitle         BYTE " |     DAWOOD BANK ATM   |   BANKING TERMINAL (ROMAN URDU MODE)      |", 0
    szUrMenuHeader          BYTE " |                       MUAMLA MUNTAKHIB KAREIN                      |", 0
    szUrMenuRow1            BYTE " |   [1] Balance Maloomat         [5] Fast Cash (Fori Raqam)          |", 0
    szUrMenuRow2            BYTE " |   [2] Raqam Jama Karein        [6] Raqam Transfer Karein           |", 0
    szUrMenuRow3            BYTE " |   [3] Raqam Nikalwayein        [7] Mini-Statement aur Raseed       |", 0
    szUrMenuRow4            BYTE " |   [4] Exit / Card Nikalein     [8] Account, PIN aur Disk Settings  |", 0
    szUrMenuRow5            BYTE " |   [0] Digital Banking, Statements, Account Info aur Admin Hub      |", 0
    szUrPromptChoice        BYTE "   Apna intikhab darj karein: ", 0

    ; Roman Urdu Auth Strings
    szUrCardListHdr         BYTE " |               MAUJOODA ATM CARDS (CARD MUNTAKHIB KAREIN)          |", 0
    szUrPromptCardNo        BYTE "   Insert karne ke liye Card Number darj karein: ", 0
    szUrStartupHint         BYTE "   [Options] Card# darj karein | A: Admin | C: Cardless | L: Zubaan | 0: Exit", 0
    szUrAuthHeader          BYTE " |                  CARD TASDEEQI TERMINAL (PIN PAD)                  |", 0
    szUrInsertedCard        BYTE "   Maujooda Card : #", 0
    szUrEnterPinPrompt      BYTE "   4-Hindsi PIN Darj Karein: ", 0
    szUrAttemptsLeft        BYTE "   Card lock hone se pehle baqi koshishein: ", 0
    szUrPinLenErr           BYTE "   [ERROR] PIN sirf 4 hindson (1000-9999) ka hona chahiye.", 0

    ; Roman Urdu Screen Headers & Transaction Prompts
    szUrBalHdr              BYTE " |                        BALANCE MALOOMAT                            |", 0
    szUrDepHdr              BYTE " |                          RAQAM JAMA (DEPOSIT)                      |", 0
    szUrWdHdr               BYTE " |                         RAQAM NIKALWAYEIN                          |", 0
    szUrFcHdr               BYTE " |                      FAST CASH (FORI RAQAM)                        |", 0
    szUrTfHdr               BYTE " |                   DOOSRE ACCOUNT MEIN TRANSFER                     |", 0
    szUrSetHdr              BYTE " |                  ACCOUNT, PIN AUR DISK SETTINGS                    |", 0

    szUrAvailBalance        BYTE "   Maujooda Balance             : PKR ", 0
    szUrRemDailyLimit       BYTE "   Aaj Ki Baqi Nikalne Ki Hadd  : PKR ", 0
    szUrRemDailyDep         BYTE "   Aaj Ki Baqi Jama Ki Hadd     : PKR ", 0
    szUrRemDailyTf          BYTE "   Aaj Ki Baqi Transfer Hadd    : PKR ", 0
    szUrMinBalNote          BYTE "   Kam Az Kam Lazmi Balance     : PKR ", 0
    szUrUnchangedBalance    BYTE "   Maujooda Balance (Tabdeel Nahi): PKR ", 0

    szUrPromptDeposit       BYTE "   Jama karne ki raqam likhein (PKR, ya C cancel): ", 0
    szUrPromptWithdraw      BYTE "   Nikalne ki raqam likhein (PKR, ya C cancel)   : ", 0
    szUrPromptConfirmTx     BYTE "   Kya aap is muamle ki tasdeeq karte hain? (Y/N): ", 0
    szUrConfirmAmtLine      BYTE "   Muamle Ki Raqam              : PKR ", 0
    szUrConfirmFeeLine      BYTE "   Lagoo Charges / Fee          : PKR ", 0
    szUrConfirmTotalLine    BYTE "   Kul Account Katauti          : PKR ", 0
    szUrConfirmRecipLine    BYTE "   Tasdeeq Shuda Wasool Kuninda : ", 0

    szUrOkDeposit           BYTE "   [KAMYAB] Raqam jama ho gayi! Naya Balance: PKR ", 0
    szUrOkWithdraw          BYTE "   [KAMYAB] Apni raqam wasool karein! Naya Balance: PKR ", 0
    szUrOkTransfer          BYTE "   [KAMYAB] Raqam muntaqil ho gayi! Naya Balance: PKR ", 0
    szUrGoodbyeBox          BYTE "   Dawood Bank ATM istemal karne ka shukriya! Card le lein.", 0
    szUrPausePrompt         BYTE "   Aage barhne ke liye koi bhi key dabayein...", 0

    ; Roman Urdu Settings Submenu
    szUrSetOpt1             BYTE "     [1] 4-Hindsi Account PIN Tabdeel Karein", 0
    szUrSetOpt2             BYTE "     [2] Card Tabdeel Karein / Doosra Account Login", 0
    szUrSetOpt3             BYTE "     [3] Balances aur PINs Disk Par Mehfooz Karein", 0
    szUrSetOpt4             BYTE "     [4] Factory Reset (Admin / PIN Tasdeeq Zaroori)", 0
    szUrSetOpt5             BYTE "     [5] Zubaan Tabdeel Karein (English / Roman Urdu)", 0
    szUrSetOpt0             BYTE "     [0] Main Menu Par Wapas Jayein", 0

    ; Roman Urdu Receipt & Error Strings
    szUrRcptHdr             BYTE "   |      DAWOOD BANK - SARKARI RASEED          |", 0
    szUrRcptDate            BYTE "     Tareekh/Waqt: ", 0
    szUrRcptRef             BYTE "     Raseed Ref  : #", 0
    szUrRcptCard            BYTE "     Card Number : #", 0
    szUrRcptHolder          BYTE "     Account Naam: ", 0
    szUrRcptType            BYTE "     Muamla      : ", 0
    szUrRcptTarget          BYTE "     Wasool Card : Card #", 0
    szUrRcptAmount          BYTE "     Raqam       : PKR ", 0
    szUrRcptFee             BYTE "     Charges/Fee : PKR ", 0
    szUrRcptBalance         BYTE "     Naya Balance: PKR ", 0
    szUrRcptFooter          BYTE "   |   DUET Banking istemal karne ka shukriya!  |", 0

    szUrErrInvalidInput     BYTE "   [KHATA] Galat indraj! Sirf hindse (digits) darj karein.", 0
    szUrErrInvalidChoice    BYTE "   [KHATA] Galat intikhab! Menu se durust option chunein.", 0
    szUrErrZeroAmount       BYTE "   [KHATA] Galat raqam! Raqam 0 se zyada honi chahiye.", 0
    szUrErrMaxTx            BYTE "   [KHATA] Raqam aik muamle ki zyada se zyada hadd se barh gayi.", 0
    szUrErrMaxBal           BYTE "   [KHATA] Jama mustarad! Account ki zyada se zyada hadd par.", 0
    szUrErrInsufficient     BYTE "   [KHATA] Na-kaafi balance! Maujooda raqam kam hai.", 0
    szUrErrDailyLimit       BYTE "   [KHATA] Aaj ki raqam nikalne ki hadd poori ho chuki hai.", 0
    szUrErrSameAcct         BYTE "   [KHATA] Apne hi card par raqam transfer nahi ho sakti.", 0
    szUrErrAcctNotFound     BYTE "   [KHATA] Card ya account number nahi mila.", 0
    szUrErrPinMismatch      BYTE "   [KHATA] Galat PIN darj kiya gaya hai.", 0
    szUrErrPinRange         BYTE "   [KHATA] Naya PIN 1000 aur 9999 ke darmiyan hona chahiye.", 0
    szUrErrCardLocked       BYTE "   [TANBEEH] Card lock ho gaya! 3 galat PIN koshishein mukammal.", 0
    szUrErrFrozen           BYTE "   [TANBEEH] Account FREEZE hai! Admin se rabta karein.", 0
    szUrErrInactive         BYTE "   [TANBEEH] Account GHAIR-FAAL (Inactive) hai!", 0
    szUrErrMinBal           BYTE "   [KHATA] Kam az kam lazmi balance ki shart toot rahi hai.", 0
    szUrErrAtmCash          BYTE "   [KHATA] ATM machine mein darkhwast karda note maujood nahi.", 0
    szUrErrPinReused        BYTE "   [KHATA] Pichle 3 PINs dobara istemal nahi ho sakte.", 0
    szUrErrDupAcct          BYTE "   [KHATA] Yeh card ya account number pehle se maujood hai.", 0
    szUrErrAcctFull         BYTE "   [KHATA] Accounts ki zyada se zyada ginti poori ho chuki hai.", 0
    szUrErrInvalidName      BYTE "   [KHATA] Galat ya khaali sarif ka naam.", 0
    szUrErrOtpInvalid       BYTE "   [KHATA] Galat cardless OTP code darj kiya gaya.", 0
    szUrErrOtpExpired       BYTE "   [KHATA] Cardless OTP ki muddat khatam ho chuki hai.", 0
    szUrErrOtpUsed          BYTE "   [KHATA] Yeh cardless OTP pehle hi istemal ho chuka hai.", 0
    szUrErrOtpAttempts      BYTE "   [TANBEEH] Zyada galat koshishon par OTP band kar diya gaya.", 0
    szUrErrQrInvalid        BYTE "   [KHATA] Galat QR payment payload format.", 0
    szUrErrCancelled        BYTE "   [MALOOMAT] Muamla tasdeeq se pehle cancel kar diya gaya.", 0
    szUrErrTimeout          BYTE "   [TANBEEH] Ghair-faaliyat ki wajah se session khatam ho gaya.", 0
    szUrErrDailyDepLimit    BYTE "   [KHATA] Aaj ki jama ki hadd poori ho chuki hai.", 0
    szUrErrDailyTfLimit     BYTE "   [KHATA] Aaj ki transfer ki hadd poori ho chuki hai.", 0

    szSetOpt5               BYTE "     [5] Switch Language (English / Roman Urdu)", 0
    szFmtBalLabel           BYTE "   Formatted Balance            : PKR ", 0

.code

; -----------------------------------------------------------------------------
; UI_WriteL
; Writes English string (EDX) or Roman Urdu string (ESI) per languageMode.
; Receives: EDX = English string ptr, ESI = Roman Urdu string ptr
; Preserves: All registers
; -----------------------------------------------------------------------------
UI_WriteL PROC
    push edx
    cmp gSysConfig.languageMode, LANG_ROMAN_URDU
    jne UseEnText
    mov edx, esi
UseEnText:
    call WriteString
    pop edx
    ret
UI_WriteL ENDP

; -----------------------------------------------------------------------------
; UI_ToggleLanguage
; Switches gSysConfig.languageMode between LANG_ENGLISH and LANG_ROMAN_URDU.
; -----------------------------------------------------------------------------
UI_ToggleLanguage PROC
    push eax
    push edx

    xor gSysConfig.languageMode, 1              ; Bitwise XOR flip 0 <-> 1
    cmp gSysConfig.languageMode, LANG_ROMAN_URDU
    je ShowUrSwitched

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szLangSwitchedEn
    call WriteString
    jmp SaveLangCfg

ShowUrSwitched:
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szLangSwitchedUr
    call WriteString

SaveLangCfg:
    call Crlf
    cmp gAutoSaveEnabled, 1
    jne LangDone
    call Hist_SaveAccountsToFile

LangDone:
    mov eax, THEME_NORMAL
    call SetTextColor
    pop edx
    pop eax
    ret
UI_ToggleLanguage ENDP

; -----------------------------------------------------------------------------
; UI_WriteCommaUint
; Formats unsigned 32-bit EAX with thousand-separator commas (e.g. 12,500).
; Preserves: All registers
; -----------------------------------------------------------------------------
.data
    gCommaBuf               BYTE 20 DUP(0)
.code
UI_WriteCommaUint PROC
    pushad
    mov edi, OFFSET gCommaBuf + 19
    mov BYTE PTR [edi], 0
    mov ebx, 10
    xor ecx, ecx                                ; digit counter

    cmp eax, 0
    jne CommaLoop
    dec edi
    mov BYTE PTR [edi], '0'
    jmp PrintCommaStr

CommaLoop:
    cmp eax, 0
    je PrintCommaStr
    cmp ecx, 0
    je NoCommaYet
    push eax
    mov eax, ecx
    push edx
    xor edx, edx
    push ebx
    mov ebx, 3
    div ebx
    pop ebx
    cmp edx, 0
    pop edx
    pop eax
    jne NoCommaYet
    dec edi
    mov BYTE PTR [edi], ','
NoCommaYet:
    xor edx, edx
    div ebx
    add dl, '0'
    dec edi
    mov BYTE PTR [edi], dl
    inc ecx
    jmp CommaLoop

PrintCommaStr:
    mov edx, edi
    call WriteString
    popad
    ret
UI_WriteCommaUint ENDP

ENDIF
