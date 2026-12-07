; =============================================================================
; File:        src/history_store.asm
; Module:      M7 - Versioned Persistence, Backup Recovery, Migration & Stores
; Description: Manages dynamic ACCOUNT table (up to MAX_ACCOUNTS), persistent
;              TX_RECORD ledger, ATM_INVENTORY, SECURITY_EVENT, AUDIT_RECORD,
;              OTP_RECORD, and SYS_CONFIG stores with 16-byte FILE_HEADER,
;              XOR/ROL checksum validation, .tmp atomic replacement, .bak
;              backup/recovery, and safe v1 (240-byte) -> v2 migration.
; =============================================================================

.data
    ; Active in-memory tables
    gAccounts           ACCOUNT MAX_ACCOUNTS DUP(<>)
    gAccountCount       DWORD   DEFAULT_ACCOUNT_COUNT
    gActiveAccountIdx   DWORD   0
    gPersistenceLoaded  DWORD   0
    gAutoSaveEnabled    DWORD   0
    gStorageFlags       DWORD   0               ; Bit 0=RecoveredBak, Bit 1=MigratedV1, Bit 2=CorruptErr

    ; Transaction ledger (persistent, up to MAX_HISTORY_RECORDS=200)
    gHistoryBuffer      TX_RECORD MAX_HISTORY_RECORDS DUP(<>)
    gHistoryWriteIdx    DWORD   0
    gHistoryCount       DWORD   0
    gNextTxId           DWORD   1000
    gLastTxId           DWORD   0
    gLastTxCardNumber   DWORD   0               ; Binds last receipt to specific card!

    ; ATM Cash Cassette Inventory
    gCashInventory      ATM_INVENTORY <>

    ; Security & Audit Stores
    gSecurityEvents     SECURITY_EVENT MAX_SEC_EVENTS DUP(<>)
    gSecEventWriteIdx   DWORD   0
    gSecEventCount      DWORD   0

    gAuditLogs          AUDIT_RECORD MAX_AUDIT_RECORDS DUP(<>)
    gAuditWriteIdx      DWORD   0
    gAuditCount         DWORD   0

    ; Cardless OTP Pool
    gOtpTable           OTP_RECORD MAX_ACTIVE_OTPS DUP(<>)

    ; Configurable System Settings
    gSysConfig          SYS_CONFIG <>

    ; Pre-configured DUET CS-3110 Group Member Names & Types
    szHolder0           BYTE    "Muhammad Arham", 0
    szHolder1           BYTE    "Saad Shamsi", 0
    szHolder2           BYTE    "Zaryab Naveed", 0
    szHolder3           BYTE    "Laiba Ayaz", 0
    szHolder4           BYTE    "Filza Talat", 0
    szTypeSavings       BYTE    "Savings", 0
    szTypeCurrent       BYTE    "Current", 0

    ; Persistent storage paths (.dat, .bak, .tmp)
    szAccountsFile      BYTE    "data\accounts.dat", 0
    szAccountsBak       BYTE    "data\accounts.bak", 0
    szAccountsV1Bak     BYTE    "data\accounts.v1.bak", 0
    szTxFile            BYTE    "data\transactions.dat", 0
    szTxBak             BYTE    "data\transactions.bak", 0
    szCashFile          BYTE    "data\cash_inventory.dat", 0
    szCashBak           BYTE    "data\cash_inventory.bak", 0
    szSecFile           BYTE    "data\security.dat", 0
    szSecBak            BYTE    "data\security.bak", 0
    szAuditFile         BYTE    "data\audit_logs.dat", 0
    szAuditBak          BYTE    "data\audit_logs.bak", 0
    szConfigFile        BYTE    "data\sys_config.dat", 0
    szConfigBak         BYTE    "data\sys_config.bak", 0
    szTempWriteFile     BYTE    "data\_atm_write.tmp", 0
    szDataDir           BYTE    "data", 0

    ; Staging buffer for atomic/verified I/O (16B header + max 9600B payload)
    gFileStageBuf       BYTE    10240 DUP(0)
    gStageSysTime       SYSTEMTIME <>
    gMonthCumDays       DWORD   0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334
    gSavedBytesTmp      DWORD   0
    gStageRecCount      DWORD   0
    gSkipBackupCopy     DWORD   0
    gWrMagic            DWORD   0
    gWrRecCount         DWORD   0
    gWrBytes            DWORD   0
    gWrPayloadPtr       DWORD   0
    gWrTargetPath       DWORD   0
    gWrBakPath          DWORD   0
    gRdMagic            DWORD   0
    gRdRecSize          DWORD   0
    gRdMaxBytes         DWORD   0
    gRdFilePath         DWORD   0
    gRdDestPtr          DWORD   0
    gRdBytesRead        DWORD   0
    gRdHandle           DWORD   0
    gAdminDefaultPass   BYTE    "24680", 0      ; Educational default admin passcode

.code

; -----------------------------------------------------------------------------
; Sys_GetPackedDateTime
; Queries Win32 GetLocalTime and returns packed YYYYMMDD and HHMMSS.
; Returns: EAX = YYYYMMDD, EDX = HHMMSS
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Sys_GetPackedDateTime PROC
    push ebx
    push ecx

    INVOKE GetLocalTime, ADDR gStageSysTime

    ; EAX = (wYear * 10000) + (wMonth * 100) + wDay
    movzx eax, gStageSysTime.wYear
    mov ebx, 10000
    mul ebx
    mov ecx, eax
    movzx eax, gStageSysTime.wMonth
    mov ebx, 100
    mul ebx
    add ecx, eax
    movzx eax, gStageSysTime.wDay
    add ecx, eax                                ; ECX = YYYYMMDD

    ; EDX = (wHour * 10000) + (wMinute * 100) + wSecond
    movzx eax, gStageSysTime.wHour
    mov ebx, 10000
    mul ebx
    mov edx, eax
    movzx eax, gStageSysTime.wMinute
    mov ebx, 100
    mul ebx
    add edx, eax
    movzx eax, gStageSysTime.wSecond
    add edx, eax                                ; EDX = HHMMSS

    mov eax, ecx
    pop ecx
    pop ebx
    ret
