; =============================================================================
; File:        src/analytics.asm
; Module:      M12 - Banking Analytics, Tx Search & TXT/CSV Statement Exporter
; Description: Computes system-wide and daily banking analytics, searches
;              transactions by ID or account with date-range filtering, and
;              exports human-readable TXT and CSV statements/reports without
;              exposing confidential authentication secrets (PINs / OTPs).
; =============================================================================

.data
    ; Aggregated Analytics Counters
    gStatTotalAccts         DWORD 0
    gStatActiveAccts        DWORD 0
    gStatFrozenAccts        DWORD 0
    gStatLockedAccts        DWORD 0
    gStatTotalDeposits      DWORD 0
    gStatTotalWithdrawals   DWORD 0
    gStatTotalTransfers     DWORD 0
    gStatTotalCharges       DWORD 0
    gStatDailyDeposits      DWORD 0
    gStatDailyWithdrawals   DWORD 0
    gStatDailyTransfers     DWORD 0
    gStatTotalAtmCash       DWORD 0
    gStatTxCount            DWORD 0
    gStatSuspiciousCount    DWORD 0
    gStatMostFreqType       DWORD 0
    gStatMostFreqCount      DWORD 0
    gTypeCounts             DWORD 10 DUP(0)

    ; Statement & Export Paths
    szExpStmtTxt            BYTE "data\statement_export.txt", 0
    szExpStmtCsv            BYTE "data\statement_export.csv", 0
    szExpSysTxt             BYTE "data\system_report.txt", 0
    szExpSysCsv             BYTE "data\system_report.csv", 0
    gExpHandle              DWORD -1
    gExpNumBuf              BYTE 16 DUP(0)
    gExpDateBuf             BYTE 16 DUP(0)

    ; Export Text Templates
    szCsvStmtHeader         BYTE "TxID,Date,Time,Card,TargetCard,Type,Status,Amount,Fee,BalanceBefore,BalanceAfter", 0Dh, 0Ah, 0
    szTxtStmtBanner         BYTE "=== DAWOOD BANK ATM - ACCOUNT STATEMENT EXPORT ===", 0Dh, 0Ah, 0
    szTxtSysBanner          BYTE "=== DAWOOD BANK ATM - SYSTEM ANALYTICS REPORT ===", 0Dh, 0Ah, 0
    szTxtAcctPrefix         BYTE "Account Card #", 0
    szTxtBalPrefix          BYTE " | Current Balance: PKR ", 0
    szTxtRangePrefix        BYTE "Date Range: ", 0
    szTxtAllDates           BYTE "ALL DATES", 0
    szTxtTo                 BYTE " to ", 0
    szComma                 BYTE ",", 0
    szPipe                  BYTE " | ", 0
    szCrlfStr               BYTE 0Dh, 0Ah, 0
    szStatSuccessStr        BYTE "SUCCESS", 0
    szStatFailStr           BYTE "FAILED", 0
    szStatCancelStr         BYTE "CANCELLED", 0

    ; Interactive Menu & Prompt Strings
    szStmtMenuHdr           BYTE " |               STATEMENTS, SEARCH & EXPORT CENTER                   |", 0
    szStmtOpt1              BYTE "     [1] Full Account Statement (Date-Range Filtered)", 0
    szStmtOpt2              BYTE "     [2] Search Transaction by Reference ID", 0
    szStmtOpt3              BYTE "     [3] Export Account Statement to TXT (data\statement_export.txt)", 0
    szStmtOpt4              BYTE "     [4] Export Account Statement to CSV (data\statement_export.csv)", 0
    szStmtOpt0              BYTE "     [0] Return", 0
    szPromptStmtOpt         BYTE "   Select option (0-4): ", 0
    szPromptStartDate       BYTE "   Start Date (YYYYMMDD, or 0 for all): ", 0
    szPromptEndDate         BYTE "   End Date   (YYYYMMDD, or 0 for all): ", 0
    szPromptTxId            BYTE "   Enter Transaction Reference ID (#)   : ", 0
    szTxNotFound            BYTE "   No matching transaction records found.", 0
    szExpOkMsg              BYTE "   [SUCCESS] Exported file: ", 0
    szExpErrMsg             BYTE "   [ERROR] Could not write export file.", 0

    ; Detailed Tx View Labels
    szTxDetHdr              BYTE " |                      TRANSACTION DETAILS                           |", 0
    szTxDetId               BYTE "   Transaction ID : #", 0
    szTxDetDate             BYTE "   Date / Time    : ", 0
    szTxDetCard             BYTE "   Account Card   : #", 0
    szTxDetTarget           BYTE "   Target Card    : #", 0
    szTxDetType             BYTE "   Type           : ", 0
    szTxDetAmt              BYTE "   Amount         : PKR ", 0
    szTxDetFee              BYTE "   Charges/Fee    : PKR ", 0
    szTxDetBefore           BYTE "   Balance Before : PKR ", 0
    szTxDetAfter            BYTE "   Balance After  : PKR ", 0
    szTxDetSusp             BYTE "   Security Flag  : [SUSPICIOUS REVIEW]", 0

    ; Full Statement Table Headers
    szFullCols              BYTE "   REF#  | DATE       | TYPE            | AMOUNT     | BAL AFTER", 0
    szFullRule              BYTE "   ------+------------+-----------------+------------+-----------", 0

    ; Analytics Display Strings
    szAnalytHdr             BYTE " |                   SYSTEM BANKING ANALYTICS                         |", 0
    szAnTotAccts            BYTE "   Total Registered Accounts  : ", 0
    szAnActAccts            BYTE "   Active Accounts            : ", 0
    szAnFrzAccts            BYTE "   Frozen Accounts            : ", 0
    szAnLckAccts            BYTE "   Locked Accounts            : ", 0
    szAnTotDep              BYTE "   Total Deposits (Overall)   : PKR ", 0
    szAnTotWd               BYTE "   Total Withdrawals (Overall): PKR ", 0
    szAnTotTf               BYTE "   Total Transfers (Overall)  : PKR ", 0
    szAnTotFee              BYTE "   Total Charges Collected    : PKR ", 0
    szAnDayDep              BYTE "   Today's Deposits           : PKR ", 0
    szAnDayWd               BYTE "   Today's Withdrawals        : PKR ", 0
    szAnDayTf               BYTE "   Today's Transfers          : PKR ", 0
    szAnAtmCash             BYTE "   Total ATM Cash Available   : PKR ", 0
    szAnTxCount             BYTE "   Total Recorded Txns        : ", 0
    szAnSuspCount           BYTE "   Security / Suspicious Evts : ", 0
    szAnTopType             BYTE "   Most Frequent Tx Type      : ", 0

