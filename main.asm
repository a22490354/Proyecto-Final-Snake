
option casemap:none

EXTERN GetStdHandle:PROC, SetConsoleCursorPosition:PROC, SetConsoleCursorInfo:PROC
EXTERN WriteConsoleA:PROC, Sleep:PROC, GetTickCount:PROC, ExitProcess:PROC
EXTERN CreateFileA:PROC, ReadFile:PROC, WriteFile:PROC, CloseHandle:PROC
EXTERN GetCommState:PROC, SetCommState:PROC, SetCommTimeouts:PROC
EXTERN GetAsyncKeyState:PROC

W       EQU 40                  ; ancho del area de juego
H       EQU 20                  ; alto del area de juego
ROWW    EQU W+2                 ; ancho de fila con muros
GRIDSZ  EQU (H+3)*ROWW
MASKLEN EQU 1023                ; buffer circular de 1024 posiciones
START_X EQU 10
START_Y EQU 12
DELAY   EQU 120                 ; ms por cuadro

; ---- Macros ----
DEFSTR MACRO nombre, texto      ; cadena + constante con su longitud
    nombre db texto
    nombre&_len EQU $ - nombre
ENDM

PRINTAT MACRO x, y, s           ; imprime una cadena DEFSTR en (x, y)
    mov  ecx, x
    mov  edx, y
    lea  r8, s
    mov  r9d, s&_len
    call PrintStr
ENDM

.data
hOut     dq 0
hCom     dq 0
hFile    dq 0
szPort   db "\\.\COM5", 0
szFile   db "highscore.txt", 0

grid     db GRIDSZ dup(0)       ; 0 vacio, 1 serpiente, 2 comida
bodyX    db 1024 dup(0)         ; buffer circular con el cuerpo
bodyY    db 1024 dup(0)
headI    dd 0
tailI    dd 0
dir      dd 1                   ; direccion de inicio
score    dd 0
hiScore  dd 0
seed     dd 0
gameOver dd 0
dxTab    dd 0, 1, 0, -1
dyTab    dd -1, 0, 1, 0

charBuf  db 0
txByte   db 0
rxByte   db 0
         ALIGN 4
nBytes   dd 0
numBuf   db 5 dup('0')
         ALIGN 8
dcb      db 28 dup(0)
timeouts dd 0FFFFFFFFh, 0, 0, 0, 50 ; ReadFile 
cursor   dd 1, 0                    ; cursor invisible

wallLine db ROWW dup('#')
wallLine_len EQU ROWW
midLine  db '#', W dup(' '), '#'
msgClear db 60 dup(' ')
msgClear_len EQU 60
DEFSTR msgScore,    "Puntaje:        Record: "
DEFSTR msgGameOver, "GAME OVER - presiona un boton para jugar / ESC para salir"
DEFSTR msgNoArd,    "No se encontro el Arduino - revisa szPort en main.asm"

.code
; =============================================================================
main PROC
    sub  rsp, 28h
    mov  ecx, -11                       ; STD_OUTPUT_HANDLE
    call GetStdHandle
    mov  hOut, rax
    mov  rcx, rax
    lea  rdx, cursor
    call SetConsoleCursorInfo
    call GetTickCount
    mov  seed, eax
    call LoadScore
    call OpenSerial
    test eax, eax
    jnz  new_game
    PRINTAT 0, 0, msgNoArd
    jmp  salir

new_game:
    call InitGame
game_loop:
    mov  ecx, 1Bh                       ; ESC
    call GetAsyncKeyState
    test ax, 8000h
    jnz  salir
    call SerialRead
    cmp  al, 'L'
    jne  chk_r
    add  dir, 3                         ; girar izquierda: (dir + 3) AND 3
    and  dir, 3
chk_r:
    cmp  al, 'R'
    jne  mover
    inc  dir                            ; girar derecha: (dir + 1) AND 3
    and  dir, 3
mover:
    call StepGame
    cmp  gameOver, 0
    jne  fin_juego
    mov  ecx, DELAY
    call Sleep
    jmp  game_loop

fin_juego:
    mov  cl, 'G'
    call SerialSend
    mov  eax, score
    cmp  eax, hiScore
    jbe  sin_record
    mov  hiScore, eax
    call SaveScore
    call DrawScore
sin_record:
    PRINTAT 0, H+3, msgGameOver
    mov  ecx, 800                       ; pausa y descartar botones viejos
    call Sleep
vaciar:
    call SerialRead
    test eax, eax
    jnz  vaciar
