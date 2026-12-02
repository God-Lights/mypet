#!/usr/bin/env python3
"""BLE Pet 콘솔 (Linux, AT-09)"""
import asyncio
import os
import threading
import tkinter as tk
from tkinter import scrolledtext, ttk

from bleak import BleakClient, BleakScanner

CHAR = "0000ffe1-0000-1000-8000-00805f9b34fb"
MODEL = "claude-haiku-5-5"
PET_NAME = "Mong"
SYSTEM = f"""You are {PET_NAME}, a tiny, cheerful virtual pet living on a small OLED screen.
The user usually writes in Korean. Reply with exactly one line:
mood|english|korean
mood: h (happy), s (sleepy), n (normal)
english: ASCII only, at most 21 characters
korean: the same reply in short Korean"""


def parse(raw):
    """'mood|english|korean' -> (mood, oled, korean)"""
    lines = raw.strip().splitlines()
    parts = [p.strip() for p in (lines[0] if lines else "").split("|", 2)]
    if len(parts) != 3 or parts[0] not in ("h", "s", "n"):
        parts = ["n", raw, raw.strip()]
    oled = " ".join(parts[1].encode("ascii", "ignore").decode().split())[:21].strip()
    # 한 글자 h/s/n은 펌웨어가 표정 명령으로 해석함
    if oled in ("h", "s", "n"):
        oled += "."
    return parts[0], oled or "...", parts[2]


class App:
    def __init__(self, root):
        self.root = root
        self.client = None
        self.devices = []
        self.ai = None
        self.history = []
        self.chat_lock = asyncio.Lock()
        self.loop = asyncio.new_event_loop()
        threading.Thread(target=self.loop.run_forever, daemon=True).start()

        root.title("BLE Pet")
        top = ttk.Frame(root, padding=6)
        top.pack(fill="x")
        ttk.Button(top, text="스캔", command=lambda: self.run(self.scan())).pack(side="left")
        self.combo = ttk.Combobox(top, state="readonly", width=36)
        self.combo.pack(side="left", padx=4, fill="x", expand=True)
        ttk.Button(top, text="연결", command=self.on_connect).pack(side="left")
        ttk.Button(top, text="해제", command=lambda: self.run(self.disconnect())).pack(side="left")

        mid = ttk.Frame(root, padding=6)
        mid.pack(fill="x")
        for label, cmd in (("웃음", "h"), ("잠", "s"), ("보통", "n")):
            ttk.Button(mid, text=label, command=lambda c=cmd: self.run(self.send(c))).pack(side="left")
        self.entry = ttk.Entry(mid)
        self.entry.pack(side="left", padx=4, fill="x", expand=True)
        self.entry.bind("<Return>", self.on_send)
        ttk.Button(mid, text="전송", command=self.on_send).pack(side="left")

        bottom = ttk.Frame(root, padding=6)
        bottom.pack(fill="x")
        ttk.Label(bottom, text="대화").pack(side="left")
        self.chat_entry = ttk.Entry(bottom)
        self.chat_entry.pack(side="left", padx=4, fill="x", expand=True)
        self.chat_entry.bind("<Return>", self.on_chat)
        ttk.Button(bottom, text="말하기", command=self.on_chat).pack(side="left")

        self.out = scrolledtext.ScrolledText(root, height=14, state="disabled")
        self.out.pack(fill="both", expand=True, padx=6, pady=6)

    # 스레드 간 처리
    def ui(self, fn, *args):
        self.root.after(0, fn, *args)

    def log(self, text):
        def write():
            self.out.config(state="normal")
            self.out.insert("end", text + "\n")
            self.out.see("end")
            self.out.config(state="disabled")
        self.ui(write)

    def run(self, coro):
        def done(f):
            if f.exception():
                self.log(f"오류: {f.exception()!r}")
        asyncio.run_coroutine_threadsafe(coro, self.loop).add_done_callback(done)

    # UI 이벤트
    def on_connect(self):
        i = self.combo.current()
        if i >= 0:
            self.run(self.connect(self.devices[i]))

    def on_send(self, _event=None):
        text = self.entry.get().strip()
        if not text:
            return
        if not text.isascii() or len(text) > 21:
            self.log("영문/숫자 21자까지만 됨")
            return
        self.entry.delete(0, "end")
        self.run(self.send(text))

    def on_chat(self, _event=None):
        text = self.chat_entry.get().strip()
        if text:
            self.chat_entry.delete(0, "end")
            self.run(self.chat(text))

    # Claude
    async def chat(self, text):
        if not os.environ.get("ANTHROPIC_API_KEY"):
            self.log("ANTHROPIC_API_KEY 환경변수가 없음")
            return
        async with self.chat_lock:
            self.log("나: " + text)
            if self.ai is None:
                from anthropic import AsyncAnthropic
                self.ai = AsyncAnthropic()
            messages = self.history + [{"role": "user", "content": text}]
            res = await self.ai.messages.create(
                model=MODEL, max_tokens=300, system=SYSTEM, messages=messages)
            raw = "".join(b.text for b in res.content if b.type == "text")
            mood, oled, korean = parse(raw)
            self.history = (messages + [{"role": "assistant", "content": f"{mood}|{oled}|{korean}"}])[-10:]
            self.log(f"{PET_NAME}: {korean}")
            if self.client and self.client.is_connected:
                await self.send(mood)
                await asyncio.sleep(0.4)  # 화면 갱신 대기
                await self.send(oled)

    # BLE
    async def scan(self):
        self.log("스캔 중(5초)...")
        found = await BleakScanner.discover(timeout=5)
        self.devices = sorted(found, key=lambda d: d.name is None)

        def fill():
            self.combo["values"] = [f"{d.name or '?'}  {d.address}" for d in self.devices]
            if self.devices:
                self.combo.current(0)
        self.ui(fill)
        self.log(f"{len(found)}개 발견")

    async def connect(self, device):
        await self.disconnect()
        client = BleakClient(device, disconnected_callback=lambda _: self.log("연결 끊김"))
        await client.connect()
        try:
            await client.start_notify(CHAR, lambda _, data: self.log("← " + data.decode(errors="replace").strip()))
        except Exception:
            await client.disconnect()
            raise
        self.client = client
        self.log("연결됨")

    async def disconnect(self):
        if self.client and self.client.is_connected:
            await self.client.disconnect()
        self.client = None

    async def send(self, text):
        if not (self.client and self.client.is_connected):
            self.log("연결 먼저")
            return
        data = (text + "\n").encode("ascii")
        for i in range(0, len(data), 20):
            await self.client.write_gatt_char(CHAR, data[i:i + 20], response=False)
        self.log("→ " + text)

    def close(self):
        future = asyncio.run_coroutine_threadsafe(self.disconnect(), self.loop)
        try:
            future.result(timeout=3)
        except Exception:
            pass
        self.root.destroy()


if __name__ == "__main__":
    root = tk.Tk()
    app = App(root)
    root.protocol("WM_DELETE_WINDOW", app.close)
    root.mainloop()