.code

; -----------------------------------------------------------------------------
; Exp_WriteZ (Internal)
; Writes null-terminated string at EDX to gExpHandle.
; Preserves: All registers
; -----------------------------------------------------------------------------
Exp_WriteZ PROC
    pushad
    cmp gExpHandle, -1
    je ExpWzDone
    mov esi, edx
    INVOKE Str_length, esi                      ; EAX = length
    cmp eax, 0
    je ExpWzDone
    mov ecx, eax
    mov eax, gExpHandle
    mov edx, esi
    call WriteToFile
ExpWzDone:
    popad
    ret
Exp_WriteZ ENDP

; -----------------------------------------------------------------------------
; Exp_WriteU32 (Internal)
; Formats unsigned EAX in decimal and writes to gExpHandle.
; Preserves: All registers
; -----------------------------------------------------------------------------
Exp_WriteU32 PROC
    pushad
    mov edi, OFFSET gExpNumBuf + 15
    mov BYTE PTR [edi], 0
    mov ebx, 10
    cmp eax, 0
    jne U32Loop
    dec edi
    mov BYTE PTR [edi], '0'
    jmp U32Out
U32Loop:
    cmp eax, 0
    je U32Out
    xor edx, edx
    div ebx
    add dl, '0'
    dec edi
    mov BYTE PTR [edi], dl
    jmp U32Loop
U32Out:
    mov edx, edi
    call Exp_WriteZ
    popad
    ret
Exp_WriteU32 ENDP

; -----------------------------------------------------------------------------
; Exp_WriteDate8 (Internal)
; Formats packed YYYYMMDD in EAX as YYYY-MM-DD and writes to gExpHandle.
; -----------------------------------------------------------------------------
Exp_WriteDate8 PROC
    pushad
    mov ebx, 10000
    xor edx, edx
    div ebx                                     ; EAX = YYYY, EDX = MMDD
    push edx
    call Exp_WriteU32
    mov gExpDateBuf[0], '-'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax                                     ; EAX = MMDD
    mov ebx, 100
    xor edx, edx
    div ebx                                     ; EAX = MM, EDX = DD
    push edx
    cmp eax, 10
    jae M2Ok
    push eax
    mov gExpDateBuf[0], '0'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
M2Ok:
    call Exp_WriteU32
    mov gExpDateBuf[0], '-'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax                                     ; EAX = DD
    cmp eax, 10
    jae D2Ok
    push eax
    mov gExpDateBuf[0], '0'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
