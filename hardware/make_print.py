"""A4 1:1 부품 맞춤 확인용 PDF 생성 (KiCad 7, rsvg-convert)."""
import re, subprocess
subprocess.run("kicad-cli pcb export svg -l F.Cu,F.SilkS,Edge.Cuts --black-and-white "
               "--page-size-mode 2 --exclude-drawing-sheet -o /tmp/board.svg mypet.kicad_pcb",
               shell=True, check=True, stdout=subprocess.DEVNULL)
s = open('/tmp/board.svg').read()
s = s[s.index('<svg'):]
s = s.replace('<svg', '<svg x="61mm" y="30mm"', 1)
page = ('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
        'width="210mm" height="297mm">' + s +
        '<g stroke="black" stroke-width="0.3mm">'
        '<line x1="55mm" y1="120mm" x2="155mm" y2="120mm"/>'
        '<line x1="55mm" y1="116mm" x2="55mm" y2="124mm"/>'
        '<line x1="155mm" y1="116mm" x2="155mm" y2="124mm"/></g>'
        '<g font-family="sans-serif" font-size="4mm" text-anchor="middle">'
        '<text x="105mm" y="20mm">MyPet v1.1 — 1:1 (인쇄 배율 100%)</text>'
        '<text x="105mm" y="130mm">이 선이 자로 정확히 100mm여야 함</text></g></svg>')
open('/tmp/page.svg', 'w').write(page)
subprocess.run(['rsvg-convert', '-f', 'pdf', '-o', 'mypet-1to1.pdf', '/tmp/page.svg'], check=True)
