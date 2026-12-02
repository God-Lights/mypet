#include <U8g2lib.h>
#include <SoftwareSerial.h>

U8G2_SSD1306_128X64_NONAME_1_HW_I2C oled(U8G2_R0, U8X8_PIN_NONE);
SoftwareSerial ble(2, 3);   // RX, TX

enum Mood { NORMAL, HAPPY, SLEEP };
Mood mood = NORMAL;

char line[32], msg[22] = "";
byte len = 0;
bool blinking = false, dirty = true;
unsigned long nextBlink = 3000, msgUntil = 0;

void draw() {
  oled.firstPage();
  do {
    int y = 26;
    oled.drawRFrame(24, 2, 80, 46, 14);
    for (int x = 46; x <= 82; x += 36) {
      if (mood == SLEEP || blinking) oled.drawHLine(x - 6, y, 12);
      else if (mood == HAPPY) {
        oled.drawLine(x - 6, y + 2, x, y - 4);
        oled.drawLine(x, y - 4, x + 6, y + 2);
      } else oled.drawDisc(x, y, 5);
    }
    if (mood == HAPPY) oled.drawDisc(64, 36, 5, U8G2_DRAW_LOWER_LEFT | U8G2_DRAW_LOWER_RIGHT);
    else oled.drawHLine(60, 39, 8);

    oled.setFont(u8g2_font_6x12_tr);
    if (msg[0]) oled.drawStr(2, 62, msg);
    else if (mood == SLEEP) oled.drawStr(108, 12, "Zz");
  } while (oled.nextPage());
}

void handle(char *s) {
  if (!strcmp(s, "h")) mood = HAPPY;
  else if (!strcmp(s, "s")) mood = SLEEP;
  else if (!strcmp(s, "n")) mood = NORMAL;
  else {
    strncpy(msg, s, sizeof(msg) - 1);
    msgUntil = millis() + 5000;
  }
  dirty = true;
  ble.println("OK");
}

void setup() {
  ble.begin(9600);
  oled.setBusClock(400000);
  oled.begin();
}

void loop() {
  while (ble.available()) {
    char c = ble.read();
    if (c == '\n' || c == '\r') {
      if (len) { line[len] = 0; handle(line); len = 0; }
    } else if (len < sizeof(line) - 1) line[len++] = c;
  }

  unsigned long now = millis();
  if (msg[0] && (long)(now - msgUntil) >= 0) { msg[0] = 0; dirty = true; }
  if ((long)(now - nextBlink) >= 0) {
    blinking = !blinking;
    nextBlink = now + (blinking ? 150 : random(2000, 5000));
    dirty = true;
  }
  if (dirty) { dirty = false; draw(); }
}
