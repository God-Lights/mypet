#!/usr/bin/env python3
"""펌웨어 내장 한글 대사를 128x16 XBM으로 변환 (GNU Unifont 필요)"""
from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/opentype/unifont/unifont.otf"
PHRASES = [
    ("HELLO", "안녕!"), ("YUM", "냠냠 맛있어!"), ("FULL", "배불러!"), ("FUN", "신난다!"),
    ("TIRED", "피곤해..."), ("NIGHT", "잘 자..."), ("WAKE", "잘 잤다!"), ("ZZZ", "쿨쿨..."),
    ("HUNGRY", "배고파..."), ("BORED", "심심해, 놀자!"), ("STUDY", "같이 집중하자!"),
    ("DONE", "수고했어! 최고야"), ("STOP", "다음엔 끝까지!"), ("IDLE1", "오늘도 화이팅!"),
    ("IDLE2", "물 한 잔 어때?"), ("IDLE3", "나 여기 있어"),
]

font = ImageFont.truetype(FONT, 16)
out = ["// tools/gen_phrases.py 로 생성", "#include <avr/pgmspace.h>", "",
       "enum Phrase { " + ", ".join("P_" + k for k, _ in PHRASES) + " };", "",
       "const uint8_t PHRASES[][256] PROGMEM = {"]
for key, text in PHRASES:
    img = Image.new("1", (128, 16), 0)
    draw = ImageDraw.Draw(img)
    draw.fontmode = "1"
    width = int(draw.textlength(text, font=font))
    assert width <= 128, text
    draw.text(((128 - width) // 2, 0), text, font=font, fill=1)
    data = [sum(1 << b for b in range(8) if img.getpixel((x + b, y)))
            for y in range(16) for x in range(0, 128, 8)]
    out.append("  {" + ",".join(map(str, data)) + "},  // " + text)
out.append("};")
open("firmware/mypet/phrases.h", "w", encoding="utf-8").write("\n".join(out) + "\n")
