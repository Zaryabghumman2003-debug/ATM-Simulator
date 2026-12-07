; =============================================================================
; File:        src/validator.asm
; Module:      M3 - Crash-Proof Input Parser, Timeout Monitor & Validation Shield
; Description: Implements strict ASCII-to-32-bit unsigned integer parsing using
;              register operations and processor flags (CF, ZF), trimmed string
;              input, Y/N confirmation, and non-flushing console key reading
;              with GetTickCount session inactivity timeout monitoring.
; =============================================================================

.data
    valInputBuf             BYTE    128 DUP(0)
    gConsoleModeFlags       DWORD   0
    gIsInteractiveConsole   DWORD   1           ; 1 = Live Console, 0 = Piped Stdin
    gStdinHandle            HANDLE  0
    gKeyRecord              INPUT_RECORD <>
    gEventsRead             DWORD   0
    gEventCount             DWORD   0

    ; Session inactivity timeout tracking (GetTickCount milliseconds)
    gSessionActive          DWORD   0
    gSessionTimedOut        DWORD   0
    gLastActivityTick       DWORD   0
    gInputWasCancel         DWORD   0           ; 1 if user typed 'c'/'C' to cancel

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
    INVOKE GetTickCount
    mov gLastActivityTick, eax
    pop eax
    ret
Val_DetectConsoleMode ENDP

; -----------------------------------------------------------------------------
; Val_TouchActivity
; Records current GetTickCount as last user interaction timestamp.
; Preserves: All registers
; -----------------------------------------------------------------------------
Val_TouchActivity PROC
    push eax
    push ecx
    push edx
    INVOKE GetTickCount
    mov gLastActivityTick, eax
    pop edx
    pop ecx
    pop eax
    ret
Val_TouchActivity ENDP

; -----------------------------------------------------------------------------
; Val_CheckSessionTimeout
; Checks whether an active interactive session exceeded configured timeout.
; Returns: CF = 1 if timed out (gSessionTimedOut = 1), CF = 0 otherwise.
; Preserves: All registers
; -----------------------------------------------------------------------------
Val_CheckSessionTimeout PROC
    push eax
    push ebx
    push ecx
    push edx

    cmp gSessionActive, 1
    jne NotTimedOut
    cmp gIsInteractiveConsole, 1
    jne NotTimedOut

    ; Note: gSysConfig is defined in history_store.asm
    mov eax, gSysConfig.sessionTimeoutSec
    cmp eax, 0
    je NotTimedOut

    ; Convert timeout seconds -> milliseconds (EAX = sec * 1000)
    mov ebx, 1000
    mul ebx
    mov ebx, eax                                ; EBX = timeout threshold ms

    INVOKE GetTickCount
    sub eax, gLastActivityTick                  ; Unsigned wrap-safe elapsed ms
    cmp eax, ebx
    jb NotTimedOut

    mov gSessionTimedOut, 1
    stc
    jmp TimeoutChkDone

NotTimedOut:
    clc

TimeoutChkDone:
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
Val_CheckSessionTimeout ENDP

; -----------------------------------------------------------------------------
; Val_ReadKeyNoFlush
; Reads a single key-down ASCII character from the console input queue WITHOUT
; calling FlushConsoleInputBuffer. Polls with inactivity timeout when active.
;
; Receives: Nothing
; Returns:  If success: CF = 0, AL = ASCII character (non-zero)
;           If timeout: CF = 1, EAX = 0 (gSessionTimedOut = 1)
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Val_ReadKeyNoFlush PROC
    push ebx
    push ecx
    push edx

WaitNextEvent:
    ; Check session inactivity timeout if session is active
    cmp gSessionActive, 1
    jne ReadDirectly
    cmp gIsInteractiveConsole, 1
    jne ReadDirectly

PollLoop:
    call Val_CheckSessionTimeout
    jc KeyTimeout

    INVOKE GetNumberOfConsoleInputEvents, gStdinHandle, ADDR gEventCount
    cmp eax, 0
    je ReadDirectly
    cmp gEventCount, 0
    ja ReadDirectly

    INVOKE Sleep, 35
    jmp PollLoop

