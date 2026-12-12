@echo off
setlocal
title Finans Asistani - Web yayini hazirla
cd /d "%~dp0"
if exist "pubspec.yaml" goto :tamam
echo [HATA] Bu dosyayi pubspec.yaml ile ayni klasore koyun.
goto :son

:tamam
set "GOOGLE_CLIENT_ID=1064476990785-vacps3j1ttgpn6qf6mv76uetbru8m570.apps.googleusercontent.com"
echo Render'daki backend adresini yapistirin (ornek: https://abonelik-asistani-api.onrender.com)
set /p "API_URL=Backend adresi: "
if "%API_URL%"=="" goto :adres_yok
if "%API_URL:~-1%"=="/" set "API_URL=%API_URL:~0,-1%"

echo.
echo Web surumu derleniyor, 1-3 dakika surebilir...
call flutter build web --release --dart-define=AI_API_URL=%API_URL% --dart-define=GOOGLE_CLIENT_ID=%GOOGLE_CLIENT_ID%
if errorlevel 1 goto :derleme_hatasi

echo.
echo TAMAM. Simdi:
echo   1. Acilan Netlify sayfasina giris yapin.
echo   2. Acilan "web" klasorunu Netlify sayfasindaki kutuya surukleyin.
echo   3. Netlify size https://....netlify.app seklinde bir link verir.
start "" "https://app.netlify.com/drop"
start "" explorer "build"
goto :son

:adres_yok
echo [HATA] Backend adresi girilmedi.
goto :son

:derleme_hatasi
echo [HATA] Derleme basarisiz. Yukaridaki hata mesajini gonderin.
echo        "not a clone of the GitHub project" yaziyorsa once Git'i kurun:
echo        https://git-scm.com/download/win
goto :son

:son
echo.
pause
endlocal
