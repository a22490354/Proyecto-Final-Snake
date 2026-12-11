# Proyecto-Final-Snake

# Snake 

**Materia:** Lenguajes de Interfaz 
**Institución:** Instituto Tecnológico de Mexicali (TecNM)

---

## Descripción del proyecto

Juego clásico de la serpiente (*Snake*) que se ejecuta en la consola de Windows y está escrito completamente en **ensamblador x64 (MASM/UASM)**, usando solo la API de Windows (`kernel32` y `user32`).

En lugar de jugarse con el teclado, la serpiente se controla con **dos botones físicos conectados a un Arduino Uno**. El Arduino y la PC se comunican por el cable USB (UART a 9600 baudios)

- **Arduino → PC:** manda qué botón se presionó para girar la serpiente.
- **PC → Arduino:** avisa lo que pasa en el juego y el Arduino responde con un LED: parpadea cuando la serpiente come y se queda encendido en *game over*.

**Características:**
- Tablero de 40 × 20 dibujado con `SetConsoleCursorPosition` y `WriteConsoleA`.
- La serpiente avanza sola cada 120 ms, crece al comer y pierde al chocar con un muro o consigo misma.
- El cuerpo se guarda en un **buffer circular**, así solo se redibujan 2 o 3 celdas por cuadro.
- El récord se guarda en `highscore.txt` y se conserva entre ejecuciones.
- Código organizado en 16 procedimientos y 2 macros, respetando la convención de llamada de Windows x64.

---

## Integrantes del equipo

| Nombre | Número de control | Contribución |

| Hernandez Garcia Martin | 22490354 | [Contribución] |
| [Integrante 2] | [Número de control] | [Contribución] |
| [Integrante 3] | [Número de control] | [Contribución] |

> Cada integrante sube su propia entrega con este mismo repositorio.


## Hardware y conexiones

| Componente | Pin del Arduino | Conexión |
|---|---|---|
| Botón izquierdo | 2 | Del pin a GND |
| Botón derecho | 4 | Del pin a GND |


## Instrucciones de compilación

### Ensamblador (PC con Windows)


1. Ensamblar:
   ```
   uasm64 -win64 main.asm
   ```
   Esto genera `main.obj`.
2. Enlazar:
   ```
   GoLink.exe main.obj kernel32.dll user32.dll /fo main.exe /console /entry main
   ```
   Esto genera `main.exe`.
3. Conectar el Arduino (con su programa ya cargado) y ejecutar:
   ```
   main.exe
   ```

**Notas:**
- El puerto está fijo en `COM5`.
- Se juega **una partida por ejecución**. Al perder, se sale con **ESC** o cerrando la ventana, y se vuelve a abrir `main.exe` para jugar otra vez.

### Arduino

1. Abrir `arduino/main/main.ino` en el IDE de Arduino.
2. Seleccionar la placa **Arduino Uno** y el puerto correspondiente.
3. Presionar **Subir**.

---

## Imágenes de la ejecución

**Juego en ejecución:**

**Game over y récord:**


**Circuito en la protoboard:**

<img width="1600" height="900" alt="image" src="https://github.com/user-attachments/assets/b97d714d-16bf-48e1-8b90-ff0e0dcc12a4" />

---

## Video de la exposición

https://drive.google.com/drive/folders/1ahMzNnKbG7KsiI0cSkjAnPGvUoevztt5?usp=sharing
---

## Código

### Ensamblador — `pc/main.asm`

```asm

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
dir      dd 1                   ; 0 arriba, 1 derecha, 2 abajo, 3 izquierda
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
timeouts dd 0FFFFFFFFh, 0, 0, 0, 50 ; ReadFile regresa de inmediato
cursor   dd 1, 0                    ; cursor invisible

wallLine db ROWW dup('#')
wallLine_len EQU ROWW
midLine  db '#', W dup(' '), '#'
DEFSTR msgScore,    "Puntaje:        Record: "
DEFSTR msgGameOver, "GAME OVER - presiona ESC o cierra la ventana"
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
    jnz  iniciar
    PRINTAT 0, 0, msgNoArd
    jmp  salir

iniciar:
    call InitGame                       ; una sola partida por ejecucion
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
esperar:                                ; ya no se puede volver a jugar:
    mov  ecx, 50                        ; solo esperar a que el usuario
    call Sleep                          ; presione ESC o cierre la ventana
    mov  ecx, 1Bh
    call GetAsyncKeyState
    test ax, 8000h
    jz   esperar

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
    mov  headI, 2                       ; el grid ya empieza en ceros
    PRINTAT 0, 0, msgScore              ; tablero
    PRINTAT 0, 1, wallLine
    PRINTAT 0, H+2, wallLine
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
```

