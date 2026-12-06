; =============================================================================
; File:        src/qr_engine.asm
; Module:      M11 - QR Transaction Payload Simulation Engine
; Description: Local simulation of QR-based payments using structured textual
;              QR payloads (ATMQR|REF=<id>|TO=<card>|AMT=<pkr>|CUR=PKR), an
;              ASCII QR-matrix visual preview generated with bitwise checks,
;              payload parser/validator, recipient verification, confirmation,
;              and atomic balance/limit/fee execution.
; =============================================================================

.data
    szQrHdr             BYTE " |               QR TRANSACTION (TEXTUAL SIMULATION)                  |", 0
    szQrSimNote         BYTE "   [Simulation] Textual QR payload + ASCII matrix (no camera/network).", 0
    szQrOpt1            BYTE "     [1] Generate My Receive QR Payload", 0
    szQrOpt2            BYTE "     [2] Pay via QR Payload String", 0
    szQrOpt0            BYTE "     [0] Return", 0
    szPromptQrOpt       BYTE "   Select option (0-2): ", 0

    szPromptQrAmt       BYTE "   Enter Requested QR Amount (PKR): ", 0
    szPromptQrPayload   BYTE "   Paste/Enter QR Payload (ATMQR|REF=...|TO=...|AMT=...|CUR=PKR): ", 0
    szQrPayloadHdr      BYTE "   [GENERATED QR PAYLOAD] -> ", 0
    szQrMatrixHdr       BYTE "   [ASCII QR MATRIX PREVIEW]", 0
    szQrVerifyHdr       BYTE "   --- QR PAYMENT SUMMARY ---", 0
    szQrRefLbl          BYTE "   QR Reference  : ", 0
    szQrRecipLbl        BYTE "   Recipient     : #", 0
    szQrAmtLbl          BYTE "   QR Amount     : PKR ", 0
    szQrFeeLbl          BYTE "   Charges/Fee   : PKR ", 0
    szQrOkPay           BYTE "   [SUCCESS] QR Payment completed! Updated Balance: PKR ", 0

    szQrPrefix          BYTE "ATMQR|REF=QR", 0
    szQrToTag           BYTE "|TO=", 0
    szQrAmtTag          BYTE "|AMT=", 0
    szQrCurTag          BYTE "|CUR=PKR", 0
    szQrRowPad          BYTE "     ", 0

    gQrPayloadBuf       BYTE 96 DUP(0)
    gQrRefNum           DWORD 0
    gQrTargetCard       DWORD 0
    gQrAmount           DWORD 0
    gQrNextRefSeq       DWORD 5000

.code

; -----------------------------------------------------------------------------
; Qr_AppendZ / Qr_AppendU32 (Internal String Builders)
; EDI = current write pointer (advanced on return)
; -----------------------------------------------------------------------------
Qr_AppendZ PROC
    push eax
    push esi
    mov esi, edx
QrAzLoop:
    mov al, BYTE PTR [esi]
    cmp al, 0
    je QrAzDone
    mov BYTE PTR [edi], al
    inc esi
    inc edi
    jmp QrAzLoop
QrAzDone:
    mov BYTE PTR [edi], 0
    pop esi
    pop eax
    ret
Qr_AppendZ ENDP

Qr_AppendU32 PROC
    push eax
    push ebx
    push ecx
    push edx
    mov ebx, 10
    xor ecx, ecx
QrAuDiv:
    xor edx, edx
    div ebx
    add dl, '0'
    push edx
    inc ecx
    cmp eax, 0
    jne QrAuDiv
QrAuPop:
    pop eax
    mov BYTE PTR [edi], al
    inc edi
    loop QrAuPop
    mov BYTE PTR [edi], 0
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
Qr_AppendU32 ENDP