Sys_GetPackedDateTime ENDP

; -----------------------------------------------------------------------------
; Sys_IsLeapYearHelper (Internal)
; Receives: EAX = Year (>= 2020)
; Returns:  EBX = 1 if leap year, 0 otherwise
; -----------------------------------------------------------------------------
Sys_IsLeapYearHelper PROC
    push eax
    push ecx
    push edx

    mov ecx, eax
    xor edx, edx
    mov ebx, 400
    div ebx
    cmp edx, 0
    je IsLeapYes

    mov eax, ecx
    xor edx, edx
    mov ebx, 100
    div ebx
    cmp edx, 0
    je IsLeapNo

    mov eax, ecx
    and eax, 3                                  ; Bitwise fast modulo 4 check!
    cmp eax, 0
    je IsLeapYes

IsLeapNo:
    xor ebx, ebx
    jmp LeapDone
IsLeapYes:
    mov ebx, 1
LeapDone:
    pop edx
    pop ecx
    pop eax
    ret
Sys_IsLeapYearHelper ENDP

; -----------------------------------------------------------------------------
; Sys_GetEpochSeconds
; Computes approximate monotonic seconds since 2020-01-01 00:00:00 (DWORD).
; Returns: EAX = Epoch seconds (valid until year 2156 without 32-bit overflow)
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Sys_GetEpochSeconds PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    INVOKE GetLocalTime, ADDR gStageSysTime

    xor edi, edi                                ; EDI = total days since 2020-01-01
    movzx esi, gStageSysTime.wYear
    cmp esi, 2020
    jb EpochComputeTime

    mov ecx, 2020
YearLoop:
    cmp ecx, esi
    jae MonthsAdd
    mov eax, ecx
    call Sys_IsLeapYearHelper
    add edi, 365
    add edi, ebx
    inc ecx
    jmp YearLoop

MonthsAdd:
    movzx ecx, gStageSysTime.wMonth
    cmp ecx, 1
    jb DaysAdd
    cmp ecx, 12
    ja DaysAdd
    dec ecx                                     ; 0-based month index
    mov eax, gMonthCumDays[ecx * 4]
    add edi, eax

    ; Add leap day if month > 2 and current year is leap
    cmp ecx, 2
    jb DaysAdd
    mov eax, esi
    call Sys_IsLeapYearHelper
    add edi, ebx

DaysAdd:
    movzx eax, gStageSysTime.wDay
    cmp eax, 1
    jb EpochComputeTime
    dec eax
    add edi, eax

EpochComputeTime:
    mov eax, edi
    mov ebx, 86400
    mul ebx                                     ; EAX = days * 86400
    mov edi, eax

    movzx eax, gStageSysTime.wHour
    mov ebx, 3600
    mul ebx
    add edi, eax

    movzx eax, gStageSysTime.wMinute
    mov ebx, 60
    mul ebx
    add edi, eax

    movzx eax, gStageSysTime.wSecond
    add eax, edi

    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Sys_GetEpochSeconds ENDP

; -----------------------------------------------------------------------------
; Hist_ComputeChecksum
; Computes rolling 32-bit integrity checksum using XOR, ROL, and ADD.
; Receives: ESI = Data buffer ptr, ECX = Byte count
; Returns:  EAX = 32-bit checksum
; Preserves: EBX, ECX, EDX, ESI
; -----------------------------------------------------------------------------
Hist_ComputeChecksum PROC
    push ebx
    push ecx
    push edx
    push esi

    mov eax, 5A3C9E17h                          ; Seed constant
    xor ebx, ebx
ChkLoop:
    cmp ecx, 0
    je ChkDone
    movzx edx, BYTE PTR [esi]
    xor eax, edx
    rol eax, 5
    add eax, 9E3779B9h
    inc esi
    dec ecx
    jmp ChkLoop
ChkDone:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Hist_ComputeChecksum ENDP

; -----------------------------------------------------------------------------
; Hist_ComputeStringHash
; Computes deterministic 32-bit hash of a null-terminated ASCII string.
; Receives: ESI = String pointer
; Returns:  EAX = 32-bit hash
; Preserves: ECX, EDX, ESI
; -----------------------------------------------------------------------------
Hist_ComputeStringHash PROC
    push ecx
    push edx
    push esi

    mov eax, 811C9DC5h
HashStrLoop:
    movzx ecx, BYTE PTR [esi]
    cmp cl, 0
    je HashStrDone
    xor eax, ecx
    mov edx, 01000193h
    mul edx
    inc esi
    jmp HashStrLoop
HashStrDone:
    pop esi
    pop edx
    pop ecx
    ret
Hist_ComputeStringHash ENDP

; -----------------------------------------------------------------------------
; Acct_GetPtrByIndex
; Calculates memory address of gAccounts[EAX] using scaled struct size.
; Receives: EAX = Account index (0 .. MAX_ACCOUNTS - 1)
; Returns:  ESI = Pointer (OFFSET) to ACCOUNT struct
; Preserves: EAX, EBX, EDX
; -----------------------------------------------------------------------------
Acct_GetPtrByIndex PROC
    push eax
    push edx

    mov edx, SIZEOF ACCOUNT
    mul edx
    mov esi, OFFSET gAccounts
    add esi, eax

    pop edx
    pop eax
    ret
Acct_GetPtrByIndex ENDP

; -----------------------------------------------------------------------------
; Acct_GetActivePtr
; Returns pointer to the currently active account structure in ESI.
; Preserves: EAX
; -----------------------------------------------------------------------------
Acct_GetActivePtr PROC
    push eax
    mov eax, gActiveAccountIdx
    cmp eax, gAccountCount
    jb IdxOk
    xor eax, eax
    mov gActiveAccountIdx, 0