ReadDirectly:
    INVOKE ReadConsoleInput, gStdinHandle, ADDR gKeyRecord, 1, ADDR gEventsRead
    cmp eax, 0
    je KeyReadErr
    cmp gKeyRecord.EventType, KEY_EVENT
    jne WaitNextEvent
    cmp gKeyRecord.Event.bKeyDown, 0
    je WaitNextEvent

    movzx eax, gKeyRecord.Event.uChar.AsciiChar
    cmp al, 0                                   ; Ignore pure modifier keys
    je WaitNextEvent

    call Val_TouchActivity
    clc
    jmp KeyDone

KeyReadErr:
    mov eax, 0Dh                                ; Fallback Enter on handle close
    clc
    jmp KeyDone

KeyTimeout:
    xor eax, eax
    stc

KeyDone:
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadKeyNoFlush ENDP

; -----------------------------------------------------------------------------
; Val_ReadLineWithTimeout
; Reads a console line using ReadString while checking session timeout first.
; In interactive mode when session active, waits for first char via GetNumberOfConsoleInputEvents.
; Receives: EDX = buffer, ECX = max chars
; Returns:  EAX = chars read, CF = 1 on timeout (gSessionTimedOut=1), CF = 0 ok
; -----------------------------------------------------------------------------
Val_ReadLineWithTimeout PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    cmp gSessionActive, 1
    jne DoReadStr
    cmp gIsInteractiveConsole, 1
    jne DoReadStr

    mov esi, edx                                ; ESI = destination buffer
    mov ebx, ecx                                ; EBX = max chars
    xor edi, edi                                ; EDI = current char count

IntLineLoop:
    call Val_ReadKeyNoFlush                     ; Polls timeout every 35ms
    jc LineTimeout

    cmp al, 0Dh                                 ; ENTER finishes line
    je IntLineEnter
    cmp al, 08h                                 ; BACKSPACE erases last char
    je IntLineBksp
    cmp al, 20h                                 ; Ignore other control chars
    jb IntLineLoop
    cmp edi, ebx
    jae IntLineLoop

    mov BYTE PTR [esi + edi], al
    inc edi
    call WriteChar
    jmp IntLineLoop

IntLineBksp:
    cmp edi, 0
    je IntLineLoop
    dec edi
    mov al, 08h
    call WriteChar
    mov al, ' '
    call WriteChar
    mov al, 08h
    call WriteChar
    jmp IntLineLoop

IntLineEnter:
    call Crlf
    mov BYTE PTR [esi + edi], 0
    mov eax, edi
    clc
    jmp LineExit

DoReadStr:
    call ReadString                             ; EAX = character count read
    call Val_TouchActivity
    clc
    jmp LineExit

LineTimeout:
    mov BYTE PTR [esi], 0
    xor eax, eax
    stc

LineExit:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadLineWithTimeout ENDP

; -----------------------------------------------------------------------------
; Val_ParseUintFromBuf
; Parses ASCII decimal uint from buffer at ESI with strict overflow checking.
; Receives: ESI = Pointer to null-terminated ASCII buffer
; Returns:  CF = 0, EAX = parsed uint if valid; CF = 1, EAX = 0 if invalid
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Val_ParseUintFromBuf PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov gInputWasCancel, 0

    ; 1. Skip leading whitespace (' ' or TAB)
SkipLeadWs:
    mov al, BYTE PTR [esi]
    cmp al, ' '
    je NextLeadWs
    cmp al, 09h
    je NextLeadWs
    jmp CheckCancelChar
NextLeadWs:
    inc esi
    jmp SkipLeadWs

CheckCancelChar:
    mov al, BYTE PTR [esi]
    cmp al, 'c'
    je MarkCancelMaybe
    cmp al, 'C'
    je MarkCancelMaybe
    jmp CheckFirstChar
MarkCancelMaybe:
    cmp BYTE PTR [esi + 1], 0
    je SetCancelFlag
    cmp BYTE PTR [esi + 1], ' '
    je SetCancelFlag
    jmp CheckFirstChar
SetCancelFlag:
    mov gInputWasCancel, 1
    jmp ParseInvalid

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
Val_ParseUintFromBuf ENDP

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
    push ecx
    push edx
    push esi

    mov gInputWasCancel, 0
    mov BYTE PTR [valInputBuf], 0

    mov edx, OFFSET valInputBuf
    mov ecx, (SIZEOF valInputBuf - 1)
    call Val_ReadLineWithTimeout
    jc ReadSafeErr
    cmp eax, 0
    je ReadSafeErr

    mov esi, OFFSET valInputBuf
    call Val_ParseUintFromBuf
    jmp ReadSafeDone

