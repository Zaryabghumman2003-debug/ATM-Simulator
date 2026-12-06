; =============================================================================
; File:        src/admin.asm
; Module:      M13 - Administrator Authentication & Dashboard
; Description: Separate administrator login and 20-feature management portal:
;              Account CRUD/Controls, Tx/Security/Audit viewers, ATM Inventory
;              & Replenishment, Analytics, Report Export, Policy Config, and
;              Authorized System Reset.
; =============================================================================

.data
    szAdminBanner       BYTE " |            DAWOOD BANK ATM  |  ADMINISTRATOR PORTAL                |", 0
    szAdminLoginHdr     BYTE " |                   ADMINISTRATOR AUTHENTICATION                     |", 0
    szPromptAdminId     BYTE "   Enter Administrator ID       : ", 0
    szPromptAdminPass   BYTE "   Enter Administrator Passcode : ", 0
    szAdminAuthFail     BYTE "   [ERROR] Invalid Administrator credentials.", 0
    szAdminAuthOk       BYTE "   [SUCCESS] Administrator authenticated.", 0

    ; Main Admin Menu
    szAdmMenuHdr        BYTE " |                    ADMINISTRATOR DASHBOARD                         |", 0
    szAdmRow1           BYTE "   [1]  Create New Customer Account     [8]  ATM Cash Inventory & Warnings", 0
    szAdmRow2           BYTE "   [2]  View All Customer Accounts      [9]  Replenish ATM Cash Cassettes", 0
    szAdmRow3           BYTE "   [3]  Search Accounts & View Details  [10] System Banking Analytics", 0
    szAdmRow4           BYTE "   [4]  Account Controls (Freeze/Unlock)[11] Export System Reports (TXT/CSV)", 0
    szAdmRow5           BYTE "   [5]  View Transaction Records        [12] Configure Limits, Fees & Policy", 0
    szAdmRow6           BYTE "   [6]  View Suspicious Activity Events [13] Save All Data Stores to Disk", 0
    szAdmRow7           BYTE "   [7]  View Audit Trail Logs           [14] Authorized System Factory Reset", 0
    szAdmRow0           BYTE "   [0]  Logout Administrator Portal", 0
    szPromptAdmChoice   BYTE "   Select Admin option (0-14): ", 0

    ; Search / Controls Submenus
    szAdmSrchPrompt     BYTE "   Search by [1] Card Number or [2] Customer Name: ", 0
    szAdmCtrlHdr        BYTE " |                  ACCOUNT STATUS & LIFECYCLE CONTROLS               |", 0
    szAdmCtrlOpt1       BYTE "     [1] Activate Account       [4] Unfreeze Account", 0
    szAdmCtrlOpt2       BYTE "     [2] Deactivate Account     [5] Admin Unlock (Clear PIN Lock)", 0
    szAdmCtrlOpt3       BYTE "     [3] Freeze Account         [6] Delete Customer Account", 0
    szAdmCtrlOpt0       BYTE "     [0] Return", 0
    szPromptTargetCardA BYTE "   Enter Target Card Number     : ", 0
    szPromptConfirmDel  BYTE "   CONFIRM PERMANENT ACCOUNT DELETION? (Y/N): ", 0
    szAdmOpDone         BYTE "   [SUCCESS] Administrative operation completed.", 0

    ; Tx Viewer Submenu
    szAdmTxOptPrompt    BYTE "   View Txns: [1] All  [2] By Card#  [3] Search Tx ID  [0] Back: ", 0

    ; Suspicious Events & Audit Trail Strings
    szSuspHdr           BYTE " |                  SUSPICIOUS ACTIVITY & SECURITY EVENTS             |", 0
    szSuspCols          BYTE "   EVT#  | DATE       | CARD  | EVENT TYPE         | SEV | AMOUNT   | REV", 0
    szSuspRule          BYTE "   ------+------------+-------+--------------------+-----+----------+----", 0
    szSuspEmpty         BYTE "   No security or suspicious events recorded.", 0
    szPromptMarkRev     BYTE "   Mark all displayed events as REVIEWED? (Y/N): ", 0

    szAudHdr            BYTE " |                       SYSTEM AUDIT TRAIL LOGS                      |", 0
    szAudCols           BYTE "   AUD#  | DATE       | CARD  | OPERATION          | STAT | REF#  | AMOUNT", 0
    szAudRule           BYTE "   ------+------------+-------+--------------------+------+-------+-------", 0
    szAudEmpty          BYTE "   No audit trail entries recorded yet.", 0

    ; Security Event Type Labels (fixed 18 chars)
    szSecEvt1           BYTE "RAPID WITHDRAWALS ", 0
    szSecEvt2           BYTE "LARGE TRANSACTION ", 0
    szSecEvt3           BYTE "3-STRIKE PIN LOCK ", 0
    szSecEvt4           BYTE "REPEAT TRANSFER   ", 0
    szSecEvt5           BYTE "OTP VERIFY FAIL   ", 0
    szSecEvt6           BYTE "ACCOUNT FROZEN    ", 0
    szSecEvt7           BYTE "SESSION TIMEOUT   ", 0

    ; Audit Operation Type Labels (fixed 18 chars)
    szOpLbl1            BYTE "TX SUCCESS        ", 0
    szOpLbl2            BYTE "TX FAILED         ", 0
    szOpLbl3            BYTE "LOGIN SUCCESS     ", 0
    szOpLbl4            BYTE "LOGIN FAILED      ", 0
    szOpLbl5            BYTE "PIN CHANGED       ", 0
    szOpLbl6            BYTE "ACCOUNT CREATED   ", 0
    szOpLbl7            BYTE "ACCOUNT DELETED   ", 0
    szOpLbl8            BYTE "ACCOUNT FROZEN    ", 0
    szOpLbl9            BYTE "ACCOUNT UNFROZEN  ", 0
    szOpLbl10           BYTE "ADMIN UNLOCK      ", 0
    szOpLbl11           BYTE "CASH REPLENISHED  ", 0
    szOpLbl12           BYTE "ADMIN CONFIG/OP   ", 0
    szOpLbl13           BYTE "SECURITY EVENT    ", 0
    szOpLbl14           BYTE "SYSTEM RESET      ", 0
    szOpLbl15           BYTE "ACCT STATUS CHG   ", 0
    szOpLbl16           BYTE "CARDLESS OTP GEN  ", 0
    szOpLbl17           BYTE "QR TRANSACTION    ", 0
    szOpLbl18           BYTE "V1->V2 MIGRATION  ", 0

    ; ATM Cash Inventory & Replenish Strings
    szInvHdr            BYTE " |                    ATM CASH CASSETTE INVENTORY                     |", 0
    szInvRow5000        BYTE "     [1] Rs. 5000 Notes : ", 0
    szInvRow1000        BYTE "     [2] Rs. 1000 Notes : ", 0
    szInvRow500         BYTE "     [3] Rs.  500 Notes : ", 0
    szInvRow100         BYTE "     [4] Rs.  100 Notes : ", 0
    szInvRow50          BYTE "     [5] Rs.   50 Notes : ", 0
    szInvRow10          BYTE "     [6] Rs.   10 Notes : ", 0
    szInvRow1           BYTE "     [7] Rs.    1 Units : ", 0
    szInvTotalLbl       BYTE "   Total Available ATM Cash : PKR ", 0
    szInvThreshLbl      BYTE "   Low-Cash Warning Thresh  : PKR ", 0
    szInvDispLbl        BYTE "   Cumulative Dispensed     : PKR ", 0
    szInvRepLbl         BYTE "   Cumulative Replenished   : PKR ", 0
    szInvHealthy        BYTE "   [STATUS] ATM Cash Inventory is HEALTHY.", 0
    szPromptRepDenom    BYTE "   Select Denomination (1-7, 0=Cancel): ", 0
    szPromptRepCount    BYTE "   Enter Note Quantity to Add         : ", 0
    szRepOkMsg          BYTE "   [SUCCESS] ATM cash replenished by PKR ", 0

    ; Config Policy Submenu
    szCfgHdr            BYTE " |                  SYSTEM & SECURITY POLICY SETTINGS                 |", 0
    szCfgOpt1           BYTE "     [1] Daily Withdrawal Limit : PKR ", 0
    szCfgOpt2           BYTE "     [2] Daily Deposit Limit    : PKR ", 0
    szCfgOpt3           BYTE "     [3] Daily Transfer Limit   : PKR ", 0
    szCfgOpt4           BYTE "     [4] Minimum Balance Rule   : PKR ", 0
    szCfgOpt5           BYTE "     [5] Flat Transfer/QR Fee   : PKR ", 0
    szCfgOpt6           BYTE "     [6] Temp Lock Duration (s) : ", 0
    szCfgOpt7           BYTE "     [7] Session Timeout (s)    : ", 0
    szCfgOpt8           BYTE "     [8] Suspicious Large Tx    : PKR ", 0
    szCfgOpt9           BYTE "     [9] Change Admin Passcode", 0
    szCfgOpt0           BYTE "     [0] Return", 0
    szPromptCfgOpt      BYTE "   Select policy to modify (0-9): ", 0
    szPromptNewVal      BYTE "   Enter new value              : ", 0
    szPromptNewAdmPass  BYTE "   Enter new Admin Passcode     : ", 0

    szPromptSysReset    BYTE "   CONFIRM AUTHORIZED SYSTEM RESET (WIPES SAVED DATA)? (Y/N): ", 0
    szAdminPassBuf      BYTE 32 DUP(0)