IdxOk:
    call Acct_GetPtrByIndex
    pop eax
    ret
Acct_GetActivePtr ENDP

; -----------------------------------------------------------------------------
; Acct_FindByCardNumber
; Searches active slots (0 .. gAccountCount - 1) for matching cardNumber.
; Receives: EAX = Card number to search
; Returns:  CF = 0, EAX = Account index, ESI = Struct ptr if found; CF = 1 else
; Preserves: EBX, ECX
; -----------------------------------------------------------------------------
Acct_FindByCardNumber PROC
    push ebx
    push ecx

    mov ebx, eax
    xor ecx, ecx
    mov esi, OFFSET gAccounts

FindLoop:
    cmp ecx, gAccountCount
    jae NotFound

    cmp (ACCOUNT PTR [esi]).cardNumber, ebx
    je FoundMatch

    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp FindLoop

FoundMatch:
    mov eax, ecx
    clc
    jmp FindDone

NotFound:
    stc

FindDone:
    pop ecx
    pop ebx
    ret
Acct_FindByCardNumber ENDP

; -----------------------------------------------------------------------------
; Hist_RefreshAccountDailyLimits
; Automatically resets daily transaction counters if real calendar date changed.
; Receives: ESI = Pointer to ACCOUNT struct
; Preserves: All registers
; -----------------------------------------------------------------------------
Hist_RefreshAccountDailyLimits PROC
    push eax
    push edx

    call Sys_GetPackedDateTime                  ; EAX = YYYYMMDD
    cmp (ACCOUNT PTR [esi]).lastTxDate, eax
    je SameCalendarDay

    mov (ACCOUNT PTR [esi]).dailyWithdrawn, 0
    mov (ACCOUNT PTR [esi]).dailyDeposited, 0
    mov (ACCOUNT PTR [esi]).dailyTransferred, 0
    mov (ACCOUNT PTR [esi]).repeatWithdrawCount, 0
    mov (ACCOUNT PTR [esi]).repeatTransferCount, 0
    mov (ACCOUNT PTR [esi]).lastTxDate, eax

SameCalendarDay:
    pop edx
    pop eax
    ret
Hist_RefreshAccountDailyLimits ENDP

; -----------------------------------------------------------------------------
; Cash_InitDefaultInventory
; Stocks ATM cassettes with default banknote quantities (PKR 416,500 total).
; -----------------------------------------------------------------------------
Cash_InitDefaultInventory PROC
    push eax
    push edx

    mov gCashInventory.notes5000, 50            ; 250,000
    mov gCashInventory.notes1000, 100           ; 100,000
    mov gCashInventory.notes500, 80             ;  40,000
    mov gCashInventory.notes100, 150            ;  15,000
    mov gCashInventory.notes50, 150             ;   7,500
    mov gCashInventory.notes10, 350             ;   3,500
    mov gCashInventory.coins1, 500              ;     500
    mov eax, gSysConfig.lowCashThreshold
    mov gCashInventory.lowCashThreshold, eax
    mov gCashInventory.totalDispensed, 0
    mov gCashInventory.totalReplenished, 416500
    call Sys_GetPackedDateTime
    mov gCashInventory.lastReplenishDate, eax
    mov gCashInventory.lastReplenishTime, edx

    pop edx
    pop eax
    ret
Cash_InitDefaultInventory ENDP

; -----------------------------------------------------------------------------
; Sys_InitDefaultConfig
; Initializes configurable banking & security thresholds.
; -----------------------------------------------------------------------------
Sys_InitDefaultConfig PROC
    push eax
    push esi

    mov gSysConfig.nextTxId, 1000
    mov gSysConfig.nextCardNo, 1006
    mov gSysConfig.nextAuditId, 100
    mov gSysConfig.nextSecEventId, 100
    mov gSysConfig.dailyWithdrawLimit, DEFAULT_DAILY_WD_LIMIT
    mov gSysConfig.dailyDepositLimit, DEFAULT_DAILY_DEP_LIMIT
    mov gSysConfig.dailyTransferLimit, DEFAULT_DAILY_TF_LIMIT
    mov gSysConfig.maxSingleTxAmount, DEFAULT_MAX_TX_AMOUNT
    mov gSysConfig.minAccountBalance, DEFAULT_MIN_BALANCE
    mov gSysConfig.transferFeeFlat, DEFAULT_TRANSFER_FEE
    mov gSysConfig.lockDurationSec, DEFAULT_LOCK_DURATION_SEC
    mov gSysConfig.sessionTimeoutSec, DEFAULT_SESSION_TIMEOUT_SEC
    mov gSysConfig.otpExpirySec, DEFAULT_OTP_EXPIRY_SEC
    mov gSysConfig.lowCashThreshold, LOW_CASH_THRESHOLD_DEFAULT
    mov gSysConfig.suspLargeTxAmt, SUSP_LARGE_TX_DEFAULT
    mov gSysConfig.suspRapidWindowSec, SUSP_RAPID_WINDOW_DEFAULT
    mov gSysConfig.suspRepeatLimit, SUSP_REPEAT_LIMIT_DEFAULT
    mov gSysConfig.languageMode, LANG_ENGLISH
    mov gSysConfig.adminId, 9999
    mov esi, OFFSET gAdminDefaultPass
    call Hist_ComputeStringHash
    mov gSysConfig.adminPasscodeHash, eax
    mov gSysConfig.autoSaveEnabled, 1

    pop esi
    pop eax
    ret
Sys_InitDefaultConfig ENDP