D2Ok:
    call Exp_WriteU32
    popad
    ret
Exp_WriteDate8 ENDP

; -----------------------------------------------------------------------------
; Exp_WriteTime6 (Internal)
; Formats packed HHMMSS in EAX as HH:MM:SS and writes to gExpHandle.
; -----------------------------------------------------------------------------
Exp_WriteTime6 PROC
    pushad
    mov ebx, 10000
    xor edx, edx
    div ebx                                     ; EAX = HH, EDX = MMSS
    push edx
    cmp eax, 10
    jae H2Ok
    push eax
    mov gExpDateBuf[0], '0'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
H2Ok:
    call Exp_WriteU32
    mov gExpDateBuf[0], ':'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
    mov ebx, 100
    xor edx, edx
    div ebx                                     ; EAX = MM, EDX = SS
    push edx
    cmp eax, 10
    jae Min2Ok
    push eax
    mov gExpDateBuf[0], '0'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
Min2Ok:
    call Exp_WriteU32
    mov gExpDateBuf[0], ':'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
    cmp eax, 10
    jae S2Ok
    push eax
    mov gExpDateBuf[0], '0'
    mov gExpDateBuf[1], 0
    mov edx, OFFSET gExpDateBuf
    call Exp_WriteZ
    pop eax
S2Ok:
    call Exp_WriteU32
    popad
    ret
Exp_WriteTime6 ENDP

; -----------------------------------------------------------------------------
; Analyt_PrintDatePacked (Console)
; Prints YYYY-MM-DD from EAX = YYYYMMDD.
; -----------------------------------------------------------------------------
Analyt_PrintDatePacked PROC
    push eax
    push ebx
    push edx

    mov ebx, 10000
    xor edx, edx
    div ebx                                     ; EAX=YYYY, EDX=MMDD
    call WriteDec
    mov al, '-'
    call WriteChar
    mov eax, edx
    mov ebx, 100
    xor edx, edx
    div ebx                                     ; EAX=MM, EDX=DD
    call UI_PrintTwoDigits
    mov al, '-'
    call WriteChar
    mov eax, edx
    call UI_PrintTwoDigits

    pop edx
    pop ebx
    pop eax
    ret
Analyt_PrintDatePacked ENDP

; -----------------------------------------------------------------------------
; Analyt_PrintTimePacked (Console)
; Prints HH:MM:SS from EAX = HHMMSS.
; -----------------------------------------------------------------------------
Analyt_PrintTimePacked PROC
    push eax
    push ebx
    push edx

    mov ebx, 10000
    xor edx, edx
    div ebx                                     ; EAX=HH, EDX=MMSS
    call UI_PrintTwoDigits
    mov al, ':'
    call WriteChar
    mov eax, edx
    mov ebx, 100
    xor edx, edx
    div ebx                                     ; EAX=MM, EDX=SS
    call UI_PrintTwoDigits
    mov al, ':'
    call WriteChar
    mov eax, edx
    call UI_PrintTwoDigits

    pop edx
    pop ebx
    pop eax
    ret
Analyt_PrintTimePacked ENDP

; -----------------------------------------------------------------------------
; Analyt_ComputeStats (Pure Logic)
; Aggregates all 12+ system and daily statistics across accounts, transactions,
; cash inventory, and security events.
; -----------------------------------------------------------------------------
Analyt_ComputeStats PROC
    pushad

    mov eax, gAccountCount
    mov gStatTotalAccts, eax
    mov gStatActiveAccts, 0
    mov gStatFrozenAccts, 0
    mov gStatLockedAccts, 0
    mov gStatTotalDeposits, 0
    mov gStatTotalWithdrawals, 0
    mov gStatTotalTransfers, 0
    mov gStatTotalCharges, 0
    mov gStatDailyDeposits, 0
    mov gStatDailyWithdrawals, 0
    mov gStatDailyTransfers, 0
    mov gStatMostFreqType, 0
    mov gStatMostFreqCount, 0

    xor ecx, ecx
ClrTypeCnt:
    cmp ecx, 10
    jae DoneClrType
    mov gTypeCounts[ecx * 4], 0
    inc ecx
    jmp ClrTypeCnt
DoneClrType:

    ; 1. Scan accounts using bitwise TEST
    xor ecx, ecx
    mov esi, OFFSET gAccounts
AcctStatLoop:
    cmp ecx, gAccountCount
    jae DoneAcctStats

    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_FROZEN
    jz ChkLockStat
    inc gStatFrozenAccts
ChkLockStat:
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_LOCKED
    jnz IsLockStat
    cmp (ACCOUNT PTR [esi]).isLocked, 1
    jne ChkActStat