.code

; -----------------------------------------------------------------------------
; Admin_ReadMaskedPasscode (Internal)
; Reads masked string into szAdminPassBuf (supports * echo in interactive mode).
; Returns: CF = 0 if non-empty, CF = 1 if empty/timeout
; -----------------------------------------------------------------------------
Admin_ReadMaskedPasscode PROC
    push ebx
    push ecx
    push edx
    push esi

    cmp gIsInteractiveConsole, 1
    jne AdmPipedPass

    xor ecx, ecx
    mov esi, OFFSET szAdminPassBuf
AdmKeyLoop:
    call Val_ReadKeyNoFlush
    jc AdmPassFail
    cmp al, 0Dh
    je AdmPassEnter
    cmp al, 08h
    je AdmPassBksp
    cmp al, 20h
    jb AdmKeyLoop
    cmp ecx, 24
    jae AdmKeyLoop

    mov BYTE PTR [esi + ecx], al
    inc ecx
    push eax
    mov al, '*'
    call WriteChar
    pop eax
    jmp AdmKeyLoop

AdmPassBksp:
    cmp ecx, 0
    je AdmKeyLoop
    dec ecx
    mov al, 08h
    call WriteChar
    mov al, ' '
    call WriteChar
    mov al, 08h
    call WriteChar
    jmp AdmKeyLoop

