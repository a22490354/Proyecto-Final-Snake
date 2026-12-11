
const uint8_t PIN_IZQ = 2;
const uint8_t PIN_DER = 4;
const unsigned long REBOTE_MS = 30;   
const unsigned long PARPADEO_MS = 120; 

struct Boton {
  uint8_t pin;
  char comando;
  uint8_t estadoEstable;   // 1 = suelto, 0 = presionado
  uint8_t ultimaLectura;
  unsigned long tCambio;
};

Boton botones[2] = {
  { PIN_IZQ, 'L', HIGH, HIGH, 0 },
  { PIN_DER, 'R', HIGH, HIGH, 0 }
};

void revisarBoton(Boton &b);   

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
    if (b.estadoEstable == LOW) {     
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
