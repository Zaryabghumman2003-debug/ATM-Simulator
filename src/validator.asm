; =============================================================================
; File:        src/validator.asm
; Module:      M3 - Crash-Proof Input Parser & Carry-Flag Validation Shield
; Description: Implements strict ASCII-to-32-bit unsigned integer parsing using
;              register operations and processor flags (CF, ZF). Rejects empty
;              lines, alphabetic/special characters (e.g., "abc", "12abc",
;              "-50"), and 32-bit arithmetic overflows (> 4,294,967,295).
; =============================================================================

.data
    valInputBuf             BYTE    64 DUP(0)
    gConsoleModeFlags       DWORD   0
    gIsInteractiveConsole   DWORD   1           ; 1 = Live Console, 0 = Piped Stdin
    gStdinHandle            HANDLE  0
    gKeyRecord              INPUT_RECORD <>
    gEventsRead             DWORD   0

.code

; -----------------------------------------------------------------------------
; Val_DetectConsoleMode
; Detects whether standard input is an interactive Windows console or a
; redirected test stream so both live masked input and scripted tests work.
; -----------------------------------------------------------------------------
Val_DetectConsoleMode PROC
    push eax

    INVOKE GetStdHandle, STD_INPUT_HANDLE
    mov gStdinHandle, eax
    INVOKE GetConsoleMode, eax, ADDR gConsoleModeFlags
    cmp eax, 0
    je NonInteractive
    mov gIsInteractiveConsole, 1
    jmp DetectDone

NonInteractive:
    mov gIsInteractiveConsole, 0

DetectDone:
    pop eax
    ret
Val_DetectConsoleMode ENDP

; -----------------------------------------------------------------------------
; Val_ReadKeyNoFlush
; Reads a single key-down ASCII character from the console input queue WITHOUT
; calling FlushConsoleInputBuffer (avoiding Irvine32 ReadChar's dropped-key
; issue during fast typing on the 4-digit PIN pad).
;
; Receives: Nothing
; Returns:  AL = ASCII character of key pressed (non-zero)
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Val_ReadKeyNoFlush PROC
    push ebx
    push ecx
    push edx

WaitNextEvent:
    INVOKE ReadConsoleInput, gStdinHandle, ADDR gKeyRecord, 1, ADDR gEventsRead
    cmp eax, 0
    je KeyReadErr
    cmp gKeyRecord.EventType, KEY_EVENT
    jne WaitNextEvent
    cmp gKeyRecord.Event.bKeyDown, 0
    je WaitNextEvent

    movzx eax, gKeyRecord.Event.uChar.AsciiChar
    cmp al, 0                                   ; Ignore pure modifier keys (Shift/Ctrl/Arrows)
    je WaitNextEvent
    jmp KeyDone

KeyReadErr:
    mov eax, 0Dh                                ; Fallback Enter on handle close

KeyDone:
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadKeyNoFlush ENDP

; -----------------------------------------------------------------------------
; Val_ReadSafeUint
; Reads a line from standard input and converts it into an unsigned 32-bit
; integer with strict character and overflow checking.
;
; Receives: Nothing
; Returns:  If valid:   Carry Flag = 0 (NC), EAX = Parsed 32-bit unsigned value
;           If invalid: Carry Flag = 1 (CY), EAX = 0
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Val_ReadSafeUint PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    ; Clear first byte before reading
    mov BYTE PTR [valInputBuf], 0

    mov edx, OFFSET valInputBuf
    mov ecx, (SIZEOF valInputBuf - 1)
    call ReadString                             ; EAX = character count read
    cmp eax, 0
    je ParseInvalid                             ; Empty input or EOF

    mov esi, OFFSET valInputBuf

    ; 1. Skip leading whitespace (' ' or TAB)
SkipLeadWs:
    mov al, BYTE PTR [esi]
    cmp al, ' '
    je NextLeadWs
    cmp al, 09h
    je NextLeadWs
    jmp CheckFirstChar
NextLeadWs:
    inc esi
    jmp SkipLeadWs

CheckFirstChar:
    ; Must have at least one decimal digit ('0'..'9')
    mov al, BYTE PTR [esi]
    cmp al, 0
    je ParseInvalid
    cmp al, '0'
    jb ParseInvalid
    cmp al, '9'
    ja ParseInvalid

    xor edi, edi                                ; EDI = 32-bit accumulator
    mov ebx, 10                                 ; Base-10 multiplier

DigitLoop:
    movzx ecx, BYTE PTR [esi]
    cmp cl, '0'
    jb CheckTrailingWs
    cmp cl, '9'
    ja CheckTrailingWs

    sub cl, '0'                                 ; Convert ASCII -> 0..9

    ; Multiply accumulator by 10 and check EDX for 32-bit overflow
    mov eax, edi
    mul ebx                                     ; EDX:EAX = EDI * 10
    cmp edx, 0
    jne ParseInvalid                            ; Overflow beyond 32 bits!

    ; Add new digit and check Carry Flag (CF) for wraparound
    add eax, ecx
    jc ParseInvalid                             ; Unsigned 32-bit carry overflow!

    mov edi, eax
    inc esi
    jmp DigitLoop

CheckTrailingWs:
    ; Allow trailing spaces or CR/LF, but reject any trailing letters/symbols
    mov al, BYTE PTR [esi]
    cmp al, 0
    je ParseSuccess
    cmp al, ' '
    je NextTrailWs
    cmp al, 09h
    je NextTrailWs
    cmp al, 0Dh
    je NextTrailWs
    cmp al, 0Ah
    je NextTrailWs
    jmp ParseInvalid                            ; Rejected e.g. "123abc" or "12.5"

NextTrailWs:
    inc esi
    jmp CheckTrailingWs

ParseSuccess:
    mov eax, edi
    clc                                         ; CF = 0 -> Valid integer in EAX
    jmp ParseExit

ParseInvalid:
    xor eax, eax
    stc                                         ; CF = 1 -> Invalid or overflow input

ParseExit:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadSafeUint ENDP
