#!/usr/bin/env python3
"""MyPet 캐리어 보드 생성 (KiCad 7). 배치, 2층 자동 배선, DRC 보고서까지."""
import heapq
import os

import pcbnew as pn

HERE = os.path.dirname(os.path.abspath(__file__))
LIB = "/usr/share/kicad/footprints"
W, H, OX, OY = 88.0, 70.0, 100.0, 50.0
GRID, CLEAR, VIA_D, VIA_DRILL = 0.25, 0.2, 0.7, 0.35
POWER = {"GND", "+5V"}

board = pn.BOARD()
nets = {}


def mm(v):
    return pn.FromMM(v)


def vec(x, y):
    return pn.VECTOR2I(mm(OX + x), mm(OY + y))


def local(p):
    return pn.ToMM(p.x) - OX, pn.ToMM(p.y) - OY


def net(name):
    if name not in nets:
        nets[name] = pn.NETINFO_ITEM(board, name)
        board.Add(nets[name])
    return nets[name]


def part(lib, name, ref, value, x, y, rot=0, pins=None, center=False):
    fp = pn.FootprintLoad(f"{LIB}/{lib}.pretty", name)
    assert fp, name
    fp.SetReference(ref)
    fp.SetValue(value)
    fp.SetOrientationDegrees(rot)
    fp.SetPosition(vec(x, y))
    if center:  # 패드 중심을 (x, y)에 맞춤
        xs = [local(p.GetPosition()) for p in fp.Pads()]
        cx = (min(a for a, _ in xs) + max(a for a, _ in xs)) / 2
        cy = (min(b for _, b in xs) + max(b for _, b in xs)) / 2
        fp.SetPosition(vec(2 * x - cx, 2 * y - cy))
    fp.Reference().SetVisible(False)
    fp.Value().SetVisible(False)
    for pad in fp.Pads():
        n = (pins or {}).get(pad.GetNumber())
        if n:
            pad.SetNet(net(n))
    board.Add(fp)
    return fp


def text(s, x, y, size=1.0, layer=pn.F_SilkS):
    t = pn.PCB_TEXT(board)
    t.SetText(s)
    t.SetPosition(vec(x, y))
    t.SetTextSize(pn.VECTOR2I(mm(size), mm(size)))
    t.SetTextThickness(mm(0.15))
    t.SetLayer(layer)
    if layer == pn.B_SilkS:
        t.SetMirrored(True)
    board.Add(t)


def line(x1, y1, x2, y2, layer, width=0.12):
    s = pn.PCB_SHAPE(board)
    s.SetShape(pn.SHAPE_T_SEGMENT)
    s.SetStart(vec(x1, y1))
    s.SetEnd(vec(x2, y2))
    s.SetLayer(layer)
    s.SetWidth(mm(width))
    board.Add(s)


def rect(x1, y1, x2, y2, layer, width=0.12):
    for a in ((x1, y1, x2, y1), (x2, y1, x2, y2), (x2, y2, x1, y2), (x1, y2, x1, y1)):
        line(*a, layer, width)


# ---- 배치 ----
SOCK = "Connector_PinSocket_2.54mm"
# Nano: USB가 위쪽
part(SOCK, "PinSocket_1x15_P2.54mm_Vertical", "J1", "NANO_L", 10, 11,
     pins={"8": "SDA", "9": "SCL", "12": "+5V", "14": "GND"})
part(SOCK, "PinSocket_1x15_P2.54mm_Vertical", "J2", "NANO_R", 25.24, 11,
     pins={"5": "BUZZ", "7": "BTN3", "8": "BTN2", "9": "BTN1", "10": "D3_TX", "11": "BT_TXD", "12": "GND"})
# OLED: 왼쪽부터 GND VCC SCL SDA
part(SOCK, "PinSocket_1x04_P2.54mm_Vertical", "J3", "OLED", 48, 8, 90,
     {"1": "GND", "2": "+5V", "3": "SCL", "4": "SDA"}, center=True)
# AT-09 (위로 눕혀 장착): 왼쪽부터 EN VCC GND TXD RXD STATE
part(SOCK, "PinSocket_1x06_P2.54mm_Vertical", "J4", "AT-09", 70.5, 45, 90,
     {"2": "+5V", "3": "GND", "4": "BT_TXD", "5": "BT_RXD"}, center=True)
