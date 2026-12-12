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

PY = sys.executable
HERE = os.path.dirname(os.path.abspath(__file__))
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
    started = []
    for svc in SERVICES:
        if port_open(svc["port"]):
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
