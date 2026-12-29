#!/usr/bin/env python3
"""Plays Telegram on this computer, to try the evening message without a bot.

    python3 scripts/pretend-telegram.py                    # on port 8200

Then start the server and its worker with

    export TELEGRAM_API_URL=http://localhost:8200
    export TELEGRAM_BOT_TOKEN=7300000001:this-is-a-pretend-key-not-a-real

and open http://localhost:8200: a chat with the bot, as a person's phone shows
it. Write the number from the app there, or open
http://localhost:8200/?start=THE-NUMBER, which is what the app's link does.

It knows only what Suqe asks of Telegram (backend/app/services/telegram.py),
keeps everything in memory, and is for trying things out and taking pictures.
Scripts can use it too:

    POST /chat/777   {"text": "/start 12345678", "name": "Abebe"}
    GET  /chat/777   everything said in that chat
    POST /chat/777   {"block": true}
"""

from __future__ import annotations

import argparse
import json
import re
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import count

KEY = "7300000001:this-is-a-pretend-key-not-a-real"

PAGE = """<!doctype html>
<html lang="am">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pretend Telegram</title>
<style>
  * { box-sizing: border-box; margin: 0; }
  body { font: 16px/1.4 "Noto Sans Ethiopic", "Noto Sans", system-ui, sans-serif;
         height: 100dvh; display: flex; flex-direction: column; background: #d5dfc9; color: #111; }
  header { display: flex; align-items: center; gap: 12px; padding: 10px 14px; background: #fff;
           box-shadow: 0 1px 2px #0002; }
  header i { width: 42px; height: 42px; border-radius: 50%; background: #0b6b53; color: #fff;
             display: grid; place-items: center; font-style: normal; font-weight: 700; }
  header b { display: block; } header span { color: #7a8a94; font-size: 14px; }
  main { flex: 1; overflow-y: auto; padding: 12px; display: flex; flex-direction: column; gap: 8px; }
  .said { max-width: min(88%, 420px); }
  .said p { background: #fff; border-radius: 4px 16px 16px 16px; padding: 8px 12px;
            white-space: pre-wrap; overflow-wrap: anywhere; box-shadow: 0 1px 1px #0001;
            display: flow-root; }
  .said time { float: right; margin: 8px 0 0 12px; font-size: 12px; color: #8b99a2; }
  .said a.key { display: block; margin-top: 4px; padding: 9px; border-radius: 10px; text-align: center;
            background: #4f7a4480; color: #fff; font-weight: 600; text-decoration: none; }
  .mine { align-self: flex-end; } .mine p { background: #e1fec6; border-radius: 16px 4px 16px 16px; }
  .mine time { color: #5fa04e; }
  form { display: flex; gap: 8px; padding: 8px; background: #fff; }
  input { flex: 1; border: 0; outline: 0; font: inherit; padding: 8px; }
  button { font: inherit; border: 0; border-radius: 10px; padding: 11px 16px; background: #fff; cursor: pointer; }
  form button { color: #2f8fd8; font-weight: 600; }
  #keys { padding: 6px; background: #e6ebee; display: grid; gap: 6px; }
  #keys:empty { display: none; } #keys button { width: 100%; box-shadow: 0 1px 1px #0003; }
</style>
<header><i>ሱ</i><div><b>ሱቄ</b><span>bot</span></div></header>
<main></main>
<form><input placeholder="Message" autocomplete="off"><button>Send</button></form>
<div id="keys"></div>
<script>
  const at = new URLSearchParams(location.search);
  const chat = "/chat/" + (at.get("chat") || 777), name = at.get("name") || "Abebe";
  // For a picture: only so many of the newest, at a time that suits it.
  const last = Number(at.get("last")) || 0, clock = at.get("clock");
  const write = (text) => fetch(chat, { method: "POST", body: JSON.stringify({ text, name }) }).then(look);
  let shown = -1;
  async function look() {
    const said = await (await fetch(chat)).json();
    if (said.length === shown) return;
    shown = said.length;
    const main = document.querySelector("main"), keys = document.querySelector("#keys");
    main.replaceChildren(...said.slice(-last).map((one) => {
      const box = document.createElement("div"), p = document.createElement("p");
      box.className = one.mine ? "said mine" : "said";
      if (one.mine) p.textContent = one.text; else p.innerHTML = one.text;
      const time = document.createElement("time");
      time.textContent = clock || one.at; p.append(time); box.append(p);
      for (const row of one.keys?.inline_keyboard ?? []) for (const key of row) {
        const a = document.createElement("a");
        a.className = "key"; a.href = key.url; a.textContent = key.text; box.append(a);
      }
      return box;
    }));
    const asked = said.findLast((one) => one.keys?.keyboard);
    keys.replaceChildren(...(asked?.keys.keyboard ?? []).flat().map((key) => {
      const button = document.createElement("button");
      button.textContent = key.text; button.onclick = () => write(key.text); return button;
    }));
    main.scrollTop = main.scrollHeight;
  }
  document.forms[0].onsubmit = (event) => {
    event.preventDefault();
    const box = document.querySelector("input");
    if (box.value.trim()) write(box.value); box.value = "";
  };
  const start = at.get("start");
  if (start) { history.replaceState(null, "", "/?chat=" + (at.get("chat") || 777)); write("/start " + start); }
  look(); setInterval(look, 700);
</script>
</html>
"""