IsLockStat:
    inc gStatLockedAccts
ChkActStat:
    test (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
    jz NextAcctStat
    test (ACCOUNT PTR [esi]).statusFlags, (ACCT_FLAG_FROZEN OR ACCT_FLAG_LOCKED)
    jnz NextAcctStat
    inc gStatActiveAccts

NextAcctStat:
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp AcctStatLoop

DoneAcctStats:
    ; 2. Scan recorded transactions
    call Sys_GetPackedDateTime
    mov edi, eax                                ; EDI = today YYYYMMDD

    mov eax, gHistoryCount
    mov gStatTxCount, eax
    mov eax, gSecEventCount
    mov gStatSuspiciousCount, eax

    call Cash_GetTotalAvailableCash
    mov gStatTotalAtmCash, eax

    cmp gHistoryCount, 0
    je DoneTxStats

    xor ebx, ebx
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jb StartTxScan
    mov ebx, gHistoryWriteIdx
StartTxScan:
    mov ecx, gHistoryCount

TxStatLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    mov esi, OFFSET gHistoryBuffer
    add esi, eax

    cmp (TX_RECORD PTR [esi]).txStatus, TX_STAT_SUCCESS
    jne NextTxStat

    mov eax, (TX_RECORD PTR [esi]).fee
    add gStatTotalCharges, eax

    mov eax, (TX_RECORD PTR [esi]).txType
    cmp eax, 9
    ja SkipFreqInc
    inc gTypeCounts[eax * 4]
SkipFreqInc:
    mov edx, (TX_RECORD PTR [esi]).amount

    cmp eax, TX_TYPE_DEPOSIT
    je SumDep
    cmp eax, TX_TYPE_WITHDRAW
    je SumWd
    cmp eax, TX_TYPE_FASTCASH
    je SumWd
    cmp eax, TX_TYPE_CARDLESS_WD
    je SumWd
    cmp eax, TX_TYPE_TRANSFER_OUT
    je SumTf
    cmp eax, TX_TYPE_QR_PAY
    je SumTf
    jmp NextTxStat

SumDep:
    add gStatTotalDeposits, edx
    cmp (TX_RECORD PTR [esi]).datePacked, edi
    jne NextTxStat
    add gStatDailyDeposits, edx
    jmp NextTxStat

SumWd:
    add gStatTotalWithdrawals, edx
    cmp (TX_RECORD PTR [esi]).datePacked, edi
    jne NextTxStat
    add gStatDailyWithdrawals, edx
    jmp NextTxStat

SumTf:
    add gStatTotalTransfers, edx
    cmp (TX_RECORD PTR [esi]).datePacked, edi
    jne NextTxStat
    add gStatDailyTransfers, edx

NextTxStat:
    inc ebx
    cmp ebx, MAX_HISTORY_RECORDS
    jb TxStatNoWrap
    xor ebx, ebx
TxStatNoWrap:
    pop ecx
    dec ecx
    jnz TxStatLoop

    ; Determine most frequently used transaction type (1..8)
    mov ecx, 1
FindFreqLoop:
    cmp ecx, 9
    jae DoneTxStats
    mov eax, gTypeCounts[ecx * 4]
    cmp eax, gStatMostFreqCount
    jbe NextFreqChk
    mov gStatMostFreqCount, eax
    mov gStatMostFreqType, ecx
NextFreqChk:
    inc ecx
    jmp FindFreqLoop

DoneTxStats:
    popad
    ret
Analyt_ComputeStats ENDP

; -----------------------------------------------------------------------------
; Analyt_FindTxById
; Searches gHistoryBuffer for txId == EAX.
; Returns: CF = 0, ESI = ptr to TX_RECORD if found; CF = 1 otherwise
; -----------------------------------------------------------------------------
Analyt_FindTxById PROC
    push ebx
    push ecx
    push edx

    cmp gHistoryCount, 0
    je TxIdNotFnd

    mov edi, eax                                ; EDI = target txId
    xor ebx, ebx
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jb TxFindStart
    mov ebx, gHistoryWriteIdx
TxFindStart:
    mov ecx, gHistoryCount

TxFindLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    mov esi, OFFSET gHistoryBuffer
    add esi, eax
    cmp (TX_RECORD PTR [esi]).txId, edi
    je TxIdFound

    inc ebx
    cmp ebx, MAX_HISTORY_RECORDS
    jb TxFindNoWrap
    xor ebx, ebx
TxFindNoWrap:
    pop ecx
    dec ecx
    jnz TxFindLoop

TxIdNotFnd:
    stc
    pop edx
    pop ecx
    pop ebx
    ret

TxIdFound:
    pop ecx
    clc
    pop edx
    pop ecx
    pop ebx
    ret
Analyt_FindTxById ENDP

; -----------------------------------------------------------------------------
; Analyt_UI_SearchTxById
; Prompts for a TxID and displays full transaction details.
; -----------------------------------------------------------------------------
Analyt_UI_SearchTxById PROC
    pushad

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szTxDetHdr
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
    mov edx, OFFSET szPromptTxId
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc TxSrchNotFound

    call Analyt_FindTxById
    jc TxSrchNotFound

    call Crlf
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szTxDetId
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).txId
    call WriteDec
    call Crlf

    mov edx, OFFSET szTxDetDate
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).datePacked
    call Analyt_PrintDatePacked
    mov al, ' '
    call WriteChar
    mov eax, (TX_RECORD PTR [esi]).timePacked
    call Analyt_PrintTimePacked
    call Crlf

    mov edx, OFFSET szTxDetCard
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).cardNumber
    call WriteDec
    call Crlf

    cmp (TX_RECORD PTR [esi]).targetCard, 0
    je SkipDetTarget
    mov edx, OFFSET szTxDetTarget
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).targetCard
    call WriteDec
    call Crlf
