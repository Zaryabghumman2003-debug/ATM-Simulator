; =============================================================================
; File:        src/security.asm
; Module:      M8 - Security Engine, Audit Logger & Suspicious Activity Detector
; Description: Implements educational banking security controls:
;              - Audit trail logging (never records PINs, OTPs, or secrets)
;              - Security event recording & suspicious activity heuristics
;                (large tx, rapid repeated withdrawals, repeated transfers)
;              - Bitwise status flag updates (AND, OR, TEST, XOR)
;              - Session state clearing on logout / inactivity timeout
; =============================================================================

.data
    gLastSuspiciousWarn DWORD 0                 ; 1 if last tx triggered a security warning
    gSessionTxCount     DWORD 0                 ; Transactions completed in current session

.code

; -----------------------------------------------------------------------------
; Sec_ClearSessionState
; Securely clears temporary session & receipt state using XOR on logout/timeout.
; -----------------------------------------------------------------------------
Sec_ClearSessionState PROC
    push eax
    xor eax, eax
    mov gSessionActive, eax
    mov gSessionTimedOut, eax
    mov gLastTxId, eax
    mov gLastTxCardNumber, eax
    mov gLastTxAmount, eax
    mov gLastTxType, eax
    mov gLastTargetCard, eax
    mov gLastTxFee, eax
    mov gLastSuspiciousWarn, eax
    mov gSessionTxCount, eax
    pop eax
    ret
Sec_ClearSessionState ENDP

; -----------------------------------------------------------------------------
; Sec_LogAuditEvent
; Appends an immutable-style record to gAuditLogs (200-slot ring buffer).
; SECURITY RULE: Never accepts or stores PINs, OTPs, or passcodes.
;
; Receives: EAX = cardNumber
;           EBX = opType (OP_*)
;           ECX = status (STATUS_*)
;           EDX = refTxId (0 if N/A)
;           ESI = amount (0 if N/A)
; Returns:  EAX = auditId
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Sec_LogAuditEvent PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    push eax                                    ; [ESP+12] cardNumber
    push ebx                                    ; [ESP+8]  opType
    push ecx                                    ; [ESP+4]  status
    push edx                                    ; [ESP]    refTxId
    mov edi, esi                                ; EDI = amount

    mov eax, gAuditWriteIdx
    mov esi, SIZEOF AUDIT_RECORD
    mul esi
    mov esi, OFFSET gAuditLogs
    add esi, eax

    inc gSysConfig.nextAuditId
    mov eax, gSysConfig.nextAuditId
    mov (AUDIT_RECORD PTR [esi]).auditId, eax

    pop edx                                     ; refTxId
    mov (AUDIT_RECORD PTR [esi]).refTxId, edx
    pop ecx                                     ; status
    mov (AUDIT_RECORD PTR [esi]).status, ecx
    pop ebx                                     ; opType
    mov (AUDIT_RECORD PTR [esi]).opType, ebx
    pop eax                                     ; cardNumber
    mov (AUDIT_RECORD PTR [esi]).cardNumber, eax
    mov (AUDIT_RECORD PTR [esi]).amount, edi

    call Sys_GetPackedDateTime                  ; EAX=YYYYMMDD, EDX=HHMMSS
    mov (AUDIT_RECORD PTR [esi]).datePacked, eax
    mov (AUDIT_RECORD PTR [esi]).timePacked, edx

    mov eax, (AUDIT_RECORD PTR [esi]).auditId

    ; Advance circular index
    inc gAuditWriteIdx
    cmp gAuditWriteIdx, MAX_AUDIT_RECORDS
    jb AudNoWrap
    mov gAuditWriteIdx, 0
AudNoWrap:
    cmp gAuditCount, MAX_AUDIT_RECORDS
    jae AudFull
    inc gAuditCount
AudFull:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Sec_LogAuditEvent ENDP

; -----------------------------------------------------------------------------
; Sec_LogSecurityEvent
; Records a security/suspicious event into gSecurityEvents and logs audit entry.
;
; Receives: EAX = cardNumber
;           EBX = eventType (SEC_EVT_*)
;           ECX = severity (1=Info, 2=Warning, 3=High)
;           EDX = amount (0 if N/A)
; Returns:  EAX = eventId
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Sec_LogSecurityEvent PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    push eax                                    ; [ESP+8] cardNumber
    push ebx                                    ; [ESP+4] eventType
    push ecx                                    ; [ESP]   severity
    mov edi, edx                                ; EDI = amount

    mov eax, gSecEventWriteIdx
    mov esi, SIZEOF SECURITY_EVENT
    mul esi
    mov esi, OFFSET gSecurityEvents
    add esi, eax

    inc gSysConfig.nextSecEventId
    mov eax, gSysConfig.nextSecEventId
    mov (SECURITY_EVENT PTR [esi]).eventId, eax

    pop ecx                                     ; severity
    mov (SECURITY_EVENT PTR [esi]).severity, ecx
    pop ebx                                     ; eventType
    mov (SECURITY_EVENT PTR [esi]).eventType, ebx
    pop eax                                     ; cardNumber
    mov (SECURITY_EVENT PTR [esi]).cardNumber, eax
    mov (SECURITY_EVENT PTR [esi]).amount, edi
    mov (SECURITY_EVENT PTR [esi]).reviewed, 0

    push eax
    call Sys_GetPackedDateTime
    mov (SECURITY_EVENT PTR [esi]).datePacked, eax
    mov (SECURITY_EVENT PTR [esi]).timePacked, edx
    call Sys_GetEpochSeconds
    mov (SECURITY_EVENT PTR [esi]).epochSec, eax
    pop eax

    mov edi, (SECURITY_EVENT PTR [esi]).eventId

    ; Advance ring buffer
    inc gSecEventWriteIdx
    cmp gSecEventWriteIdx, MAX_SEC_EVENTS
    jb SecNoWrap
    mov gSecEventWriteIdx, 0
