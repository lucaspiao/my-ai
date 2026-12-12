"""
WDA 守护进程（第二版）
等设备 -> 用 pymobiledevice3 拉起 WebDriverAgent（iOS 17+ 免 root）-> 转发 8100 -> 保活
pymobiledevice3 不行时自动退回 tidevice。

用法:  <python> wda_service.py [--once] [--backend auto|pym3|tidevice] [--install]
日志:  C:\\Users\\HUAWEI\\LumenAgent\\logs\\wda.log
"""
import os
import sys
import json
import time
import socket
import subprocess
import urllib.request

PY = sys.executable
_pyw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
if os.name == "nt" and os.path.exists(_pyw):
    PY = _pyw  # 无窗口
CREATE_NO_WINDOW = 0x08000000 if os.name == "nt" else 0
HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE = os.environ.get("WDA_BUNDLE", "com.facebook.WebDriverAgentRunner.xctrunner")
IPA = os.path.join(HERE, "WebDriverAgentRunner.ipa")
LOG_DIR = os.environ.get("LUMEN_LOG", r"C:\Users\HUAWEI\LumenAgent\logs")
LOG = os.path.join(LOG_DIR, "wda.log")
PORT = int(os.environ.get("WDA_PORT", "8100"))
BACKEND = os.environ.get("WDA_BACKEND", "auto")


def log(msg):
    line = "[%s] %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
    print(line, flush=True)
    try:
        os.makedirs(LOG_DIR, exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass


def popen_log(name, args, env=None):
    os.makedirs(LOG_DIR, exist_ok=True)
    f = open(os.path.join(LOG_DIR, name + ".log"), "ab")
    e = dict(os.environ)
    if env:
        e.update(env)
    e["PYTHONIOENCODING"] = "utf-8"
    flags = CREATE_NO_WINDOW | (0x00000008 | 0x00000200 if os.name == "nt" else 0)
    return subprocess.Popen([PY, "-m"] + args, cwd=HERE, env=e, stdout=f,
                            stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                            creationflags=flags)


def run(args, timeout=90):
    try:
        p = subprocess.run([PY, "-m"] + args, capture_output=True, text=True, timeout=timeout,
                           encoding="utf-8", errors="replace",
                           creationflags=CREATE_NO_WINDOW)
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except subprocess.TimeoutExpired:
        return -1, "timeout"
    except Exception as e:
        return -2, str(e)


def have(mod):
    rc, _ = run(["pip", "show", mod], timeout=40)
    return rc == 0


def pym3_devices():
    rc, out = run(["pymobiledevice3", "usbmux", "list"], timeout=40)
    try:
        data = json.loads(out[out.find("["):]) if "[" in out else []
    except Exception:
        data = []
    return [d for d in data if d.get("DeviceName") or d.get("SerialNumber")]


def tid_devices():
    rc, out = run(["tidevice", "list"], timeout=40)
    return [l for l in out.splitlines() if l.strip() and not l.startswith("UDID")]


def wda_status(timeout=4):
    try:
        with urllib.request.urlopen("http://127.0.0.1:%d/status" % PORT, timeout=timeout) as r:
            d = json.loads(r.read().decode("utf-8"))
        return bool(d.get("value", {}).get("ready", True))
    except Exception:
        return False


def port_open(p):
    s = socket.socket()
    s.settimeout(0.5)
    try:
        s.connect(("127.0.0.1", int(p)))
        return True
    except Exception:
        return False
    finally:
        s.close()


def start_pym3():
    """返回子进程列表：xcuitest + 端口转发"""
    procs = []
    if not port_open(PORT):
        procs.append(popen_log("pym3-forward", ["pymobiledevice3", "usbmux", "forward",
                                                str(PORT), str(PORT)]))
    procs.append(popen_log("pym3-xcuitest", ["pymobiledevice3", "developer", "dvt", "xcuitest",
                                             BUNDLE, "--userspace"]))
    return procs


def start_tidevice():
    return [popen_log("wdaproxy", ["tidevice", "wdaproxy", "-B", BUNDLE, "-p", str(PORT)])]


def kill_all(procs):
    for p in procs:
        try:
            if p and p.poll() is None:
                p.kill()
        except Exception:
            pass


def main():
    once = "--once" in sys.argv
    backend = BACKEND
    for i, a in enumerate(sys.argv):
        if a == "--backend" and i + 1 < len(sys.argv):
            backend = sys.argv[i + 1]

    log("WDA 守护启动 backend=%s bundle=%s" % (backend, BUNDLE))
    procs = []
    last_try = 0
    while True:
        try:
            if wda_status():
                if once:
                    log("WDA 已在线")
                    return 0
                time.sleep(15)
                continue

            pym3 = have("pymobiledevice3")
            tids = tid_devices()
            devs = pym3_devices() if pym3 else []

            if not devs and not tids:
                if procs:
                    kill_all(procs)
                    procs = []
                log("没有检测到设备（10 秒后重试）：请数据线连 iPhone、解锁并信任；"
                    "也支持同一 WiFi 下已配对过的情况")
                if once:
                    return 1
                time.sleep(10)
                continue

            if time.time() - last_try < 12:
                time.sleep(4)
                continue
            last_try = time.time()

            names = [d.get("DeviceName") for d in devs] if devs else tids
            log("检测到设备: %s；开始拉起 WDA" % (names,))
            kill_all(procs)
            procs = []

            use_pym3 = pym3 and backend in ("auto", "pym3")
            if use_pym3:
                procs = start_pym3()
            elif tids:
                procs = start_tidevice()
            else:
                log("当前环境没有可用的 WDA 启动后端（pymobiledevice3 / tidevice 都不可用）")
                time.sleep(15)
                continue

            ok = False
            for _ in range(30):
                time.sleep(4)
                if wda_status():
                    ok = True
                    break
                if all(p.poll() is not None for p in procs):
                    break

            if ok:
                log("WDA 已就绪: http://127.0.0.1:%d" % PORT)
                if once:
                    return 0
            else:
                log("WDA 启动失败。排查顺序："
                    "① WDA ipa 是否用带 UI Automation 权限的方式重签过；"
                    "② 手机设置-隐私与安全性-开发者模式是否打开；"
                    "③ 看 %s\\pym3-xcuitest.log 的报错" % LOG_DIR)
                kill_all(procs)
                procs = []
                if once:
                    return 1
                time.sleep(15)
        except KeyboardInterrupt:
            break
        except Exception as e:
            log("异常: %s" % e)
            time.sleep(10)
    kill_all(procs)
    return 0


if __name__ == "__main__":
    sys.exit(main())
