# Lecteur iPhone pour « Enregistrement colis retour.html »
# Lit l'iPhone / iPad branché en USB (même service Apple que 3uTools) et le donne à la page sur http://127.0.0.1:41990/etat
# Il faut à côté de ce fichier un dossier « go-ios » (ios.exe) ou « libimobiledevice » (ideviceinfo.exe).
# Ne modifie rien sur l'appareil : il lit seulement ses informations.
$ErrorActionPreference = 'Continue'
try { $Host.UI.RawUI.WindowTitle = 'Lecteur iPhone - colis retour (laisse cette fenetre ouverte)' } catch {}
$Port = 41990
$Dir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Find-Exe([string]$name) {
  $p = Join-Path $Dir $name
  if (Test-Path -LiteralPath $p) { return $p }
  foreach ($d in (Get-ChildItem -LiteralPath $Dir -Directory -ErrorAction SilentlyContinue)) {
    if ($d.Name -notmatch 'ios|imobile|idevice|lecteur') { continue }
    $hit = Get-ChildItem -LiteralPath $d.FullName -Filter $name -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return $hit.FullName }
  }
  $c = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return $c.Source }
  return $null
}

$GoIos = Find-Exe 'ios.exe'
$IdInfo = Find-Exe 'ideviceinfo.exe'
$IdId = $null; $IdPair = $null
if ($IdInfo) { $IdId = Join-Path (Split-Path -Parent $IdInfo) 'idevice_id.exe'; $IdPair = Join-Path (Split-Path -Parent $IdInfo) 'idevicepair.exe' }
$Tool = $null
if ($GoIos) { $Tool = 'go-ios' } elseif ($IdInfo) { $Tool = 'libimobiledevice' }

# lance un programme, attend au plus $ms millisecondes, rend sa sortie
function Run([string]$exe, [string]$argline, [int]$ms = 10000, $enc = [System.Text.Encoding]::UTF8) {
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe; $psi.Arguments = $argline
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $enc; $psi.StandardErrorEncoding = $enc
    $psi.WorkingDirectory = Split-Path -Parent $exe
    $p = [System.Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($ms)) {
      try { $p.Kill() } catch {}
      $po = ''; $pe = ''
      try { if ($o.Wait(300)) { $po = [string]$o.Result } } catch {}
      try { if ($e.Wait(300)) { $pe = [string]$e.Result } } catch {}
      return @{ out = $po; err = ($pe + ' pas de reponse').Trim(); code = -1 }
    }
    $p.WaitForExit()
    return @{ out = [string]$o.Result; err = [string]$e.Result; code = $p.ExitCode }
  } catch { return @{ out = ''; err = [string]$_; code = -2 } }
}

function Parse-Json([string]$text) {
  if (-not $text) { return $null }
  $lines = $text -split "`r?`n"
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $l = $lines[$i].Trim()
    if ($l.StartsWith('{')) { try { return ($l | ConvertFrom-Json) } catch {} }
  }
  try { return ($text | ConvertFrom-Json) } catch { return $null }
}

# « Cle: valeur » (sortie d'ideviceinfo)
function Parse-KV([string]$text) {
  $h = @{}
  foreach ($l in ($text -split "`r?`n")) {
    if ($l -match '^([A-Za-z0-9]+):\s?(.*)$') { $h[$Matches[1]] = $Matches[2].Trim() }
    elseif ($l -match '^\s+(fm-[A-Za-z0-9-]+):\s?(.*)$') { $h[$Matches[1]] = $Matches[2].Trim() }   # NonVolatileRAM (Localiser)
  }
  return $h
}

# cherche une cle n'importe ou dans un objet JSON ou un tableau de cles
function Find-Val($o, [string]$name, [int]$depth = 0) {
  if ($null -eq $o -or $depth -gt 6) { return $null }
  if ($o -is [hashtable]) { if ($o.ContainsKey($name)) { return $o[$name] }; return $null }
  if ($o -is [System.Management.Automation.PSCustomObject]) {
    foreach ($p in $o.PSObject.Properties) { if ($p.Name -eq $name) { return $p.Value } }
    foreach ($p in $o.PSObject.Properties) { $v = Find-Val $p.Value $name ($depth + 1); if ($null -ne $v) { return $v } }
    return $null
  }
  if ($o -is [System.Collections.IEnumerable] -and -not ($o -is [string])) {
    foreach ($i in $o) { $v = Find-Val $i $name ($depth + 1); if ($null -ne $v) { return $v } }
  }
  return $null
}

function From-B64($v) {
  if (-not $v) { return $null }
  try { return ([System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([string]$v))).Trim([char]0).Trim() } catch { return $null }
}

function To-Bool($v) {
  if ($null -eq $v) { return $null }
  $s = ([string]$v).Trim().ToLower()
  if ($s -eq 'true' -or $s -eq '1') { return $true }
  if ($s -eq 'false' -or $s -eq '0') { return $false }
  return $null
}

function Get-Udids {
  $script:ListKo = ''
  if ($Tool -eq 'go-ios') {
    $r = Run $GoIos 'list' 8000
    if ($r.code -ne 0) { $script:ListKo = [string]$r.code; $script:ListTxt = ([string]$r.err + ' ' + [string]$r.out).Trim() }   # une panne n'est pas « rien de branché »
    $l = Find-Val (Parse-Json $r.out) 'deviceList'
    return @($l | Where-Object { $_ } | ForEach-Object { [string]$_ })
  }
  $r = Run $IdId '-l' 8000
  return @(($r.out -split "`r?`n") | ForEach-Object { ($_.Trim() -split '\s+')[0] } | Where-Object { $_ -match '^[0-9A-Fa-f-]{20,}$' })
}

$script:Raw = [ordered]@{}
$script:Paired = @{}

function Read-Device([string]$u) {
  $d = [ordered]@{ state = 'lecture'; udid = $u; tool = $Tool; at = (Get-Date).ToString('s') }
  $script:Raw = [ordered]@{ udid = $u }
  if ($Tool -eq 'go-ios') {
    $r = Run $GoIos "info --udid=$u" 15000; $script:Raw.info = $r
    $src = Parse-Json $r.out
  } else {
    $r = Run $IdInfo "-u $u" 15000; $script:Raw.info = $r
    $src = Parse-KV $r.out
  }
  $sn = Find-Val $src 'SerialNumber'; $pt = Find-Val $src 'ProductType'
  if (-not $sn -or -not $pt) {
    $txt = ($r.err + ' ' + $r.out)
    if ($txt -match 'Pair|pair|Trust|trust|Password|password|Passcode|passcode|HostID|SessionInactive|InvalidHostID|-17|-19') {
      $d.state = 'confiance'
      if (-not $script:Paired.ContainsKey($u)) {   # fait apparaitre « Faire confiance » sur l'iPhone, une seule fois
        $script:Paired[$u] = 1
        if ($Tool -eq 'go-ios') { $script:Raw.pair = Run $GoIos "pair --udid=$u" 6000 } elseif (Test-Path -LiteralPath $IdPair) { $script:Raw.pair = Run $IdPair "-u $u pair" 6000 }
      }
      if ($Tool -ne 'go-ios') {   # sans confiance : ce que l'appareil donne quand meme (modele, parfois le SN)
        $s2 = Parse-KV (Run $IdInfo "-u $u -s" 8000).out
        if (Find-Val $s2 'ProductType') { $d.state = 'partiel'; $d.productType = Find-Val $s2 'ProductType'; $d.sn = Find-Val $s2 'SerialNumber'; $d.ios = Find-Val $s2 'ProductVersion' }
      }
    } else {
      $d.state = 'erreur'; $d.message = ($txt.Trim() -replace '\s+', ' ')
      if ($d.message.Length -gt 200) { $d.message = $d.message.Substring(0, 200) }
    }
    return $d
  }
  $d.state = 'pret'
  $d.imei = Find-Val $src 'InternationalMobileEquipmentIdentity'
  $d.imei2 = Find-Val $src 'InternationalMobileEquipmentIdentity2'
  $d.sn = $sn; $d.productType = $pt
  $d.regionInfo = Find-Val $src 'RegionInfo'; $d.modelNumber = Find-Val $src 'ModelNumber'
  $d.ios = Find-Val $src 'ProductVersion'; $d.activation = Find-Val $src 'ActivationState'
  $d.color = Find-Val $src 'DeviceColor'; $d.enclosure = Find-Val $src 'DeviceEnclosureColor'; $d.deviceClass = Find-Val $src 'DeviceClass'
  # « Localiser » : l'iPhone l'écrit dans sa mémoire NonVolatileRAM (fm-activation-locked = YES), comme le lit 3uTools
  $nv = Find-Val $src 'NonVolatileRAM'
  $lock = $null; $acc = $null
  if ($nv) { $lock = Find-Val $nv 'fm-activation-locked'; $acc = Find-Val $nv 'fm-account-masked' }
  if (-not $lock) { $lock = Find-Val $src 'fm-activation-locked' }
  if (-not $acc) { $acc = Find-Val $src 'fm-account-masked' }
  $d.fmip = $null
  if ($lock) {
    $lt = From-B64 $lock; if (-not $lt) { $lt = ([string]$lock).Trim() }   # texte en clair au lieu de Base64
    if ($lt -eq 'YES') { $d.fmip = $true } elseif ($lt -eq 'NO') { $d.fmip = $false }   # autre valeur : inconnu
  } elseif ($nv) { $d.fmip = $false }
  $d.fmAccount = From-B64 $acc
  # stockage (et Localiser autrement si besoin) : facultatifs, rien de grave s'ils ne sont pas lus
  if ($Tool -eq 'go-ios') {
    $r2 = Run $GoIos "lockdown get --domain=com.apple.disk_usage --udid=$u" 8000; $script:Raw.disk = $r2
    $disk = Find-Val (Parse-Json $r2.out) 'TotalDiskCapacity'
    if (-not $disk) { $r3 = Run $GoIos "diskspace --udid=$u" 8000; $script:Raw.diskspace = $r3; $j3 = Parse-Json $r3.out; foreach ($k in 'TotalDiskCapacity', 'TotalBytes', 'TotalSpace', 'FSTotalBytes') { if (-not $disk) { $disk = Find-Val $j3 $k } } }
    if ($null -eq $d.fmip) { $r4 = Run $GoIos "lockdown get --domain=com.apple.fmip --udid=$u" 8000; $script:Raw.fmip = $r4; $d.fmip = To-Bool (Find-Val (Parse-Json $r4.out) 'IsAssociated') }
  } else {
    $r2 = Run $IdInfo "-u $u -q com.apple.disk_usage -k TotalDiskCapacity" 8000; $script:Raw.disk = $r2; $disk = $r2.out.Trim()
    if ($null -eq $d.fmip) { $r4 = Run $IdInfo "-u $u -q com.apple.fmip -k IsAssociated" 8000; $script:Raw.fmip = $r4; $d.fmip = To-Bool $r4.out }
  }
  $d.disk = ([string]$disk) -replace '[^\d]', ''
  # iPhone à peine allumé, pas encore activé... : il donne parfois son SN avant son IMEI. On le redemandera (Retry-Imei)
  $script:ImeiTry = 0; $script:ImeiAt = Get-Date
  $d.attendImei = [bool](-not $d.imei -and (Imei-Max $pt) -gt 0)
  return $d
}