; -----------------------------------------------------------------------------
; Qr_BuildPayload
; Builds "ATMQR|REF=QR<seq>|TO=<card>|AMT=<amount>|CUR=PKR" into gQrPayloadBuf.
; Receives: EAX = recipientCard, EBX = amount
; -----------------------------------------------------------------------------
Qr_BuildPayload PROC
    pushad

    inc gQrNextRefSeq
    mov edi, OFFSET gQrPayloadBuf

    mov edx, OFFSET szQrPrefix
    call Qr_AppendZ
    push eax
    mov eax, gQrNextRefSeq
    call Qr_AppendU32
    pop eax

    mov edx, OFFSET szQrToTag
    call Qr_AppendZ
    call Qr_AppendU32                           ; EAX = recipientCard

    mov edx, OFFSET szQrAmtTag
    call Qr_AppendZ
    mov eax, ebx
    call Qr_AppendU32                           ; EBX = amount

    mov edx, OFFSET szQrCurTag
    call Qr_AppendZ

    popad
    ret
Qr_BuildPayload ENDP

; -----------------------------------------------------------------------------
; Qr_RenderAsciiMatrix
; Renders a deterministic 9x18 ASCII QR-style finder/data matrix from payload
; hash using bitwise TEST and SHR operations.
; -----------------------------------------------------------------------------
Qr_RenderAsciiMatrix PROC
    pushad

    mov esi, OFFSET gQrPayloadBuf
    call Hist_ComputeStringHash                 ; EAX = 32-bit payload digest
    mov ebx, eax

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szQrMatrixHdr
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor

    xor ecx, ecx                                ; Row 0..8
QrRowLoop:
    cmp ecx, 9
    jae QrMatrixDone
    mov edx, OFFSET szQrRowPad
    call WriteString

    xor edx, edx                                ; Col 0..8
QrColLoop:
    cmp edx, 9
    jae QrEndRow

    ; Finder borders on corners/edges for authentic QR look
    cmp ecx, 0
    je QrSolid
    cmp ecx, 8
    je QrSolid
    cmp edx, 0
    je QrSolid
    cmp edx, 8
    je QrSolid

    ; Bitwise data cell selection from EBX rotated per cell
    push eax
    mov eax, ebx
    rol ebx, 3
    xor ebx, ecx
    add ebx, edx
    test eax, 1
    pop eax
    jz QrBlank

QrSolid:
    mov al, '#'
    call WriteChar
    call WriteChar
    jmp QrNextCol
QrBlank:
    mov al, ' '
    call WriteChar
    call WriteChar
QrNextCol:
    inc edx
    jmp QrColLoop

QrEndRow:
    call Crlf
    inc ecx
    jmp QrRowLoop

QrMatrixDone:
    mov eax, THEME_NORMAL
    call SetTextColor
    popad
    ret
Qr_RenderAsciiMatrix ENDP

; -----------------------------------------------------------------------------
; Qr_ParseUintAt (Internal)
; Parses decimal uint at ESI until '|' or null. Advances ESI.
; Returns: CF = 0, EAX = value if >= 1 digit parsed; CF = 1 else
; -----------------------------------------------------------------------------
Qr_ParseUintAt PROC
    push ebx
    push ecx
    push edx

    xor eax, eax
    xor ecx, ecx                                ; digit count
    mov ebx, 10
QrPuLoop:
    movzx edx, BYTE PTR [esi]
    cmp dl, '0'
    jb QrPuEnd
    cmp dl, '9'
    ja QrPuEnd
    sub dl, '0'
    push edx
    mul ebx
    pop edx
    jc QrPuFail
    add eax, edx
    jc QrPuFail
    inc ecx
    inc esi
    jmp QrPuLoop

QrPuEnd:
    cmp ecx, 0
    je QrPuFail
    clc
    pop edx
    pop ecx
    pop ebx
    ret

QrPuFail:
    xor eax, eax
    stc
    pop edx
    pop ecx
    pop ebx
    ret
Qr_ParseUintAt ENDP

; -----------------------------------------------------------------------------
; Qr_ParsePayload (Pure Logic)
; Parses "ATMQR|REF=QR<num>|TO=<card>|AMT=<amt>|CUR=PKR" in gQrPayloadBuf.
; Returns: CF = 0 (valid) populating gQrRefNum, gQrTargetCard, gQrAmount; CF = 1 else
; -----------------------------------------------------------------------------
Qr_ParsePayload PROC
    pushad

    mov esi, OFFSET gQrPayloadBuf

    ; 1. Verify prefix "ATMQR|REF=QR"
    mov edi, OFFSET szQrPrefix
