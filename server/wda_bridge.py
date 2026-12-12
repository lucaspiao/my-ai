"""
Lumen WDA Bridge —— 手机屏幕控制桥接（零依赖，只用标准库 + Pillow 可选）
运行:  <python> wda_bridge.py
默认:  0.0.0.0:8766  ->  WDA: http://127.0.0.1:8100

接口:
  GET  /health                  {"ok":true,"wda":true,"session":"..."}
  GET  /shot                    PNG 手机截图
  GET  /ui                      精简 UI 树 [{label,type,rect:[x,y,w,h],center:[x,y]}]
  GET  /apps                    已安装 app 列表
  POST /session                 新建 WDA 会话
  POST /tap        {x,y}
  POST /double     {x,y}
  POST /longpress  {x,y,duration}
  POST /swipe      {x1,y1,x2,y2,duration}
  POST /type       {text}
  POST /press      {key|name}
  POST /home
  POST /launch     {bundleId}
  POST /tap_text   {text}       按文字找元素并点击（最稳）
  POST /wait_text  {text,timeout}
  POST /task       {goal,max_steps}   LLM 视觉循环（手机）
  GET  /task/<id>
  GET  /tasks
  POST /llm        {messages}          透传给 App 的通用对话
"""
import os
import io
import re
import json
import time
import uuid
import base64
import threading
import urllib.request
import urllib.error
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WDA = os.environ.get("WDA_URL", "http://127.0.0.1:8100").rstrip("/")
PORT = int(os.environ.get("PORT", "8766"))
LLM_BASE = os.environ.get("LLM_BASE", "http://127.0.0.1:18899").rstrip("/")
LLM_KEY = os.environ.get("LLM_KEY", "")
LLM_MODEL = os.environ.get("LLM_MODEL", "subq-savant-1.4-free")

TASKS = {}
LOCK = threading.Lock()
STATE = {"session": None, "session_ts": 0, "wda": False}


# ---------------- WDA 底层 ----------------

def wda_call(method, path, body=None, timeout=40, raw=False):
    url = WDA + path
    data = None
    headers = {"Content-Type": "application/json"}
    if body is not None:
        data = json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            buf = r.read()
    except urllib.error.HTTPError as e:
        raise RuntimeError("WDA %s %s -> %s %s" % (method, path, e.code, e.read()[:200]))
    if raw:
        return buf
    try:
        return json.loads(buf.decode("utf-8"))
    except Exception:
        return {"raw": buf[:200]}


def wda_up():
    try:
        d = wda_call("GET", "/status", timeout=5)
        STATE["wda"] = bool(d.get("value", {}).get("ready", True))
        return True, d.get("value", {}).get("build")
    except Exception as e:
        STATE["wda"] = False
        return False, str(e)


def ensure_session(force=False):
    now = time.time()
    if not force and STATE["session"] and now - STATE["session_ts"] < 300:
        return STATE["session"]
    last = None
    for caps in ({}, {"capabilities": {"alwaysMatch": {"shouldUseSingletonTestManager": True}}}):
        try:
            r = wda_call("POST", "/session", {"capabilities": caps.get("capabilities", {})})
            sid = (r.get("sessionId") or r.get("value", {}).get("sessionId")
                   or (r.get("value") or {}).get("sessionId"))
            if not sid and isinstance(r.get("value"), str):
                sid = r["value"]
            if sid:
                STATE["session"] = sid
                STATE["session_ts"] = time.time()
                return sid
            last = r
        except Exception as e:
            last = e
    raise RuntimeError("cannot create WDA session: %s" % (last,))


def S(path):
    return "/session/" + ensure_session() + path


def act(method, path, body=None, timeout=40):
    """先按带 session 的路径调用，失败时退回不带 session 的旧接口。"""
    try:
        return wda_call(method, S(path), body, timeout)
    except Exception:
        return wda_call(method, path, body, timeout)