# combien de fois redemander un IMEI manquant : iPhone 20 fois (environ 1 min), iPad 4 fois (un iPad Wi-Fi n'en a pas)
function Imei-Max([string]$pt) { if ($pt -like 'iPhone*') { return 20 }; if ($pt -like 'iPad*') { return 4 }; return 0 }
$script:ImeiTry = 0; $script:ImeiAt = Get-Date
# iPhone déjà lu mais sans IMEI : redemande seulement ses informations, toutes les 3 s (6 s si 3uTools est ouvert)
function Retry-Imei {
  $c = $script:Cur
  if ($c.imei -or -not $c.attendImei) { return }
  if (((Get-Date) - $script:ImeiAt).TotalSeconds -lt $(if (Get-Conflit) { 6 } else { 3 })) { return }
  $script:ImeiTry++
  if ($Tool -eq 'go-ios') { $r = Run $GoIos "info --udid=$($c.udid)" 15000; $src = Parse-Json $r.out }
  else { $r = Run $IdInfo "-u $($c.udid)" 15000; $src = Parse-KV $r.out }
  $script:ImeiAt = Get-Date
  $i = Find-Val $src 'InternationalMobileEquipmentIdentity'
  if ($i) {
    $c.imei = $i; $c.imei2 = Find-Val $src 'InternationalMobileEquipmentIdentity2'; $c.attendImei = $false
    $a = Find-Val $src 'ActivationState'; if ($a) { $c.activation = $a }
    Write-Host ((Get-Date).ToString('HH:mm:ss') + '           IMEI lu : ' + $i) -ForegroundColor Green
  } elseif ($script:ImeiTry -ge (Imei-Max $c.productType)) { $c.attendImei = $false }
}

$script:Cur = [ordered]@{ state = 'aucun'; tool = $Tool }
$script:LastRead = Get-Date

# ---------- 3uTools ouvert (même réduit près de l'horloge) : la lecture marche, mais « Passer la configuration » entre en
# conflit avec sa session USB. Seulement détecté, JAMAIS fermé (un autre iPhone peut être en cours de flash).
$script:ConflitAt = [datetime]::MinValue; $script:Conflit = ''
function Get-Conflit([switch]$Force) {
  if (-not $Force -and ((Get-Date) - $script:ConflitAt).TotalSeconds -lt 3) { return $script:Conflit }   # vérifié au plus toutes les 3 s
  $p = Get-Process -Name '3uTools*' -ErrorAction SilentlyContinue
  $script:Conflit = if ($p) { '3uTools' } else { '' }
  $script:ConflitAt = Get-Date
  return $script:Conflit
}

# ---------- Android (Samsung, Pixel...) : Windows donne le nom et le numéro de série du téléphone branché, pas l'IMEI ----------
$VIDS = [ordered]@{ '04E8' = 'Samsung'; '18D1' = 'Google'; '2717' = 'Xiaomi'; '12D1' = 'Huawei'; '2A70' = 'OnePlus'; '22B8' = 'Motorola'; '22D9' = 'Oppo'; '0FCE' = 'Sony'; '2D95' = 'Vivo'; '1004' = 'LG' }
$GENERIC = 'USB|Composite|Modem|ADB|Interface|Serial|série|Port|Diag|RmNet|NDIS|Driver|Bus|Gadget|Network|Ethernet|Audio|HID|Root|Hub|^MTP|CDC|\(COM\d+\)'

# Samsung : son port « modem » (COM) répond à des questions AT en lecture seule, comme le lisent les outils Samsung :
# AT+DEVCONINFO (modèle, n° de série, IMEI) puis AT+CGSN (IMEI). Rien n'est modifié sur le téléphone.
$script:AndTry = @{}; $script:AndProps = @(); $script:AndAt = [datetime]::MinValue
function Read-AT([string]$port) {
  $buf = ''; $sp = $null
  try {
    $sp = New-Object System.IO.Ports.SerialPort $port, 115200, ([System.IO.Ports.Parity]::None), 8, ([System.IO.Ports.StopBits]::One)
    $sp.ReadTimeout = 500; $sp.WriteTimeout = 1000; $sp.DtrEnable = $true; $sp.RtsEnable = $true
    $sp.Open()
    # le téléphone répond parfois en retard ou seulement après une 2e question : on réveille le port, on demande, on redemande
    $sp.Write("AT`r`n"); Start-Sleep -Milliseconds 300; $buf += $sp.ReadExisting()
    $sp.Write("AT+DEVCONINFO`r`n")
    $t0 = Get-Date; $step = 0   # 2 s : même question ; 4 s : autre question ; 8 s : dernière fois ; 12 s au plus
    while (((Get-Date) - $t0).TotalSeconds -lt 12) {
      Start-Sleep -Milliseconds 150; $buf += $sp.ReadExisting()
      if ($buf -match 'IMEI\(\d{15}\)' -or $buf -match '(?m)^\D*\d{15}\s*$') { Start-Sleep -Milliseconds 300; $buf += $sp.ReadExisting(); break }
      $el = ((Get-Date) - $t0).TotalSeconds
      if ($step -eq 0 -and $el -gt 2) { $sp.Write("AT+DEVCONINFO`r`n"); $step = 1 }
      elseif ($step -eq 1 -and $el -gt 4) { $sp.Write("AT+CGSN`r`n"); Start-Sleep -Milliseconds 200; $sp.Write("AT+DEVCONINFO`r`n"); $step = 2 }
      elseif ($step -eq 2 -and $el -gt 8) { $sp.Write("AT+DEVCONINFO`r`n"); $step = 3 }
    }
  } catch { $buf += " | erreur port $port : $_" }
  finally {
    if ($sp) {
      try { if ($sp.IsOpen) { $sp.Close() } } catch {}
      try { $sp.Dispose() } catch {}
    }
  }
  return $buf
}
# stockage d'un Android : la taille de son « Stockage interne », visible quand le téléphone est déverrouillé en « Transfert de fichiers »
function Get-MtpCapacity([string[]]$names) {
  try {
    $pc = (New-Object -ComObject Shell.Application).NameSpace(17)
    foreach ($it in @($pc.Items())) {
      if ($names -notcontains [string]$it.Name) { continue }
      $best = 0
      foreach ($st in @($it.GetFolder.Items())) { $c = $st.ExtendedProperty('System.Capacity'); if ($c -and [double]$c -gt $best) { $best = [double]$c } }
      if ($best -gt 0) { return [string][int64]$best }
    }
  } catch {}
  return $null
}

function Get-Android {
  $f = ($VIDS.Keys | ForEach-Object { "DeviceID LIKE '%VID_$_%'" }) -join ' OR '
  $all = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter $f -ErrorAction SilentlyContinue)
  if ($all.Count -eq 0) { return $null }
  $sn = $null; $vid = $null
  foreach ($e in $all) {
    $id = [string]$e.DeviceID
    if (-not $vid -and $id -match 'VID_([0-9A-Fa-f]{4})') { $vid = $Matches[1].ToUpper() }
    if (-not $sn -and $id -match '^USB\\VID_[0-9A-Fa-f]{4}&PID_[0-9A-Fa-f]{4}\\([^\\&]{6,})$') { $sn = $Matches[1] }
  }
  $key = 'android:' + $(if ($sn) { $sn } else { $vid })
  # même téléphone : on garde ce qui est lu, sauf si l'IMEI manque (port modem pas encore prêt, occupé, réponse en retard) :
  # nouvel essai toutes les 4 s, 8 fois au plus, sans débrancher
  $retry = ($script:Cur.udid -eq $key -and $script:Cur.state -eq 'android')
  if ($retry) {
    if ($script:Cur.imei -or $vid -ne '04E8') { return $script:Cur }
    $n = [int]$script:AndTry[$key]
    if ($n -ge 8 -and -not $script:Cur.com -and @($all | Where-Object { [string]$_.Name -match '\(COM\d+\)' }).Count) { $n = 0 }   # son port vient d'apparaître : on recommence
    if ($n -ge 8 -or ((Get-Date) - [datetime]$script:Cur.at).TotalSeconds -lt 4) { return $script:Cur }
    $script:AndTry[$key] = $n + 1
  } else { $script:AndTry = @{ $key = 1 } }
  $names = @($all | ForEach-Object { [string]$_.Name } | Where-Object { $_ -and $_ -notmatch $GENERIC } | Select-Object -Unique)
  $texts = @($all | ForEach-Object { [string]$_.Name; [string]$_.DeviceID })
  # propriétés du téléphone vu par Windows (une fois par branchement) : on y cherche le modèle (ex. SM-S931B)
  # nouvel essai et modèle déjà connu : on garde ce que Windows a dit, sans tout redemander
  $props = @(); $keep = ($retry -and $script:Cur.model -and $script:AndProps.Count -gt 0)
  if ($keep) { $props = $script:AndProps }
  else { foreach ($e in $all) {
    try { $props += @(Get-PnpDeviceProperty -InstanceId $e.DeviceID -ErrorAction Stop | Where-Object { $_.Data -is [string] -and $_.Data } | ForEach-Object { $_.KeyName + ' = ' + $_.Data }) } catch {}
  } }
  $script:AndProps = $props
  $script:Raw = [ordered]@{ android = [ordered]@{ devices = @($all | ForEach-Object { [ordered]@{ name = [string]$_.Name; id = [string]$_.DeviceID } }); props = $props } }
  $model = $null; $com = $null
  foreach ($t in ($texts + $props)) {
    if (-not $model -and $t -match '\b(SM-[A-Z]\d{3}[A-Z0-9]*)') { $model = $Matches[1] }
  }
  if (-not $model -and $retry) { $model = $script:Cur.model }
  # les ports COM du téléphone : celui qui s'appelle « Modem » d'abord (un Samsung peut en montrer plusieurs)
  $coms = @(@($all | Where-Object { [string]$_.Name -match 'modem' } | ForEach-Object { [string]$_.Name }) + @($all | ForEach-Object { [string]$_.Name }) |
    ForEach-Object { if ($_ -match '\((COM\d+)\)') { $Matches[1] } } | Select-Object -Unique)
  $coms = @($coms | Select-Object -First 2); if ($coms.Count) { $com = $coms[0] }
  # nom du téléphone (souvent celui choisi par son propriétaire, ex. « S25 de Jason ») ; le modèle vient de SM-xxxx quand il est là
  $fn = @($props | Where-Object { $_ -match '^DEVPKEY_Device_FriendlyName = (.+)$' } | ForEach-Object { ($_ -split ' = ', 2)[1] } | Where-Object { $_ -notmatch $GENERIC })
  $names = @($fn + $names | Select-Object -Unique)
  $name = ($names | Where-Object { $_ -match 'Galaxy|Pixel|Redmi|Xiaomi|POCO|OnePlus|Moto|Xperia|Nothing|Honor|Oppo|Vivo|S\d{2}' } | Select-Object -First 1)
  if (-not $name) { $name = $names | Select-Object -First 1 }
  $imei = $null; $imei2 = $null; $csc = $null
  if ($coms.Count -and $vid -eq '04E8') {
    $at = ''
    foreach ($c in $coms) {
      $a1 = Read-AT $c; $at += "[$c] $a1`n"
      if ($a1 -match 'IMEI\((\d{15})\)' -or $a1 -match '(?m)^\D*(\d{15})\s*$') { $com = $c; break }
    }
    $script:Raw.android.at = $at
    if ($at -match 'IMEI\((\d{15})\)') { $imei = $Matches[1] } elseif ($at -match '(?m)^\D*(\d{15})\s*$') { $imei = $Matches[1] }
    if (-not $model -and $at -match 'MN\((SM-[A-Z0-9]+)\)') { $model = $Matches[1] }
    if (-not $sn -and $at -match '\bSN\(([A-Z0-9]+)\)') { $sn = $Matches[1] }
    if ($at -match '\bPRD\(([A-Z0-9]+)\)') { $csc = $Matches[1] }   # région du téléphone (EUX = Europe, BTU = UK...)
  }
  $brand = $null; if ($vid -and $VIDS.Contains($vid)) { $brand = $VIDS[$vid] }
  $disk = $null; if ($retry) { $disk = $script:Cur.disk }; if (-not $disk) { $disk = Get-MtpCapacity $names }
  return [ordered]@{ state = 'android'; udid = $key; brand = $brand; name = $name; model = $model; sn = $sn; imei = $imei; csc = $csc; disk = $disk; com = $com; attendImei = [bool](-not $imei -and $vid -eq '04E8' -and [int]$script:AndTry[$key] -lt 8); at = (Get-Date).ToString('s') }
}