QrChkPref:
    mov al, BYTE PTR [edi]
    cmp al, 0
    je QrReadRef
    cmp al, BYTE PTR [esi]
    jne QrParseBad
    inc esi
    inc edi
    jmp QrChkPref

QrReadRef:
    call Qr_ParseUintAt
    jc QrParseBad
    mov gQrRefNum, eax

    ; 2. Expect "|TO="
    mov edi, OFFSET szQrToTag
QrChkTo:
    mov al, BYTE PTR [edi]
    cmp al, 0
    je QrReadTo
    cmp al, BYTE PTR [esi]
    jne QrParseBad
    inc esi
    inc edi
    jmp QrChkTo

QrReadTo:
    call Qr_ParseUintAt
    jc QrParseBad
    mov gQrTargetCard, eax

    ; 3. Expect "|AMT="
    mov edi, OFFSET szQrAmtTag
QrChkAmt:
    mov al, BYTE PTR [edi]
    cmp al, 0
    je QrReadAmt
    cmp al, BYTE PTR [esi]
    jne QrParseBad
    inc esi
    inc edi
    jmp QrChkAmt

QrReadAmt:
    call Qr_ParseUintAt
    jc QrParseBad
    mov gQrAmount, eax

    ; 4. Expect "|CUR=PKR"
    mov edi, OFFSET szQrCurTag
QrChkCur:
    mov al, BYTE PTR [edi]
    cmp al, 0
    je QrChkEnd
    cmp al, BYTE PTR [esi]
    jne QrParseBad
    inc esi
    inc edi
    jmp QrChkCur

QrChkEnd:
    cmp BYTE PTR [esi], 0
    jne QrParseBad

    popad
    clc
    ret

QrParseBad:
    popad
    stc
    ret
Qr_ParsePayload ENDP

; -----------------------------------------------------------------------------
; Qr_ExecutePayment (Pure Logic)
; Atomically executes QR payment from active account -> gQrTargetCard.
; Returns: EAX = STATUS_OK | STATUS_ERR_*, EDX = updated sender balance
; -----------------------------------------------------------------------------
Qr_ExecutePayment PROC
    push ebx
    push ecx
    push esi
    push edi

    mov ecx, gQrAmount
    mov ebx, gQrTargetCard

    call Acct_GetActivePtr
    call Hist_RefreshAccountDailyLimits
    mov edi, esi                                ; EDI = &sender
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne QrExecExit

    cmp ecx, 0
    je QrErrZero
    cmp ecx, gSysConfig.maxSingleTxAmount
    ja QrErrMaxTx
    cmp ebx, (ACCOUNT PTR [edi]).cardNumber
    je QrErrSame

    mov eax, ebx
    call Acct_FindByCardNumber                  ; ESI = &recipient
    jc QrErrNotFnd
    call Eng_CheckAccountUsable
    cmp eax, STATUS_OK
    jne QrExecExit
    call Hist_RefreshAccountDailyLimits

    mov eax, gSysConfig.dailyTransferLimit
    cmp (ACCOUNT PTR [edi]).dailyTransferred, eax
    jae QrErrDaily
    sub eax, (ACCOUNT PTR [edi]).dailyTransferred
    cmp ecx, eax
    ja QrErrDaily

    mov eax, gSysConfig.transferFeeFlat
    mov edx, ecx
    add edx, eax
    jc QrErrMaxTx
    cmp edx, (ACCOUNT PTR [edi]).balance
    ja QrErrInsuff

    mov eax, (ACCOUNT PTR [edi]).balance
    sub eax, edx
    cmp eax, gSysConfig.minAccountBalance
    jb QrErrMinBal

    mov eax, MAX_ACCOUNT_BALANCE
    sub eax, (ACCOUNT PTR [esi]).balance
    cmp ecx, eax
    ja QrErrMaxBal

    ; Atomic Debit / Credit
    push (ACCOUNT PTR [edi]).balance
    push (ACCOUNT PTR [esi]).balance
    sub (ACCOUNT PTR [edi]).balance, edx
    add (ACCOUNT PTR [edi]).dailyTransferred, ecx
    add (ACCOUNT PTR [esi]).balance, ecx

    mov gLastTxAmount, ecx
    mov gLastTxType, TX_TYPE_QR_PAY
    mov gLastTargetCard, ebx
    mov eax, gSysConfig.transferFeeFlat
    mov gLastTxFee, eax

    ; Suspicious evaluation
    push esi
    push ebx
    mov esi, edi
    mov eax, TX_TYPE_QR_PAY
    push ecx
    mov ebx, ecx
    mov ecx, gQrTargetCard
    call Sec_EvaluateSuspiciousTx
    pop ecx
    pop ebx
    pop esi

    pop eax                                     ; recip balBefore
    pop edx                                     ; sender balBefore
    push eax

    push esi
    push edi
    mov eax, gSysConfig.transferFeeFlat
    mov gTxTempFee, eax
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, TX_FLAG_QR
    cmp eax, 0
    je QrNoFeeFlg
    or gTxTempFlags, TX_FLAG_FEE_APPLIED