def shot_png():
    try:
        b = wda_call("GET", "/screenshot", raw=True, timeout=30)
        d = json.loads(b.decode("utf-8"))
        return base64.b64decode(d["value"])
    except Exception:
        b = wda_call("GET", S("/screenshot"), raw=True, timeout=30)
        d = json.loads(b.decode("utf-8"))
        return base64.b64decode(d["value"])


# ---------------- 操作 ----------------

def tap(x, y):
    return act("POST", "/wda/tap/0", {"x": int(x), "y": int(y)})


def double_tap(x, y):
    try:
        return act("POST", "/wda/doubleTap", {"x": int(x), "y": int(y)})
    except Exception:
        tap(x, y)
        time.sleep(0.12)
        return tap(x, y)


def long_press(x, y, duration=1.0):
    x, y, duration = int(x), int(y), float(duration)
    return act("POST", "/wda/touchAndHold", {"x": x, "y": y, "duration": duration})


def swipe(x1, y1, x2, y2, duration=0.3):
    body = {"fromX": int(x1), "fromY": int(y1), "toX": int(x2), "toY": int(y2),
            "duration": float(duration)}
    return act("POST", "/wda/dragfromtoforduration", body)


def type_text(text):
    return act("POST", "/wda/keys", {"value": list(str(text))})


def press(key):
    name = str(key).lower()
    if name in ("home", "volumeup", "volumedown"):
        return act("POST", "/wda/pressButton", {"name": name})
    return act("POST", "/wda/pressButton", {"name": name})


def launch(bundle_id):
    return act("POST", "/wda/apps/launch", {"bundleId": bundle_id})


def active_app():
    try:
        return act("GET", "/wda/activeAppInfo")
    except Exception as e:
        return {"error": str(e)}


def source_xml():
    try:
        return act("GET", "/source?format=xml", timeout=45)["value"]
    except Exception:
        r = wda_call("GET", "/source?format=xml", timeout=45)
        return r.get("value", "")


