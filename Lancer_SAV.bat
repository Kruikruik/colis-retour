@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Poste SAV : met a jour le depot (git pull --ff-only) puis ouvre 3 choses separees :
rem le lecteur d'iPhone, la fenetre de flash et la page d'enregistrement.
rem Ce fichier doit rester dans le dossier du depot colis-retour (cree une fois avec git clone).
if /i "%~1"=="suite" goto suite
title SAV - mise a jour
cd /d "%~dp0"
if not exist "%~dp0.git" goto pasclone
where git >nul 2>&1
if errorlevel 1 goto pasgit
echo Mise a jour depuis GitHub...
set "GIT_TERMINAL_PROMPT=0"
rem Tout sur une seule ligne : git pull peut remplacer ce fichier pendant qu'il tourne.
call git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=15 pull --ff-only & (if errorlevel 1 echo Mise a jour impossible : la version deja presente est utilisee.) & "%~f0" suite

:pasclone
echo Ce dossier n'est pas un clone git : pas de mise a jour ici, la version presente est utilisee.
"%~f0" suite

:pasgit
echo Git n'est pas installe sur ce PC : pas de mise a jour, la version presente est utilisee.
"%~f0" suite

:suite
title SAV
cd /d "%~dp0"
rem go-ios est installe par "Colis retour - Enregistrement.bat" dans ColisRetour : le lecteur le trouve par le PATH.
if not exist "%~dp0go-ios\ios.exe" if exist "%LocalAppData%\ColisRetour\go-ios\ios.exe" set "PATH=%LocalAppData%\ColisRetour\go-ios;%PATH%"
rem Fenetre de flash a part : elle ne depend ni du lecteur ni de la page.
if exist "%~dp0Flash_iPhone.bat" start "Flash iPhone" cmd /c Flash_iPhone.bat
if not exist "%~dp0Flash_iPhone.bat" echo Flash_iPhone.bat introuvable dans ce dossier.
rem Lecteur iPhone.ps1 + Enregistrement colis retour.html, par le lanceur habituel : meme profil Chrome,
rem donc memes codes deja donnes, meme historique et memes reglages DYMO.
call "%~dp0Lancer colis retour (impression Dymo).bat"
exit /b