</details>

### Arduino — `arduino/main/main.ino`

<details>
<summary>Ver el código completo</summary>

```cpp
/*
 * Proyecto Integrador Final - Lenguajes de Interfaz
 * Proyecto 4A: Snake con Control Fisico  -  Codigo del Arduino Uno
 *
 * Conexiones:
 *   Boton IZQUIERDA : pin 2  <-> GND   (pull-up interna activada)
 *   Boton DERECHA   : pin 3  <-> GND   (pull-up interna activada)
 *   LED             : pin 13 (LED integrado) o LED externo + resistencia 220 ohm
 *
 * Protocolo serial (9600 baudios):
 *   Arduino -> PC : 'L' boton izquierdo, 'R' boton derecho, 'K' respuesta al handshake
 *   PC -> Arduino : 'H' handshake, 'P' jugando (LED apagado),
 *                   'C' comio (parpadeo corto), 'G' game over (LED encendido fijo)
 *
 * Lectura de botones por polling con antirrebote por software (millis).
 * El LED se controla con ensamblador inline (instrucciones SBI/CBI sobre PORTB).
 */

const uint8_t PIN_IZQ = 2;
const uint8_t PIN_DER = 3;
const unsigned long REBOTE_MS = 30;   // tiempo de antirrebote
const unsigned long PARPADEO_MS = 120; // duracion del parpadeo al comer

// Estado de cada boton para detectar el flanco de bajada (cuando se presiona)
struct Boton {
  uint8_t pin;
  char comando;
  uint8_t estadoEstable;   // HIGH = suelto, LOW = presionado
  uint8_t ultimaLectura;
  unsigned long tCambio;
};

Boton botones[2] = {
  { PIN_IZQ, 'L', HIGH, HIGH, 0 },
  { PIN_DER, 'R', HIGH, HIGH, 0 }
};

void revisarBoton(Boton &b);   // prototipo explicito (el IDE a veces lo pone antes del struct)

bool gameOver = false;
unsigned long finParpadeo = 0;

// ---- LED en el pin 13 = PORTB bit 5, con ensamblador inline ----
inline void ledOn() {
  asm volatile("sbi %0, 5" :: "I"(_SFR_IO_ADDR(PORTB)));
}
inline void ledOff() {
  asm volatile("cbi %0, 5" :: "I"(_SFR_IO_ADDR(PORTB)));
}

void setup() {
  pinMode(PIN_IZQ, INPUT_PULLUP);
  pinMode(PIN_DER, INPUT_PULLUP);
  DDRB |= (1 << DDB5);    // pin 13 como salida
  ledOff();
  Serial.begin(9600);
}

void revisarBoton(Boton &b) {
  uint8_t lectura = digitalRead(b.pin);
  unsigned long ahora = millis();

  if (lectura != b.ultimaLectura) {   // la senal cambio: reiniciar el contador
    b.tCambio = ahora;
    b.ultimaLectura = lectura;
  }
  // Si lleva estable mas de REBOTE_MS y es distinta al estado anterior
  if ((ahora - b.tCambio) > REBOTE_MS && lectura != b.estadoEstable) {
    b.estadoEstable = lectura;
    if (b.estadoEstable == LOW) {     // flanco de bajada = se presiono
      Serial.write(b.comando);
    }
  }
}

void atenderPC() {
  while (Serial.available() > 0) {
    char c = Serial.read();
    switch (c) {
      case 'H':                 // handshake
        Serial.write('K');
        break;
      case 'P':                 // nueva partida
        gameOver = false;
        finParpadeo = 0;
        ledOff();
        break;
      case 'C':                 // comio: parpadeo corto
        ledOn();
        finParpadeo = millis() + PARPADEO_MS;
        break;
      case 'G':                 // game over: LED fijo
        gameOver = true;
        ledOn();
        break;
    }
  }
}

void loop() {
  revisarBoton(botones[0]);
  revisarBoton(botones[1]);
  atenderPC();

  // Apagar el LED cuando termina el parpadeo (sin usar delay)
  if (!gameOver && finParpadeo != 0 && (long)(millis() - finParpadeo) >= 0) {
    ledOff();
    finParpadeo = 0;
  }
}
```

</details>

---
