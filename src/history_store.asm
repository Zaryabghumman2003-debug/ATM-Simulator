; =============================================================================
; File:        src/history_store.asm
; Module:      M7 - Account Table, Mini-Statement Ring Buffer & File Storage
; Description: Manages the 5-account STRUCT table in memory, records recent
;              transactions in a circular ring buffer (Mini-Statement), and
;              provides persistent disk storage (data\accounts.dat) using
;              Irvine32 file I/O procedures.
; =============================================================================

.data
    ; Active in-memory table of 5 accounts (48 bytes * 5 = 240 bytes)
    gAccounts           ACCOUNT ACCOUNT_COUNT DUP(<>)
    gActiveAccountIdx   DWORD   0               ; Currently selected card index (0..4)
    gPersistenceLoaded  DWORD   0               ; 1 if loaded from data\accounts.dat
    gAutoSaveEnabled    DWORD   0               ; 1 = Auto-save after each transaction

    ; Pre-configured DUET CS-3110 Group Member Names (Null-terminated)
    szHolder0           BYTE    "Muhammad Arham", 0
    szHolder1           BYTE    "Saad Shamsi", 0
    szHolder2           BYTE    "Zaryab Naveed", 0
    szHolder3           BYTE    "Laiba Ayaz", 0
    szHolder4           BYTE    "Filza Talat", 0

    ; Persistent binary file path
    szAccountsFile      BYTE    "data\accounts.dat", 0

    ; Circular Mini-Statement Ring Buffer (10 records * 20 bytes = 200 bytes)
    gHistoryBuffer      TX_RECORD MAX_HISTORY_RECORDS DUP(<>)
    gHistoryWriteIdx    DWORD   0               ; Next slot index (0..9)
    gHistoryCount       DWORD   0               ; Active stored records (0..10)
    gNextTxId           DWORD   1000            ; Auto-incrementing receipt ID
    gLastTxId           DWORD   0               ; Most recent transaction ID

.code

; -----------------------------------------------------------------------------
; Acct_GetPtrByIndex
; Calculates memory address of gAccounts[EAX] using scaled struct size.
;
; Receives: EAX = Account index (0 .. ACCOUNT_COUNT - 1)
; Returns:  ESI = Pointer (OFFSET) to ACCOUNT struct
; Preserves: EAX, EBX, EDX
; -----------------------------------------------------------------------------
Acct_GetPtrByIndex PROC
    push eax
    push edx

    mov edx, SIZEOF ACCOUNT
    mul edx                                     ; EAX = index * SIZEOF ACCOUNT
    mov esi, OFFSET gAccounts
    add esi, eax                                ; ESI = &gAccounts[index]

    pop edx
    pop eax
    ret
Acct_GetPtrByIndex ENDP

; -----------------------------------------------------------------------------
; Acct_GetActivePtr
; Returns pointer to the currently active account structure in ESI.
;
; Receives: Nothing
; Returns:  ESI = Pointer (OFFSET) to active ACCOUNT struct
; Preserves: EAX
; -----------------------------------------------------------------------------
Acct_GetActivePtr PROC
    push eax
    mov eax, gActiveAccountIdx
    call Acct_GetPtrByIndex
    pop eax
    ret
Acct_GetActivePtr ENDP

; -----------------------------------------------------------------------------
; Acct_FindByCardNumber
; Searches the ACCOUNT array for a matching 4-digit card number.
;
; Receives: EAX = Card number to search (e.g., 1001..1005)
; Returns:  If found: Carry Flag = 0 (NC), EAX = Account index, ESI = Struct ptr
;           If not found: Carry Flag = 1 (CY)
; Preserves: EBX, ECX
; -----------------------------------------------------------------------------
Acct_FindByCardNumber PROC
    push ebx
    push ecx

    mov ebx, eax                                ; EBX = target cardNumber
    xor ecx, ecx                                ; ECX = loop index (0..4)
    mov esi, OFFSET gAccounts

FindLoop:
    cmp ecx, ACCOUNT_COUNT
    jae NotFound

    cmp (ACCOUNT PTR [esi]).cardNumber, ebx
    je FoundMatch

    add esi, SIZEOF ACCOUNT
    inc ecx
    jmp FindLoop

FoundMatch:
    mov eax, ecx                                ; EAX = matched index
    clc                                         ; Clear Carry Flag -> success
    jmp FindDone

NotFound:
    stc                                         ; Set Carry Flag -> not found

FindDone:
    pop ecx
    pop ebx
    ret
Acct_FindByCardNumber ENDP

; -----------------------------------------------------------------------------
; Acct_InitSingleHelper (Internal)
; Populates a single ACCOUNT slot with factory default values.
;
; Receives: EAX = Index, EBX = CardNo, ECX = PIN, EDX = Balance, EDI = Name ptr
; -----------------------------------------------------------------------------
Acct_InitSingleHelper PROC
    push esi
    call Acct_GetPtrByIndex                     ; ESI = &gAccounts[EAX]

    mov (ACCOUNT PTR [esi]).cardNumber, ebx
    mov (ACCOUNT PTR [esi]).pin, ecx
    mov (ACCOUNT PTR [esi]).balance, edx
    mov (ACCOUNT PTR [esi]).dailyWithdrawn, 0
    mov (ACCOUNT PTR [esi]).failedAttempts, 0
    mov (ACCOUNT PTR [esi]).isLocked, 0

    INVOKE Str_copy, edi, ADDR (ACCOUNT PTR [esi]).holderName

    pop esi
    ret
Acct_InitSingleHelper ENDP