; -----------------------------------------------------------------------------
; Acct_InitSingleHelper (Internal)
; Receives: EAX = Index, EBX = CardNo, ECX = PIN, EDX = Balance, EDI = Name ptr
; -----------------------------------------------------------------------------
Acct_InitSingleHelper PROC
    push eax
    push edx
    push esi

    call Acct_GetPtrByIndex                     ; ESI = &gAccounts[EAX]

    mov (ACCOUNT PTR [esi]).cardNumber, ebx
    mov (ACCOUNT PTR [esi]).pin, ecx
    mov (ACCOUNT PTR [esi]).pinHistory[0], ecx
    mov (ACCOUNT PTR [esi]).pinHistory[4], 0
    mov (ACCOUNT PTR [esi]).pinHistory[8], 0
    mov (ACCOUNT PTR [esi]).balance, edx
    mov (ACCOUNT PTR [esi]).dailyWithdrawn, 0
    mov (ACCOUNT PTR [esi]).dailyDeposited, 0
    mov (ACCOUNT PTR [esi]).dailyTransferred, 0
    call Sys_GetPackedDateTime
    mov (ACCOUNT PTR [esi]).lastTxDate, eax
    mov (ACCOUNT PTR [esi]).failedAttempts, 0
    mov (ACCOUNT PTR [esi]).isLocked, 0
    mov (ACCOUNT PTR [esi]).lockUntilEpoch, 0
    mov (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_ACTIVE
    mov (ACCOUNT PTR [esi]).lastTxEpoch, 0
    mov (ACCOUNT PTR [esi]).lastTransferTarget, 0
    mov (ACCOUNT PTR [esi]).repeatTransferCount, 0
    mov (ACCOUNT PTR [esi]).repeatWithdrawCount, 0

    INVOKE Str_copy, edi, ADDR (ACCOUNT PTR [esi]).holderName
    INVOKE Str_copy, ADDR szTypeSavings, ADDR (ACCOUNT PTR [esi]).accountType

    pop esi
    pop edx
    pop eax
    ret
Acct_InitSingleHelper ENDP

; -----------------------------------------------------------------------------
; Acct_ResetDefaults
; Initializes all 5 group member accounts, inventory, and logs to factory state.
; -----------------------------------------------------------------------------
Acct_ResetDefaults PROC
    pushad

    call Sys_InitDefaultConfig
    call Cash_InitDefaultInventory

    ; Zero full account table first
    mov edi, OFFSET gAccounts
    mov ecx, (MAX_ACCOUNTS * SIZEOF ACCOUNT)
    xor al, al
    cld
    rep stosb

    mov gAccountCount, DEFAULT_ACCOUNT_COUNT

    ; Slot 0: Primary Default Card (Proposal Test Account)
    mov eax, 0
    mov ebx, 1001
    mov ecx, 1234
    mov edx, DEFAULT_START_BALANCE
    mov edi, OFFSET szHolder0
    call Acct_InitSingleHelper

    ; Slot 1: Group Member 2
    mov eax, 1
    mov ebx, 1002
    mov ecx, 4321
    mov edx, 12000
    mov edi, OFFSET szHolder1
    call Acct_InitSingleHelper

    ; Slot 2: Group Member 3
    mov eax, 2
    mov ebx, 1003
    mov ecx, 5678
    mov edx, 8500
    mov edi, OFFSET szHolder2
    call Acct_InitSingleHelper

    ; Slot 3: Group Member 4
    mov eax, 3
    mov ebx, 1004
    mov ecx, 2468
    mov edx, 15000
    mov edi, OFFSET szHolder3
    call Acct_InitSingleHelper

    ; Slot 4: Group Member 5
    mov eax, 4
    mov ebx, 1005
    mov ecx, 1357
    mov edx, 9500
    mov edi, OFFSET szHolder4
    call Acct_InitSingleHelper

    ; Clear transaction, security, audit, and OTP buffers
    mov gHistoryWriteIdx, 0
    mov gHistoryCount, 0
    mov gNextTxId, 1000
    mov gLastTxId, 0
    mov gLastTxCardNumber, 0
    mov gSecEventWriteIdx, 0
    mov gSecEventCount, 0
    mov gAuditWriteIdx, 0
    mov gAuditCount, 0

    mov edi, OFFSET gOtpTable
    mov ecx, (MAX_ACTIVE_OTPS * SIZEOF OTP_RECORD)
    xor al, al
    rep stosb

    mov gActiveAccountIdx, 0
    mov gPersistenceLoaded, 0
    mov gAutoSaveEnabled, 1
    mov gStorageFlags, 0

    popad
    ret
Acct_ResetDefaults ENDP

; -----------------------------------------------------------------------------
; Hist_WriteVersionedFile (Internal)
; Writes 16B FILE_HEADER + payload atomically via .tmp -> MoveFileExA, backing
; up any existing valid primary file to .bak first.
;
; Receives: EAX = magic, EBX = recordCount, ECX = payloadBytes,
;           ESI = payloadPtr, EDX = primaryPath, EDI = bakPath
; Returns:  CF = 0 on success, CF = 1 on error
; -----------------------------------------------------------------------------
Hist_WriteVersionedFile PROC
    pushad

    mov gWrMagic, eax
    mov gWrRecCount, ebx
    mov gWrBytes, ecx
    mov gWrPayloadPtr, esi
    mov gWrTargetPath, edx
    mov gWrBakPath, edi

    ; Ensure data\ directory exists
    INVOKE CreateDirectoryA, ADDR szDataDir, 0

    ; 1. Backup existing primary file if it exists (unless recovering from .bak)
    cmp gSkipBackupCopy, 1
    je SkipBackupCopy
    INVOKE GetFileAttributesA, gWrTargetPath
    cmp eax, -1
    je SkipBackupCopy
    INVOKE CopyFileA, gWrTargetPath, gWrBakPath, 0
SkipBackupCopy:

    ; 2. Assemble header + payload in gFileStageBuf
    mov edi, OFFSET gFileStageBuf
    mov eax, gWrMagic
    mov (FILE_HEADER PTR [edi]).magic, eax
    mov (FILE_HEADER PTR [edi]).version, FILE_FORMAT_VERSION
    mov eax, gWrRecCount
    mov (FILE_HEADER PTR [edi]).recordCount, eax

    ; Compute payload checksum
    mov esi, gWrPayloadPtr
    mov ecx, gWrBytes
    call Hist_ComputeChecksum                   ; EAX = checksum
    mov (FILE_HEADER PTR [edi]).checksum, eax

    ; Copy payload after 16-byte header
    add edi, SIZEOF FILE_HEADER
    mov esi, gWrPayloadPtr
    mov ecx, gWrBytes
    cld
    rep movsb

    ; 3. Write to temporary file data\_atm_write.tmp
    mov edx, OFFSET szTempWriteFile
    call CreateOutputFile
    cmp eax, -1
    je WriteVerErr

    mov ebx, eax                                ; EBX = temp file handle
    mov ecx, gWrBytes
    add ecx, SIZEOF FILE_HEADER                 ; ECX = total bytes
    mov edx, OFFSET gFileStageBuf
    call WriteToFile                            ; EAX = bytes written
    mov gSavedBytesTmp, eax
    mov eax, ebx
    call CloseFile

    mov ecx, gWrBytes
    add ecx, SIZEOF FILE_HEADER
    cmp gSavedBytesTmp, ecx
    jne WriteVerErrDeleteTmp

    ; 4. Atomically replace primary file
    INVOKE MoveFileExA, ADDR szTempWriteFile, gWrTargetPath, 1
    cmp eax, 0
    je WriteVerErr

    popad
    clc
    ret

WriteVerErrDeleteTmp:
    INVOKE DeleteFileA, ADDR szTempWriteFile
WriteVerErr:
    popad
    stc
    ret
Hist_WriteVersionedFile ENDP

; -----------------------------------------------------------------------------
; Hist_ReadVersionedFile (Internal)
; Reads & verifies magic, version=2, exact size, and rolling checksum.
;
; Receives: EAX = expectedMagic, EBX = recordSize, ECX = maxPayloadBytes,
;           EDX = filePath, EDI = destPayloadPtr
; Returns:  CF = 0, EAX = recordCount on valid file; CF = 1 otherwise
; -----------------------------------------------------------------------------
Hist_ReadVersionedFile PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov gRdMagic, eax
    mov gRdRecSize, ebx
    mov gRdMaxBytes, ecx
    mov gRdFilePath, edx
    mov gRdDestPtr, edi
    mov gStageRecCount, 0

    mov edx, gRdFilePath
    call OpenInputFile
    cmp eax, -1
    je ReadVerFail
    mov gRdHandle, eax

    mov ecx, gRdMaxBytes
    add ecx, SIZEOF FILE_HEADER
    mov edx, OFFSET gFileStageBuf
    mov eax, gRdHandle
    call ReadFromFile
    mov gRdBytesRead, eax

    mov eax, gRdHandle
    call CloseFile

    mov edx, gRdBytesRead
    cmp edx, SIZEOF FILE_HEADER
    jb ReadVerFail

    mov esi, OFFSET gFileStageBuf
    mov eax, gRdMagic
    cmp (FILE_HEADER PTR [esi]).magic, eax
    jne ReadVerFail
    cmp (FILE_HEADER PTR [esi]).version, FILE_FORMAT_VERSION
    jne ReadVerFail

    ; Verify recordCount * recordSize == bytesRead - 16
    mov eax, (FILE_HEADER PTR [esi]).recordCount
    mov gStageRecCount, eax
    mov ebx, gRdRecSize
    mul ebx                                     ; EDX:EAX = recordCount * recordSize
    cmp edx, 0
    jne ReadVerFail
    cmp eax, gRdMaxBytes
    ja ReadVerFail                              ; Exceeds max capacity

    mov ebx, gRdBytesRead
    sub ebx, SIZEOF FILE_HEADER                 ; EBX = actual payload bytes
    cmp eax, ebx
    jne ReadVerFail

    ; Verify rolling checksum over payload
    push esi
    add esi, SIZEOF FILE_HEADER
    mov ecx, ebx
    call Hist_ComputeChecksum                   ; EAX = computed checksum
    pop esi
    cmp eax, (FILE_HEADER PTR [esi]).checksum
    jne ReadVerFail

    ; Validated! Copy payload to destination
    add esi, SIZEOF FILE_HEADER
    mov edi, gRdDestPtr
    mov ecx, ebx
    cld
    rep movsb

    mov eax, gStageRecCount
    clc
    jmp ReadVerDone

ReadVerFail:
    xor eax, eax
    stc

ReadVerDone:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Hist_ReadVersionedFile ENDP

; -----------------------------------------------------------------------------
; Hist_MigrateV1Accounts (Internal)
; Safely migrates legacy 240-byte (5 x 48B) v1 accounts.dat into v2 format.
; Receives: Bytes already read into gFileStageBuf (240 bytes)
; Returns:  CF = 0 if migrated, CF = 1 if invalid v1 structure
; -----------------------------------------------------------------------------
Hist_MigrateV1Accounts PROC
    pushad

    ; Validate all 5 legacy records before touching gAccounts
    xor ecx, ecx
    mov esi, OFFSET gFileStageBuf
MigValidateLoop:
    cmp ecx, DEFAULT_ACCOUNT_COUNT
    jae MigValidated
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).cardNumber
    cmp eax, 1001
    jb MigInvalid
    cmp eax, 9999
    ja MigInvalid
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).pin
    cmp eax, MIN_PIN_VALUE
    jb MigInvalid
    cmp eax, MAX_PIN_VALUE
    ja MigInvalid
    cmp (LEGACY_ACCOUNT_V1 PTR [esi]).balance, MAX_ACCOUNT_BALANCE
    ja MigInvalid
    add esi, LEGACY_V1_ACCT_SIZE
    inc ecx
    jmp MigValidateLoop

