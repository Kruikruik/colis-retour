@echo off
rem Lance le lecteur d'iPhone pour "Enregistrement colis retour.html" (laisse la fenetre ouverte).
rem Ce fichier doit rester dans le meme dossier que "Lecteur iPhone.ps1".
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Lecteur iPhone.ps1"
pause