AdmPassEnter:
    call Crlf
    cmp ecx, 0
    je AdmPassFail
    mov BYTE PTR [esi + ecx], 0
    clc
    jmp AdmPassDone

AdmPipedPass:
    mov edx, OFFSET szAdminPassBuf
    mov ecx, SIZEOF szAdminPassBuf
    call Val_ReadStringLine
    jc AdmPassFail
    mov edx, OFFSET szMaskedEcho
    call WriteString
    call Crlf
    clc
    jmp AdmPassDone

AdmPassFail:
    mov BYTE PTR [szAdminPassBuf], 0
    stc
AdmPassDone:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Admin_ReadMaskedPasscode ENDP

; -----------------------------------------------------------------------------
; Admin_DrawBanner (Internal)
; -----------------------------------------------------------------------------
Admin_DrawBanner PROC
    push eax
    push edx

    cmp gIsInteractiveConsole, 1
    jne SkipAdmCls
    call Clrscr
SkipAdmCls:
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineDouble
    call WriteString
    call Crlf

    mov eax, THEME_ADMIN_HEADER
    call SetTextColor
    mov edx, OFFSET szAdminBanner
    call WriteString
    mov eax, THEME_NORMAL
    call SetTextColor
    call Crlf

    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineDouble
    call WriteString
    call Crlf
    pop edx
    pop eax
    ret
Admin_DrawBanner ENDP

; -----------------------------------------------------------------------------
; Admin_Authenticate
; Verifies Admin ID and hashed Admin Passcode.
; Returns: CF = 0 if authenticated, CF = 1 otherwise
; -----------------------------------------------------------------------------
Admin_Authenticate PROC
    push eax
    push ebx
    push edx
    push esi

    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAdminLoginHdr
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
    mov edx, OFFSET szPromptAdminId
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmAuthBad
    mov ebx, eax

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptAdminPass
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Admin_ReadMaskedPasscode
    jc AdmAuthBad

    cmp ebx, gSysConfig.adminId
    jne AdmAuthBad

    mov esi, OFFSET szAdminPassBuf
    call Hist_ComputeStringHash
    cmp eax, gSysConfig.adminPasscodeHash
    jne AdmAuthBad

    ; Wipe plaintext passcode buffer immediately
    mov BYTE PTR [szAdminPassBuf], 0
    xor eax, eax
    mov ebx, OP_ADMIN_OP
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szAdminAuthOk
    call WriteString
    call Crlf
    call UI_Pause
    pop esi
    pop edx
    pop ebx
    pop eax
    clc
    ret