MigValidated:
    ; Backup original v1 snapshot first
    INVOKE CopyFileA, ADDR szAccountsFile, ADDR szAccountsV1Bak, 0

    call Acct_ResetDefaults
    mov gAccountCount, DEFAULT_ACCOUNT_COUNT

    xor ecx, ecx
    mov esi, OFFSET gFileStageBuf
    mov edi, OFFSET gAccounts
MigCopyLoop:
    cmp ecx, DEFAULT_ACCOUNT_COUNT
    jae MigDoneCopy

    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).cardNumber
    mov (ACCOUNT PTR [edi]).cardNumber, eax
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).pin
    mov (ACCOUNT PTR [edi]).pin, eax
    mov (ACCOUNT PTR [edi]).pinHistory[0], eax
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).balance
    mov (ACCOUNT PTR [edi]).balance, eax
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).dailyWithdrawn
    mov (ACCOUNT PTR [edi]).dailyWithdrawn, eax
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).failedAttempts
    mov (ACCOUNT PTR [edi]).failedAttempts, eax
    mov eax, (LEGACY_ACCOUNT_V1 PTR [esi]).isLocked
    mov (ACCOUNT PTR [edi]).isLocked, eax

    mov eax, ACCT_FLAG_ACTIVE
    cmp (ACCOUNT PTR [edi]).isLocked, 1
    jne MigNotLocked
    or eax, ACCT_FLAG_LOCKED
