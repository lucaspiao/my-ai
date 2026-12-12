@echo off
chcp 65001 >nul
set PY=C:\Users\HUAWEI\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe
"%PY%" "%~dp0watchdog.py" --quiet