esperar:
    mov  ecx, 50
    call Sleep
    mov  ecx, 1Bh
    call GetAsyncKeyState
    test ax, 8000h
    jnz  salir
    call SerialRead
    test eax, eax                       ; cualquier boton = otra partida
    jnz  new_game
    jmp  esperar

salir:
    mov  cl, 'P'                        ; apagar LED
    call SerialSend
    xor  ecx, ecx
    mov  edx, H+5
    call GotoXY
    xor  ecx, ecx
    call ExitProcess
main ENDP

; ---- Consola ----------------------------------------------------------------
GotoXY PROC                             ; ECX = x, EDX = y
    sub  rsp, 28h
    shl  edx, 16                        ; COORD = (y << 16) | x
    movzx ecx, cx
    or   edx, ecx
    mov  rcx, hOut
    call SetConsoleCursorPosition
    add  rsp, 28h
    ret
GotoXY ENDP

PrintStr PROC                           ; ECX = x, EDX = y, R8 = texto, R9D = largo
    push rbx
    push rsi
    sub  rsp, 28h                       ; 8 + 16 + 28h = 40h
    mov  rsi, r8
    mov  ebx, r9d
    call GotoXY
    mov  rcx, hOut
    mov  rdx, rsi
    mov  r8d, ebx
    lea  r9, nBytes
    mov  qword ptr [rsp+20h], 0         ; 5o argumento
    call WriteConsoleA
    add  rsp, 28h
    pop  rsi
    pop  rbx
    ret
PrintStr ENDP

PutChar PROC                            ; ECX = x, EDX = y, R8B = caracter
    mov  charBuf, r8b
    lea  r8, charBuf
    mov  r9d, 1
    jmp  PrintStr                       ; llamada de cola
PutChar ENDP

NumTo5 PROC                             ; EAX -> numBuf con 5 digitos
    lea  r8, numBuf+4
    mov  ecx, 10
    mov  r9d, 5
nt_loop:
    xor  edx, edx
    div  ecx                            ; EAX = EAX/10, EDX = residuo
    add  dl, '0'
    mov  [r8], dl
    dec  r8
    dec  r9d
    jnz  nt_loop
    ret
NumTo5 ENDP

PrintNum PROC                           ; ECX = x, EDX = y, R8D = numero
    mov  r10d, ecx
    mov  r11d, edx
    mov  eax, r8d
    call NumTo5
    mov  ecx, r10d
    mov  edx, r11d
    lea  r8, numBuf
    mov  r9d, 5
    jmp  PrintStr
PrintNum ENDP

DrawScore PROC
    sub  rsp, 28h
    mov  ecx, 9
    xor  edx, edx
    mov  r8d, score
    call PrintNum
    mov  ecx, msgScore_len
    xor  edx, edx
    mov  r8d, hiScore
    call PrintNum
    add  rsp, 28h
    ret
DrawScore ENDP

; ---- Puerto serial ----------------------------------------------------------
OpenSerial PROC                         ; EAX = 1 conectado, 0 error
    push rbx
    sub  rsp, 40h                       ; 8 + 8 + 40h = 50h (7 argumentos)
    lea  rcx, szPort
    mov  edx, 0C0000000h                ; GENERIC_READ | GENERIC_WRITE
    xor  r8d, r8d
    xor  r9d, r9d
    mov  qword ptr [rsp+20h], 3         ; OPEN_EXISTING
    mov  qword ptr [rsp+28h], 0
    mov  qword ptr [rsp+30h], 0
    call CreateFileA
    cmp  rax, -1
    je   os_fail
    mov  hCom, rax

    lea  rdx, dcb                       ; 9600 baudios, 8 bits, sin paridad, 1 stop
    mov  dword ptr [rdx], 28            ; DCBlength
    mov  rcx, hCom
    call GetCommState
    lea  rdx, dcb
    mov  dword ptr [rdx+4], 9600        ; BaudRate
    mov  dword ptr [rdx+8], 1011h       ; fBinary, DTR y RTS activos
    mov  byte ptr [rdx+18], 8           ; ByteSize
    mov  word ptr [rdx+19], 0           ; Parity = 0, StopBits = 0
    mov  rcx, hCom
    call SetCommState
    mov  rcx, hCom
    lea  rdx, timeouts
    call SetCommTimeouts

    mov  ecx, 2000                      ; el Arduino se reinicia al abrir el puerto
    call Sleep
    mov  ebx, 20                        ; handshake: mandar 'H' hasta recibir 'K'
