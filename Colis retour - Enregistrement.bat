@echo off
rem Colis retour - Enregistrement : installe / met a jour le logiciel depuis GitHub puis l'ouvre. A garder sur le Bureau.
set "CR_SELF=%~f0"
set "CR_MODE=enregistrement"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = [IO.File]::ReadAllText($env:CR_SELF); iex $s.Substring($s.IndexOf('#' + '#PS#'))"
if errorlevel 1 pause
exit /b
##PS#
# --- mise a jour depuis GitHub puis lancement (aucune donnee du PC n'est envoyee) ---
$ErrorActionPreference = 'Stop'
$Repo = 'Kruikruik/colis-retour'          # depot GitHub public avec les fichiers
$App = Join-Path $env:LOCALAPPDATA 'ColisRetour'
$Mode = $env:CR_MODE
try { $Host.UI.RawUI.WindowTitle = 'Colis retour - mise a jour' } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
New-Item -ItemType Directory -Force -Path $App | Out-Null
$verFile = Join-Path $App '.version'
$local = ''; if (Test-Path -LiteralPath $verFile) { $local = (Get-Content -LiteralPath $verFile -Raw).Trim() }
$remote = $null
try { $remote = (Invoke-RestMethod -UseBasicParsing -TimeoutSec 15 -Headers @{ 'User-Agent' = 'colis-retour' } "https://api.github.com/repos/$Repo/commits/main").sha } catch { Write-Host 'GitHub injoignable : la version deja installee est utilisee.' }
if ($remote -and $remote -ne $local) {
  Write-Host 'Mise a jour en cours...'
  $zip = Join-Path $env:TEMP 'colis-retour.zip'; $tmp = Join-Path $env:TEMP 'colis-retour-maj'
  try {
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 "https://github.com/$Repo/archive/$remote.zip" -OutFile $zip
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    $src = (Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1).FullName
    # le lecteur en cours d'utilisation est arrete pour pouvoir le remplacer (il est relance juste apres)
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*Lecteur iPhone.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Copy-Item -Path (Join-Path $src '*') -Destination $App -Recurse -Force
    Set-Content -LiteralPath $verFile -Value $remote
    Write-Host 'Mise a jour faite.'
  } catch { Write-Host "Mise a jour impossible ($_). La version deja installee est utilisee." }
  finally { Remove-Item -LiteralPath $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
# go-ios (lecture des iPhone) : telecharge depuis sa page officielle s'il manque
$goi = Join-Path $App 'go-ios\ios.exe'
if (-not (Test-Path -LiteralPath $goi)) {
  try {
    Write-Host 'Installation de go-ios...'
    $rel = Invoke-RestMethod -UseBasicParsing -TimeoutSec 20 -Headers @{ 'User-Agent' = 'colis-retour' } 'https://api.github.com/repos/danielpaulus/go-ios/releases/latest'
    $as = $rel.assets | Where-Object { $_.name -match '(?i)win' -and $_.name -match '\.zip$' } | Select-Object -First 1
    if ($as) {
      $gz = Join-Path $env:TEMP 'go-ios-win.zip'; $gd = Join-Path $App 'go-ios'
      Invoke-WebRequest -UseBasicParsing -TimeoutSec 300 $as.browser_download_url -OutFile $gz
      New-Item -ItemType Directory -Force -Path $gd | Out-Null
      Expand-Archive -LiteralPath $gz -DestinationPath $gd -Force; Remove-Item -LiteralPath $gz -Force
      $exe = Get-ChildItem -LiteralPath $gd -Filter 'ios.exe' -Recurse -File | Select-Object -First 1
      if ($exe -and $exe.DirectoryName -ne $gd) { Copy-Item -Path (Join-Path $exe.DirectoryName '*') -Destination $gd -Recurse -Force }
      Write-Host 'go-ios installe.'
    }
  } catch { Write-Host "go-ios non installe ($_) : la lecture des iPhone ne marchera pas." }
}
# service Apple (lecture des iPhone) : installe avec l'appli "Apple Devices" de Microsoft s'il manque (3uTools ou iTunes le fournissent aussi)
if (-not (Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue)) {
  if (Get-Command winget -ErrorAction SilentlyContinue) {
    Write-Host 'Installation du service Apple (appli Apple Devices), accepte si Windows le demande...'
    try { winget install --id 9NP83LWLPZ9K -e --source msstore --accept-package-agreements --accept-source-agreements | Out-Host } catch { Write-Host "Echec : installe 3uTools ou iTunes a la main ($_)." }
  } else { Write-Host 'Service Apple absent : installe 3uTools ou iTunes pour lire les iPhone.' }
}
$bat = if ($Mode -eq 'tests') { 'Lancer tests appareils.bat' } else { 'Lancer colis retour (impression Dymo).bat' }
$p = Join-Path $App $bat
if (-not (Test-Path -LiteralPath $p)) { Write-Host "Logiciel pas encore installe (pas de connexion ?) : $p introuvable."; Read-Host 'Entree pour fermer'; exit 1 }
Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', "`"$p`"" -WorkingDirectory $App -WindowStyle Minimized