# aucun téléphone dans la liste : rien de branché, ou une panne ? (25/12 : les deux se ressemblaient, l'erreur de go-ios était perdue)
# Windows, lui, connaît le téléphone dès que le câble laisse passer les données : 05AC = Apple, 12xx = iPhone et iPad (128x, 1222, 1227 : récupération)
$script:ListKo = ''; $script:ListTxt = ''; $script:ListN = 0; $script:Dit = $null
$script:PnpAt = [datetime]::MinValue; $script:Pnp = ''; $script:PnpDepuis = $null
function Panne-Usb {
  if ($script:ListKo) {
    $script:ListN++; if ($script:ListN -lt 2) { return '' }   # une seule fois : le PC était occupé
    switch ($script:ListKo) { '-1' { return 'go-ios ne répond pas : redémarre le PC.' } '-2' { return 'go-ios ne démarre pas : l''antivirus l''a peut-être bloqué.' } default { return 'Le service Apple de ce PC ne répond pas : redémarre le PC.' } }
  }
  $script:ListN = 0
  if (Get-Conflit) { $script:PnpDepuis = $null; return '' }   # 3uTools ouvert : un flash peut être en cours
  if (((Get-Date) - $script:PnpAt).TotalSeconds -ge 4) {
    $script:Pnp = ''
    foreach ($e in @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "DeviceID LIKE '%VID_05AC&PID_12%'" -ErrorAction SilentlyContinue)) {
      if ([string]$e.DeviceID -match 'PID_(128[0-9A-F]|1222|1227)') { $script:Pnp = 'recup' } elseif (-not $script:Pnp -and [string]$e.DeviceID -match 'PID_12[9A]') { $script:Pnp = 'vu' }
    }
    $script:PnpAt = Get-Date
    if (-not $script:Pnp) { $script:PnpDepuis = $null } elseif (-not $script:PnpDepuis) { $script:PnpDepuis = Get-Date }
  }
  if (-not $script:PnpDepuis -or ((Get-Date) - $script:PnpDepuis).TotalSeconds -lt 6) { return '' }   # à peine branché : on lui laisse le temps
  if ($script:Pnp -eq 'recup') { return 'iPhone en mode récupération : il ne peut pas être lu. Fais-le redémarrer.' }
  return 'Windows voit l''iPhone, mais le service Apple ne le donne pas : débranche-le et rebranche-le, sinon redémarre le PC.'
}

