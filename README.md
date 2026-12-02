# MyPet

Arduino Nano + OLED(SSD1315 추정) + AT-09 BLE 펫.

- `ios/`: iPad/iPhone 앱 (SwiftUI, XcodeGen)
- `firmware/mypet/`: Arduino 스케치 (U8g2 필요)
- `linux/`: Python 테스트 앱 (`pip install bleak anthropic`)

## 배선
OLED SDA/SCL → A4/A5, AT-09 TXD → D2, RXD ← D3 (1kΩ/2kΩ 분압), GND 공통.

## 설치
Releases의 `MyPet.ipa`를 Sideloadly 등으로 설치. 무료 Apple ID는 7일마다 갱신.