MigNotLocked:
    mov (ACCOUNT PTR [edi]).statusFlags, eax

    push esi
    push edi
    lea esi, (LEGACY_ACCOUNT_V1 PTR [esi]).holderName
    lea edi, (ACCOUNT PTR [edi]).holderName
    INVOKE Str_copy, esi, edi
    pop edi
    pop esi

    add esi, LEGACY_V1_ACCT_SIZE
    add edi, SIZEOF ACCOUNT
    inc ecx
    jmp MigCopyLoop

MigDoneCopy:
    or gStorageFlags, 2                         ; Mark migrated from v1
    mov gPersistenceLoaded, 1
    mov gAutoSaveEnabled, 1
    mov gSysConfig.autoSaveEnabled, 1
    call Hist_SaveAll
    popad
    clc
    ret

MigInvalid:
    popad
    stc
    ret
Hist_MigrateV1Accounts ENDP

; -----------------------------------------------------------------------------
; Hist_SaveAccountsToFile
; Saves active gAccounts table (versioned, checksummed, atomic + .bak).
; Returns: CF = 0 on success, CF = 1 on error
; Preserves: EBX, ECX, EDX
; -----------------------------------------------------------------------------
Hist_SaveAccountsToFile PROC
    push eax
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov eax, gAccountCount
    mov ecx, SIZEOF ACCOUNT
    mul ecx
    mov ecx, eax                                ; ECX = payload bytes
    mov eax, MAGIC_ACCOUNTS
    mov ebx, gAccountCount
    mov esi, OFFSET gAccounts
    mov edx, OFFSET szAccountsFile
    mov edi, OFFSET szAccountsBak
    call Hist_WriteVersionedFile
    jc SaveAcctErr

    ; Keep secondary stores synced when AutoSave is enabled
    cmp gAutoSaveEnabled, 1
    jne SaveAcctOk
    call Hist_SaveSecondaryStores

SaveAcctOk:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    pop eax
    clc
    ret

SaveAcctErr:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    pop eax
    stc
    ret
Hist_SaveAccountsToFile ENDP

; -----------------------------------------------------------------------------
; Hist_SaveSecondaryStores
; Persists transactions, cash inventory, security events, audit logs, config.
; -----------------------------------------------------------------------------
Hist_SaveSecondaryStores PROC
    pushad

    ; Sync gNextTxId into gSysConfig
    mov eax, gNextTxId
    mov gSysConfig.nextTxId, eax
    mov eax, gAutoSaveEnabled
    mov gSysConfig.autoSaveEnabled, eax

    ; 1. Transactions
    mov eax, gHistoryCount
    mov ecx, SIZEOF TX_RECORD
    mul ecx
    mov ecx, eax
    mov eax, MAGIC_TRANSACTIONS
    mov ebx, gHistoryCount
    mov esi, OFFSET gHistoryBuffer
    mov edx, OFFSET szTxFile
    mov edi, OFFSET szTxBak
    call Hist_WriteVersionedFile

    ; 2. Cash Inventory
    mov eax, MAGIC_INVENTORY
    mov ebx, 1
    mov ecx, SIZEOF ATM_INVENTORY
    mov esi, OFFSET gCashInventory
    mov edx, OFFSET szCashFile
    mov edi, OFFSET szCashBak
    call Hist_WriteVersionedFile

    ; 3. Security Events
    mov eax, gSecEventCount
    mov ecx, SIZEOF SECURITY_EVENT
    mul ecx
    mov ecx, eax
    mov eax, MAGIC_SECURITY
    mov ebx, gSecEventCount
    mov esi, OFFSET gSecurityEvents
    mov edx, OFFSET szSecFile
    mov edi, OFFSET szSecBak
    call Hist_WriteVersionedFile

    ; 4. Audit Logs
    mov eax, gAuditCount
    mov ecx, SIZEOF AUDIT_RECORD
    mul ecx
    mov ecx, eax
    mov eax, MAGIC_AUDIT
    mov ebx, gAuditCount
    mov esi, OFFSET gAuditLogs
    mov edx, OFFSET szAuditFile
    mov edi, OFFSET szAuditBak
    call Hist_WriteVersionedFile

    ; 5. System Config
    mov eax, MAGIC_CONFIG
    mov ebx, 1
    mov ecx, SIZEOF SYS_CONFIG
    mov esi, OFFSET gSysConfig
    mov edx, OFFSET szConfigFile
    mov edi, OFFSET szConfigBak
    call Hist_WriteVersionedFile

    popad
    ret
Hist_SaveSecondaryStores ENDP

