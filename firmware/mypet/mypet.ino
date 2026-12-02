// MyPet 펌웨어 (Nano + 128x64 OLED + AT-09)
// 한 줄 = 한 명령, 처리하면 "OK", 잘못되면 "ER"
//   h / s / n        표정
//   !Bii<hex 32>     말풍선 비트맵 조각 ii(00~15), 128x16 XBM
//   !S               말풍선 표시
//   !G f j e         상태 게이지 3개 (각 0~9, 붙여 씀)
//   !T<초>           타이머 시작 (0이면 정지)
//   !C<64글자>       체스판 (a8..h1, 대문자=백)
//   !X               체스 종료
//   그 외            영문 말풍선
#include <U8g2lib.h>
#include <SoftwareSerial.h>

U8G2_SSD1306_128X64_NONAME_1_HW_I2C oled(U8G2_R0, U8X8_PIN_NONE);
SoftwareSerial ble(2, 3);   // RX, TX

enum Mood { NORMAL, HAPPY, SLEEP };
Mood mood = NORMAL;

// P N B R Q K (6x8, 비트0이 왼쪽)
const uint8_t PIECES[6][8] PROGMEM = {
  {0x00, 0x0C, 0x1E, 0x0C, 0x0C, 0x1E, 0x3F, 0x00},
  {0x08, 0x1C, 0x3E, 0x37, 0x38, 0x1C, 0x3F, 0x00},
  {0x0C, 0x16, 0x1B, 0x1F, 0x0E, 0x0C, 0x3F, 0x00},
  {0x2D, 0x3F, 0x1E, 0x1E, 0x1E, 0x1E, 0x3F, 0x00},
  {0x21, 0x2D, 0x2D, 0x3F, 0x1E, 0x1E, 0x3F, 0x00},
  {0x0C, 0x1E, 0x0C, 0x3F, 0x3F, 0x1E, 0x3F, 0x00},
};

char line[72], msg[22] = "", board[65] = "";
uint8_t bitmap[256];
byte len = 0, gauge[3] = {9, 9, 9};
bool blinking = false, dirty = true, chess = false, showBitmap = false, overflow = false;
unsigned long nextBlink = 3000, msgUntil = 0, timerEnd = 0, lastSecond = 0;

void face(int cx, int cy, int w) {
  int dx = w / 4;
  oled.drawRFrame(cx - w / 2, cy - 22, w, 44, 12);
  for (int x = cx - dx; x <= cx + dx; x += 2 * dx) {
    if (mood == SLEEP || blinking) oled.drawHLine(x - 5, cy, 10);
    else if (mood == HAPPY) {
      oled.drawLine(x - 5, cy + 2, x, cy - 3);
      oled.drawLine(x, cy - 3, x + 5, cy + 2);
    } else oled.drawDisc(x, cy, 4);
  }
  if (mood == HAPPY) oled.drawDisc(cx, cy + 9, 5, U8G2_DRAW_LOWER_LEFT | U8G2_DRAW_LOWER_RIGHT);
  else oled.drawHLine(cx - 4, cy + 12, 8);
}

void drawBoard() {
  oled.drawFrame(0, 0, 64, 64);
  for (byte i = 0; i < 64; i++) {
    byte x = (i % 8) * 8, y = (i / 8) * 8;
    if ((i % 8 + i / 8) & 1) oled.drawPixel(x, y);   // 어두운 칸 표시
    char c = board[i];
    if (c == '.') continue;
    bool white = c < 'a';
    const char *order = "pnbrqk";
    const char *p = strchr(order, c | 0x20);
    if (!p) continue;
    byte k = p - order;
    for (byte r = 0; r < 8; r++) {
      byte row = pgm_read_byte(&PIECES[k][r]);
      // 백은 윤곽선, 흑은 꽉 채움
      if (white) {
        byte up = r ? pgm_read_byte(&PIECES[k][r - 1]) : 0;
        byte down = r < 7 ? pgm_read_byte(&PIECES[k][r + 1]) : 0;
        row &= ~((row << 1) & (row >> 1) & up & down);
      }
      for (byte b = 0; b < 6; b++)
        if (row & (1 << b)) oled.drawPixel(x + 1 + b, y + r);
    }
  }
}