ReadSafeErr:
    xor eax, eax
    stc

ReadSafeDone:
    pop esi
    pop edx
    pop ecx
    ret
Val_ReadSafeUint ENDP

; -----------------------------------------------------------------------------
; Val_ReadStringLine
; Reads a trimmed non-empty ASCII string into caller buffer.
;
; Receives: EDX = Destination buffer pointer
;           ECX = Max capacity (including null terminator)
; Returns:  If valid: CF = 0, EAX = Trimmed string length
;           If empty/invalid/timeout: CF = 1, EAX = 0
; Preserves: EBX, ECX, EDX, ESI, EDI
; -----------------------------------------------------------------------------
Val_ReadStringLine PROC
    push ebx
    push ecx
    push edx
    push esi
    push edi

    mov BYTE PTR [valInputBuf], 0
    push edx
    push ecx
    mov edx, OFFSET valInputBuf
    mov ecx, (SIZEOF valInputBuf - 1)
    call Val_ReadLineWithTimeout
    pop ecx
    pop edi                                     ; EDI = dest buffer
    jc StrInvalid

    mov esi, OFFSET valInputBuf
StrSkipLead:
    mov al, BYTE PTR [esi]
    cmp al, ' '
    je StrNextLead
    cmp al, 09h
    je StrNextLead
    jmp StrFindEnd
StrNextLead:
    inc esi
    jmp StrSkipLead

StrFindEnd:
    cmp BYTE PTR [esi], 0
    je StrInvalid

    ; Copy up to (ECX - 1) chars into EDI
    dec ecx                                     ; Max copyable chars
    xor ebx, ebx                                ; EBX = length copied
StrCopyLoop:
    cmp ebx, ecx
    jae StrTrimTrail
    mov al, BYTE PTR [esi]
    cmp al, 0
    je StrTrimTrail
    cmp al, 0Dh
    je StrTrimTrail
    cmp al, 0Ah
    je StrTrimTrail
    mov BYTE PTR [edi + ebx], al
    inc esi
    inc ebx
    jmp StrCopyLoop

StrTrimTrail:
    cmp ebx, 0
    je StrInvalid
    mov al, BYTE PTR [edi + ebx - 1]
    cmp al, ' '
    je StrDropLast
    cmp al, 09h
    je StrDropLast
    jmp StrTerminate
StrDropLast:
    dec ebx
    jmp StrTrimTrail

StrTerminate:
    mov BYTE PTR [edi + ebx], 0
    mov eax, ebx
    clc
    jmp StrDone

StrInvalid:
    mov BYTE PTR [edi], 0
    xor eax, eax
    stc

StrDone:
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadStringLine ENDP

; -----------------------------------------------------------------------------
; Val_ReadConfirmYN
; Reads Y/N confirmation line.
; Returns: CF = 0, EAX = 1 (Yes) or 0 (No); CF = 1 if invalid/timeout
; Preserves: EBX, ECX, EDX, ESI
; -----------------------------------------------------------------------------
Val_ReadConfirmYN PROC
    push ebx
    push ecx
    push edx
    push esi

    mov BYTE PTR [valInputBuf], 0
    mov edx, OFFSET valInputBuf
    mov ecx, (SIZEOF valInputBuf - 1)
    call Val_ReadLineWithTimeout
    jc YnInvalid
    cmp eax, 0
    je YnInvalid

    mov esi, OFFSET valInputBuf
YnSkipWs:
    mov al, BYTE PTR [esi]
    cmp al, ' '
    je YnNextWs
    cmp al, 09h
    je YnNextWs
    jmp YnCheckChar
YnNextWs:
    inc esi
    jmp YnSkipWs

YnCheckChar:
    mov al, BYTE PTR [esi]
    cmp al, 'y'
    je YnYes
    cmp al, 'Y'
    je YnYes
    cmp al, '1'
    je YnYes
    cmp al, 'n'
    je YnNo
    cmp al, 'N'
    je YnNo
    cmp al, '0'
    je YnNo
    jmp YnInvalid

YnYes:
    mov eax, 1
    clc
    jmp YnDone
YnNo:
    xor eax, eax
    clc
    jmp YnDone
YnInvalid:
    xor eax, eax
    stc
YnDone:
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret
Val_ReadConfirmYN ENDP