QrNoFeeFlg:
    cmp gLastSuspiciousWarn, 1
    jne QrNoSuspFlg
    or gTxTempFlags, TX_FLAG_SUSPICIOUS
QrNoSuspFlg:
    mov eax, (ACCOUNT PTR [edi]).balance
    mov esi, ebx
    mov ebx, (ACCOUNT PTR [edi]).cardNumber
    mov edi, edx
    mov edx, ecx
    mov ecx, TX_TYPE_QR_PAY
    call Hist_RecordTransactionEx
    mov gLastTxId, eax
    mov gLastTxCardNumber, ebx
    inc gSessionTxCount

    push eax
    mov edx, eax
    mov eax, ebx
    mov ebx, OP_QR_TX
    mov ecx, STATUS_OK
    mov esi, gLastTxAmount
    call Sec_LogAuditEvent
    pop eax
    pop edi
    pop esi

    ; Recipient record
    pop eax                                     ; recip balBefore
    push edi
    mov gTxTempFee, 0
    mov gTxTempStatus, TX_STAT_SUCCESS
    mov gTxTempFlags, TX_FLAG_QR
    mov edx, gLastTxAmount
    mov ebx, (ACCOUNT PTR [esi]).cardNumber
    mov ecx, TX_TYPE_QR_RECV
    push (ACCOUNT PTR [edi]).cardNumber
    mov edi, eax
    mov eax, (ACCOUNT PTR [esi]).balance
    pop esi
    call Hist_RecordTransactionEx
    pop edi

    mov edx, (ACCOUNT PTR [edi]).balance
    mov eax, STATUS_OK
    jmp QrExecExit

QrErrZero:
    mov eax, STATUS_ERR_ZERO
    jmp QrExecExit
QrErrMaxTx:
    mov eax, STATUS_ERR_MAX_TX
    jmp QrExecExit
QrErrSame:
    mov eax, STATUS_ERR_SAME_ACCT
    jmp QrExecExit
QrErrNotFnd:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp QrExecExit
QrErrDaily:
    mov eax, STATUS_ERR_DAILY_TF_LIMIT
    jmp QrExecExit
QrErrInsuff:
    mov eax, STATUS_ERR_INSUFFICIENT
    jmp QrExecExit
QrErrMinBal:
    mov eax, STATUS_ERR_MIN_BAL
    jmp QrExecExit
QrErrMaxBal:
    mov eax, STATUS_ERR_MAX_BAL

QrExecExit:
    mov edx, (ACCOUNT PTR [edi]).balance
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
Qr_ExecutePayment ENDP

; -----------------------------------------------------------------------------
; Qr_UI_Menu
; Interactive QR Simulation Menu.
; -----------------------------------------------------------------------------
Qr_UI_Menu PROC
    pushad

