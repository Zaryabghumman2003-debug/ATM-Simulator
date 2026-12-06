; =============================================================================
; File:        src/cash_dispenser.asm
; Module:      M6 - Inventory-Aware Currency Note Dispenser Engine (Pure Logic)
; Description: Computes optimal currency note breakdowns (5000, 1000, 500, 100,
;              50, 10, 1) against live ATM_INVENTORY cassette counts, detects
;              insufficient ATM cash and low-cash warnings, and supports admin
;              cash replenishment. Zero console I/O calls.
; =============================================================================

.data
    gLastBreakdown      NOTE_BREAKDOWN <>
    gTotalDispensedCash DWORD 0
    gSimBreakdown       NOTE_BREAKDOWN <>       ; Scratch buffer for dry-run check
    gDenomValues        DWORD 5000, 1000, 500, 100, 50, 10, 1

.code

; -----------------------------------------------------------------------------
; Cash_ComputeBreakdown
; Computes unconstrained minimum note counts (preserved for utility/reference).
; Receives: EAX = Amount, EDI = OFFSET NOTE_BREAKDOWN
; Returns:  EAX = Total physical notes/coins
; -----------------------------------------------------------------------------
Cash_ComputeBreakdown PROC
    push ebx
    push ecx
    push edx
    push esi

    xor ecx, ecx
    xor esi, esi

BdLoop:
    cmp esi, 6
    jae BdLastCoins
    xor edx, edx
    mov ebx, gDenomValues[esi * 4]
    div ebx
    mov DWORD PTR [edi + esi * 4], eax
    add ecx, eax
    mov eax, edx
    inc esi
    jmp BdLoop

BdLastCoins:
    mov DWORD PTR [edi + 24], eax
    add ecx, eax
    mov eax, ecx

    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Cash_ComputeBreakdown ENDP

; -----------------------------------------------------------------------------
; Cash_SimulateWithInventory (Internal)
; Greedily allocates notes from gCashInventory into EDI without modifying inventory.
; Receives: EAX = Requested amount, EDI = OFFSET NOTE_BREAKDOWN
; Returns:  CF = 0, EAX = total note count if exact match; CF = 1 if impossible
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Cash_SimulateWithInventory PROC
    push ebx
    push ecx
    push edx
    push esi

    mov ecx, eax                                ; ECX = remaining amount
    xor esi, esi                                ; ESI = denom index (0..6)

SimLoop:
    cmp esi, 7
    jae SimCheckRem

    mov eax, ecx
    xor edx, edx
    mov ebx, gDenomValues[esi * 4]
    div ebx                                     ; EAX = ideal notes needed

    ; Clamp to available cassette inventory: min(EAX, gCashInventory[esi*4])
    mov edx, DWORD PTR [gCashInventory + esi * 4]
    cmp eax, edx
    jbe CountFits
    mov eax, edx
CountFits:
    mov DWORD PTR [edi + esi * 4], eax

    ; Subtract (EAX * denomValue) from remaining ECX
    push edx
    mul ebx                                     ; EAX = dispensed value for denom
    sub ecx, eax
    pop edx

    inc esi
    jmp SimLoop

SimCheckRem:
    cmp ecx, 0
    jne SimImpossible

    ; Sum total physical notes
    xor eax, eax
    xor esi, esi
SumNotesLoop:
    cmp esi, 7
    jae SimSuccess
    add eax, DWORD PTR [edi + esi * 4]
    inc esi
    jmp SumNotesLoop

SimSuccess:
    clc
    jmp SimExit

SimImpossible:
    xor eax, eax
    stc

SimExit:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Cash_SimulateWithInventory ENDP