; -----------------------------------------------------------------------------
; Acct_ResetDefaults
; Initializes all 5 group member accounts to clean factory state.
; Account 0 matches Proposal Section 9.2 & 13: PIN = 1234, Balance = 5000.
; -----------------------------------------------------------------------------
Acct_ResetDefaults PROC
    pushad

    ; Slot 0: Primary Default Card (Proposal Test Account)
    mov eax, 0
    mov ebx, 1001
    mov ecx, 1234
    mov edx, DEFAULT_START_BALANCE              ; 5000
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

    ; Clear circular transaction history
    mov gHistoryWriteIdx, 0
    mov gHistoryCount, 0
    mov gNextTxId, 1000
    mov gLastTxId, 0
    mov gActiveAccountIdx, 0
    mov gPersistenceLoaded, 0

    popad
    ret
Acct_ResetDefaults ENDP

; -----------------------------------------------------------------------------
; Hist_RecordTransaction
; Inserts a transaction entry into the circular ring buffer (Mini-Statement).
;
; Receives: EBX = cardNumber
;           ECX = txType (TX_TYPE_*)
;           EDX = amount
;           EAX = balanceAfter
; Returns:  EAX = Generated Transaction ID (txId)
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Hist_RecordTransaction PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov edi, eax                                ; Save balanceAfter in EDI

    ; Compute byte offset: gHistoryWriteIdx * SIZEOF TX_RECORD
    mov eax, gHistoryWriteIdx
    push edx                                    ; Preserve amount across MUL
    mov esi, SIZEOF TX_RECORD
    mul esi                                     ; EAX = writeIdx * 20
    pop edx                                     ; Restore amount

    mov esi, OFFSET gHistoryBuffer
    add esi, eax                                ; ESI = target TX_RECORD slot

    inc gNextTxId
    mov eax, gNextTxId
    mov gLastTxId, eax

    mov (TX_RECORD PTR [esi]).txId, eax
    mov (TX_RECORD PTR [esi]).cardNumber, ebx
    mov (TX_RECORD PTR [esi]).txType, ecx
    mov (TX_RECORD PTR [esi]).amount, edx
    mov (TX_RECORD PTR [esi]).balanceAfter, edi

    ; Advance circular write index: (writeIdx + 1) % MAX_HISTORY_RECORDS
    inc gHistoryWriteIdx
    cmp gHistoryWriteIdx, MAX_HISTORY_RECORDS
    jb SkipWrap
    mov gHistoryWriteIdx, 0
SkipWrap:

    ; Update count up to MAX_HISTORY_RECORDS
    cmp gHistoryCount, MAX_HISTORY_RECORDS
    jae CountFull
    inc gHistoryCount
CountFull:

    ; If auto-save persistence is active, flush account state to disk
    cmp gAutoSaveEnabled, 1
    jne DoneRecord
    call Hist_SaveAccountsToFile

DoneRecord:
    mov eax, gLastTxId                          ; Return receipt txId in EAX

    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Hist_RecordTransaction ENDP

; -----------------------------------------------------------------------------
; Hist_SaveAccountsToFile
; Writes the entire gAccounts table (240 bytes) to data\accounts.dat.
;
; Receives: Nothing
; Returns:  Carry Flag = 0 on success, Carry Flag = 1 on file error
; Preserves: EBX, ECX, EDX
; -----------------------------------------------------------------------------
Hist_SaveAccountsToFile PROC
    push ebx
    push ecx
    push edx

    mov edx, OFFSET szAccountsFile
    call CreateOutputFile                       ; Returns file handle in EAX
    cmp eax, -1                                 ; INVALID_HANDLE_VALUE?
    je SaveErr

    mov ebx, eax                                ; EBX = file handle
    mov edx, OFFSET gAccounts
    mov ecx, (ACCOUNT_COUNT * SIZEOF ACCOUNT)
    call WriteToFile                            ; EAX = bytes written
    push eax                                    ; Save bytes written
    mov eax, ebx
    call CloseFile
    pop eax

    cmp eax, (ACCOUNT_COUNT * SIZEOF ACCOUNT)
    jne SaveErr

    clc
    jmp SaveExit

SaveErr:
    stc

SaveExit:
    pop edx
    pop ecx
    pop ebx
    ret
Hist_SaveAccountsToFile ENDP

; -----------------------------------------------------------------------------
; Hist_LoadAccountsFromFile
; Loads gAccounts from data\accounts.dat if a saved snapshot exists on disk.
; Preserves stored balances, PINs, failedAttempts, and card lock flags so
; 3-attempt card locks remain persistent across restarts when DiskSync is ON.
;
; Receives: Nothing
; Returns:  Carry Flag = 0 if loaded, Carry Flag = 1 if no snapshot found
; Preserves: EBX, ECX, EDX
; -----------------------------------------------------------------------------
Hist_LoadAccountsFromFile PROC
    push ebx
    push ecx
    push edx

    mov edx, OFFSET szAccountsFile
    call OpenInputFile                          ; EAX = file handle or -1
    cmp eax, -1
    je LoadFail

    mov ebx, eax                                ; EBX = file handle
    mov edx, OFFSET gAccounts
    mov ecx, (ACCOUNT_COUNT * SIZEOF ACCOUNT)
    call ReadFromFile                           ; EAX = bytes read
    push eax
    mov eax, ebx
    call CloseFile
    pop eax

    cmp eax, (ACCOUNT_COUNT * SIZEOF ACCOUNT)
    jne LoadFailAndReset

    mov gPersistenceLoaded, 1
    mov gAutoSaveEnabled, 1                     ; Keep syncing once snapshot active
    clc
    jmp LoadDone

LoadFailAndReset:
    call Acct_ResetDefaults
LoadFail:
    stc

LoadDone:
    pop edx
    pop ecx
    pop ebx
    ret
Hist_LoadAccountsFromFile ENDP