SkipDetTarget:

    mov edx, OFFSET szTxDetType
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).txType
    call UI_GetTxTypeLabel
    call WriteString
    call Crlf

    mov edx, OFFSET szTxDetAmt
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).amount
    call WriteDec
    call Crlf

    mov edx, OFFSET szTxDetFee
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).fee
    call WriteDec
    call Crlf

    mov edx, OFFSET szTxDetBefore
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).balanceBefore
    call WriteDec
    call Crlf

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szTxDetAfter
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).balanceAfter
    call WriteDec
    call Crlf

    test (TX_RECORD PTR [esi]).txFlags, TX_FLAG_SUSPICIOUS
    jz TxSrchDone
    mov eax, THEME_WARNING
    call SetTextColor
    mov edx, OFFSET szTxDetSusp
    call WriteString
    call Crlf
    jmp TxSrchDone

TxSrchNotFound:
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szTxNotFound
    call WriteString
    call Crlf

TxSrchDone:
    call UI_Pause
    popad
    ret
Analyt_UI_SearchTxById ENDP

; -----------------------------------------------------------------------------
; Analyt_UI_ShowFullStatement
; Displays transactions filtered by card (EAX=0 for all) and date range.
; Receives: EAX = cardNumber (0 = all accounts), EBX = startDate (0 = all), ECX = endDate (0 = all)
; -----------------------------------------------------------------------------
.data
    gStmtFilterCard     DWORD 0
    gStmtStartDate      DWORD 0
    gStmtEndDate        DWORD 0
    gStmtMatchCount     DWORD 0
.code

Analyt_UI_ShowFullStatement PROC
    pushad

    mov gStmtFilterCard, eax
    mov gStmtStartDate, ebx
    mov gStmtEndDate, ecx
    mov gStmtMatchCount, 0

    call UI_ClearAndBanner
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szFullCols
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szFullRule
    call WriteString
    call Crlf

    cmp gHistoryCount, 0
    je FullNoMatch

    xor ebx, ebx
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jb FullStart
    mov ebx, gHistoryWriteIdx
FullStart:
    mov ecx, gHistoryCount

FullLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    mov esi, OFFSET gHistoryBuffer
    add esi, eax

    ; Filter by card if gStmtFilterCard != 0
    cmp gStmtFilterCard, 0
    je FullChkStart
    mov eax, (TX_RECORD PTR [esi]).cardNumber
    cmp eax, gStmtFilterCard
    jne FullNext

FullChkStart:
    cmp gStmtStartDate, 0
    je FullChkEnd
    mov eax, (TX_RECORD PTR [esi]).datePacked
    cmp eax, gStmtStartDate
    jb FullNext

FullChkEnd:
    cmp gStmtEndDate, 0
    je FullPrintRow
    mov eax, (TX_RECORD PTR [esi]).datePacked
    cmp eax, gStmtEndDate
    ja FullNext

FullPrintRow:
    inc gStmtMatchCount
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szHash
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).txId
    mov ecx, 5
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).datePacked
    call Analyt_PrintDatePacked

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).txType
    call UI_GetTxTypeLabel
    call WriteString

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, (TX_RECORD PTR [esi]).amount
    mov ecx, 10
    call UI_PrintPaddedUint

    mov edx, OFFSET szColSep
    call WriteString
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov eax, (TX_RECORD PTR [esi]).balanceAfter
    call WriteDec
    call Crlf