AdmAuthBad:
    mov BYTE PTR [szAdminPassBuf], 0
    xor eax, eax
    mov ebx, OP_LOGIN_FAILED
    mov ecx, STATUS_ERR_PIN_MISMATCH
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent

    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szAdminAuthFail
    call WriteString
    call Crlf
    call UI_Pause
    pop esi
    pop edx
    pop ebx
    pop eax
    stc
    ret
Admin_Authenticate ENDP

; -----------------------------------------------------------------------------
; Admin_GetSecEvtLabel / Admin_GetOpLabel (Internal)
; -----------------------------------------------------------------------------
Admin_GetSecEvtLabel PROC
    cmp eax, SEC_EVT_RAPID_WD
    je Se1
    cmp eax, SEC_EVT_LARGE_TX
    je Se2
    cmp eax, SEC_EVT_FAILED_PIN_LOCK
    je Se3
    cmp eax, SEC_EVT_REPEAT_TRANSFER
    je Se4
    cmp eax, SEC_EVT_OTP_FAIL
    je Se5
    cmp eax, SEC_EVT_ADMIN_FREEZE
    je Se6
    mov edx, OFFSET szSecEvt7
    ret
Se1:
    mov edx, OFFSET szSecEvt1
    ret
Se2:
    mov edx, OFFSET szSecEvt2
    ret
Se3:
    mov edx, OFFSET szSecEvt3
    ret
Se4:
    mov edx, OFFSET szSecEvt4
    ret
Se5:
    mov edx, OFFSET szSecEvt5
    ret
Se6:
    mov edx, OFFSET szSecEvt6
    ret
Admin_GetSecEvtLabel ENDP

Admin_GetOpLabel PROC
    cmp eax, 1
    je Op1
    cmp eax, 2
    je Op2
    cmp eax, 3
    je Op3
    cmp eax, 4
    je Op4
    cmp eax, 5
    je Op5
    cmp eax, 6
    je Op6
    cmp eax, 7
    je Op7
    cmp eax, 8
    je Op8
    cmp eax, 9
    je Op9
    cmp eax, 10
    je Op10
    cmp eax, 11
    je Op11
    cmp eax, 12
    je Op12
    cmp eax, 13
    je Op13
    cmp eax, 14
    je Op14
    cmp eax, 15
    je Op15
    cmp eax, 16
    je Op16
    cmp eax, 17
    je Op17
    mov edx, OFFSET szOpLbl18
    ret
Op1:  mov edx, OFFSET szOpLbl1
      ret
Op2:  mov edx, OFFSET szOpLbl2
      ret
Op3:  mov edx, OFFSET szOpLbl3
      ret
Op4:  mov edx, OFFSET szOpLbl4
      ret
Op5:  mov edx, OFFSET szOpLbl5
      ret
Op6:  mov edx, OFFSET szOpLbl6
      ret
Op7:  mov edx, OFFSET szOpLbl7
      ret
Op8:  mov edx, OFFSET szOpLbl8
      ret
Op9:  mov edx, OFFSET szOpLbl9
      ret
Op10: mov edx, OFFSET szOpLbl10
      ret
Op11: mov edx, OFFSET szOpLbl11
      ret
Op12: mov edx, OFFSET szOpLbl12
      ret
Op13: mov edx, OFFSET szOpLbl13
      ret
Op14: mov edx, OFFSET szOpLbl14
      ret
Op15: mov edx, OFFSET szOpLbl15
      ret
Op16: mov edx, OFFSET szOpLbl16
      ret
Op17: mov edx, OFFSET szOpLbl17
      ret
Admin_GetOpLabel ENDP

; -----------------------------------------------------------------------------
; Admin_UI_AccountControls
; Activate/Deactivate, Freeze/Unfreeze, Admin Unlock, Delete Account.
; -----------------------------------------------------------------------------
Admin_UI_AccountControls PROC
    pushad

CtrlLoop:
    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAdmCtrlHdr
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
    mov edx, OFFSET szAdmCtrlOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmCtrlOpt2
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmCtrlOpt3
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAdmCtrlOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptChoice
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CtrlBadChoice
    cmp eax, 0
    je CtrlExit
    cmp eax, 6
    ja CtrlBadChoice
    mov edi, eax                                ; EDI = operation 1..6

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTargetCardA
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CtrlBadInput
    mov ebx, eax                                ; EBX = cardNumber

    cmp edi, 1
    je DoAct
    cmp edi, 2
    je DoDeact
    cmp edi, 3
    je DoFrz
    cmp edi, 4
    je DoUnfrz
    cmp edi, 5
    je DoUnl
    jmp DoDel

