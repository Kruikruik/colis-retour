@echo off
rem Ouvre "Test appareils.html" dans Chrome et lance le lecteur d'appareils (fenetre reduite) s'il ne tourne pas deja.
rem Ce fichier doit rester dans le meme dossier que "Test appareils.html" et "Lecteur iPhone.ps1".
set "PAGE=%~dp0Test appareils.html"
if not exist "%PAGE%" (
  echo Fichier introuvable : %PAGE%
  pause
  exit /b 1
)
powershell -NoProfile -Command "try { (New-Object Net.Sockets.TcpClient('127.0.0.1', 41990)).Close(); exit 0 } catch { exit 1 }"
if errorlevel 1 if exist "%~dp0Lecteur iPhone.ps1" start "Lecteur iPhone" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Lecteur iPhone.ps1"
set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" (
  echo Chrome introuvable sur ce PC.
  pause
  exit /b 1
)
start "" "%CHROME%" --user-data-dir="%LocalAppData%\TestAppareilsChrome" --no-first-run --no-default-browser-check "%PAGE%"