R = "R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal"
part("Resistor_THT", R, "R1", "1k", 40, 40, pins={"1": "D3_TX", "2": "BT_RXD"}, center=True)
part("Resistor_THT", R, "R2", "2k", 40, 46, pins={"1": "BT_RXD", "2": "GND"}, center=True)
part("Capacitor_THT", "CP_Radial_D6.3mm_P2.50mm", "C1", "100uF", 56, 44,
     pins={"1": "+5V", "2": "GND"}, center=True)
for i, x in enumerate((35, 53, 71)):
    part("Button_Switch_THT", "SW_PUSH-12mm", f"SW{i+1}", f"D{4+i}", x, 59,
         pins={"1": f"BTN{i+1}", "2": "GND"}, center=True)
part("Buzzer_Beeper", "Buzzer_12x9.5RM7.6", "BZ1", "BUZZER", 17, 59,
     pins={"1": "BUZZ", "2": "GND"}, center=True)
for i, (x, y) in enumerate(((4, 4), (W - 4, 4), (4, H - 4), (W - 4, H - 4))):
    part("MountingHole", "MountingHole_3.2mm_M3", f"H{i+1}", "M3", x, y)

# ---- 외곽선과 실크 ----
rect(0, 0, W, H, pn.Edge_Cuts, 0.1)
rect(48 - 13.65, 6.4, 48 + 13.65, 34.2, pn.F_SilkS)
text("OLED 0.96", 48, 22, 1.5)
for i, s in enumerate(("GND", "VCC", "SCL", "SDA")):
    text(s, 44.19 + i * 2.54, 11.4 + (i % 2) * 1.6, 0.8)
rect(62.4, 8.5, 78.6, 43, pn.F_SilkS)
text("AT-09", 70.5, 24, 1.5)
for i, s in enumerate(("EN", "VCC", "GND", "TX", "RX", "ST")):
    text(s, 64.15 + i * 2.54, 48.2 + (i % 2) * 1.5, 0.8)
text("NANO", 17.6, 28, 1.5)
text("USB ^", 17.6, 8, 1.0)
text("D13", 13.5, 11, 0.8)
text("D12", 21.7, 11, 0.8)
text("1k", 40, 37.6, 0.9)
text("2k", 40, 48.6, 0.9)
text("100uF +", 56, 39.4, 0.9)
for x, s in ((35, "FEED D4"), (53, "PLAY D5"), (71, "SLEEP D6")):
    text(s, x, 67.5, 1.0)
text("BUZZ (opt)", 17, 66.5, 0.9)
text("MyPet v1.1", 40, 3.2, 1.6)
text("Idea by GodLights(TM)", 42, 51.6, 1.0)

# ---- 배선: 격자 A* ----
NX, NY = int(W / GRID) + 1, int(H / GRID) + 1
pads = []  # (net, x1, y1, x2, y2, pad)
for fp in board.GetFootprints():
    for pad in fp.Pads():
        bb = pad.GetBoundingBox()
        x1, y1 = pn.ToMM(bb.GetLeft()) - OX, pn.ToMM(bb.GetTop()) - OY
        x2, y2 = pn.ToMM(bb.GetRight()) - OX, pn.ToMM(bb.GetBottom()) - OY
        pads.append((pad.GetNetname(), x1, y1, x2, y2, pad))
tracks, vias = [], []  # (net, layer, p, q, width), (net, p)