; -----------------------------------------------------------------------------
; Cash_CanDispenseAmount
; Checks if ATM cassettes can fulfill EAX PKR.
; Returns: CF = 0 if dispensable, CF = 1 if insufficient ATM cash
; Preserves: All except EAX/FLAGS
; -----------------------------------------------------------------------------
Cash_CanDispenseAmount PROC
    push edi
    mov edi, OFFSET gSimBreakdown
    call Cash_SimulateWithInventory
    pop edi
    ret
Cash_CanDispenseAmount ENDP

; -----------------------------------------------------------------------------
; Cash_DispenseForWithdrawal
; Deducts notes from gCashInventory and populates gLastBreakdown.
; Receives: EAX = Validated withdrawal amount
; Returns:  EAX = Total notes dispensed
; Preserves: EBX, ECX, ESI, EDI
; -----------------------------------------------------------------------------
Cash_DispenseForWithdrawal PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ebx, eax                                ; Save amount
    mov edi, OFFSET gLastBreakdown
    call Cash_SimulateWithInventory
    jc DispenseFail

    ; Deduct allocated counts from gCashInventory
    xor esi, esi
DeductLoop:
    cmp esi, 7
    jae DeductStats
    mov ecx, DWORD PTR [gLastBreakdown + esi * 4]
    sub DWORD PTR [gCashInventory + esi * 4], ecx
    inc esi
    jmp DeductLoop

DeductStats:
    add gTotalDispensedCash, ebx
    add gCashInventory.totalDispensed, ebx
    jmp DispenseDone

DispenseFail:
    xor eax, eax

DispenseDone:
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Cash_DispenseForWithdrawal ENDP

; -----------------------------------------------------------------------------
; Cash_GetTotalAvailableCash
; Computes total PKR currently loaded across all ATM cassettes.
; Returns: EAX = Total available PKR in ATM
; -----------------------------------------------------------------------------
Cash_GetTotalAvailableCash PROC
    push ebx
    push ecx
    push edx
    push esi

    xor ecx, ecx                                ; ECX = running total
    xor esi, esi
TotalCashLoop:
    cmp esi, 7
    jae TotalCashDone
    mov eax, DWORD PTR [gCashInventory + esi * 4]
    mov ebx, gDenomValues[esi * 4]
    mul ebx
    add ecx, eax
    inc esi
    jmp TotalCashLoop

TotalCashDone:
    mov eax, ecx
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Cash_GetTotalAvailableCash ENDP

; -----------------------------------------------------------------------------
; Cash_IsLowCash
; Returns CF = 1 if total ATM cash < lowCashThreshold, CF = 0 otherwise.
; Returns: EAX = Total ATM cash
; -----------------------------------------------------------------------------
Cash_IsLowCash PROC
    call Cash_GetTotalAvailableCash
    cmp eax, gCashInventory.lowCashThreshold
    jb LowCashYes
    clc
    ret
LowCashYes:
    stc
    ret
Cash_IsLowCash ENDP

; -----------------------------------------------------------------------------
; Cash_ReplenishDenomination
; Adds ECX notes of denomination index ESI (0..6) to ATM inventory.
; Receives: ESI = index (0..6), ECX = note count to add
; Returns:  EAX = Added PKR value
; -----------------------------------------------------------------------------
Cash_ReplenishDenomination PROC
    push ebx
    push edx

    cmp esi, 6
    ja RepInvalid
    cmp ecx, 0
    je RepInvalid

    add DWORD PTR [gCashInventory + esi * 4], ecx
    mov eax, gDenomValues[esi * 4]
    mul ecx
    add gCashInventory.totalReplenished, eax
    push eax
    call Sys_GetPackedDateTime
    mov gCashInventory.lastReplenishDate, eax
    mov gCashInventory.lastReplenishTime, edx
    pop eax

    cmp gAutoSaveEnabled, 1
    jne RepDone
    push eax
    call Hist_SaveAccountsToFile
    pop eax
    jmp RepDone

RepInvalid:
    xor eax, eax
RepDone:
    pop edx
    pop ebx
    ret
Cash_ReplenishDenomination ENDP
