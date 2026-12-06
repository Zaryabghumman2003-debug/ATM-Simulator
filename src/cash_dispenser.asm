; =============================================================================
; File:        src/cash_dispenser.asm
; Module:      M6 - Smart Currency Note Dispenser Engine (Pure Logic)
; Description: Uses 32-bit unsigned division (DIV) on EDX:EAX to compute optimal
;              currency note denominations (5000, 1000, 500, 100, 50, 10, 1)
;              for any valid withdrawal amount. Zero console I/O calls.
; =============================================================================

.data
    ; Last dispensed note breakdown buffer (accessible by UI for receipt/display)
    gLastBreakdown      NOTE_BREAKDOWN <>
    gTotalDispensedCash DWORD 0                 ; Session-wide cash dispensed stat

.code

; -----------------------------------------------------------------------------
; Cash_ComputeBreakdown
; Computes the minimum number of currency notes required to dispense an amount.
; Demonstrates x86 32-bit unsigned division (EDX:EAX / EBX -> EAX quot, EDX rem).
;
; Receives: EAX = Amount to dispense (unsigned DWORD)
;           EDI = OFFSET of NOTE_BREAKDOWN structure to populate
; Returns:  EAX = Total physical notes/coins dispensed
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Cash_ComputeBreakdown PROC
    push ebx
    push ecx
    push edx

    xor ecx, ecx                                ; ECX accumulates total note count

    ; --- Rs. 5000 Notes ---
    xor edx, edx                                ; Clear high dividend register
    mov ebx, 5000
    div ebx                                     ; EAX = count, EDX = remainder
    mov (NOTE_BREAKDOWN PTR [edi]).notes5000, eax
    add ecx, eax
    mov eax, edx                                ; Remainder becomes next dividend

    ; --- Rs. 1000 Notes ---
    xor edx, edx
    mov ebx, 1000
    div ebx
    mov (NOTE_BREAKDOWN PTR [edi]).notes1000, eax
    add ecx, eax
    mov eax, edx

    ; --- Rs. 500 Notes ---
    xor edx, edx
    mov ebx, 500
    div ebx
    mov (NOTE_BREAKDOWN PTR [edi]).notes500, eax
    add ecx, eax
    mov eax, edx

    ; --- Rs. 100 Notes ---
    xor edx, edx
    mov ebx, 100
    div ebx
    mov (NOTE_BREAKDOWN PTR [edi]).notes100, eax
    add ecx, eax
    mov eax, edx

    ; --- Rs. 50 Notes (supports exact-balance withdrawals of arbitrary sums) ---
    xor edx, edx
    mov ebx, 50
    div ebx
    mov (NOTE_BREAKDOWN PTR [edi]).notes50, eax
    add ecx, eax
    mov eax, edx

    ; --- Rs. 10 Notes ---
    xor edx, edx
    mov ebx, 10
    div ebx
    mov (NOTE_BREAKDOWN PTR [edi]).notes10, eax
    add ecx, eax
    mov eax, edx

    ; --- Remaining Rs. 1 Units ---
    mov (NOTE_BREAKDOWN PTR [edi]).coins1, eax
    add ecx, eax

    mov eax, ecx                                ; Return total note/unit count in EAX

    pop edx
    pop ecx
    pop ebx
    ret
Cash_ComputeBreakdown ENDP

; -----------------------------------------------------------------------------
; Cash_DispenseForWithdrawal
; Records session cash statistics and populates gLastBreakdown for the UI layer.
;
; Receives: EAX = Validated withdrawal amount
; Returns:  EAX = Total physical notes dispensed
; Preserves: EDI
; -----------------------------------------------------------------------------
Cash_DispenseForWithdrawal PROC
    push edi

    add gTotalDispensedCash, eax                ; Track ATM cassette outflow
    mov edi, OFFSET gLastBreakdown
    call Cash_ComputeBreakdown                  ; EAX = total notes

    pop edi
    ret
Cash_DispenseForWithdrawal ENDP