FullNext:
    inc ebx
    cmp ebx, MAX_HISTORY_RECORDS
    jb FullNoWrap
    xor ebx, ebx
FullNoWrap:
    pop ecx
    dec ecx
    jnz FullLoop

FullNoMatch:
    cmp gStmtMatchCount, 0
    jne FullDone
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szTxNotFound
    call WriteString
    call Crlf
FullDone:
    call UI_Pause
    popad
    ret
Analyt_UI_ShowFullStatement ENDP

; -----------------------------------------------------------------------------
; Analyt_ExportStatementFile
; Exports filtered statement to TXT (EDI=0) or CSV (EDI=1) without PINs/OTPs.
; Receives: EAX = cardNumber (0 = all), EBX = startDate, ECX = endDate, EDI = 0(TXT)/1(CSV)
; Returns:  CF = 0 on success, CF = 1 on error
; -----------------------------------------------------------------------------
Analyt_ExportStatementFile PROC
    pushad

    mov gStmtFilterCard, eax
    mov gStmtStartDate, ebx
    mov gStmtEndDate, ecx

    cmp edi, 1
    je OpenCsvExp
    mov edx, OFFSET szExpStmtTxt
    jmp DoOpenExp
OpenCsvExp:
    mov edx, OFFSET szExpStmtCsv
DoOpenExp:
    call CreateOutputFile
    cmp eax, -1
    je ExpFail
    mov gExpHandle, eax

    ; Write header
    cmp edi, 1
    je WriteCsvHdr
    mov edx, OFFSET szTxtStmtBanner
    call Exp_WriteZ
    cmp gStmtFilterCard, 0
    je SkipTxtAcctHdr
    mov edx, OFFSET szTxtAcctPrefix
    call Exp_WriteZ
    mov eax, gStmtFilterCard
    call Exp_WriteU32
    mov eax, gStmtFilterCard
    call Acct_FindByCardNumber
    jc SkipTxtBalHdr
    mov edx, OFFSET szTxtBalPrefix
    call Exp_WriteZ
    mov eax, (ACCOUNT PTR [esi]).balance
    call Exp_WriteU32
SkipTxtBalHdr:
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ
SkipTxtAcctHdr:
    mov edx, OFFSET szCsvStmtHeader
    call Exp_WriteZ
    jmp BeginExpScan

WriteCsvHdr:
    mov edx, OFFSET szCsvStmtHeader
    call Exp_WriteZ

BeginExpScan:
    cmp gHistoryCount, 0
    je FinishExpFile

    xor ebx, ebx
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jb ExpStart
    mov ebx, gHistoryWriteIdx
ExpStart:
    mov ecx, gHistoryCount

ExpRowLoop:
    push ecx
    mov eax, ebx
    mov edx, SIZEOF TX_RECORD
    mul edx
    mov esi, OFFSET gHistoryBuffer
    add esi, eax

    cmp gStmtFilterCard, 0
    je ExpChkStart
    mov eax, (TX_RECORD PTR [esi]).cardNumber
    cmp eax, gStmtFilterCard
    jne ExpRowNext
ExpChkStart:
    cmp gStmtStartDate, 0
    je ExpChkEnd
    mov eax, (TX_RECORD PTR [esi]).datePacked
    cmp eax, gStmtStartDate
    jb ExpRowNext
ExpChkEnd:
    cmp gStmtEndDate, 0
    je ExpWriteRow
    mov eax, (TX_RECORD PTR [esi]).datePacked
    cmp eax, gStmtEndDate
    ja ExpRowNext

ExpWriteRow:
    mov eax, (TX_RECORD PTR [esi]).txId
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).datePacked
    call Exp_WriteDate8
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).timePacked
    call Exp_WriteTime6
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).cardNumber
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).targetCard
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).txType
    call UI_GetTxTypeLabel
    call Exp_WriteZ
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).txStatus
    cmp eax, TX_STAT_SUCCESS
    je ExpStatOk
    cmp eax, TX_STAT_CANCELLED
    je ExpStatCan
    mov edx, OFFSET szStatFailStr
    jmp ExpStatOut
ExpStatOk:
    mov edx, OFFSET szStatSuccessStr
    jmp ExpStatOut
ExpStatCan:
    mov edx, OFFSET szStatCancelStr
ExpStatOut:
    call Exp_WriteZ
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).amount
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).fee
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).balanceBefore
    call Exp_WriteU32
    mov edx, OFFSET szComma
    call Exp_WriteZ

    mov eax, (TX_RECORD PTR [esi]).balanceAfter
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