os_try:
    mov  cl, 'H'
    call SerialSend
    mov  ecx, 100
    call Sleep
    call SerialRead
    cmp  al, 'K'
    je   os_ok
    dec  ebx
    jnz  os_try
os_fail:
    xor  eax, eax
    jmp  os_done
os_ok:
    mov  eax, 1
os_done:
    add  rsp, 40h
    pop  rbx
    ret
OpenSerial ENDP

SerialSend PROC                         ; CL = byte a enviar
    sub  rsp, 38h
    mov  txByte, cl
    mov  rcx, hCom
    lea  rdx, txByte
    mov  r8d, 1
    lea  r9, nBytes
    mov  qword ptr [rsp+20h], 0
    call WriteFile
    add  rsp, 38h
    ret
SerialSend ENDP

SerialRead PROC                         ; EAX = byte recibido o 0 (no bloquea)
    sub  rsp, 38h
    mov  nBytes, 0
    mov  rcx, hCom
    lea  rdx, rxByte
    mov  r8d, 1
    lea  r9, nBytes
    mov  qword ptr [rsp+20h], 0
    call ReadFile
    xor  eax, eax
    cmp  nBytes, 0
    je   sr_done
    movzx eax, rxByte
sr_done:
    add  rsp, 38h
    ret
SerialRead ENDP

; ---- Archivo de record (5 digitos) ------------------------------------------
LoadScore PROC
    sub  rsp, 38h
    lea  rcx, szFile
    mov  edx, 80000000h                 ; GENERIC_READ
    mov  r8d, 1                         ; FILE_SHARE_READ
    xor  r9d, r9d
    mov  qword ptr [rsp+20h], 3         ; OPEN_EXISTING
    mov  qword ptr [rsp+28h], 80h       ; FILE_ATTRIBUTE_NORMAL
    mov  qword ptr [rsp+30h], 0
    call CreateFileA
    cmp  rax, -1
    je   ls_done                        ; no existe: record = 0
    mov  hFile, rax
    mov  rcx, rax
    lea  rdx, numBuf
    mov  r8d, 5
    lea  r9, nBytes
    mov  qword ptr [rsp+20h], 0
    call ReadFile
    mov  rcx, hFile
    call CloseHandle
    lea  r8, numBuf                     ; texto -> numero: n = n*10 + digito
    xor  eax, eax
    xor  ecx, ecx
ls_loop:
    imul eax, eax, 10
    movzx edx, byte ptr [r8+rcx]
    sub  edx, '0'
    add  eax, edx
    inc  ecx
    cmp  ecx, 5
    jb   ls_loop
    mov  hiScore, eax
ls_done:
    add  rsp, 38h
    ret
LoadScore ENDP

SaveScore PROC
    sub  rsp, 38h
    lea  rcx, szFile
    mov  edx, 40000000h                 ; GENERIC_WRITE
    xor  r8d, r8d
    xor  r9d, r9d
    mov  qword ptr [rsp+20h], 2         ; CREATE_ALWAYS
    mov  qword ptr [rsp+28h], 80h
    mov  qword ptr [rsp+30h], 0
    call CreateFileA
    cmp  rax, -1
    je   sv_done
    mov  hFile, rax
    mov  eax, hiScore
    call NumTo5
    mov  rcx, hFile
    lea  rdx, numBuf
    mov  r8d, 5
    lea  r9, nBytes
    mov  qword ptr [rsp+20h], 0
    call WriteFile
    mov  rcx, hFile
    call CloseHandle
sv_done:
    add  rsp, 38h
    ret
SaveScore ENDP

; ---- Juego ------------------------------------------------------------------
Rand PROC                               ; ECX = n -> EAX en [0, n)
    mov  eax, seed
    imul eax, eax, 1103515245
    add  eax, 12345
    mov  seed, eax
    shr  eax, 16
    xor  edx, edx
    div  ecx
    mov  eax, edx
    ret
Rand ENDP

SpawnFood PROC                          ; comida '*' en una celda vacia
    push rbx
    push rsi
    sub  rsp, 28h
sf_try:
    mov  ecx, W
    call Rand
    lea  ebx, [rax+1]                   ; x en 1..W
    mov  ecx, H
    call Rand
    lea  esi, [rax+2]                   ; y en 2..H+1
    imul eax, esi, ROWW                 ; indice = y*ROWW + x
    add  eax, ebx
    lea  rdx, grid
    cmp  byte ptr [rdx+rax], 0
    jne  sf_try
    mov  byte ptr [rdx+rax], 2
    mov  ecx, ebx
    mov  edx, esi
    mov  r8d, '*'
    call PutChar
    add  rsp, 28h
    pop  rsi
    pop  rbx
    ret