def parse_ui(xml):
    out = []
    if not xml:
        return out
    try:
        root = ET.fromstring(xml)
    except Exception:
        return out
    for el in root.iter():
        attrs = el.attrib
        if "x" not in attrs:
            continue
        try:
            x, y = int(float(attrs["x"])), int(float(attrs["y"]))
            w, h = int(float(attrs.get("width", 0))), int(float(attrs.get("height", 0)))
        except Exception:
            continue
        label = (attrs.get("name") or "").strip()
        value = (attrs.get("label") or "").strip()
        typ = attrs.get("type") or ""
        if not label and not value:
            continue
        if w <= 0 or h <= 0:
            continue
        out.append({"label": label, "value": value, "type": typ.replace("XCUIElementType", ""),
                    "rect": [x, y, w, h], "center": [x + w // 2, y + h // 2]})
    return out


def find_ui(text, ui=None):
    ui = ui or parse_ui(source_xml())
    t = (text or "").strip().lower()
    if not t:
        return []
    hits = [e for e in ui if t == e["label"].lower() or t == e["value"].lower()]
    if not hits:
        hits = [e for e in ui if t in e["label"].lower() or t in e["value"].lower()]
    return hits


def tap_text(text):
    hits = find_ui(text)
    if not hits:
        return False, "not found: %s" % text
    h = hits[0]
    tap(h["center"][0], h["center"][1])
    return True, h


# ---------------- LLM ----------------

def llm_chat(messages, model=None, max_tokens=500):
    body = json.dumps({"model": model or LLM_MODEL, "messages": messages,
                       "temperature": 0.2, "max_tokens": max_tokens}).encode("utf-8")
    req = urllib.request.Request(
        LLM_BASE + "/chat/completions", data=body,
        headers={"Content-Type": "application/json",
                 "Authorization": "Bearer " + LLM_KEY})
    with urllib.request.urlopen(req, timeout=180) as r:
        data = json.loads(r.read().decode("utf-8"))
    return data["choices"][0]["message"]["content"]


def parse_json(text):
    s = (text or "").strip()
    s = re.sub(r"^```(?:json)?|```$", "", s, flags=re.M).strip()
    a, b = s.find("{"), s.rfind("}")
    if a < 0 or b < 0:
        raise ValueError("no json")
    return json.loads(s[a:b + 1])


PHONE_SYSTEM = (
    "你是 iPhone 屏幕操作智能体。根据目标和当前手机截图 + 可点击元素列表，决定下一步。"
    "只输出 JSON：{\"thought\":\"...\",\"action\":\"tap|double|longpress|swipe|type|press|home|launch|wait|done\","
    "\"x\":0,\"y\":0,\"x2\":0,\"y2\":0,\"text\":\"\",\"key\":\"\",\"bundleId\":\"\",\"amount\":1}。"
    "坐标用截图像素。有元素列表时优先用其 center 坐标。"
    "任务完成用 done。禁止支付、转账、删除账户等危险操作，遇到就 done 并说明。"
)


def do_phone_action(a):
    t = a.get("action") or a.get("type")
    if t == "tap":
        tap(a.get("x", 0), a.get("y", 0))
    elif t == "double":
        double_tap(a.get("x", 0), a.get("y", 0))
    elif t == "longpress":
        long_press(a.get("x", 0), a.get("y", 0), a.get("duration", 1.0))
    elif t == "swipe":
        swipe(a.get("x", 0), a.get("y", 0), a.get("x2", 0), a.get("y2", 0),
              a.get("duration", 0.3))
    elif t == "type":
        type_text(a.get("text", ""))
    elif t == "press":
        press(a.get("key", "home"))
    elif t == "home":
        press("home")
    elif t == "launch":
        launch(a.get("bundleId"))
    elif t == "wait":
        time.sleep(min(float(a.get("amount", 1)), 10))
    elif t == "done":
        pass
    else:
        raise ValueError("unknown action: %s" % t)
    return True


def run_task(tid, goal, max_steps, model):
    task = TASKS[tid]
    task["status"] = "running"
    history = []
    started = time.time()
    try:
        for i in range(int(max_steps or 10)):
            if time.time() - started > 900:
                task["status"] = "timeout"
                task["error"] = "超过 15 分钟自动停止"
                return
            b64 = base64.b64encode(shot_png()).decode()
            ui = parse_ui(source_xml())
            brief = [{"l": e["label"] or e["value"], "c": e["center"], "t": e["type"]}
                     for e in ui[:80]]
            hint = ""
            if len(history) >= 2 and history[-1] == history[-2]:
                hint = ("\n注意：上一步动作和再上一步完全一样，说明没生效。"
                        "请换个做法（比如先滑动、或点别的元素、或等待）。")
            msgs = [
                {"role": "system", "content": PHONE_SYSTEM},
                {"role": "user", "content": [
                    {"type": "text", "text": "目标：%s\n第 %d 步。可点击元素(JSON)：%s%s\n请给出下一步。"
                     % (goal, i + 1, json.dumps(brief, ensure_ascii=False), hint)},
                    {"type": "image_url", "image_url": {"url": "data:image/png;base64," + b64}},
                ]},
            ]
            step = parse_json(llm_chat(msgs, model))
            task["steps"].append(step)
            task["updated"] = time.time()
            sig = json.dumps({k: step.get(k) for k in ("action", "x", "y", "x2", "y2", "text")},
                             sort_keys=True)
            history.append(sig)
            if len(history) >= 4 and len(set(history[-4:])) == 1:
                task["status"] = "stuck"
                task["error"] = "连续 4 步相同动作，已自动停止"
                return
            if step.get("action") == "done":
                task["status"] = "done"
                return
            do_phone_action(step)
            time.sleep(0.7)
        task["status"] = "max_steps"
    except Exception as e:
        task["status"] = "error"
        task["error"] = str(e)
    finally:
        task["updated"] = time.time()


# ---------------- HTTP ----------------

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body, ctype="application/json"):
        if not isinstance(body, (bytes, bytearray)):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "*")
        self.send_header("Access-Control-Allow-Methods", "GET,POST,OPTIONS")
        self.end_headers()
        try:
            self.wfile.write(body)
        except Exception:
            pass

    def _json(self, code, obj):
        self._send(code, json.dumps(obj, ensure_ascii=False))

    def do_OPTIONS(self):
        self._json(200, {"ok": True})

    def do_GET(self):
        p = self.path.split("?")[0]
        try:
            if p == "/health":
                ok, info = wda_up()
                self._json(200, {"ok": True, "wda": ok, "wda_info": info,
                                 "session": STATE["session"], "port": PORT})
            elif p == "/shot":
                self._send(200, shot_png(), "image/png")
            elif p == "/ui":
                ui = parse_ui(source_xml())
                self._json(200, {"count": len(ui), "elements": ui})
            elif p == "/apps":
                r = act("GET", "/wda/apps/list")
                self._json(200, r)
            elif p == "/active":
                self._json(200, active_app())
            elif p == "/tasks":
                self._json(200, sorted(TASKS.values(), key=lambda x: -x["created"])[:50])
            elif p.startswith("/task/"):
                tid = p.split("/")[-1]
                self._json(200 if tid in TASKS else 404,
                           TASKS.get(tid, {"error": "not found"}))
            else:
                self._json(404, {"error": "not found"})
        except Exception as e:
            self._json(500, {"error": str(e)})

    def do_POST(self):
        p = self.path.split("?")[0]
        try:
            n = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(n).decode("utf-8")) if n else {}
        except Exception:
            body = {}
        try:
            if p == "/session":
                self._json(200, {"session": ensure_session(force=True)})
            elif p == "/tap":
                tap(body.get("x", 0), body.get("y", 0))
                self._json(200, {"ok": True})
            elif p == "/double":
                double_tap(body.get("x", 0), body.get("y", 0))
                self._json(200, {"ok": True})
            elif p == "/longpress":
                long_press(body.get("x", 0), body.get("y", 0), body.get("duration", 1.0))
                self._json(200, {"ok": True})
            elif p == "/swipe":
                swipe(body.get("x1", 0), body.get("y1", 0), body.get("x2", 0),
                      body.get("y2", 0), body.get("duration", 0.3))
                self._json(200, {"ok": True})
            elif p == "/type":
                type_text(body.get("text", ""))
                self._json(200, {"ok": True})
            elif p == "/press":
                press(body.get("key") or body.get("name") or "home")
                self._json(200, {"ok": True})
            elif p == "/home":
                press("home")
                self._json(200, {"ok": True})
            elif p == "/launch":
                self._json(200, launch(body.get("bundleId", "")))
            elif p == "/tap_text":
                ok, info = tap_text(body.get("text", ""))
                self._json(200 if ok else 404, {"ok": ok, "info": info})
            elif p == "/wait_text":
                need = (body.get("text") or "").lower()
                deadline = time.time() + float(body.get("timeout", 10))
                found = None
                while time.time() < deadline:
                    hits = find_ui(need)
                    if hits:
                        found = hits[0]
                        break
                    time.sleep(0.8)
                self._json(200 if found else 408, {"ok": bool(found), "info": found})
            elif p == "/task":
                tid = uuid.uuid4().hex[:8]
                TASKS[tid] = {"id": tid, "goal": body.get("goal", ""), "status": "queued",
                              "steps": [], "created": time.time(), "updated": time.time()}
                threading.Thread(target=run_task,
                                 args=(tid, body.get("goal", ""),
                                       body.get("max_steps", 10), body.get("model")),
                                 daemon=True).start()
                self._json(200, TASKS[tid])
            elif p == "/llm":
                msgs = body.get("messages") or []
                self._json(200, {"text": llm_chat(msgs, body.get("model"),
                                                  body.get("max_tokens", 800))})
            else:
                self._json(404, {"error": "not found"})
        except Exception as e:
            self._json(500, {"error": str(e)})


if __name__ == "__main__":
    ok, info = wda_up()
    print("[WDA Bridge] port=%d wda=%s (%s) llm=%s" % (PORT, ok, info, LLM_MODEL))
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