class Telegram:
    """What Telegram would know."""

    def __init__(self, key: str, username: str) -> None:
        self.key = key
        self.me = {"id": int(key.split(":")[0]), "is_bot": True, "first_name": "ሱቄ", "username": username}
        self.chats: dict[int, list[dict]] = {}
        self.blocked: set[int] = set()
        self.updates: list[dict] = []
        self.kept: dict[tuple, object] = {}
        self.numbers = count(1)
        self.news = threading.Condition()

    def happens(self, what: dict) -> None:
        with self.news:
            self.updates.append({"update_id": next(self.numbers), **what})
            self.news.notify_all()

    def writes(self, chat_id: int, text: str, name: str) -> None:
        chat = {"id": chat_id, "type": "private", "first_name": name}
        self.say(chat_id, text, mine=True)
        self.happens({"message": {"message_id": 1, "date": int(time.time()), "chat": chat, "text": text}})

    def blocks(self, chat_id: int) -> None:
        self.blocked.add(chat_id)
        chat = {"id": chat_id, "type": "private"}
        self.happens({"my_chat_member": {"chat": chat, "new_chat_member": {"status": "kicked"}}})

    def say(self, chat_id: int, text: str, *, mine: bool = False, keys: dict | None = None) -> None:
        said = {"mine": mine, "text": text, "keys": keys, "at": time.strftime("%H:%M")}
        self.chats.setdefault(chat_id, []).append(said)

    def answer(self, method: str, asked: dict) -> tuple[int, object]:
        """What Telegram's Bot API answers: (200, result) or (code, why not)."""
        if method == "getMe":
            return 200, self.me
        if method == "getUpdates":
            return 200, self.wait(asked.get("offset") or 0, asked.get("timeout") or 0)
        if method == "sendMessage":
            chat_id = asked["chat_id"]
            if chat_id in self.blocked:
                return 403, "Forbidden: bot was blocked by the user"
            if chat_id not in self.chats:
                return 400, "Bad Request: chat not found"
            self.say(chat_id, asked["text"], keys=asked.get("reply_markup"))
            return 200, {"message_id": 1}
        if method == "deleteWebhook":
            return 200, True
        if (kept := re.fullmatch(r"(get|set)(My\w+)", method)) is not None:
            about = (kept.group(2), asked.pop("language_code", None))
            if kept.group(1) == "set":
                self.kept[about] = asked.get("commands", asked)
                return 200, True
            return 200, self.kept.get(about, [] if about[0] == "MyCommands" else {})
        return 404, "Not Found"

    def wait(self, offset: int, seconds: float) -> list[dict]:
        until = time.monotonic() + seconds
        with self.news:
            while True:
                new = [one for one in self.updates if one["update_id"] >= offset]
                left = until - time.monotonic()
                if new or left <= 0:
                    self.updates = new
                    return new
                self.news.wait(left)


class Handler(BaseHTTPRequestHandler):
    telegram: Telegram
    protocol_version = "HTTP/1.1"

    def log_message(self, *_) -> None:
        pass

    def reply(self, code: int, body: str, kind: str = "application/json") -> None:
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", f"{kind}; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def asked(self) -> dict:
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        return json.loads(body or b"{}")

    def do_GET(self) -> None:
        path = self.path.split("?")[0]
        if (chat := re.fullmatch(r"/chat/(-?\d+)", path)) is not None:
            self.reply(200, json.dumps(self.telegram.chats.get(int(chat.group(1)), []), ensure_ascii=False))
        elif path == "/":
            self.reply(200, PAGE, "text/html")
        else:
            self.reply(404, "{}")

    def do_POST(self) -> None:
        asked = self.asked()
        if (chat := re.fullmatch(r"/chat/(-?\d+)", self.path)) is not None:
            if asked.get("block"):
                self.telegram.blocks(int(chat.group(1)))
            else:
                self.telegram.writes(int(chat.group(1)), asked["text"], asked.get("name") or "Abebe")
            self.reply(200, "{}")
            return
        found = re.fullmatch(r"/bot([^/]+)/(\w+)", self.path)
        if found is None:
            self.reply(404, json.dumps({"ok": False, "error_code": 404, "description": "Not Found"}))
            return
        code, result = (
            self.telegram.answer(found.group(2), asked)
            if found.group(1) == self.telegram.key
            else (401, "Unauthorized")
        )
        if code == 200:
            self.reply(200, json.dumps({"ok": True, "result": result}, ensure_ascii=False))
        else:
            self.reply(code, json.dumps({"ok": False, "error_code": code, "description": result}))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--port", type=int, default=8200)
    parser.add_argument("--key", default=KEY, help="the only key it knows a bot by")
    parser.add_argument("--username", default="suqe_test_bot")
    args = parser.parse_args()
    Handler.telegram = Telegram(args.key, args.username)
    print(f"Pretend Telegram on http://localhost:{args.port}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
