# Logiciels : carte compacte en Maintenance (sous Espace disque) qui ouvre une fenêtre d'inventaire. Inventaire et mises à jour
# par winget (module Microsoft.WinGet.Client, installés au besoin) ; une mise à jour n'est
# proposée que si la version disponible est réellement supérieure. Exclusions mémorisées par logiciel.
# comparaison de versions par segments numériques (1.2 = 1.2.0.0) ; -1 / 0 / 1
# bibliothèque chargée dans l'interface (fin de tâche, suivi des installeurs) et ajoutée en tête du script de recherche
# (Start-SoftSearch), comme $PluralLib. Avant : seulement dans $SoftScript, absente du fil de l'interface, d'où l'échec de
# la fin de tâche (mise à jour réussie toujours proposée dans la carte Logiciels)
$VerLib = @'
function Compare-Ver([string]$A, [string]$B) {
    $x = @([regex]::Matches($A, '\d+') | ForEach-Object { [decimal]$_.Value }); $y = @([regex]::Matches($B, '\d+') | ForEach-Object { [decimal]$_.Value })
    if (-not $x.Count -or -not $y.Count) { return [math]::Sign([string]::Compare($A, $B, $true)) }
    for ($i = 0; $i -lt [math]::Max($x.Count, $y.Count); $i++) {
        # noms distincts de $A / $B : les variables PowerShell ne sont pas sensibles à la casse
        $va = $(if ($i -lt $x.Count) { $x[$i] } else { 0 }); $vb = $(if ($i -lt $y.Count) { $y[$i] } else { 0 })
        if ($va -gt $vb) { return 1 }; if ($va -lt $vb) { return -1 }
    }
    0
}
'@
. ([scriptblock]::Create($VerLib))
$SoftScript = @'
$ProgressPreference = 'SilentlyContinue'
# un des chemins est sur un lecteur ou un partage absent en ce moment (disque externe débranché, lecteur réseau) : impossible
# de savoir si le logiciel a disparu, son entrée n'est jamais dite orpheline (avant : proposée à la suppression)
function Test-DriveAway([string[]]$Path) {
    foreach ($p in $Path) { if ("$p" -match '^([A-Za-z]:)' -or "$p" -match '^(\\\\[^\\]+\\[^\\]+)') { if (-not (Test-Path -LiteralPath ($Matches[1] + '\'))) { return $true } } }
    $false
}
# lignes à ajouter pour les applications préinstallées de l'utilisateur ciblé (H-09) : paquets du catalogue ($Catalog : nom du
# paquet -> libellé), non retirables exclus, absents de la liste winget (même nom de famille, ou même nom de paquet en Id)
function Get-SoftUserAppxRow($Pkgs, $Apps, $Catalog) {
    $have = @{}
    foreach ($a in @($Apps)) { if (-not $a) { continue }; foreach ($v in "$($a.Pfn)", "$($a.Id)", "$($a.LocalId)") { $n = (($v -replace '^MSIX\\', '') -split '_')[0]; if ($n) { $have[$n] = 1 } } }
    $seen = @{}
    @(foreach ($p in @($Pkgs)) {
        $n = "$($p.Name)"
        if (-not $n -or -not $Catalog.ContainsKey($n) -or $have.ContainsKey($n) -or $seen.ContainsKey($n) -or $p.NonRemovable -or "$($p.SignatureKind)" -eq 'System') { continue }
        $seen[$n] = 1
        @{ LocalId = "MSIX\$($p.PackageFullName)"; Name = "$($Catalog[$n])"; Id = "MSIX\$($p.PackageFullName)"; Src = 'store'; SrcLabel = 'Microsoft Store'; From = "$($p.Version)"; To = $null; Unknown = $false; Pfn = "$($p.PackageFamilyName)"; Match = $false; ForUser = $true }
    })
}
# « winget list » lu en tableau (colonnes repérées par la ligne d'en-tête au-dessus des tirets, en-têtes anglais ou
# français) ; objets aux mêmes propriétés que Get-WinGetPackage (Id, Name, InstalledVersion, AvailableVersions,
# IsUpdateAvailable, Source)
# sortie lue par Diagnostics.Process en UTF-8 (avant : [Console]::OutputEncoding changé pour tout le processus pendant la
# commande, sortie des autres tâches mal décodée au même moment) ; code de retour non nécessaire : tableau vide = échec
function Get-WgCliList([string]$Wg) {
    $psi = [Diagnostics.ProcessStartInfo]::new($Wg, 'list --accept-source-agreements --disable-interactivity'); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $p = [Diagnostics.Process]::Start($psi)
    # lecture asynchrone, annulation et délai de 180 s : winget bloqué (proxy, source) laissait la recherche « en cours » sans
    # fin (appel .NET non interrompu par l'arrêt du runspace) et toute nouvelle recherche refusée
    $txt = ''
    try {
        $rd = $p.StandardOutput.ReadToEndAsync(); $sw = [Diagnostics.Stopwatch]::StartNew()
        while (-not $p.WaitForExit(500)) {
            if ($Sync.WgCancel -or $sw.Elapsed.TotalSeconds -ge 180) { try { $p.Kill() } catch { $null = $_ }; break }
        }
        if ($rd.Wait(5000)) { $txt = $rd.Result }
    } finally { $p.Dispose() }
    ConvertFrom-WgTable @($txt -split "`n" | ForEach-Object { ("$_".TrimEnd("`r") -split "`r")[-1] })
}
# tableau de « winget list » (lignes de texte) en objets. Colonne tronquée par winget (points de suspension finaux, console trop étroite) :
# identifiant inutilisable (désinstallation, Store, entrée de désinstallation introuvables avec un identifiant coupé) ;
# Truncated posé, ligne traitée comme « non gérée »
function ConvertFrom-WgTable([string[]]$Lines) {
    $lines = @($Lines)
    $d = -1; for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{10,}\s*$') { $d = $i; break } }
    if ($d -lt 1) { return @() }
    $h = $lines[$d - 1]; $cols = @([regex]::Matches($h, '\S+') | ForEach-Object { @{ N = $_.Value; P = $_.Index } })
    if ($cols.Count -lt 3) { return @() }
    $cut = { param($L, $k) $st = $cols[$k].P; if ($st -ge $L.Length) { return '' }; $en = $(if ($k + 1 -lt $cols.Count) { [math]::Min($L.Length, $cols[$k + 1].P) } else { $L.Length }); $L.Substring($st, $en - $st).Trim() }
    $iAv = -1; $iSrc = -1; for ($k = 3; $k -lt $cols.Count; $k++) { if ($cols[$k].N -match '^(Available|Disponible)$') { $iAv = $k } elseif ($cols[$k].N -match '^Source$') { $iSrc = $k } }
    @(for ($i = $d + 1; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]; if ($l.Length -lt $cols[2].P -or $l -match '^\d+ (upgrades|mises)') { continue }
        $av = $(if ($iAv -ge 0) { & $cut $l $iAv } else { '' })
        $id = & $cut $l 1; $cutId = $id.EndsWith([string][char]0x2026)
        [pscustomobject]@{ Name = (& $cut $l 0) -replace ('{0}$' -f [char]0x2026), ''; Id = $id; Truncated = $cutId; InstalledVersion = & $cut $l 2; AvailableVersions = @($(if ($av) { $av })); IsUpdateAvailable = [bool]$av; Source = $(if ($cutId) { '' } elseif ($iSrc -ge 0) { & $cut $l $iSrc } else { $(if ($av) { 'winget' } else { '' }) }) }
    })
}
function Get-NormName([string]$N) { ($N.ToLower() -replace '[^a-z0-9]', '') }
# nom sans version, architecture ni édition (« 7-Zip 23.01 (x64) » -> « 7-Zip ») pour la recherche dans le catalogue
function Get-BaseName([string]$N) {
    $t = $N -replace '\((x64|x86|amd64|arm64|64[- ]?bits?|32[- ]?bits?)[^)]*\)', '' -replace '\b(x64|x86|amd64|arm64|64[- ]?bit|32[- ]?bit)\b', ''
    $t = $t -replace '\s+v?\d+([._]\d+)+\S*.*$', '' -replace '\s+\(\s*\)', '' -replace '\s+-\s+[\p{L}]{2,}(-[\p{L}]{2,})?$', '' -replace '\s+(release|version)$', '' -replace '[\s\-_,]+$', ''
    $t.Trim()
}
$r = @{ Apps = @(); Error = $null; Stamp = $null; Installed = @(); WingetVer = $null }; $cli = $false
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # module chargé directement (avant : Get-Module -ListAvailable à chaque inventaire, parcours de tous les dossiers de
    # modules) ; installé seulement s'il est réellement absent (présent mais refusé : erreur d'origine)
    try { Import-Module Microsoft.WinGet.Client -ErrorAction Stop }
    catch {
        if (Get-Module -ListAvailable -Name Microsoft.WinGet.Client) { throw }
        $Sync.WgStatus = 'installation du module PowerShell Microsoft.WinGet.Client'
        # fournisseur NuGet installé puis chargé dans la session : sans Import-PackageProvider, PowerShellGet 1.0 (Windows
        # PowerShell 5.1) ne le voit pas et demande une confirmation impossible ici (« ShouldContinue », poste neuf)
        if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge [version]'2.8.5.201' })) { Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers -ErrorAction Stop | Out-Null }
        try { Import-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ErrorAction Stop | Out-Null } catch { $r.NuGetNote = "$($_.Exception.Message)" }
        Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Scope AllUsers -Force -AllowClobber -ErrorAction Stop
        $r.Installed += 'module Microsoft.WinGet.Client'
        Import-Module Microsoft.WinGet.Client -ErrorAction Stop
    }
    $wg = Find-Winget
    if (-not $wg) {
        $Sync.WgStatus = 'enregistrement de winget'
        try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch { Write-Ignored 'Enregistrement de winget' $_ }
        $wg = Find-Winget
    }
    if (-not $wg) {
        $Sync.WgStatus = 'installation de winget'
        Repair-WinGetPackageManager -AllUsers -ErrorAction Stop | Out-Null
        $wg = Find-Winget
        if (-not $wg) { throw 'winget toujours introuvable après installation.' }
        $r.Installed += 'winget'
    }
    try { $r.WingetVer = "$(& $wg --version 2>$null | Select-Object -First 1)".Trim() } catch {}
    $Sync.WgStatus = 'inventaire des logiciels (winget)'
    $apps = [Collections.ArrayList]::new()
    # « Failed to create instance: -2147023174 » (0x800706BA, serveur RPC indisponible) : le module ne joint pas le service
    # de winget (Programme d'installation d'application absent, abîmé ou trop ancien) ; réparation automatique
    # (Repair-WinGetPackageManager -Latest, recommandé par Microsoft) puis un nouvel essai, sinon message explicite
    $pkList = $null
    try { $pkList = @(Get-WinGetPackage -ErrorAction Stop) }
    catch {
        # « An error occurred while connecting to the catalog » : une source de winget injoignable (msstore le plus souvent :
        # filtrage web, proxy, accord de source jamais accepté) ou index de la source winget abîmé. Dans l'ordre : catalogue
        # winget seul (sans Microsoft Store), puis réinitialisation des sources (winget source reset --force) et nouvel essai
        if ("$($_.Exception.Message)" -match 'connecting to the catalog|0x8A15000F|0x8A150044') {
            $Sync.WgStatus = 'catalogue Microsoft Store injoignable : inventaire par le catalogue winget seul'
            try { $pkList = @(Get-WinGetPackage -Source winget -ErrorAction Stop); $r.Installed += 'catalogue Microsoft Store injoignable, ignoré' }
            catch {
                $Sync.WgStatus = 'réinitialisation des sources de winget'
                try { & $wg source reset --force --disable-interactivity 2>&1 | Out-Null; & $wg source update --disable-interactivity 2>&1 | Out-Null; $r.Installed += 'sources de winget réinitialisées' } catch { $null = $_ }
                try { $pkList = @(Get-WinGetPackage -ErrorAction Stop) }
                catch {
                    try { $pkList = @(Get-WinGetPackage -Source winget -ErrorAction Stop) }
                    catch {
                        # module refusé mais winget en ligne de commande fonctionnel (constaté : le module passe par le service
                        # COM de winget, la commande non) : liste lue dans le tableau de « winget list »
                        $Sync.WgStatus = 'inventaire par winget en ligne de commande'
                        $pkList = @(Get-WgCliList $wg); $cli = $true
                        if (-not $pkList.Count) { throw 'catalogues winget injoignables depuis ce poste (même après réinitialisation des sources) : vérifier l''accès à cdn.winget.microsoft.com et storeedgefd.dsx.mp.microsoft.com (proxy, filtrage web, pare-feu), puis relancer la recherche.' }
                        $r.Installed += 'inventaire par winget en ligne de commande (module PowerShell refusé)'
                    }
                }
            }
        }
        elseif ("$($_.Exception.Message)" -notmatch '2147023174|800706BA|create instance') { throw }
        else {
                    $Sync.WgStatus = 'réparation de winget (service indisponible)'
        try { Repair-WinGetPackageManager -Latest -Force -ErrorAction Stop | Out-Null; $r.Installed += 'réparation de winget' } catch { $null = $_ }
        try { $pkList = @(Get-WinGetPackage -ErrorAction Stop) }
        catch { throw 'le service winget ne répond pas (0x800706BA) malgré une réparation automatique : mettre à jour « Programme d''installation d''application » (App Installer) dans le Microsoft Store, puis relancer la recherche.' }
        }
    }
    foreach ($pk in $pkList) {
        $from = "$($pk.InstalledVersion)"; $to = $null; $unk = $false; $last = "$(@($pk.AvailableVersions)[0])"
        $src = "$($pk.Source)"
        if ($from -match '^(Unknown|Inconnu)') {
            # version installée illisible : dernière version affichée, mise à jour proposée seulement à la demande (réinstallation)
            $unk = $true; $from = 'inconnue'; if ($last) { $to = $last }
        } elseif ($pk.IsUpdateAvailable) { $to = $last; if (-not $to -or (Compare-Ver $to $from) -le 0) { $to = $null } }
        # paquet MSIX que winget n'a pas rattaché à un catalogue (« MSIX\<nom complet du paquet> ») : application du Microsoft
        # Store reconnue par son nom de famille de paquet (nom_éditeur), indépendant de la langue du nom affiché
        $pfn = $null
        if (-not $src -and "$($pk.Id)" -like 'MSIX\*') {
            $pp = "$($pk.Id)".Substring(5) -split '_'
            if ($pp.Count -ge 5) { $pfn = '{0}_{1}' -f $pp[0], $pp[-1] }
        }
        # identifiant tronqué (repli en ligne de commande) : gardé pour l'affichage, jamais passé à winget
        [void]$apps.Add(@{ LocalId = $(if ($pk.Truncated) { '' } else { "$($pk.Id)" }); Truncated = [bool]$pk.Truncated; Name = "$($pk.Name)"; Id = "$($pk.Id)"; Src = $(if ($src) { 'winget' } elseif ($pfn) { 'store' } else { '' }); SrcLabel = $(if ($src -eq 'msstore' -or $pfn) { 'Microsoft Store' } elseif ($src) { 'winget' } else { 'non géré' }); From = $from; To = $to; Unknown = $unk; Pfn = $pfn; Match = $false })
    }
    # logiciels que winget n'a pas rattachés à son catalogue (« non géré ») : recherche par nom normalisé dans le catalogue winget,
    # retenue seulement si un seul paquet correspond exactement ; mise à jour ensuite par « winget install » de ce paquet
    # simple lecture (onglet Mes applications sans inventaire) : ni correspondance avec le catalogue ni Microsoft Store
    # repli en ligne de commande ($cli) : module refusé, chaque Find-WinGetPackage échouerait aussi (après le délai réseau)
    $todo = @($apps | Where-Object { -not $cli -and -not $Sync.WgListOnly -and -not $_.Src -and $_.From -and $_.From -ne 'inconnue' -and $_.Name -and $_.Name -notmatch '\bKB\d{6,}' })
    $n = 0
    foreach ($a in $todo) {
        if ($Sync.WgCancel) { break }
        $n++; $Sync.WgStatus = 'correspondance avec le catalogue winget ({0}/{1})' -f $n, $todo.Count
        $base = Get-BaseName $a.Name; $nb = Get-NormName $base
        if ($nb.Length -lt 3 -or $a.Name -match '^(Microsoft Visual C\+\+|Microsoft \.NET|Windows SDK|Microsoft Update Health|Update for )') { continue }
        # 1) nom exact (insensible à la casse) : « Git » ne ramène plus GitHub Desktop, Git LFS... qui repoussaient Git.Git
        #    hors des 15 premiers résultats ; 2) à défaut, nom contenant le texte (40 résultats au plus)
        $cands = @(); try { $cands = @(Find-WinGetPackage -Name $base -Source winget -MatchOption EqualsCaseInsensitive -ErrorAction Stop) } catch {}
        if (-not $cands.Count) { try { $cands = @(Find-WinGetPackage -Name $base -Source winget -Count 40 -ErrorAction Stop) } catch {} }
        $hit = @($cands | Where-Object { (Get-NormName (Get-BaseName "$($_.Name)")) -eq $nb })
        # plusieurs paquets du même nom : celui dont l'identifiant se termine par ce nom (Git.Git, Kitware.CMake)
        # sinon celui dont le dernier segment de l'identifiant termine le nom (Mozilla.Firefox pour « Mozilla Firefox »,
        # face à Mozilla.Firefox.fr, .de...), puis sa déclinaison de langue si le nom installé en porte une (« (x64 fr) »)
        if ($hit.Count -gt 1) {
            $all = $hit
            $hit = @($all | Where-Object { (Get-NormName ("$($_.Id)" -split '\.')[-1]) -eq $nb })
            if (-not $hit.Count) {
                $hit = @($all | Where-Object { $s = Get-NormName ("$($_.Id)" -split '\.')[-1]; $s.Length -ge 3 -and $nb.EndsWith($s) })
                if ($hit.Count -eq 1 -and $a.Name -match '\((?:[^)]*\s)?([a-z]{2}(?:-[A-Za-z]{2})?)\)\s*$') {
                    $lid = "$($hit[0].Id).$($Matches[1])"; $loc = @($all | Where-Object { "$($_.Id)" -ieq $lid })
                    if ($loc.Count -eq 1) { $hit = $loc }
                }
            }
        }
        if ($hit.Count -ne 1) { continue }
        $m = $hit[0]; $lv = "$($m.Version)"
        # paquet déjà rattaché par winget lui-même (entrée d'installation en double, ancienne trace) : la correspondance est écartée
        if (@($apps | Where-Object { -not $_.Match -and $_.Src -and $_.Id -eq "$($m.Id)" }).Count) { $a.Drop = $true; continue }
        # deux entrées rattachées au même paquet : seule la version installée la plus récente est gardée
        $prev = @($apps | Where-Object { $_.Match -and $_.Id -eq "$($m.Id)" -and -not $_.Drop } | Select-Object -First 1)
        if ($prev.Count) { if ((Compare-Ver $a.From $prev[0].From) -gt 0) { $prev[0].Drop = $true } else { $a.Drop = $true; continue } }
        $a.Id = "$($m.Id)"; $a.Src = 'winget'; $a.SrcLabel = 'winget (correspondance)'; $a.Match = $true
        if ($lv -and (Compare-Ver $lv $a.From) -gt 0) { $a.To = $lv }
    }
    # entrées de désinstallation orphelines (« ARP\Machine|User\X64|X86\<clé> ») : logiciel disparu dont l'entrée est restée
    # dans le registre. Orpheline si le désinstalleur déclaré (hors msiexec) est absent et que le dossier d'installation
    # déclaré, s'il y en a un, n'existe plus ; MSI : seulement si son dossier d'installation déclaré n'existe plus.
    foreach ($a in @($apps | Where-Object { "$($_.LocalId)" -like 'ARP\*' })) {
        try {
            $pp = "$($a.LocalId)" -split '\\', 4
            if ($pp.Count -lt 4) { continue }
            $hive = $(if ($pp[1] -eq 'User') { [Microsoft.Win32.Registry]::CurrentUser } else { [Microsoft.Win32.Registry]::LocalMachine })
            $sub = $(if ($pp[2] -eq 'X86' -and $pp[1] -ne 'User') { 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\' } else { 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\' }) + $pp[3]
            $k = $hive.OpenSubKey($sub); if (-not $k) { continue }
            try { $us = "$($k.GetValue('UninstallString'))"; $loc = "$($k.GetValue('InstallLocation'))".Trim().Trim('"') } finally { $k.Close() }
            $exe = $(if ($us -match '^\s*"([^"]+)"') { $Matches[1] } elseif ($us -match '^\s*(\S+\.exe)') { $Matches[1] } else { '' })
            $exe = [Environment]::ExpandEnvironmentVariables($exe); $loc = [Environment]::ExpandEnvironmentVariables($loc)
            if (Test-DriveAway @($exe, $loc)) { continue }
            $locGone = $loc -and -not (Test-Path -LiteralPath $loc)
            $orphan = $(if ($us -match '(?i)msiexec') { $locGone } elseif ($exe) { -not (Test-Path -LiteralPath $exe) -and ($locGone -or -not $loc) } else { $locGone })
            if ($orphan) { $a.Orphan = $true; $a.RegKey = '{0}\{1}' -f $(if ($pp[1] -eq 'User') { 'HKCU' } else { 'HKLM' }), $sub }
        } catch { Write-Ignored 'Entrées de désinstallation (contrôle des restes)' $_ }
    }
    # applications du Microsoft Store que winget ne suit pas : mises à jour demandées au Store lui-même
    # (AppInstallManager.SearchForAllUpdatesAsync, options sans téléchargement ni installation automatiques, Windows 10 1809
    # et plus). Le Store ne donne pas le numéro de la nouvelle version : catalogue en ligne interrogé ensuite, à défaut
    # « nouvelle version » ; numéro réel relu après installation.
    $stApps = @($apps | Where-Object { -not $Sync.WgListOnly -and $_.Src -eq 'store' -and -not $_.Drop })
    # Store muet à la recherche précédente (délai dépassé, erreur) : pas de nouvel essai pendant 6 h (avant : 2 min d'attente
    # non annulable à chaque recherche)
    $storeSkip = $false; try { $storeSkip = $Sync.StoreFailAt -and ([DateTime]::Now - [DateTime]$Sync.StoreFailAt).TotalHours -lt 6 } catch { $null = $_ }
    if ($stApps.Count -and $storeSkip) { $r.StoreSkipped = $true }
    if ($stApps.Count -and -not $Sync.WgCancel -and -not $storeSkip) {
        $Sync.WgStatus = 'recherche des mises à jour du Microsoft Store'
        try {
            [void][Reflection.Assembly]::LoadWithPartialName('System.Runtime.WindowsRuntime')
            $mt = [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager, Windows.ApplicationModel.Store.Preview.InstallControl, ContentType = WindowsRuntime]
            $ot = [Windows.ApplicationModel.Store.Preview.InstallControl.AppUpdateOptions, Windows.ApplicationModel.Store.Preview.InstallControl, ContentType = WindowsRuntime]
            $itT = [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem, Windows.ApplicationModel.Store.Preview.InstallControl, ContentType = WindowsRuntime]
            $lt = [Collections.Generic.IReadOnlyList`1].MakeGenericType($itT)
            # AsTask avec jeton d'annulation : opération WinRT arrêtée dans le service à l'annulation ou au délai dépassé
            $cts = [Threading.CancellationTokenSource]::new()
            $asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' -and $_.GetParameters()[1].ParameterType -eq [Threading.CancellationToken] })[0]
            $tok = $true
            if (-not $asTask) { $tok = $false; $asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0] }
            $asTask = $asTask.MakeGenericMethod($lt)
            $mgr = [Activator]::CreateInstance($mt); $opt = [Activator]::CreateInstance($ot)
            $opt.AutomaticallyDownloadAndInstallUpdateIfFound = $false; $opt.AllowForcedAppRestart = $false
            $op = $mgr.SearchForAllUpdatesAsync('', 'Oliv_Maintenance', $opt)
            $t = $(if ($tok) { $asTask.Invoke($null, @($op, $cts.Token)) } else { $asTask.Invoke($null, @($op)) })
            # attente par pas de 500 ms : « Annuler la recherche » pris en compte, 45 s au plus (avant : Wait de 2 min d'un bloc)
            $sw = [Diagnostics.Stopwatch]::StartNew()
            while (-not $t.Wait(500)) {
                if ($Sync.WgCancel -or $sw.Elapsed.TotalSeconds -ge 45) { try { $cts.Cancel() } catch { $null = $_ }; break }
            }
            if ("$($t.Status)" -ne 'RanToCompletion') {
                if ($Sync.WgCancel) { throw 'recherche annulée' }
                $Sync.StoreFailAt = [DateTime]::Now; throw 'pas de réponse du Store en 45 s, nouvel essai dans 6 h'
            }
            $Sync.StoreFailAt = $null
            $found = @{}; foreach ($it in @($t.Result)) { if ($it) { $found["$($it.PackageFamilyName)"] = "$($it.ProductId)" } }
            foreach ($a in $stApps) { if ($found.ContainsKey("$($a.Pfn)")) { $a.To = 'non publiée'; $a.StoreId = $found["$($a.Pfn)"] } }
            # numéro de version : catalogue en ligne du Store (displaycatalog, non documenté, recherche par nom de famille de
            # paquet), plus haute version des paquets publiés, retenue seulement si elle dépasse la version installée.
            # Mise à jour réservée à certains postes (version constructeur, déploiement progressif) : absente du catalogue
            # public, le libellé « nouvelle version » est gardé.
            $Sync.WgStatus = 'versions disponibles (catalogue du Microsoft Store)'; $r.StoreNotes = @()
            foreach ($a in @($stApps | Where-Object { $_.To })) {
                if ($Sync.WgCancel) { break }
                # 2 recherches : par nom de famille de paquet, puis par identifiant de produit renvoyé par le Store (produit
                # publié sous un autre nom de famille, ou plusieurs produits pour la même application) ; paquets de la même
                # application seulement (nom avant le 1er « _ »)
                $nm = ("$($a.Pfn)" -split '_')[0]; $best = $null
                foreach ($u in @(
                    ('https://displaycatalog.mp.microsoft.com/v7.0/products/lookup?alternateId=PackageFamilyName&value={0}&market=FR&languages=fr-FR&fieldsTemplate=Details' -f [uri]::EscapeDataString("$($a.Pfn)")),
                    $(if ($a.StoreId) { 'https://displaycatalog.mp.microsoft.com/v7.0/products?bigIds={0}&market=FR&languages=fr-FR&fieldsTemplate=Details' -f [uri]::EscapeDataString("$($a.StoreId)") }))) {
                    if (-not $u -or ($best -and (Compare-Ver $best $a.From) -gt 0)) { continue }
                    try {
                        $cat = Invoke-RestMethod -Uri $u -TimeoutSec 8 -UseBasicParsing -ErrorAction Stop
                        foreach ($pk in @($cat.Products.DisplaySkuAvailabilities.Sku.Properties.Packages)) {
                            $pp = "$($pk.PackageFullName)" -split '_'
                            if ($pp[0] -ne $nm) { continue }
                            $v = $pp[1]
                            if ($v -match '^\d+(\.\d+){1,3}$' -and (-not $best -or (Compare-Ver $v $best) -gt 0)) { $best = $v }
                        }
                    } catch { Write-Ignored 'Microsoft Store (catalogue des versions)' $_ }
                }
                if ($best -and (Compare-Ver $best $a.From) -gt 0) { $a.To = $best }
                # catalogue à la même version que celle installée : le Store signale en fait la mise à jour d'un composant ou
                # d'une dépendance (extensions d'image, frameworks), pas de l'application ; pas proposée (avant : « mise à jour »
                # affichée en permanence, sans nouvelle version à installer)
                elseif ($best -and (Compare-Ver $best $a.From) -eq 0) { $a.To = $null; $a.StoreId = $null }
                else {
                    # mise à jour proposée par le Store à ce poste, absente du catalogue public (déploiement progressif, version
                    # constructeur, composant de l'application) : rien d'inventé, détail dans le journal
                    $r.StoreNotes += '{0} : mise à jour proposée par le Store, version non publiée dans le catalogue (catalogue : {1}, installée : {2}).' -f $a.Name, $(if ($best) { $best } else { 'aucune version' }), $a.From
                }
            }
            $r.StoreUpd = @($stApps | Where-Object { $_.To }).Count
        } catch {
            $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; $r.StoreError = $e.Message
            if (-not $Sync.WgCancel) { $Sync.StoreFailAt = [DateTime]::Now }
        }
    }
    # un même identifiant winget pour 2 entrées de Windows : une seule ligne, celle qui a une mise à jour (avant : ligne perdue)
    $byId = @{}
    foreach ($a in @($apps | Where-Object { $_ -and -not $_.Drop -and $_.Id })) {
        $k = '{0}|{1}' -f $a.Src, $a.Id; $o = $byId[$k]
        if (-not $o) { $byId[$k] = $a } elseif ($a.To -and -not $o.To) { $o.Drop = $true; $byId[$k] = $a } else { $a.Drop = $true }
    }
    $r.Apps = @($apps | Where-Object { -not $_.Drop } | Sort-Object { $_.Name })
    # entrées écartées (doublons d'un paquet déjà géré) : mémorisées pour que l'actualisation de la liste ne les fasse pas réapparaître
    $r.Dropped = @($apps | Where-Object { $_.Drop } | ForEach-Object { "$($_.LocalId)" })
    # noms des paquets Appx réellement installés (tous les comptes) : une application n'est dite « préinstallée par Windows »
    # (Get-SoftAppx) sur la foi d'un identifiant winget que si le paquet Appx de ce nom existe. $null = liste inconnue
    # simple lecture de la liste : noms repris de l'inventaire précédent s'ils ont moins d'1 h (Get-AppxPackage -AllUsers
    # complet : plusieurs secondes de processeur à chaque actualisation de Mes applications)
    $pv = $Sync.WgPrev; $pAt = $null
    if ($Sync.WgListOnly -and $pv -and $null -ne $pv.Appx -and $pv.AppxAt) { try { $pAt = [DateTime]$pv.AppxAt } catch { $pAt = $null } }
    if ($pAt -and ([DateTime]::Now - $pAt).TotalHours -lt 1) { $r.Appx = @($pv.Appx); $r.AppxAt = "$($pv.AppxAt)" }
    else { try { $r.Appx = @(Get-AppxPackage -AllUsers -ErrorAction Stop | ForEach-Object { "$($_.Name)" } | Sort-Object -Unique); $r.AppxAt = [DateTime]::Now.ToString('o') } catch { $r.Appx = $null } }
    # revue 1.20.16, H-09 : application lancée avec un autre compte administrateur que l'utilisateur de la session. winget
    # n'inventorie que les applications MSIX du compte administrateur : les applications préinstallées (liste $AppxCatalog)
    # présentes seulement chez l'utilisateur manquaient au filtre Bloatwares. Complétées par Get-AppxPackage -User.
    if ($Sync.WgUser -and $Sync.WgUser.Other -and -not $Sync.WgCancel) {
        try {
            $up = @(Get-AppxPackage -User $Sync.WgUser.Sid -ErrorAction Stop)
            $add = @(Get-SoftUserAppxRow $up @($r.Apps) $Sync.WgUser.Catalog)
            if ($add.Count) { $r.Apps = @(@($r.Apps) + $add | Sort-Object { $_.Name }) }
            $r.InvUser = $Sync.WgUser.Name
        } catch { Write-Ignored 'Applications préinstallées de l''utilisateur de la session' $_ }
    }
    $r.SearchStamp = $(if ($Sync.WgListOnly) { $null } else { [DateTime]::Now.ToString('o') })
    # simple lecture (Mes applications) avec un inventaire précédent : liste installée actualisée, informations de la dernière
    # recherche complète conservées pour les logiciels toujours présents (rattachement au catalogue, mise à jour Store / winget
    # disponible si toujours supérieure à la version installée) ; logiciels désinstallés entre-temps retirés
    $prev = $Sync.WgPrev
    if ($Sync.WgListOnly -and $prev -and -not $prev.Error -and @($prev.Apps).Count) {
        $old = @{}; foreach ($o in @($prev.Apps)) { if ($o -and $o.LocalId) { $old["$($o.LocalId)"] = $o } }
        $drop = @{}; foreach ($d in @($prev.Dropped)) { if ($d) { $drop["$d"] = 1 } }
        # logiciels retirés depuis moins de 10 min seulement (lecture commencée pendant la désinstallation) ; avant : pour
        # toute la session, un logiciel désinstallé puis réinstallé restait absent de la liste
        $gone = @{}; if ($Sync.SoftGone) { foreach ($gk in @($Sync.SoftGone.Keys)) { if (([DateTime]::Now - [DateTime]$Sync.SoftGone[$gk]).TotalMinutes -lt 10) { $gone[$gk] = 1 } } }        $keep = [Collections.ArrayList]::new()
        foreach ($n in @($r.Apps)) {
            $lid = "$($n.LocalId)"
            if ($drop.ContainsKey($lid)) { continue }
            $o = $old[$lid]
            if ($o) {
                if ($o.Match) { $n.Id = "$($o.Id)"; $n.Src = "$($o.Src)"; $n.SrcLabel = "$($o.SrcLabel)"; $n.Match = $true }
                # winget vient de répondre pour ce logiciel (à jour) : sa réponse fait foi, ancienne mise à jour pas remise. Reprise
                # seulement pour ce que la simple lecture ne cherche pas (Microsoft Store, rattachement par le nom)
                if (-not $n.To -and $o.To -and ($n.Match -or "$($n.Src)" -ne 'winget') -and ("$($o.To)" -eq 'non publiée' -or (Compare-Ver "$($o.To)" "$($n.From)") -gt 0)) { $n.To = "$($o.To)"; if ($o.StoreId) { $n.StoreId = "$($o.StoreId)" } }
            }
            if ($gone -and ($gone.ContainsKey("$($n.Id)") -or $gone.ContainsKey($lid))) { continue }
            [void]$keep.Add($n)
        }
        $r.Apps = @($keep); $r.Dropped = @($prev.Dropped); $r.SearchStamp = $(if ($prev.SearchStamp) { "$($prev.SearchStamp)" } elseif ($prev.Stamp) { ([DateTime]$prev.Stamp).ToString('o') } else { $null })
        $r.ListMerge = $true
        foreach ($k in 'StoreUpd', 'StoreNotes') { if ($null -ne $prev.$k) { $r[$k] = $prev.$k } }
    }
    # mise à jour installée qui attend la réouverture du logiciel : repère gardé tant que la version n'a pas changé
    if ($prev -and -not $prev.Error) {
        $w = @{}; foreach ($o in @($prev.Apps)) { if ($o -and $o.Wait) { $w['{0}|{1}' -f $o.Src, $o.Id] = $o } }
        if ($w.Count) { foreach ($n in @($r.Apps)) { $o = $w['{0}|{1}' -f $n.Src, $n.Id]; if ($o -and "$($n.From)" -eq "$($o.From)" -and "$($n.To)" -eq "$($o.Wait)") { $n.Wait = "$($o.Wait)"; $n.WaitAt = "$($o.WaitAt)" } } }
    }
} catch {
    # message montré à l'utilisateur : nos propres messages (français) tels quels ; erreur technique d'un module (anglais,
    # souvent très longue) remplacée par l'étape en échec, détail complet gardé pour le fichier journal
    $r.ErrorDetail = "$($_.Exception.Message)"
    $r.Error = $(if ($r.ErrorDetail -match '[éèàêç]' -and $r.ErrorDetail.Length -le 200) { $r.ErrorDetail }
                 elseif ("$($Sync.WgStatus)" -like 'installation du module*') { 'module PowerShell de winget non installé (PowerShell Gallery ou fournisseur NuGet indisponible)' }
                 elseif ($Sync.WgStatus) { "échec à l'étape « $($Sync.WgStatus) »" } else { 'erreur inattendue' })
}
$r.Stamp = [DateTime]::Now
# inventaire sérialisé ici (ConvertTo-Json de ~130 tables : lent en 5.1, avant fait sur le fil d'interface), enregistré tel
# quel par Save-SoftInventory -Arrived à l'arrivée du résultat
$Sync.WgJson = $null
if (-not $Sync.WgCancel) {
    try { $o = @{} + $r; $o.Stamp = $r.Stamp.ToString('o'); $Sync.WgJson = @{ Ticks = $r.Stamp.Ticks; Text = (ConvertTo-Json -InputObject $o -Depth 4) } } catch { $Sync.WgJson = $null }
    # simple lecture ratée : liste précédente gardée (avant : remplacée par l'erreur, mises à jour comprises)
    if ($Sync.WgListOnly -and $r.Error -and $Sync.WgPrev -and -not $Sync.WgPrev.Error) { Write-Ignored 'Actualisation de la liste des logiciels' $r.ErrorDetail }
    else { $Sync.WgResult = $r }
}
$Sync.WgRunning = $false
'@
$SoftUI = @{ Filter = 'Upd' }
$SoftFile = Join-Path (Get-LogPath 'Etat') 'logiciels.json'
# inventaire enregistré (logiciels.json, écriture atomique) : $Sync.WgResult est une table après une recherche, un objet
# relu du fichier sinon. « @{} + objet » échouait sur ce dernier : après une mise à jour, une désinstallation ou le retrait
# d'une entrée lancés depuis la liste en cache, le fichier n'était plus réécrit et les logiciels réapparaissaient.
# -Arrived : résultat tel qu'arrivé de la tâche, texte JSON déjà produit en arrière-plan ($Sync.WgJson, même horodatage) ;
# sinon (inventaire modifié depuis : mise à jour, désinstallation, entrée retirée) sérialisé ici
function Save-SoftInventory([string]$What = 'Enregistrement de l''inventaire des logiciels', [switch]$Arrived) {
    $r = $Sync.WgResult; if (-not $r) { return }
    try {
        $j = $Sync.WgJson
        if ($Arrived -and $j -and $j.Text -and $r.Stamp -is [DateTime] -and [long]$j.Ticks -eq $r.Stamp.Ticks) { $txt = $j.Text }
        else {
            $o = ConvertTo-StateTable $r
            $o.Stamp = ([DateTime]$r.Stamp).ToString('o')
            $txt = ConvertTo-Json -InputObject $o -Depth 4
        }
        Write-FileAtomic $SoftFile $txt
    } catch { Write-Ignored $What $_ }
}
$SoftExclFile = Join-Path (Get-LogPath 'Etat') 'logiciels-exclus.json'
# fichier lu avec repli sur sa version précédente (.bak) et écrit de façon atomique (avant : Set-Content en place, un fichier
# tronqué par une coupure faisait perdre toutes les exclusions au lancement suivant). Aucun des deux lisible : exclusions
# vides pour cette session, fichier jamais réécrit ($SoftExclState.Ok faux), message au Journal à la première modification.
function Read-SoftExcl([string]$Path) {
    $st = Read-JsonState $Path 'Lecture des logiciels exclus'
    $h = @{}
    # tableau gardé dans une variable puis énuméré : sous Windows PowerShell 5.1, ConvertFrom-Json renvoie le tableau en un
    # seul objet. Clés fusionnées « A B » des anciennes versions : séparées de nouveau (« source|id »)
    $d = $st.Data
    foreach ($k in @($d)) { foreach ($k2 in @($k)) { foreach ($x in @("$k2" -split '\s+(?=[^\s|]+\|)')) { if ($x) { $h[$x] = $true } } } }
    @{ Ok = $st.Ok; Keys = $h }
}
$SoftExclState = Read-SoftExcl $SoftExclFile
$SoftExcl = $SoftExclState.Keys
function Save-SoftExcl {
    if (-not $SoftExclState.Ok) { Write-UiLog ('Logiciels exclus : fichier {0} illisible, laissé tel quel ; exclusion valable pour cette session seulement.' -f $SoftExclFile) 'WARN'; return }
    try { Write-FileAtomic $SoftExclFile (ConvertTo-Json -InputObject @($SoftExcl.Keys | Sort-Object)) } catch { Write-Ignored 'Enregistrement des logiciels exclus' $_ }
}
function Get-SoftKey($A) { '{0}|{1}' -f $A.Src, $A.Id }
$SoftHistFile = Join-Path (Get-LogPath 'Etat') 'logiciels-historique.jsonl'
# historique relu seulement s'il a changé (taille, date) : avant, tout le fichier était relu et analysé à chaque affichage
# de la fenêtre Logiciels ; lecture par paquets (Read-JsonLine)
$SoftHistCache = @{ Stamp = ''; Rows = @() }
function Get-SoftHistory {
    $fi = [IO.FileInfo]::new($SoftHistFile); if (-not $fi.Exists) { $SoftHistCache.Stamp = ''; return @() }
    $st = '{0}|{1}' -f $fi.Length, $fi.LastWriteTimeUtc.Ticks
    if ($SoftHistCache.Stamp -ne $st) {
        $SoftHistCache.Rows = @(Read-JsonLine $SoftHistFile 'Historique des logiciels : ligne illisible ignorée' | Sort-Object { [DateTime]$_.Date } -Descending)
        $SoftHistCache.Stamp = $st
    }
    $SoftHistCache.Rows
}
# mise à jour déjà installée, prise en compte à la réouverture du logiciel (Teams ouvert : « Redémarrez l'application pour
# terminer ») : la relancer ne change rien, donc ni comptée ni reproposée. Oubliée après 24 h ou un redémarrage du PC, ou si
# une version plus récente sort. $UpSec : secondes depuis le démarrage du PC
function Test-SoftWait($A, [double]$UpSec = ([Diagnostics.Stopwatch]::GetTimestamp() / [Diagnostics.Stopwatch]::Frequency)) {
    if (-not $A.Wait -or "$($A.To)" -ne "$($A.Wait)") { return $false }
    try { $s = ([DateTime]::Now - [DateTime]$A.WaitAt).TotalSeconds } catch { return $false }
    $s -ge 0 -and $s -lt [math]::Min([double]86400, $UpSec)
}
# repère posé sur une ligne de l'inventaire (table après une recherche, objet quand il est relu du fichier)
function Set-SoftWait($A) {
    foreach ($p in @(@('Wait', "$($A.To)"), @('WaitAt', [DateTime]::Now.ToString('o')))) {
        if ($A -is [Collections.IDictionary]) { $A[$p[0]] = $p[1] } else { $A | Add-Member -NotePropertyName $p[0] -NotePropertyValue $p[1] -Force }
    }
}
function Get-SoftUpdate {
    $r = $Sync.WgResult; if (-not $r -or $r.Error) { return @() }
    $own = @{}; foreach ($x in @($r.Apps)) { if ($x -and -not $x.Match -and $x.Src) { $own["$($x.Id)"] = 1 } }
    @($r.Apps | Where-Object { $_ -and $_.To -and $_.Src -and -not $_.Unknown -and -not ($_.Match -and $own.ContainsKey("$($_.Id)")) -and -not (Test-SoftWait $_) })
}
# date de la dernière recherche complète des mises à jour (une actualisation de la liste ne la change pas)
function Get-SoftSearchStamp($R) { $(if ($R.SearchStamp) { $R.SearchStamp } else { $R.Stamp }) }
# -NoView : vue redessinée par l'appelant (Set-SoftScope), pas ici (avant : vue complète refaite 2 fois de suite)
function Start-SoftSearch([switch]$ListOnly, [switch]$NoView) {
    Close-BgJob
    # recherche demandée pendant une simple lecture de la liste ou un arrêt en cours : lancée juste après (avant : clic perdu
    # sans rien dire, il fallait cliquer 2 ou 3 fois)
    if ($Sync.WgRunning -or $BgJobs.ContainsKey('Soft')) {
        if (-not $ListOnly -and ($Sync.WgListOnly -or $Sync.WgCancel)) { $SoftUI.SearchAfter = $true; Update-SoftStatus }
        return
    }
    if (-not $ListOnly) { $SoftUI.Done = $null; $SoftUI.SearchAfter = $false }
    $Sync.WgListOnly = [bool]$ListOnly; if (-not $ListOnly) { $SoftUI.Searched = $true }
    $Sync.WgPrev = $Sync.WgResult; if (-not $Sync.SoftGone) { $Sync.SoftGone = @{} }
    if ($ListOnly) { $SoftUI.ListRead = [DateTime]::Now }
    $Sync.WgCancel = $false; $Sync.WgRunning = $true; $Sync.WgStart = [DateTime]::Now; $Sync.WgStatus = 'préparation'
    # utilisateur de la session différent du compte qui exécute l'application (H-09) : ses applications préinstallées complétées
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $cat = @{}; foreach ($a in $AppxCatalog) { $cat["$($a.N)"] = "$($a.L)" }
    $Sync.WgUser = @{ Sid = $UserSid; Name = $UserName; Other = ($HkuSidOk -and $UserSid -and $UserSid -ne $me); Catalog = $cat }
    Write-UiLog $(if ($ListOnly -and $Sync.WgPrev) { 'Actualisation de la liste des applications installées (winget), liste enregistrée affichée en attendant.' } elseif ($ListOnly) { 'Lecture des applications installées (winget).' } else { 'Recherche des logiciels et de leurs mises à jour (winget).' })
    Start-BgJob 'Soft' ($VerLib + "`n" + $SoftScript)
    # recherche des mises à jour : analyse des logiciels hors winget et Microsoft Store lancée en même temps, sur la liste
    # déjà connue (logiciels nouveaux repris à la fin de la recherche, BgJobDone Soft)
    if (-not $ListOnly -and $Sync.WgPrev) { try { Start-SoftExtra } catch { Write-Ignored 'Analyse des logiciels hors winget' $_ } }
    Update-SoftCard; if (-not $NoView) { Update-SoftView }
}
function Stop-SoftSearch {
    $SoftUI.SearchAfter = $false
    if (-not $Sync.WgRunning -or $Sync.WgCancel) { return }
    $Sync.WgCancel = $true
    $j = $BgJobs['Soft']; if ($j) { try { [void]$j.PS.BeginStop($null, $null) } catch {} }
    Write-UiLog 'Recherche des logiciels annulée : dernier résultat conservé.' 'WARN'
    Add-SessionEvent 'Logiciels' 'Recherche des mises à jour des logiciels' 'annulée' 'warn'
    Update-SoftView
}
# résumé à recalculer : état changé (signature : inventaire, recherche en cours, exclusions) ou résumé affiché
function Get-SoftCardSig($R, [bool]$Running, $Excl) { '{0}|{1}|{2}' -f "$($R.Stamp)", $Running, (@($Excl.Keys | Sort-Object) -join ',') }
function Test-SoftCardDue([string]$Sig, [bool]$Shown) {
    if ($Sig -eq $SoftUI.CardSig -and -not $Shown) { return $false }
    $SoftUI.CardSig = $Sig
    $true
}
function Test-SoftCardShown { $Window.IsVisible -and $Window.WindowState -ne 'Minimized' -and ($Ui.PageMaint.Visibility -eq 'Visible' -or $Ui.PageApps.Visibility -eq 'Visible') }
# arrivée d'un inventaire (enregistrement, journal, vue) et libellé « Mettre à jour (N) » de l'onglet Applications
function Update-SoftCard {
    $r = $Sync.WgResult
    # nouveau résultat : enregistrement, journal, rafraîchissement de la fenêtre
    if (-not $Sync.WgRunning -and $r -and $r.Stamp -and "$($r.Stamp)" -ne "$($SoftUI.Shown)") {
        $SoftUI.Shown = $r.Stamp
        if ($SoftUI.Fresh) {
            Save-SoftInventory -Arrived
            if (-not $r.Error) { try { Update-SoftWaitState $r.Apps } catch { Write-Ignored 'Mises à jour à finir' $_ } }
            # actualisation de la liste (Mes applications) : enregistrée, sans nouveau bilan d'inventaire dans le journal
            if (-not $r.ListMerge) {
                $up = @(Get-SoftUpdate)
                $sum = $(if ($r.Error) { "Inventaire des logiciels impossible : $($r.Error)" } else { 'Inventaire des logiciels : {0} {1}, {2} {3}{4}.' -f @($r.Apps).Count, (Get-Plural @($r.Apps).Count 'logiciel' 'logiciels'), $up.Count, (Get-Plural $up.Count 'mise à jour disponible' 'mises à jour disponibles'), $(if (@($r.Installed).Count) { ' (installé au préalable : ' + (@($r.Installed) -join ', ') + ')' } else { '' }) })
                Write-UiLog $sum $(if ($r.Error) { 'WARN' } else { 'INFO' })
                if ($r.ErrorDetail) { Write-FileLog "Inventaire des logiciels, détail : $($r.ErrorDetail)" 'WARN' }
                # échec du Store : une ligne au Journal par session, les suivantes dans le fichier seulement
                if ($r.StoreError) {
                    $sm = "Microsoft Store : recherche des mises à jour impossible ($($r.StoreError))."
                    if ($SoftUI.StoreErrShown) { Write-FileLog $sm 'WARN' } else { $SoftUI.StoreErrShown = $true; Write-UiLog $sm 'WARN' }
                }
                elseif ($r.StoreSkipped) { Write-FileLog 'Microsoft Store : recherche des mises à jour sautée (pas de réponse à une recherche des 6 dernières heures).' 'APP' }
                foreach ($n in @($r.StoreNotes)) { if ($n) { Write-UiLog "Microsoft Store - $n" 'INFO' } }
                Add-SessionEvent 'Logiciels' 'Recherche des mises à jour des logiciels' $(if ($r.Error) { "impossible : $($r.Error)" } else { '{0} {1}, {2} {3}' -f @($r.Apps).Count, (Get-Plural @($r.Apps).Count 'logiciel' 'logiciels'), $up.Count, (Get-Plural $up.Count 'mise à jour disponible' 'mises à jour disponibles') }) $(if ($r.Error) { 'error' } elseif ($up.Count) { 'warn' } else { 'ok' })
                $lines = @($sum) + @($up | ForEach-Object { '   {0} [{1} {2}] : {3} > {4}{5}' -f $_.Name, $_.SrcLabel, $_.Id, $_.From, $_.To, $(if ($SoftExcl[(Get-SoftKey $_)]) { '  (exclu)' } else { '' }) })
                $cf = Join-Path (Get-LogPath 'Logiciels') ('{0}_inventaires_{1:yyyy-MM}.log' -f $env:COMPUTERNAME, (Get-Date))
                try {
                    [void][IO.Directory]::CreateDirectory((Split-Path $cf))
                    [IO.File]::AppendAllText($cf, (($lines | ForEach-Object { '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $_ }) -join [Environment]::NewLine) + [Environment]::NewLine, [Text.Encoding]::UTF8)
                } catch {
                    Write-Ignored 'Journal des inventaires de logiciels' $_
                }
            }
        }
        $SoftUI.Fresh = $true; $Sync.WgJson = $null
        # suite découpée en opérations distinctes du répartiteur, hors du passage du minuteur (clics et rendu traités entre
        # deux ; avant : tout d'un bloc, « Interface bloquée 2,5 à 3,3 s (logiciels) ») : vue, bandeau et notification
        # dès la fin de la recherche (sans attendre la ronde des alertes), badges « Installé » du catalogue
        Invoke-OutOfTick { try { Update-SoftView } catch { Write-Ignored 'Liste des logiciels' $_ } }
        Invoke-OutOfTick { param($x) try { Update-SoftUpdBanner; if (-not $x.L) { Watch-PcAlert } } catch { Write-Ignored 'Bandeau des mises à jour des logiciels' $_ } } @{ L = [bool]$r.ListMerge }
        Invoke-OutOfTick { try { Update-AppsInstalledFromInv } catch { Write-Ignored 'Catalogue Applications (badges Installé)' $_ } }
    }
    # fenêtre Logiciels : état relu pendant une recherche et au début / à la fin d'une tâche (avant : chaque seconde pendant
    # toute tâche, DISM de 30 min compris ; la mise à jour des logiciels a son propre rafraîchissement, 90-minuteur.ps1)
    if ($SoftUI.Win -and ($Sync.WgRunning -or $SoftUI.WasRunning -or [bool]$Sync.Running -ne [bool]$SoftUI.WasBusy)) {
        $SoftUI.WasRunning = [bool]$Sync.WgRunning; $SoftUI.WasBusy = [bool]$Sync.Running; Update-SoftStatus
    }
    # résumé (carte de Maintenance, bouton de l'onglet Applications, bandeau) : recalculé si l'inventaire, la recherche ou
    # les exclusions ont changé, sinon seulement quand Maintenance ou Applications est affiché, fenêtre visible (âge de la
    # dernière recherche). Avant : chaque seconde, fenêtre réduite ou masquée comprise.
    # 2.0 b24 : affichage de l'onglet compris dans la signature : recalcul quand il apparaît, plus à chaque seconde
    # tant qu'il reste affiché (le libellé ne dépend que de l'inventaire et des exclusions)
    if (-not (Test-SoftCardDue ((Get-SoftCardSig $r ([bool]$Sync.WgRunning) $SoftExcl) + '|' + (Test-SoftCardShown)) $false)) { return }
    $up = @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] })
    $mt = $(if ($up.Count) { "Mettre à jour ($($up.Count))" } else { 'Mettre à jour' }); if ($Ui.AppsModeUpdTxt.Text -ne $mt) { $Ui.AppsModeUpdTxt.Text = $mt }
    if (-not $Sync.WgRunning -and $up.Count -ne [int]$UpdBanner.N) { try { Update-SoftUpdBanner } catch { Write-Ignored 'Bandeau des mises à jour des logiciels' $_ } }
}
$SoftXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Logiciels" Width="1100" Height="760" MinWidth="760" MinHeight="480" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,10">
      <WrapPanel DockPanel.Dock="Right">
        <!-- Mes applications : filtre des applications préinstallées par Windows (bloatwares), bouton bascule -->
        <Button x:Name="FBloat" Style="{DynamicResource ActionBtn}" Height="32" Padding="12,0" Margin="0,0,10,0" Visibility="Collapsed"
                ToolTip="Afficher seulement les applications préinstallées par Windows (Actualités, Clipchamp, Copilot...) ; nouveau clic : tout afficher"/>
        <!-- même champ que la recherche globale : pastille arrondie, loupe, contour bleu au focus -->
        <Border x:Name="FindBox" Width="240" Height="32" CornerRadius="16" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" VerticalAlignment="Center" Cursor="IBeam">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
            <TextBox x:Name="Find" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13">
              <TextBox.Template><ControlTemplate TargetType="TextBox"><ScrollViewer x:Name="PART_ContentHost" Focusable="False" HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden" Background="Transparent"/></ControlTemplate></TextBox.Template>
            </TextBox>
            <TextBlock x:Name="FindHint" Grid.Column="1" Text="Rechercher dans la liste" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
          </Grid>
        </Border>
        <Button x:Name="Stop" Content="Annuler la recherche" Style="{DynamicResource WarnBtn}" Height="32" Margin="6,0,0,0" Visibility="Collapsed"/>
        <Button x:Name="Go" Content="Rechercher" Style="{DynamicResource PrimaryBtn}" Height="32" MinWidth="110" Margin="6,0,0,0"/>
      </WrapPanel>
      <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="FUpd" Style="{DynamicResource ActionBtn}" Height="32" Padding="12,0" Margin="0,0,6,0"/>
        <Button x:Name="FAll" Style="{DynamicResource ActionBtn}" Height="32" Padding="12,0" Margin="0,0,6,0" Visibility="Collapsed"/>
        <Button x:Name="FExcl" Style="{DynamicResource ActionBtn}" Height="32" Padding="12,0" Margin="0,0,6,0"/>
        <Button x:Name="FHist" Style="{DynamicResource ActionBtn}" Height="32" Padding="12,0" Margin="0,0,6,0"/>
      </StackPanel>
    </DockPanel>
    <!-- encart : répartition des logiciels par gestionnaire de mises à jour -->
    <Border x:Name="SumBox" Grid.Row="1" Margin="0,0,0,8" Padding="14,8" CornerRadius="6" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" Visibility="Collapsed">
      <WrapPanel VerticalAlignment="Center">
        <TextBlock x:Name="SumTot" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,14,0"/>
        <Border x:Name="PWg" Tag="wg" CornerRadius="12" Padding="9,3" Margin="0,0,8,0" BorderThickness="1" BorderBrush="Transparent" Background="Transparent" Cursor="Hand" VerticalAlignment="Center"
                ToolTip="Mis à jour par winget : paquet du dépôt winget, ou correspondance trouvée par nom. Clic : filtrer la liste, nouveau clic : tout afficher">
          <StackPanel Orientation="Horizontal"><Ellipse Width="8" Height="8" Fill="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="SumWg" VerticalAlignment="Center"/></StackPanel>
        </Border>
        <Border x:Name="PMs" Tag="ms" CornerRadius="12" Padding="9,3" Margin="0,0,8,0" BorderThickness="1" BorderBrush="Transparent" Background="Transparent" Cursor="Hand" VerticalAlignment="Center"
                ToolTip="Mis à jour par le Microsoft Store : recherche des mises à jour auprès du Store avec celle de winget. Clic : filtrer la liste, nouveau clic : tout afficher">
          <StackPanel Orientation="Horizontal"><Ellipse Width="8" Height="8" Fill="#8B6CF0" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="SumMs" VerticalAlignment="Center"/></StackPanel>
        </Border>
        <Border x:Name="PNo" Tag="no" CornerRadius="12" Padding="9,3" Margin="0,0,8,0" BorderThickness="1" BorderBrush="Transparent" Background="Transparent" Cursor="Hand" VerticalAlignment="Center"
                ToolTip="Inconnus de winget et du Microsoft Store : mise à jour par le logiciel lui-même ou manuelle. Clic : filtrer la liste, nouveau clic : tout afficher">
          <StackPanel Orientation="Horizontal"><Ellipse Width="8" Height="8" Fill="{DynamicResource MutedBrush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="SumNo" VerticalAlignment="Center" Foreground="{DynamicResource MutedBrush}"/></StackPanel>
        </Border>
      </WrapPanel>
    </Border>
    <Border Grid.Row="2" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="6">
      <Grid>
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <!-- en-tête : mêmes marges que les lignes (liste 4 + liseré 3 + marge 6) et place de la barre de défilement réservée -->
        <Grid x:Name="Head" Margin="13,8,27,6">
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="150"/><ColumnDefinition Width="150"/><ColumnDefinition Width="170"/><ColumnDefinition Width="80"/></Grid.ColumnDefinitions>
          <TextBlock x:Name="H0" Text="NOM" TextTrimming="CharacterEllipsis" Margin="0,0,12,0" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
          <TextBlock x:Name="H1" Grid.Column="1" Text="VERSION INSTALLÉE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
          <TextBlock x:Name="H2" Grid.Column="2" Text="DISPONIBLE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
          <TextBlock x:Name="H3" Grid.Column="3" Text="SOURCE" Foreground="{DynamicResource MutedBrush}" FontSize="11" FontWeight="SemiBold"/>
        </Grid>
        <Border Grid.Row="1" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
        <ScrollViewer x:Name="Scroll" Grid.Row="1" VerticalScrollBarVisibility="Visible" Focusable="False"><StackPanel x:Name="List" Margin="4"/></ScrollViewer>
        <!-- liste vide : icône d'état, message, action utile (voir tous les logiciels, effacer la recherche, relancer) -->
        <StackPanel x:Name="Empty" Grid.Row="1" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="20" Visibility="Collapsed">
          <TextBlock x:Name="HintIcon" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="34" HorizontalAlignment="Center" Margin="0,0,0,12" Foreground="{DynamicResource MutedBrush}"/>
          <TextBlock x:Name="Hint" Foreground="{DynamicResource FgBrush}" FontSize="14" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" MaxWidth="460"/>
          <Button x:Name="HintLink" Style="{DynamicResource ActionBtn}" Height="32" Margin="0,14,0,0" HorizontalAlignment="Center" Visibility="Collapsed"/>
        </StackPanel>
      </Grid>
    </Border>
    <DockPanel Grid.Row="3" Margin="0,10,0,0">
      <ProgressBar x:Name="Prog" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="HistClear" Content="Vider l'historique" Style="{DynamicResource WarnBtn}" Height="32" Margin="6,0,0,0" Visibility="Collapsed"/>
        <Button x:Name="Run" Style="{DynamicResource PrimaryBtn}" Height="32" Margin="6,0,0,0" IsEnabled="False" MaxWidth="440"/>
      </StackPanel>
      <!-- zoom propre à la fenêtre (Ctrl + molette, Ctrl + / Ctrl -, Ctrl + 0, clic sur le pourcentage : 100 %) -->
      <Border DockPanel.Dock="Left" Height="32" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center"
              ToolTip="Taille du texte de la liste (80 à 150 %) : Ctrl + molette ou Ctrl + / Ctrl -, clic sur le pourcentage ou Ctrl + 0 pour revenir à 100 %">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
      <TextBlock x:Name="Status" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
    </DockPanel>
  </Grid>
</Window>
'@
# Mises à jour des logiciels intégrées à l'onglet Applications (mode « Mettre à jour ») : contenu de l'ancienne fenêtre
# Logiciels construit une fois depuis son XAML puis déplacé dans l'onglet ($Ui.AppsUpdHost) ; la fenêtre, jamais
# affichée, reste l'objet de référence ($SoftUI.Win : « vue construite », répartiteur). Show-SoftWindow : ouvre l'onglet.
function Show-SoftWindow {
    # 1re ouverture de la session : recherche lancée par Set-SoftScope (pas pendant une mise à jour)
    Set-AppsMode 'Upd'; Show-Page 'Apps'
}
