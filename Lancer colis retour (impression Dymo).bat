@echo off
rem Ouvre "Enregistrement colis retour.html" dans un Chrome a part. A l'impression, la fenetre de Chrome
rem s'ouvre pour choisir l'imprimante (Chrome retient la derniere choisie et le papier DYMO 25 x 54 mm).
rem Ce fichier doit rester dans le meme dossier que "Enregistrement colis retour.html".
set "PAGE=%~dp0Enregistrement colis retour.html"
if not exist "%PAGE%" (
  echo Fichier introuvable : %PAGE%
  echo Mets ce .bat dans le meme dossier que "Enregistrement colis retour.html".
  pause
  exit /b 1
)
set "CHROME=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" set "CHROME=%LocalAppData%\Google\Chrome\Application\chrome.exe"
if not exist "%CHROME%" (
  echo Chrome introuvable sur ce PC.
  pause
  exit /b 1
)
rem Lance aussi le lecteur d'iPhone (fenetre reduite) s'il est dans le meme dossier.
if exist "%~dp0Lecteur iPhone.ps1" start "Lecteur iPhone" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Lecteur iPhone.ps1"
start "" "%CHROME%" --user-data-dir="%LocalAppData%\ColisRetourChrome" --no-first-run --no-default-browser-check "%PAGE%"
