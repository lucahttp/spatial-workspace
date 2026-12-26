@echo off
setlocal
set "PY=C:\Users\lucas\map-anything\.venv\Scripts\python.exe"
if not exist "%PY%" (
  echo No se encontro el venv de MapAnything en "%PY%"
  exit /b 1
)
"%PY%" "%~dp0reconstruct.py" %*
