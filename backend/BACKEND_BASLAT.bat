@echo off
chcp 65001 >nul
title YENI BACKEND
echo Eski backend kapatiliyor...
taskkill /F /IM python.exe >nul 2>&1
taskkill /F /IM py.exe >nul 2>&1
taskkill /F /IM uvicorn.exe >nul 2>&1
timeout /t 2 >nul
cd /d "%~dp0"
if not exist "main.py" (
  echo HATA: Bu dosya backend klasorunun icinde olmali ^(main.py ile ayni yerde^).
  pause
  exit /b
)
echo Backend klasoru: %CD%
rem E-posta (SMTP) ayarlari .env dosyasindan okunur (gizli; GitHub'a yuklenmez)
if exist ".env" (
  echo Ayar dosyasi bulundu: .env
) else (
  echo UYARI: .env dosyasi yok. Kayit dogrulama e-postalari gonderilemez.
  echo        .env.ornek dosyasini .env adiyla kopyalayip SMTP bilgilerini doldurun.
)
set "PY=py"
where py >nul 2>&1 || set "PY=python"
%PY% -c "import uvicorn, fastapi, multipart, cv2, pytesseract, pdfplumber, numpy, requests" >nul 2>&1
if errorlevel 1 (
  echo Eksik paketler kuruluyor, birkac dakika surebilir...
  %PY% -m pip install -r requirements.txt
)
start "" cmd /c "timeout /t 8 >nul & start http://localhost:8000/ai/surum"
echo.
echo Yeni backend basliyor. Bu pencereyi KAPATMA.
echo ---------------------------------------------
%PY% -m uvicorn main:app --host 0.0.0.0 --port 8000
echo.
echo Backend durdu. Yukaridaki yazinin ekran goruntusunu al.
pause