DoAct:
    mov eax, ebx
    mov ebx, 1
    call AcctMgr_SetActiveState
    jmp CtrlResult
DoDeact:
    mov eax, ebx
    xor ebx, ebx
    call AcctMgr_SetActiveState
    jmp CtrlResult
DoFrz:
    mov eax, ebx
    mov ebx, 1
    call AcctMgr_SetFreezeState
    jmp CtrlResult
DoUnfrz:
    mov eax, ebx
    xor ebx, ebx
    call AcctMgr_SetFreezeState
    jmp CtrlResult
DoUnl:
    mov eax, ebx
    call AcctMgr_AdminUnlock
    jmp CtrlResult
DoDel:
    mov eax, ebx
    call Acct_FindByCardNumber
    jc CtrlNotFnd
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szPromptConfirmDel
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc CtrlCancelled
    cmp eax, 1
    jne CtrlCancelled
    mov eax, ebx
    call AcctMgr_DeleteAccount
    jmp CtrlResult

CtrlNotFnd:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp CtrlResult
CtrlCancelled:
    mov eax, STATUS_ERR_CANCELLED
CtrlResult:
    cmp eax, STATUS_OK
    jne CtrlErr
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szAdmOpDone
    call WriteString
    call Crlf
    call UI_Pause
    jmp CtrlLoop

CtrlBadChoice:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp CtrlLoop
CtrlBadInput:
    mov eax, 99
CtrlErr:
    call UI_ShowEngineError
    call UI_Pause
    jmp CtrlLoop

CtrlExit:
    popad
    ret
Admin_UI_AccountControls ENDP

; -----------------------------------------------------------------------------
; Admin_UI_ViewSuspiciousEvents
; Displays suspicious/security events and offers marking them reviewed.
; -----------------------------------------------------------------------------
Admin_UI_ViewSuspiciousEvents PROC
    pushad

    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szSuspHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    cmp gSecEventCount, 0
    jne HasSecEvts
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szSuspEmpty
    call WriteString
    call Crlf
    call UI_Pause
    jmp SecViewDone

HasSecEvts:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szSuspCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szSuspRule
    call WriteString
    call Crlf

    xor ebx, ebx
    cmp gSecEventCount, MAX_SEC_EVENTS
    jb SecStartOk
    mov ebx, gSecEventWriteIdx
SecStartOk:
    mov ecx, gSecEventCount

SecRowLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF SECURITY_EVENT
    mul edx
    mov esi, OFFSET gSecurityEvents
    add esi, eax

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szHash
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).eventId
    mov ecx, 4
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).datePacked
    call Analyt_PrintDatePacked

    mov edx, OFFSET szColSep
    call WriteString
    mov edx, OFFSET szCardHash
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).cardNumber
    mov ecx, 4
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).eventType
    call Admin_GetSecEvtLabel
    call WriteString

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, THEME_WARNING
    call SetTextColor
    mov eax, (SECURITY_EVENT PTR [esi]).severity
    mov ecx, 3
    call UI_PrintPaddedUint

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).amount
    mov ecx, 8
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (SECURITY_EVENT PTR [esi]).reviewed
    call WriteDec
    call Crlf

    inc ebx
    cmp ebx, MAX_SEC_EVENTS
    jb SecNoWrap
    xor ebx, ebx
SecNoWrap:
    pop ecx
    dec ecx
    jnz SecRowLoop

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptMarkRev
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc SecViewDone
    cmp eax, 1
    jne SecViewDone

    ; Mark all events reviewed
    xor ecx, ecx
    mov esi, OFFSET gSecurityEvents
MarkRevLoop:
    cmp ecx, gSecEventCount
    jae SaveRevState
    mov (SECURITY_EVENT PTR [esi]).reviewed, 1
    add esi, SIZEOF SECURITY_EVENT
    inc ecx
    jmp MarkRevLoop
SaveRevState:
    cmp gAutoSaveEnabled, 1
    jne SecViewDone
    call Hist_SaveAccountsToFile

SecViewDone:
    popad
    ret
Admin_UI_ViewSuspiciousEvents ENDP

; -----------------------------------------------------------------------------
; Admin_UI_ViewAuditLogs
; Displays recorded audit trail entries (last 25 for console readability).
; -----------------------------------------------------------------------------
Admin_UI_ViewAuditLogs PROC
    pushad

    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAudHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    call Crlf

    cmp gAuditCount, 0
    jne HasAudLogs
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAudEmpty
    call WriteString
    call Crlf
    call UI_Pause
    jmp AudViewDone