ExpRowNext:
    inc ebx
    cmp ebx, MAX_HISTORY_RECORDS
    jb ExpNoWrap
    xor ebx, ebx
ExpNoWrap:
    pop ecx
    dec ecx
    jnz ExpRowLoop

FinishExpFile:
    mov eax, gExpHandle
    call CloseFile
    mov gExpHandle, -1
    popad
    clc
    ret

ExpFail:
    popad
    stc
    ret
Analyt_ExportStatementFile ENDP

; -----------------------------------------------------------------------------
; Analyt_ExportSystemReport
; Exports full system analytics + non-secret account summary to TXT & CSV.
; Returns: CF = 0 on success
; -----------------------------------------------------------------------------
Analyt_ExportSystemReport PROC
    pushad

    call Analyt_ComputeStats

    ; 1. Export TXT summary report
    mov edx, OFFSET szExpSysTxt
    call CreateOutputFile
    cmp eax, -1
    je SysExpFail
    mov gExpHandle, eax

    mov edx, OFFSET szTxtSysBanner
    call Exp_WriteZ
    mov edx, OFFSET szAnTotAccts
    call Exp_WriteZ
    mov eax, gStatTotalAccts
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnActAccts
    call Exp_WriteZ
    mov eax, gStatActiveAccts
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnFrzAccts
    call Exp_WriteZ
    mov eax, gStatFrozenAccts
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnLckAccts
    call Exp_WriteZ
    mov eax, gStatLockedAccts
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnTotDep
    call Exp_WriteZ
    mov eax, gStatTotalDeposits
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnTotWd
    call Exp_WriteZ
    mov eax, gStatTotalWithdrawals
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnTotTf
    call Exp_WriteZ
    mov eax, gStatTotalTransfers
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnTotFee
    call Exp_WriteZ
    mov eax, gStatTotalCharges
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnAtmCash
    call Exp_WriteZ
    mov eax, gStatTotalAtmCash
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    mov edx, OFFSET szAnSuspCount
    call Exp_WriteZ
    mov eax, gStatSuspiciousCount
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ

    ; List accounts (Card, Holder, Balance, Status - NEVER PIN!)
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ
    xor ecx, ecx
    mov esi, OFFSET gAccounts
SysTxtAcctLoop:
    cmp ecx, gAccountCount
    jae SysTxtClose
    mov edx, OFFSET szTxtAcctPrefix
    call Exp_WriteZ
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call Exp_WriteU32
    mov edx, OFFSET szPipe
    call Exp_WriteZ
    lea edx, (ACCOUNT PTR [esi]).holderName
    call Exp_WriteZ
    mov edx, OFFSET szTxtBalPrefix
    call Exp_WriteZ
    mov eax, (ACCOUNT PTR [esi]).balance
    call Exp_WriteU32
    mov edx, OFFSET szCrlfStr
    call Exp_WriteZ
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp SysTxtAcctLoop

SysTxtClose:
    mov eax, gExpHandle
    call CloseFile
    mov gExpHandle, -1

    ; 2. Export CSV transaction ledger (all accounts)
    mov edx, OFFSET szExpSysCsv
    call CreateOutputFile
    cmp eax, -1
    je SysExpFail
    mov gExpHandle, eax
    mov edx, OFFSET szCsvStmtHeader
    call Exp_WriteZ
    mov eax, gExpHandle
    call CloseFile
    mov gExpHandle, -1

    ; Reuse Analyt_ExportStatementFile? Let's keep szExpSysCsv cleanly populated via helper:
    ; Actually overwrite szExpSysCsv with all txns using Analyt_ExportStatementFile -> szExpStmtCsv and copy, or just copy!
    xor eax, eax
    xor ebx, ebx
    xor ecx, ecx
    mov edi, 1
    call Analyt_ExportStatementFile
    INVOKE CopyFileA, ADDR szExpStmtCsv, ADDR szExpSysCsv, 0

    popad
    clc
    ret

SysExpFail:
    popad
    stc
    ret
Analyt_ExportSystemReport ENDP

