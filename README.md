# Colis retour (DJTECH)

Logiciel d'enregistrement des colis retour et de test des appareils.

## Pour un collègue (une seule fois)
1. Télécharger depuis ce dépôt **Colis retour - Enregistrement.bat** et/ou **Colis retour - Tests.bat** (bouton « Download raw file ») et les mettre sur le Bureau.
2. Double-cliquer : tout s'installe tout seul dans `%LocalAppData%\ColisRetour` (le logiciel, go-ios, et le service Apple si 3uTools ou iTunes ne sont pas déjà là), puis s'ouvre.

À chaque lancement, il vérifie ce dépôt et prend la dernière version tout seul.
Sans Internet, la version déjà installée s'ouvre.

## Contenu
- `Enregistrement colis retour.html` : enregistrement des colis (étiquettes DYMO, ligne pour le WPS)
- `Test appareils.html` : poste de test
- `Lecteur iPhone.ps1` : lecteur local des iPhone / Samsung (http://127.0.0.1:41990)
- `go-ios/` : programme go-ios (ios.exe)
- les `.bat` de lancement

Aucun mot de passe ni donnée client dans ce dépôt : le Wi-Fi est lu sur chaque PC, le certificat de supervision est créé sur chaque PC (dossier `supervision`, jamais publié).
