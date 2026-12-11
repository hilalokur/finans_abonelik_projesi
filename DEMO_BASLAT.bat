@echo off
setlocal
title Finans Asistani - Demo
cd /d "%~dp0"

rem ---- Proje klasorunu bul -------------------------------------------------
rem (Klasor adinda parantez olabilir, bu yuzden burada parantezli blok yok.)
if exist "pubspec.yaml" goto :proje_tamam
if exist "finans_abonelik_projesi\pubspec.yaml" cd /d "%~dp0finans_abonelik_projesi"
if exist "pubspec.yaml" goto :proje_tamam
if exist "finans_abonelik_projesi-main\pubspec.yaml" cd /d "%~dp0finans_abonelik_projesi-main"
if exist "pubspec.yaml" goto :proje_tamam
echo [HATA] pubspec.yaml bulunamadi. Bu dosyayi pubspec.yaml ile ayni klasore koyun.
echo Su anki klasor: "%cd%"
goto :son

:proje_tamam
if exist "backend\main.py" goto :backend_var
echo [HATA] backend\main.py bulunamadi. Zip'teki backend klasorunu projeye kopyalayin.
goto :son

:backend_var
echo [1/5] Proje klasoru: "%cd%"

set "GOOGLE_CLIENT_ID=1064476990785-vacps3j1ttgpn6qf6mv76uetbru8m570.apps.googleusercontent.com"
set "TESSERACT_CMD=C:\Program Files\Tesseract-OCR\tesseract.exe"
if not exist "%TESSERACT_CMD%" set "TESSERACT_CMD="

rem ---- Python'u bul (py veya python) ---------------------------------------
set "PY="
where py >nul 2>&1 && set "PY=py"
if not defined PY (
    where python >nul 2>&1 && set "PY=python"
)
if not defined PY (
    echo [HATA] Python bulunamadi. python.org'dan Python kurun ve kurulumda
    echo        "Add python.exe to PATH" kutusunu isaretleyin.
    goto :son
)
echo [2/5] Python: %PY%

rem ---- Flutter'i bul (PATH veya bilinen klasorler) -------------------------
set "FLUTTER="
where flutter >nul 2>&1 && set "FLUTTER=flutter"
if not defined FLUTTER (
    for %%D in ("C:\flutter" "C:\src\flutter" "%USERPROFILE%\flutter" "%USERPROFILE%\Downloads\flutter" "%USERPROFILE%\dev\flutter" "%LOCALAPPDATA%\flutter" "D:\flutter") do (
        if not defined FLUTTER if exist "%%~D\bin\flutter.bat" set "FLUTTER=%%~D\bin\flutter.bat"
    )
)
if not defined FLUTTER (
    echo [HATA] Flutter bulunamadi.
    echo        Android Studio: File - Settings - Languages and Frameworks - Flutter
    echo        ekranindaki "Flutter SDK path" klasorunu bana yazin.
    goto :son
)
echo [3/5] Flutter: %FLUTTER%

rem ---- Python paketleri (eksikse bir kez kurulur) --------------------------
%PY% -c "import uvicorn, fastapi, cv2, pytesseract, multipart" >nul 2>&1
if errorlevel 1 (
    echo Python paketleri kuruluyor, ilk seferde birkac dakika surebilir...
    %PY% -m pip install -r backend\requirements.txt
    if errorlevel 1 (
        echo [HATA] Paketler kurulamadi. Yukaridaki hata mesajini gonderin.
        goto :son
    )
)

rem ---- Backend -------------------------------------------------------------
powershell -NoProfile -Command "try{$r=Invoke-WebRequest -Uri 'http://127.0.0.1:8000/openapi.json' -UseBasicParsing -TimeoutSec 2; exit 0}catch{exit 1}"
if not errorlevel 1 (
    echo [4/5] Backend zaten calisiyor, yeniden baslatilmadi.
    goto :uygulama
)
echo [4/5] Backend baslatiliyor. Acilan pencereyi KAPATMAYIN.
pushd backend
start "Finans Backend - Acik birakin" cmd /k "%PY% -m uvicorn main:app --host 0.0.0.0 --port 8000"
popd
powershell -NoProfile -Command "for($i=0;$i -lt 60;$i++){try{$r=Invoke-WebRequest -Uri 'http://127.0.0.1:8000/openapi.json' -UseBasicParsing -TimeoutSec 2; if($r.StatusCode -eq 200){exit 0}}catch{}; Start-Sleep -Seconds 1}; exit 1"
if errorlevel 1 (
    echo [HATA] Backend 60 saniyede acilmadi.
    echo        "Finans Backend" penceresindeki hata mesajini gonderin.
    goto :son
)
echo        Backend hazir: http://127.0.0.1:8000

:uygulama
rem ---- Flutter -------------------------------------------------------------
where git >nul 2>&1
if errorlevel 1 goto :git_yok
echo [5/5] Uygulama baslatiliyor. Emulator acik olmali.
call "%FLUTTER%" pub get
call "%FLUTTER%" run --dart-define=GOOGLE_CLIENT_ID=%GOOGLE_CLIENT_ID%
echo.
echo Uygulama kapandi. Backend penceresini de kapatabilirsiniz.
goto :son

:git_yok
echo.
echo [5/5] Backend CALISIYOR, ancak bu bilgisayarda Git kurulu olmadigi icin
echo       uygulama terminalden baslatilamiyor.
echo.
echo   SIMDI: Android Studio'da yesil Calistir (Run) dugmesine basin.
echo          Uygulama acilir ve bu backend'e baglanir.
echo.
echo   Kalici cozum: https://git-scm.com/download/win adresinden Git'i kurun,
echo          Android Studio'yu yeniden acin. Sonra bu dosya her seyi tek basina yapar.
goto :son

:son
echo.
pause
endlocal