; -----------------------------------------------------------------------------
; Hist_SaveAll
; Explicitly saves accounts and all secondary stores.
; -----------------------------------------------------------------------------
Hist_SaveAll PROC
    push eax
    mov eax, gAutoSaveEnabled
    push eax
    mov gAutoSaveEnabled, 1
    call Hist_SaveAccountsToFile
    pop eax
    mov gAutoSaveEnabled, eax
    pop eax
    ret
Hist_SaveAll ENDP

; -----------------------------------------------------------------------------
; Hist_LoadAccountsFromFile
; Loads accounts.dat (supporting v2 checksum verification, .bak recovery, and
; legacy v1 migration) plus secondary stores if present.
; Returns: CF = 0 if loaded/migrated, CF = 1 if no saved snapshot
; -----------------------------------------------------------------------------
Hist_LoadAccountsFromFile PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    ; Try primary v2 accounts.dat
    mov eax, MAGIC_ACCOUNTS
    mov ebx, SIZEOF ACCOUNT
    mov ecx, (MAX_ACCOUNTS * SIZEOF ACCOUNT)
    mov edx, OFFSET szAccountsFile
    mov edi, OFFSET gAccounts
    call Hist_ReadVersionedFile
    jnc AcctLoadV2Ok

    ; Check if primary file exists (maybe legacy v1 240B or corrupted)
    INVOKE GetFileAttributesA, ADDR szAccountsFile
    cmp eax, -1
    je TryLoadAcctBak

    ; Check legacy v1 exact 240-byte file
    mov edx, OFFSET szAccountsFile
    call OpenInputFile
    cmp eax, -1
    je TryLoadAcctBak
    mov ebx, eax
    mov edx, OFFSET gFileStageBuf
    mov ecx, 512
    call ReadFromFile
    push eax
    mov eax, ebx
    call CloseFile
    pop eax
    cmp eax, LEGACY_V1_FILE_SIZE
    jne PrimaryCorruptTryBak
    call Hist_MigrateV1Accounts
    jnc LoadAllSuccess

PrimaryCorruptTryBak:
    or gStorageFlags, 4                         ; Primary was corrupt

TryLoadAcctBak:
    mov eax, MAGIC_ACCOUNTS
    mov ebx, SIZEOF ACCOUNT
    mov ecx, (MAX_ACCOUNTS * SIZEOF ACCOUNT)
    mov edx, OFFSET szAccountsBak
    mov edi, OFFSET gAccounts
    call Hist_ReadVersionedFile
    jc LoadAllNotFound

    or gStorageFlags, 1                         ; Recovered from .bak!
    mov gAccountCount, eax
    ; Restore valid primary from backup without overwriting .bak with corrupt primary
    mov gSkipBackupCopy, 1
    call Hist_SaveAccountsToFile
    mov gSkipBackupCopy, 0
    jmp LoadSecondary

AcctLoadV2Ok:
    cmp eax, 0
    je TryLoadAcctBak
    mov gAccountCount, eax

LoadSecondary:
    ; Load Config first (for nextTxId, limits, language)
    mov eax, MAGIC_CONFIG
    mov ebx, SIZEOF SYS_CONFIG
    mov ecx, SIZEOF SYS_CONFIG
    mov edx, OFFSET szConfigFile
    mov edi, OFFSET gSysConfig
    call Hist_ReadVersionedFile
    jnc CfgOk
    mov eax, MAGIC_CONFIG
    mov ebx, SIZEOF SYS_CONFIG
    mov ecx, SIZEOF SYS_CONFIG
    mov edx, OFFSET szConfigBak
    mov edi, OFFSET gSysConfig
    call Hist_ReadVersionedFile
    jc CfgSkip
CfgOk:
    mov eax, gSysConfig.nextTxId
    mov gNextTxId, eax
CfgSkip:

    ; Load Transactions
    mov eax, MAGIC_TRANSACTIONS
    mov ebx, SIZEOF TX_RECORD
    mov ecx, (MAX_HISTORY_RECORDS * SIZEOF TX_RECORD)
    mov edx, OFFSET szTxFile
    mov edi, OFFSET gHistoryBuffer
    call Hist_ReadVersionedFile
    jnc TxOk
    mov eax, MAGIC_TRANSACTIONS
    mov ebx, SIZEOF TX_RECORD
    mov ecx, (MAX_HISTORY_RECORDS * SIZEOF TX_RECORD)
    mov edx, OFFSET szTxBak
    mov edi, OFFSET gHistoryBuffer
    call Hist_ReadVersionedFile
    jc TxSkip
TxOk:
    mov gHistoryCount, eax
    cmp eax, MAX_HISTORY_RECORDS
    jb SetWriteIdxOk
    xor eax, eax
SetWriteIdxOk:
    mov gHistoryWriteIdx, eax
TxSkip:

    ; Load Cash Inventory
    mov eax, MAGIC_INVENTORY
    mov ebx, SIZEOF ATM_INVENTORY
    mov ecx, SIZEOF ATM_INVENTORY
    mov edx, OFFSET szCashFile
    mov edi, OFFSET gCashInventory
    call Hist_ReadVersionedFile
    jnc CashOk
    mov eax, MAGIC_INVENTORY
    mov ebx, SIZEOF ATM_INVENTORY
    mov ecx, SIZEOF ATM_INVENTORY
    mov edx, OFFSET szCashBak
    mov edi, OFFSET gCashInventory
    call Hist_ReadVersionedFile
CashOk:

    ; Load Security Events
    mov eax, MAGIC_SECURITY
    mov ebx, SIZEOF SECURITY_EVENT
    mov ecx, (MAX_SEC_EVENTS * SIZEOF SECURITY_EVENT)
    mov edx, OFFSET szSecFile
    mov edi, OFFSET gSecurityEvents
    call Hist_ReadVersionedFile
    jnc SecOk
    mov eax, MAGIC_SECURITY
    mov ebx, SIZEOF SECURITY_EVENT
    mov ecx, (MAX_SEC_EVENTS * SIZEOF SECURITY_EVENT)
    mov edx, OFFSET szSecBak
    mov edi, OFFSET gSecurityEvents
    call Hist_ReadVersionedFile
    jc SecSkip