SecNoWrap:
    cmp gSecEventCount, MAX_SEC_EVENTS
    jae SecFull
    inc gSecEventCount
SecFull:
    ; Mirror into audit trail
    push edi
    mov esi, (SECURITY_EVENT PTR [esi]).amount
    mov edx, edi                                ; refTxId = eventId
    mov ebx, OP_SUSPICIOUS_EVENT
    mov ecx, STATUS_OK
    call Sec_LogAuditEvent
    pop eax                                     ; Return eventId in EAX

    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Sec_LogSecurityEvent ENDP

; -----------------------------------------------------------------------------
; Sec_EvaluateSuspiciousTx
; Evaluates configurable educational heuristics on a completed transaction.
; Does NOT block valid transactions; raises warning & records event.
;
; Receives: ESI = Pointer to ACCOUNT struct
;           EAX = txType
;           EBX = amount
;           ECX = targetCard (0 if N/A)
; Returns:  EAX = 1 if suspicious warning raised, 0 otherwise
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Sec_EvaluateSuspiciousTx PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov gLastSuspiciousWarn, 0
    mov edi, eax                                ; EDI = txType
    call Sys_GetEpochSeconds                    ; EAX = nowEpoch

    ; Rule 1: Unusually large transaction (>= suspLargeTxAmt)
    cmp ebx, gSysConfig.suspLargeTxAmt
    jb CheckRapidRule

    push eax
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    push ebx
    push ecx
    mov edx, ebx                                ; amount
    mov ebx, SEC_EVT_LARGE_TX
    mov ecx, 2                                  ; Warning severity
    call Sec_LogSecurityEvent
    pop ecx
    pop ebx
    pop eax
    mov gLastSuspiciousWarn, 1

CheckRapidRule:
    ; Rule 2: Rapid repeated withdrawals within suspRapidWindowSec
    cmp edi, TX_TYPE_WITHDRAW
    je IsWithdrawType
    cmp edi, TX_TYPE_FASTCASH
    je IsWithdrawType
    cmp edi, TX_TYPE_CARDLESS_WD
    je IsWithdrawType
    jmp CheckRepeatTransfer

IsWithdrawType:
    mov edx, (ACCOUNT PTR [esi]).lastTxEpoch
    cmp edx, 0
    je ResetWdRepeat
    push eax
    sub eax, edx                                ; Elapsed seconds
    cmp eax, gSysConfig.suspRapidWindowSec
    pop eax
    ja ResetWdRepeat

    inc (ACCOUNT PTR [esi]).repeatWithdrawCount
    mov edx, (ACCOUNT PTR [esi]).repeatWithdrawCount
    cmp edx, gSysConfig.suspRepeatLimit
    jb UpdateTxEpoch

    push eax
    push ebx
    push ecx
    mov edx, ebx
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, SEC_EVT_RAPID_WD
    mov ecx, 3                                  ; High severity
    call Sec_LogSecurityEvent
    or (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_REVIEW
    pop ecx
    pop ebx
    pop eax
    mov gLastSuspiciousWarn, 1
    jmp UpdateTxEpoch

ResetWdRepeat:
    mov (ACCOUNT PTR [esi]).repeatWithdrawCount, 1
    jmp UpdateTxEpoch

CheckRepeatTransfer:
    ; Rule 3: Repeated transfers to same recipient within rapid window
    cmp edi, TX_TYPE_TRANSFER_OUT
    je IsTfType
    cmp edi, TX_TYPE_QR_PAY
    jne UpdateTxEpoch
IsTfType:
    cmp ecx, 0
    je UpdateTxEpoch
    cmp ecx, (ACCOUNT PTR [esi]).lastTransferTarget
    jne NewTfTarget
    mov edx, (ACCOUNT PTR [esi]).lastTxEpoch
    cmp edx, 0
    je NewTfTarget
    push eax
    sub eax, edx
    cmp eax, gSysConfig.suspRapidWindowSec
    pop eax
    ja NewTfTarget

    inc (ACCOUNT PTR [esi]).repeatTransferCount
    mov edx, (ACCOUNT PTR [esi]).repeatTransferCount
    cmp edx, gSysConfig.suspRepeatLimit
    jb UpdateTxEpoch

    push eax
    push ebx
    push ecx
    mov edx, ebx
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    mov ebx, SEC_EVT_REPEAT_TRANSFER
    mov ecx, 3
    call Sec_LogSecurityEvent
    or (ACCOUNT PTR [esi]).statusFlags, ACCT_FLAG_REVIEW
    pop ecx
    pop ebx
    pop eax
    mov gLastSuspiciousWarn, 1
    jmp UpdateTxEpoch

NewTfTarget:
    mov (ACCOUNT PTR [esi]).lastTransferTarget, ecx
    mov (ACCOUNT PTR [esi]).repeatTransferCount, 1

UpdateTxEpoch:
    mov (ACCOUNT PTR [esi]).lastTxEpoch, eax
    mov eax, gLastSuspiciousWarn

    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Sec_EvaluateSuspiciousTx ENDP