HasAudLogs:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAudCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAudRule
    call WriteString
    call Crlf

    xor ebx, ebx
    cmp gAuditCount, MAX_AUDIT_RECORDS
    jb AudStartOk
    mov ebx, gAuditWriteIdx
AudStartOk:
    mov ecx, gAuditCount
    ; Show at most latest 25 rows cleanly
    cmp ecx, 25
    jbe AudRowLoop
    mov eax, ecx
    sub eax, 25
    add ebx, eax
    cmp ebx, MAX_AUDIT_RECORDS
    jb AudClampOk
    sub ebx, MAX_AUDIT_RECORDS
AudClampOk:
    mov ecx, 25

AudRowLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF AUDIT_RECORD
    mul edx
    mov esi, OFFSET gAuditLogs
    add esi, eax

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szHash
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).auditId
    mov ecx, 4
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).datePacked
    call Analyt_PrintDatePacked

    mov edx, OFFSET szColSep
    call WriteString
    mov edx, OFFSET szCardHash
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).cardNumber
    mov ecx, 4
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).opType
    call Admin_GetOpLabel
    call WriteString

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).status
    mov ecx, 4
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).refTxId
    mov ecx, 5
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (AUDIT_RECORD PTR [esi]).amount
    call WriteDec
    call Crlf

    inc ebx
    cmp ebx, MAX_AUDIT_RECORDS
    jb AudNoWrap
    xor ebx, ebx
AudNoWrap:
    pop ecx
    dec ecx
    jnz AudRowLoop

    call UI_Pause
AudViewDone:
    popad
    ret
Admin_UI_ViewAuditLogs ENDP

; -----------------------------------------------------------------------------
; Admin_UI_ViewCashInventory
; Displays ATM banknote cassettes, totals, and low-cash status.
; -----------------------------------------------------------------------------
Admin_UI_ViewCashInventory PROC
    pushad

    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szInvHdr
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
    mov edx, OFFSET szInvRow5000
    call WriteString
    mov eax, gCashInventory.notes5000
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow1000
    call WriteString
    mov eax, gCashInventory.notes1000
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow500
    call WriteString
    mov eax, gCashInventory.notes500
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow100
    call WriteString
    mov eax, gCashInventory.notes100
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow50
    call WriteString
    mov eax, gCashInventory.notes50
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow10
    call WriteString
    mov eax, gCashInventory.notes10
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRow1
    call WriteString
    mov eax, gCashInventory.coins1
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szInvTotalLbl
    call WriteString
    call Cash_GetTotalAvailableCash
    call WriteDec
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szInvThreshLbl
    call WriteString
    mov eax, gCashInventory.lowCashThreshold
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvDispLbl
    call WriteString
    mov eax, gCashInventory.totalDispensed
    call WriteDec
    call Crlf

    mov edx, OFFSET szInvRepLbl
    call WriteString
    mov eax, gCashInventory.totalReplenished
    call WriteDec
    call Crlf
    call Crlf

    call Cash_IsLowCash
    jc ShowInvLow
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szInvHealthy
    call WriteString
    call Crlf
    jmp InvViewEnd
ShowInvLow:
    call UI_ShowLowCashWarningIfNeeded

InvViewEnd:
    call UI_Pause
    popad
    ret
Admin_UI_ViewCashInventory ENDP

; -----------------------------------------------------------------------------
; Admin_UI_ReplenishCash
; Allows admin to add banknote quantities to ATM cassettes and logs audit.
; -----------------------------------------------------------------------------
Admin_UI_ReplenishCash PROC
    pushad

    call Admin_UI_ViewCashInventory
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptRepDenom
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc RepBadInp
    cmp eax, 0
    je RepExit
    cmp eax, 7
    ja RepBadChoice
    dec eax
    mov esi, eax                                ; ESI = denom index 0..6

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptRepCount
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc RepBadInp
    cmp eax, 0
    je RepZeroErr
    cmp eax, 50000
    ja RepMaxErr
    mov ecx, eax

    call Cash_ReplenishDenomination             ; EAX = added PKR value
    push eax
    xor eax, eax
    mov ebx, OP_CASH_REPLENISH
    mov ecx, STATUS_OK
    xor edx, edx
    pop esi
    push esi
    call Sec_LogAuditEvent

    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szRepOkMsg
    call WriteString
    pop eax
    call WriteDec
    call Crlf
    call UI_Pause
    jmp RepExit

RepBadChoice:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp RepExit
RepZeroErr:
    mov eax, STATUS_ERR_ZERO
    jmp RepShowErr
