"""
Lumen 服务看门狗：保证 relay(18899) / agent(8765) / wda-bridge(8766) / wda(8100) 都在跑。
用法:  <python> watchdog.py [--quiet]
设计成幂等：谁掉了就只拉起谁。可被计划任务每 5 分钟调用一次。
"""
import os
import sys
import time
import socket
import subprocess

PY = os.path.splitext(sys.executable)[0] + ".exe"
# 有 pythonw 就用它，保证子进程完全无窗口
_pyw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
if os.name == "nt" and os.path.exists(_pyw):
    PY = _pyw
HERE = os.path.dirname(os.path.abspath(__file__))
CREATE_NO_WINDOW = 0x08000000 if os.name == "nt" else 0
LOGDIR = os.environ.get("LUMEN_LOG", r"C:\Users\HUAWEI\LumenAgent\logs")
LLM_BASE = os.environ.get("LLM_BASE", "http://127.0.0.1:18899")
LLM_KEY = os.environ.get("LLM_KEY", "ofm-O5o4Cz-7-sQHGFgadzx0afQGBekd3N7O")
LLM_MODEL = os.environ.get("LLM_MODEL", "subq-savant-1.4-free")

SERVICES = [
    {"name": "agent", "port": 8765, "script": "agent_stdlib.py",
     "env": {"PORT": "8765", "LLM_BASE": LLM_BASE, "LLM_KEY": LLM_KEY, "LLM_MODEL": LLM_MODEL}},
    {"name": "wda-bridge", "port": 8766, "script": "wda_bridge.py",
     "env": {"PORT": "8766", "LLM_BASE": LLM_BASE, "LLM_KEY": LLM_KEY, "LLM_MODEL": LLM_MODEL}},
    {"name": "wda", "port": 8100, "script": "wda_service.py",
     "env": {}},
]


def port_open(p):
    s = socket.socket()
    s.settimeout(0.6)
    try:
        s.connect(("127.0.0.1", int(p)))
        return True
    except Exception:
        return False
    finally:
        try:
            s.close()
        except Exception:
            pass


def running_scripts():
    """返回当前正在运行的 python 进程的命令行（小写），用于判断脚本是否已在跑。"""
    if os.name == "nt":
        try:
            p = subprocess.run(
                ["powershell", "-NoProfile", "-Command",
                 "Get-CimInstance Win32_Process -Filter \"Name like '%python%'\" | "
                 "ForEach-Object { $_.CommandLine }"],
                capture_output=True, text=True, timeout=40, encoding="utf-8", errors="replace",
                creationflags=CREATE_NO_WINDOW)
            return (p.stdout or "").lower()
        except Exception:
            return ""
    try:
        p = subprocess.run(["ps", "-eo", "args"], capture_output=True, text=True, timeout=20)
        return (p.stdout or "").lower()
    except Exception:
        return ""


def alive(svc, procs):
    if svc["script"] in procs:
        return True
    return port_open(svc["port"])


def spawn(svc):
    os.makedirs(LOGDIR, exist_ok=True)
    env = dict(os.environ)
    env.update(svc.get("env", {}))
    env["PYTHONIOENCODING"] = "utf-8"
    out = open(os.path.join(LOGDIR, svc["name"] + ".log"), "ab")
    creationflags = 0
    if os.name == "nt":
        creationflags = 0x00000008 | 0x00000200  # DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP
    path = os.path.join(HERE, svc["script"])
    p = subprocess.Popen([PY, path], cwd=HERE, env=env, stdout=out, stderr=subprocess.STDOUT,
                         stdin=subprocess.DEVNULL, creationflags=creationflags)
    return p


def main():
    quiet = "--quiet" in sys.argv
    procs = running_scripts()
    started = []
    for svc in SERVICES:
        if alive(svc, procs):
            continue
        try:
            p = spawn(svc)
            started.append("%s(pid=%s)" % (svc["name"], p.pid))
        except Exception as e:
            started.append("%s FAILED %s" % (svc["name"], e))
    if started and not quiet:
        msg = "[%s] started: %s" % (time.strftime("%H:%M:%S"), ", ".join(started))
        print(msg)
        try:
            with open(os.path.join(LOGDIR, "watchdog.log"), "a", encoding="utf-8") as f:
                f.write(msg + "\n")
        except Exception:
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
