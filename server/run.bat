@echo off
chcp 65001 >nul
cd /d "%~dp0"

REM ===== 改这里 =====
set UPSTREAM_BASE=https://api.deepseek.com
set UPSTREAM_KEY=sk-替换成你的key
set PORT=8787
REM ================

python -m pip install -r requirements.txt
echo.
echo 中转站已启动: http://本机IP:%PORT%
echo 手机 App 的 Base URL 填 http://本机IP:%PORT%
python relay.py
pause