RepMaxErr:
    mov eax, STATUS_ERR_MAX_TX
    jmp RepShowErr
RepBadInp:
    mov eax, 99
RepShowErr:
    call UI_ShowEngineError
    call UI_Pause
RepExit:
    popad
    ret
Admin_UI_ReplenishCash ENDP

; -----------------------------------------------------------------------------
; Admin_UI_ConfigurePolicies
; Modify daily limits, min balance, fee, lock duration, timeout, or passcode.
; -----------------------------------------------------------------------------
Admin_UI_ConfigurePolicies PROC
    pushad

CfgLoop:
    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szCfgHdr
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
    mov edx, OFFSET szCfgOpt1
    call WriteString
    mov eax, gSysConfig.dailyWithdrawLimit
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt2
    call WriteString
    mov eax, gSysConfig.dailyDepositLimit
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt3
    call WriteString
    mov eax, gSysConfig.dailyTransferLimit
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt4
    call WriteString
    mov eax, gSysConfig.minAccountBalance
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt5
    call WriteString
    mov eax, gSysConfig.transferFeeFlat
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt6
    call WriteString
    mov eax, gSysConfig.lockDurationSec
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt7
    call WriteString
    mov eax, gSysConfig.sessionTimeoutSec
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt8
    call WriteString
    mov eax, gSysConfig.suspLargeTxAmt
    call WriteDec
    call Crlf

    mov edx, OFFSET szCfgOpt9
    call WriteString
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szCfgOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptCfgOpt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CfgBadChoice
    cmp eax, 0
    je CfgDone
    cmp eax, 9
    ja CfgBadChoice
    cmp eax, 9
    je DoChgAdmPass

    mov ebx, eax
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptNewVal
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc CfgBadInp

    cmp ebx, 1
    je SetWdLim
    cmp ebx, 2
    je SetDepLim
    cmp ebx, 3
    je SetTfLim
    cmp ebx, 4
    je SetMinBal
    cmp ebx, 5
    je SetFee
    cmp ebx, 6
    je SetLockDur
    cmp ebx, 7
    je SetTimeout
    mov gSysConfig.suspLargeTxAmt, eax
    jmp CfgSaved
SetWdLim:
    mov gSysConfig.dailyWithdrawLimit, eax
    jmp CfgSaved
SetDepLim:
    mov gSysConfig.dailyDepositLimit, eax
    jmp CfgSaved
SetTfLim:
    mov gSysConfig.dailyTransferLimit, eax
    jmp CfgSaved
SetMinBal:
    mov gSysConfig.minAccountBalance, eax
    jmp CfgSaved
SetFee:
    mov gSysConfig.transferFeeFlat, eax
    jmp CfgSaved
SetLockDur:
    mov gSysConfig.lockDurationSec, eax
    jmp CfgSaved
SetTimeout:
    mov gSysConfig.sessionTimeoutSec, eax
    jmp CfgSaved

DoChgAdmPass:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptNewAdmPass
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Admin_ReadMaskedPasscode
    jc CfgBadInp
    mov esi, OFFSET szAdminPassBuf
    call Hist_ComputeStringHash
    mov gSysConfig.adminPasscodeHash, eax
    mov BYTE PTR [szAdminPassBuf], 0

CfgSaved:
    xor eax, eax
    mov ebx, OP_ADMIN_OP
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent
    cmp gAutoSaveEnabled, 1
    jne SkipCfgDisk
    call Hist_SaveAccountsToFile
SkipCfgDisk:
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szAdmOpDone
    call WriteString
    call Crlf
    call UI_Pause
    jmp CfgLoop

CfgBadChoice:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp CfgLoop
CfgBadInp:
    mov eax, 99
    call UI_ShowEngineError
    call UI_Pause
    jmp CfgLoop

CfgDone:
    popad
    ret
Admin_UI_ConfigurePolicies ENDP

; -----------------------------------------------------------------------------
; Admin_LoginAndDashboard
; Authenticates administrator and runs the 14-option (20-feature) dashboard.
; -----------------------------------------------------------------------------
Admin_LoginAndDashboard PROC
    pushad

    call Admin_Authenticate
    jc AdmPortalExit

