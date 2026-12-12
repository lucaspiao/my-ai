"""
My AI 中转站（OpenAI 兼容代理 + 本地缓存，减少重复请求消耗）
用法:
  设置环境变量 UPSTREAM_BASE / UPSTREAM_KEY，然后: python relay.py
手机 App 里 Base URL 填: http://<电脑IP>:8787
"""
import os
import json
import hashlib
import time
from pathlib import Path

import httpx
from fastapi import FastAPI, Request
from fastapi.responses import StreamingResponse, JSONResponse

UPSTREAM = os.environ.get("UPSTREAM_BASE", "https://api.deepseek.com").rstrip("/")
UPSTREAM_KEY = os.environ.get("UPSTREAM_KEY", "")
PORT = int(os.environ.get("PORT", "8787"))
CACHE_DIR = Path(os.environ.get("CACHE_DIR", str(Path(__file__).parent / "cache")))
CACHE_DIR.mkdir(parents=True, exist_ok=True)
CACHE_TTL = int(os.environ.get("CACHE_TTL", "86400"))

app = FastAPI(title="MyAI Relay")
_client = httpx.AsyncClient(timeout=180)


def _cache_key(body: dict) -> str:
    return hashlib.sha256(
        json.dumps(body, sort_keys=True, ensure_ascii=False).encode("utf-8")
    ).hexdigest()


def _cache_get(key: str):
    p = CACHE_DIR / f"{key}.json"
    if not p.exists():
        return None
    if time.time() - p.stat().st_mtime > CACHE_TTL:
        return None
    try:
        return json.loads(p.read_text("utf-8"))
    except Exception:
        return None


def _cache_put(key: str, data: dict):
    try:
        (CACHE_DIR / f"{key}.json").write_text(
            json.dumps(data, ensure_ascii=False), "utf-8"
        )
    except Exception:
        pass


def _headers(req: Request):
    token = UPSTREAM_KEY or req.headers.get("authorization", "").replace("Bearer ", "")
    return {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json",
    }


@app.get("/health")
async def health():
    hits = len(list(CACHE_DIR.glob("*.json")))
    return {"ok": True, "upstream": UPSTREAM, "cached": hits}


async def _handle(req: Request):
    body = await req.json()
    url = f"{UPSTREAM}/chat/completions"
    h = _headers(req)

    if body.get("stream"):
        async def gen():
            async with _client.stream("POST", url, headers=h, json=body) as r:
                async for chunk in r.aiter_bytes():
                    yield chunk
        return StreamingResponse(gen(), media_type="text/event-stream")

    # 非流式：先查缓存（可能省下整次请求）
    key = _cache_key(body)
    cached = _cache_get(key)
    if cached is not None:
        return JSONResponse(cached, headers={"X-Cache": "HIT"})

    r = await _client.post(url, headers=h, json=body)
    try:
        data = r.json()
    except Exception:
        return JSONResponse({"error": "upstream error", "status": r.status_code}, status_code=502)
    if r.status_code == 200:
        _cache_put(key, data)
    return JSONResponse(data, status_code=r.status_code, headers={"X-Cache": "MISS"})


@app.post("/chat/completions")
async def chat(req: Request):
    return await _handle(req)


@app.post("/v1/chat/completions")
async def chat_v1(req: Request):
    return await _handle(req)


if __name__ == "__main__":
    import uvicorn
    print(f"[MyAI Relay] upstream={UPSTREAM}  port={PORT}")
    uvicorn.run(app, host="0.0.0.0", port=PORT)