function Poll {
  $ids = @(); if ($Tool) { $ids = @(Get-Udids) }
  if ($ids.Count -eq 0) {
    # rien de branché : l'iPhone est cherché souvent (voir la boucle du bas), l'Android toutes les 1,5 s au plus (demande plus lourde)
    $a = $null
    if ($script:Cur.udid -or ((Get-Date) - $script:AndAt).TotalMilliseconds -ge 1400) { $a = Get-Android; $script:AndAt = Get-Date }
    if ($a) {
      if ($script:Cur.udid -eq $a.udid -and $a.imei -and -not $script:Cur.imei) { Write-Host ((Get-Date).ToString('HH:mm:ss') + '           IMEI lu : ' + $a.imei) -ForegroundColor Green }
      if ($script:Cur.udid -ne $a.udid) { Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Android branché : ' + $a.brand + ' ' + $a.name + ' ' + $a.model + '  SN ' + $a.sn + '  IMEI ' + $(if ($a.imei) { $a.imei } else { 'non lu (*#06# ou la boîte)' })) -ForegroundColor Green }
      $script:Cur = $a; return
    }
    if (-not $Tool) { $script:Cur = [ordered]@{ state = 'outil'; message = 'go-ios ou libimobiledevice introuvable' }; return }
    if ($script:Cur.udid) { Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Appareil debranche.') }
    $p = Panne-Usb
    if ($p -ne $script:Dit) {   # écrit une fois dans la fenêtre
      if ($p) { Write-Host ('  ' + $p) -ForegroundColor Red; if ($script:ListKo -and $script:ListTxt) { Write-Host ('  ' + (($script:ListTxt -split "`r?`n")[-1])) -ForegroundColor DarkGray } }
      elseif (-not $script:ListKo) { Write-Host '  Recherche en marche. Pour l''instant, ce PC ne voit aucun téléphone.' -ForegroundColor DarkGray }
      $script:Dit = $p
    }
    if ($p) { $script:Cur = [ordered]@{ state = 'panne'; tool = $Tool; message = $p } } else { $script:Cur = [ordered]@{ state = 'aucun'; tool = $Tool } }
    $script:Paired = @{}; return
  }
  $script:ListN = 0; $script:PnpDepuis = $null; $script:PnpAt = [datetime]::MinValue; $script:Dit = ''
  $u = $ids[0]; $same = ($script:Cur.udid -eq $u)
  if ($same -and $script:Cur.state -eq 'pret') { Retry-Imei; return }
  if ($same -and ((Get-Date) - $script:LastRead).TotalSeconds -lt $(if (Get-Conflit) { 3 } else { 1.2 })) { return }
  if (-not $same) { Write-Host ((Get-Date).ToString('HH:mm:ss') + "  Appareil branche : $u") }
  $script:LastRead = Get-Date
  $prev = $script:Cur.state
  $script:Cur = Read-Device $u
  $c = $script:Cur
  if ($c.state -ne $prev -or -not $same) {
    switch ($c.state) {
      'pret' { Write-Host ("           " + $c.productType + '  IMEI ' + $c.imei + '  SN ' + $c.sn + '  ' + $c.regionInfo + '  Localiser : ' + $c.fmip + '  ' + $c.fmAccount) -ForegroundColor Green }
      'confiance' { Write-Host '           Deverrouille l''appareil et appuie sur « Faire confiance ».' -ForegroundColor Yellow }
      'partiel' { Write-Host ('           ' + $c.productType + '  SN ' + $c.sn + '  (appuie sur « Faire confiance » pour l''IMEI)') -ForegroundColor Yellow }
      'erreur' { Write-Host ('           Lecture impossible : ' + $c.message) -ForegroundColor Red }
    }
  }
}

# temps avant la prochaine recherche : court quand on attend un iPhone ou « Faire confiance », normal une fois l'appareil lu
# ou quand 3uTools est ouvert (un autre iPhone peut être en cours de flash : rien de plus qu'avant sur l'USB)
function Get-Attente {
  if (-not $Tool -or (Get-Conflit)) { return 1500 }
  if ($script:Cur.state -eq 'aucun' -or $script:Cur.state -eq 'panne') { return 600 }
  if ($script:Cur.state -eq 'confiance' -or $script:Cur.state -eq 'partiel' -or $script:Cur.state -eq 'lecture') { return 1000 }
  return 1500
}

# journal local sans donnee sensible (ni IMEI, ni UDID, ni compte, ni mot de passe Wi-Fi) pour comprendre les echecs d'activation
$LogFile = Join-Path $Dir 'lecteur.log'
function Log-Lecteur([string]$msg) {
  try {
    if ((Test-Path -LiteralPath $LogFile) -and (Get-Item -LiteralPath $LogFile).Length -gt 200000) {
      $old = $LogFile + '.old'
      Remove-Item -LiteralPath $old -ErrorAction SilentlyContinue
      Move-Item -LiteralPath $LogFile -Destination $old -Force -ErrorAction SilentlyContinue
    }
    $s = ($msg -replace '(?i)"(?:SerialNumber|UniqueDeviceID|InternationalMobileEquipmentIdentity\d?)"\s*:\s*"[^"]+"', '"[ID]":"[MASK]"' -replace '\b\d{14,16}\b', '[IMEI]' -replace '\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}\b', '[UDID]' -replace '\b[0-9A-Fa-f]{40}\b', '[UDID]' -replace '[\w.+-]+@[\w.-]+\.[A-Za-z]{2,}', '[EMAIL]')
    if ($s.Length -gt 2000) { $s = $s.Substring(0, 2000) }
    [System.IO.File]::AppendAllText($LogFile, ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '  ' + $s + "`r`n"), (New-Object System.Text.UTF8Encoding $false))
  } catch {}
}

# etat active : iOS renvoie Activated, WildcardActivated ou FactoryActivated (tout sauf vide et Unactivated)
function Est-Active([string]$s) { return [bool]($s -and $s -ne 'Unactivated') }

# pourquoi go-ios n'a pas réussi, d'après son message. « lockdown » est le nom du service USB de l'iPhone, pas un blocage :
# une liaison pas prête (iPhone à peine branché) ne veut donc jamais dire « iCloud »
function Echec-Type([string]$t) {
  if ($t -match '(?i)icloud|fmip|apple id|activation.?lock') { return 'icloud' }
  if ($t -match '(?i)client\.timeout|context deadline exceeded') { return 'delai' }
  if ($t -match '(?i)lockdown|usbmux|pairrecord|startsession|could not start service|device not found|pas de reponse|\bEOF\b|connection reset|broken pipe') { return 'usb' }
  if ($t -match '(?i)dial tcp|no such host|lookup |x509|tls|network|internet|time(d )?.?out') { return 'internet' }
  if ($t -match '(?i)\bsim\b') { return 'sim' }
  return ''
}
# extrait les vraies lignes d'erreur de go-ios (sans les WARN/INFO/DEBUG ni le JSON normal de reponse)
function Erreur-GoIos([string]$t) {
  $er = @(foreach ($l in ($t -split "`r?`n")) {
    $l = $l.Trim(); $j = $null
    if ($l.StartsWith('{')) { try { $j = $l | ConvertFrom-Json } catch {} }
    if ($j) {
      if ([string]$j.level -match '(?i)^(error|fatal)$') {
        $rep = ''; if ($j.response) { try { $rep = ' ' + (ConvertTo-Json $j.response -Depth 6 -Compress) } catch { $rep = ' ' + [string]$j.response } }
        ([string]$j.msg + ' ' + [string]$j.err + ' ' + [string]$j.error + $rep).Trim()
      } elseif (-not $j.level -and ($j.err -or $j.error -or [string]$j.Status -match '(?i)^error$')) {
        ([string]$j.msg + ' ' + [string]$j.err + ' ' + [string]$j.error + ' ' + [string]$j.Status).Trim()
      }
    } elseif ($l) { $l }
  })
  return (($er -join ' ; ') -replace '\s+', ' ').Trim()
}

# lit la configuration cloud de l'iPhone : permet de verifier que mcinstall est pret et qu'aucune config n'est deja posee
function Lire-CloudConfig([string]$udid) {
  $rc = Run $GoIos "prepare cloudconfig --udid=$udid" 10000
  $err = Erreur-GoIos ($rc.out + "`n" + $rc.err)
  $ok = ($rc.code -eq 0 -and -not $err)
  $cfg = ($ok -and $rc.out -match '(?i)"IsConfigured"\s*:\s*true|"OrganizationName"\s*:\s*"[^"]+"|"CloudConfigurationUIComplete"\s*:\s*true')
  return [ordered]@{ ok = $ok; configured = $cfg; err = $err; raw = $rc }
}

# extrait le champ Error renvoye par l'iPhone dans les lignes DEBUG de mobileactivationd (sinon masque par Sans-Detail)
function Resp-Erreur([string]$t) {
  foreach ($l in ($t -split "`r?`n")) {
    if ($l -notmatch 'CreateTunnel1SessionInfoRequest response|CreateActivationInfoRequest response|HandleActivationInfoWithSessionRequest response') { continue }
    try {
      $j = $l.Trim() | ConvertFrom-Json
      if ($j.response -and $j.response.Error) { return [string]$j.response.Error }
    } catch {}
  }
  return ''
}

# go-ios --verbose écrit aussi la réponse d'Apple. Ses lignes de détail sont enlevées avant de chercher une erreur : elles parlent de tout (SIM, réseau...)
function Sans-Detail([string]$t) { return (@($t -split "`r?`n" | Where-Object { $_ -notmatch '"level":"(DEBUG|TRACE)' }) -join "`n") }
# vrai blocage iCloud : au lieu d'activer, Apple renvoie une page qui demande le compte du propriétaire (même signe que dans libideviceactivation)
function Apple-Bloque([string]$t) {
  foreach ($l in ($t -split "`r?`n")) {
    if (-not $l.Contains('activation http response')) { continue }
    $x = ''; try { $x = [string]($l.Trim() | ConvertFrom-Json).response } catch {}
    try { $x = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($x)) } catch {}
    if ($x -match '<editableTextRow\b|\bisAuthRequired\s*=\s*["''](?!false)|name=["'']isAuthRequired["''][^>]*value=["'']true') { return $true }
  }
  return $false
}
# avancement envoyé à la page pendant le travail (barre de chargement), une ligne par étape
$script:Suivi = $null
function Suivi-Ligne([string]$json) {
  if (-not $script:Suivi) { return }
  try { $x = [System.Text.Encoding]::UTF8.GetBytes($json + "`n"); $script:Suivi.Write($x, 0, $x.Length); $script:Suivi.Flush() } catch { $script:Suivi = $null }   # page fermée : le travail continue
}
function Etape([string]$nom, [int]$essai = 1, [int]$max = 3) { Suivi-Ligne ('{"etape":"' + $nom + '","essai":' + $essai + ',"max":' + $max + '}') }

# demande l'activation à Apple : jusqu'à 5 essais sur délai Apple / réseau / USB (go-ios coupe ses appels Apple au bout de 5 s), 3 essais sinon.
# Seul l'état relu sur l'appareil compte ; il met parfois quelques secondes à passer à « Activated »
$script:ActTente = @{}
function Active-Apple($c) {
  $t0 = Get-Date; $txt = ''; $r = $null; $etat = $null; $n = 0; $maxN = 3; $respErr = ''; $noBaseband = $false
  $script:ActTente[$c.udid] = 1
  while ($true) {
    $n++
    Etape 'apple' $n $maxN
    $r = Run $GoIos "activate --udid=$($c.udid) --verbose" $(if ($n -eq 1) { 90000 } else { 45000 })
    $rawAll = ($r.out + "`n" + $r.err)
    $bloque = Apple-Bloque $rawAll
    $re = Resp-Erreur $rawAll; if ($re) { $respErr = $re }
    $r.out = Sans-Detail $r.out; $r.err = Sans-Detail $r.err
    $txt = ($r.out + ' ' + $r.err)
    $et = Echec-Type $txt
    $nilTunnel = ($txt -match 'CreateTunnel1SessionInfoRequest:\s*unexpected Value type <nil>')
    $net = $bloque -or ($r.code -ne 0 -and @('icloud', 'sim') -contains $et)   # refus clair d'Apple : réessayer ne sert à rien
    Etape 'lecture' $n $maxN
    $imNow = $null
    for ($j = 0; $j -lt 4; $j++) {
      $info = Parse-Json (Run $GoIos "info --udid=$($c.udid)" 15000).out
      $etat = Find-Val $info 'ActivationState'
      $imNow = Find-Val $info 'InternationalMobileEquipmentIdentity'
      if (Est-Active $etat) { Log-Lecteur ('activate ' + $c.productType + ' ok essai=' + $n + ' etat=' + $etat); return [ordered]@{ ok = $true; icloud = 'libre'; run = $r } }
      if ($net -or ($nilTunnel -and $c.productType -like 'iPhone*' -and -not $c.imei -and -not $imNow)) { break }
      Start-Sleep -Milliseconds 1500
    }
    $noBaseband = ($nilTunnel -and $c.productType -like 'iPhone*' -and -not $c.imei -and -not $imNow)
    if ($noBaseband -and (-not $c.attendImei -or $n -ge 2)) { $net = $true }
    if (@('delai', 'internet', 'usb') -contains $et) { $maxN = 5 }
    if ($net -or $n -ge $maxN -or ((Get-Date) - $t0).TotalSeconds -gt 180) { break }
    $raison = switch ($et) { 'usb' { 'liaison USB pas prête' } 'delai' { 'Apple a mis trop de temps (limite 5 s)' } 'internet' { 'pas de réponse d''Apple' } default { if ($noBaseband) { 'pas d''IMEI lu (baseband)' } else { 'refusé' } } }
    Write-Host ('           Pas encore activé (' + $raison + '), essai ' + ($n + 1) + ' sur ' + $maxN + '...') -ForegroundColor Yellow
    Log-Lecteur ('activate ' + $c.productType + ' essai=' + $n + ' retry type=' + $(if ($noBaseband) { 'baseband' } else { $et }) + ' code=' + $r.code + $(if ($respErr) { ' respErr=' + $respErr } else { '' }))
    Start-Sleep -Seconds $(if (@('delai', 'internet') -contains $et) { 2 } else { 4 })
  }
  # go-ios écrit d'abord des avertissements sans intérêt : seulement ses vraies lignes d'erreur
  $errTxt = Erreur-GoIos ($r.out + "`n" + $r.err)
  if ($respErr -and -not $errTxt.Contains($respErr)) { $errTxt = ($errTxt + ' ; iPhone: ' + $respErr).Trim(' ;') }
  $m = $errTxt; if ($m.Length -gt 300) { $m = $m.Substring(0, 300) }
  $et = $(if ($noBaseband) { 'baseband' } else { Echec-Type $(if ($errTxt) { $errTxt } else { $txt }) })
  $why = switch ($(if ($bloque) { 'compte' } else { $et })) {
    'compte' { 'Bloqué par un compte iCloud : Apple demande le compte du propriétaire.' }
    'icloud' { 'Activation refusée : appareil bloqué par un compte iCloud (Localiser)' }
    'baseband' { 'Activation impossible : l''iPhone n''a pas d''IMEI (probable panne baseband / 无基带).' }
    'usb' { 'Activation pas faite : la liaison USB avec l''appareil a coupé. Ce n''est pas la preuve d''un iCloud : débranche-le, rebranche-le et réessaie.' }
    'delai' { 'Activation impossible : Apple n''a pas répondu à temps (' + $n + ' essais). Réessaie ou utilise 3uTools.' }
    'internet' { 'Activation impossible : pas de connexion à Apple depuis ce PC' }
    'sim' { 'Activation refusée : l''appareil demande une carte SIM' }
    default { if ($c.fmip -eq $true) { 'Apple a refusé l''activation ' + $n + ' fois et « Localiser » est activé : sûrement bloqué par un compte iCloud.' } else { 'Apple a refusé l''activation ' + $n + ' fois, sans dire pourquoi. Réessaie, ou active-le avec 3uTools pour voir la raison.' } }
  }
  Write-Host ('           ' + $why + '  ' + $m) -ForegroundColor Red
  Log-Lecteur ('activate ' + $c.productType + ' echec essais=' + $n + ' type=' + $(if ($bloque) { 'compte' } else { $et }) + ' etat=' + $etat + ' detail=' + $errTxt)
  if ($bloque) { $m = '' }   # la réponse d'Apple suffit, l'erreur technique de go-ios n'apprend rien
  $cause = $(if ($bloque) { 'icloud' } elseif ($et -eq 'delai') { 'internet' } else { [string]$et })
  return [ordered]@{ ok = $false; icloud = $(if ($bloque -or $et -eq 'icloud') { 'bloque' } else { '' }); cause = $cause; message = $why; detail = $m; run = $r; state = $etat }
}

# la page dit pour quel iPhone elle demande. Si un autre a pris sa place entre-temps (2 câbles, échange rapide), rien n'est lancé :
# sinon la réponse d'Apple pour l'un serait notée sur le colis de l'autre
function Autre-Iphone {
  $u = ''; try { if ($script:Body) { $u = [string](($script:Body | ConvertFrom-Json).udid) } } catch {}
  $c = $script:Cur
  if (-not $u -or -not $c.udid -or $u -eq [string]$c.udid) { return $null }
  return [ordered]@{ ok = $false; autre = $true; udid = [string]$c.udid; icloud = ''; cause = ''; message = 'iPhone changé entre-temps : rien de lancé. Regarde lequel est affiché, puis clique à nouveau.' }
}

# vérification iCloud : l'activation est demandée à Apple (il faut Internet sur ce PC), qui refuse si l'iPhone est bloqué par un compte iCloud.
# Rien d'autre n'est fait : l'iPhone reste sur l'écran « Bonjour »
function Activate-Device {
  $x = Autre-Iphone; if ($x) { return $x }
  if (Get-Conflit -Force) { return [ordered]@{ ok = $false; message = '3uTools est ouvert (même réduit près de l''horloge) : utilise « Skip Setup » dans 3uTools, ou quitte-le complètement avant de réessayer.' } }
  $c = $script:Cur
  if ($c.state -ne 'pret' -or -not $c.udid) { return [ordered]@{ ok = $false; message = 'Aucun iPhone prêt branché.' } }
  if ($Tool -ne 'go-ios') { return [ordered]@{ ok = $false; message = 'L''activation a besoin de go-ios.' } }
  $a0 = Find-Val (Parse-Json (Run $GoIos "info --udid=$($c.udid)" 15000).out) 'ActivationState'   # l'état lu au branchement peut être vieux
  if (Est-Active $a0) { $script:Cur.state = 'lecture'; return [ordered]@{ ok = $true; icloud = ''; vientActif = $script:ActTente.ContainsKey([string]$c.udid); message = 'Déjà activé : rien de lancé.' } }
  Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Vérification iCloud de ' + $c.productType + ' ...') -ForegroundColor Cyan
  $v = Active-Apple $c
  $script:Raw = [ordered]@{ activate = $v.run }
  $script:Cur.state = 'lecture'   # relit l'iPhone pour voir son nouvel état
  if ($v.ok) { Write-Host '           Pas de blocage iCloud (Apple a accepté).' -ForegroundColor Green; return [ordered]@{ ok = $true; icloud = 'libre'; vientActif = $true; message = 'Pas de blocage iCloud : Apple a accepté l''activation.' } }
  return [ordered]@{ ok = $false; icloud = $v.icloud; cause = $v.cause; vientActif = $false; message = $v.message; detail = $v.detail; state = $v.state }
}

# certificat de « supervision » propre à ce PC (créé une fois dans le dossier « supervision ») : il permet d'installer le Wi-Fi
# sur l'iPhone sans rien toucher sur l'écran, comme 3uTools. Le formatage de l'iPhone l'efface.
$SupDir = Join-Path $Dir 'supervision'
$SupDer = Join-Path $SupDir 'supervision.der'; $SupP12 = Join-Path $SupDir 'supervision.p12'; $SupPwd = 'djtech'
function Ensure-Supervision {
  if ((Test-Path -LiteralPath $SupDer) -and (Test-Path -LiteralPath $SupP12)) { return $true }
  try {
    New-Item -ItemType Directory -Force -Path $SupDir | Out-Null
    $cert = New-SelfSignedCertificate -Subject 'CN=DJTECH colis retour' -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy Exportable -KeyAlgorithm RSA -KeyLength 2048 -NotAfter (Get-Date).AddYears(20)
    $sec = ConvertTo-SecureString $SupPwd -AsPlainText -Force
    try { Export-PfxCertificate -Cert $cert -FilePath $SupP12 -Password $sec -CryptoAlgorithmOption TripleDES_SHA1 -ErrorAction Stop | Out-Null } catch { Export-PfxCertificate -Cert $cert -FilePath $SupP12 -Password $sec | Out-Null }
    Export-Certificate -Cert $cert -FilePath $SupDer -Type CERT | Out-Null
    Write-Host '  Certificat de supervision créé (dossier « supervision »).' -ForegroundColor DarkGray
    return $true
  } catch { Write-Host "  Certificat de supervision impossible à créer : $_" -ForegroundColor Red; return $false }
}

# Wi-Fi utilisé par ce PC : son nom (netsh wlan show interfaces) et son mot de passe enregistré dans Windows
function Get-PcWifi {
  $netsh = Join-Path $env:SystemRoot 'System32\netsh.exe'
  $oem = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
  $ssid = $null
  foreach ($l in ((Run $netsh 'wlan show interfaces' 8000 $oem).out -split "`r?`n")) { if (-not $ssid -and $l -match '^\s*SSID\s*:\s*(.+?)\s*$') { $ssid = $Matches[1] } }
  if (-not $ssid) { return $null }
  $pwd = $null
  foreach ($l in ((Run $netsh "wlan show profile name=`"$ssid`" key=clear" 8000 $oem).out -split "`r?`n")) { if (-not $pwd -and $l -match '(?i)(Key Content|Contenu de la cl\S*)\s*:\s*(.+?)\s*$') { $pwd = $Matches[2] } }
  return [ordered]@{ ssid = $ssid; pwd = $pwd }
}

function Xml-Esc([string]$t) { return $t.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;') }
function Wifi-Profile([string]$ssid, [string]$pwd) {
  $g1 = [guid]::NewGuid().ToString().ToUpper(); $g2 = [guid]::NewGuid().ToString().ToUpper()
  $enc = 'Any'; $pw = "<key>Password</key><string>$(Xml-Esc $pwd)</string>"; if (-not $pwd) { $enc = 'None'; $pw = '' }
  return @"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>PayloadContent</key><array><dict>
<key>AutoJoin</key><true/><key>EncryptionType</key><string>$enc</string><key>HIDDEN_NETWORK</key><false/>$pw
<key>SSID_STR</key><string>$(Xml-Esc $ssid)</string>
<key>PayloadDisplayName</key><string>Wi-Fi</string><key>PayloadIdentifier</key><string>com.djtech.colis.wifi.$g1</string>
<key>PayloadType</key><string>com.apple.wifi.managed</string><key>PayloadUUID</key><string>$g1</string><key>PayloadVersion</key><integer>1</integer>
</dict></array>
<key>PayloadDisplayName</key><string>Wi-Fi DJTECH</string><key>PayloadIdentifier</key><string>com.djtech.colis.wifi</string>
<key>PayloadRemovalDisallowed</key><false/><key>PayloadType</key><string>Configuration</string>
<key>PayloadUUID</key><string>$g2</string><key>PayloadVersion</key><integer>1</integer>
</dict></plist>
"@
}

# passer les écrans de démarrage (comme 3uTools) : l'iPhone doit être sur l'écran « Bonjour » ; il sera effacé après les tests
function Prepare-Device {
  $x = Autre-Iphone; if ($x) { return $x }
  if (Get-Conflit -Force) { return [ordered]@{ ok = $false; message = '3uTools est ouvert (même réduit près de l''horloge) : utilise « Skip Setup » dans 3uTools, ou quitte-le complètement avant de réessayer.' } }
  $c = $script:Cur
  if ($c.state -ne 'pret' -or -not $c.udid) { return [ordered]@{ ok = $false; message = 'Aucun iPhone prêt branché.' } }
  if ($Tool -ne 'go-ios') { return [ordered]@{ ok = $false; message = 'Il faut go-ios pour ça.' } }
  # l'état lu au branchement peut être vieux (activé entre-temps à la main ou par 3uTools) : on le relit toujours
  $auto = $false; try { if ($script:Body) { $auto = [bool](($script:Body | ConvertFrom-Json).auto) } } catch {}
  $a0 = Find-Val (Parse-Json (Run $GoIos "info --udid=$($c.udid)" 15000).out) 'ActivationState'
  if ($a0) { $c.activation = $a0 }
  if ($auto -and (Est-Active $a0)) { return [ordered]@{ ok = $true; vientActif = $script:ActTente.ContainsKey([string]$c.udid); message = 'Déjà activé : rien de lancé.' } }
  Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Configuration initiale de ' + $c.productType + ' ...') -ForegroundColor Cyan
  $raw = [ordered]@{}; $vientActif = $false
  if (-not (Est-Active $c.activation)) {
    $v = Active-Apple $c
    $raw.activate = $v.run; $script:Raw = $raw
    if (-not $v.ok) { $script:Cur.state = 'lecture'; return [ordered]@{ ok = $false; icloud = $v.icloud; cause = $v.cause; vientActif = $false; message = $v.message; detail = $v.detail } }
    # attend que le service mcinstall soit pret apres l'activation (au plus ~16 s)
    for ($w = 0; $w -lt 8; $w++) {
      Start-Sleep -Seconds 2
      $cc0 = Lire-CloudConfig $c.udid
      if ($cc0.ok) { break }
    }
  }
  # Apple a accepté l'activation demandée d'ici : pas de blocage iCloud, même si « Localiser » est encore écrit dans sa mémoire
  $vientActif = $script:ActTente.ContainsKey([string]$c.udid)
  $wifi = $null; try { if ($script:Body) { $wifi = $script:Body | ConvertFrom-Json } } catch {}
  if (-not $wifi -or -not $wifi.ssid) { $pw = Get-PcWifi; if ($pw -and $pw.pwd) { $wifi = [pscustomobject]$pw } }   # rien de réglé dans la page : le Wi-Fi du PC
  $sup = Ensure-Supervision
  $a = "prepare --skip-all --locale=fr_FR --lang=fr --udid=$($c.udid)"
  if ($sup) { $a += " --certfile=`"$SupDer`" --orgname=DJTECH" }
  Etape 'ecrans'
  $r = Run $GoIos $a 120000
  $err1 = Erreur-GoIos ($r.out + "`n" + $r.err)
  $prepOk = ($r.code -eq 0 -and -not $err1)
  if (-not $prepOk) {
    Log-Lecteur ('prepare ' + $c.productType + ' essai1 code=' + $r.code + ' err=' + $err1)
    if ((Echec-Type $err1) -eq 'usb') {
      Start-Sleep -Seconds 4
      $cc1 = Lire-CloudConfig $c.udid
      if (-not $cc1.configured) {
        $r = Run $GoIos $a 60000
      } else {
        Log-Lecteur ('prepare ' + $c.productType + ' pas de relance : cloudconfig deja present')
      }
    }
  }
  $raw.prepare = $r; $script:Raw = $raw
  $errTxt = Erreur-GoIos ($r.out + "`n" + $r.err)
  $m = $errTxt; if ($m.Length -gt 300) { $m = $m.Substring(0, 300) }
  $prepOk = ($r.code -eq 0 -and -not $errTxt)
  # Wi-Fi : profil installé tant que l'iPhone est encore branché, puis redémarrage pour sortir du chargement infini
  $wifiMsg = ''; $wifiOk = $false; $wifiErr = ''
  if ($wifi -and $wifi.ssid -and $sup -and $prepOk) {
    Start-Sleep -Seconds 2
    Etape 'wifi'
    $pf = Join-Path $env:TEMP 'colis-retour-wifi.mobileconfig'
    [System.IO.File]::WriteAllText($pf, (Wifi-Profile ([string]$wifi.ssid) ([string]$wifi.pwd)), (New-Object System.Text.UTF8Encoding $false))
    for ($i = 0; $i -lt 3; $i++) {
      $rw = Run $GoIos "profile add `"$pf`" --p12file=`"$SupP12`" --password=$SupPwd --udid=$($c.udid)" 30000
      $raw.wifi = $rw
      $we = Erreur-GoIos ($rw.out + "`n" + $rw.err)
      if ($rw.code -eq 0 -and -not $we) { $wifiMsg = ' Wi-Fi « ' + $wifi.ssid + ' » installé.'; $wifiOk = $true; $wifiErr = ''; break }
      $wifiErr = $we
      if ($i -lt 2) { Start-Sleep -Seconds 5 }
    }
    Remove-Item -LiteralPath $pf -ErrorAction SilentlyContinue
    if (-not $wifiOk) { $wifiMsg = ' Le Wi-Fi n''a pas pu être installé : connecte-le à la main.' }
  } elseif ($wifi -and $wifi.ssid -and -not $sup -and $prepOk) { $wifiMsg = ' Wi-Fi non installé (certificat de supervision impossible à créer).' }
  if ($prepOk) {
    # go-ios prepare ne redémarre pas l'iPhone : sans redémarrage, iOS reste souvent bloqué en chargement infini
    if (-not $wifiOk) { Start-Sleep -Seconds 2 }
    Etape 'redemarrage'
    $rr = Run $GoIos "reboot --udid=$($c.udid)" 15000
    $raw.reboot = $rr; $script:Raw = $raw
    $rebErr = Erreur-GoIos ($rr.out + "`n" + $rr.err)
    $rebOk = ($rr.code -eq 0 -and -not $rebErr)
    Log-Lecteur ('prepare ' + $c.productType + ' ok wifi=' + $wifiOk + $(if ($wifiErr) { ' wifiErr=' + $wifiErr } else { '' }) + ' reboot=' + $rebOk + $(if (-not $rebOk -and $rebErr) { ' rebErr=' + $rebErr } else { '' }))
    $script:Cur.state = 'lecture'
    Write-Host ('           Écrans de démarrage passés.' + $(if ($rebOk) { ' Redémarrage lancé.' } else { ' Redémarrage auto non confirmé.' })) -ForegroundColor Green
    if ($wifiMsg) { Write-Host ('          ' + $wifiMsg) -ForegroundColor Green }
    $finMsg = $(if ($rebOk) { 'Configuration initiale faite : l''iPhone redémarre et va arriver sur l''écran d''accueil.' } else { 'Configuration initiale faite : si l''iPhone reste bloqué en chargement, redémarre-le à la main.' })
    return [ordered]@{ ok = $true; vientActif = $vientActif; message = $finMsg + $wifiMsg }
  }
  $script:Cur.state = 'lecture'
  Log-Lecteur ('prepare ' + $c.productType + ' echec code=' + $r.code + ' detail=' + $errTxt)
  Write-Host ('           Échec : ' + $m) -ForegroundColor Red
  $et = Echec-Type $errTxt
  $why = 'La configuration automatique n''a pas marché'
  if ($et -eq 'usb') { $why = 'Appareil activé, mais la liaison USB a coupé pendant la configuration : débranche-le, rebranche-le et réessaie.' }
  elseif ($errTxt -match '(?i)setting cloud config|\b14002\b|already.*config') { $why = 'L''iPhone a déjà une configuration : remets-le à zéro et réessaie.' }
  return [ordered]@{ ok = $false; cause = $et; vientActif = $vientActif; message = $why; detail = $m }
}

# ================= Tests appareils : diagnostic USB (/diag) et page de tests sur le téléphone (/test-mobile) =================
$script:RawDiag = [ordered]@{}
function Num($v) { if ($null -eq $v) { return $null }; $s = ([string]$v) -replace ',', '.'; $d = 0.0; if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }; return $null }

function Diag-Device {
  $c = $script:Cur; $raw = [ordered]@{}
  $out = [ordered]@{ ok = $false; kind = $null; udid = $c.udid; imei = $c.imei; imei2 = $c.imei2; sn = $c.sn; model = $null
    battery = [ordered]@{ health = $null; cycles = $null; level = $null; temp = $null; charging = $null; state = $null }
    panics = [ordered]@{ count = $null; last = $null }; fmip = $c.fmip; fmAccount = $c.fmAccount; activation = $c.activation
    mdm = $null; supervised = $null; profiles = @(); simlock = $null; parts = $null; notes = @() }
  try {
    if ($c.state -eq 'pret' -and $Tool -eq 'go-ios') {
      $out.kind = 'apple'; $out.model = $c.productType; $u = $c.udid
      # batterie : cycles, capacité réelle / d'origine, température
      try {
        $r = Run $GoIos "batteryregistry --udid=$u" 20000; $raw.batteryregistry = $r; $j = Parse-Json $r.out
        $cy = Num (Find-Val $j 'CycleCount'); $dc = Num (Find-Val $j 'DesignCapacity')
        $fc = Num (Find-Val $j 'NominalChargeCapacity'); if (-not $fc) { $fc = Num (Find-Val $j 'AppleRawMaxCapacity') }
        $t = Num (Find-Val $j 'Temperature'); $lv = Num (Find-Val $j 'CurrentCapacity'); $mx = Num (Find-Val $j 'MaxCapacity')
        $out.battery.cycles = $cy
        if ($dc -and $fc) { $out.battery.health = [math]::Round(100 * $fc / $dc) }
        if ($t) { $out.battery.temp = [math]::Round($t / 100, 1) }
        if ($lv -and $mx -and $mx -le 100) { $out.battery.level = $lv }
        $ch = Find-Val $j 'IsCharging'; if ($null -ne $ch) { $out.battery.charging = To-Bool $ch }
      } catch { $out.notes += 'batterie illisible' }
      try {
        $r = Run $GoIos "batterycheck --udid=$u" 15000; $raw.batterycheck = $r; $j = Parse-Json $r.out
        $lv = Num (Find-Val $j 'BatteryCurrentCapacity'); if ($null -ne $lv) { $out.battery.level = $lv }
        $ch = Find-Val $j 'BatteryIsCharging'; if ($null -ne $ch) { $out.battery.charging = To-Bool $ch }
      } catch {}
      # crashs carte mère : journaux « panic-full »
      try {
        $r = Run $GoIos "crash ls --udid=$u" 30000; $raw.crash = [ordered]@{ code = $r.code; err = $r.err; out = $(if ($r.out.Length -gt 4000) { $r.out.Substring(0, 4000) } else { $r.out }) }
        if ($r.code -eq 0 -or $r.out) {
          $names = @([regex]::Matches($r.out, 'panic-full[^"\s,\]]*') | ForEach-Object { $_.Value } | Select-Object -Unique)
          $out.panics.count = $names.Count
          $dates = @($names | ForEach-Object { if ($_ -match '(\d{4}-\d{2}-\d{2})-(\d{2})(\d{2})(\d{2})') { "$($Matches[1]) $($Matches[2]):$($Matches[3])" } } | Sort-Object)
          if ($dates.Count) { $out.panics.last = $dates[-1] }
        }
      } catch { $out.notes += 'journaux de crash illisibles' }
      # profils, MDM, supervision
      try {
        $r = Run $GoIos "profile list --udid=$u" 15000; $raw.profiles = $r
        $txt = $r.out
        $out.profiles = @([regex]::Matches($txt, '"PayloadDisplayName"\s*:\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        if ($r.code -eq 0) { $out.mdm = [bool]($txt -match '(?i)com\.apple\.mdm|"MDM"') }
        if ($txt -match '"IsSupervised"\s*:\s*(true|false)') { $out.supervised = ($Matches[1] -eq 'true') }
      } catch {}
      try {
        $r = Run $GoIos "lockdown get --domain=com.apple.mobile.chaperone --udid=$u" 8000; $raw.chaperone = $r
        if ($null -eq $out.supervised) { $s = Find-Val (Parse-Json $r.out) 'DeviceIsChaperoned'; if ($null -ne $s) { $out.supervised = To-Bool $s } }
      } catch {}
      # simlock : l'iPhone ne le donne pas clairement par USB, laissé vide si rien n'est lisible
      try {
        $r = Run $GoIos "lockdown get --domain=com.apple.mobile.iTunes --udid=$u" 8000; $raw.itunes = [ordered]@{ code = $r.code; out = $(if ($r.out.Length -gt 3000) { $r.out.Substring(0, 3000) } else { $r.out }) }
      } catch {}
      $out.ok = $true
    }
    elseif ($c.state -eq 'android') {
      $out.kind = 'android'; $out.model = $c.model
      $out.notes += 'Samsung / Android : modèle, région, IMEI et SN lus par le port modem. Tests matériels à faire à la main (*#0*# sur Samsung).'
      $out.ok = $true
    }
    else { $out.notes += 'Aucun appareil prêt branché.' }
  } catch { $out.notes += "Erreur : $_" }
  $script:RawDiag = $raw
  return $out
}

# ---------- page de tests ouverte sur le téléphone (Wi-Fi du même réseau) : écran, tactile, son, vibreur ----------
$MobilePort = 41991
$script:MobileToken = ([guid]::NewGuid().ToString('N')).Substring(0, 12)
$script:Mobile = [ordered]@{ at = 0; code = $null; defects = @(); note = '' }
# bilans envoyés par le téléphone (AutoTest_Mobile.html), le dernier par code entreprise, gardés en mémoire seulement
$script:Results = @{}
$AutoTestFile = Join-Path $PSScriptRoot 'AutoTest_Mobile.html'
function Save-Result($o) {
  if (-not $o.code) { return }
  $script:Results[$o.code] = $o
  if ($script:Results.Count -gt 200) { $old = @($script:Results.GetEnumerator() | Sort-Object { $_.Value.at } | Select-Object -First 50); foreach ($e in $old) { $script:Results.Remove($e.Key) } }
}
function Str-List($v) { return @(@($v) | Where-Object { $null -ne $_ -and "$_" -ne '' } | ForEach-Object { ([string]$_).Trim() } | Select-Object -First 60) }
function Lan-Ip {
  try { $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1; $ip = @($cfg.IPv4Address)[0].IPAddress; if ($ip) { return [string]$ip } } catch {}
  try { return [string](([System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) | Where-Object { $_.AddressFamily -eq 'InterNetwork' -and -not $_.ToString().StartsWith('127.') } | Select-Object -First 1)) } catch { return $null }
}
$MobileHtml = @'
<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no"><title>Test téléphone</title>
<style>body{margin:0;font:17px system-ui,sans-serif;background:#f4f5f7;color:#16181d}main{padding:14px}h1{font-size:20px;margin:4px 0 10px}.t{background:#fff;border:1px solid #d0d5dd;border-radius:12px;padding:12px;margin:10px 0}
.t b{display:block;margin-bottom:6px}.r{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px}button{font:600 16px system-ui;padding:11px 14px;border-radius:10px;border:1px solid #d0d5dd;background:#fff}
button.go{background:#1f5eff;color:#fff;border-color:#1f5eff}button.ok.on{background:#12805c;color:#fff}button.hs.on{background:#c4321c;color:#fff}.m{color:#667085;font-size:14px}
#full{position:fixed;inset:0;display:none;z-index:9}#full p{position:absolute;bottom:10px;width:100%;text-align:center;font-size:13px;color:#888;mix-blend-mode:difference}
#grid{position:fixed;inset:0;display:none;z-index:9;background:#fff;touch-action:none}#grid div{position:absolute;border:1px solid #ddd;box-sizing:border-box}#grid div.on{background:#12805c}</style></head><body><main>
<h1>Test de <span id="code"></span></h1><div class="m">Fais chaque test, puis « OK » ou « HS ». À la fin : « Envoyer au PC ».</div>
<div class="t"><b>Écran (couleurs)</b><span class="m">Touche l'écran pour passer blanc → noir → rouge → vert → bleu. Cherche taches, pixels morts, écran marqué (burn-in).</span><div class="r"><button class="go" onclick="colors()">Lancer</button></div><div class="r" data-k="屏幕有斑/坏点" data-n="Tache / pixel"></div><div class="r" data-k="烧屏" data-n="Burn-in"></div></div>
<div class="t"><b>Tactile</b><span class="m">Passe le doigt sur toutes les cases : elles deviennent vertes.</span><div class="r"><button class="go" onclick="grid()">Lancer</button></div><div class="r" data-k="触摸失灵" data-n="Tactile"></div></div>
<div class="t"><b>Haut-parleur</b><div class="r"><button class="go" onclick="tone()">Jouer un son</button></div><div class="r" data-k="扬声器坏" data-n="Haut-parleur"></div></div>
<div class="t"><b>Vibreur</b><span class="m">Vérifie-le avec le téléphone (bouton silencieux / sonnerie, ou *#0*# sur Samsung).</span><div class="r" data-k="震动坏" data-n="Vibreur"></div></div>
<div class="t"><b>Caméras, micro, Face ID</b><span class="m">Ouvre l'appli Appareil photo (avant et arrière), enregistre un mémo vocal et réécoute-le, vérifie Face ID / empreinte dans les Réglages.</span><div class="r" data-k="后摄问题" data-n="Caméra arrière"></div><div class="r" data-k="前摄问题" data-n="Caméra avant"></div><div class="r" data-k="麦克风坏" data-n="Micro"></div><div class="r" data-k="面容失效" data-n="Face ID / empreinte"></div></div>
<div class="t"><b>Note</b><input id="note" style="width:100%;font:inherit;padding:9px;border:1px solid #d0d5dd;border-radius:8px" placeholder="optionnel"></div>
<div class="r"><button class="go" style="width:100%;padding:15px" onclick="send()">Envoyer au PC</button></div><p id="st" class="m"></p></main>
<div id="full"><p>touche pour la couleur suivante</p></div><div id="grid"></div>
<script>
const q=new URLSearchParams(location.search),HS=new Set(),OK=new Set();document.getElementById('code').textContent=q.get('c')||'?';
document.querySelectorAll('[data-k]').forEach(r=>{r.innerHTML='<span style="align-self:center;min-width:120px">'+r.dataset.n+'</span><button class="ok">OK</button><button class="hs">HS</button>';
 r.onclick=e=>{const b=e.target.closest('button');if(!b)return;r.querySelectorAll('button').forEach(x=>x.classList.remove('on'));b.classList.add('on');if(b.classList.contains('hs')){HS.add(r.dataset.k);OK.delete(r.dataset.k);}else{OK.add(r.dataset.k);HS.delete(r.dataset.k);}};});
function colors(){const f=document.getElementById('full'),c=['#fff','#000','#f00','#0f0','#00f'];let i=0;f.style.background=c[0];f.style.display='block';f.onclick=()=>{i++;if(i>=c.length){f.style.display='none';return;}f.style.background=c[i];};}
function grid(){const g=document.getElementById('grid'),W=innerWidth,H=innerHeight,cw=W/6,ch=H/12;g.innerHTML='';for(let y=0;y<12;y++)for(let x=0;x<6;x++){const d=document.createElement('div');d.style.cssText=`left:${x*cw}px;top:${y*ch}px;width:${cw}px;height:${ch}px`;g.appendChild(d);}
 g.style.display='block';let n=0;const hit=(X,Y)=>{const el=document.elementFromPoint(X,Y);if(el&&el.parentNode===g&&!el.classList.contains('on')){el.classList.add('on');if(++n>=72)setTimeout(()=>g.style.display='none',300);}};
 g.ontouchmove=e=>{e.preventDefault();for(const t of e.touches)hit(t.clientX,t.clientY);};g.ontouchstart=g.ontouchmove;g.onmousemove=e=>e.buttons&&hit(e.clientX,e.clientY);g.ondblclick=()=>g.style.display='none';}
function tone(){try{const a=new(window.AudioContext||window.webkitAudioContext)(),o=a.createOscillator(),gg=a.createGain();o.frequency.value=660;gg.gain.value=.3;o.connect(gg).connect(a.destination);o.start();setTimeout(()=>{o.frequency.value=880},500);setTimeout(()=>o.stop(),1200);}catch(e){}}
async function send(){const s=document.getElementById('st');try{const r=await fetch('/mobile-result?t='+encodeURIComponent(q.get('t')||''),{method:'POST',body:JSON.stringify({code:q.get('c'),defects:[...HS],ok:[...OK],note:document.getElementById('note').value})});s.textContent=r.ok?'Envoyé au PC ✓':'Refusé par le PC';}catch(e){s.textContent='Le PC ne répond pas';}}
</script></body></html>
'@

# lit la demande jusqu'à la fin de ses en-têtes (ligne vide), même en plusieurs morceaux ; $null si elle est coupée, trop longue (16 Ko) ou trop lente (10 s)
# ce qui suit les en-têtes (début du corps) reste dans $ms
function Read-Entete($st, $ms, $buf) {
  $fin = (Get-Date).AddSeconds(10)
  while ($true) {
    $n = $st.Read($buf, 0, $buf.Length); if ($n -le 0) { return $null }
    $ms.Write($buf, 0, $n)
    $t = [System.Text.Encoding]::ASCII.GetString($ms.ToArray())
    $i = $t.IndexOf("`r`n`r`n", [System.StringComparison]::Ordinal)
    if ($i -gt 16384) { return $null }
    if ($i -ge 0) { return $t }
    if ($ms.Length -ge 16384 -or (Get-Date) -gt $fin) { return $null }
  }
}

function Serve-Mobile($client) {
  try {
    $client.ReceiveTimeout = 3000
    $buf = New-Object byte[] 16384; $st = $client.GetStream(); $ms = New-Object System.IO.MemoryStream
    $req = Read-Entete $st $ms $buf; if ($null -eq $req) { return }
    $he = $req.IndexOf("`r`n`r`n"); $body = ''
    if ($he -ge 0 -and $req -match '(?i)Content-Length:\s*(\d+)') {
      $len = [int64]$Matches[1]
      if ($len -gt 262144) { Send-Raw $client '413 Payload Too Large' 'application/json' '{"ok":false}'; return }
      while ($ms.Length - ($he + 4) -lt $len) { $n = $st.Read($buf, 0, $buf.Length); if ($n -le 0) { break }; $ms.Write($buf, 0, $n) }
      $all = $ms.ToArray(); if ($all.Length -gt $he + 4) { $body = [System.Text.Encoding]::UTF8.GetString($all, $he + 4, $all.Length - $he - 4) }
    }
    $parts = (($req -split "`r`n")[0]) -split ' '; $path = '/'; if ($parts.Count -gt 1) { $path = $parts[1] }
    if ($parts[0] -eq 'OPTIONS') { Send-Raw $client '204 No Content' 'text/plain' ''; return }
    $tok = ''; if ($path -match '[?&]t=([A-Za-z0-9]+)') { $tok = $Matches[1] }
    if ($tok -ne $script:MobileToken) { Send-Raw $client '403 Forbidden' 'text/plain; charset=utf-8' 'Lien expiré : rescanne le QR sur le PC.'; return }
    if ($parts[0] -eq 'GET' -and $path -like '/test-mobile*') { Send-Raw $client '200 OK' 'text/html; charset=utf-8' $MobileHtml; return }
    if ($parts[0] -eq 'GET' -and ($path -match '^/(\?|$)' -or $path -like '/AutoTest_Mobile.html*')) {
      # relu à chaque fois : une nouvelle version du fichier marche sans relancer le lecteur
      if (Test-Path -LiteralPath $AutoTestFile) { Send-Raw $client '200 OK' 'text/html; charset=utf-8' ([System.IO.File]::ReadAllText($AutoTestFile, [System.Text.Encoding]::UTF8)) } else { Send-Raw $client '200 OK' 'text/html; charset=utf-8' $MobileHtml }
      return
    }
    if ($parts[0] -eq 'POST' -and $path -like '/test-result*') {
      $j = $null; if ($body.Length -le 200000) { try { $j = $body | ConvertFrom-Json } catch {} }
      if (-not $j -or -not $j.code) { Send-Raw $client '400 Bad Request' 'application/json' '{"ok":false}'; return }
      $o = [ordered]@{ at = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); code = ([string]$j.code).Trim(); os = [string]$j.os; hz = (Num $j.hz); auto = $j.auto;
        defects_zh = (Str-List $j.defects_zh); defects_fr = (Str-List $j.defects_fr); ok_zh = (Str-List $j.ok_zh); text_zh = [string]$j.text_zh; note = '' }
      Save-Result $o
      Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Auto-test du téléphone reçu pour ' + $o.code + ' : ' + $(if ($o.defects_zh.Count) { $o.defects_zh -join ' ' } else { 'RAS' })) -ForegroundColor Green
      Send-Raw $client '200 OK' 'application/json' '{"ok":true}'; return
    }
    if ($parts[0] -eq 'POST' -and $path -like '/mobile-result*') {
      $j = $null; try { $j = $body | ConvertFrom-Json } catch {}
      if ($j) { $script:Mobile = [ordered]@{ at = [DateTimeOffset]::Now.ToUnixTimeMilliseconds(); code = [string]$j.code; defects = @($j.defects | ForEach-Object { [string]$_ }); ok = @($j.ok | ForEach-Object { [string]$_ }); note = [string]$j.note }; Save-Result ([ordered]@{ at = $script:Mobile.at; code = $script:Mobile.code; os = ''; hz = $null; auto = $null; defects_zh = $script:Mobile.defects; defects_fr = @(); ok_zh = $script:Mobile.ok; text_zh = ''; note = $script:Mobile.note }); Write-Host ((Get-Date).ToString('HH:mm:ss') + '  Tests du téléphone reçus pour ' + $j.code) -ForegroundColor Green }
      Send-Raw $client '200 OK' 'application/json' '{"ok":true}'; return
    }
    Send-Raw $client '404 Not Found' 'text/plain' ''
  } catch {} finally { try { $client.Close() } catch {} }
}
function Send-Raw($client, [string]$status, [string]$type, [string]$body) {
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
  $head = "HTTP/1.1 $status`r`nContent-Type: $type`r`nContent-Length: $($bytes.Length)`r`nAccess-Control-Allow-Origin: *`r`nAccess-Control-Allow-Methods: GET, POST, OPTIONS`r`nAccess-Control-Allow-Headers: Content-Type`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [System.Text.Encoding]::ASCII.GetBytes($head); $s = $client.GetStream(); $s.Write($hb, 0, $hb.Length); if ($bytes.Length) { $s.Write($bytes, 0, $bytes.Length) }; $s.Flush()
}

function To-Json($o) { return (ConvertTo-Json $o -Depth 6 -Compress) }

function Send($client, [int]$code, [string]$body) {
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
  $status = '200 OK'; if ($code -eq 204) { $status = '204 No Content' }
  $head = "HTTP/1.1 $status`r`nContent-Type: application/json; charset=utf-8`r`nContent-Length: $($bytes.Length)`r`nAccess-Control-Allow-Origin: *`r`nAccess-Control-Allow-Methods: GET, POST, OPTIONS`r`nAccess-Control-Allow-Headers: *`r`nAccess-Control-Allow-Private-Network: true`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
  $s = $client.GetStream(); $s.Write($hb, 0, $hb.Length); if ($bytes.Length) { $s.Write($bytes, 0, $bytes.Length) }; $s.Flush()
}

function Serve($client) {
  try {
    $client.ReceiveTimeout = 2000
    $buf = New-Object byte[] 8192; $st = $client.GetStream(); $ms = New-Object System.IO.MemoryStream
    $req = Read-Entete $st $ms $buf; if ($null -eq $req) { return }
    # corps de la demande (réglages Wi-Fi envoyés par la page)
    $script:Body = ''
    $he = $req.IndexOf("`r`n`r`n")
    if ($he -ge 0 -and $req -match '(?i)Content-Length:\s*(\d+)') {
      $len = [int64]$Matches[1]
      if ($len -gt 65536) { Send $client 200 '{"ok":false,"message":"requete trop grande"}'; return }
      while ($ms.Length - ($he + 4) -lt $len) { $n = $st.Read($buf, 0, $buf.Length); if ($n -le 0) { break }; $ms.Write($buf, 0, $n) }
      $all = $ms.ToArray(); if ($all.Length -gt $he + 4) { $script:Body = [System.Text.Encoding]::UTF8.GetString($all, $he + 4, $all.Length - $he - 4) }
    }
    $parts = (($req -split "`r`n")[0]) -split ' '
    $path = '/'; if ($parts.Count -gt 1) { $path = $parts[1] }
    # seulement la page ouverte sur ce PC (origine « null ») ou une adresse tapée à la main : jamais un site Internet
    $origin = ''; if ($req -match '(?im)^Origin:\s*(.+)$') { $origin = $Matches[1].Trim() }
    if ($origin -and $origin -ne 'null') { Send $client 200 '{"refuse":true}'; return }
    if ($parts[0] -eq 'OPTIONS') { Send $client 204 '' }
    elseif ($path -like '/etat*') { $o = $script:Cur; if ($o -is [System.Collections.IDictionary]) { $o['conflit'] = Get-Conflit; $o['vu'] = [long]($script:VuA.ToUniversalTime() - [datetime]'1970-01-01').TotalMilliseconds; if ($path -like '*vite=1*' -and -not $o['conflit']) { $script:next = Get-Date } }; Send $client 200 (To-Json $o) }
    elseif ($path -match '^/brut(\?|$)') { Send $client 200 (To-Json $script:Raw) }
    elseif ($path -like '/activer*') {
      # activer l'iPhone branché (comme 3uTools) : seulement depuis la page ouverte sur ce PC (origine « null »), jamais depuis un site
      $origin = ''; if ($req -match '(?im)^Origin:\s*(.+)$') { $origin = $Matches[1].Trim() }
      if ($origin -and $origin -ne 'null') { Send $client 200 (To-Json ([ordered]@{ ok = $false; message = 'refusé' })); return }
      # la page demande le suivi : réponse envoyée ligne par ligne (les étapes, puis le résultat). Sinon, le résultat seul, comme avant
      if ($script:Body -match '"suivi":true') {
        $hb = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json; charset=utf-8`r`nAccess-Control-Allow-Origin: *`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n")
        $st.Write($hb, 0, $hb.Length); $st.Flush(); $script:Suivi = $st
      }
      try { $o = $(if ($path -like '*config*') { Prepare-Device } else { Activate-Device }); if ($script:Suivi) { Suivi-Ligne (To-Json $o) } elseif ($script:Body -notmatch '"suivi":true') { Send $client 200 (To-Json $o) } } finally { $script:Suivi = $null }
    }
    elseif ($path -like '/brut-diag*') { Send $client 200 (To-Json $script:RawDiag) }
    elseif ($path -like '/diag*') { Send $client 200 (To-Json (Diag-Device)) }
    elseif ($path -like '/mobile-url*') {
      $c = ''; if ($path -match '[?&]c=([^&]+)') { $c = [uri]::UnescapeDataString($Matches[1]) }
      $tail = "/test-mobile?t=$($script:MobileToken)&c=$([uri]::EscapeDataString($c))"; $kind = 'ancienne'
      if (Test-Path -LiteralPath $AutoTestFile) { $tail = "/?code=$([uri]::EscapeDataString($c))&t=$($script:MobileToken)"; $kind = 'autotest' }
      $ip = Lan-Ip
      if (-not $script:MobileOn -or -not $ip) { Send $client 200 (To-Json ([ordered]@{ url = $null; message = 'Page mobile indisponible (réseau ou pare-feu).' })) }
      else { Send $client 200 (To-Json ([ordered]@{ url = "http://${ip}:$MobilePort$tail"; kind = $kind })) }
    }
    elseif ($path -like '/mobile-result*') { Send $client 200 (To-Json $script:Mobile) }
    elseif ($path -like '/test-result*') {
      $c = ''; if ($path -match '[?&]code=([^&]+)') { $c = ([uri]::UnescapeDataString($Matches[1])).Trim() }
      if ($c -and $script:Results.ContainsKey($c)) { Send $client 200 (To-Json $script:Results[$c]) }
      elseif (-not $c) { $last = $script:Results.Values | Sort-Object { $_.at } | Select-Object -Last 1; if ($last) { Send $client 200 (To-Json $last) } else { Send $client 200 '{}' } }
      else { Send $client 200 '{}' }
    }
    elseif ($path -like '/wifi-qr*') { $w = Get-PcWifi; Send $client 200 (To-Json ([ordered]@{ ssid = $(if ($w) { $w.ssid } else { $null }); pwd = $(if ($w) { $w.pwd } else { $null }) })) }   # pour le QR Android, page de ce PC seulement
    elseif ($path -like '/wifi*') { $w = Get-PcWifi; Send $client 200 (To-Json ([ordered]@{ ssid = $(if ($w) { $w.ssid } else { $null }); motDePasse = [bool]($w -and $w.pwd) })) }
    elseif ($path -like '/relire*') { $script:Cur.state = 'lecture'; $script:Paired = @{}; Send $client 200 (To-Json $script:Cur) }
    else { Send $client 200 (To-Json ([ordered]@{ lecteur = 'colis retour'; tool = $Tool })) }
  } catch {} finally { try { $client.Close() } catch {} }
}

Write-Host ''
Write-Host '  Lecteur iPhone pour « Enregistrement colis retour »' -ForegroundColor Cyan
Write-Host '  Laisse cette fenetre ouverte (tu peux la reduire). Branche l''iPhone, la page remplit l''IMEI toute seule.'
Write-Host ''
if (-not $Tool) {
  $script:Cur = [ordered]@{ state = 'outil'; message = 'go-ios ou libimobiledevice introuvable' }
  Write-Host '  Programme de lecture introuvable.' -ForegroundColor Red
  Write-Host '  Mets le dossier « go-ios » (avec ios.exe) a cote de ce fichier :'
  Write-Host "  $Dir"
} else {
  Write-Host "  Programme utilise : $Tool" -ForegroundColor DarkGray
}
$svc = Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue
if (-not $svc) { Write-Host '  Service Apple introuvable : installe 3uTools ou iTunes (il installe le service).' -ForegroundColor Yellow }
elseif ($svc.Status -ne 'Running') { Write-Host '  Le service Apple Mobile Device ne tourne pas : ouvre 3uTools une fois ou redemarre le PC.' -ForegroundColor Yellow }

$listener = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), $Port
try { $listener.Start() } catch { Write-Host "  Le lecteur est deja lance (port $Port occupe). Cette fenetre se ferme." -ForegroundColor Yellow; Start-Sleep -Seconds 5; exit }

# page de tests pour le téléphone, sur le réseau local (Windows peut demander d'autoriser PowerShell dans le pare-feu)
$script:MobileOn = $false
try { $mlist = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Any), $MobilePort; $mlist.Start(); $script:MobileOn = $true } catch { Write-Host "  Page de tests mobile indisponible (port $MobilePort) : $_" -ForegroundColor DarkGray }

$script:VuA = Get-Date   # début de la dernière recherche réussie : l'appareil affiché était branché à ce moment-là
$script:next = Get-Date
while ($true) {
  while ($listener.Pending()) { Serve ($listener.AcceptTcpClient()) }
  if ($script:MobileOn) { while ($mlist.Pending()) { Serve-Mobile ($mlist.AcceptTcpClient()) } }
  if ((Get-Date) -ge $script:next) { $t = Get-Date; try { Poll; $script:VuA = $t } catch { Write-Host ('  ' + $_) -ForegroundColor Red }; $script:next = (Get-Date).AddMilliseconds((Get-Attente)) }
  Start-Sleep -Milliseconds 100
}