AdmMenuLoop:
    call Admin_DrawBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAdmMenuHdr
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
    mov edx, OFFSET szAdmRow1
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow2
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow3
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow4
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow5
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow6
    call WriteString
    call Crlf
    mov edx, OFFSET szAdmRow7
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAdmRow0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptAdmChoice
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmMenuInv

    cmp eax, 0
    je AdmPortalExit
    cmp eax, 1
    je AdmOptCreate
    cmp eax, 2
    je AdmOptListAll
    cmp eax, 3
    je AdmOptSearch
    cmp eax, 4
    je AdmOptControls
    cmp eax, 5
    je AdmOptTxView
    cmp eax, 6
    je AdmOptSuspicious
    cmp eax, 7
    je AdmOptAudit
    cmp eax, 8
    je AdmOptInventory
    cmp eax, 9
    je AdmOptReplenish
    cmp eax, 10
    je AdmOptAnalytics
    cmp eax, 11
    je AdmOptExport
    cmp eax, 12
    je AdmOptConfig
    cmp eax, 13
    je AdmOptSaveAll
    cmp eax, 14
    je AdmOptReset

AdmMenuInv:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp AdmMenuLoop

AdmOptCreate:
    call AcctMgr_UI_CreateAccountDialog
    jmp AdmMenuLoop

AdmOptListAll:
    call AcctMgr_UI_ListAllAccounts
    call UI_Pause
    jmp AdmMenuLoop

AdmOptSearch:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAdmSrchPrompt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmMenuInv
    cmp eax, 1
    je AdmSrchCard
    cmp eax, 2
    je AdmSrchName
    jmp AdmMenuInv
AdmSrchCard:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTargetCardA
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmMenuInv
    call Acct_FindByCardNumber
    jc AdmSrchNotFnd
    call AcctMgr_UI_ViewDetails
    call UI_Pause
    jmp AdmMenuLoop
AdmSrchNotFnd:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    call UI_ShowEngineError
    call UI_Pause
    jmp AdmMenuLoop
AdmSrchName:
    call AcctMgr_UI_SearchByName
    jmp AdmMenuLoop

AdmOptControls:
    call Admin_UI_AccountControls
    jmp AdmMenuLoop

AdmOptTxView:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAdmTxOptPrompt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmMenuInv
    cmp eax, 0
    je AdmMenuLoop
    cmp eax, 1
    je AdmTxAll
    cmp eax, 2
    je AdmTxByCard
    cmp eax, 3
    je AdmTxById
    jmp AdmMenuInv
AdmTxAll:
    xor eax, eax
    xor ebx, ebx
    xor ecx, ecx
    call Analyt_UI_ShowFullStatement
    jmp AdmMenuLoop
AdmTxByCard:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptTargetCardA
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc AdmMenuInv
    xor ebx, ebx
    xor ecx, ecx
    call Analyt_UI_ShowFullStatement
    jmp AdmMenuLoop
AdmTxById:
    call Analyt_UI_SearchTxById
    jmp AdmMenuLoop

AdmOptSuspicious:
    call Admin_UI_ViewSuspiciousEvents
    jmp AdmMenuLoop

AdmOptAudit:
    call Admin_UI_ViewAuditLogs
    jmp AdmMenuLoop

AdmOptInventory:
    call Admin_UI_ViewCashInventory
    jmp AdmMenuLoop

AdmOptReplenish:
    call Admin_UI_ReplenishCash
    jmp AdmMenuLoop

AdmOptAnalytics:
    call Analyt_UI_ShowSystemDashboard
    jmp AdmMenuLoop

AdmOptExport:
    call Analyt_ExportSystemReport
    jc AdmExpErr
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szExpOkMsg
    call WriteString
    mov edx, OFFSET szExpSysTxt
    call WriteString
    call Crlf
    call UI_Pause
    jmp AdmMenuLoop
AdmExpErr:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szExpErrMsg
    call WriteString
    call Crlf
    call UI_Pause
    jmp AdmMenuLoop

AdmOptConfig:
    call Admin_UI_ConfigurePolicies
    jmp AdmMenuLoop

AdmOptSaveAll:
    mov gAutoSaveEnabled, 1
    call Hist_SaveAll
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szSavedOk
    call WriteString
    call Crlf
    call UI_Pause
    jmp AdmMenuLoop

AdmOptReset:
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szPromptSysReset
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc AdmMenuLoop
    cmp eax, 1
    jne AdmMenuLoop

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
    xor eax, eax
    mov ebx, OP_SYSTEM_RESET
    mov ecx, STATUS_OK
    xor edx, edx
    xor esi, esi
    call Sec_LogAuditEvent
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szResetOk
    call WriteString
    call Crlf
    call UI_Pause
    jmp AdmMenuLoop

AdmPortalExit:
    popad
    ret
Admin_LoginAndDashboard ENDP
