// MyPet 펌웨어 (Nano + 128x64 OLED, AT-09는 선택)
// 폰 없이 단독 동작. 버튼은 핀과 GND 사이에 연결:
//   D4 밥, D5 놀기, D6 재우기/깨우기 (2초 길게: 25분 공부 타이머 시작/정지)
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
#include <EEPROM.h>
#include "phrases.h"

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

// ---- 단독 동작 ----
// 수치 0~1000
struct Save { uint16_t magic; int16_t full, happy, energy; uint16_t studied; uint8_t asleep; };
const uint16_t MAGIC = 0x4D50;
const uint8_t BUTTONS[3] = {4, 5, 6};
const uint16_t STUDY_SECONDS = 25 * 60;
Save pet = {MAGIC, 800, 800, 800, 0, 0};
bool down[3], held, studying = false;
unsigned long changedAt[3], lastMinute = 0, nextTalk = 60000, moodUntil = 0, lastRx = 0;
uint8_t minutesSinceSave = 0;

void syncGauges() {
  gauge[0] = min(9, pet.full / 100);
  gauge[1] = min(9, pet.happy / 100);
  gauge[2] = min(9, pet.energy / 100);
}

Mood restingMood() {
  if (pet.asleep) return SLEEP;
  return (pet.full > 300 && pet.happy > 700 && pet.energy > 200) ? HAPPY : NORMAL;
}

void say(Phrase p, Mood m) {
  memcpy_P(bitmap, PHRASES[p], sizeof(bitmap));
  mood = m;
  showBitmap = true;
  msg[0] = 0;
  msgUntil = millis() + 4000;
  moodUntil = millis() + 4000;
  dirty = true;
}

void store() {
  EEPROM.put(0, pet);          // 바뀐 바이트만 기록됨
  minutesSinceSave = 0;
}

void change(int16_t &v, int delta) { v = constrain(v + delta, 0, 1000); }

void startStudy() {
  studying = true;
  timerEnd = millis() + STUDY_SECONDS * 1000UL;
  say(P_STUDY, NORMAL);
}

void press(byte b) {
  if (chess) return;
  if (b == 2) {
    pet.asleep = !pet.asleep;
    say(pet.asleep ? P_NIGHT : P_WAKE, pet.asleep ? SLEEP : HAPPY);
  } else if (pet.asleep) {
    say(P_ZZZ, SLEEP);
  } else if (b == 0) {
    if (pet.full >= 950) say(P_FULL, NORMAL);
    else { change(pet.full, 250); say(P_YUM, HAPPY); }
  } else {
    if (pet.energy < 150) say(P_TIRED, SLEEP);
    else {
      change(pet.happy, 200);
      change(pet.energy, -120);
      change(pet.full, -50);
      say(P_FUN, HAPPY);
    }
  }
  syncGauges();
  store();
}

void longPress() {
  if (chess) return;
  if (timerEnd) {
    timerEnd = 0;
    studying = false;
    say(P_STOP, NORMAL);
  } else startStudy();
}

void readButtons(unsigned long now) {
  for (byte b = 0; b < 3; b++) {
    bool d = digitalRead(BUTTONS[b]) == LOW;
    if (d != down[b] && now - changedAt[b] > 30) {
      down[b] = d;
      changedAt[b] = now;
      if (b < 2) { if (d) press(b); }
      else if (d) held = false;
      else if (!held) press(2);         // 짧게 눌렀다 뗌
    }
  }
  if (down[2] && !held && now - changedAt[2] > 2000) {
    held = true;
    longPress();
  }
}

void live(unsigned long now) {
  if (now - lastMinute >= 60000UL) {
    lastMinute += 60000UL;
    change(pet.full, -2);
    change(pet.happy, pet.full < 300 ? -2 : -1);
    change(pet.energy, pet.asleep ? 5 : -1);
    syncGauges();
    dirty = true;
    if (++minutesSinceSave >= 10) store();
  }
  if (moodUntil && (long)(now - moodUntil) >= 0) {
    moodUntil = 0;
    mood = restingMood();
    dirty = true;
  }
  // 가끔 혼자 말하기 (공부·수면·체스 중에는 조용히)
  if ((long)(now - nextTalk) >= 0) {
    nextTalk = now + random(120000L, 300000L);
    // 앱이 최근 10분 안에 보냈으면 조용히 (말풍선 전송과 겹치지 않게)
    bool appActive = lastRx && now - lastRx < 600000UL;
    if (!pet.asleep && !timerEnd && !chess && !appActive) {
      if (pet.full < 300) say(P_HUNGRY, NORMAL);
      else if (pet.energy < 150) say(P_TIRED, SLEEP);
      else if (pet.happy < 300) say(P_BORED, NORMAL);
      else say((Phrase)(P_IDLE1 + random(3)), restingMood());
    }
  }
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
      // 앱이 연결돼 있으면 앱의 수치를 따름
      for (byte g = 0; g < 3; g++) gauge[g] = constrain(s[2 + g] - '0', 0, 9);
      pet.full = gauge[0] * 100 + 50;
      pet.happy = gauge[1] * 100 + 50;
      pet.energy = gauge[2] * 100 + 50;
      break;
    case 'T': {
      long sec = atol(s + 2);
      timerEnd = sec > 0 ? millis() + sec * 1000UL : 0;
      studying = false;      // 앱 타이머는 앱이 기록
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
  for (byte b = 0; b < 3; b++) pinMode(BUTTONS[b], INPUT_PULLUP);
  Save saved;
  EEPROM.get(0, saved);
  if (saved.magic == MAGIC) pet = saved;
  syncGauges();
  randomSeed(analogRead(A0));
  say(P_HELLO, restingMood());
  ble.begin(9600);
  oled.setBusClock(400000);
  oled.begin();
}

void loop() {
  while (ble.available()) {
    char c = ble.read();
    lastRx = millis();
    moodUntil = 0;           // 앱이 보낸 표정을 덮어쓰지 않음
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
  readButtons(now);
  live(now);
  now = millis();
  if (timerEnd) {
    if ((long)(now - timerEnd) >= 0) {
      timerEnd = 0;
      if (studying) {
        studying = false;
        pet.studied += STUDY_SECONDS / 60;
        change(pet.happy, 150);
        syncGauges();
        store();
        say(P_DONE, HAPPY);
      } else { mood = HAPPY; dirty = true; }
    }
    else if (now - lastSecond >= 1000) { lastSecond = now; dirty = true; }
  }
  if ((long)(now - nextBlink) >= 0) {
    blinking = !blinking;
    nextBlink = now + (blinking ? 150 : random(2000, 5000));
    dirty = true;
  }
  if (dirty && !ble.available()) { dirty = false; draw(); }
}