SpawnFood ENDP

InitGame PROC
    push rbx
    sub  rsp, 20h
    lea  rdx, grid                      ; limpiar el grid
    mov  ecx, GRIDSZ
ig_clr:
    mov  byte ptr [rdx+rcx-1], 0
    loop ig_clr
    mov  headI, 2
    mov  tailI, 0
    mov  dir, 1
    mov  score, 0
    mov  gameOver, 0

    PRINTAT 0, 0, msgScore              ; tablero
    PRINTAT 0, 1, wallLine
    PRINTAT 0, H+2, wallLine
    PRINTAT 0, H+3, msgClear
    mov  ebx, 2
ig_row:
    xor  ecx, ecx
    mov  edx, ebx
    lea  r8, midLine
    mov  r9d, ROWW
    call PrintStr
    inc  ebx
    cmp  ebx, H+2
    jb   ig_row

    xor  ebx, ebx                       ; serpiente de 3 segmentos
ig_body:
    lea  r10, bodyX
    lea  eax, [rbx+START_X]
    mov  [r10+rbx], al
    lea  r10, bodyY
    mov  byte ptr [r10+rbx], START_Y
    lea  rdx, grid
    mov  byte ptr [rdx+rbx+START_Y*ROWW+START_X], 1
    lea  ecx, [rbx+START_X]
    mov  edx, START_Y
    mov  r8d, 'o'
    call PutChar
    inc  ebx
    cmp  ebx, 3
    jb   ig_body

    call SpawnFood
    call DrawScore
    mov  cl, 'P'
    call SerialSend
    add  rsp, 20h
    pop  rbx
    ret
InitGame ENDP

StepGame PROC                           ; avanza un cuadro
    push rbx
    push rsi
    push rdi
    sub  rsp, 20h                       ; 8 + 24 + 20h = 40h
    mov  eax, headI                     ; cabeza actual -> se dibuja como cuerpo
    lea  r10, bodyX
    movzx ebx, byte ptr [r10+rax]
    lea  r10, bodyY
    movzx esi, byte ptr [r10+rax]
    mov  ecx, ebx
    mov  edx, esi
    mov  r8d, 'o'
    call PutChar

    mov  eax, dir                       ; nueva cabeza = cabeza + (dx, dy)
    lea  rdx, dxTab
    add  ebx, [rdx+rax*4]
    lea  rdx, dyTab
    add  esi, [rdx+rax*4]
    cmp  ebx, 0                         ; choque con muros
    je   sg_dead
    cmp  ebx, W+1
    je   sg_dead
    cmp  esi, 1
    je   sg_dead
    cmp  esi, H+2
    je   sg_dead

    imul edi, esi, ROWW                 ; EDI = indice de la nueva cabeza
    add  edi, ebx
    lea  rdx, grid
    cmp  byte ptr [rdx+rdi], 2
    je   sg_eat

    mov  eax, tailI                     ; no comio: borrar la cola
    lea  r10, bodyX
    movzx ecx, byte ptr [r10+rax]
    lea  r10, bodyY
    movzx edx, byte ptr [r10+rax]
    inc  eax
    and  eax, MASKLEN
    mov  tailI, eax
    imul eax, edx, ROWW
    add  eax, ecx
    lea  r8, grid
    mov  byte ptr [r8+rax], 0
    mov  r8d, ' '
    call PutChar
    lea  rdx, grid                      ; choque consigo misma
    cmp  byte ptr [rdx+rdi], 1
    je   sg_dead
    jmp  sg_head

sg_eat:                                 ; comio: la cola no se borra (crece)
    add  score, 10
    call DrawScore
    mov  cl, 'C'
    call SerialSend
    call SpawnFood
sg_head:
    lea  rdx, grid
    mov  byte ptr [rdx+rdi], 1
    mov  eax, headI
    inc  eax
    and  eax, MASKLEN
    mov  headI, eax
    lea  r10, bodyX
    mov  [r10+rax], bl
    lea  r10, bodyY
    mov  [r10+rax], sil
    mov  ecx, ebx
    mov  edx, esi
    mov  r8d, '@'
    call PutChar
    jmp  sg_done
sg_dead:
    mov  gameOver, 1
sg_done:
    add  rsp, 20h
    pop  rdi
    pop  rsi
    pop  rbx
    ret
StepGame ENDP

END