void draw() {
  oled.firstPage();
  do {
    oled.setFont(u8g2_font_6x12_tr);
    if (chess) {
      drawBoard();
      face(96, 24, 56);
      if (msg[0]) oled.drawStr(68, 62, msg);
    } else {
      face(64, 24, 72);
      for (byte g = 0; g < 3; g++)                    // 포만감, 기분, 체력
        oled.drawBox(2 + g * 6, 46 - gauge[g] * 4, 4, gauge[g] * 4 + 1);
      if (timerEnd) {
        long left = (long)(timerEnd - millis() + 999) / 1000;
        if (left < 0) left = 0;
        char t[8];
        snprintf(t, sizeof(t), "%02d:%02d", (int)(left / 60), (int)(left % 60));
        if (!showBitmap) {
          oled.setFont(u8g2_font_10x20_tn);
          oled.drawStr(39, 64, t);
        }
      }
      if (showBitmap) oled.drawXBM(0, 48, 128, 16, bitmap);
      else if (msg[0]) {
        oled.setFont(u8g2_font_6x12_tr);
        oled.drawStr(2, 62, msg);
      }
    }
  } while (oled.nextPage());
}

int hexVal(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  return -1;
}

bool command(char *s) {
  byte n = strlen(s);
  switch (s[1]) {
    case 'B': {
      if (n != 36) return false;
      byte i = (s[2] - '0') * 10 + (s[3] - '0');
      if (i > 15) return false;
      if (i == 0) showBitmap = false;
      for (byte k = 0; k < 16; k++) {
        int hi = hexVal(s[4 + 2 * k]), lo = hexVal(s[5 + 2 * k]);
        if (hi < 0 || lo < 0) return false;
        bitmap[i * 16 + k] = hi << 4 | lo;
      }
      return true;                                    // !S 전까지 다시 그리지 않음
    }
    case 'S':
      showBitmap = true;
      msg[0] = 0;
      msgUntil = millis() + 6000;
      break;
    case 'G':
      if (n != 5) return false;
      for (byte g = 0; g < 3; g++) gauge[g] = constrain(s[2 + g] - '0', 0, 9);
      break;
    case 'T': {
      long sec = atol(s + 2);
      timerEnd = sec > 0 ? millis() + sec * 1000UL : 0;
      break;
    }
    case 'C':
      if (n != 66) return false;
      memcpy(board, s + 2, 65);
      if (!chess) msg[0] = 0;
      chess = true;
      showBitmap = false;
      break;
    case 'X':
      chess = false;
      msg[0] = 0;
      break;
    default:
      return false;
  }
  dirty = true;
  return true;
}

bool handle(char *s) {
  if (s[0] == '!') return command(s);
  if (!strcmp(s, "h")) mood = HAPPY;
  else if (!strcmp(s, "s")) mood = SLEEP;
  else if (!strcmp(s, "n")) mood = NORMAL;
  else {
    strncpy(msg, s, sizeof(msg) - 1);
    showBitmap = false;
    msgUntil = millis() + 5000;
  }
  dirty = true;
  return true;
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
      if (len) {
        line[len] = 0;
        bool ok = !overflow && handle(line);
        ble.println(ok ? "OK" : "ER");
        len = 0;
        overflow = false;
      }
    } else if (len < sizeof(line) - 1) line[len++] = c;
    else overflow = true;
  }

  unsigned long now = millis();
  if ((msg[0] || showBitmap) && (long)(now - msgUntil) >= 0) {
    msg[0] = 0;
    showBitmap = false;
    dirty = true;
  }
  if (timerEnd) {
    if ((long)(now - timerEnd) >= 0) { timerEnd = 0; mood = HAPPY; dirty = true; }
    else if (now - lastSecond >= 1000) { lastSecond = now; dirty = true; }
  }
  if ((long)(now - nextBlink) >= 0) {
    blinking = !blinking;
    nextBlink = now + (blinking ? 150 : random(2000, 5000));
    dirty = true;
  }
  if (dirty && !ble.available()) { dirty = false; draw(); }
}
