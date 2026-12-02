# MyPet

Arduino Nano + OLED(SSD1315 추정) + AT-09 BLE 펫.

- `ios/`: iPad/iPhone 앱 (SwiftUI, XcodeGen)
- `firmware/mypet/`: Arduino 스케치 (U8g2 필요)
- `linux/`: Python 테스트 앱 (`pip install bleak anthropic`)
- `web/`: 웹앱 (Web Bluetooth, iPad 없이 Android/PC의 Chrome·Edge)

## 기능
돌봄, 공부 타이머, 한글 말풍선, Claude 대화, Stockfish 체스.
앱 0.2를 쓰려면 `firmware/mypet`도 다시 업로드해야 함.

## 라이선스
GPLv3 (`LICENSE`). Stockfish 11 (`ios/Stockfish`, 원저작자는 `AUTHORS`) 포함.

## 배선
OLED SDA/SCL → A4/A5, AT-09 TXD → D2, RXD ← D3 (1kΩ/2kΩ 분압), GND 공통.

## 설치
Releases의 `MyPet.ipa`를 Sideloadly 등으로 설치. 무료 Apple ID는 7일마다 갱신.
