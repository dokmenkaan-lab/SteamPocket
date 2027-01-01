#!/usr/bin/env python3
"""
SteamPocket Gamepad WebSocket Bridge (Zero-dependency Python 3 stdlib)
Receives GamepadInputState JSON packets from the SteamPocket iOS app over WebSocket
(default ws://0.0.0.0:6081/gamepad) and translates them into X11 keyboard/mouse input
via xdotool inside a UTM / Linux Wine guest.
"""

import argparse
import asyncio
import base64
import hashlib
import json
import os
import shutil
import struct
import subprocess

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

BUTTON_KEYMAP = {
    "A": "Return",
    "B": "Escape",
    "X": "e",
    "Y": "r",
    "UP": "Up",
    "DOWN": "Down",
    "LEFT": "Left",
    "RIGHT": "Right",
    "L1": "q",
    "R1": "Tab",
    "L2": "Shift_L",
    "R2": "space",
    "START": "Escape",
    "SELECT": "m",
    "STEAM": "F12",
}


class X11InputDriver:
    def __init__(self, dry_run: bool = False):
        self.xdotool = shutil.which("xdotool")
        self.dry_run = dry_run or (self.xdotool is None)
        self.held_keys: set[str] = set()
        if self.dry_run:
            print("[SteamPocket Bridge] xdotool bulunamadı veya dry-run aktif; girdiler konsola yazılacak.")

    def apply_state(self, state: dict) -> None:
        desired: set[str] = set()
        for btn in state.get("buttons", []):
            key = BUTTON_KEYMAP.get(btn)
            if key:
                desired.add(key)

        lx = float(state.get("leftStickX", 0.0))
        ly = float(state.get("leftStickY", 0.0))
        if lx < -0.35:
            desired.add("a")
        elif lx > 0.35:
            desired.add("d")
        if ly > 0.35:
            desired.add("w")
        elif ly < -0.35:
            desired.add("s")

        for key in desired - self.held_keys:
            self._send_key("keydown", key)
        for key in self.held_keys - desired:
            self._send_key("keyup", key)
        self.held_keys = desired

        rx = float(state.get("rightStickX", 0.0))
        ry = float(state.get("rightStickY", 0.0))
        if abs(rx) > 0.2 or abs(ry) > 0.2:
            dx = int(rx * 18)
            dy = int(-ry * 18)
            self._move_mouse(dx, dy)

    def release_all(self) -> None:
        for key in list(self.held_keys):
            self._send_key("keyup", key)
        self.held_keys.clear()

    def handle_action(self, packet: dict) -> None:
        kind = packet.get("type")
        if kind == "mouse_move":
            self._move_mouse(int(packet.get("dx", 0)), int(packet.get("dy", 0)))
        elif kind == "mouse_click":
            btn = str(int(packet.get("mouseButton", 1)))
            if self.dry_run:
                print(f"[Input] click {btn}")
            else:
                subprocess.Popen([self.xdotool, "click", btn], env=os.environ.copy(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif kind == "key_tap":
            key = str(packet.get("key", "")).strip()
            if key:
                if self.dry_run:
                    print(f"[Input] key {key}")
                else:
                    subprocess.Popen([self.xdotool, "key", key], env=os.environ.copy(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _send_key(self, action: str, key: str) -> None:
        if self.dry_run:
            print(f"[Input] {action} {key}")
            return
        subprocess.Popen(
            [self.xdotool, action, key],
            env=os.environ.copy(),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def _move_mouse(self, dx: int, dy: int) -> None:
        if self.dry_run:
            return
        subprocess.Popen(
            [self.xdotool, "mousemove_relative", "--", str(dx), str(dy)],
            env=os.environ.copy(),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )


async def read_ws_frame(reader: asyncio.StreamReader) -> str | None:
    try:
        header = await reader.readexactly(2)
    except asyncio.IncompleteReadError:
        return None

    opcode = header[0] & 0x0F
    masked = (header[1] & 0x80) != 0
    length = header[1] & 0x7F

    if opcode == 0x8:  # Close frame
        return None

    if length == 126:
        length = struct.unpack("!H", await reader.readexactly(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", await reader.readexactly(8))[0]

    mask_key = await reader.readexactly(4) if masked else b""
    payload = await reader.readexactly(length)

    if masked:
        payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))

    if opcode == 0x1:
        return payload.decode("utf-8", errors="ignore")
    return ""


async def handle_client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter, driver: X11InputDriver) -> None:
    peer = writer.get_extra_info("peername")
    try:
        request = await reader.readuntil(b"\r\n\r\n")
        headers = {}
        for line in request.decode("utf-8", errors="ignore").split("\r\n")[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        ws_key = headers.get("sec-websocket-key")
        if not ws_key:
            writer.write(b"HTTP/1.1 400 Bad Request\r\n\r\n")
            await writer.drain()
            return

        accept = base64.b64encode(hashlib.sha1((ws_key + WS_GUID).encode()).digest()).decode()
        response = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
        )
        writer.write(response.encode())
        await writer.drain()
        print(f"[SteamPocket Bridge] İstemci bağlandı: {peer}")

        while True:
            msg = await read_ws_frame(reader)
            if msg is None:
                break
            if not msg:
                continue
            try:
                payload = json.loads(msg)
                if "type" in payload:
                    driver.handle_action(payload)
                else:
                    driver.apply_state(payload)
            except json.JSONDecodeError:
                pass
    except Exception as exc:
        print(f"[SteamPocket Bridge] Bağlantı sonlandı ({peer}): {exc}")
    finally:
        driver.release_all()
        writer.close()
        await writer.wait_closed()


async def main() -> None:
    parser = argparse.ArgumentParser(description="SteamPocket Gamepad WebSocket Bridge")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=6081)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    driver = X11InputDriver(dry_run=args.dry_run)
    server = await asyncio.start_server(lambda r, w: handle_client(r, w, driver), args.host, args.port)
    print(f"[SteamPocket Bridge] Dinleniyor: ws://{args.host}:{args.port}/gamepad")
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