def seg_dist(px, py, a, b):
    ax, ay, bx, by = *a, *b
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0 if L == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / L))
    return ((px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2) ** 0.5


def blocked_map(name, radius):
    """name 네트가 반지름 radius인 구리를 놓을 수 없는 칸 (층별)"""
    grids = [bytearray(NX * NY), bytearray(NX * NY)]

    def mark(layer, x1, y1, x2, y2, test):
        for j in range(max(0, int(y1 / GRID)), min(NY, int(y2 / GRID) + 2)):
            for i in range(max(0, int(x1 / GRID)), min(NX, int(x2 / GRID) + 2)):
                if test(i * GRID, j * GRID):
                    grids[layer][j * NX + i] = 1

    m = radius + CLEAR + 0.02
    for n, x1, y1, x2, y2, _ in pads:
        if n == name and n:
            continue
        for layer in (0, 1):
            mark(layer, x1 - m, y1 - m, x2 + m, y2 + m,
                 lambda x, y: max(x1 - x, 0, x - x2) ** 2 + max(y1 - y, 0, y - y2) ** 2 < m * m)
    for n, layer, p, q, w in tracks:
        if n != name:
            d = m + w / 2
            mark(layer, min(p[0], q[0]) - d, min(p[1], q[1]) - d, max(p[0], q[0]) + d, max(p[1], q[1]) + d,
                 lambda x, y: seg_dist(x, y, p, q) < d)
    for n, p in vias:
        d = m + VIA_D / 2
        for layer in (0, 1):
            mark(layer, p[0] - d, p[1] - d, p[0] + d, p[1] + d,
                 lambda x, y: (x - p[0]) ** 2 + (y - p[1]) ** 2 < d * d)
    edge = radius + 0.4
    for layer in (0, 1):
        for j in range(NY):
            for i in range(NX):
                x, y = i * GRID, j * GRID
                if x < edge or y < edge or x > W - edge or y > H - edge:
                    grids[layer][j * NX + i] = 1
    return grids


def route(name):
    width = 0.6 if name in POWER else 0.3
    own = [p for p in pads if p[0] == name]
    if len(own) < 2:
        return
    block = blocked_map(name, width / 2)
    vblock = blocked_map(name, VIA_D / 2)
    centers = [local(p[5].GetPosition()) for p in own]
    cell = lambda c: (round(c[0] / GRID), round(c[1] / GRID))
    exact = {cell(c): c for c in centers}
    tree = {(*cell(centers[0]), l) for l in (0, 1)}
    todo = {cell(c) for c in centers[1:]}
    while todo:
        heap = [(0, s) for s in tree]
        heapq.heapify(heap)
        cost = {s: 0 for s in tree}
        prev, found = {}, None
        while heap:
            c, s = heapq.heappop(heap)
            if c > cost[s]:
                continue
            i, j, l = s
            if (i, j) in todo:
                found = s
                break
            steps = [((i + a, j + b, l), 1.414 if a and b else 1.0)
                     for a in (-1, 0, 1) for b in (-1, 0, 1) if a or b]
            k = j * NX + i
            if not vblock[0][k] and not vblock[1][k]:
                steps.append(((i, j, 1 - l), 15))
            for t, d in steps:
                x, y, tl = t
                if not (0 <= x < NX and 0 <= y < NY) or (block[tl][y * NX + x] and (x, y) not in todo):
                    continue
                if c + d < cost.get(t, 1e18):
                    cost[t] = c + d
                    prev[t] = s
                    heapq.heappush(heap, (c + d, t))
        assert found, f"배선 실패: {name}"
        path = [found]
        while path[-1] in prev:
            path.append(prev[path[-1]])
        todo.discard(found[:2])
        tree |= set(path) | {(found[0], found[1], 1 - found[2])}
        point = lambda s: exact.get(s[:2], (s[0] * GRID, s[1] * GRID))
        # 같은 방향의 칸은 하나의 선분으로 합침
        start = 0
        for n in range(1, len(path)):
            a, b = path[n - 1], path[n]
            if a[2] != b[2]:
                vias.append((name, point(a)))
                start = n
                continue
            end = n + 1 == len(path) or path[n + 1][2] != b[2] or \
                (path[n + 1][0] - b[0], path[n + 1][1] - b[1]) != (b[0] - a[0], b[1] - a[1]) or b[:2] in exact
            if end:
                tracks.append((name, b[2], point(path[start]), point(b), width))
                start = n


for name in ("SDA", "SCL", "BT_RXD", "D3_TX", "BT_TXD", "BTN1", "BTN2", "BTN3", "BUZZ", "+5V", "GND"):
    route(name)

LAYERS = (pn.F_Cu, pn.B_Cu)
for name, layer, p, q, width in tracks:
    if p == q:
        continue
    t = pn.PCB_TRACK(board)
    t.SetStart(vec(*p))
    t.SetEnd(vec(*q))
    t.SetWidth(mm(width))
    t.SetLayer(LAYERS[layer])
    t.SetNet(net(name))
    board.Add(t)
for name, p in vias:
    v = pn.PCB_VIA(board)
    v.SetPosition(vec(*p))
    v.SetWidth(mm(VIA_D))
    v.SetDrill(mm(VIA_DRILL))
    v.SetNet(net(name))
    board.Add(v)

path = os.path.join(HERE, "mypet.kicad_pcb")
pn.SaveBoard(path, board)
loaded = pn.LoadBoard(path)
pn.WriteDRCReport(loaded, os.path.join(HERE, "drc.txt"), pn.EDA_UNITS_MILLIMETRES, True)
print("tracks", len(tracks), "vias", len(vias))