SecOk:
    mov gSecEventCount, eax
    cmp eax, MAX_SEC_EVENTS
    jb SetSecWriteIdx
    xor eax, eax
SetSecWriteIdx:
    mov gSecEventWriteIdx, eax
SecSkip:

    ; Load Audit Logs
    mov eax, MAGIC_AUDIT
    mov ebx, SIZEOF AUDIT_RECORD
    mov ecx, (MAX_AUDIT_RECORDS * SIZEOF AUDIT_RECORD)
    mov edx, OFFSET szAuditFile
    mov edi, OFFSET gAuditLogs
    call Hist_ReadVersionedFile
    jnc AudOk
    mov eax, MAGIC_AUDIT
    mov ebx, SIZEOF AUDIT_RECORD
    mov ecx, (MAX_AUDIT_RECORDS * SIZEOF AUDIT_RECORD)
    mov edx, OFFSET szAuditBak
    mov edi, OFFSET gAuditLogs
    call Hist_ReadVersionedFile
    jc AudSkip
AudOk:
    mov gAuditCount, eax
    cmp eax, MAX_AUDIT_RECORDS
    jb SetAudWriteIdx
    xor eax, eax
SetAudWriteIdx:
    mov gAuditWriteIdx, eax
AudSkip:

    ; Refresh daily limits for all accounts against real system date
    xor ecx, ecx
    mov esi, OFFSET gAccounts
RefreshAllDates:
    cmp ecx, gAccountCount
    jae LoadAllSuccess
    call Hist_RefreshAccountDailyLimits
    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp RefreshAllDates

LoadAllSuccess:
    mov gPersistenceLoaded, 1
    mov gAutoSaveEnabled, 1
    mov gSysConfig.autoSaveEnabled, 1
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    clc
    ret

LoadAllNotFound:
    ; Do NOT overwrite corrupted primary if gStorageFlags & 4; keep defaults in RAM
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    stc
    ret
Hist_LoadAccountsFromFile ENDP

; -----------------------------------------------------------------------------
; Hist_RecordTransactionEx
; Inserts a full TX_RECORD entry into the persistent 200-slot ring buffer.
;
; Receives: EAX = balanceAfter
;           EBX = cardNumber
;           ECX = txType
;           EDX = amount
;           ESI = targetCard (0 if none)
;           EDI = balanceBefore
;           Stack / Globals: gTxTempFee, gTxTempStatus, gTxTempFlags
; Returns:  EAX = Generated Transaction ID (txId)
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
.data
    gTxTempFee          DWORD   0
    gTxTempStatus       DWORD   TX_STAT_SUCCESS
    gTxTempFlags        DWORD   0
.code

Hist_RecordTransactionEx PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    push eax                                    ; [ESP+12] balanceAfter
    push esi                                    ; [ESP+8]  targetCard
    push edi                                    ; [ESP+4]  balanceBefore
    push edx                                    ; [ESP]    amount

    mov eax, gHistoryWriteIdx
    mov esi, SIZEOF TX_RECORD
    mul esi
    mov esi, OFFSET gHistoryBuffer
    add esi, eax

    inc gNextTxId
    mov eax, gNextTxId
    mov (TX_RECORD PTR [esi]).txId, eax
    mov (TX_RECORD PTR [esi]).cardNumber, ebx
    mov (TX_RECORD PTR [esi]).txType, ecx

    pop edx                                     ; amount
    mov (TX_RECORD PTR [esi]).amount, edx
    pop edi                                     ; balanceBefore
    mov (TX_RECORD PTR [esi]).balanceBefore, edi
    pop eax                                     ; targetCard
    mov (TX_RECORD PTR [esi]).targetCard, eax
    pop eax                                     ; balanceAfter
    mov (TX_RECORD PTR [esi]).balanceAfter, eax

    mov eax, gTxTempFee
    mov (TX_RECORD PTR [esi]).fee, eax
    mov eax, gTxTempStatus
    mov (TX_RECORD PTR [esi]).txStatus, eax
    mov eax, gTxTempFlags
    mov (TX_RECORD PTR [esi]).txFlags, eax

    call Sys_GetPackedDateTime                  ; EAX=YYYYMMDD, EDX=HHMMSS
    mov (TX_RECORD PTR [esi]).datePacked, eax
    mov (TX_RECORD PTR [esi]).timePacked, edx

    mov eax, (TX_RECORD PTR [esi]).txId

    ; Advance circular write index
    inc gHistoryWriteIdx
    cmp gHistoryWriteIdx, MAX_HISTORY_RECORDS
    jb SkipTxWrap
    mov gHistoryWriteIdx, 0
SkipTxWrap:
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jae SkipTxCnt
    inc gHistoryCount
SkipTxCnt:

    ; Reset temp parameters
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, 0

    cmp gAutoSaveEnabled, 1
    jne DoneRecEx
    push eax
    call Hist_SaveAccountsToFile
    pop eax

DoneRecEx:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Hist_RecordTransactionEx ENDP

; -----------------------------------------------------------------------------
; Hist_RecordTransaction (Legacy-Compatible Wrapper)
; Receives: EBX=cardNumber, ECX=txType, EDX=amount, EAX=balanceAfter
; Returns:  EAX = txId
; -----------------------------------------------------------------------------
Hist_RecordTransaction PROC
    push esi
    push edi
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, 0
    xor esi, esi
    mov edi, eax                                ; Fallback balanceBefore if caller omits
    call Hist_RecordTransactionEx
    mov gLastTxId, eax
    mov gLastTxCardNumber, ebx
    pop edi
    pop esi
    ret
Hist_RecordTransaction ENDP