; -----------------------------------------------------------------------------
; Analyt_UI_ShowSystemDashboard
; Renders all 12+ system & daily analytics metrics in the console.
; -----------------------------------------------------------------------------
Analyt_UI_ShowSystemDashboard PROC
    pushad

    call Analyt_ComputeStats
    call UI_ClearAndBanner

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szAnalytHdr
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

    mov edx, OFFSET szAnTotAccts
    call WriteString
    mov eax, gStatTotalAccts
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnActAccts
    call WriteString
    mov eax, gStatActiveAccts
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnFrzAccts
    call WriteString
    mov eax, gStatFrozenAccts
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnLckAccts
    call WriteString
    mov eax, gStatLockedAccts
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szAnTotDep
    call WriteString
    mov eax, gStatTotalDeposits
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnTotWd
    call WriteString
    mov eax, gStatTotalWithdrawals
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnTotTf
    call WriteString
    mov eax, gStatTotalTransfers
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnTotFee
    call WriteString
    mov eax, gStatTotalCharges
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szAnDayDep
    call WriteString
    mov eax, gStatDailyDeposits
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnDayWd
    call WriteString
    mov eax, gStatDailyWithdrawals
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnDayTf
    call WriteString
    mov eax, gStatDailyTransfers
    call WriteDec
    call Crlf
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szAnAtmCash
    call WriteString
    mov eax, gStatTotalAtmCash
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnTxCount
    call WriteString
    mov eax, gStatTxCount
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnSuspCount
    call WriteString
    mov eax, gStatSuspiciousCount
    call WriteDec
    call Crlf

    mov edx, OFFSET szAnTopType
    call WriteString
    cmp gStatMostFreqType, 0
    je NoTopTx
    mov eax, gStatMostFreqType
    call UI_GetTxTypeLabel
    call WriteString
    jmp DoneAnView
NoTopTx:
    mov edx, OFFSET szTxNotFound
    call WriteString
DoneAnView:
    call Crlf
    call UI_Pause
    popad
    ret
Analyt_UI_ShowSystemDashboard ENDP

; -----------------------------------------------------------------------------
; Analyt_UI_CustomerStatementMenu
; Interactive menu for Full Statement, Tx ID Search, and TXT/CSV Export.
; -----------------------------------------------------------------------------
Analyt_UI_CustomerStatementMenu PROC
    pushad

StmtMenuLoop:
    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szStmtMenuHdr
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
    mov edx, OFFSET szStmtOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szStmtOpt2
    call WriteString
    call Crlf
    mov edx, OFFSET szStmtOpt3
    call WriteString
    call Crlf
    mov edx, OFFSET szStmtOpt4
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szStmtOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptStmtOpt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    call Val_ReadSafeUint
    jc StmtMenuInv
    cmp eax, 0
    je StmtMenuDone
    cmp eax, 1
    je DoFullStmt
    cmp eax, 2
    je DoTxIdSrch
    cmp eax, 3
    je DoExpTxt
    cmp eax, 4
    je DoExpCsv

StmtMenuInv:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp StmtMenuLoop

DoTxIdSrch:
    call Analyt_UI_SearchTxById
    jmp StmtMenuLoop

DoFullStmt:
    call Analyt_PromptDateRangeHelper
    jc StmtMenuLoop
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call Analyt_UI_ShowFullStatement
    jmp StmtMenuLoop

DoExpTxt:
    call Analyt_PromptDateRangeHelper
    jc StmtMenuLoop
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    xor edi, edi
    call Analyt_ExportStatementFile
    jc ExpUiFail
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szExpOkMsg
    call WriteString
    mov edx, OFFSET szExpStmtTxt
    call WriteString
    call Crlf
    call UI_Pause
    jmp StmtMenuLoop

DoExpCsv:
    call Analyt_PromptDateRangeHelper
    jc StmtMenuLoop
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov edi, 1
    call Analyt_ExportStatementFile
    jc ExpUiFail
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szExpOkMsg
    call WriteString
    mov edx, OFFSET szExpStmtCsv
    call WriteString
    call Crlf
    call UI_Pause
    jmp StmtMenuLoop

ExpUiFail:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szExpErrMsg
    call WriteString
    call Crlf
    call UI_Pause
    jmp StmtMenuLoop

StmtMenuDone:
    popad
    ret
Analyt_UI_CustomerStatementMenu ENDP

; -----------------------------------------------------------------------------
; Analyt_PromptDateRangeHelper (Internal)
; Prompts for startDate and endDate (0 = all).
; Returns: CF = 0, EBX = startDate, ECX = endDate; CF = 1 on invalid input
; -----------------------------------------------------------------------------
Analyt_PromptDateRangeHelper PROC
    push eax
    push edx

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptStartDate
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc RangeBad
    mov ebx, eax

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptEndDate
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc RangeBad
    mov ecx, eax

    pop edx
    pop eax
    clc
    ret
RangeBad:
    mov eax, 99
    call UI_ShowEngineError
    call UI_Pause
    pop edx
    pop eax
    stc
    ret
Analyt_PromptDateRangeHelper ENDP
