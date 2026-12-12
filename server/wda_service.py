"""
WDA 守护进程：等设备 -> 拉起 WebDriverAgent -> 转发到 127.0.0.1:8100 -> 循环保活
用法:  <python> wda_service.py [--install] [--once]
日志:  C:\\Users\\HUAWEI\\LumenAgent\\logs\\wda.log
"""
import os
import sys
import time
import json
import subprocess
import urllib.request

PY = sys.executable
HERE = os.path.dirname(os.path.abspath(__file__))
BUNDLE = os.environ.get("WDA_BUNDLE", "com.facebook.WebDriverAgentRunner.xctrunner")
IPA = os.path.join(HERE, "WebDriverAgentRunner.ipa")
LOG_DIR = os.environ.get("LUMEN_LOG", r"C:\Users\HUAWEI\LumenAgent\logs")
LOG = os.path.join(LOG_DIR, "wda.log")
PORT = int(os.environ.get("WDA_PORT", "8100"))


def log(msg):
    line = "[%s] %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
    print(line, flush=True)
    try:
        os.makedirs(LOG_DIR, exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass


def tv(*args, timeout=120):
    cmd = [PY, "-m", "tidevice"] + list(args)
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except subprocess.TimeoutExpired:
        return -1, "timeout"


def devices():
    rc, out = tv("list", timeout=40)
    rows = [l for l in out.splitlines() if l.strip() and not l.startswith("UDID")]
    return rows


def wda_status(timeout=5):
    try:
        with urllib.request.urlopen("http://127.0.0.1:%d/status" % PORT, timeout=timeout) as r:
            d = json.loads(r.read().decode("utf-8"))
        return bool(d.get("value", {}).get("ready", True))
    except Exception:
        return False


def start_wdaproxy():
    log("启动 tidevice wdaproxy (bundle=%s port=%d)" % (BUNDLE, PORT))
    return subprocess.Popen([PY, "-m", "tidevice", "wdaproxy", "-B", BUNDLE, "-p", str(PORT)],
                            stdout=open(os.path.join(LOG_DIR, "wdaproxy.log"), "ab"),
                            stderr=subprocess.STDOUT)


def maybe_install():
    if not os.path.exists(IPA):
        log("找不到 %s，跳过自动安装" % IPA)
        return
    rows = devices()
    if not rows:
        return
    log("尝试安装 WebDriverAgentRunner.ipa（需要已签名，未签会失败）")
    rc, out = tv("install", IPA, timeout=240)
    log("install rc=%s %s" % (rc, out.strip()[:300]))


def main():
    once = "--once" in sys.argv
    if "--install" in sys.argv:
        maybe_install()
    proc = None
    log("WDA 守护启动 bundle=%s" % BUNDLE)
    while True:
        try:
            rows = devices()
            if not rows:
                if proc and proc.poll() is None:
                    proc.kill()
                proc = None
                log("没有检测到设备，10 秒后重试（请用数据线连接 iPhone 并信任）")
                if once:
                    return 1
                time.sleep(10)
                continue
            if wda_status():
                if once:
                    log("WDA 已在线")
                    return 0
                time.sleep(15)
                continue
            if proc is None or proc.poll() is not None:
                proc = start_wdaproxy()
            ok = False
            for _ in range(24):
                time.sleep(5)
                if wda_status():
                    ok = True
                    break
                if proc.poll() is not None:
                    break
            if ok:
                log("WDA 已就绪: http://127.0.0.1:%d" % PORT)
            else:
                log("WDA 启动未成功，10 秒后重试（常见原因：ipa 未签名 / 未开开发者模式 / 需要重新登录 Apple ID）")
                if proc and proc.poll() is None:
                    proc.kill()
                proc = None
                if once:
                    return 1
                time.sleep(10)
            if once:
                return 0 if ok else 1
        except KeyboardInterrupt:
            break
        except Exception as e:
            log("异常: %s" % e)
            time.sleep(10)
    return 0


if __name__ == "__main__":
    sys.exit(main())
