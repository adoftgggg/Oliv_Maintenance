$OemFile = Join-Path (Get-LogPath 'Etat') 'constructeur.json'

# journal des 3 runspaces constructeur (recherche, installation de l'outil, installation des mises à jour) : interface et
# fichier $Sync.OemLog ; ajouté en tête de chaque script par Start-OemJob
# BIOS, UEFI ou micrologiciel (Management Engine, Thunderbolt et TPM compris) : à ne pas interrompre, BitLocker suspendu avant.
# Même règle pour « Tout corriger » et pour l'installation (avant : 2 listes différentes, un Management Engine coché d'avance)
$OemFwLib = @'
function Test-OemFirmware($It) { "$($It.Title) $($It.Category)" -match '(?i)bios|uefi|firmware|micrologiciel|(?-i:\bME\b)|management engine|thunderbolt|\btpm\b' }
'@
. ([scriptblock]::Create($OemFwLib))
$OemLogLib = $OemFwLib + "`n" + @'
function Write-TaskLog([string]$Message, [string]$Level = 'INFO') {
    $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    $Sync.Queue.Enqueue($line)
    try { [IO.File]::AppendAllText($Sync.OemLog, $line + [Environment]::NewLine, [Text.Encoding]::UTF8) }
    catch {
        if (-not $Sync.OemLogErr) {
            $Sync.OemLogErr = $true
            $Sync.Queue.Enqueue(('{0} [WARN ] Écriture du journal constructeur impossible ({1}) : {2}' -f (Get-Date -Format 'HH:mm:ss'), $Sync.OemLog, $_.Exception.Message))
        }
    }
}
# arguments winget de l'outil du constructeur (installation automatique et bouton « Installer ... »). HP Image Assistant : le
# paquet winget HP.ImageAssistant extrait l'outil dans C:\SWSetup\HPImageAssistant (manifeste 5.3.7), dossier modifiable par
# tout utilisateur : l'outil y était refusé avant exécution (HPImageAssistant.exe.config non signé) et le bouton le
# réinstallait au même endroit, sans fin. Extraction forcée dans Program Files\HP\HPIA : --override remplace tous les
# paramètres du paquet (/s silencieux, /e extraction seule, /f dossier) ; --force : réinstallé même si winget le croit présent
function Get-OemToolArg([string]$Id) {
    $a = @('install', '-e', '--id', $Id, '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    # identifiant du Microsoft Store (12 caractères : Dell SupportAssist, Lenovo Vantage) : source msstore
    if ($Id -cmatch '^[0-9A-Z]{12}$') { $a += '--source', 'msstore' }
    if ($Id -eq 'HP.ImageAssistant') { $a += '--force', '--override', ('"/s /e /f \"{0}\""' -f (Join-Path $env:ProgramFiles 'HP\HPIA')) }
    $a
}
'@
# outils de Dell et de HP : recherche de l'outil, contrôles et bilan, communs à la recherche et à l'installation
$OemLogLib += "`n" + @'
function Invoke-Native([string]$FilePath, [string[]]$ArgumentList) {
    Write-TaskLog ('> {0} {1}' -f $FilePath, ($ArgumentList -join ' ')) 'CMD'
    $p = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WindowStyle Hidden -PassThru
    $Sync.OemChildPid = $p.Id
    try { $p.WaitForExit() } finally { $Sync.OemChildPid = $null }
    Write-TaskLog "Code retour : $($p.ExitCode)"
    $p.ExitCode
}
    # HP Image Assistant hors de Program Files (C:\HPIA, C:\SWSetup : modifiables par tout utilisateur avec les droits par
    # défaut de C:\ ; WinGet du profil) : dossier de l'outil copié dans C:\ProgramData\Oliv_Maintenance\Outils\HPIA
    # (écriture réservée aux administrateurs ; refus si ce dossier n'est pas protégé), exécuté depuis cette copie seulement
    # si l'outil porte la signature de HP et si CHAQUE fichier copié est soit signé par HP ou Microsoft, soit une simple
    # donnée (Test-HpiaDataFile). Avant : seuls .exe et .dll contrôlés, un HPImageAssistant.exe.config déposé par un
    # utilisateur standard (codeBase, appDomainManager) faisait charger son code dans HPIA exécuté en administrateur.
    function Test-HpiaDataFile([string]$Name) {
        [IO.Path]::GetExtension($Name).ToLowerInvariant() -in '.json', '.xml', '.txt', '.log', '.pdf', '.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico', '.rtf', '.md'
    }
    function Get-SafeHpia([string]$Exe) {
        foreach ($r in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($r -and $Exe.StartsWith($r.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $Exe } }
        if (-not $Sync.AppDirSafe) { throw "HP Image Assistant ($Exe) hors de Program Files et dossier de l'application ($env:ProgramData\Oliv_Maintenance) non sécurisé : outil non exécuté." }
        $dst = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\HPIA'
        if (Test-Path -LiteralPath $dst) { [_OlivM.SafeFs]::RemoveTree($dst) }
        [void][IO.Directory]::CreateDirectory($dst)
        Copy-Item -Path (Join-Path (Split-Path $Exe) '*') -Destination $dst -Recurse -Force -ErrorAction Stop
        $copy = Join-Path $dst (Split-Path $Exe -Leaf)
        $sig = Get-AuthenticodeSignature -LiteralPath $copy
        if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O="?HP Inc') { try { [_OlivM.SafeFs]::RemoveTree($dst) } catch { $null = $_ }; throw "HP Image Assistant ($Exe) : signature HP absente ou invalide, outil non exécuté." }
        # chaque fichier copié : simple donnée, ou signature valide ET éditeur HP Inc. ou Microsoft (programmes, bibliothèques,
        # scripts, paquets) ; tout autre fichier (.config, .manifest, script non signé...) fait refuser l'outil
        $bad = @(Get-ChildItem -LiteralPath $dst -Recurse -File -Force | Where-Object { -not (Test-HpiaDataFile $_.Name) } | Where-Object {
            # format non signable : erreur possible selon l'extension, fichier refusé
            $sg = $null; try { $sg = Get-AuthenticodeSignature -LiteralPath $_.FullName -ErrorAction Stop } catch { $sg = $null }
            -not $sg -or "$($sg.Status)" -ne 'Valid' -or "$($sg.SignerCertificate.Subject)" -notmatch 'O="?(HP Inc|Microsoft Corporation)\b' })
        if ($bad.Count) {
            try { [_OlivM.SafeFs]::RemoveTree($dst) } catch { $null = $_ }
            throw ('HP Image Assistant ({0}) : {1} {3} sans signature valide de HP ou Microsoft ({2}...), outil non exécuté. Installer HP Image Assistant dans Program Files (bouton « Installer HP Image Assistant »).' -f $Exe, $bad.Count, (@($bad | Select-Object -First 3 | ForEach-Object { $_.Name }) -join ', '), (Get-Plural $bad.Count 'fichier' 'fichiers'))
        }
        $copy
    }
                # dossier par défaut, sinon dossier d'installation inscrit par l'installeur (installation dans un autre dossier,
                # option COMMANDUPDATE1 du paquet) : retenu seulement sous Program Files (dcu-cli exécuté en administrateur,
                # jamais depuis un dossier modifiable par un utilisateur standard)
                $findDcu = {
                    $pf = @($env:ProgramFiles, ${env:ProgramFiles(x86)} | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' })
                    $loc = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
                        Where-Object { "$($_.DisplayName)" -match '^Dell Command \| Update' -and "$($_.InstallLocation)" } | ForEach-Object { "$($_.InstallLocation)" })
                    @(@($pf | ForEach-Object { $_ + 'Dell\CommandUpdate' }) + $loc) | ForEach-Object { try { [IO.Path]::GetFullPath((Join-Path $_ 'dcu-cli.exe')) } catch { $null = $_ } } |
                        Where-Object { $p = $_; ($pf | Where-Object { $p.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }) -and (Test-Path -LiteralPath $p -PathType Leaf) } | Select-Object -First 1
                }
                # copies sous Program Files (dont l'installation winget faite en administrateur, protégées) avant celles des
                # dossiers modifiables (C:\HPIA, WinGet du profil, C:\SWSetup), exécutées seulement après contrôle (Get-SafeHpia)
                $findHp = {
                $hpia = @("$env:ProgramFiles\HP\HPIA\HPImageAssistant.exe", "${env:ProgramFiles(x86)}\HP\HPIA\HPImageAssistant.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
                $inWg = { param($wd) if (Test-Path -LiteralPath $wd) { Get-ChildItem -LiteralPath $wd -Directory -Filter 'HP.ImageAssistant*' -ErrorAction SilentlyContinue | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Filter 'HPImageAssistant.exe' -File -Recurse -Depth 3 -ErrorAction SilentlyContinue } | Select-Object -First 1 -ExpandProperty FullName } }
                if (-not $hpia) { $hpia = & $inWg "$env:ProgramFiles\WinGet\Packages" }
                if (-not $hpia -and (Test-Path -LiteralPath "$env:SystemDrive\HPIA\HPImageAssistant.exe")) { $hpia = "$env:SystemDrive\HPIA\HPImageAssistant.exe" }
                if (-not $hpia) { $hpia = & $inWg "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" }
                if (-not $hpia -and (Test-Path -LiteralPath "$env:SystemDrive\SWSetup")) { $hpia = Get-ChildItem -LiteralPath "$env:SystemDrive\SWSetup" -Filter 'HPImageAssistant.exe' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName }
                $hpia
                }
# HP Image Assistant sans winget (catalogue abîmé, winget refusé par l'antivirus ou absent) : adresse de la dernière version lue
# sur la page officielle de l'outil (serveurs hp.com en HTTPS seulement), '' si introuvable
function Get-HpiaUrl([string]$Html) {
    "$(@([regex]::Matches($Html, '(?i)https://(?:[a-z0-9-]+\.)+hp\.com/[^\s"''<>]*?hp-hpia-(\d+(?:\.\d+){1,3})\.exe') | Where-Object { $_.Value -match '(?i)^https://([a-z0-9-]+\.)*hp\.com/' } | Sort-Object { [version]$_.Groups[1].Value } -Descending | Select-Object -First 1 | ForEach-Object { $_.Value }))"
}
# téléchargé dans le dossier protégé de l'application, exécuté seulement s'il porte la signature de HP, extrait dans Program
# Files\HP\HPIA (mêmes paramètres que par winget). Vrai si l'outil est en place ensuite
function Install-HpiaDirect {
    $d = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\HPIA-installation'
    try {
        if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non sécurisé.' }
        Write-TaskLog 'HP Image Assistant : winget indisponible, téléchargement direct depuis le site de HP.'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $u = Get-HpiaUrl (Invoke-WebRequest -Uri 'https://ftp.hp.com/pub/caps-softpaq/cmit/HPIA.html' -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).Content
        if (-not $u) { throw 'adresse de téléchargement introuvable sur la page de HP.' }
        if (Test-Path -LiteralPath $d) { [_OlivM.SafeFs]::RemoveTree($d) }
        [void][IO.Directory]::CreateDirectory($d); $f = Join-Path $d 'hp-hpia.exe'
        Invoke-WebRequest -Uri $u -OutFile $f -UseBasicParsing -TimeoutSec 300 -ErrorAction Stop
        $sig = Get-AuthenticodeSignature -LiteralPath $f
        if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O="?HP Inc') { throw 'signature HP absente ou invalide, fichier non exécuté.' }
        if ($Sync.OemCancelled) { throw 'installation interrompue (recherche annulée).' }
        $null = Invoke-Native $f @('/s', '/e', '/f', ('"{0}"' -f (Join-Path $env:ProgramFiles 'HP\HPIA')))
        $ok = Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'HP\HPIA\HPImageAssistant.exe')
        Write-TaskLog $(if ($ok) { 'HP Image Assistant installé.' } else { 'HP Image Assistant : outil absent après l''extraction.' }) $(if ($ok) { 'OK' } else { 'WARN' })
        $ok
    } catch { Write-TaskLog "HP Image Assistant, téléchargement direct : $($_.Exception.Message)" 'WARN'; $false }
    finally { if (Test-Path -LiteralPath $d) { try { [_OlivM.SafeFs]::RemoveTree($d) } catch { $null = $_ } } }
}
# pilotes Windows Update installés sans erreur par l'application : Windows Update repropose sans fin un pilote que Windows n'a
# pas retenu (pilote en place mieux adapté, appareil débranché) ; un pilote plus récent a un autre identifiant
function Get-WuDriverDone { $f = Join-Path $Sync.LogRoot '_etat\pilotes-installes.txt'; if (Test-Path -LiteralPath $f) { @([_OlivM.SharedFile]::ReadLines($f) | Where-Object { $_ }) } }
function Add-WuDriverDone([string]$Id) {
    try {
        if (@(Get-WuDriverDone) -contains $Id) { return }
        $f = Join-Path $Sync.LogRoot '_etat\pilotes-installes.txt'; [void][IO.Directory]::CreateDirectory((Split-Path $f))
        [_OlivM.SharedFile]::AppendText($f, $Id + [Environment]::NewLine)
    } catch { Write-Ignored 'Pilotes déjà installés' $_ }
}
# ---------- pilotes graphiques NVIDIA et AMD, pris chez leur fabricant (Windows Update les propose avec des mois de retard)
# version NVIDIA lue dans celle de Windows : « 32.0.16.2147 » = 621.47 (5 derniers chiffres)
function ConvertTo-NvVersion([string]$Driver) {
    $p = @($Driver -split '\.'); if ($p.Count -ne 4 -or $Driver -notmatch '^[\d.]+$') { return '' }
    $d = $p[2] + $p[3].PadLeft(4, '0'); if ($d.Length -lt 5) { return '' }
    $d = $d.Substring($d.Length - 5); '{0}.{1}' -f [int]$d.Substring(0, 3), $d.Substring(3)
}
# carte -> identifiants du catalogue NVIDIA (série et produit). Même nom pour la carte de bureau et la carte de portable
# (GTX 1050) : départagées par la série « (Notebooks) ». $null si la carte n'y est pas
function Get-NvProduct([string]$Name, [string]$Products, [string]$Series, [bool]$Laptop) {
    $rx = '<LookupValue[^>]*?ParentID="(\d+)"[^>]*>\s*<Name>([^<]*)</Name>\s*<Value>(\d+)</Value>'
    $nb = @{}; foreach ($m in [regex]::Matches($Series, $rx)) { $nb[$m.Groups[3].Value] = $m.Groups[2].Value -match '(?i)notebook|laptop|mobile' }
    $short = { param($t) ("$t" -replace '(?i)^NVIDIA\s+', '' -replace '\s+', ' ').Trim() }
    $all = @([regex]::Matches($Products, $rx) | ForEach-Object { @{ Psid = $_.Groups[1].Value; Pfid = $_.Groups[3].Value; Name = $_.Groups[2].Value } })
    $hit = @($all | Where-Object { $_.Name -eq $Name }); if (-not $hit.Count) { $hit = @($all | Where-Object { (& $short $_.Name) -eq (& $short $Name) }) }
    if ($hit.Count -gt 1) { $same = @($hit | Where-Object { [bool]$nb[$_.Psid] -eq $Laptop }); if ($same.Count) { $hit = $same } }
    if ($hit.Count) { $hit[-1] } else { $null }
}
# pilote AMD publié plus récent que l'installé : new, same, ou oem (pilote adapté par le fabricant du PC, « ...-Lenovo » :
# laissé en place, AMD renvoie lui-même au fabricant pour ces postes). $Branch : branche du pilote publié (26.20)
function Get-AmdState([string]$Soft, [string]$Release, [string]$Branch, [string]$Latest) {
    if ($Release -match '-\d{6}[a-z]?-\w+-(.+)$' -and $Matches[1] -notmatch '(?i)^(AMD|Radeon|ATI)') { return 'oem' }
    if ($Soft -match '^\d+\.\d+\.\d+$') { return $(if ([version]$Latest -gt [version]$Soft) { 'new' } else { 'same' }) }
    if ($Release -match '^(\d+\.\d+)\.') { return $(if ([version]$Branch -gt [version]$Matches[1]) { 'new' } else { 'same' }) }
    'same'
}
# adresse acceptée : serveurs de téléchargement du fabricant, en HTTPS, fichier .exe
function Test-GpuUrl([string]$Vendor, [string]$Url) {
    $Url -match $(if ($Vendor -eq 'nvidia') { '(?i)^https://([a-z0-9-]+\.)*download\.nvidia\.com/[^\s?#]+\.exe$' } else { '(?i)^https://drivers\.amd\.com/[^\s?#]+\.exe$' })
}
# cartes graphiques NVIDIA et AMD du poste (périphériques PCI) avec la version du pilote en place
function Get-GpuCard {
    @(foreach ($vc in @(Get-CimInstance Win32_VideoController -Property Name, PNPDeviceID, DriverVersion -ErrorAction Stop)) {
        if ("$($vc.PNPDeviceID)" -notmatch '^PCI\\VEN_(10DE|1002)&' -or -not "$($vc.DriverVersion)") { continue }
        $c = @{ Vendor = $(if ($Matches[1] -eq '10DE') { 'nvidia' } else { 'amd' }); Name = "$($vc.Name)".Trim(); Driver = "$($vc.DriverVersion)"; Soft = ''; Release = ''; Inf = ''; Hw = @() }
        try {
            $en = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Enum\$($vc.PNPDeviceID)" -ErrorAction Stop; $c.Hw = @(@($en.HardwareID) + @($en.CompatibleIDs) | Where-Object { $_ })
            $k = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$($en.Driver)" -ErrorAction Stop; $c.Inf = "$($k.InfPath)"
            $c.Soft = "$($k.RadeonSoftwareVersion)"; $c.Release = "$($k.ReleaseVersion)"
        } catch { Write-Ignored 'Version du pilote graphique' $_ }
        $c
    })
}
function Get-GpuWeb([string]$Url) {
    # octets lus en UTF-8 : sans jeu de caractères annoncé, PowerShell 5.1 déforme les accents et les marques déposées
    $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 30 -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' -ErrorAction Stop
    [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()).TrimStart([char]0xFEFF)
}
# le pilote (texte de son fichier .inf) reconnaît-il la carte ? $Hw : identifiants matériels et compatibles de la carte
function Test-InfHw([string]$Text, [string[]]$Hw) {
    foreach ($h in @($Hw | Where-Object { "$_" -match '&DEV_' })) { if ($Text -match ('(?im),\s*{0}\s*(?:$|;|,)' -f [regex]::Escape($h))) { return $true } }
    $false
}
# une version installable. $Kind : Game Ready ou Studio (NVIDIA), Optionnelle ou vide (AMD), Windows (pilote encore présent dans
# Windows, $Inf : remis sans téléchargement). $Size en octets, $Date en aaaa-mm-jj
function New-GpuItem($Card, [string]$Ver, [string]$Kind, [string]$Date, [string]$Size, [string]$Url, [string]$Inf) {
    $x = $(if ($Kind -eq 'Studio') { ':studio' } elseif ($Inf) { ':' + [IO.Path]::GetFileName($Inf) } else { '' })
    @{ Id = "gpu:$($Card.Vendor):$Ver$x"; Source = 'GPU'; Unattended = $true; Title = "Pilote graphique $($Card.Name)"; Version = $Ver; Kind = $Kind; Category = "Display  ·  $("$($Card.Vendor)".ToUpperInvariant())"; Severity = ''; Size = $Size; Date = $Date; Url = $Url; Inf = $Inf }
}
function ConvertTo-GpuSize([string]$Text) {
    if ($Text -match '([\d.]+)\s*(MB|GB)') { "$([long]([double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) * $(if ($Matches[2] -eq 'GB') { 1GB } else { 1MB })))" } else { '' }
}
# réponse du catalogue NVIDIA -> versions, la plus récente d'abord ; Studio reconnu au nom du fichier (« -nsd- »)
function Get-NvList($Json, $Card) {
    foreach ($e in @($Json.IDS)) {
        $i = $e.downloadInfo; $u = [uri]::UnescapeDataString("$($i.DownloadURL)")
        if ("$($i.Version)" -notmatch '^\d+\.\d+$' -or -not (Test-GpuUrl 'nvidia' $u)) { continue }
        $d = [DateTime]::MinValue; $t = [uri]::UnescapeDataString("$($i.ReleaseDateTime)")
        $ds = $(if ([DateTime]::TryParseExact($t, 'ddd MMM dd, yyyy', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$d)) { $d.ToString('yyyy-MM-dd') } else { '' })
        New-GpuItem $Card "$($i.Version)" $(if ($u -match '-nsd-') { 'Studio' } else { 'Game Ready' }) $ds (ConvertTo-GpuSize "$($i.DownloadURLFileSize)") $u ''
    }
}
# page d'AMD de la carte, sinon du processeur (graphique intégré : AMD publie le pilote sur la page du processeur). Noms comparés
# sans marque déposée ni suffixe (« Graphics », « w/ Radeon 840M », « 6-Core Processor »)
function Get-AmdPage([string]$Html, [string[]]$Names) {
    $cl = { param($x) ("$x" -replace '(?i)\((tm|r)\)|[\u2122\u00AE]', '' -replace '\s+', ' ' -replace '(?i)\s(w/|with)\s.*$|\s\d+-Core Processor.*$', '' -replace '(?i)\s(Graphics|Series)\s*$', '' -replace '(?i)^\s*AMD\s+', '').Trim().ToLowerInvariant() }
    $map = @{}
    foreach ($m in [regex]::Matches([Net.WebUtility]::HtmlDecode($Html), '"url":"(https://www\.amd\.com/en/support/downloads/drivers\.html/[^"\s]+)","title":"([^"]+)"')) { $k = & $cl ([Net.WebUtility]::HtmlDecode($m.Groups[2].Value)); if (-not $map.ContainsKey($k)) { $map[$k] = $m.Groups[1].Value } }
    foreach ($n in $Names) { $k = & $cl $n; if ($k -and $map.ContainsKey($k)) { return $map[$k] } }
    ''
}
# page de téléchargement d'AMD (actuelle ou anciennes versions) -> paquets complets de la section Windows 10 ou 11
function Get-AmdList([string]$Html, [string]$Os, $Card) {
    $a = $Html.IndexOf("Windows $Os - 64-Bit Edition"); if ($a -lt 0) { return }
    $z = [regex]::Match($Html.Substring($a + 20), 'Windows \d+ - (64|32)-Bit Edition'); $t = $(if ($z.Success) { $Html.Substring($a, 20 + $z.Index) } else { $Html.Substring($a) }); $seen = @{}
    foreach ($p in @($t -split '(?=Adrenalin \d+\.\d+\.\d+)' | Select-Object -Skip 1)) {
        $v = [regex]::Match($p, '^Adrenalin (\d+\.\d+\.\d+)([^<]{0,40})'); $u = [regex]::Match($p, 'https://drivers\.amd\.com/drivers/(?!installer/)[^"''\s<>]+\.exe').Value
        if (-not $v.Success -or $seen[$v.Groups[1].Value] -or -not (Test-GpuUrl 'amd' $u)) { continue }
        $seen[$v.Groups[1].Value] = $true
        New-GpuItem $Card $v.Groups[1].Value $(if ($v.Groups[2].Value -match 'Optional') { 'Optionnelle' } else { '' }) ([regex]::Match($p, '20\d\d-\d\d-\d\d').Value) (ConvertTo-GpuSize ([regex]::Match($p, '\d+(\.\d+)? (MB|GB)').Value)) $u ''
    }
}
# pilotes de la carte encore présents dans Windows, autres que celui en place : retour en arrière sans téléchargement
function Get-GpuStore($Card) {
    $rx = $(if ($Card.Vendor -eq 'nvidia') { '(?i)^NVIDIA' } else { '(?i)^(Advanced Micro Devices|AMD)' })
    foreach ($w in @(Get-WindowsDriver -Online -ErrorAction Stop | Where-Object { $_.ClassName -eq 'Display' -and "$($_.ProviderName)" -match $rx -and "$($_.Driver)" -ne $Card.Inf })) {
        $f = "$($w.OriginalFileName)"; if (-not [IO.File]::Exists($f)) { continue }
        $t = [IO.File]::ReadAllText($f); if (-not (Test-InfHw $t $Card.Hw)) { continue }
        $v = $(if ($Card.Vendor -eq 'nvidia') { ConvertTo-NvVersion "$($w.Version)" } else { [regex]::Match($t, '(?im)RadeonSoftwareVersion,,"([^"]+)"').Groups[1].Value }); if (-not $v) { $v = "$($w.Version)" }
        $i = New-GpuItem $Card $v 'Windows' $(if ($w.Date) { ([DateTime]$w.Date).ToString('yyyy-MM-dd') } else { '' }) '' '' $f
        $i.Maker = Get-AmdMaker ([regex]::Match($t, '(?im)ReleaseVersion,,"([^"]+)"').Groups[1].Value); $i
    }
}
# fabricant du PC pour qui AMD a adapté le pilote (« ...-261118a-206215C-Lenovo ») ; vide : pilote d'AMD
function Get-AmdMaker([string]$Release) { if ($Release -match '-\d{6}[a-z]?-\w+-(.+)$' -and $Matches[1] -notmatch '(?i)^(AMD|Radeon|ATI)') { $Matches[1] } else { '' } }
# ---------- composants déjà installés, retirés quand ils sont décochés : programme de désinstallation du fabricant, un par un
$GpuPkg = @{
    nvidia = @{ App = @('Display.NvApp', 'Display.GFExperience'); Audio = @('HDAudio.Driver'); PhysX = @('Display.PhysX'); Pcf = @('NVPCF'); Usbc = @('USBC') }
    amd    = @{ App = @('AMD Settings', 'AMD DVR64', 'AMD WVR64', 'AMD Install Manager'); Uep = @('AMD User Experience Program') }
}
function Get-GpuPkg([string]$Vendor) {
    foreach ($r in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in @(Get-ChildItem -LiteralPath $r -ErrorAction SilentlyContinue)) {
            $cmd = "$($k.GetValue('UninstallString'))"
            if ($Vendor -eq 'nvidia') { if ($k.PSChildName -notmatch '^\{[0-9A-Fa-f-]{36}\}_(.+)$') { continue }; $n = $Matches[1]; if ($cmd -notmatch 'NVI2\.DLL') { continue } }
            else { if ($k.PSChildName -notmatch '^\{[0-9A-Fa-f-]{36}\}$' -or "$($k.GetValue('Publisher'))" -notmatch '(?i)^(Advanced Micro Devices|AMD)') { continue }; $n = "$($k.GetValue('DisplayName'))".Trim() }
            foreach ($p in $GpuPkg[$Vendor].Keys) { if ($GpuPkg[$Vendor][$p] -contains $n) { @{ Key = $p; Name = $n; Id = $k.PSChildName; Cmd = $cmd } } }
        }
    }
}
# commande de retrait silencieux : options documentées par NVIDIA (-silent -n : sans redémarrage) et par Windows (MSI). Programme
# de NVIDIA accepté seulement dans Program Files ; $null sinon
function Get-GpuRemoveCmd([string]$Vendor, $Pkg) {
    if ($Vendor -eq 'amd') { return @{ Exe = "$env:windir\System32\msiexec.exe"; Arg = "/x $($Pkg.Id) /qn /norestart" } }
    $m = [regex]::Match("$($Pkg.Cmd)", '(?i)([a-z]:\\[^",]+\\NVIDIA Corporation\\Installer2\\InstallerCore\\NVI2\.DLL)')
    if (-not $m.Success -or $m.Value -match '\.\.' -or -not $m.Value.StartsWith($env:ProgramFiles, [StringComparison]::OrdinalIgnoreCase) -or "$($Pkg.Name)" -notmatch '^[\w.]+$') { return $null }
    @{ Exe = $(if ("$($Pkg.Cmd)" -match '(?i)\\System32\\rundll32') { "$env:windir\System32\rundll32.exe" } else { "$env:windir\SysWOW64\rundll32.exe" }); Arg = '"{0}",UninstallPackage {1} -silent -n' -f $m.Value, $Pkg.Name }
}
# ---------- NVIDIA App (ou GeForce Experience) retirée avec tout ce qu'elle amène (2.0.17). D'après les fichiers d'installation
# de NVIDIA (pilote 621.47), ni le pilote, ni le son HDMI, PhysX, NVPCF ou USB-C n'ont besoin de ces paquets. Ordre : celui qui
# dépend des autres d'abord. $NvShared : communs à d'autres programmes de NVIDIA (Broadcast...), gardés si l'un d'eux est là
$NvAppRest = @('ShadowPlay', 'FrameViewSdk', 'Display.NvApp.NvCPL', 'Display.NvApp.NvBackend', 'NvDLISR', 'Display.NvApp.MessageBus', 'VirtualAudio.Driver', 'NvTelemetry', 'NvContainer.AIUser', 'NvContainer.User', 'NvContainer.Session', 'NvContainer.LocalSystem', 'NvPlugin.Watchdog', 'NvContainer')
$NvShared = '^(NvContainer|NvPlugin\.Watchdog|NvTelemetry|VirtualAudio\.Driver|Display\.NvApp\.MessageBus)'
function Get-NvPkg {
    foreach ($r in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in @(Get-ChildItem -LiteralPath $r -ErrorAction SilentlyContinue)) {
            if ($k.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}_(.+)$') { $n = $Matches[1]; $cmd = "$($k.GetValue('UninstallString'))"; if ($cmd -match 'NVI2\.DLL') { @{ Name = $n; Cmd = $cmd } } }
        }
    }
}
# autre programme de NVIDIA présent : ni pilote et ses composants, ni NVIDIA App et ce qu'elle amène
function Test-NvOther([string[]]$Names) {
    @($Names | Where-Object { $_ -and $_ -notin $NvAppRest -and $_ -notmatch '^(Display\.(Driver|PhysX|NvApp|GFExperience|Optimus|Update|ControlPanel|NView|NVWMI|3DVision|NVIRUSB)|HDAudio\.Driver|NVPCF|USBC|MSVCRuntime\d*|Ansel)$' }).Count -gt 0
}
function Get-NvRest([string[]]$Names) { $o = Test-NvOther $Names; @($NvAppRest | Where-Object { $Names -contains $_ -and -not ($o -and $_ -match $NvShared) }) }
# dossiers propres à NVIDIA App : programme, téléchargements, cache et réglages de chaque compte. Ni les profils 3D des jeux
# (Drs), ni le cache des shaders, ni les vidéos et captures, rangées dans les dossiers personnels
function Get-NvAppDir([bool]$Shared) {
    $n = @('NVIDIA App', 'NVIDIA GeForce Experience', 'ShadowPlay', 'FrameViewSDK') + $(if ($Shared) { @() } else { 'NvContainer', 'NvBackend', 'NvTelemetry' })
    $l = @(foreach ($r in $env:ProgramFiles, ${env:ProgramFiles(x86)}) { if ($r) { foreach ($x in $n) { "$r\NVIDIA Corporation\$x" } } })
    $l += @(foreach ($x in 'NVIDIA App', 'NvApp-UpdateFramework', 'Downloader', 'GeForce Experience', 'NVIDIA GeForce Experience') { "$env:ProgramData\NVIDIA Corporation\$x" })
    $l += @(foreach ($u in @(Get-ChildItem -LiteralPath (Split-Path $env:PUBLIC) -Directory -ErrorAction SilentlyContinue)) { foreach ($x in 'NVIDIA App', 'NVIDIA GeForce Experience', 'NVIDIA Share', 'NVIDIA Overlay') { "$($u.FullName)\AppData\Local\NVIDIA Corporation\$x" } })
    @($l | Where-Object { [IO.Directory]::Exists($_) })
}
function Test-NvAppTask([string]$Name) { $Name -match '^(NVIDIA App SelfUpdate|NVIDIA GeForce Experience SelfUpdate|NvDriverUpdateCheckDaily|NvNodeLauncher|NvBatteryBoostCheckOnLogon|NvTmMon|NvTmRep\w*)(_\{|$)' -or $Name -eq 'FvSDKRLATask' }
# désinstallation d'un paquet de NVIDIA, sans fenêtre (programme absent : rundll32 afficherait une erreur et attendrait)
function Invoke-GpuRemove([string]$Vendor, $Pkg) {
    try {
        $c = Get-GpuRemoveCmd $Vendor $Pkg; if (-not $c) { throw 'programme de désinstallation non reconnu' }
        if ($Vendor -eq 'nvidia' -and -not [IO.File]::Exists([regex]::Match($c.Arg, '^"([^"]+)"').Groups[1].Value)) { throw 'programme de désinstallation absent' }
        $psi = [Diagnostics.ProcessStartInfo]::new($c.Exe, $c.Arg); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $pr = [Diagnostics.Process]::Start($psi); if (-not $pr.WaitForExit(600000)) { throw 'pas de réponse au bout de 10 minutes' }
        Write-TaskLog "Composant $($Pkg.Name) : désinstallation terminée (code $($pr.ExitCode))."
        # redémarrage demandé par le désinstallateur lui-même (NVIDIA : 1, Windows : 3010)
        if ($pr.ExitCode -eq $(if ($Vendor -eq 'nvidia') { 1 } else { 3010 })) { Add-GpuBoot "${Vendor}:$(if ($Pkg.Key) { $Pkg.Key } else { 'App' })" 'en place' 'retiré' }
    } catch { Write-TaskLog "Composant $($Pkg.Name) non retiré : $($_.Exception.Message)" 'WARN' }
}
# restes de NVIDIA App, une fois celle-ci désinstallée : paquets amenés avec elle, tâches planifiées, dossiers. Renvoie ce qui reste
function Clear-NvAppRest {
    $l = @(Get-NvPkg | ForEach-Object { $_.Name }); if (@($l | Where-Object { $_ -in 'Display.NvApp', 'Display.GFExperience' }).Count) { return }
    # liste relue à chaque fois : le programme de NVIDIA retire parfois plusieurs paquets d'un coup
    foreach ($n in @(Get-NvRest $l)) { $p = @(Get-NvPkg | Where-Object { $_.Name -eq $n })[0]; if ($p) { Invoke-GpuRemove 'nvidia' $p } }
    $l = @(Get-NvPkg | ForEach-Object { $_.Name }); $rest = @(Get-NvRest $l)
    try { foreach ($t in @(Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { Test-NvAppTask "$($_.TaskName)" })) { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath '\' -Confirm:$false -ErrorAction Stop; Write-TaskLog "Tâche planifiée retirée : $($t.TaskName)." } } catch { Write-TaskLog "Tâches de NVIDIA App : $($_.Exception.Message)" 'WARN' }
    # paquet encore en place : ses dossiers sont gardés
    if (-not $rest.Count) { foreach ($d in @(Get-NvAppDir (Test-NvOther $l))) { try { [_OlivM.SafeFs]::RemoveTree($d); Write-TaskLog "Dossier retiré : $d" } catch { Write-TaskLog "Dossier gardé pour l'instant ($d) : $($_.Exception.Message)" 'WARN' } } }
    $rest
}
# NVIDIA App absente, mais des restes : paquets, ou dossiers de l'application
function Test-NvAppRest([string[]]$Names) { [bool](@($Names | Where-Object { $_ -in 'Display.NvApp', 'Display.GFExperience' }).Count -eq 0 -and (@(Get-NvRest $Names).Count -or @(Get-NvAppDir $true).Count)) }
# composants présents ; Rest : restes de NVIDIA App
function Get-GpuHas([string]$Vendor) { @(Get-GpuPkg $Vendor | ForEach-Object { $_.Key } | Select-Object -Unique) + $(if ($Vendor -eq 'nvidia' -and (Test-NvAppRest @(Get-NvPkg | ForEach-Object { $_.Name }))) { 'Rest' }) | Where-Object { $_ } }
# jugé sur ce qui reste en place, pas sur le code rendu. Renvoie les composants non retirés
function Remove-GpuPart([string]$Vendor, [string[]]$Drop) {
    foreach ($p in @(Get-GpuPkg $Vendor | Where-Object { $Drop -contains $_.Key })) { Invoke-GpuRemove $Vendor $p }
    if ($Vendor -eq 'nvidia' -and @($Drop | Where-Object { $_ -in 'App', 'Rest' }).Count) { Clear-NvAppRest }
    @(Get-GpuPkg $Vendor | Where-Object { $Drop -contains $_.Key } | ForEach-Object { $_.Name })
}
# état de chaque carte (une par fabricant) : version installée, version publiée (Item), toutes les versions installables (List),
# composants présents (Has). State : ok (à jour), new (plus récent publié), oem (pilote adapté par le fabricant du PC, Maker :
# laissé en place sauf demande), err (non vérifié, Msg). $Sync.GpuKind : gamme NVIDIA suivie (Game Ready ou Studio)
function Get-GpuState {
    if ("$env:PROCESSOR_ARCHITECTURE$env:PROCESSOR_ARCHITEW6432" -match 'ARM64') { return }
    $cards = @(Get-GpuCard); if (-not $cards.Count) { return }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $done = @(Get-WuDriverDone); $w11 = [Environment]::OSVersion.Version.Build -ge 22000
    $lap = @((Get-CimInstance Win32_SystemEnclosure -Property ChassisTypes -ErrorAction SilentlyContinue).ChassisTypes | Where-Object { [int]$_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }).Count -gt 0
    foreach ($vd in 'nvidia', 'amd') {
        $c = @($cards | Where-Object { $_.Vendor -eq $vd })[0]; if (-not $c) { continue }
        $s = @{ Vendor = $vd; Name = $c.Name; Cur = ''; New = ''; State = 'err'; Msg = ''; Laptop = $lap; Maker = ''; Item = $null; List = @(); Has = @(Get-GpuHas $vd); Real = @(if ($vd -eq 'nvidia') { Get-NvReal }); Tel = $(if ($vd -eq 'nvidia') { Get-NvTelState } else { '' }); Mpo = [bool](Test-MpoRead) }
        try {
            if ($vd -eq 'nvidia') {
                $s.Cur = ConvertTo-NvVersion $c.Driver
                $api = 'https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID='
                $pr = Get-NvProduct $c.Name (Get-GpuWeb ($api + '3')) (Get-GpuWeb ($api + '2')) $lap
                if (-not $pr) { throw 'carte absente du catalogue de NVIDIA' }
                $q = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=$($pr.Psid)&pfid=$($pr.Pfid)&osID=$(if ($w11) { 135 } else { 57 })&languageCode=1033&beta=0&dltype=-1&dch=1&qnf=0&sort1=0&numberOfResults=30"
                $s.List = @(Get-NvList (Get-GpuWeb "$q&isWHQL=1&upCRD=0" | ConvertFrom-Json) $c)
                # gamme Studio : absente pour certaines cartes, sans effet sur le reste
                try { $s.List = @($s.List) + @(Get-NvList (Get-GpuWeb "$q&isWHQL=0&upCRD=1" | ConvertFrom-Json) $c | Where-Object { $_.Kind -eq 'Studio' }) } catch { Write-Ignored 'Versions Studio de NVIDIA' $_ }
                if (-not $s.List.Count -or -not $s.Cur) { throw 'réponse de NVIDIA illisible' }
                $s.Item = @($s.List | Where-Object { $_.Kind -eq "$($Sync.GpuKind)" })[0]; if (-not $s.Item) { $s.Item = $s.List[0] }
                $s.New = $s.Item.Version; $s.State = $(if ([version]$s.New -le [version]$s.Cur -or $done -contains $s.Item.Id) { 'ok' } else { 'new' })
            } else {
                $s.Cur = $(if ($c.Soft) { $c.Soft } else { $c.Driver }); $s.Maker = Get-AmdMaker $c.Release; if ($s.Maker) { $s.State = 'oem' }
                $cpu = "$((Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue).ProcessorNameString)"
                $pg = Get-AmdPage (Get-GpuWeb 'https://www.amd.com/en/support/download/drivers.html') @($c.Name, $cpu); if (-not $pg) { throw 'carte absente du catalogue d''AMD' }
                $h = Get-GpuWeb $pg; $os = $(if ($w11) { '11' } else { '10' }); $s.List = @(Get-AmdList $h $os $c)
                try { $s.List = @($s.List) + @(Get-AmdList (Get-GpuWeb ($pg -replace '/downloads/drivers\.html/', '/downloads/previous-drivers.html/')) $os $c | Where-Object { $v = $_.Version; -not @($s.List | Where-Object { $_.Version -eq $v }).Count }) } catch { Write-Ignored 'Anciennes versions d''AMD' $_ }
                if (-not $s.List.Count) { throw 'page de téléchargement d''AMD illisible' }
                # version conseillée d'abord ; les « Optional » restent au choix
                $s.Item = @($s.List | Where-Object { -not $_.Kind })[0]; if (-not $s.Item) { $s.Item = $s.List[0] }; $s.New = $s.Item.Version
                $br = [regex]::Match($h, '/drivers/installer/(\d+\.\d+)/').Groups[1].Value; if (-not $br) { $br = '0.0' }
                if (-not $s.Maker) { $s.State = $(if ((Get-AmdState $c.Soft $c.Release $br $s.New) -ne 'new' -or $done -contains $s.Item.Id) { 'ok' } else { 'new' }) }
            }
        } catch {
            # site injoignable : dernière liste connue gardée, la fenêtre reste accessible (composants, réglages)
            $s.Msg = "$($_.Exception.Message)".Trim(); $o = @($Sync.GpuResult.Cards | Where-Object { $_ -and "$($_.Vendor)" -eq $vd -and "$($_.Name)" -eq $c.Name })[0]
            if (-not $s.Item -and $o.Item) { $s.Item = $o.Item; $s.New = "$($o.New)"; $s.List = @($o.List | Where-Object { $_ -and -not $_.Inf }) }
        }
        try { $s.List = @($s.List) + @(Get-GpuStore $c) } catch { Write-Ignored 'Pilotes graphiques présents dans Windows' $_ }
        $s
    }
}
# ---------- installation d'AMD sans fenêtre (2.0.16 ; avant : installateur d'AMD ouvert, étapes à suivre). Pilote seul : fichiers
# signés installés par Windows, aucun programme d'AMD lancé. Avec Adrenalin : programme d'AMD en mode silencieux (-INSTALL,
# documenté par AMD), son programme d'envoi de statistiques (AUEP) n'étant pas extrait du paquet
function Get-AmdExtract([string[]]$List, $Opt) {
    $has = { param($p) @($List | Where-Object { "$_" -like "$p/*" }).Count -gt 0 }
    if (-not (& $has 'Packages/Drivers/Display')) { return '' }
    if (@($Opt.Parts) -contains 'App') { if (@($List) -notcontains 'Setup.exe') { return '' }; return $(if ($Opt.Telemetry) { '*' } else { '--exclude "Packages/Apps/AUEP64"' }) }
    '"Packages/Drivers/Display"' + $(if (@($Opt.Parts) -contains 'Audio' -and (& $has 'Packages/Drivers/Audio/hdmi')) { ' "Packages/Drivers/Audio/hdmi"' } else { '' })
}
# le programme d'AMD rend 0 même en échec (constaté) : résultat lu dans son compte rendu, écrit en UTF-16 sans l'annoncer
function Get-AmdResultCode([string]$Text) { $m = @([regex]::Matches($Text.Replace("$([char]0)", ''), 'ResultCode\s*=\s*(\d+)')); if ($m.Count) { [int]$m[-1].Groups[1].Value } else { -1 } }
function Install-AmdPackage([string]$File, [string]$Dir, $Opt, [string[]]$Hw) {
    $sel = Get-AmdExtract @((Invoke-NvTar ('-tf "{0}"' -f $File)).Out -split '\r?\n') $Opt
    if (-not $sel) { throw 'cette version de Windows ne sait pas ouvrir le paquet d''AMD.' }
    [void][IO.Directory]::CreateDirectory($Dir)
    $r = Invoke-NvTar ('-xf "{0}" -C "{1}" {2}' -f $File, $Dir, $(if ($sel -eq '*') { '' } else { $sel })); if ($r.Code -ne 0) { throw "extraction du paquet d'AMD en échec (code $($r.Code))." }
    $inf = @(Get-ChildItem -LiteralPath (Join-Path $Dir 'Packages\Drivers\Display') -Filter '*.inf' -File -Recurse | ForEach-Object { $t = [IO.File]::ReadAllText($_.FullName); @{ F = $_.FullName; Main = $t -match '(?im)^\s*Class\s*=\s*"?Display\b'; Ok = Test-InfHw $t $Hw } })
    $main = @($inf | Where-Object { $_.Main -and $_.Ok })[0]; if (-not $main) { throw 'ce pilote d''AMD ne prend pas en charge cette carte.' }
    if (@($Opt.Parts) -contains 'App') {
        $exe = Join-Path $Dir 'Setup.exe'; $sig = Get-AuthenticodeSignature -LiteralPath $exe
        if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O="?Advanced Micro Devices') { throw 'signature d''AMD absente sur le programme d''installation : non exécuté.' }
        $log = Join-Path $Dir 'resultat.log'; [void](Invoke-Native $exe @('-INSTALL', '-OUTPUT', "`"$log`"")); $lim = [DateTime]::Now.AddMinutes(30)
        while (@(Get-Process -ErrorAction SilentlyContinue | Where-Object { "$($_.Path)" -like "$Dir\*" }).Count -and [DateTime]::Now -lt $lim) { Start-Sleep -Seconds 3 }
        $rc = $(if ([IO.File]::Exists($log)) { Get-AmdResultCode ([IO.File]::ReadAllText($log)) } else { -1 }); Write-TaskLog "Programme d'AMD : résultat $rc."; return $rc
    }
    # composants du pilote (OpenCL, OpenGL, Vulkan...) mis à disposition de Windows, puis le pilote, qui les demande
    foreach ($i in @($inf | Where-Object { -not $_.Main })) { $c = Invoke-Native "$env:windir\System32\pnputil.exe" @('/add-driver', "`"$($i.F)`""); if ($c -notin 0, 259, 3010) { Write-TaskLog "Composant $([IO.Path]::GetFileName($i.F)) non ajouté (code $c)." 'WARN' } }
    $rc = Install-GpuInf $main.F
    $hd = @(Get-ChildItem -LiteralPath (Join-Path $Dir 'Packages\Drivers') -Filter 'AtihdWT6.inf' -File -Recurse)[0]
    if ($rc -in 0, 3010 -and $hd) { $c = Install-GpuInf $hd.FullName; if ($c -eq 3010) { $rc = 3010 } elseif ($c) { Write-TaskLog "Son HDMI d'AMD non installé (code $c)." 'WARN' } }
    $rc
}
# pilote imposé à la carte, même plus ancien que celui en place : code 0, 3010 (redémarrage) ou erreur de Windows
function Install-GpuInf([string]$Inf) { $r = [_OlivM.PiloteInf]::Install($Inf, $true); if ($r[0]) { $r[0] } elseif ($r[1]) { 3010 } else { 0 } }
# ---------- paquet NVIDIA réduit aux composants choisis (même principe que NVCleanstall) : dossiers utiles extraits du paquet
# signé, puis installés par le programme de NVIDIA, sans modifier aucun de ses fichiers
$NvFolder = @{ Audio = 'HDAudio'; PhysX = 'PhysX'; Pcf = 'NVPCF'; Usbc = 'PPC' }
# éléments à extraire : programme d'installation, pilote, composants choisis, et les textes de licence que l'installeur
# contrôle. NVIDIA App (Parts contient App) : tout le paquet, moins les composants décochés
function Get-NvExtract([string[]]$List, [string[]]$Parts) {
    $all = @($List | Where-Object { $_ }); $top = @($all | ForEach-Object { ($_ -split '/')[0] } | Select-Object -Unique)
    if (-not ($top -contains 'setup.exe' -and $top -contains 'setup.cfg' -and $top -contains 'NVI2' -and @($all | Where-Object { $_ -match '^Display\.Driver/[^/]+\.nvi$' }).Count)) { return @() }
    $off = @($NvFolder.Keys | Where-Object { $Parts -notcontains $_ } | ForEach-Object { $NvFolder[$_] })
    if ($Parts -contains 'App') { return @($top | Where-Object { $_ -notin $off }) }
    $want = @('setup.exe', 'setup.cfg', 'EULA.txt', 'ListDevices.txt', 'NVI2', 'Display.Driver') + @($Parts | ForEach-Object { $NvFolder[$_] })
    @($top | Where-Object { $_ -in $want }) + @($all | Where-Object { $_ -match '^(NvApp|GFExperience)/(Unified_EULA|PrivacyPolicy|FunctionalConsent|EULA)' } | ForEach-Object { ($_ -split '/')[0..1] -join '/' } | Select-Object -Unique)
}
# paramètres du programme d'installation de NVIDIA (section options de son setup.cfg) : silencieux, sans redémarrage ;
# enableTelemetry : envois de l'installateur, et réglage transmis au pilote et au panneau de configuration. Coupée sauf demande
function Get-NvSetupArg($Opt) {
    @('-s', '-noreboot') + $(if ($Opt.Telemetry) { @() } else { @('-enableTelemetry:false') }) + $(if ($Opt.Clean) { @('-clean') } else { @() })
}
# lecteur d'archives de Windows (tar.exe, Windows 10 1803 et suivants)
function Invoke-NvTar([string]$Arg) {
    $t = "$env:windir\System32\tar.exe"; if (-not [IO.File]::Exists($t)) { throw 'outil d''extraction de Windows (tar.exe) absent.' }
    $psi = [Diagnostics.ProcessStartInfo]::new($t, $Arg); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
    $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEnd(); $p.WaitForExit(); @{ Code = $p.ExitCode; Out = $o }
}
function Expand-NvPackage([string]$File, [string]$Dir, [string[]]$Parts) {
    $l = Invoke-NvTar ('-tf "{0}"' -f $File); $inc = @(Get-NvExtract @($l.Out -split '\r?\n') $Parts)
    if (-not $inc.Count) { throw 'cette version de Windows ne sait pas ouvrir le paquet de NVIDIA : recommencer en cochant tous les composants.' }
    [void][IO.Directory]::CreateDirectory($Dir)
    $r = Invoke-NvTar ('-xf "{0}" -C "{1}" {2}' -f $File, $Dir, (@($inc | ForEach-Object { '"{0}"' -f $_ }) -join ' '))
    $exe = Join-Path $Dir 'setup.exe'
    if ($r.Code -ne 0 -or -not [IO.File]::Exists($exe)) { throw "extraction du paquet de NVIDIA en échec (code $($r.Code))." }
    $sig = Get-AuthenticodeSignature -LiteralPath $exe
    if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O="?NVIDIA Corporation') { throw 'signature de NVIDIA absente sur le programme d''installation : non exécuté.' }
    Write-TaskLog ('Composants installés : {0}.' -f (@($inc | Where-Object { $_ -notmatch '[./]|^NVI2$' -or $_ -eq 'Display.Driver' }) -join ', '))
    $exe
}
# ---------- réglages avancés NVIDIA (facultatifs), appliqués après l'installation, jamais dans le paquet : pilote et signature
# intacts, donc compatible avec les anti-triche. Chaque valeur d'avant est gardée ($Sync.NvBackup) et remise quand le réglage
# est décoché. Noms et emplacements relevés dans le pilote 621.47
function Get-NvClassKey([string]$Guid) {
    foreach ($k in @(Get-ChildItem -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$Guid" -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
        if ("$($k.GetValue('ProviderName'))" -match 'NVIDIA' -and "$($k.GetValue('MatchingDeviceId'))" -match '(?i)ven_10de') { "SYSTEM\CurrentControlSet\Control\Class\$Guid\$($k.PSChildName)" }
    }
}
# valeurs de registre d'un réglage : { P : clé sous HKLM, N : nom, V : valeur, K : type, D : valeur d'origine, vide = absente }
function Get-NvTweakReg([string]$Id) {
    switch ($Id) {
        'Mpo' { @{ P = 'SOFTWARE\Microsoft\Windows\Dwm'; N = 'OverlayTestMode'; V = 5; K = 'DWord'; D = $null } }
        'Tel' { @{ P = 'SYSTEM\CurrentControlSet\Services\NVDisplay.ContainerLocalSystem\Parameters\LocalSystem\_DisplayDriverRAS'; N = 'DisableLoad'; V = 1; K = 'DWord'; D = 2 } }
        'Dlss' { @{ P = 'SOFTWARE\NVIDIA Corporation\Global\NGXCore'; N = 'ShowDlssIndicator'; V = 1024; K = 'DWord'; D = $null } }
        'Hdcp' { foreach ($c in @(Get-NvClassKey '{4d36e968-e325-11ce-bfc1-08002be10318}')) { @{ P = $c; N = 'RMHdcpKeyglobZero'; V = 1; K = 'DWord'; D = $null } } }
        'Audio' { foreach ($c in @(Get-NvClassKey '{4d36e96c-e325-11ce-bfc1-08002be10318}')) { foreach ($n in 'ConservationIdleTime', 'PerformanceIdleTime') { @{ P = "$c\PowerSettings"; N = $n; V = [byte[]](0, 0, 0, 0); K = 'Binary'; D = [byte[]](4, 0, 0, 0) } } } }
        'Msi' {
            foreach ($d in @(Get-CimInstance Win32_VideoController -Property PNPDeviceID -ErrorAction SilentlyContinue | Where-Object { "$($_.PNPDeviceID)" -match '^PCI\\VEN_10DE&' })) {
                @{ P = "SYSTEM\CurrentControlSet\Enum\$($d.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"; N = 'MSISupported'; V = 1; K = 'DWord' } }
        }
    }
}
function Read-NvBackup { $h = @{}; try { if ([IO.File]::Exists($Sync.NvBackup)) { foreach ($p in ([IO.File]::ReadAllText($Sync.NvBackup, [Text.Encoding]::UTF8) | ConvertFrom-Json).PSObject.Properties) { $h[$p.Name] = $p.Value } } } catch { Write-TaskLog "Réglages NVIDIA d'avant illisibles : $($_.Exception.Message)" 'WARN' }; $h }
function Set-NvTweakReg([Microsoft.Win32.RegistryKey]$Root, $R, [bool]$On, [hashtable]$Bk) {
    $id = "$($R.P)|$($R.N)"
    if ($On) {
        $k = $Root.CreateSubKey($R.P)
        try {
            # déjà à cette valeur (autre outil, sauvegarde perdue) : pas prise pour la valeur d'avant, sinon décocher ne changeait rien
            if (-not $Bk.ContainsKey($id) -and (@($k.GetValue($R.N, $null)) -join '.') -ne (@($R.V) -join '.')) { $o = $k.GetValue($R.N, $null); $Bk[$id] = @{ Has = $null -ne $o; V = $o; K = $(if ($null -ne $o) { "$($k.GetValueKind($R.N))" } else { '' }) } }
            $k.SetValue($R.N, $R.V, [Microsoft.Win32.RegistryValueKind]$R.K)
        } finally { $k.Close() }
    } elseif ($Bk.ContainsKey($id) -and -not ($R.ContainsKey('D') -and $Bk[$id].Has -and (@($Bk[$id].V) -join '.') -eq (@($R.V) -join '.'))) {
        $o = $Bk[$id]; $k = $Root.OpenSubKey($R.P, $true)
        if ($k) { try { if ($o.Has -and "$($o.K)" -eq 'Binary') { [byte[]]$by = @($o.V); $k.SetValue($R.N, $by, 'Binary') } elseif ($o.Has) { $k.SetValue($R.N, $o.V, [Microsoft.Win32.RegistryValueKind]"$($o.K)") } else { $k.DeleteValue($R.N, $false) } } finally { $k.Close() } }
        [void]$Bk.Remove($id)
    } elseif ($R.ContainsKey('D')) {
        [void]$Bk.Remove($id)
        # posé par un autre outil : pas de valeur d'avant connue, valeur d'origine de NVIDIA ou de Windows
        $k = $Root.OpenSubKey($R.P, $true)
        if ($k) { try { if ((@($k.GetValue($R.N, $null)) -join '.') -eq (@($R.V) -join '.')) { if ($null -eq $R.D) { $k.DeleteValue($R.N, $false) } else { $k.SetValue($R.N, $R.D, [Microsoft.Win32.RegistryValueKind]$R.K) } } } finally { $k.Close() } }
    }
}
# Ansel : outil de NVIDIA livré avec le pilote (NvCameraEnable on / off), signature exigée
function Set-NvAnsel([bool]$Off) {
    $f = @(Get-ChildItem -Path "$env:windir\System32\DriverStore\FileRepository\nv*\NvCamera\NvCameraEnable.exe" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)[0]
    if (-not $f) { throw 'outil NvCameraEnable absent du pilote installé' }
    $s = Get-AuthenticodeSignature -LiteralPath $f.FullName
    if ("$($s.Status)" -ne 'Valid' -or "$($s.SignerCertificate.Subject)" -notmatch 'NVIDIA Corporation|Microsoft Windows Hardware') { throw 'outil NvCameraEnable sans signature valide' }
    [void](Invoke-Native $f.FullName @($(if ($Off) { 'off' } else { 'on' })))
}
function Set-NvContainer([bool]$Off) {
    $sv = Get-Service -Name 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue; if (-not $sv) { return }
    if ($Off) { Stop-Service -InputObject $sv -Force -ErrorAction SilentlyContinue; Set-Service -Name $sv.Name -StartupType Disabled -ErrorAction Stop }
    else { Set-Service -Name $sv.Name -StartupType Automatic -ErrorAction Stop; Start-Service -Name $sv.Name -ErrorAction SilentlyContinue }
}
# redémarrage vraiment nécessaire ? $Before / $After : état de la ligne. Rien de changé : non. Revenue à l'état du dernier
# démarrage : plus rien à attendre
function Add-GpuBoot([string]$Key, [string]$Before, [string]$After) {
    if ($null -eq $Sync.GpuBoot) { $Sync.GpuBoot = [hashtable]::Synchronized(@{}) }; if ($Before -ceq $After) { return }
    if (-not $Sync.GpuBoot.ContainsKey($Key)) { $Sync.GpuBoot[$Key] = $Before } elseif ("$($Sync.GpuBoot[$Key])" -ceq $After) { [void]$Sync.GpuBoot.Remove($Key) }
}
function Get-NvTweakSig([Microsoft.Win32.RegistryKey]$Root, $Regs) {
    @(foreach ($r in @($Regs)) { $k = $Root.OpenSubKey($r.P); $v = $null; if ($k) { try { $v = $k.GetValue($r.N, $null) } finally { $k.Close() } }; "$($r.N)=$(if ($null -ne $v) { @($v) -join '.' })" }) -join ';'
}
# réglages lus au démarrage du pilote ou de Windows. Les autres : pris au lancement du jeu (Ansel, Dlss) ou tout de suite (Container)
$NvBootTweak = @('Mpo', 'Audio', 'Msi', 'Hdcp')
# télémétrie du pilote : module _DisplayDriverRAS.dll (« Display Driver NvTelemetry Plugin »), chargé par le service NVDisplay
# Container. DisableLoad = 1 : non chargé ; interrupteur de NVIDIA, posé par son fichier nv_dispi.inf et gardé d'une version à
# l'autre. Vérifié avec le service du pilote 621.47 : 0 = module chargé, 1 = non chargé. (-enableTelemetry:false ne coupe que
# les envois de l'installateur.) État mesuré : on (module chargé), off (non chargé), none (service absent), vide (illisible)
function Get-NvTelState {
    if (-not (Get-Service -Name 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue)) { return 'none' }
    # liste des modules parfois refusée pendant que le service démarre : 3 essais, puis outil de Windows
    foreach ($i in 1..3) {
        $ko = $false
        foreach ($p in @(Get-Process -Name 'NVDisplay.Container' -ErrorAction SilentlyContinue)) { try { if (@($p.Modules | Where-Object { $_.ModuleName -eq '_DisplayDriverRAS.dll' }).Count) { return 'on' } } catch { $ko = $true; Write-Ignored 'Modules du service NVIDIA' $_ } }
        if (-not $ko) { return 'off' }; Start-Sleep -Milliseconds 700
    }
    $o = @(& "$env:windir\System32\tasklist.exe" /m _DisplayDriverRAS.dll /fo csv /nh 2>$null) -join ' '
    $(if ($o -match 'NVDisplay\.Container') { 'on' } elseif ($LASTEXITCODE -eq 0) { 'off' } else { '' })
}
function Set-NvTel([bool]$Off, [hashtable]$Bk) {
    $sv = Get-Service -Name 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue; if (-not $sv) { if ($Off) { return }; throw 'service NVIDIA absent' }
    $hk = [Microsoft.Win32.Registry]::LocalMachine; $r = @(Get-NvTweakReg 'Tel'); $b = Get-NvTweakSig $hk $r; Set-NvTweakReg $hk $r[0] $Off $Bk
    # relancé seulement si quelque chose change ; son arrêt ne touche pas à l'affichage
    if ((Get-NvTweakSig $hk $r) -ne $b -or ($Off -and (Get-NvTelState) -eq 'on')) { if ("$($sv.Status)" -eq 'Running') { Restart-Service -InputObject $sv -Force -ErrorAction Stop; Start-Sleep -Seconds 8 } }
    if ($Off -and (Get-NvTelState) -eq 'on') { throw 'module toujours chargé par le pilote' }
}
# réglages constatés sur le poste, quel que soit l'outil qui les a posés (Ansel : pas d'état lisible)
function Get-NvReal {
    $hk = [Microsoft.Win32.Registry]::LocalMachine
    foreach ($id in 'Mpo', 'Dlss', 'Hdcp', 'Audio', 'Msi') { $rg = @(Get-NvTweakReg $id); if ($rg.Count -and (Get-NvTweakSig $hk $rg) -eq (@($rg | ForEach-Object { "$($_.N)=$(@($_.V) -join '.')" }) -join ';')) { $id } }
    $sv = Get-Service -Name 'NVDisplay.ContainerLocalSystem' -ErrorAction SilentlyContinue; if ($sv -and "$($sv.StartType)" -eq 'Disabled') { 'Container' }
}
# OverlayTestMode encore lu par cette version de Windows (gestionnaire de fenêtres) ? Sinon, réglage non proposé
function Test-MpoRead { try { [Text.Encoding]::Unicode.GetString([IO.File]::ReadAllBytes("$env:windir\System32\dwmcore.dll")).Contains('OverlayTestMode') -or [Text.Encoding]::Unicode.GetString([IO.File]::ReadAllBytes("$env:windir\System32\dwmcore.dll"), 1, 2 * [int][math]::Floor(((Get-Item -LiteralPath "$env:windir\System32\dwmcore.dll").Length - 1) / 2)).Contains('OverlayTestMode') } catch { $false } }
# $On : réglages voulus ; $Was : appliqués la fois d'avant (remis d'origine s'ils n'y sont plus). Renvoie les échecs
function Set-NvTweak([string[]]$On, [string[]]$Was) {
    $bk = Read-NvBackup; $fail = @()
    foreach ($id in @($On) + @($Was) | Where-Object { $_ } | Select-Object -Unique) {
        $want = $On -contains $id
        try {
            if ($id -eq 'Ansel') { Set-NvAnsel $want } elseif ($id -eq 'Container') { Set-NvContainer $want } elseif ($id -eq 'Tel') { Set-NvTel $want $bk }
            else { $rg = @(Get-NvTweakReg $id); if (-not $rg.Count -and $want) { throw 'carte NVIDIA introuvable' }; $hk = [Microsoft.Win32.Registry]::LocalMachine; $b0 = Get-NvTweakSig $hk $rg; foreach ($r in $rg) { Set-NvTweakReg $hk $r $want $bk }; if ($NvBootTweak -contains $id) { Add-GpuBoot "nvidia:T$id" $b0 (Get-NvTweakSig $hk $rg) } }
            Write-TaskLog ('Réglage NVIDIA « {0} » {1}.' -f $id, $(if ($want) { 'appliqué' } else { 'remis d''origine' }))
        } catch { $fail += $id; Write-TaskLog "Réglage NVIDIA « $id » : $($_.Exception.Message)" 'WARN' }
        # après chaque réglage : application fermée au milieu, valeurs d'avant quand même gardées
        try { [IO.File]::WriteAllText($Sync.NvBackup, (ConvertTo-Json -InputObject $bk -Depth 4), [Text.UTF8Encoding]::new($false)) } catch { Write-TaskLog "Réglages NVIDIA d'avant non enregistrés : $($_.Exception.Message)" 'WARN' }
    }
    $fail
}
# téléchargement avec progression réelle, en flux (fichier de plus de 1 Go)
function Save-GpuFile([string]$Url, [string]$File, [string]$Id) {
    $q = [Net.HttpWebRequest]::Create($Url); $q.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'; $q.Referer = 'https://www.amd.com/'; $q.Timeout = 30000; $q.ReadWriteTimeout = 60000
    if ($Url -notlike 'https://drivers.amd.com/*') { $q.Referer = $null }
    $rs = $q.GetResponse()
    try {
        if ("$($rs.ContentType)" -match 'text/html') { throw 'le site du fabricant a refusé le téléchargement.' }
        $tot = [double]$rs.ContentLength; $n = [double]0; $buf = [byte[]]::new(1MB); $in = $rs.GetResponseStream(); $out = [IO.File]::Create($File)
        try {
            while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $r); $n += $r
                if ($tot -gt 0) { Set-OemItem $Id @{ Pct = [int][math]::Floor(100 * $n / $tot) }; Set-OemPct (0.6 * $n / $tot) }
            }
        } finally { $out.Dispose(); $in.Dispose() }
        if ($tot -gt 0 -and $n -ne $tot) { throw 'téléchargement incomplet, réessayer.' }
    } finally { $rs.Dispose() }
}
# résultat jugé sur la version réellement en place ; NVIDIA : 0 réussi, 1 réussi avec redémarrage ; Windows : 3010 redémarrage
# $Same : réinstallation de la version déjà en place. Code 0 sans changement de version : échec (constaté : paquet abîmé, 0 rendu
# sans rien installer)
function Get-GpuInstallResult([string]$Vendor, [int]$Code, [bool]$Changed, [bool]$Same = $false) {
    if ($Changed) { $rb = $Code -eq 3010 -or ($Vendor -eq 'nvidia' -and $Code -eq 1); return @{ State = 'ok'; Reboot = $rb; Text = $(if ($rb) { 'redémarrage requis' } else { '' }) } }
    if ($Code -eq 0 -and $Same) { return @{ State = 'ok'; Reboot = $false; Text = '' } }
    if ($Code -eq 3010) { return @{ State = 'ok'; Reboot = $true; Text = 'redémarrage requis' } }
    # windows : pilote remis depuis Windows, sans le programme du fabricant (ses codes ne s'appliquent pas)
    if ($Vendor -eq 'windows') { return @{ State = 'fail'; Reboot = $false; Text = $(if ($Code) { 'refusé par Windows (code 0x{0:X8})' -f $Code } else { 'version inchangée' }) } }
    if ($Vendor -eq 'amd') { return @{ State = 'fail'; Reboot = $false; Text = $(if ($Code -eq 173) { 'carte non reconnue par l''installateur d''AMD' } elseif ($Code) { "installation en échec (code $Code)" } else { 'rien n''a été installé (version inchangée)' }) } }
    if ($Code -eq 1) { return @{ State = 'ok'; Reboot = $true; Text = 'redémarrage requis' } }
    if ($Code -eq 0) { return @{ State = 'fail'; Reboot = $false; Text = 'l''installateur de NVIDIA n''a rien installé (version inchangée)' } }
    if ($Code -eq -436207360) { return @{ State = 'fail'; Reboot = $false; Text = 'carte non prise en charge par ce pilote, selon l''installateur de NVIDIA' } }
    @{ State = 'fail'; Reboot = $false; Text = "installation en échec (code $Code)" }
}
# mises à jour Dell : identifiants « dell:n », installées ensemble (dcu-cli ne choisit pas une mise à jour précise)
# codes de « dcu-cli /applyUpdates » : State = ok, skip (plus rien à installer) ou fail
function Get-DcuInstallResult([int]$Code) {
    switch ($Code) {
        0 { return @{ State = 'ok'; Reboot = $false; Text = '' } }
        1 { return @{ State = 'ok'; Reboot = $true; Text = 'redémarrage requis' } }
        500 { return @{ State = 'skip'; Reboot = $false; Text = 'plus proposé' } }
    }
    $t = @{ 2 = 'erreur de l''outil Dell'; 3 = 'ce PC n''est pas un Dell'; 4 = 'droits administrateur manquants'; 5 = 'un redémarrage est en attente : redémarrer le PC, puis réessayer'; 6 = 'l''outil Dell est déjà ouvert : le fermer, puis réessayer'; 7 = 'modèle non pris en charge'; 1001 = 'installation annulée'; 1002 = 'téléchargement en échec : vérifier la connexion Internet'
        3000 = 'service Dell Client Management arrêté : redémarrer le PC, puis réessayer'; 3001 = 'service Dell Client Management absent : réinstaller Dell Command | Update'; 3002 = 'service Dell Client Management désactivé : le réactiver dans Services et tâches'; 3003 = 'service Dell Client Management occupé : réessayer dans quelques minutes' }[$Code]
    @{ State = 'fail'; Reboot = $false; Text = '{0} (code {1})' -f $(if ($t) { $t } else { 'installation en échec' }), $Code }
}
# codes de HP Image Assistant après /Action:Install (guide HP, tableau 7-1)
function Get-HpiaInstallResult([int]$Code) {
    switch ($Code) {
        0 { return @{ State = 'ok'; Reboot = $false; Text = '' } }
        3010 { return @{ State = 'ok'; Reboot = $true; Text = 'redémarrage requis' } }
        { $_ -in 256, 257 } { return @{ State = 'skip'; Reboot = $false; Text = 'plus proposé' } }
    }
    $t = @{ 3011 = 'installation manuelle nécessaire, sur le site de HP'; 3020 = 'installation en échec'; 4098 = 'pas de connexion Internet'; 8199 = 'téléchargement en échec'; 8200 = 'extraction en échec' }[$Code]
    @{ State = 'fail'; Reboot = $false; Text = '{0} (code {1})' -f $(if ($t) { $t } else { 'installation en échec' }), $Code }
}
# numéro de paquet HP (« sp12345 ») d'une recommandation : lu dans ses champs d'identifiant ou d'adresse, en fin de valeur
# (les adresses contiennent aussi un dossier « sp140501-141000 ») ; '' si absent
function Get-HpSoftPaq($Rec) {
    foreach ($q in @($Rec.PSObject.Properties | Where-Object { $_.Name -match '(?i)softpaq|url|^id$' })) { if ("$($q.Value)" -match '(?i)(?:^|/|\\)sp(\d{4,7})(?:\.\w+)?$') { return $Matches[1] } }
    ''
}
# BIOS / UEFI / firmware : BitLocker suspendu jusqu'au prochain redémarrage (reprise automatique ensuite), sinon la mise à jour
# du micrologiciel change les mesures du TPM et le poste demande la clé de récupération au démarrage. Faux : suspension
# impossible, mise à jour à ne pas lancer
function Suspend-FirmwareGuard([string]$Title, [string]$Category) {
    if (-not (Test-OemFirmware @{ Title = $Title; Category = $Category }) -or -not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) { return $true }
    try {
        $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        if ("$($bl.ProtectionStatus)" -eq 'On') { Suspend-BitLocker -MountPoint $env:SystemDrive -RebootCount 1 -ErrorAction Stop | Out-Null; Write-TaskLog ('BitLocker suspendu jusqu''au prochain redémarrage ({0}) : mise à jour du micrologiciel.' -f $env:SystemDrive) 'WARN' }
        $true
    } catch { Write-TaskLog ('BitLocker : suspension impossible avant {0} ({1}) - mise à jour non lancée, la clé de récupération serait demandée au démarrage.' -f $Title, $_.Exception.Message) 'ERROR'; $false }
}
'@
function Start-OemJob([string]$Key, [string]$Script) { Start-BgJob $Key ($OemLogLib + "`n" + $Script) }

# Recherche des mises à jour constructeur : runspace d'arrière-plan indépendant des autres tâches (journal Systeme dédié)
$OemScript = @'
# progression publiée par les commandes (Install-Module, modules constructeur) conservée dans le flux Progress, lu par l'interface
$ProgressPreference = 'Continue'
# Assistant du constructeur des modèles grand public, que les outils professionnels (HP Image Assistant, Dell Command |
# Update, Lenovo.Client.Update) ne suivent pas ou mal : HP Support Assistant (winget HP.SupportAssistant), Dell SupportAssist
# (Microsoft Store XPDCCXDN26VNBT, programme Dell), Lenovo Vantage (Microsoft Store 9WZDNCRFJ4MV) ; paquets vérifiés le
# 16/12/2026. Gamme grand public reconnue au nom du modèle, ou par HP Image Assistant (code 4096 : modèle non pris en
# charge). $null : modèle professionnel ou autre constructeur. Test : assistant déjà installé (tous les utilisateurs)
function Get-OemAssistant([string]$Vendor, [string]$Model, [bool]$HpConsumer) {
    $hasAppx = { param($n) [bool]@(Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue).Count }
    switch -Regex ($Vendor) {
        '^(HP|Hewlett)' {
            if ($HpConsumer -or $Model -match '(?i)\b(Pavilion|Envy|OMEN|Victus|Spectre|Stream|Chromebook)\b|\bHP (Laptop|Desktop|All-in-One)\b|^HP \d{2}[a-z]?\b') {
                return @{ Id = 'HP.SupportAssistant'; Name = 'HP Support Assistant'; Pfn = 'AD2F1837.HPSupportAssistant_v10z8vjag6ke6'; Test = { (& $hasAppx 'AD2F1837.HPSupportAssistant') -or (Test-Path -LiteralPath "${env:ProgramFiles(x86)}\HP\HP Support Framework\HPSF.exe") }.GetNewClosure() }
            }
        }
        '^Dell' {
            if ($Model -match '(?i)\b(Inspiron|Alienware|XPS)\b|(^|· )(Dell )?G\d{1,2}\b|(^|· )Dell 1[3-8]( Plus| 2-in-1)?\b') {
                return @{ Id = 'XPDCCXDN26VNBT'; Name = 'Dell SupportAssist'; Test = { (Test-Path -LiteralPath "$env:ProgramFiles\Dell\SupportAssistAgent\bin\SupportAssistAgent.exe") -or [bool](Get-Service -Name SupportAssistAgent -ErrorAction SilentlyContinue) } }
            }
        }
        'Lenovo' {
            # gammes Think (ThinkPad, ThinkCentre, ThinkStation, ThinkBook...) : Lenovo.Client.Update ; IdeaPad, Yoga, Legion,
            # LOQ... : Lenovo Vantage
            if ($Model -and $Model -notmatch '(?i)\bThink[A-Za-z]+\b') {
                return @{ Id = '9WZDNCRFJ4MV'; Name = 'Lenovo Vantage'; Pfn = 'E046963F.LenovoCompanion_k1h2ywk1493x8'; Test = { (& $hasAppx 'E046963F.LenovoCompanion') -or (& $hasAppx 'E046963F.LenovoSettingsforEnterprise') }.GetNewClosure() }
            }
        }
    }
    $null
}
# Application MSIX de l'assistant (HP Support Assistant, Lenovo Vantage) installée en administrateur : enregistrée seulement
# pour le compte administrateur. Utilisateur de la session différent (élévation avec un autre compte) : paquet enregistré
# pour lui par une tâche planifiée à usage unique sous son compte, sans élévation (Add-AppxPackage -RegisterByFamilyName,
# paquet déjà présent sur le poste). Vrai si l'application est disponible pour l'utilisateur de la session
function Register-OemAppForUser([string]$Pfn) {
    $sid = "$($Sync.OemUserSid)"; $nm = ($Pfn -split '_')[0]
    $has = { [bool]@(Get-AppxPackage -User $sid -Name $nm -ErrorAction SilentlyContinue).Count }
    if (-not $sid -or (& $has)) { return $true }
    if ($sid -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) { return $false }
    Write-TaskLog "Enregistrement de $nm pour $($Sync.OemUserName) (compte de la session)."
    $tn = 'Oliv_Maintenance-appx-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    try {
        $act = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument ('--headless "{0}\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "Add-AppxPackage -RegisterByFamilyName -MainPackage {1}"' -f $env:SystemRoot, $Pfn)
        $pr = New-ScheduledTaskPrincipal -UserId $Sync.OemUserName -LogonType Interactive -RunLevel Limited
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -Hidden
        [void](Register-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -Action $act -Principal $pr -Settings $set -Force -ErrorAction Stop)
        Start-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -ErrorAction Stop
        $t0 = [DateTime]::Now
        while (-not (& $has) -and ([DateTime]::Now - $t0).TotalSeconds -lt 180 -and -not $Sync.OemCancelled) { Start-Sleep -Seconds 2 }
    } catch { Write-TaskLog "Enregistrement de $nm pour $($Sync.OemUserName) impossible : $($_.Exception.Message)" 'WARN' }
    finally { try { Unregister-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -Confirm:$false -ErrorAction Stop } catch { $null = $_ } }
    & $has
}
& {
    $bios = Get-ItemProperty  'HKLM:\HARDWARE\DESCRIPTION\System\BIOS' -ErrorAction SilentlyContinue
    $man = "$($bios.SystemManufacturer)".Trim()
    $junk = '^(?i)(to be filled.*|default string|system (product name|version|family|manufacturer|serial number)|not (specified|applicable|available)|none|n/?a|oem|o\.e\.m\.?|unknown|invalid|empty|x+|0+|[\s.\-_0]*)$'
    $res = @{ Time = [DateTime]::Now.ToString('o'); Vendor = $man; Model = (@("$($bios.SystemFamily)".Trim(), "$($bios.SystemProductName)".Trim()) | Where-Object { $_ -and $_ -notmatch $junk } | Select-Object -Unique) -join ' · '; Tool = ''; Items = @(); Error = $null }
    # PC assemblé (champs système par défaut) : modèle de la carte mère (avant : « modèle : » vide sur une carte ASUS) ;
    # valeur par défaut de la carte elle-même (« Default string ») écartée comme dans l'onglet Informations (revue 1.20.16)
    $bbMod = "$($bios.BaseBoardProduct)".Trim()
    if (-not $res.Model -and $bbMod -and $bbMod -notmatch $junk) { $res.Model = $bbMod }
    # pilotes proposés par Windows Update (« Mises à jour facultatives > Mises à jour de pilotes » dans Paramètres) :
    # recherche en ligne sur les serveurs Microsoft (hors WSUS), identifiants « wu:<UpdateID> » installables à l'unité
    # outil du constructeur absent (Dell Command | Update, HP Image Assistant) : installé automatiquement par winget avant
    # l'analyse (paquets winget-pkgs Dell.CommandUpdate.Universal et HP.ImageAssistant, vérifiés le 24/11/2026)
    function Install-OemTool([string]$Id, [string]$Name, [int]$Step = 1, [int]$Steps = 4) {
        try {
            Set-JobStep 'Oem' $Step $Steps "installation de $Name (winget)"
            $wg = Find-Winget; if (-not $wg) { throw 'winget introuvable.' }
            Write-TaskLog "$Name absent : installation automatique par winget ($Id)."
            # par Invoke-Native : PID publié ($Sync.OemChildPid), Annuler arrête winget (avant : Start-Process -Wait, annulation
            # sans effet jusqu'à la fin de l'installation, plusieurs minutes)
            $a = @(Get-OemToolArg $Id)
            $rc = Invoke-Native $wg $a
            if ($Sync.OemCancelled) { throw 'installation interrompue (recherche annulée).' }
            # 0x8A15002B : winget croit l'outil installé (inscrit dans Programmes et fonctionnalités) alors qu'il est
            # introuvable (fichiers supprimés, installation abîmée) : réinstallé par-dessus (--force). Avant : échec à chaque
            # recherche et bouton « Installer » sans effet (rapport 2.0.0, Dell Command | Update)
            if ($rc -eq -1978335189 -and $a -notcontains '--force') {
                Write-TaskLog "$Name inscrit comme installé mais introuvable sur le poste : réinstallation forcée (--force)." 'WARN'
                $rc = Invoke-Native $wg ($a + '--force')
                if ($Sync.OemCancelled) { throw 'installation interrompue (recherche annulée).' }
            }
            if ($rc -eq -1978335217 -and (Repair-WingetSource $wg)) {
                Write-TaskLog 'Catalogue de winget remis en place : nouvel essai.'
                $rc = Invoke-Native $wg $a
            }
            if ($Sync.OemCancelled) { throw 'installation interrompue (recherche annulée).' }
            $hp = $Id -eq 'HP.ImageAssistant'
            Write-TaskLog ('{0} : code retour winget {1}' -f $Name, $rc) $(if ($rc -eq 0) { 'OK' } elseif ($hp) { 'WARN' } else { 'ERROR' })
            if ($rc -ne 0 -and $hp) { return (Install-HpiaDirect) }
            $rc -eq 0
        } catch {
            if ($Id -eq 'HP.ImageAssistant' -and -not $Sync.OemCancelled) { Write-TaskLog "Installation de $Name : $($_.Exception.Message)" 'WARN'; return (Install-HpiaDirect) }
            Write-TaskLog "Installation de $Name : $($_.Exception.Message)" 'ERROR'; $false
        }
    }
    # empreinte d'un paquet téléchargé comparée à celle publiée par la galerie (Base64, SHA512 par défaut) ; absente ou
    # algorithme inconnu = refus
    function Test-PackageHash([string]$Path, [string]$Hash, [string]$Algorithm) {
        if (-not $Hash -or $Algorithm -notin 'SHA512', 'SHA384', 'SHA256') { return $false }
        $h = [Security.Cryptography.HashAlgorithm]::Create($Algorithm.ToUpperInvariant())
        $fs = [IO.File]::OpenRead($Path)
        try { [Convert]::ToBase64String($h.ComputeHash($fs)) -ceq $Hash.Trim() } finally { $fs.Dispose(); $h.Dispose() }
    }
    # Lenovo.Client.Update sans PowerShellGet : dernière version lue dans le flux OData de PowerShell Gallery (mêmes contrôles
    # de provenance : propriétaire lenovocdrt, sinon auteur Lenovo), paquet .nupkg (archive zip) téléchargé dans le dossier
    # protégé de l'application (refus s'il ne l'est pas), empreinte comparée à celle de la galerie, extrait, copié dans un
    # dossier voisin puis renommé d'un coup en Program Files\WindowsPowerShell\Modules\Lenovo.Client.Update\<version> :
    # jamais de module à moitié copié (échec, annulation), dossiers temporaires supprimés dans tous les cas
    function Install-LenovoModuleDirect {
        if (-not $Sync.AppDirSafe) { throw "dossier de l'application ($env:ProgramData\Oliv_Maintenance) non sécurisé : installation directe du module Lenovo refusée." }
        $feed = "https://www.powershellgallery.com/api/v2/FindPackagesById()?id='Lenovo.Client.Update'&`$filter=IsLatestVersion"
        $x = [xml](Invoke-WebRequest -Uri $feed -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop).Content
        $e = @($x.feed.entry)[0]; if (-not $e) { throw 'module Lenovo.Client.Update introuvable sur PowerShell Gallery.' }
        $pr = $e.properties; $ver = "$($pr.Version)"
        $own = "$($pr.Owners)"; $aut = "$($e.author.name) $($pr.Authors)"
        if ($ver -notmatch '^\d+(\.\d+){1,3}$') { throw "version illisible dans le flux de la galerie ($ver)." }
        if (($own -and $own -notmatch '(?i)\blenovocdrt\b') -or (-not $own -and $aut -notmatch '(?i)\bLenovo\b')) { throw "module Lenovo.Client.Update de la galerie publié par un autre compte ($own $aut) : installation refusée." }
        $ph = $pr.PackageHash; if ($ph -is [Xml.XmlElement]) { $ph = $ph.InnerText }
        $pa = $pr.PackageHashAlgorithm; if ($pa -is [Xml.XmlElement]) { $pa = $pa.InnerText }; if (-not "$pa") { $pa = 'SHA512' }
        $tmpd = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\Lenovo'
        $base = Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules\Lenovo.Client.Update'
        $dst = Join-Path $base $ver; $tmp = Join-Path $base "$ver.tmp"
        try {
            if (Test-Path -LiteralPath $tmpd) { [_OlivM.SafeFs]::RemoveTree($tmpd) }
            [void][IO.Directory]::CreateDirectory($tmpd)
            $pkg = Join-Path $tmpd 'module.zip'
            Invoke-WebRequest -Uri "https://www.powershellgallery.com/api/v2/package/Lenovo.Client.Update/$ver" -OutFile $pkg -UseBasicParsing -TimeoutSec 180 -ErrorAction Stop
            if (-not (Test-PackageHash $pkg "$ph" "$pa")) { throw "empreinte du paquet Lenovo.Client.Update $ver absente ou différente de celle publiée par PowerShell Gallery : installation refusée." }
            $ex = Join-Path $tmpd 'x'; Expand-Archive -LiteralPath $pkg -DestinationPath $ex -Force -ErrorAction Stop
            foreach ($n in '_rels', 'package', '[Content_Types].xml') { $q = Join-Path $ex $n; if (Test-Path -LiteralPath $q) { [_OlivM.SafeFs]::RemoveTree($q) } }
            Get-ChildItem -LiteralPath $ex -Filter '*.nuspec' -File | Remove-Item -Force
            if (-not (Test-Path -LiteralPath (Join-Path $ex 'Lenovo.Client.Update.psd1'))) { throw 'paquet Lenovo.Client.Update incomplet (manifeste absent).' }
            if (Test-Path -LiteralPath $tmp) { [_OlivM.SafeFs]::RemoveTree($tmp) }
            [void][IO.Directory]::CreateDirectory($tmp)
            Copy-Item -Path (Join-Path $ex '*') -Destination $tmp -Recurse -Force -ErrorAction Stop
            # version déjà présente mais inutilisable (copie interrompue d'une version précédente de l'outil) : remplacée
            if (Test-Path -LiteralPath $dst) { [_OlivM.SafeFs]::RemoveTree($dst) }
            [IO.Directory]::Move($tmp, $dst)
        } finally {
            if (Test-Path -LiteralPath $tmp) { try { [_OlivM.SafeFs]::RemoveTree($tmp) } catch { $null = $_ } }
            try { [_OlivM.SafeFs]::RemoveTree($tmpd) } catch { $null = $_ }
        }
        Write-TaskLog "Lenovo.Client.Update $ver installé dans $dst (installation directe)." 'OK'
    }
    function Get-WuDriverItem([int]$Step, [int]$Steps) {
        Write-TaskLog 'Pilotes proposés par Windows Update (mises à jour facultatives, serveurs Microsoft)...'
        Set-JobStep 'Oem' $Step $Steps 'recherche des pilotes Windows Update'
        $sess = New-Object -ComObject Microsoft.Update.Session; $sess.ClientApplicationID = 'Oliv_Maintenance'
        $srch = $sess.CreateUpdateSearcher(); $srch.ServerSelection = 2; $srch.Online = $true
        # recherche interruptible (Annuler de la carte : $Sync.OemCancelled). Avant : Search synchrone, l'annulation restait sans
        # effet jusqu'à la fin de la recherche, souvent plusieurs minutes
        $r = Invoke-WuSearch $srch "IsInstalled=0 and IsHidden=0 and Type='Driver'" 'OemCancelled'
        $n = [math]::Max(1, $r.Updates.Count); $i = 0; $done = @(Get-WuDriverDone)
        @(foreach ($u in $r.Updates) {
            if ($done -contains "wu:$($u.Identity.UpdateID)") { $i++; Write-TaskLog "$($u.Title) : déjà installé par l'application, Windows garde un autre pilote pour cet appareil. Non reproposé."; continue }
            $i++; Set-JobStep 'Oem' ($Step + 1) $Steps "analyse de $($r.Updates.Count) $(Get-Plural $r.Updates.Count 'pilote' 'pilotes') Windows Update" (100 * $i / $n)
            $dv = ''; try { $dv = '{0:dd/MM/yyyy}' -f $u.DriverVerDate } catch {}
            @{ Id = "wu:$($u.Identity.UpdateID)"; Source = 'WU'; Unattended = $true; Title = "$($u.Title)"; Version = ''; Category = ("$($u.DriverClass)  ·  $($u.DriverProvider)").Trim(' ', [char]0xB7); Severity = ''; Size = "$([long]$u.MaxDownloadSize)"; Date = $dv }
        })
    }
    $dir = Join-Path $Sync.LogRoot '_etat\constructeur'
    try {
        if (Test-Path -LiteralPath $dir) { try { [_OlivM.SafeFs]::RemoveTree($dir) } catch { $null = $_ } }
        [void](New-Item -ItemType Directory -Path $dir -Force)
    } catch { Write-Ignored 'Préparation du dossier constructeur' $_ }
    Write-TaskLog "Constructeur : $man - modèle : $($res.Model)"
    try {
        switch -Regex ($man) {
            'Lenovo' {
                $res.Tool = 'Lenovo.Client.Update (Get-LnvUpdate)'
                # étapes : module, catalogue Lenovo, pilotes Windows Update, analyse des pilotes
                Set-JobStep 'Oem' 1 4 'module Lenovo.Client.Update'
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                # module présent mais inutilisable (copie interrompue : manifeste invalide, fichiers manquants) : ses dossiers sous
                # Program Files supprimés puis réinstallation (avant : échec de chaque recherche jusqu'à suppression manuelle)
                $lnvOk = $false
                if (Get-Module -ListAvailable -Name Lenovo.Client.Update) {
                    try { Import-Module Lenovo.Client.Update -ErrorAction Stop; $lnvOk = $true }
                    catch {
                        Write-TaskLog "Module Lenovo.Client.Update présent mais inutilisable ($($_.Exception.Message)) : réinstallation." 'WARN'
                        $lr = (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules\Lenovo.Client.Update') + '\'
                        foreach ($m in @(Get-Module -ListAvailable -Name Lenovo.Client.Update)) { if ("$($m.ModuleBase)".StartsWith($lr, [StringComparison]::OrdinalIgnoreCase)) { [_OlivM.SafeFs]::RemoveTree($m.ModuleBase) } }
                    }
                }
                if (-not $lnvOk) {
                    Write-TaskLog 'Module Lenovo.Client.Update absent : installation depuis PowerShell Gallery (AllUsers).'
                    # PowerShellGet en priorité ; en échec (versions de PowerShellGet et PackageManagement incompatibles sur le poste :
                    # « paramètre Provider introuvable »...), installation directe depuis le flux de PowerShell Gallery
                    try {
                        if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge [version]'2.8.5.201' })) {
                            [void](Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers -ErrorAction Stop)
                            # chargé dans la session : sinon PowerShellGet 1.0 ne le voit pas et demande une confirmation impossible ici
                            try { [void](Import-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ErrorAction Stop) } catch { Write-TaskLog "Chargement du fournisseur NuGet : $($_.Exception.Message)" 'WARN' }
                        }
                        # module sans signature Authenticode vérifiable : version de la galerie contrôlée avant l'installation
                        # (propriétaire du paquet sur PowerShell Gallery : compte lenovocdrt de Lenovo ; à défaut de cette
                        # information, auteur Lenovo), puis installée exactement (chargée ensuite depuis Program Files seulement)
                        $fm = Find-Module -Name Lenovo.Client.Update -Repository PSGallery -ErrorAction Stop
                        $own = "$($fm.AdditionalMetadata.owners)"
                        if (($own -and $own -notmatch '(?i)\blenovocdrt\b') -or (-not $own -and "$($fm.Author)" -notmatch '(?i)\bLenovo\b')) { throw "OWNER:module Lenovo.Client.Update de la galerie publié par un autre compte ($own $($fm.Author)) : installation refusée." }
                        Install-Module -Name Lenovo.Client.Update -RequiredVersion $fm.Version -Repository PSGallery -Scope AllUsers -Force -ErrorAction Stop
                    } catch {
                        if ("$($_.Exception.Message)" -like 'OWNER:*') { throw $_.Exception.Message.Substring(6) }
                        Write-TaskLog "PowerShellGet inutilisable sur ce poste ($($_.Exception.Message)) : installation directe depuis PowerShell Gallery." 'WARN'
                        Install-LenovoModuleDirect
                    }
                }
                Import-Module Lenovo.Client.Update -ErrorAction Stop
                Write-TaskLog ('Lenovo.Client.Update {0} : recherche des pilotes, BIOS et firmware applicables (plusieurs minutes possibles)...' -f (Get-Module Lenovo.Client.Update).Version)
                Set-JobStep 'Oem' 2 4 'catalogue Lenovo (pilotes, BIOS, firmware)'
                $pk = @(Get-LnvUpdate -ScratchDirectory $dir -ErrorAction Stop)
                $Sync.OemPkgs = $pk
                $res.Items = @($pk | ForEach-Object {
                    @{ Id = "$($_.PackageID)"; Unattended = [bool]$_.Installer.Unattended; Title = "$($_.Title)"; Version = "$($_.Version)"; Category = "$($_.Category)"; Severity = "$($_.Severity)"; Size = "$($_.FileSize)"; Date = "$($_.ReleaseDate)" } })
            }
            '^Dell' {
                Set-JobStep 'Oem' 1 4 'outil Dell Command | Update'
                $dcu = & $findDcu
                # outil absent : installé tout seul (winget), puis recherche poursuivie
                if (-not $dcu -and (Install-OemTool 'Dell.CommandUpdate.Universal' 'Dell Command | Update')) { $dcu = & $findDcu }
                if (-not $dcu) {
                    $res.ToolMissing = 'Dell.CommandUpdate.Universal'
                    $res.ToolName = 'Dell Command | Update'
                    throw 'Dell Command | Update absent (dcu-cli.exe introuvable).'
                }
                $res.Tool = 'Dell Command | Update (dcu-cli /scan)'
                Set-JobStep 'Oem' 2 4 'analyse Dell Command | Update'
                $rc = Invoke-Native $dcu @('/scan', "-report=$dir\DCUApplicableUpdates.xml")
                if ($rc -eq 500) { Write-TaskLog 'Dell Command | Update : aucune mise à jour applicable.' 'OK' }
                # codes de Dell Command | Update : 1 et 5 = redémarrage en attente (avant : erreur brute sans conseil)
                elseif ($rc -in 1, 5) { throw "Dell Command | Update : redémarrage en attente (code $rc), redémarrer le PC puis relancer la recherche." }
                elseif ($rc -ne 0) { throw ('dcu-cli /scan : {0} (code {1})' -f $(switch ($rc) { 2 { 'erreur fatale' } 3 { 'erreur' } 4 { 'système non pris en charge' } 501 { 'échec de l''analyse' } 502 { 'analyse annulée' } 503 { 'échec du téléchargement' } default { 'échec' } }), $rc) }
                else {
                    $xf = Get-ChildItem -LiteralPath $dir -Filter '*.xml' -File -Recurse -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($xf) {
                        # chargé par XmlDocument (encodage lu dans l'en-tête XML ; Get-Content lisait un UTF-8 sans BOM en ANSI)
                        $xd = [xml]::new(); $xd.Load($xf.FullName)
                        $nd = 0
                        $res.Items = @($xd.SelectNodes('//update') | ForEach-Object {
                            $nd++; @{ Id = "dell:$nd"; Unattended = $true; Title = "$($_.name)"; Version = "$($_.version)"; Category = "$($_.category) $($_.type)".Trim(); Severity = "$($_.urgency)"; Size = "$($_.bytes)"; Date = "$($_.date)" } })
                    }
                }
            }
            '^(HP|Hewlett)' {
                # modèle grand public reconnu à son nom (Pavilion, HP Laptop 14s...) : HP Image Assistant ne le suit pas (code
                # 4096 ou 16386), ni installé ni lancé ; pilotes Windows Update ici, mises à jour HP par HP Support Assistant
                # (avant : HP Image Assistant installé pour rien, puis « code retour 16386 » affiché en erreur)
                if (Get-OemAssistant $man $res.Model $false) {
                    Write-TaskLog 'Modèle HP grand public : pas de HP Image Assistant (gammes professionnelles seulement), pilotes Windows Update ici, mises à jour HP par HP Support Assistant.'
                    $res.HpConsumer = $true; $res.Tool = 'Windows Update (pilotes)'
                    $res.Note = 'modèle HP grand public : pilotes Windows Update ici, mises à jour HP (BIOS, pilotes) par HP Support Assistant'
                    $res.NoteTip = 'HP Image Assistant ne prend en charge que les gammes professionnelles HP. Pour ce modèle, HP publie ses mises à jour par HP Support Assistant, installé automatiquement s''il manque.'
                    break
                }
                Set-JobStep 'Oem' 1 4 'outil HP Image Assistant'
                $hpia = & $findHp
                # absent, ou seulement hors de Program Files (C:\SWSetup des anciennes installations winget, C:\HPIA...) :
                # installé dans Program Files\HP\HPIA (Get-OemToolArg), copie hors de Program Files gardée en dernier recours
                $pfHp = $false
                if ($hpia) { foreach ($pr in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($pr -and "$hpia".StartsWith($pr.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { $pfHp = $true } } }
                if ($hpia -and -not $pfHp) { Write-TaskLog "HP Image Assistant trouvé hors de Program Files ($hpia) : installation dans Program Files." }
                if (-not $pfHp -and (Install-OemTool 'HP.ImageAssistant' 'HP Image Assistant')) { $hpia = & $findHp }
                if (-not $hpia) {
                    $res.ToolMissing = 'HP.ImageAssistant'
                    $res.ToolName = 'HP Image Assistant'
                    throw 'HP Image Assistant absent (HPImageAssistant.exe introuvable).'
                }
                # copie hors de Program Files refusée : installation par winget proposée (bouton), dans Program Files
                try { $hpia = Get-SafeHpia $hpia } catch { $res.ToolMissing = 'HP.ImageAssistant'; $res.ToolName = 'HP Image Assistant'; throw }
                $res.Tool = 'HP Image Assistant (/Operation:Analyze /Action:List)'
                Set-JobStep 'Oem' 2 4 'analyse HP Image Assistant'
                $rc = Invoke-Native $hpia @('/Operation:Analyze', '/Action:List', '/Category:All', '/Selection:All', '/Silent', "/ReportFolder:$dir")
                # codes de retour : guide utilisateur HP Image Assistant, tableau 7-1
                $hpErr = @{ 4096 = 'modèle non pris en charge par HP Image Assistant'; 4097 = 'paramètres invalides'; 4098 = 'pas de connexion Internet'
                            4102 = 'TLS 1.2 ou supérieur requis'; 4103 = 'requête incomplète vers le serveur HP'; 8192 = 'échec de l''opération'
                            8196 = 'échec du téléchargement de la liste des modèles pris en charge'; 8197 = 'échec du téléchargement de la base HP'; 16386 = 'modèle non pris en charge par HP Image Assistant'
                            16384 = 'fichier de référence illisible'; 16385 = 'fichier de référence invalide' }
                if ($rc -eq 256) { Write-TaskLog 'HP Image Assistant : aucune recommandation.' 'OK' }
                elseif ($rc -in 4096, 16386) {
                    # modèle grand public (Pavilion, Victus, OMEN, Envy...) : HP Image Assistant ne suit que les gammes
                    # professionnelles ; pilotes Windows Update seuls (ajoutés ensuite), pas une erreur
                    Write-TaskLog 'HP Image Assistant : modèle non pris en charge (gamme grand public) : pilotes Windows Update ici, mises à jour HP par HP Support Assistant.' 'WARN'
                    $res.HpConsumer = $true
                    $res.Note = 'modèle HP grand public, non suivi par HP Image Assistant : pilotes Windows Update ici, mises à jour HP par HP Support Assistant'
                    $res.NoteTip = 'HP Image Assistant ne prend en charge que les gammes professionnelles HP. Pour ce modèle, HP publie ses mises à jour (BIOS, pilotes) par HP Support Assistant, installé automatiquement s''il manque ; les pilotes proposés par Windows Update sont listés ici.'
                }
                elseif ($rc -ne 0 -and $rc -ne 4104) { throw ('HP Image Assistant : code retour {0}{1}' -f $rc, $(if ($hpErr.ContainsKey([int]$rc)) { ' (' + $hpErr[[int]$rc] + ')' } else { '' })) }
                else {
                    # 4104 : HP ne publie pas de référence pour cette version de Windows sur ce modèle, analyse faite avec la
                    # référence générique du modèle (rapport produit quand même, recommandations possiblement incomplètes)
                    if ($rc -eq 4104) { Write-TaskLog 'HP Image Assistant : pas de référence HP pour cette version de Windows sur ce modèle (code 4104), analyse faite avec la référence générique du modèle : liste possiblement incomplète.' 'WARN'; $res.Note = 'référence HP générique : version de Windows non suivie par HP pour ce modèle' }
                    $jf = Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -Recurse -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($jf) {
                        $j = [IO.File]::ReadAllText($jf.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json
                        $seenSp = @{}
                        $res.Items = @(@($j.HPIA.Recommendations) | Where-Object { $_ } | ForEach-Object {
                            # même paquet recommandé pour plusieurs composants : une seule ligne ; sans numéro : ligne d'information
                            $sp = Get-HpSoftPaq $_; if ($sp) { if ($seenSp[$sp]) { return }; $seenSp[$sp] = 1 }
                            @{ Id = $(if ($sp) { "hp:$sp" } else { '' }); Unattended = $true; Title = "$($_.Name)"; Version = "$($_.ReferenceVersion)"; Category = "$($_.Category)"; Severity = "$($_.RecommendationValue)"; Size = ''; Date = '' } })
                    } else { Write-TaskLog "Rapport HP Image Assistant : $dir" 'WARN' }
                }
            }
            default {
                # ASUS, MSI, Gigabyte et autres : pas d'outil constructeur en ligne de commande, pilotes publiés sur Windows Update
                $res.Tool = 'Windows Update (pilotes)'
                $res.Items = @(Get-WuDriverItem 1 2)
                $res.WuDone = $true
            }
        }
        # Lenovo, Dell, HP : pilotes Windows Update ajoutés aux paquets de l'outil constructeur ; un échec ici ne retire pas ces derniers
        if (-not $res.WuDone -and -not $Sync.OemCancelled) {
            foreach ($x in @($res.Items)) { if (-not $x.Source) { $x.Source = 'OEM' } }
            try { $res.Items = @($res.Items) + @(Get-WuDriverItem 3 4); $res.Tool += ' + Windows Update (pilotes)' }
            catch { $res.WuError = $_.Exception.Message; Write-TaskLog "Pilotes Windows Update : $($res.WuError)" 'WARN' }
        }
        Write-TaskLog ('{0} {1}.' -f @($res.Items).Count, (Get-Plural (@($res.Items).Count) 'mise à jour constructeur disponible' 'mises à jour constructeur disponibles')) $(if (@($res.Items).Count) { 'WARN' } else { 'OK' })
        foreach ($x in $res.Items) { Write-TaskLog ('  {0} {1} [{2}] {3}' -f $x.Title, $x.Version, $x.Category, $x.Severity) }
    } catch {
        # poste hors ligne (serveur injoignable, nom introuvable, délai dépassé) : avertissement, pas un bandeau d'erreur
        $res.Error = $_.Exception.Message; Write-TaskLog "Mises à jour constructeur : $($res.Error)" $(if ($res.Error -match '8024402C|80072EE7|80072EFD|80072EE2|redémarrage en attente') { 'WARN' } else { 'ERROR' })
        # outil du constructeur en échec : pilotes Windows Update proposés quand même (avant : liste vide, seule l'erreur affichée)
        if (-not $res.WuDone -and -not $Sync.OemCancelled) {
            try { $res.Items = @(Get-WuDriverItem 3 4); $res.Tool = 'Windows Update (pilotes)'; $res.WuDone = $true }
            catch { $res.WuError = $_.Exception.Message; Write-TaskLog "Pilotes Windows Update : $($res.WuError)" 'WARN' }
        }
    }
    # pilote d'affichage proposé par Windows Update pour une carte suivie sur le site de son fabricant (52b) : plus ancien, retiré
    $gv = @($Sync.GpuResult.Cards | Where-Object { $_ -and $_.State -in 'ok', 'new' } | ForEach-Object { "$($_.Vendor)" })
    if ($gv.Count) { $res.Items = @($res.Items | Where-Object { $_ -and -not ($_.Source -eq 'WU' -and (($gv -contains 'nvidia' -and $_.Title -match '(?i)^NVIDIA.*display') -or ($gv -contains 'amd' -and $_.Title -match '(?i)^(AMD|Advanced Micro Devices).*display'))) }) }
    if ($Sync.OemCancelled) { return }
    # modèle grand public : assistant du constructeur (BIOS, pilotes et firmware de ces gammes, que les outils en ligne de
    # commande ne suivent pas) installé s'il manque, après la recherche, que l'outil du constructeur ait réussi ou non
    $as = Get-OemAssistant $man $res.Model ([bool]$res.HpConsumer)
    if ($as) {
        $res.Assistant = @{ Name = $as.Name; State = 'present' }
        if (& $as.Test) { Write-TaskLog "$($as.Name) déjà installé (modèle grand public : mises à jour du constructeur par cet assistant)." 'OK' }
        elseif ((Install-OemTool $as.Id $as.Name 5 5) -and -not $Sync.OemCancelled) {
            # code 0 de winget sans programme réellement présent (installeur HP qui rend la main avant la fin...) : échec
            if (& $as.Test) { $res.Assistant.State = 'installed'; Write-TaskLog "$($as.Name) installé : mises à jour du constructeur (BIOS, pilotes) de ce modèle grand public." 'OK' }
            else { $res.Assistant.State = 'failed'; $res.Assistant.Msg = 'winget a terminé sans erreur, mais l''application est introuvable'; Write-TaskLog "$($as.Name) : winget a terminé sans erreur, mais l'application est introuvable sur le poste." 'ERROR' }
        }
        else { $res.Assistant.State = 'failed'; $res.Assistant.Msg = 'installation par winget en échec' }
        # application du Store (MSIX) : disponible pour l'utilisateur de la session, pas seulement pour le compte administrateur
        if ($as.Pfn -and $res.Assistant.State -ne 'failed' -and -not $Sync.OemCancelled -and -not (Register-OemAppForUser $as.Pfn)) {
            $res.Assistant.State = 'failed'; $res.Assistant.Msg = "installé, mais pas disponible pour $($Sync.OemUserName)"
            Write-TaskLog "$($as.Name) : installé sur le poste, mais pas disponible pour $($Sync.OemUserName)." 'ERROR'
        }
    }
    if ($Sync.OemCancelled) { return }
    $Sync.OemResult = $res
    # fichier temporaire puis remplacement : une coupure pendant l'écriture ne laisse plus un résultat tronqué (perdu au lancement suivant)
    try {
        $of = Join-Path $Sync.LogRoot '_etat\constructeur.json'; $ot = $of + '.tmp'
        [IO.File]::WriteAllText($ot, (ConvertTo-Json -InputObject $res -Depth 4), [Text.UTF8Encoding]::new($true))
        if ([IO.File]::Exists($of)) { [IO.File]::Replace($ot, $of, [NullString]::Value) } else { [IO.File]::Move($ot, $of) }
    } catch { Write-Ignored 'Enregistrement de la recherche constructeur' $_ }
}
'@
$OemInstallScript = @'
$ProgressPreference = 'SilentlyContinue'
# État par mise à jour publié pour la carte ($Sync.OemRun.Items[Id]) : State = wait | run | ok | fail | skip,
# Phase / Pct pendant l'opération (téléchargement et installation Windows Update : progression réelle de l'agent),
# Code = HRESULT (Windows Update) ou code de retour (outil constructeur)
function Set-OemItem([string]$Id, [hashtable]$V) { $it = $Sync.OemRun.Items[$Id]; if ($it) { foreach ($k in $V.Keys) { $it[$k] = $V[$k] } } }
# avancement global : chaque mise à jour pèse le même poids ; fraction de la mise à jour en cours (0-1)
function Set-OemPct([double]$Frac) { $n = [math]::Max(1, [int]$Sync.OemRun.Count); $Sync.OemRun.Pct = [int][math]::Min([double]99, 100 * (([int]$Sync.OemRun.Done) + [math]::Max([double]0, [math]::Min([double]1, $Frac))) / $n) }
# sélection mixte possible : pilotes Windows Update (« wu:<UpdateID> »), Dell (« dell:n »), HP (« hp:<SoftPaq> »), paquets Lenovo
$ids   = @($Sync.OemInstallIds)
$wuIds = @($ids | Where-Object { "$_" -like 'wu:*' })
$dellIds = @($ids | Where-Object { "$_" -like 'dell:*' }); $hpIds = @($ids | Where-Object { "$_" -like 'hp:*' })
$oemIds = @($ids | Where-Object { "$_" -notmatch '^(wu|dell|hp|gpu):' }); $gpuIds = @($ids | Where-Object { "$_" -like 'gpu:*' })
$Sync.OemRun = [hashtable]::Synchronized(@{ Count = $ids.Count; Done = 0; Pct = 0; Step = 'préparation'; Items = [hashtable]::Synchronized(@{}) })
foreach ($x in @(@($Sync.OemResult.Items) + @($Sync.GpuOpt.Item) + @($Sync.GpuResult.Cards | ForEach-Object { $_.Item }) | Where-Object { $_ -and $ids -contains "$($_.Id)" })) { $Sync.OemRun.Items["$($x.Id)"] = [hashtable]::Synchronized(@{ Name = "$($x.Title)"; State = 'wait'; Phase = ''; Pct = -1; Code = 0 }) }
if ($wuIds.Count) {
    try {
        $sess = New-Object -ComObject Microsoft.Update.Session; $sess.ClientApplicationID = 'Oliv_Maintenance'
        $srch = $sess.CreateUpdateSearcher(); $srch.ServerSelection = 2; $srch.Online = $true
        $Sync.OemInstStatus = 'recherche des pilotes sélectionnés'; $Sync.OemRun.Step = 'recherche des pilotes sélectionnés sur Windows Update'
        $coll = New-Object -ComObject Microsoft.Update.UpdateColl; $collIds = [Collections.Generic.List[string]]::new()
        # pilotes cochés retrouvés d'abord dans le cache de la recherche qui vient d'avoir lieu (quelques secondes) ; nouvelle
        # recherche en ligne (plusieurs minutes, sans progression) seulement s'il en manque
        foreach ($online in $false, $true) {
            $srch.Online = $online
            foreach ($u in $srch.Search("IsInstalled=0 and Type='Driver'").Updates) {
                $k = "wu:$($u.Identity.UpdateID)"
                if ($wuIds -contains $k -and -not $collIds.Contains($k)) { if (-not $u.EulaAccepted) { $u.AcceptEula() }; [void]$coll.Add($u); $collIds.Add($k) }
            }
            if ($collIds.Count -ge @($wuIds).Count -or $Sync.OemCancelled) { break }
        }
        foreach ($k in $wuIds) {
            if (-not $collIds.Contains($k)) { Set-OemItem $k @{ State = 'skip'; Phase = 'plus proposé' }; $Sync.OemRun.Done++ }
        }
        if ($coll.Count -eq 0) { Write-TaskLog 'Aucun des pilotes sélectionnés n''est encore proposé par Windows Update.' 'WARN' }
        else {
            $n = $coll.Count; $base = [int]$Sync.OemRun.Done
            # pilotes en échec au téléchargement : comptés terminés une seule fois, à ce moment-là, puis ignorés par la phase
            # d'installation (avant : jamais comptés si l'installation levait ensuite une exception)
            $dlFail = [Collections.Generic.HashSet[string]]::new()
            # téléchargement puis installation en tâche asynchrone : GetProgress() donne la mise à jour en cours et son pourcentage
            foreach ($phase in 'téléchargement', 'installation') {
                $Sync.OemRun.Step = "$phase de $n $(Get-Plural $n 'pilote' 'pilotes') Windows Update"; $Sync.OemInstStatus = $Sync.OemRun.Step; Write-TaskLog $Sync.OemInstStatus
                if ($phase -eq 'téléchargement') { $op = $sess.CreateUpdateDownloader() } else { $op = $sess.CreateUpdateInstaller() }
                $op.Updates = $coll
                $job = $null; try { $job = $(if ($phase -eq 'téléchargement') { $op.BeginDownload($null, $null, $null) } else { $op.BeginInstall($null, $null, $null) }) } catch {}
                if ($job) {
                    while (-not $job.IsCompleted) {
                        try {
                            $pg = $job.GetProgress(); $ci = [int]$pg.CurrentUpdateIndex
                            for ($i = 0; $i -lt $n; $i++) {
                                $k = $collIds[$i]
                                if ($i -lt $ci) {
                                    if ($phase -eq 'téléchargement') { Set-OemItem $k @{ State = 'run'; Phase = 'téléchargé'; Pct = -1 } }
                                }
                                elseif ($i -eq $ci) { Set-OemItem $k @{ State = 'run'; Phase = $phase; Pct = [int]$pg.CurrentUpdatePercentComplete } }
                            }
                            # avancement : téléchargement = 1re moitié, installation = 2de moitié de la part des pilotes
                            $off = $(if ($phase -eq 'téléchargement') { 0 } else { 0.5 })
                            $Sync.OemRun.Pct = [int][math]::Min([double]99, 100 * ($base + $n * ($off + 0.5 * [int]$pg.PercentComplete / 100)) / [math]::Max(1, [int]$Sync.OemRun.Count))
                        } catch {}
                        Start-Sleep -Milliseconds 400
                    }
                    $res = $(if ($phase -eq 'téléchargement') { $op.EndDownload($job) } else { $op.EndInstall($job) })
                } else { $res = $(if ($phase -eq 'téléchargement') { $op.Download() } else { $op.Install() }) }
                if ($phase -eq 'installation') {
                    $rc = @{ 2 = 'installé'; 3 = 'installé avec erreurs'; 4 = 'échec'; 5 = 'annulé' }
                    for ($i = 0; $i -lt $n; $i++) {
                        if ($dlFail.Contains($collIds[$i])) { continue }
                        $ur = $res.GetUpdateResult($i); $k = $collIds[$i]; $hr = [int64]$ur.HResult; if ($hr -lt 0) { $hr += 4294967296 }
                        if ([int]$ur.ResultCode -in 2, 3) {
                            $Sync.OemOkCount = 1 + [int]$Sync.OemOkCount
                            if ([int]$ur.ResultCode -eq 2) { Add-WuDriverDone $k }
                            Set-OemItem $k @{ State = 'ok'; Phase = ''; Pct = 100 }
                        }
                        else { Set-OemItem $k @{ State = 'fail'; Code = $hr } }
                        $Sync.OemRun.Done++
                        Write-TaskLog ('{0} : {1} (0x{2:X8})' -f $coll.Item($i).Title, $(if ($rc.ContainsKey([int]$ur.ResultCode)) { $rc[[int]$ur.ResultCode] } else { "code $($ur.ResultCode)" }), $hr) $(switch ([int]$ur.ResultCode) { 2 { 'OK' } 3 { 'WARN' } default { 'ERROR' } })
                    }
                    if ($res.RebootRequired) { $Sync.OemReboot = $true }
                } elseif ($res.ResultCode -notin 2, 3) {
                    # téléchargement en échec : pilotes non téléchargés marqués en échec, installation des autres tentée quand même
                    for ($i = 0; $i -lt $n; $i++) {
                        try {
                            $ur = $res.GetUpdateResult($i)
                            if ([int]$ur.ResultCode -notin 2, 3) {
                                $hr = [int64]$ur.HResult
                                if ($hr -lt 0) { $hr += 4294967296 }
                                Set-OemItem $collIds[$i] @{ State = 'fail'; Code = $hr; Phase = 'téléchargement' }
                                if ($dlFail.Add($collIds[$i])) { $Sync.OemRun.Done++ }
                            }
                        } catch { Write-Ignored 'Résultat d''installation constructeur' $_ }
                    }
                    Write-TaskLog ('Téléchargement des pilotes : code {0} (0x{1:X8})' -f $res.ResultCode, $res.HResult) 'WARN'
                }
            }
        }
    } catch {
        Write-TaskLog "Installation des pilotes Windows Update : $($_.Exception.Message)" 'ERROR'
        foreach ($k in $wuIds) {
            if ($Sync.OemRun.Items[$k].State -in 'wait', 'run') {
                Set-OemItem $k @{ State = 'fail'; Phase = $_.Exception.Message }
                $Sync.OemRun.Done++
            }
        }
    }
}
# fin d'une mise à jour Dell ou HP : état, compte et redémarrage
function Complete-OemItem([string]$Id, $R) {
    Set-OemItem $Id @{ State = $R.State; Phase = $R.Text; Pct = $(if ($R.State -eq 'ok') { 100 } else { -1 }) }
    if ($R.State -eq 'ok') { $Sync.OemOkCount = 1 + [int]$Sync.OemOkCount; if ($R.Reboot) { $Sync.OemReboot = $true } }
    Write-TaskLog ('{0} : {1}' -f $Sync.OemRun.Items[$Id].Name, $(if ($R.State -eq 'ok') { 'installé' + $(if ($R.Text) { ", $($R.Text)" } else { '' }) } else { $R.Text })) $(switch ($R.State) { 'ok' { 'OK' } 'skip' { 'WARN' } default { 'ERROR' } })
    $Sync.OemRun.Done++; Set-OemPct 0
}
# pilotes graphiques : téléchargés dans le dossier protégé de l'application, signature du fabricant exigée avant exécution.
# $Sync.GpuOpt : version choisie (Item), composants gardés (Parts) et retirés (Drop), télémétrie, réglages avancés
foreach ($k in $gpuIds) {
    $opt = $Sync.GpuOpt; $vd = ($k -split ':')[1]
    $x = @(@($opt.Item) + @($Sync.GpuResult.Cards | ForEach-Object { $_.Item }) | Where-Object { $_ -and "$($_.Id)" -eq $k })[0]
    $work = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\PiloteGraphique'
    try {
        $card = @(Get-GpuCard | Where-Object { $_.Vendor -eq $vd })[0]; if (-not $card) { throw 'carte graphique introuvable.' }
        $ver = { @(Get-GpuCard | Where-Object { $_.Vendor -eq $vd } | ForEach-Object { "$($_.Driver)|$($_.Soft)" }) -join ',' }
        $was = & $ver; $Sync.OemRun.Step = "$($x.Title)"; $Sync.OemInstStatus = $Sync.OemRun.Step
        $same = $(if ($vd -eq 'nvidia') { (ConvertTo-NvVersion $card.Driver) -eq "$($x.Version)" } else { $card.Soft -eq "$($x.Version)" })
        if ($x.Inf) {
            # pilote encore présent dans Windows : remis tel quel, sans téléchargement
            $sd = "$env:windir\System32\DriverStore\FileRepository\"
            if ("$($x.Inf)" -match '\.\.' -or -not "$($x.Inf)".StartsWith($sd, [StringComparison]::OrdinalIgnoreCase) -or -not [IO.File]::Exists("$($x.Inf)")) { throw 'ce pilote n''est plus présent dans Windows : relancer la recherche.' }
            Set-OemItem $k @{ State = 'run'; Phase = 'installation'; Pct = -1 }; Set-OemPct 0.3; $rc = Install-GpuInf "$($x.Inf)"
        } else {
            if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non sécurisé : pilote non installé.' }
            if (-not (Test-GpuUrl $vd "$($x.Url)")) { throw 'adresse de téléchargement refusée : relancer la recherche.' }
            if ([IO.DriveInfo]::new($env:SystemDrive).AvailableFreeSpace -lt 10GB) { throw 'moins de 10 Go libres sur le disque système : libérer de la place, puis réessayer.' }
            if (Test-Path -LiteralPath $work) { [_OlivM.SafeFs]::RemoveTree($work) }
            [void][IO.Directory]::CreateDirectory($work); $f = Join-Path $work 'pilote.exe'
            Set-OemItem $k @{ State = 'run'; Phase = 'téléchargement'; Pct = 0 }; Write-TaskLog "Téléchargement : $($x.Url)"
            Save-GpuFile "$($x.Url)" $f $k
            $sig = Get-AuthenticodeSignature -LiteralPath $f
            if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch $(if ($vd -eq 'nvidia') { 'O="?NVIDIA Corporation' } else { 'O="?Advanced Micro Devices' })) { throw 'signature du fabricant absente ou invalide, fichier non exécuté.' }
            if ($vd -eq 'nvidia') {
                # tous les composants : paquet lancé tel quel ; sinon réduit aux composants choisis (Expand-NvPackage)
                $pt = @($opt.Parts | Where-Object { $_ }); $run = $f
                if (@(@($NvFolder.Keys) + 'App' | Where-Object { $pt -notcontains $_ }).Count) { Set-OemItem $k @{ Phase = 'préparation'; Pct = -1 }; Set-OemPct 0.6; $run = Expand-NvPackage $f (Join-Path $work 'nv') $pt }
                Set-OemItem $k @{ Phase = 'installation'; Pct = -1 }; Set-OemPct 0.7
                $rc = Invoke-Native $run (Get-NvSetupArg $opt)
            } else { Set-OemItem $k @{ Phase = 'installation'; Pct = -1 }; Set-OemPct 0.65; $rc = Install-AmdPackage $f (Join-Path $work 'amd') $opt $card.Hw }
        }
        $ch = (& $ver) -ne $was; $res = Get-GpuInstallResult $(if ($x.Inf) { 'windows' } else { $vd }) $rc $ch $same
        if ($res.State -eq 'ok') {
            # version pas encore visible avant le redémarrage : notée comme faite, pour ne pas la reproposer
            if ($res.Reboot -and -not $ch) { Add-WuDriverDone $k }
            $bad = @(); $bootNeed = [bool]$res.Reboot
            if (@($opt.Drop | Where-Object { $_ }).Count) { Set-OemItem $k @{ Phase = 'retrait des composants décochés'; Pct = -1 }; Set-OemPct 0.9; $bad += @(Remove-GpuPart $vd @($opt.Drop)) }
            # réglages avancés : après le pilote (son installation remet ses valeurs d'origine), effet au redémarrage
            if ($vd -eq 'nvidia') { Set-OemItem $k @{ Phase = 'réglages'; Pct = -1 }; $bad += @(Set-NvTweak (@($opt.Tweaks) + $(if ($opt.Telemetry) { @() } else { 'Tel' })) (@($opt.Was) + 'Tel')) }
            if ($bootNeed) { Add-GpuBoot "${vd}:Driver" $was "$(& $ver) installé" }
            # pas de redémarrage demandé pour rien : seulement si le pilote, un composant ou un réglage l'attend
            $res.Reboot = @($Sync.GpuBoot.Keys | Where-Object { "$_" -like "${vd}:*" }).Count -gt 0; if ($res.Reboot -and -not $res.Text) { $res.Text = 'redémarrage requis' }
            # échec partiel : gardé avec l'installation, montré dans la carte et le message
            if ($bad.Count) { Set-OemItem $k @{ Bad = @($bad) }; Write-TaskLog ('Non appliqués : ' + ($bad -join ', ')) 'WARN' }
        }
        Complete-OemItem $k $res
    } catch { Complete-OemItem $k @{ State = 'fail'; Reboot = $false; Text = $_.Exception.Message } }
    finally { if (Test-Path -LiteralPath $work) { try { [_OlivM.SafeFs]::RemoveTree($work) } catch { $null = $_ } } }
}
if ($dellIds.Count) {
    # toutes ensemble : options documentées de dcu-cli (pas de redémarrage automatique, BitLocker suspendu pour le BIOS)
    try {
        $Sync.OemRun.Step = 'installation par Dell Command | Update'; $Sync.OemInstStatus = $Sync.OemRun.Step
        $dcu = & $findDcu; if (-not $dcu) { throw 'Dell Command | Update introuvable : relancer la recherche.' }
        foreach ($k in $dellIds) { Set-OemItem $k @{ State = 'run'; Phase = 'téléchargement et installation'; Pct = -1 } }
        $dl = Join-Path $Sync.LogRoot '_etat\constructeur'; [void][IO.Directory]::CreateDirectory($dl)
        $res = Get-DcuInstallResult (Invoke-Native $dcu @('/applyUpdates', '-silent', '-reboot=disable', '-autoSuspendBitLocker=enable', "-outputLog=`"$dl\dcu-installation.log`""))
        foreach ($k in $dellIds) { Complete-OemItem $k $res }
    } catch { foreach ($k in $dellIds) { if ($Sync.OemRun.Items[$k].State -in 'wait', 'run') { Complete-OemItem $k @{ State = 'fail'; Reboot = $false; Text = $_.Exception.Message } } } }
}
if ($hpIds.Count) {
    # un paquet à la fois (/SPList) : résultat exact de chacun ; paquets téléchargés dans le dossier protégé de l'application
    $work = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\HPSoftPaq'
    try {
        if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non sécurisé : mises à jour HP non installées.' }
        $hpia = & $findHp; if (-not $hpia) { throw 'HP Image Assistant introuvable : relancer la recherche.' }
        $hpia = Get-SafeHpia $hpia; $i = 0
        foreach ($k in $hpIds) {
            $i++; $x = @($Sync.OemResult.Items | Where-Object { "$($_.Id)" -eq $k })[0]
            $Sync.OemRun.Step = 'mise à jour HP {0}/{1}' -f $i, $hpIds.Count; $Sync.OemInstStatus = '{0} : {1}' -f $Sync.OemRun.Step, $x.Title
            Set-OemItem $k @{ State = 'run'; Phase = 'téléchargement et installation'; Pct = -1 }; Set-OemPct 0
            if (-not (Suspend-FirmwareGuard "$($x.Title)" "$($x.Category)")) { Set-OemItem $k @{ State = 'fail'; Phase = 'BitLocker non suspendu' }; $Sync.OemRun.Done++; continue }
            if (Test-Path -LiteralPath $work) { [_OlivM.SafeFs]::RemoveTree($work) }
            [void][IO.Directory]::CreateDirectory($work)
            $sl = Join-Path $work 'liste.txt'; [IO.File]::WriteAllText($sl, $k.Substring(3), [Text.Encoding]::ASCII)
            Complete-OemItem $k (Get-HpiaInstallResult (Invoke-Native $hpia @('/Operation:Analyze', '/Action:Install', "/SPList:`"$sl`"", '/Silent', '/IgnoreGenericOsError', "/SoftPaqDownloadFolder:`"$work`"", "/ReportFolder:`"$work`"")))
        }
    } catch { foreach ($k in $hpIds) { if ($Sync.OemRun.Items[$k].State -in 'wait', 'run') { Complete-OemItem $k @{ State = 'fail'; Reboot = $false; Text = $_.Exception.Message } } } }
    finally { if (Test-Path -LiteralPath $work) { try { [_OlivM.SafeFs]::RemoveTree($work) } catch { $null = $_ } } }
}
if ($oemIds.Count) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $Sync.OemRun.Step = 'chargement du module Lenovo.Client.Update'
        Import-Module Lenovo.Client.Update -ErrorAction Stop
        $pk = @($Sync.OemPkgs | Where-Object { $oemIds -contains "$($_.PackageID)" })
        if ($pk.Count -lt $oemIds.Count) {
            Write-TaskLog 'Paquets de la dernière recherche non disponibles en mémoire : nouvelle détection Get-LnvUpdate.'
            $Sync.OemRun.Step = 'nouvelle détection des paquets Lenovo'
            $dir = Join-Path $Sync.LogRoot '_etat\constructeur'
            $pk = @(Get-LnvUpdate -ScratchDirectory $dir -ErrorAction Stop | Where-Object { $oemIds -contains "$($_.PackageID)" })
        }
        foreach ($k in $oemIds) {
            if (-not @($pk | Where-Object { "$($_.PackageID)" -eq $k }).Count) {
                Set-OemItem $k @{ State = 'skip'; Phase = 'plus applicable' }
                $Sync.OemRun.Done++
            }
        }
        $i = 0
        foreach ($x in $pk) {
            $i++; $k = "$($x.PackageID)"; $Sync.OemInstStatus = '{0}/{1} : {2}' -f $i, $pk.Count, $x.Title
            $Sync.OemRun.Step = 'paquet Lenovo {0}/{1}' -f $i, $pk.Count
            # l'outil Lenovo télécharge puis installe sans publier de progression : étape seule, pas de pourcentage inventé
            Set-OemItem $k @{ State = 'run'; Phase = 'téléchargement et installation'; Pct = -1 }; Set-OemPct 0
            Write-TaskLog ('Installation {0} (version {1}, {2})' -f $Sync.OemInstStatus, $x.Version, $x.PackageID)
            try {
                if (-not (Suspend-FirmwareGuard "$($x.Title)" "$($x.Category)")) { Set-OemItem $k @{ State = 'fail'; Phase = 'BitLocker non suspendu' }; $Sync.OemRun.Done++; continue }
                $r = Install-LnvUpdate -Package $x -SaveBIOSUpdateInfoToRegistry -ErrorAction Stop
                Write-TaskLog ('{0} : {1} (code {2}, action {3}){4}' -f $x.Title, $(if ($r.Success) { 'installé' } else { 'échec' }), $r.ExitCode, $r.PendingAction, $(if ($r.FailureReason) { " - $($r.FailureReason)" } else { '' })) $(if ($r.Success) { 'OK' } else { 'ERROR' })
                if ($r.Success) {
                    $Sync.OemOkCount = 1 + [int]$Sync.OemOkCount
                    Set-OemItem $k @{ State = 'ok'; Phase = $(if ("$($r.PendingAction)" -match 'REBOOT|SHUTDOWN') { 'redémarrage requis' } else { '' }); Pct = 100 }
                }
                else { Set-OemItem $k @{ State = 'fail'; Code = [int64]$r.ExitCode; Phase = "$($r.FailureReason)" } }
                if ("$($r.PendingAction)" -match 'REBOOT|SHUTDOWN') { $Sync.OemReboot = $true }
            } catch {
                Write-TaskLog "$($x.Title) : $($_.Exception.Message)" 'ERROR'
                Set-OemItem $k @{ State = 'fail'; Phase = $_.Exception.Message }
            }
            $Sync.OemRun.Done++; Set-OemPct 0
        }
        if (-not $pk.Count) { Write-TaskLog 'Aucune des mises à jour constructeur sélectionnées n''est encore applicable.' 'WARN' }
    } catch {
        Write-TaskLog "Installation des mises à jour constructeur : $($_.Exception.Message)" 'ERROR'
        foreach ($k in $oemIds) {
            if ($Sync.OemRun.Items[$k].State -in 'wait', 'run') {
                Set-OemItem $k @{ State = 'fail'; Phase = $_.Exception.Message }
                $Sync.OemRun.Done++
            }
        }
    }
}
$Sync.OemRun.Pct = 100; $Sync.OemRun.Step = 'terminé'
'@
function Start-OemInstall([string[]]$Ids) {
    Close-BgJob
    if ($Sync.OemRunning -or $Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst')) { return }
    $Sync.OemInstalling = $true
    $Sync.OemRun = $null
    # redémarrage déjà demandé par une installation précédente : gardé
    if ($Sync.OemReboot) { $Sync.OemRebootKeep = $true }; $Sync.OemReboot = $false
    $Sync.OemOkCount = 0
    $Sync.OemInstallIds = $Ids
    $Sync.OemInstStatus = 'préparation'
    $Sync.OemStart = [DateTime]::Now
    $Sync.LogRoot = $LogDir
    $d = Get-LogPath 'AccueilOem'; try { [void](New-Item -ItemType Directory -Path $d -Force) } catch { Write-Ignored 'Dossier des journaux constructeur' $_ }
    $Sync.OemLog = Join-Path $d ('{0}_{1:yyyyMMdd-HHmmss}_constructeur-installation.log' -f $env:COMPUTERNAME, (Get-Date))
    Write-UiLog $(if (Test-GpuRun) { 'Installation du pilote graphique.' } else { 'Installation de {0} {1}.' -f $Ids.Count, (Get-Plural $Ids.Count 'mise à jour constructeur' 'mises à jour constructeur') })
    Start-OemJob 'OemInst' $OemInstallScript
    Show-OemResult; Show-GpuResult
}
function Stop-OemScan {
    if (-not $Sync.OemRunning) { return }
    $Sync.OemCancelled = $true
    $j = $BgJobs['Oem']; if ($j) { try { [void]$j.PS.BeginStop($null, $null) } catch {} }
    if ($Sync.OemChildPid) { [void]@(Stop-ProcTree $Sync.OemChildPid) }
    Write-UiLog 'Recherche des mises à jour constructeur annulée : dernier résultat conservé.' 'WARN'
    try { [IO.File]::AppendAllText($Sync.OemLog, ('{0:HH:mm:ss} [WARN ] Recherche annulée par l''utilisateur.' -f (Get-Date)) + [Environment]::NewLine, [Text.Encoding]::UTF8) } catch {}
    Update-OemScanActivity
}
# 2.0 b36 : recherche constructeur dans le pied de page (pourcentage, étape, temps, Interrompre), comme Windows Update
function Update-OemScanActivity {
    if (-not $Sync.OemRunning -or $Sync.OemInstalling -or -not $Sync.OemStart) { Remove-BgActivity 'OemSearch'; return }
    $el = Format-Elapsed ([DateTime]::Now - $Sync.OemStart)
    if ($Sync.OemCancelled) { Set-BgActivity 'OemSearch' ('Constructeur : arrêt de la recherche...  ·  {0}' -f $el) -1 ''; return }
    $pg = Get-JobProgress 'Oem' 'Oem'
    Set-BgActivity 'OemSearch' ('Constructeur : {0}{1}  ·  {2}' -f (Format-Pct $pg.Pct), $pg.Text, $el) $pg.Pct 'Recherche des pilotes, BIOS et firmware du constructeur' { Stop-OemScan }
}
$OemToolScript = @'
$ProgressPreference = 'SilentlyContinue'
$Sync.OemToolOk = $false
try {
    $wg = Find-Winget
    if (-not $wg) { throw 'winget introuvable (Programme d''installation d''application / App Installer absent).' }
    $runWg = {
        param([string[]]$a)
        Write-TaskLog ('> winget {0}' -f ($a -join ' ')) 'CMD'
        $psi = [Diagnostics.ProcessStartInfo]::new($wg, ($a -join ' ')); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        $p = [Diagnostics.Process]::Start($psi)
        while ($null -ne ($l = $p.StandardOutput.ReadLine())) {
            $t = ($l -replace '[\u2580-\u259F\u2500-\u257F]', '').Trim()
            if ($t -and $t -notmatch '^[-\\|/]$' -and $t -notmatch '^\d+([.,]\d+)?\s*(KB|MB|GB|Ko|Mo|Go)\s*/') { Write-TaskLog $t }
        }
        $p.WaitForExit()
        $p.ExitCode
    }
    $a = @(Get-OemToolArg $Sync.OemToolId)
    $rc = & $runWg $a
    # 0x8A15002B : outil inscrit comme installé mais introuvable (fichiers supprimés, installation abîmée) : réinstallé
    # par-dessus (--force). Avant : « No available upgrade found », échec, puis même bouton à chaque recherche
    if ($rc -eq -1978335189 -and $a -notcontains '--force') {
        Write-TaskLog "$($Sync.OemToolName) inscrit comme installé mais introuvable sur le poste : réinstallation forcée (--force)." 'WARN'
        $rc = & $runWg ($a + '--force')
    }
    if ($rc -eq -1978335217 -and (Repair-WingetSource $wg)) {
        Write-TaskLog 'Catalogue de winget remis en place : nouvel essai.'
        $rc = & $runWg $a
    }
    $hp = $Sync.OemToolId -eq 'HP.ImageAssistant'
    Write-TaskLog "Code retour winget : $rc" $(if ($rc -eq 0) { 'OK' } elseif ($hp) { 'WARN' } else { 'ERROR' })
    $Sync.OemToolOk = $rc -eq 0
    if (-not $Sync.OemToolOk -and $hp) { $Sync.OemToolOk = [bool](Install-HpiaDirect) }
} catch { Write-TaskLog "Installation de $($Sync.OemToolName) : $($_.Exception.Message)" 'ERROR' }
'@
function Start-OemToolInstall {
    $r = $Sync.OemResult
    if (-not $r.ToolMissing) { return }
    Close-BgJob
    if ($Sync.OemRunning -or $Sync.OemInstalling -or (Test-JobPending 'OemTool')) { return }
    if (-not (Confirm-Action ("Installer $($r.ToolName) sur ce poste ?`n`nInstallation silencieuse par winget (paquet $($r.ToolMissing)), puis nouvelle recherche des mises à jour constructeur."))) {
        return
    }
    [void](Request-Run @{ Kind = 'Job'; Key = 'OemTool'; Ids = @('OemTool'); Go = 'Start-OemToolJob'; Arg = @{ Id = "$($r.ToolMissing)"; Name = "$($r.ToolName)" }; Label = "Installation de $($r.ToolName)" })
}
function Start-OemToolJob($A) {
    $Sync.OemInstalling = $true; $Sync.OemRun = $null; $Sync.OemInstallIds = @()
    $Sync.OemToolId = $A.Id
    $Sync.OemToolName = $A.Name
    $Sync.OemInstStatus = "installation de $($A.Name)"
    $Sync.OemStart = [DateTime]::Now
    $d = Get-LogPath 'AccueilOem'; try { [void](New-Item -ItemType Directory -Path $d -Force) } catch { Write-Ignored 'Dossier des journaux constructeur' $_ }
    $Sync.OemLog = Join-Path $d ('{0}_{1:yyyyMMdd-HHmmss}_constructeur-outil.log' -f $env:COMPUTERNAME, (Get-Date))
    Write-UiLog "Installation de $($A.Name) par winget."
    Start-OemJob 'OemTool' $OemToolScript
    Show-OemResult
}
function Start-OemScan([bool]$Auto = $false) {
    Close-BgJob
    if ($Sync.OemRunning -or $Sync.OemInstalling -or $BgJobs.ContainsKey('Oem')) { return }
    if ($Sync.Running -and -not $Auto) { return }
    $Sync.OemRunning = $true
    $Sync.OemCancelled = $false
    $Sync.OemStep = $null
    $Sync.OemAuto = $Auto
    # compte de la session (assistant du constructeur, application du Store : enregistrée pour ce compte)
    $Sync.OemUserSid = $UserSid; $Sync.OemUserName = $UserName
    $Sync.OemStart = [DateTime]::Now
    $Sync.LogRoot = $LogDir
    $d = Get-LogPath 'AccueilOem'; try { [void](New-Item -ItemType Directory -Path $d -Force) } catch { Write-Ignored 'Dossier des journaux constructeur' $_ }
    $Sync.OemLog = Join-Path $d ('{0}_{1:yyyyMMdd-HHmmss}_constructeur.log' -f $env:COMPUTERNAME, (Get-Date))
    Write-UiLog $(if ($Auto) { 'Recherche automatique des mises à jour constructeur (dernière recherche de plus de 7 jours).' } else { 'Recherche des mises à jour constructeur.' })
    Start-OemJob 'Oem' $OemScript
    Show-OemResult
}
# identifiants installables (paquet Lenovo, Dell, HP ou pilote Windows Update) : cochés, sinon tous
function Get-OemInstallId {
    $all = @($Sync.OemResult.Items | Where-Object { $_ -and $_.Id } | ForEach-Object { "$($_.Id)" })
    $chk = @($all | Where-Object { $InfoUI.OemSel -and $InfoUI.OemSel[$_] })
    if ($chk.Count) { return $chk }
    $all
}
function Update-OemInstallButton {
    if (-not $InfoUI.OemInstBtn) { return }
    $all = @($Sync.OemResult.Items | Where-Object { $_ -and $_.Id })
    $chk = @($all | Where-Object { $InfoUI.OemSel -and $InfoUI.OemSel["$($_.Id)"] }).Count
    $InfoUI.OemInstBtn.Content = Get-InstallLabel $all.Count $chk
    # pendant une tâche : installation mise en file d'attente
    $InfoUI.OemInstBtn.IsEnabled = $all.Count -gt 0 -and -not $Sync.OemRunning -and -not (Test-OemInstallBusy)
}
# texte et couleur d'état d'une mise à jour constructeur en cours d'installation (mêmes règles que les logiciels)
function Get-OemItemText($It) {
    switch ("$($It.State)") {
        'wait' { @{ Text = 'en attente'; Brush = 'MutedBrush' } }
        'run'  {
            $ph = $(if ($It.Phase) { "$($It.Phase)" } else { 'préparation' })
            @{ Text = $(if ($It.Pct -gt 0 -and $ph -in 'téléchargement', 'installation') { "$ph $($It.Pct) %" } else { "$ph..." }); Brush = 'AccentBrush' }
        }
        'ok'   { @{ Text = $(if ($It.Phase) { "installé, $($It.Phase)" } else { 'installé' }); Brush = 'OkFgBrush' } }
        'fail' {
            $c = [int64]$It.Code
            @{ Text = $(if ($c) { 'échec (0x{0:X8})' -f $(if ($c -lt 0) { $c + 4294967296 } else { $c }) } else { 'échec' }); Brush = 'ErrFgBrush' }
        }
        'skip' { @{ Text = $(if ($It.Phase) { 'déjà à jour (' + "$($It.Phase)" + ')' } else { 'non installé' }); Brush = $(if ($It.Phase) { 'OkFgBrush' } else { 'WarnFgBrush' }) } }
        default { $null }
    }
}
# une ligne par mise à jour sélectionnée : titre à gauche, état à droite (détail de l'échec en info-bulle)
function Add-OemRunRow($Panel, $Run) {
    foreach ($k in @($Run.Items.Keys | Sort-Object { $Run.Items[$_].Name })) {
        $it = $Run.Items[$k]; $x = Get-OemItemText $it; if (-not $x) { continue }
        $v = Add-KV $Panel $it.Name $x.Text $x.Brush
        $v.Parent.Children[0].ToolTip = $it.Name
        if ($it.State -eq 'fail' -and $it.Phase) { $v.ToolTip = "$($it.Phase)" }
    }
}
# signature de l'état des mises à jour en cours d'installation : la liste n'est reconstruite que si elle change
function Get-OemRunSig { $run = $Sync.OemRun; if (-not $run) { return '' }; (@($run.Items.Keys | Sort-Object | ForEach-Object {
    $i = $run.Items[$_]
    '{0}:{1}:{2}:{3}' -f $_, $i.State, $i.Phase, $i.Pct
}) -join '|') + "|$([bool]$Sync.AutoReboot)" }
# intertitre du groupe « outil du constructeur » : nom de l'outil sans ses paramètres (« HP Image Assistant »,
# « Dell Command | Update »). Avant : nom du fabricant passé en casse de titre (« Outil Hp »)
function Get-OemToolTitle([string]$Tool) {
    $n = ($Tool -replace '\s*\(.*$', '').Trim() -replace '^Lenovo\.Client\.Update$', 'Lenovo Client Update'
    if (-not $n -or $n -like 'Windows Update*') { 'Outil du constructeur' } else { $n }
}
# Ligne « Constructeur » : marque  ·  modèle  ·  n° de série. Modèle : nom commercial (famille chez Lenovo, dont le
# nom de produit est le type machine) ; PC assemblé (valeurs système par défaut) : marque et modèle de la carte mère.
# N° de série lu par la collecte de l'accueil (première valeur réelle : BIOS, produit, châssis, carte mère).
# assistant du constructeur des modèles grand public (Get-OemAssistant) : présent, installé par la recherche, ou échec
function Add-OemAssistantLine($Panel, $R) {
    $a = $R.Assistant; if (-not $a) { return }
    $txt = switch ("$($a.State)") { 'installed' { "$($a.Name) installé" } 'failed' { "$($a.Name) : $(if ($a.Msg) { $a.Msg } else { 'installation impossible' }) (journal constructeur)" } default { "$($a.Name) présent" } }
    $v = Add-KV $Panel 'Assistant' $txt $(if ($a.State -eq 'failed') { 'ErrFgBrush' } else { 'OkFgBrush' })
    $v.ToolTip = "Modèle grand public : BIOS, pilotes et logiciels du constructeur mis à jour par $($a.Name) (installé automatiquement s'il manque, nouvelle tentative à la prochaine recherche)."
}
function Show-OemResult {
    if (-not $InfoUI.OemPanel) { return }
    # recherche ou installation en cours, sans changement d'état : seule la ligne d'avancement est mise à jour (même
    # principe que Update-WuProgress), au lieu de reconstruire la carte chaque seconde
    $live = $InfoUI.OemLive
    if ($live -and $InfoUI.OemPanel.Children.Contains($live.G.Text)) {
        # 2.0 b36 : avancement (pourcentage, étape, temps) dans le pied de page seulement : carte inchangée tant que l'état l'est
        if ($live.Mode -eq 'scan' -and $Sync.OemRunning -and -not $Sync.OemInstalling) { return }
        if ($live.Mode -eq 'inst' -and $Sync.OemInstalling -and $Sync.OemRun -and $live.Sig -eq (Get-OemRunSig)) { return }
    }
    $InfoUI.OemLive = $null
    if (-not $InfoUI.OemSel) { $InfoUI.OemSel = @{} }
    $p = $InfoUI.OemPanel; $p.Children.Clear()
    # constructeur, modèle et n° de série : déjà dans la carte Matériel, non répétés ici
    $r = $Sync.OemResult
    $InfoUI.OemAge.Text = ''
    $InfoUI.OemRunShown = [bool]($Sync.OemRunning -or $Sync.OemInstalling)
    $InfoUI.OemInstBtn.Visibility = 'Collapsed'; $InfoUI.OemToolBtn.Visibility = 'Collapsed'
    if ($Sync.OemInstalling -and -not (Test-GpuRun)) {
        # avancement global (mises à jour terminées + progression réelle de celle en cours) puis état de chaque mise à jour
        $run = $Sync.OemRun
        if ($run) {
            Add-StateLine $p 'Installation en cours : avancement en bas de la fenêtre' 'MutedBrush'
            $InfoUI.OemLive = @{ Mode = 'inst'; G = @{ Text = $p.Children[$p.Children.Count - 1] }; Sig = (Get-OemRunSig) }
            Add-OemRunRow $p $run
            $ar = New-CheckBox 'Redémarrer à la fin si nécessaire' ([bool]$Sync.AutoReboot) { param($s, $e) $Sync.AutoReboot = [bool]$s.IsChecked; $Ui.AutoReboot.IsChecked = $Sync.AutoReboot }
            $ar.Margin = New-Thickness 46 6 10 0; $ar.HorizontalAlignment = 'Left'; $ar.ToolTip = $Ui.AutoReboot.ToolTip
            [void]$p.Children.Add($ar)
        } else { [void](Add-KV $p 'Installation' ('{0}  ·  {1}' -f $Sync.OemInstStatus, (Format-Elapsed ([DateTime]::Now - $Sync.OemStart)))) }
        $InfoUI.OemBtn.IsEnabled = $false; return
    }
    $InfoUI.OemBtn.Visibility = $(if ($Sync.OemRunning) { 'Collapsed' } else { 'Visible' })
    if ($Sync.OemRunning) {
        $pg = Get-JobProgress 'Oem' 'Oem'
        Add-StateLine $p 'Recherche en cours : avancement en bas de la fenêtre' 'MutedBrush'
        $InfoUI.OemLive = @{ Mode = 'scan'; G = @{ Text = $p.Children[$p.Children.Count - 1] } }
        # résultat précédent affiché en attendant le nouveau
        if ($r -and -not $r.Error) {
            $pi = @($r.Items | Where-Object { $_ })
            $age = try { Format-Age ([DateTime]::Parse("$($r.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)) } catch { '' }
            $t = New-Text ('Résultat précédent ({0}) : {1}' -f $age, $(if ($pi.Count) { '{0} {1}' -f $pi.Count, (Get-Plural $pi.Count 'mise à jour disponible' 'mises à jour disponibles') } else { 'aucune mise à jour disponible' })) 'Muted'
            $t.Margin = New-Thickness 46 2 10 2; [void]$p.Children.Add($t)
            foreach ($x in ($pi | Select-Object -First 4)) {
                $v = Add-KV $p $(if ($x.Category) { $x.Category } else { 'Mise à jour' }) $x.Title 'MutedBrush'
                $v.FontWeight = [Windows.FontWeights]::Normal
            }
        }
        $InfoUI.OemBtn.IsEnabled = $false; return
    }
    $InfoUI.OemBtn.IsEnabled = -not $Sync.Running
    if (-not $r) { Add-StateLine $p 'Aucune recherche effectuée' 'MutedBrush'; return }
    try {
        $t = [DateTime]::Parse("$($r.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
        $InfoUI.OemAge.Text = 'dernière recherche : ' + (Format-Age $t)
        $InfoUI.OemAge.ToolTip = "$($r.Tool)  ·  {0:dd/MM/yyyy HH:mm:ss}" -f $t
    } catch {}
    if ($r.Error) {
        Add-StateLine $p (Format-ErrorText "$($r.Error)") 'ErrFgBrush'
        if ($r.ToolMissing) { $InfoUI.OemToolBtn.Content = "Installer $($r.ToolName)"; $InfoUI.OemToolBtn.Visibility = 'Visible' }
        # outil du constructeur en échec : pilotes Windows Update lus quand même, listés sous l'erreur
        if (-not $r.WuDone) { Add-OemAssistantLine $p $r; return }
    }
    # bilan de la dernière installation (jusqu'à la prochaine) : une ligne, détail par mise à jour en info-bulle
    if ($Sync.OemRun -and $Sync.OemRun.Step -eq 'terminé' -and -not (Test-GpuRun)) {
        $its = @($Sync.OemRun.Items.Values)
        $nOk = @($its | Where-Object { $_.State -eq 'ok' }).Count
        $nKo = @($its | Where-Object { $_.State -eq 'fail' }).Count
        $nSk = @($its | Where-Object { $_.State -eq 'skip' }).Count
        $parts = @()
        if ($nOk) { $parts += '{0} {1}' -f $nOk, (Get-Plural $nOk 'installée' 'installées') }
        if ($nKo) { $parts += '{0} en échec' -f $nKo }
        # « skip » = paquet plus proposé à la nouvelle détection juste avant l'installation : déjà installé entre-temps (Windows
        # Update, Lenovo Vantage...) ou devenu inutile ; ce n'est pas un échec
        # sans « par le constructeur » : la liste peut mêler pilotes Windows Update et outil du constructeur
        if ($nSk) { $parts += '{0} déjà à jour ({1})' -f $nSk, (Get-Plural $nSk 'plus proposée' 'plus proposées') }
        $v = Add-KV $p 'Dernière installation' ($parts -join ', ') $(if ($nKo) { 'ErrFgBrush' } else { 'OkFgBrush' })
        $v.ToolTip = (@($its | Sort-Object { $_.Name } | ForEach-Object { '{0} : {1}' -f $_.Name, (Get-OemItemText $_).Text }) -join "`n")
    }
    # analyse du constructeur faite avec une référence partielle (HP : version de Windows non suivie pour ce modèle)
    Add-OemAssistantLine $p $r
    if ($r.Note) { $v = Add-KV $p 'Remarque' "$($r.Note)" 'WarnFgBrush'; $v.ToolTip = $(if ($r.NoteTip) { "$($r.NoteTip)" } else { 'Liste des mises à jour possiblement incomplète : HP ne publie plus de référence pour cette version de Windows sur ce modèle.' }) }
    $items = @($r.Items | Where-Object { $_ })
    if (-not $items.Count) { Add-StateLine $p 'Aucune mise à jour disponible' 'OkFgBrush'; return }
    $sel = @($items | Where-Object { $_.Id })
    Add-StateLine $p ('{0} {1}{2}' -f $items.Count, (Get-Plural $items.Count 'mise à jour disponible' 'mises à jour disponibles'), $(if ($sel.Count) { '' } else { '  ·  relancer la recherche pour les installer' })) 'WarnFgBrush'
    foreach ($k in @($InfoUI.OemSel.Keys)) { if (-not ($sel | Where-Object { $_.Id -eq $k })) { $InfoUI.OemSel.Remove($k) } }
    $list = [Windows.Controls.StackPanel]::new(); $list.Margin = New-Thickness 38 0 10 0; [void]$p.Children.Add($list)
    $more = [Windows.Controls.StackPanel]::new(); $more.Margin = New-Thickness 38 0 10 0; $idx = 0
    $InfoUI.OemChecks = [Collections.ArrayList]::new()
    # 2 origines (outil du constructeur et Windows Update) : intertitre discret avant chaque groupe
    $mixed = @($items | ForEach-Object { if ($_.Source -eq 'WU') { 'WU' } else { 'OEM' } } | Select-Object -Unique).Count -gt 1
    $lastSrc = $null
    foreach ($x in $items) {
        $dst = $(if ($idx -lt $ListMax) { $list } else { $more }); $idx++
        $src = $(if ($x.Source -eq 'WU') { 'WU' } else { 'OEM' })
        if ($mixed -and $src -ne $lastSrc) {
            $h = New-Text $(if ($src -eq 'WU') { 'Pilotes Windows Update (mises à jour facultatives)' } else { Get-OemToolTitle "$($r.Tool)" }) 'Muted'
            $h.FontSize = 12; $h.Margin = New-Thickness 8 $(if ($lastSrc) { 8 } else { 2 }) 8 2; [void]$dst.Children.Add($h)
            $lastSrc = $src
        }
        $d = @()
        if ($x.Category) { $d += $x.Category }
        if ($x.Version) { $d += "version $($x.Version)" }
        if ($x.Date) { $d += $x.Date }
        if ($x.Severity) { $d += $x.Severity }
        if ("$($x.Size)" -match '^\d+$' -and [double]$x.Size -gt 0) { $d += Format-SizeUi ([double]$x.Size) }
        if ($x.Id -and -not $x.Unattended) { $d += 'installation interactive (fenêtre à valider)' }
        if ("$($x.Id)" -like 'dell:*') { $d += 'installée avec les autres mises à jour Dell' }
        # importance (même règle que le rapport d'intervention, 89-rapport.ps1) en tête de l'info-bulle
        $imp = Get-OemImportance $x
        $tip = "{0}`nImportance : {1} ({2})`n{3}" -f $x.Title, $imp.Label.ToLower(), $imp.Basis, ($d -join '  ·  ')
        if ($x.Id) {
            $cb = New-HoverCheck $dst ('{0}{1}' -f $x.Title, $(if ($x.Unattended) { '' } else { '  (interactive)' })) $tip {
                # Dell : installées toutes ensemble par son outil, cases liées
                $dl = @($InfoUI.OemChecks | Where-Object { "$($_.Tag)" -like 'dell:*' })
                $ch = @($dl | Where-Object { [bool]$_.IsChecked -ne [bool]$InfoUI.OemSel[$_.Tag] })
                if ($ch.Count) { $on = [bool]$ch[0].IsChecked; foreach ($c in $dl) { $c.IsChecked = $on } }
                foreach ($c in $InfoUI.OemChecks) { $InfoUI.OemSel[$c.Tag] = [bool]$c.IsChecked }
                Update-OemInstallButton
            }
            $cb.Tag = $x.Id; $cb.IsChecked = [bool]$InfoUI.OemSel[$x.Id]; [void]$InfoUI.OemChecks.Add($cb)
        } else {
            # sans identifiant (résultat d'une ancienne version, paquet HP sans numéro) : ligne d'information dans la même liste
            $v = Add-KV $dst $(if ($x.Category) { $x.Category } else { 'Mise à jour' }) $x.Title
            $v.ToolTip = $tip
            $v.Parent.Parent.Margin = New-Thickness 0 0 0 0
        }
    }
    Add-FoldMore $p $more $items.Count 'Oem'
    if ($sel.Count) { $InfoUI.OemInstBtn.Visibility = 'Visible' }
    Update-OemInstallButton
}
