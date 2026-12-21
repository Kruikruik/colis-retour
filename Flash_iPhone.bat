@echo off
setlocal EnableExtensions DisableDelayedExpansion
rem Fenetre de flash (restauration complete) des iPhone / iPad avec idevicerestore, separee de l'enregistrement.
rem ATTENTION : -e efface tout l'appareil et -y supprime les questions d'idevicerestore. La confirmation est donc faite ici.
rem Il faut idevicerestore.exe (avec ses .dll) a cote de ce fichier ou dans un dossier "idevicerestore".
title Flash iPhone - SAV
cd /d "%~dp0"
set "IDR="
for %%F in ("%~dp0idevicerestore.exe" "%~dp0idevicerestore\idevicerestore.exe" "%~dp0libimobiledevice\idevicerestore.exe") do if not defined IDR if exist "%%~F" set "IDR=%%~F"
if not defined IDR for %%F in (idevicerestore.exe) do set "IDR=%%~$PATH:F"
if not defined IDR goto manque
for %%F in ("%IDR%") do set "IDID=%%~dpFidevice_id.exe"
rem Automatique (-l) : idevicerestore reconnait l'appareil branche, prend la derniere version d'iOS signee par Apple pour
rem ce modele, la telecharge dans "ipsw" (-C), la verifie, et la reprend la fois suivante sans la retelecharger.
if not exist ipsw md ipsw
rem un .ipsw depose sur l'icone de ce fichier est pris tout de suite
set "IN=%~1"
if defined IN goto verif

:menu
echo.
echo ============================================================
echo   FLASH IPHONE / IPAD : TOUT EST EFFACE sur l'appareil
echo ============================================================
set /a N=0
for %%F in (ipsw\*.ipsw) do call :ligne "%%~nxF"
if not %N%==0 echo.
echo   Entree = AUTOMATIQUE : la bonne version pour l'appareil branche.
echo   Sinon : un numero de la liste, ou un .ipsw glisse dans cette fenetre. Q = quitter.
set "IN="
set /p "IN=> "
if not defined IN goto auto
set "IN=%IN:"=%"
if not defined IN goto auto
if /i "%IN%"=="Q" exit /b 0
set "PICK="
set /a N=0
for %%F in (ipsw\*.ipsw) do call :choix "%%~fF"
if defined PICK set "IN=%PICK%"

:verif
if not exist "%IN%" goto introuvable
if exist "%IN%\BuildManifest.plist" goto pret
for %%F in ("%IN%") do if /i not "%%~xF"==".ipsw" goto mauvais
:pret
set "FW=%IN%"
goto confirme

:auto
set "FW="

:confirme
rem jamais 2 appareils a la fois : idevicerestore en prendrait un au hasard
set /a NB=0
if exist "%IDID%" for /f "usebackq tokens=1" %%U in (`call "%IDID%" -l 2^>nul`) do set /a NB+=1
if %NB% GTR 1 goto plusieurs
tasklist /fi "imagename eq 3uTools*" 2>nul | find /i "3uTools" >nul
if not errorlevel 1 echo   3uTools est ouvert : il peut gener le flash. Quitte-le toi-meme si rien n'y est en cours.
echo.
if defined FW echo   Firmware : "%FW%"
if not defined FW echo   Firmware : automatique, derniere version pour le modele branche.
if not defined FW echo   La 1re fois pour un modele : telechargement de plusieurs Go, il faut Internet et de la place.
echo   Branche UN SEUL iPhone (celui a flasher) et debranche les autres.
set "OK="
set /p "OK=  Tape OUI pour tout effacer et flasher : "
if not defined OK goto annule
set "OK=%OK:"=%"
if /i not "%OK%"=="OUI" goto annule
echo.
echo   Flash en cours : ne debranche rien, ne ferme pas cette fenetre.
if defined FW "%IDR%" -e -y "%FW%"
if not defined FW "%IDR%" -e -y -l -C ipsw
set "EC=%ERRORLEVEL%"
echo.
if not "%EC%"=="0" goto echec
echo   *** FLASH TERMINE ***  L'iPhone redemarre sur l'ecran Bonjour.
echo   Le flash n'enleve pas le verrou iCloud : s'il demande un compte Apple, coche ID a l'enregistrement.
goto menu

:echec
echo   *** FLASH ECHOUE *** code %EC%. Regarde le message au-dessus.
echo   Essaie un autre cable ou port USB, verifie Internet, la place sur le disque et le modele du .ipsw.
goto menu

:annule
echo   Annule, rien n'a ete efface.
goto menu

:plusieurs
echo   %NB% appareils Apple sont branches : laisse seulement celui a flasher, puis recommence.
goto menu

:introuvable
echo   Introuvable : "%IN%"
goto menu

:mauvais
echo   Ce n'est pas un fichier .ipsw : "%IN%"
goto menu

:manque
echo idevicerestore.exe est introuvable.
echo Mets-le (avec ses .dll) dans : "%~dp0idevicerestore"
echo Et les firmwares .ipsw dans : "%~dp0ipsw"
pause
exit /b 1

:ligne
set /a N+=1
echo   %N%. %~1
exit /b

:choix
set /a N+=1
if "%IN%"=="%N%" set "PICK=%~1"
exit /b