QrMenuLoop:
    call UI_ClearAndBanner
    call UI_DrawSessionBar

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szQrHdr
    call WriteString
    call Crlf
    mov eax, THEME_BORDER
    call SetTextColor
    mov edx, OFFSET szLineSingle
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szQrSimNote
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szQrOpt1
    call WriteString
    call Crlf
    mov edx, OFFSET szQrOpt2
    call WriteString
    call Crlf
    mov eax, THEME_MUTED
    call SetTextColor
    mov edx, OFFSET szQrOpt0
    call WriteString
    call Crlf
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptQrOpt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc QrMenuInv
    cmp eax, 0
    je QrMenuDone
    cmp eax, 1
    je DoGenQr
    cmp eax, 2
    je DoPayQr

QrMenuInv:
    mov eax, THEME_ERROR
    call SetTextColor
    mov edx, OFFSET szErrInvalidChoice
    call WriteString
    call Crlf
    call UI_Pause
    jmp QrMenuLoop

DoGenQr:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptQrAmt
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadSafeUint
    jc QrBadInput
    cmp eax, 0
    je QrGenZero
    cmp eax, gSysConfig.maxSingleTxAmount
    ja QrGenMax

    mov ebx, eax
    call Acct_GetActivePtr
    mov eax, (ACCOUNT PTR [esi]).cardNumber
    call Qr_BuildPayload

    call UI_AnimateProcessing
    call Crlf
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szQrPayloadHdr
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET gQrPayloadBuf
    call WriteString
    call Crlf

    call Qr_RenderAsciiMatrix
    call UI_Pause
    jmp QrMenuLoop

DoPayQr:
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptQrPayload
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET gQrPayloadBuf
    mov ecx, SIZEOF gQrPayloadBuf
    call Val_ReadStringLine
    jc QrInvalidPayload

    call Qr_ParsePayload
    jc QrInvalidPayload

    mov eax, gQrTargetCard
    call Acct_FindByCardNumber
    jc QrPayNotFound

    call Crlf
    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szQrVerifyHdr
    call WriteString
    call Crlf

    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    mov edx, OFFSET szQrRefLbl
    call WriteString
    mov eax, gQrRefNum
    call WriteDec
    call Crlf

    mov edx, OFFSET szQrRecipLbl
    call WriteString
    mov eax, gQrTargetCard
    call WriteDec
    mov al, ' '
    call WriteChar
    mov al, '('
    call WriteChar
    lea edx, (ACCOUNT PTR [esi]).holderName
    call WriteString
    mov al, ')'
    call WriteChar
    call Crlf

    mov edx, OFFSET szQrAmtLbl
    call WriteString
    mov eax, gQrAmount
    call WriteDec
    call Crlf

    mov edx, OFFSET szQrFeeLbl
    call WriteString
    mov eax, gSysConfig.transferFeeFlat
    call WriteDec
    call Crlf

    mov eax, THEME_TITLE
    call SetTextColor
    mov edx, OFFSET szPromptConfirmTx
    call WriteString
    mov eax, THEME_HIGHLIGHT
    call SetTextColor
    call Val_ReadConfirmYN
    jc QrPayCancelled
    cmp eax, 1
    jne QrPayCancelled

    call Qr_ExecutePayment
    cmp eax, STATUS_OK
    jne QrPayErr

    push edx
    call UI_AnimateProcessing
    mov eax, THEME_SUCCESS
    call SetTextColor
    mov edx, OFFSET szQrOkPay
    call WriteString
    pop eax
    call WriteDec
    call Crlf
    call UI_ShowSuspiciousWarningIfNeeded
    call UI_PrintLastReceipt
    call UI_Pause
    jmp QrMenuLoop

QrGenZero:
    mov eax, STATUS_ERR_ZERO
    jmp QrPayErr
QrGenMax:
    mov eax, STATUS_ERR_MAX_TX
    jmp QrPayErr
QrBadInput:
    mov eax, 99
    jmp QrPayErr
QrInvalidPayload:
    mov eax, STATUS_ERR_QR_INVALID
    jmp QrPayErr
QrPayNotFound:
    mov eax, STATUS_ERR_ACCT_NOT_FND
    jmp QrPayErr
QrPayCancelled:
    mov eax, STATUS_ERR_CANCELLED
QrPayErr:
    call UI_ShowEngineError
    call UI_Pause
    jmp QrMenuLoop

QrMenuDone:
    popad
    ret
Qr_UI_Menu ENDP
