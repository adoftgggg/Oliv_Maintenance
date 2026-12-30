# Choix de la réparation après un échec Windows Update : même code dans l'interface (bandeau, carte « Mises à jour en échec »)
# et dans les tâches ($WuLib), comme $VerLib
$WuFixLib = @'
# échec dû au magasin de composants de Windows (0x800F081F fichiers sources absents, 0x80073712 magasin endommagé, 0x80073701
# composant manquant) : seule la réparation de l'image (DISM) peut aider, réinitialiser Windows Update n'y change rien
function Test-WuStoreCode([int64]$Code) {
    if ($Code -lt 0) { $Code += 4294967296 }
    ('{0:X8}' -f $Code) -in '800F081F', '80073712', '80073701'
}
# correctif cumulatif déjà en place : le numéro de build de son titre « (26300.10251) » est celui de Windows ou plus ancien.
# Windows le repropose quand des composants manquent (rapport n° 7 : réinstallation en échec alors que le poste était à jour)
function Test-WuBuildReached([string]$Title, [string]$Build) {
    if ($Title -notmatch '\((\d{5})\.(\d+)\)') { return $false }
    $tb = $Matches[1]; $tr = [int]$Matches[2]
    if ($Build -notmatch '^(\d{5})\.(\d+)$') { return $false }
    $Matches[1] -eq $tb -and [int]$Matches[2] -ge $tr
}
# réparation à proposer. $Tried : réparations déjà faites pour cette mise à jour (Reset, Image). Kind = Reset (réinitialiser
# Windows Update), Image (réparer l'image Windows), None (réparation inutile, conseil), Final (tout a été essayé)
function Get-WuRepairKind([int64]$Code, [bool]$Active, [string[]]$Tried) {
    if ($Code -lt 0) { $Code += 4294967296 }
    $tip = @{
        '80070070' = 'Espace disque insuffisant : libérer de la place (Maintenance > Nettoyage), puis réessayer.'
        '80240016' = 'Une autre installation est en cours, ou un redémarrage est en attente : redémarrer le PC, puis réessayer.'
        '80240020' = 'Cette mise à jour pose une question à l''écran : l''installer depuis Paramètres > Windows Update.'
        '80072F8F' = 'Connexion sécurisée refusée : vérifier la date et l''heure du PC, puis réessayer.'
        '80070005' = 'Accès refusé par Windows : redémarrer le PC, puis réessayer ; si l''échec se répète, vérifier l''antivirus.'
    }
    # réinitialiser Windows Update n'y changerait rien : redémarrage en attente, réseau, serveur de Microsoft
    foreach ($c in '80242016', '80242014', '80070BC9', '80070BCA') { $tip[$c] = 'Un redémarrage est en attente : redémarrer le PC, puis réessayer.' }
    foreach ($c in '8024402C', '80072EE7', '80072EFD', '80072EFE', '80072EE2', '8024401C') { $tip[$c] = 'Serveur de mises à jour injoignable : vérifier la connexion Internet, puis réessayer.' }
    foreach ($c in '80244022', '8024401F', '80244021', '80244023') { $tip[$c] = 'Serveur de mises à jour indisponible pour le moment : réessayer plus tard.' }
    $tip = $tip['{0:X8}' -f $Code]
    if ($tip) { return @{ Kind = 'None'; Tip = $tip } }
    if ($Tried -contains 'Image') { return @{ Kind = 'Final'; Tip = 'Les réparations possibles ont été faites : réinstaller Windows en gardant fichiers et logiciels (Paramètres > Système > Récupération).' } }
    if ($Active -or (Test-WuStoreCode $Code) -or $Tried -contains 'Reset') { return @{ Kind = 'Image'; Tip = 'Des fichiers de Windows sont abîmés ou manquants : l''application peut les réparer, puis réessayer.' } }
    @{ Kind = 'Reset'; Tip = 'L''application peut remettre Windows Update en état, puis réessayer.' }
}
'@
. ([scriptblock]::Create($WuFixLib))
# erreurs déjà dites par le bandeau « Réparer et réessayer » : pas de second bandeau rouge (Receive-LogQueue)
$Sync.WuErrOwn = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new())
# Bibliothèque Windows Update partagée par le diagnostic, la recherche et l'installation (runspaces séparés) ; accords
# ($PluralLib) : 32-interface-base.ps1
$WuLib = $PluralLib + "`n" + $WuFixLib + "`n" + @'
# Avancement réel d'une recherche en arrière-plan, lu par l'interface : étape courante / nombre d'étapes, libellé, et
# fraction de l'étape (Sub, 0-100) quand elle est mesurable (nombre d'éléments analysés...) ; -1 = étape en cours, durée inconnue
function Set-JobStep([string]$Key, [int]$Step, [int]$Steps, [string]$Label, [double]$Sub = -1) {
    $Sync["${Key}Step"] = @{ Step = $Step; Steps = [math]::Max(1, $Steps); Label = $Label; Sub = $Sub }
}
# Recherche WUA interruptible : BeginSearch + ISearchJob.RequestAbort quand $Sync.<CancelKey> passe à vrai (WuCancel par
# défaut, OemCancelled pour la recherche constructeur). BeginSearch exige un objet de rappel (_OlivM.WuSearchCb,
# native\WindowsUpdate.cs). Échec -> Search synchrone.
function Invoke-WuSearch($Searcher, [string]$Criteria, [string]$CancelKey = 'WuCancel') {
    $job = $null
    try {
        $job = $Searcher.BeginSearch($Criteria, [_OlivM.WuSearchCb]::new(), $null)
    } catch { $job = $null }
    if (-not $job) { return $Searcher.Search($Criteria) }
    $asked = $false; $t0 = [DateTime]::Now; $chk = [DateTime]::Now; $key = $(if ($CancelKey -eq 'OemCancelled') { 'Oem' } else { 'Wu' }); $base = $null
    while (-not $job.IsCompleted) {
        if ($Sync[$CancelKey] -and -not $asked) { try { $job.RequestAbort() } catch {}; $asked = $true }
        # recherche longue (plus de 30 s) : Windows Update ne répond qu'une fois libre ; cause affichée si l'agent est occupé
        # (installation ou maintenance de composants en cours : TiWorker / TrustedInstaller, mise à jour lancée par Paramètres
        # ou par une autre recherche), contrôlée toutes les 10 s. Avant : « lecture locale » plusieurs minutes sans explication
        if (([DateTime]::Now - $t0).TotalSeconds -ge 30 -and ([DateTime]::Now - $chk).TotalSeconds -ge 10) {
            $chk = [DateTime]::Now
            $st = $Sync["${key}Step"]; if ($st -and $null -eq $base) { $base = "$($st.Label)" }
            $busy = @(Get-Process -Name 'TiWorker', 'TrustedInstaller', 'MoUsoCoreWorker', 'wuauclt' -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
            $why = $(if ($busy -contains 'TiWorker' -or $busy -contains 'TrustedInstaller') { 'Windows installe ou finalise une mise à jour (TiWorker), la recherche attend qu''il ait fini' }
                     elseif ($busy -contains 'MoUsoCoreWorker' -or $busy -contains 'wuauclt') { 'Windows Update travaille déjà de son côté (Paramètres ou tâche automatique), la recherche attend son tour' }
                     else { 'Windows Update répond lentement' })
            if ($st -and $base) { Set-JobStep $key $st.Step $st.Steps ('{0}  ·  {1}' -f $base, $why) }
        }
        Start-Sleep -Milliseconds 250
    }
    $r = $Searcher.EndSearch($job)
    if ($Sync[$CancelKey]) { throw 'recherche annulée' }
    $r
}
# winget lancé en administrateur : seul l'exécutable du paquet App Installer de Microsoft, installé sous
# %ProgramFiles%\WindowsApps (dossier protégé), est accepté. Ni PATH ni alias du profil (WindowsApps du compte) : un
# programme sans élévation du même compte pouvait y déposer son propre winget.exe, lancé ensuite en administrateur.
# Même code dans src\20c-taches-worker.ps1 et src\51-windows-update.ps1 (scripts des runspaces).
function Test-WingetPath([string]$Path) {
    if (-not $Path -or -not $env:ProgramFiles) { return $false }
    try { $f = [IO.Path]::GetFullPath($Path); $b = [IO.Path]::GetFullPath((Join-Path $env:ProgramFiles 'WindowsApps')).TrimEnd('\') + '\' } catch { return $false }
    $f.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -and $f.Substring($b.Length) -match '^Microsoft\.DesktopAppInstaller_[^\\]+_8wekyb3d8bbwe\\winget\.exe$'
}
function Find-Winget {
    $pk = @(Get-AppxPackage -AllUsers -Name Microsoft.DesktopAppInstaller -ErrorAction SilentlyContinue | Where-Object { "$($_.PublisherId)" -eq '8wekyb3d8bbwe' } | Sort-Object Version -Descending)
    foreach ($k in $pk) {
        $c = Join-Path "$($k.InstallLocation)" 'winget.exe'
        if ((Test-WingetPath $c) -and (Test-Path -LiteralPath $c -PathType Leaf)) { return $c }
    }
    $null
}
# catalogue de winget absent ou abîmé (0x8A15000F) : sources réinitialisées, puis, si le catalogue reste illisible, son paquet
# officiel (cdn.winget.microsoft.com, signé par Microsoft) réinstallé. Vrai si le catalogue répond ensuite
function Repair-WingetSource([string]$Wg) {
    $ErrorActionPreference = 'Continue'
    $ok = { & $Wg show -e --id Microsoft.AppInstaller --source winget --accept-source-agreements --disable-interactivity 2>&1 | Out-Null; $LASTEXITCODE -eq 0 }
    try {
        & $Wg source reset --force --disable-interactivity 2>&1 | Out-Null
        & $Wg source update --disable-interactivity 2>&1 | Out-Null
        if (& $ok) { return $true }
        foreach ($n in 'source2.msix', 'source.msix') {
            try { Add-AppxPackage -Path "https://cdn.winget.microsoft.com/cache/$n" -ErrorAction Stop } catch { Write-Ignored 'Catalogue de winget' $_; continue }
            if (& $ok) { return $true }
        }
    } catch { Write-Ignored 'Réparation du catalogue de winget' $_ }
    $false
}
function Get-KB([string]$Title) { if ($Title -match '(KB\d{6,8})') { $Matches[1] } else { '' } }
# mises à jour en attente hors facultatives (BrowseOnly=1) et préversions (titre) ; Online = $false : cache local uniquement.
# $CancelKey : arrêt suivi, WuCancel pour la recherche, Cancel pour une installation (avant : WuCancel partout, « Installer »
# juste après l'annulation d'une recherche échouait avec « recherche annulée »)
# ---------- mises à jour masquées par l'application ($Sync.WuHidden : Id, Rev, Kb, T), aussi dans Windows Update. Seul
# l'exemplaire masqué (identifiant et révision) l'est : rééditée par Microsoft, la mise à jour est de nouveau proposée
function Test-WuIssue([string]$Id, [int]$Rev, $Entry) { [bool]($Id -and "$($Entry.Id)" -eq $Id -and ([int]$Entry.Rev -eq 0 -or $Rev -le [int]$Entry.Rev)) }
# recherches dans le cache local, une par service : celui de Windows par défaut, Microsoft Update, Windows Update et préversions
function Get-WuCacheSearcher($Session) {
    $q = $Session.CreateUpdateSearcher(); $q.Online = $false; $q
    try {
        foreach ($sv in (New-Object -ComObject Microsoft.Update.ServiceManager).Services) {
            if ("$($sv.ServiceID)" -in '7971f918-a847-4430-9279-4a52d1efe18d', '9482f4b4-e343-43b6-b170-9a65bc822c77', '8b24b027-1dee-babb-9a95-3517dfb9c552') { $q = $Session.CreateUpdateSearcher(); $q.Online = $false; $q.ServerSelection = 3; $q.ServiceID = "$($sv.ServiceID)"; $q }
        }
    } catch { Write-Ignored 'Services Windows Update enregistrés' $_ }
}
# exemplaire du dernier échec d'une KB : historique de Windows Update, sinon journal Système (événement 20)
function Find-WuFailed([string]$Kb) {
    if ($Kb -notmatch '^KB\d{6,8}$') { return }
    try {
        $s = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher(); $n = $s.GetTotalHistoryCount()
        if ($n -gt 0) {
            $e = @($s.QueryHistory(0, [math]::Min($n, 1000)) | Where-Object { [int]$_.Operation -eq 1 -and [int]$_.ResultCode -in 4, 5 -and "$($_.Title)" -match "$Kb\b" } | Sort-Object Date -Descending)[0]
            if ($e -and "$($e.UpdateIdentity.UpdateID)") { return @{ Id = "$($e.UpdateIdentity.UpdateID)"; Rev = [int]$e.UpdateIdentity.RevisionNumber; Kb = $Kb; T = "$($e.Title)" } }
        }
    } catch { Write-Ignored 'Historique Windows Update (échec à masquer)' $_ }
    try {
        foreach ($v in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WindowsUpdateClient'; Id = 20 } -ErrorAction Stop)) {
            $d = @{}; foreach ($x in ([xml]$v.ToXml()).Event.EventData.Data) { $d["$($x.Name)"] = "$($x.'#text')" }
            if ("$($d.updateTitle)" -match "$Kb\b" -and $d.updateGuid) { return @{ Id = "$($d.updateGuid)".Trim('{}'); Rev = [int]$d.updateRevisionNumber; Kb = $Kb; T = "$($d.updateTitle)" } }
        }
    } catch { Write-Ignored 'Journal Système (échec à masquer)' $_ }
}
# masque ou réaffiche un exemplaire dans Windows Update, puis relit l'état. State : done (fait et vérifié), new (Microsoft en
# propose déjà un plus récent, laissé visible), later (pas proposé en ce moment : masqué s'il revient)
function Set-WuHidden($Entry, [bool]$Hide) {
    $id = "$($Entry.Id)"; if ($id -notmatch '^[0-9A-Fa-f-]{36}$') { throw 'mise à jour non reconnue' }
    $ses = New-Object -ComObject Microsoft.Update.Session; $n = 0; $newer = $false; $o = @{ Id = $id; Rev = [int]$Entry.Rev; Kb = "$($Entry.Kb)"; T = "$($Entry.T)" }
    $seen = 0; $why = ''
    foreach ($q in @(Get-WuCacheSearcher $ses)) {
        try { $r = $q.Search("(UpdateID='$id' and IsHidden=0) or (UpdateID='$id' and IsHidden=1)"); $seen++ } catch { $why = $_.Exception.Message; Write-Ignored 'Mise à jour à masquer (recherche)' $_; continue }
        foreach ($u in @($r.Updates)) {
            $rv = [int]$u.Identity.RevisionNumber; if ($Hide -and -not (Test-WuIssue $id $rv $o)) { $newer = $true; continue }
            $u.IsHidden = $Hide; $n++; $o.Rev = $rv; $o.T = "$($u.Title)"; $k = Get-KB $o.T; if ($k) { $o.Kb = $k }
        }
    }
    # aucun service n'a répondu : échec dit (avant : annoncé comme fait)
    if (-not $seen) { throw "Windows Update ne répond pas ($why)" }
    if ($n) {
        $left = 0
        foreach ($q in @(Get-WuCacheSearcher $ses)) { try { foreach ($u in @($q.Search("UpdateID='$id' and IsHidden=$(if ($Hide) { 0 } else { 1 })").Updates)) { if (-not $Hide -or (Test-WuIssue $id ([int]$u.Identity.RevisionNumber) $o)) { $left++ } } } catch { Write-Ignored 'Mise à jour masquée (relecture)' $_ } }
        if ($left) { throw 'Windows Update n''a pas gardé le changement' }
        # Paramètres > Windows Update relit sa liste
        try { (New-Object -ComObject Microsoft.Update.AutoUpdate).DetectNow() } catch { Write-Ignored 'Actualisation de Windows Update' $_ }
    } elseif ($Hide -and -not $newer -and $o.Kb) {
        foreach ($q in @(Get-WuCacheSearcher $ses)) { try { foreach ($u in @($q.Search('IsInstalled=0 and IsHidden=0').Updates)) { if ("$($u.Title)" -match "$($o.Kb)\b") { $newer = $true } } } catch { Write-Ignored 'Mise à jour rééditée (recherche)' $_ } }
    }
    @{ State = $(if ($n) { 'done' } elseif ($newer) { 'new' } else { 'later' }); Entry = $o }
}
function Get-PendingUpdate([bool]$Online, [string]$CancelKey = 'WuCancel') {
    $s = New-Object -ComObject Microsoft.Update.Session
    $s.ClientApplicationID = 'Oliv_Maintenance'
    # 1. service retenu par Windows (ServerSelection = ssDefault) : serveur WSUS si la stratégie UseWUServer est active,
    #    sinon Windows Update ; libellé = service réellement interrogé (nom d'hôte du serveur WSUS)
    # 2. Microsoft Update s'il est enregistré et sans WSUS : c'est lui qui distribue .NET, Office, etc.
    #    (« Recevoir les mises à jour d'autres produits Microsoft »)
    $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction SilentlyContinue
    $wsus = "$((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue).UseWUServer)" -eq '1'
    $main = 'Windows Update'
    if ($wsus) {
        $h = $null
        try { $h = ([uri]"$($pol.WUServer)").Host } catch {}
        $main = $(if ($h) { "le serveur WSUS $h" } else { 'le serveur WSUS' })
    }
    $targets = @(@{ Sel = 0; Id = $null; Name = $main })
    if (-not $wsus) {
        try {
            foreach ($sv in (New-Object -ComObject Microsoft.Update.ServiceManager).Services) {
                if ("$($sv.ServiceID)" -eq '7971f918-a847-4430-9279-4a52d1efe18d') { $targets += @{ Sel = 3; Id = "$($sv.ServiceID)"; Name = 'Microsoft Update (autres produits Microsoft)' } }
            }
        } catch { Write-Ignored 'Services Windows Update enregistrés (Microsoft Update)' $_ }
    }
    # installées mais en attente de redémarrage (IUpdate2.RebootRequired) : séparées, ni affichées en attente ni réinstallées
    $list = @(); $boot = @(); $seen = @{}; $detail = @(); $err = @()
    # étapes : 1 recherche par service (Windows Update ou WSUS, Microsoft Update), puis analyse des résultats de chaque service
    $steps = 2 * $targets.Count; $k = 0
    foreach ($t in $targets) {
        if ($Sync[$CancelKey]) { throw 'recherche annulée' }
        $k++; Set-JobStep 'Wu' $k $steps $(if ($Online) { "recherche sur $($t.Name)" } else { "lecture locale ($($t.Name))" })
        $q = $s.CreateUpdateSearcher(); $q.Online = $Online; $q.ServerSelection = $t.Sel; if ($t.Id) { $q.ServiceID = $t.Id }
        try { $r = Invoke-WuSearch $q "IsInstalled=0 and IsHidden=0 and Type='Software' and BrowseOnly=0" $CancelKey } catch {
            if ($Sync[$CancelKey]) { throw }
            $err += "$($t.Name) : $($_.Exception.Message)"
            $k++
            continue
        }
        # liste relue ici : une mise à jour masquée pendant la recherche compte aussi
        $found = @($r.Updates); $hid = @($Sync.WuHidden | Where-Object { $_ })
        # masquée par l'application puis rééditée (révision plus récente) : Windows la garde parfois cachée, réaffichée
        if ($hid.Count) {
            try {
                $q.Online = $false
                foreach ($u in @($q.Search("IsInstalled=0 and IsHidden=1 and Type='Software' and BrowseOnly=0").Updates)) {
                    $id = "$($u.Identity.UpdateID)"; $h = @($hid | Where-Object { "$($_.Id)" -eq $id })[0]
                    if ($h -and -not (Test-WuIssue $id ([int]$u.Identity.RevisionNumber) $h)) { $u.IsHidden = $false; $found += $u }
                }
            } catch { Write-Ignored 'Mises à jour masquées puis rééditées' $_ }
        }
        $k++; $c = 0; $nU = [math]::Max(1, $found.Count); $iU = 0
        foreach ($u in $found) {
            $iU++; Set-JobStep 'Wu' $k $steps "analyse de $($found.Count) $(Get-Plural $found.Count 'résultat' 'résultats') ($($t.Name))" (100 * $iU / $nU)
            $id = "$($u.Identity.UpdateID)"; if ($seen.ContainsKey($id)) { continue }; $seen[$id] = 1
            if ("$($u.Title)" -match 'Preview|Pr.version|Aper.u') { continue }
            # exemplaire masqué de nouveau proposé par Windows : remasqué ; refus de Windows : affiché, comme dans Paramètres
            if (@($hid | Where-Object { Test-WuIssue $id ([int]$u.Identity.RevisionNumber) $_ }).Count) { try { $u.IsHidden = $true; continue } catch { Write-Ignored 'Mise à jour à remasquer' $_ } }
            $c++
            $rb = $false; try { $rb = [bool]$u.RebootRequired } catch {}
            if ($rb) { $boot += $u } else { $list += $u }
        }
        $detail += "$($t.Name) : $c"
    }
    if ($err.Count -and $err.Count -eq $targets.Count) { throw ($err -join ' / ') }
    # installées depuis le dernier démarrage par Paramètres > Windows Update ou un tiers (orchestrateur USO) : Windows les
    # renvoie encore comme non installées jusqu'au redémarrage ; historique (installation réussie après le démarrage) = en
    # attente de redémarrage, ni proposées ni réinstallées
    try {
        $boot0 = [DateTime]::UtcNow.AddMilliseconds(-[_OlivM.Duree]::Allume())
        $hs = $s.CreateUpdateSearcher(); $nh = $hs.GetTotalHistoryCount()
        if ($nh -gt 0) {
            $done = @{}
            foreach ($e in @($hs.QueryHistory(0, [math]::Min($nh, 200)))) {
                # Operation 1 = installation ; ResultCode 2 = réussie, 3 = réussie avec erreurs ; Date en UTC
                # identifiant + révision : les définitions Defender gardent le même UpdateID d'une version à l'autre (la
                # version installée ce matin correspondait à la nouvelle proposée = faux « redémarrage en attente »)
                try { if ([int]$e.Operation -eq 1 -and [int]$e.ResultCode -in 2, 3 -and ([DateTime]$e.Date) -gt $boot0) { $done['{0}|{1}' -f $e.UpdateIdentity.UpdateID, $e.UpdateIdentity.RevisionNumber] = 1 } } catch { Write-Ignored 'Historique Windows Update (entrée)' $_ }
            }
            if ($done.Count) {
                # définitions (antivirus, pilotes de définition) exclues : jamais de redémarrage
                $isDone = { param($u) $done.ContainsKey(('{0}|{1}' -f $u.Identity.UpdateID, $u.Identity.RevisionNumber)) -and "$($u.Title)" -notmatch '(?i)d.finition|security intelligence|renseignements de s.curit|s.lection disjointe' }
                $boot += @($list | Where-Object { & $isDone $_ })
                $list = @($list | Where-Object { -not (& $isDone $_) })
            }
        }
    } catch { Write-Ignored 'Historique Windows Update (installées depuis le démarrage)' $_ }
    [pscustomobject]@{ Session = $s; Updates = $list; Reboot = $boot; Detail = (($detail + $err) -join '  ·  ') }
}
'@
# Mises à jour en attente : par défaut lecture du cache local de Windows Update (Online = $false, aucune recherche réseau),
# recherche en ligne uniquement sur « Actualiser ». Exclues : facultatives (BrowseOnly=1) et préversions (titre).
$WuSearchScript = @'
$res = @{ Items = @(); Reboot = @(); Stamp = [DateTime]::Now; Error = $null; Online = [bool]$Sync.WuOnline; LastScan = $null }
try {
    $pu = Get-PendingUpdate ([bool]$Sync.WuOnline)
    # gravité Microsoft (MsrcSeverity : Critical, Important, Moderate, Low) et classification (Security Updates...) : importance au rapport
    $res.Items = @($pu.Updates | ForEach-Object {
        $cl = ''; try { $cl = @($_.Categories | Where-Object { "$($_.Type)" -eq 'UpdateClassification' } | ForEach-Object { "$($_.Name)" }) -join ', ' } catch { Write-Ignored 'Classification Windows Update' $_ }
        @{ Id = "$($_.Identity.UpdateID)"; Rev = [int]$_.Identity.RevisionNumber; KB = (Get-KB $_.Title); Title = "$($_.Title)"; Done = [bool]$_.IsDownloaded; Size = [double]$_.MaxDownloadSize; Severity = "$($_.MsrcSeverity)"; Class = $cl
            # comportement de redémarrage annoncé par Windows Update (InstallationBehavior.RebootBehavior : 0 jamais, 1 toujours, 2 possible)
            Rb = $(try { [int]$_.InstallationBehavior.RebootBehavior } catch { 2 }) } })
    $res.Reboot = @($pu.Reboot | ForEach-Object { @{ KB = (Get-KB $_.Title); Title = "$($_.Title)" } })
    $res.Detail = $pu.Detail
} catch { $res.Error = $_.Exception.Message }
try {
    $d = (New-Object -ComObject Microsoft.Update.AutoUpdate).Results.LastSearchSuccessDate
    if ($d -and $d.Year -gt 2000) { $res.LastScan = $d.ToLocalTime() }
} catch {}
# recherche lancée par l'outil : LastSearchSuccessDate (recherches automatiques de Windows) ne la reflète pas
if ($res.Online -and -not $res.Error) { $res.OwnScan = [DateTime]::Now }
$res.Stamp = [DateTime]::Now
# annulée : résultat jeté, le précédent (rétabli par l'interface) reste affiché
if (-not $Sync.WuCancel) { $Sync.WuPending = $res }
$Sync.WuSearching = $false
'@
# mise à jour en échec à réparer : dernier échec de la session, sinon mise à jour en attente déjà en place, sinon échec de
# l'historique (lu par le diagnostic) ; $null si aucune
function Get-WuRepairTarget($Last, $Items, [string]$Build, $Hist) {
    if ($Last) { return $Last }
    foreach ($x in @($Items)) { if ($x -and (Test-WuBuildReached "$($x.Title)" $Build)) { return @{ Id = "$($x.Id)"; Kb = "$($x.KB)"; Title = "$($x.Title)"; Code = [int64]0; Active = $true } } }
    if ($Hist -and $Hist.Kb) {
        $x = @($Items | Where-Object { $_ -and "$($_.KB)" -eq "$($Hist.Kb)" })[0]
        return @{ Id = $(if ($x) { "$($x.Id)" } else { '' }); Kb = "$($Hist.Kb)"; Title = "$($Hist.Title)"; Code = [int64]$Hist.Code; Active = $false }
    }
    $null
}
# ligne « Dernière mise à jour en échec » du diagnostic (« 12/12/2026 - KB5143579 - 0x800F081F », titre en 1re ligne d'infobulle)
function ConvertFrom-WuFailLine([string]$Value, [string]$Tip) {
    if ($Value -notmatch '(KB\d{6,8})') { return $null }
    $h = @{ Kb = $Matches[1]; Title = ($Tip -split "`n")[0]; Code = [int64]0 }
    if ($Value -match '0x([0-9A-Fa-f]{8})') { $h.Code = [Convert]::ToInt64($Matches[1], 16) }
    $h
}
# tâches à lancer et sélection : sans mise à jour connue, réparation seule (une sélection vide installerait tout)
function Get-WuRepairRun([string]$Kind, $Target) {
    $r = @{ Ids = @($(if ($Kind -eq 'Image') { 'DismRestore' } else { 'WuReset' })); Sel = @(); Kb = '' }
    if ($Target -and ($Target.Id -or $Target.Kb)) { $r.Ids += 'WuInstall'; $r.Sel = @(@($Target.Id) | Where-Object { $_ }); $r.Kb = "$($Target.Kb)" }
    $r
}
$WuTried = @{}
function Get-WuTriedKey($T) { $(if ($T.Kb) { "$($T.Kb)" } else { "$($T.Id)" }) }
function Get-WuTarget {
    $l = @($InfoUI.WuHist | Where-Object { $_ -and "$($_.K)" -eq 'Dernière mise à jour en échec' -and -not $_.OB })[0]
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    Get-WuRepairTarget $Sync.WuLastFail $Sync.WuPending.Items ('{0}.{1}' -f $cv.CurrentBuild, $cv.UBR) $(if ($l) { ConvertFrom-WuFailLine "$($l.V)" "$($l.T)" })
}
# carte « Mises à jour en échec » et bandeau : même chemin, même confirmation
function Start-WuRepair {
    $t = Get-WuTarget; $k = Get-WuRepairKind $(if ($t) { $t.Code } else { 0 }) ([bool]($t -and $t.Active)) @($(if ($t) { $WuTried[(Get-WuTriedKey $t)] }))
    if ($k.Kind -in 'None', 'Final') { Show-Info $k.Tip; return }
    $run = Get-WuRepairRun $k.Kind $t; $nm = $(if (-not $t) { '' } elseif ($t.Kb) { "$($t.Kb)" } else { "$($t.Title)" })
    $msg = $(if ($nm) { "Réparer Windows Update, puis réessayer d'installer $nm ?" } else { 'Réparer Windows Update ?' }) + "`n`n" +
        $(if ($k.Kind -eq 'Image') { 'Les fichiers de Windows abîmés ou manquants sont remplacés par des fichiers sains de Microsoft (connexion Internet nécessaire).' } else { 'Windows Update est remis à zéro : ses téléchargements sont refaits et l''historique affiché dans Paramètres repart de zéro. Les mises à jour déjà installées ne changent pas.' }) +
        "`n`nDurée : 10 à 20 minutes, le PC reste utilisable. Un redémarrage peut être nécessaire à la fin."
    if (-not (Confirm-Action $msg)) { return }
    $prm = @{ WuRepair = $k.Kind; WuKb = $run.Kb; WuKey = $(if ($t) { Get-WuTriedKey $t } else { '' }) }
    if (Request-Run @{ Kind = 'Worker'; Ids = $run.Ids; Params = $prm; WuSel = $run.Sel; Label = 'Réparation de Windows Update' }) { $Sync.WuLastFail = $t; Hide-WuFailBanner }
}
$WuFailUI = @{ Row = $null }
function Hide-WuFailBanner { if ($WuFailUI.Row) { [void]$Ui.BgList.Children.Remove($WuFailUI.Row); $WuFailUI.Row = $null; Update-BgBarVisibility } }
function Show-WuFailBanner($F) {
    Hide-WuFailBanner
    if (-not $Ui.BgList -or -not $F) { return }
    $k = Get-WuRepairKind $F.Code ([bool]$F.Active) @($WuTried[(Get-WuTriedKey $F)])
    $nr = New-NoticeRow $(if ($F.Active) { 'Warn' } else { 'Err' }) 0xE783 { Hide-WuFailBanner } 'Fermer'
    if ($k.Kind -in 'Reset', 'Image') { [void](Add-NoticeButton $nr 'Réparer et réessayer' { Start-WuRepair } 'PrimaryBtn') }
    $WuFailUI.Msg = '{0} : échec (0x{1:X8}) - {2}' -f $F.Title, $(if ([int64]$F.Code -lt 0) { [int64]$F.Code + 4294967296 } else { [int64]$F.Code }), $k.Tip
    [void](Add-NoticeButton $nr 'Signaler' { Show-ErrorReport "$($WuFailUI.Msg)" } 'ActionBtn' 'Envoyer un rapport de cette erreur pour qu''elle soit corrigée')
    $nr.Title.Text = $(if ([int]$F.N -gt 1) { "$($F.N) mises à jour non installées, dont {0}" } elseif ($F.Active) { 'Mise à jour {0} déjà en place, reproposée par Windows' } else { 'Mise à jour {0} non installée' }) -f $(if ($F.Kb) { $F.Kb } else { $F.Title })
    $nr.Sub.Text = $k.Tip; $nr.Row.ToolTip = $WuFailUI.Msg
    $Ui.BgList.Children.Insert(0, $nr.Row); $WuFailUI.Row = $nr.Row
    $Ui.BgBar.Visibility = 'Visible'
}
# fin d'une exécution avec Windows Update : échec à mémoriser ou réussite. $Installed : bilan par mise à jour ; $Results : bilan
# par tâche ; $Repair : Reset, Image ou vide ; $Gone : mise à jour plus proposée par Windows. Tried : la réparation a réussi
# (le nouvel essai, s'il y en avait un, a eu lieu aussi)
# échec montré quand il y en a plusieurs : le dernier que l'application peut réparer, sinon le dernier (N : leur nombre)
function Select-WuFail($Fails) {
    $l = @($Fails); if (-not $l.Count) { return $null }
    $p = @($l | Where-Object { (Get-WuRepairKind $_.Code ([bool]$_.Active) @()).Kind -in 'Reset', 'Image' })
    $x = $(if ($p.Count) { $p[-1] } else { $l[-1] }); $x.N = $l.Count; $x
}
function Get-WuRunResult($Installed, $Results, [string]$Repair, $Last, [bool]$Gone = $false) {
    $f = @($Installed | Where-Object { $_ -and -not $_.Ok }); $r = @{ Fail = $null; Tried = ''; Done = $false }
    if (@($Results | Where-Object { $_ -and $_.Cancel }).Count) { $r.Fail = $(if ($f.Count) { Select-WuFail $f } else { $Last }); return $r }
    $inst = @($Results | Where-Object { $_ -and $_.Id -eq 'WuInstall' })[0]
    if ($Repair) {
        # recherche impossible au nouvel essai (connexion...) : la réparation pourra être refaite
        # réparation elle-même en échec : pas comptée comme faite (avant : « réinstaller Windows » conseillé après une simple
        # coupure de la connexion pendant la réparation de l'image)
        $did = @($Results | Where-Object { $_ -and $_.Id -in 'WuReset', 'DismRestore' })[0]
        if ($did -and -not $did.Err -and (-not $inst -or -not $inst.Err -or $f.Count)) { $r.Tried = $Repair }
        # mise à jour ni installée, ni en échec, ni retirée par Windows : pas réparée
        $none = $inst -and -not $Gone -and -not @($Installed | Where-Object { $_ -and $_.Ok }).Count
        $ko = @($Results | Where-Object { $_ -and $_.Err }).Count -gt 0
        if ($f.Count) { $r.Fail = Select-WuFail $f } elseif ($ko -or $none) { $r.Fail = $Last } else { $r.Done = $true }
        return $r
    }
    if ($f.Count) { $r.Fail = Select-WuFail $f }
    elseif ($Last -and @($Installed | Where-Object { $_ -and $_.Ok -and ($_.Id -eq $Last.Id -or ($Last.Kb -and $_.Kb -eq $Last.Kb)) }).Count) { $r.Done = $true }
    else { $r.Fail = $Last; $r.Keep = $true }
    $r
}
function Complete-WuRun {
    $rep = "$($Sync.Params.WuRepair)"
    $r = Get-WuRunResult $Sync.WuInstalled $Sync.TaskResults $rep $Sync.WuLastFail ([bool]$Sync.WuGone)
    if ($r.Tried -and $Sync.Params.WuKey) { $WuTried["$($Sync.Params.WuKey)"] = @($WuTried["$($Sync.Params.WuKey)"]) + $r.Tried }
    # mise à jour installée ou réparée : réparations oubliées (avant : au prochain échec, « réinstaller Windows » d'emblée)
    if ($r.Done -and $Sync.Params.WuKey) { $WuTried.Remove("$($Sync.Params.WuKey)") }
    foreach ($x in @($Sync.WuInstalled | Where-Object { $_ -and $_.Ok })) { $WuTried.Remove((Get-WuTriedKey $x)) }
    $Sync.WuLastFail = $r.Fail
    # échec d'une installation plus ancienne, sans rapport avec celle-ci : bandeau laissé comme il est
    if ($r.Keep) { return }
    if ($r.Fail) { Show-WuFailBanner $r.Fail } else { Hide-WuFailBanner }
    # réparation seule (aucune mise à jour connue) en échec : bandeau d'erreur habituel
    $e = @($Sync.TaskResults | Where-Object { $_ -and $_.Err })[0]
    if ($rep -and -not $r.Fail -and -not $r.Done -and $e) { Show-ErrorBanner "Réparation de Windows Update : $($e.Last)" }
    if ($r.Done -and $rep) { Show-Toast 'Windows Update réparé' }
}
# fichier des durées de recherche (ancienne estimation au temps, v0.99.23 à v0.99.31) : retiré
try { Remove-Item -LiteralPath (Join-Path (Get-LogPath 'Etat') 'durees-recherche.json') -Force -ErrorAction SilentlyContinue } catch {}
# 2.0 b36 : avancement de la recherche dans le pied de page, avec les autres opérations (avant : barre dans la carte et
# bouton « Annuler la recherche » sous la liste)
function Update-WuProgress {
    if (-not $Sync.WuSearching -or -not $Sync.WuStartT) { Remove-BgActivity 'WuSearch'; return }
    $el = Format-Elapsed ([DateTime]::Now - $Sync.WuStartT)
    if ($Sync.WuCancel) { Set-BgActivity 'WuSearch' ('Windows Update : arrêt de la recherche...  ·  {0}' -f $el) -1 ''; return }
    $p = Get-JobProgress 'Wu' 'Wu'
    Set-BgActivity 'WuSearch' ('Windows Update : {0}{1}  ·  {2}' -f (Format-Pct $p.Pct), $p.Text, $el) $p.Pct 'Recherche des mises à jour Windows' { Stop-WuSearch }
}
function Start-WuSearch {
    Close-BgJob
    if ($Sync.WuSearching -or $Sync.Running -or $BgJobs.ContainsKey('Wu')) { return $false }
    # installation constructeur en cours (ses pilotes passent aussi par l'agent Windows Update) : jamais en même temps (avant :
    # recherche lancée, bloquée derrière l'installation, avancement figé)
    if ($Sync.OemInstalling) { Write-UiLog 'Recherche Windows Update non lancée : installation des mises à jour constructeur en cours (relancer une fois terminée).' 'WARN'; return $false }
    # liste à rétablir en cas d'annulation : posée par Start-WuOnlineSearch seulement, effacée à chaque autre lancement
    # (avant : annuler une lecture locale réaffichait le résultat d'une ancienne recherche en ligne, mises à jour déjà
    # installées comprises)
    $Sync.WuCancel = $false; $Sync.WuPrev = $null
    $Sync.WuSearching = $true; $Sync.WuStartT = [DateTime]::Now; $Sync.WuStep = $null
    Start-BgJob 'Wu' $WuSearchScript
    $true
}
# mise à jour installée en dehors de l'application (Paramètres > Windows Update, installation automatique de Windows) :
# nombre d'entrées de l'historique Windows Update relu toutes les 2 min en tâche de fond ; s'il augmente, liste des mises à
# jour relue (cache local, sans recherche en ligne). Avant : mise à jour déjà installée toujours affichée « disponible »
$WuHistScript = @'
try { $Sync.WuHistNow = [int](New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().GetTotalHistoryCount() } catch { $Sync.WuHistNow = -1 }
'@
function Watch-WuHistory {
    if ($Sync.WuSearching -or $Sync.Running -or $Sync.OemInstalling -or $BgJobs.ContainsKey('WuHist')) { return }
    $n = $Sync.WuHistNow; $Sync.WuHistNow = $null
    if ($null -ne $n -and $n -ge 0) {
        if ($null -ne $Sync.WuHistSeen -and $n -gt $Sync.WuHistSeen) {
            Write-UiLog ('Windows Update : {0} {1} en dehors de l''application, liste des mises à jour relue.' -f ($n - $Sync.WuHistSeen), (Get-Plural ($n - $Sync.WuHistSeen) 'installation faite' 'installations faites')) 'APP'
            $Sync.WuOnline = $false; $Sync.WuShown = $null; [void](Start-WuSearch)
            # « Dernière mise à jour installée » (diagnostic) relue aussi
            Start-DiagCollector
        }
        $Sync.WuHistSeen = $n
    }
    Start-BgJob 'WuHist' $WuHistScript
}
function Stop-WuSearch {
    if (-not $Sync.WuSearching -or $Sync.WuCancel) { return }
    $Sync.WuCancel = $true
    Write-UiLog 'Recherche Windows Update annulée : dernier résultat conservé.' 'WARN'
    if ($Sync.WuPrev) { $Sync.WuPending = $Sync.WuPrev }
    $Sync.WuPrev = $null; $Sync.WuShown = $null; Show-WuPending
}
# Redémarrage programmé (shutdown.exe /r /t) : choix du moment, annulation (shutdown /a). Heure gardée en mémoire de session.
$RebootFile = Join-Path (Get-LogPath 'Etat') 'redemarrage.txt'
# heure programmée conservée entre deux ouvertures (fichier effacé une fois l'heure passée ou le redémarrage annulé)
function Save-RebootAt { try {
    if ($Sync.RebootAt) { [IO.File]::WriteAllText($RebootFile, $Sync.RebootAt.ToString('o')) } elseif (Test-Path -LiteralPath $RebootFile) { Remove-Item -LiteralPath $RebootFile -Force }
} catch { Write-Ignored 'Enregistrement du redémarrage programmé' $_ } }
try {
    if (Test-Path -LiteralPath $RebootFile) {
        $t = [DateTime]::Parse([IO.File]::ReadAllText($RebootFile).Trim(), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
        # démarrage du poste postérieur à l'heure prévue : redémarrage effectué, information périmée
        if ($t -gt [DateTime]::Now -and -not ($BootTime -and $BootTime -gt $t)) {
            $Sync.RebootAt = $t
        } else {
            Remove-Item -LiteralPath $RebootFile -Force -ErrorAction SilentlyContinue
        }
    }
} catch { Write-Ignored 'Lecture du redémarrage programmé' $_ }
# Redémarrage en attente, toutes origines : mises à jour Windows installées (par l'outil, par Paramètres > Windows Update
# ou par un tiers : CBS, Auto Update\RebootRequired, Services\Pending, UpdateExeVolatile), fichiers à remplacer au démarrage
# (PendingFileRenameOperations), changement de nom du poste, vérification de disque programmée (chkdsk : bit dirty du
# volume ou BootExecute autre que « autocheck autochk * »). Redémarrage programmé par Windows Update (tâches
# \Microsoft\Windows\UpdateOrchestrator\Reboot*, prochaine exécution) en plus de celui programmé par l'outil.
# Lu au plus toutes les 20 s (registre) ; Force = relecture immédiate. Planificateur de tâches (COM) et ouverture de
# chaque volume fixe (bit dirty) : tâche de fond courte, 60 s au plus entre deux lectures (avant : sur le fil d'interface,
# un Planificateur occupé ou un disque en veille bloquait la fenêtre) ; résultat repris à la lecture suivante.
$RebootSchedScript = @'
$chk = [Collections.Generic.List[string]]::new()
foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
    $l = $d.Name.TrimEnd('\')
    try {
        $h = [_OlivM.VolDirty]::CreateFile("\\.\$l", 0, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
        try { $o = [uint32]0; $r = [uint32]0; if (-not $h.IsInvalid -and [_OlivM.VolDirty]::DeviceIoControl($h, 0x90078, [IntPtr]::Zero, 0, [ref]$o, 4, [ref]$r, [IntPtr]::Zero) -and ($o -band 1)) { $chk.Add($l) } } finally { $h.Dispose() }
    } catch { Write-Ignored "Bit dirty de $l" $_ }
}
# redémarrage programmé par Windows Update (Paramètres > Planifier le redémarrage, ou échéance automatique)
$wuAt = $null
try {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    foreach ($t in @($svc.GetFolder('\Microsoft\Windows\UpdateOrchestrator').GetTasks(1))) {
        if ("$($t.Name)" -notmatch '^Reboot' -or -not $t.Enabled) { continue }
        $n = [DateTime]$t.NextRunTime
        if ($n.Year -gt 2000 -and $n -gt [DateTime]::Now -and (-not $wuAt -or $n -lt $wuAt)) { $wuAt = $n }
    }
} catch { Write-Ignored 'Tâches UpdateOrchestrator (redémarrage programmé)' $_ }
$Sync.RebootSched = @{ At = [DateTime]::Now; Chk = @($chk); WuAt = $wuAt }
'@
# lecture d'arrière-plan arrivée : état relu au prochain appel (Accueil rafraîchi chaque seconde, alertes)
$BgJobDone['Reboot'] = { $Sync.RebootState = $null }
function Start-RebootSchedRead([bool]$Force) {
    $s = $Sync.RebootSched
    $age = $(if ($s) { ([DateTime]::Now - $s.At).TotalSeconds } else { [double]::MaxValue })
    if ($BgJobs.ContainsKey('Reboot') -or $age -lt $(if ($Force) { 5 } else { 60 })) { return }
    Start-BgJob 'Reboot' $RebootSchedScript
}
function Get-RebootState([switch]$Force) {
    if (-not $Force -and $Sync.RebootState -and ([DateTime]::Now - $Sync.RebootState.At).TotalSeconds -lt 20) { return $Sync.RebootState }
    try { Start-RebootSchedRead ([bool]$Force) } catch { Write-Ignored 'Lecture du redémarrage programmé' $_ }
    $why = [Collections.Generic.List[string]]::new()
    $cbs = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing'
    $wu = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate'
    # une ligne par source, avec son origine exacte (affichée telle quelle dans l'Accueil)
    if (Test-RegKey "$cbs\RebootPending") { $why.Add('Windows Update / composants Windows (CBS\RebootPending)') }
    if (Test-RegKey "$wu\Auto Update\RebootRequired") { $why.Add('Windows Update (Auto Update\RebootRequired)') }
    # Services\Pending : clé souvent présente vide en permanence ; comptée seulement si un service y est inscrit
    $sp = Open-RegKey "$wu\Services\Pending"; if ($sp) { try { if ($sp.SubKeyCount -gt 0) { $why.Add('Windows Update (service d''installation en attente : Services\Pending)') } } finally { $sp.Close() } }
    if ([int]('0' + (Get-RegValue 'HKLM\SOFTWARE\Microsoft\Updates\UpdateExeVolatile' 'Flags')) -ne 0) { $why.Add('programme d''installation Microsoft (UpdateExeVolatile)') }
    $wr = @($Sync.WuPending.Reboot | Where-Object { $_ })
    if ($wr.Count) { $why.Add('Windows Update : ' + ((@($wr | ForEach-Object { if ($_.KB) { $_.KB } else { "$($_.Title)" } }) | Select-Object -Unique) -join ', ') + ' ' + (Get-Plural $wr.Count 'installée, finalisée au redémarrage' 'installées, finalisées au redémarrage')) }
    if ($Sync.OemReboot -or $Sync.OemRebootKeep) { $why.Add('mises à jour constructeur installées') }
    if ($Sync.GpuBoot.Count) { foreach ($x in @(Get-GpuBootWhy)) { $why.Add($x) } }
    # réglages appliqués par l'application qui prennent effet au redémarrage (barre des réglages en attente) : même
    # réponse sur l'Accueil (avant : « Aucun redémarrage en attente » sous la barre « Redémarrage du poste nécessaire »)
    $tr = @(@($TweakRows) + @($StartupRows) | Where-Object { $_ -and $_.Pending -eq 'R' }).Count
    if ($tr) { $why.Add(('{0} {1} de l''application, pris en compte au redémarrage' -f $tr, (Get-Plural $tr 'réglage' 'réglages'))) }
    # PendingFileRenameOperations : paires (source, destination) ; destination vide = simple suppression de fichier temporaire
    # au démarrage (restes d'installation Windows Installer *.rbf dans Config.Msi, fichiers temporaires), sans redémarrage
    # nécessaire : seules les substitutions de fichiers (destination renseignée) comptent, avec le programme concerné
    $pfr = @((Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations'))
    $rep = [Collections.Generic.List[string]]::new()
    for ($i = 0; $i + 1 -lt $pfr.Count; $i += 2) {
        $dst = "$($pfr[$i + 1])" -replace '^!', '' -replace '^\\\?\?\\', ''
        if (-not $dst.Trim()) { continue }
        $who = $(if ($dst -match '(?i)\\Program Files( \(x86\))?\\([^\\]+)') { $Matches[2] } elseif ($dst -match '(?i)\\Windows\\(System32|SysWOW64)\\drivers\\') { 'pilote Windows' } elseif ($dst -match '(?i)\\Windows\\') { 'fichier système Windows' } elseif ($dst -match '(?i)\\ProgramData\\([^\\]+)') { $Matches[1] } else { Split-Path $dst -Leaf })
        if (-not $rep.Contains($who)) { $rep.Add($who) }
    }
    if ($rep.Count) { $why.Add('fichiers en cours d''utilisation à remplacer au démarrage : ' + (@($rep | Select-Object -First 3) -join ', ') + $(if ($rep.Count -gt 3) { ' et {0} {1}' -f ($rep.Count - 3), (Get-Plural ($rep.Count - 3) 'autre' 'autres') } else { '' })) }
    $cn1 = Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName' 'ComputerName'; $cn2 = Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' 'ComputerName'
    if ($cn1 -and $cn2 -and $cn1 -ne $cn2) { $why.Add("nouveau nom du poste ($cn2)") }
    # vérification de disque : bit dirty (chkdsk /f programmé sur un volume en cours d'utilisation) ou BootExecute modifié (chkntfs)
    # volumes : dernière lecture d'arrière-plan (Start-RebootSchedRead)
    $sched = $Sync.RebootSched
    $chk = [Collections.Generic.List[string]]::new()
    if ($sched) { foreach ($l in @($sched.Chk)) { if ($l) { $chk.Add("$l") } } }
    foreach ($b in @((Get-RegValue 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager' 'BootExecute'))) {
        if ("$b" -match '(?i)autochk' -and "$b".Trim() -notmatch '(?i)^autocheck\s+autochk\s+\*$' -and "$b" -match '([A-Za-z]:)') { if (-not $chk.Contains($Matches[1].ToUpper())) { $chk.Add($Matches[1].ToUpper()) } }
    }
    if ($chk.Count) { $why.Add('vérification du disque (chkdsk) sur ' + ($chk -join ', ')) }
    $wuAt = $(if ($sched -and $sched.WuAt -and $sched.WuAt -gt [DateTime]::Now) { $sched.WuAt } else { $null })
    $Sync.RebootState = @{ At = [DateTime]::Now; Why = @($why); WuAt = $wuAt; Chk = @($chk) }
    $Sync.RebootState
}
function Invoke-ScheduledReboot([int]$Seconds, [string]$Reason = 'pour finaliser les mises à jour') {
    $sd = "$env:windir\System32\shutdown.exe"
    try { Start-Process -FilePath $sd -ArgumentList '/a' -WindowStyle Hidden -Wait } catch {}
    $at = [DateTime]::Now.AddSeconds($Seconds)
    $msg = $(if ($Seconds -le 60) { "Redémarrage du poste $Reason." } else { 'Redémarrage du poste programmé à {0:HH:mm} {1}. Enregistrer vos documents avant cette heure.' -f $at, $Reason })
    $p = Start-Process -FilePath $sd -ArgumentList @('/r', '/t', "$Seconds", '/d', 'p:2:17', '/c', "`"$msg`"") -WindowStyle Hidden -Wait -PassThru
    if ($p.ExitCode -ne 0) {
        Write-UiLog "Programmation du redémarrage impossible (shutdown.exe, code $($p.ExitCode))." 'ERROR'
        Show-Info "Programmation du redémarrage impossible.`n`nshutdown.exe a renvoyé le code $($p.ExitCode)." 'Error'
        return
    }
    $Sync.RebootAt = $at; Save-RebootAt; Show-RebootCountdown
    # file d'attente bloquée tant que le redémarrage est programmé : bandeau mis à jour
    try { Update-QueueInfo } catch { Write-Ignored 'File d''attente' $_ }
    Write-UiLog $(if ($Seconds -le 60) { 'Redémarrage du poste lancé.' } else { 'Redémarrage du poste programmé à {0:dd/MM/yyyy HH:mm}.' -f $at })
    if (-not $Sync.AutoReboot) {
        Add-SessionEvent 'Redémarrage' $(if ($Seconds -le 60) { 'Redémarrage du poste' } else { 'Redémarrage programmé' }) $(if ($Seconds -le 60) { 'lancé' } else { '{0:dd/MM HH:mm}' -f $at }) 'info' $Reason
    }
    $Sync.WuShown = $null
}
# Heure saisie : 20:00, 20h, 20h30, 7 -> prochaine occurrence (demain si l'heure est passée)
function ConvertTo-RebootTime([string]$Text) {
    if ("$Text".Trim() -notmatch '^\s*(\d{1,2})\s*(?:[:hH.]\s*(\d{0,2}))?\s*$') { return $null }
    $h = [int]$Matches[1]; $m = $(if ($Matches[2]) { [int]$Matches[2] } else { 0 })
    if ($h -gt 23 -or $m -gt 59) { return $null }
    $t = [DateTime]::Today.AddHours($h).AddMinutes($m)
    if ($t -le [DateTime]::Now.AddMinutes(1)) { $t = $t.AddDays(1) }
    $t
}
# Sélecteur d'heure façon Windows 11 : champ « HH | mm » qui ouvre deux colonnes défilantes (heures, minutes par 5),
# bande de sélection fixe au centre, molette = 1 cran, clic = centrer la valeur, valider / annuler en bas.
$TimePickXaml = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="220" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8">
  <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="3" Opacity="0.28"/></Border.Effect>
  <Grid>
    <Grid.RowDefinitions><RowDefinition Height="280"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Border Grid.ColumnSpan="2" Height="40" VerticalAlignment="Center" Margin="4,0" CornerRadius="4" Background="{DynamicResource AccentBrush}" Opacity="0.22" IsHitTestVisible="False"/>
    <ScrollViewer x:Name="SvH" VerticalScrollBarVisibility="Hidden" CanContentScroll="False"><StackPanel x:Name="ColH" Margin="0,120,0,120"/></ScrollViewer>
    <ScrollViewer x:Name="SvM" Grid.Column="1" VerticalScrollBarVisibility="Hidden" CanContentScroll="False"><StackPanel x:Name="ColM" Margin="0,120,0,120"/></ScrollViewer>
    <Border Grid.Column="1" Width="1" HorizontalAlignment="Left" Background="{DynamicResource LineBrush}"/>
    <Grid Grid.Row="1" Grid.ColumnSpan="2">
      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
      <Border Grid.ColumnSpan="2" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
      <Button x:Name="Ok" Style="{DynamicResource IconBtn}" Width="Auto" Margin="4" Height="36" HorizontalAlignment="Stretch" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" Content="&#xE8FB;" ToolTip="Valider"/>
      <Button x:Name="No" Grid.Column="1" Style="{DynamicResource IconBtn}" Width="Auto" Margin="4" Height="36" HorizontalAlignment="Stretch" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" Content="&#xE711;" ToolTip="Annuler"/>
    </Grid>
  </Grid>
</Border>
'@
function New-TimePicker([int]$H, [int]$M, [scriptblock]$OnChange) {
    $tp = @{ H = $H; M = $M; OnChange = $OnChange }
    # champ affiché : deux cases séparées par un trait, comme le contrôle Windows
    $btn = [Windows.Controls.Button]::new(); $btn.Style = $Window.FindResource('ActionBtn'); $btn.Width = 158; $btn.Height = 28; $btn.Padding = New-Thickness 0
    $g = [Windows.Controls.Grid]::new(); $g.Width = 150
    foreach ($k in 0..2) {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        if ($k -eq 1) { $cd.Width = [Windows.GridLength]::new(1) }
        [void]$g.ColumnDefinitions.Add($cd)
    }
    $tp.TH = New-Text ''; $tp.TM = New-Text ''
    foreach ($t in $tp.TH, $tp.TM) { $t.FontSize = 13; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center' }
    $sep = [Windows.Controls.Border]::new(); $sep.Height = 16; $sep.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
    [Windows.Controls.Grid]::SetColumn($sep, 1); [Windows.Controls.Grid]::SetColumn($tp.TM, 2)
    [void]$g.Children.Add($tp.TH); [void]$g.Children.Add($sep); [void]$g.Children.Add($tp.TM)
    $btn.Content = $g
    $pop = [Windows.Controls.Primitives.Popup]::new(); $pop.StaysOpen = $false; $pop.AllowsTransparency = $true; $pop.PopupAnimation = 'Fade'
    $pop.PlacementTarget = $btn; $pop.Placement = 'Center'; $pop.VerticalOffset = 20
    $pb = [Windows.Markup.XamlReader]::Parse($TimePickXaml); $pb.Resources.MergedDictionaries.Add($Window.Resources); $pb.Margin = New-Thickness 12
    $pop.Child = $pb
    $tp.Pop = $pop; $tp.SvH = $pb.FindName('SvH'); $tp.SvM = $pb.FindName('SvM')
    foreach ($col in @(@{ P = $pb.FindName('ColH'); N = 24; S = 1; Sv = $tp.SvH }, @{ P = $pb.FindName('ColM'); N = 12; S = 5; Sv = $tp.SvM })) {
        for ($i = 0; $i -lt $col.N; $i++) {
            $t = New-Text ('{0:00}' -f ($i * $col.S)); $t.Height = 40; $t.FontSize = 14; $t.TextAlignment = 'Center'; $t.Padding = New-Thickness 0 10 0 0
            $t.Background = [Windows.Media.Brushes]::Transparent; $t.Cursor = [Windows.Input.Cursors]::Hand; $t.Tag = @{ Sv = $col.Sv; I = $i }
            $t.Add_MouseLeftButtonUp({ param($s, $e) $s.Tag.Sv.ScrollToVerticalOffset($s.Tag.I * 40) })
            [void]$col.P.Children.Add($t)
        }
        $col.Sv.Add_PreviewMouseWheel({ param($s, $e)
            $s.ScrollToVerticalOffset([math]::Round($s.VerticalOffset / 40) * 40 - [math]::Sign($e.Delta) * 40)
            $e.Handled = $true
        })
    }
    $pb.FindName('Ok').Tag = $tp; $pb.FindName('No').Tag = $tp; $btn.Tag = $tp; $pop.Tag = $tp
    $pb.FindName('Ok').Add_Click({
        param($s, $e) $tp = $s.Tag
        $tp.H = [int][math]::Round($tp.SvH.VerticalOffset / 40); $tp.M = 5 * [int][math]::Round($tp.SvM.VerticalOffset / 40)
        Set-TimePickerText $tp; $tp.Pop.IsOpen = $false; if ($tp.OnChange) { & $tp.OnChange }
    })
    $pb.FindName('No').Add_Click({ param($s, $e) $s.Tag.Pop.IsOpen = $false })
    $btn.Add_Click({ param($s, $e) $s.Tag.Pop.IsOpen = $true })
    # positionnement des colonnes une fois la fenêtre surgissante mesurée
    $pop.Add_Opened({
        param($s, $e) $tp = $s.Tag
        $a = { $tp.SvH.ScrollToVerticalOffset($tp.H * 40); $tp.SvM.ScrollToVerticalOffset([math]::Floor($tp.M / 5) * 40) }.GetNewClosure()
        [void]$s.Child.Dispatcher.BeginInvoke([Action]$a, [Windows.Threading.DispatcherPriority]::Loaded)
    })
    Set-TimePickerText $tp
    $tp.Root = [Windows.Controls.Grid]::new(); [void]$tp.Root.Children.Add($btn); [void]$tp.Root.Children.Add($pop)
    $tp
}
function Set-TimePickerText($Tp) { $Tp.TH.Text = '{0:00}' -f $Tp.H; $Tp.TM.Text = '{0:00}' -f $Tp.M }
function Set-TimePickerValue($Tp, [DateTime]$T) {
    $m = [math]::Ceiling($T.Minute / 5) * 5; $h = $T.Hour; if ($m -ge 60) { $m = 0; $h = ($h + 1) % 24 }
    $Tp.H = $h; $Tp.M = $m; Set-TimePickerText $Tp; if ($Tp.OnChange) { & $Tp.OnChange }
}
# $Intro : raison affichée en titre (« Mise à jour installée : ... ») ; $Reason : fin du message Windows à l'utilisateur
function Request-Reboot([string]$Intro, [string]$Reason = 'pour finaliser les mises à jour') {
    # tâche ou installation en cours, ou action en file d'attente : ni question ni redémarrage maintenant, demande reportée
    # à la fin de toute la file (Complete-RunChain). Avant : redémarrage dans 2 min programmé à la fin des mises à jour
    # Windows, puis installation constructeur (BIOS) lancée et coupée par le redémarrage
    if (Test-RebootDefer $RunQueue.Count (Test-RunBusy)) {
        $Sync.RebootDeferred = @(@($Sync.RebootDeferred | Where-Object { $_ }) + @(@{ Intro = $(if ($Intro) { $Intro } else { 'Redémarrage du poste demandé.' }); Reason = $Reason }))
        Write-UiLog 'Redémarrage du poste : proposé à la fin des actions en cours et en file d''attente (aucun redémarrage avant).' 'WARN'
        Show-Toast 'Redémarrage proposé à la fin des actions en cours' $false
        return
    }
    # demandes reportées par les éléments précédents de la chaîne : une seule question
    if ($Intro -and $Sync.RebootDeferred) {
        $m = Get-DeferredReboot (@($Sync.RebootDeferred) + @(@{ Intro = $Intro; Reason = $Reason })); $Sync.RebootDeferred = $null
        $Intro = $m.Intro; $Reason = $m.Reason
    }
    # « Redémarrer à la fin si nécessaire » coché : redémarrage dans 2 min sans question (annulable depuis le bandeau du compte à rebours)
    if ($Intro -and $Sync.AutoReboot) {
        Invoke-ScheduledReboot 120 $Reason
        Add-SessionEvent 'Redémarrage' 'Redémarrage automatique programmé' ('{0:HH:mm}' -f [DateTime]::Now.AddMinutes(2)) 'info' $Intro
        Send-AppNotification 'Redémarrage dans 2 minutes' "$Intro Enregistrer les documents ouverts." 'Warning' ([TimeSpan]::FromMinutes(5))
        return
    }
    $now = [DateTime]::Now
    $sp = [Windows.Controls.StackPanel]::new()
    $row = [Windows.Controls.StackPanel]::new(); $row.Orientation = 'Horizontal'
    $lb = New-Text 'Personnalisé'; $lb.VerticalAlignment = 'Center'; $lb.Margin = New-Thickness 0 0 12 0; $lb.FontWeight = [Windows.FontWeights]::SemiBold
    [void]$row.Children.Add($lb)
    $pv = New-Text '' 'Muted'; $pv.Margin = New-Thickness 162 10 0 0
    $ctx = @{ Prev = $pv; Tp = $null }
    $upd = {
        $t = ConvertTo-RebootTime ('{0}:{1:00}' -f $ctx.Tp.H, $ctx.Tp.M)
        $d = $(if ($t.Date -eq [DateTime]::Today) { "aujourd'hui" } else { 'demain' }); $span = $t - [DateTime]::Now
        $ctx.Prev.Text = 'Redémarrage {0} à {1:HH:mm} (dans {2})' -f $d, $t, $(if ($span.TotalMinutes -lt 60) { '{0} min' -f [math]::Ceiling($span.TotalMinutes) } else { '{0} h {1:00}' -f [math]::Floor($span.TotalHours), $span.Minutes })
    }.GetNewClosure()
    # valeur proposée : 17:30 si pas encore passée, sinon 12:30 (le lendemain)
    $late = $now.TimeOfDay -ge [TimeSpan]::new(17, 29, 0)
    $ctx.Tp = New-TimePicker $(if ($late) { 12 } else { 17 }) 30 $upd
    [void]$row.Children.Add($ctx.Tp.Root)
    # raccourcis sur une 2e ligne, alignés sous le sélecteur : positionnent le sélecteur
    $row2 = [Windows.Controls.WrapPanel]::new(); $row2.Margin = New-Thickness 0 8 0 0
    $ql = New-Text 'Raccourcis' 'Muted'; $ql.VerticalAlignment = 'Center'; $ql.Margin = New-Thickness 0 0 12 0
    [void]$row2.Children.Add($ql)
    foreach ($q in @(@{ T = 'Dans 1 h'; A = 60 }, @{ T = '12:30'; H = 12; M = 30 }, @{ T = '17:30'; H = 17; M = 30 })) {
        $qb = New-Button $q.T
        $qb.MinWidth = 0
        $qb.Width = 76
        $qb.Height = 28
        $qb.Margin = New-Thickness 0 0 6 0
        $qb.Padding = New-Thickness 10 0 10 0
        $qb.Tag = @{ Q = $q; Tp = $ctx.Tp }
        $qb.Add_Click({ param($s, $e)
            $q = $s.Tag.Q
            $t = $(if ($q.A) { [DateTime]::Now.AddMinutes($q.A) } else { [DateTime]::Today.AddHours($q.H).AddMinutes($q.M) })
            Set-TimePickerValue $s.Tag.Tp $t
        })
        [void]$row2.Children.Add($qb)
    }
    # colonne d'étiquettes de même largeur sur les 2 lignes
    $lb.Width = 150; $ql.Width = 150
    [void]$sp.Children.Add($row); [void]$sp.Children.Add($row2); [void]$sp.Children.Add($pv)
    & $upd
    $b = @(@{ T = $(if ($Intro) { 'Plus tard' } else { 'Annuler' }); V = $null; C = $true }, @{ T = 'Maintenant'; V = 'now'; S = 'WarnBtn' }, @{ T = 'Programmer'; V = 'at'; S = 'PrimaryBtn'; D = $true })
    $msg = $(if ($Intro) { "$Intro`n`nQuand redémarrer le poste ? L'utilisateur sera prévenu par Windows. Les documents non enregistrés au moment du redémarrage seront perdus." } else { "Quand redémarrer le poste ?`n`nL'utilisateur sera prévenu par Windows. Les documents non enregistrés au moment du redémarrage seront perdus." })
    $r = Show-Dialog $msg $(if ($Intro) { 'Warn' } else { 'Question' }) $b $null $null 0 $sp
    # maintenant : délai nul côté application (shutdown /t 0) ; reste le temps que Windows ferme les programmes, affiché par le compte à rebours
    if ($r -eq 'now') { Invoke-ScheduledReboot 0 $Reason }
    elseif ($r -eq 'at') {
        $t = ConvertTo-RebootTime ('{0}:{1:00}' -f $ctx.Tp.H, $ctx.Tp.M)
        if ($t) { Invoke-ScheduledReboot ([int][math]::Ceiling(($t - [DateTime]::Now).TotalSeconds)) $Reason }
    }
    elseif ($Intro) { Write-UiLog 'Redémarrage reporté : à faire plus tard.' 'WARN' }
}
# Compte à rebours visible du redémarrage lancé ou programmé par l'application : bandeau d'activité « Redémarrage du poste
# dans 1:45 (à 10:32) » avec Annuler, mis à jour chaque seconde ; à l'échéance « Windows ferme les programmes... »
# 2.0 b33 : seul message et seul bouton « Annuler le redémarrage » de l'application (avant : aussi un bouton dans la carte
# Mises à jour Windows, et « Redémarrage du poste nécessaire » en plus dans le bandeau des réglages) ; bandeau du modèle
# commun (New-NoticeRow), avec dessous ce que le redémarrage finalisera
$RebootUI = @{}
function Test-RebootPlanned { [bool]($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now.AddMinutes(-5)) }
# ce que finalise le redémarrage programmé : réglages « au redémarrage », mises à jour Windows installées
function Format-RebootFinalize([int]$Settings, [int]$Updates) {
    $p = @()
    if ($Updates) { $p += '{0} {1}' -f $Updates, (Get-Plural $Updates 'mise à jour Windows' 'mises à jour Windows') }
    if ($Settings) { $p += '{0} {1}' -f $Settings, (Get-Plural $Settings 'réglage' 'réglages') }
    $(if ($p.Count) { 'Finalise : ' + ($p -join ', ') + '. Enregistrer vos documents avant.' } else { 'Enregistrer vos documents avant.' })
}
function Show-RebootCountdown {
    $at = $Sync.RebootAt
    if (-not $at) {
        if ($RebootUI.Row -and $Ui.BgList) { [void]$Ui.BgList.Children.Remove($RebootUI.Row); $RebootUI.Row = $null; $RebootUI.Text = $null; Update-BgBarVisibility }
        if ($RebootUI.Timer) { $RebootUI.Timer.Stop() }
        # réglages « au redémarrage » de nouveau signalés dans le bandeau des réglages
        try { Update-PendingBar } catch { Write-Ignored 'Bandeau des réglages en attente' $_ }
        return
    }
    if (-not $Ui.BgList) { return }
    if (-not $RebootUI.Row) {
        $n = New-NoticeRow 'Warn' 0xE777 $null
        $RebootUI.Cancel = Add-NoticeButton $n 'Annuler le redémarrage' { Stop-ScheduledReboot; Show-WuPending }
        $RebootUI.Text = $n.Title; $RebootUI.Sub = $n.Sub
        $RebootUI.Row = $n.Row; $Ui.BgList.Children.Insert(0, $n.Row); $Ui.BgBar.Visibility = 'Visible'
    }
    if (-not $RebootUI.Timer) {
        $RebootUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $RebootUI.Timer.Interval = [TimeSpan]::FromSeconds(1)
        $RebootUI.Timer.Add_Tick({ try { Update-RebootCountdown } catch { Write-Ignored 'Compte à rebours du redémarrage' $_ } })
    }
    Update-RebootCountdown; $RebootUI.Timer.Start()
    try { Update-PendingBar } catch { Write-Ignored 'Bandeau des réglages en attente' $_ }
}
function Update-RebootCountdown {
    $at = $Sync.RebootAt; if (-not $at -or -not $RebootUI.Text) { return }
    $w = $Sync.WuPending
    $sub = Format-RebootFinalize ([int]$Sync.PendingR) $(if ($w -and -not $w.Error) { @($w.Reboot | Where-Object { $_ }).Count } else { 0 })
    if ($RebootUI.Sub.Text -ne $sub) { $RebootUI.Sub.Text = $sub }
    $left = $at - [DateTime]::Now
    if ($left.TotalSeconds -le 0) {
        $RebootUI.Text.Text = 'Redémarrage du poste en cours : Windows ferme les programmes ouverts (un document non enregistré peut le retarder).'
        $RebootUI.Cancel.Visibility = 'Collapsed'; return
    }
    $RebootUI.Cancel.Visibility = 'Visible'
    $rest = $(if ($left.TotalHours -ge 1) { '{0} h {1:00}' -f [math]::Floor($left.TotalHours), $left.Minutes } else { '{0}:{1:00}' -f [math]::Floor($left.TotalMinutes), $left.Seconds })
    $RebootUI.Text.Text = 'Redémarrage du poste dans {0} ({1})' -f $rest, $(if ($at.Date -eq [DateTime]::Today) { 'à {0:HH:mm:ss}' -f $at } else { 'le {0:dd/MM à HH:mm}' -f $at })
}
# code de retour de shutdown /a lu : 0 = annulé, 1116 = aucun arrêt en cours (déjà annulé ailleurs) ; autre code : le
# redémarrage reste programmé, compte à rebours gardé et erreur affichée (avant : « annulé » annoncé dans tous les cas)
function Stop-ScheduledReboot {
    $rc = -1
    try { $rc = (Start-Process -FilePath "$env:windir\System32\shutdown.exe" -ArgumentList '/a' -WindowStyle Hidden -Wait -PassThru).ExitCode }
    catch { Write-Ignored 'Annulation du redémarrage programmé (shutdown /a)' $_ }
    if ($rc -notin 0, 1116) {
        Write-UiLog ('Annulation du redémarrage programmé refusée par Windows (code {0}) : le redémarrage reste prévu.' -f $rc) 'ERROR'
        Show-Info ("Le redémarrage programmé n'a pas pu être annulé (code $rc) : il reste prévu.`n`nEnregistrer le travail en cours.") 'Error'
        return
    }
    $Sync.RebootAt = $null; $Sync.WuShown = $null; Save-RebootAt; Show-RebootCountdown
    # file d'attente débloquée : suite lancée par le minuteur (Watch-Oem)
    try { Update-QueueInfo } catch { Write-Ignored 'File d''attente' $_ }
    Write-UiLog 'Redémarrage programmé annulé.'
    Add-SessionEvent 'Redémarrage' 'Redémarrage programmé' 'annulé' 'warn'
}
# Recherche Windows Update en ligne (bouton Rechercher de la carte, ou « Tout rechercher »)
function Start-WuOnlineSearch {
    # mode en ligne lu par Start-WuSearch : remis à sa valeur d'avant si la recherche ne démarre pas (avant : « recherche
    # en ligne... » affiché pendant la lecture locale du démarrage)
    $was = $Sync.WuOnline; $Sync.WuOnline = $true
    $prev = $Sync.WuPending
    if (Start-WuSearch) { $Sync.WuPrev = $prev; $Sync.WuPending = $null; $Sync.WuShown = $null; Show-WuPending; return $true }
    $Sync.WuOnline = $was
    Write-UiLog 'Recherche Windows Update impossible pour l''instant : une recherche ou une tâche est déjà en cours.' 'WARN'
    $false
}
# « Tout rechercher » : Windows Update + mises à jour constructeur (outil du constructeur et pilotes Windows Update) en parallèle ;
# une recherche déjà en cours est laissée telle quelle
function Start-AllUpdateSearch {
    if ($Sync.Running) { return }
    if (-not $Sync.WuSearching) { [void](Start-WuOnlineSearch) }
    if (-not $Sync.OemRunning -and -not $Sync.OemInstalling) { Start-OemScan }
    if (-not $Sync.OemInstalling) { Start-GpuScan }
}
function Update-WuButton {
    if (-not $InfoUI.WuSearchBtn) { return }
    $busy = [bool]$Sync.WuSearching
    # Rechercher sous la liste seulement s'il n'y a rien à installer ; sinon l'icône de l'en-tête suffit
    # gros bouton seulement tant qu'aucune recherche n'a abouti (résultat lisible : l'icône de l'en-tête suffit)
    $known = $Sync.WuPending -and -not $Sync.WuPending.Error
    $InfoUI.WuSearchBtn.Visibility = $(if (($busy -and -not $Sync.WuCancel) -or $known -or "$($InfoUI.WuBtn.Visibility)" -eq 'Visible') { 'Collapsed' } else { 'Visible' })
    if ($InfoUI.WuRefreshBtn) {
        $InfoUI.WuRefreshBtn.Visibility = $(if ("$($InfoUI.WuSearchBtn.Visibility)" -eq 'Visible') { 'Collapsed' } else { 'Visible' })
        $InfoUI.WuRefreshBtn.IsEnabled = -not $busy -and -not $Sync.Running -and -not $Sync.OemInstalling
    }
    $InfoUI.WuSearchBtn.IsEnabled = -not $busy -and -not $Sync.Running -and -not $Sync.OemInstalling
    Update-WuPauseButton
}
$WuScanFile = Join-Path (Get-LogPath 'Etat') 'wu-recherche.txt'
$Sync.WuOwnLast = $null
try {
    if (Test-Path -LiteralPath $WuScanFile) {
        $Sync.WuOwnLast = [DateTime]::Parse([IO.File]::ReadAllText($WuScanFile).Trim(), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
    }
} catch {
    Write-Ignored 'Lecture de la dernière recherche Windows Update' $_
}
# Installation : rien de coché = tout installer ; au moins 1 case cochée = la sélection seule
function Get-WuChecked { @($Sync.WuPending.Items | Where-Object { $_ -and $_.Id -and $InfoUI.WuSel -and $InfoUI.WuSel[$_.Id] }) }
function Get-WuSelection {
    $chk = @(Get-WuChecked)
    if ($chk.Count) { return $chk }
    @($Sync.WuPending.Items | Where-Object { $_ })
}
function Update-WuInstallButton {
    if (-not $InfoUI.WuBtn) { return }
    $all = @($Sync.WuPending.Items | Where-Object { $_ })
    $InfoUI.WuBtn.Content = Get-InstallLabel $all.Count @(Get-WuChecked).Count
    $InfoUI.WuBtn.IsEnabled = $all.Count -gt 0 -and -not (Test-WuInstallBusy)
}
# Libellé court d'une mise à jour Windows (titre complet en info-bulle) : produit et version.
# Retirés : n° KB (« KB2267602 », « 2267602 Ko » des titres français), « (version ...) » repris à part, canal de diffusion
# (« - Canal actuel (large) »), architecture (« pour les systèmes x64 »). Antivirus Microsoft Defender : « Mise à jour de
# la sélection disjointe pour Microsoft Defender Antivirus » (traduction de Security Intelligence Update) > « Microsoft
# Defender Antivirus (définitions) ». Pas de taille : MaxDownloadSize n'est qu'un maximum (1,5 Go pour un delta de quelques Mo).
function Get-WuShortTitle($X) {
    $t = "$($X.Title)"; $ver = ''
    if ($t -match '\((?i:version)\s+([\d.]+)\)') { $ver = $Matches[1] }
    if ($t -match '(?i)Microsoft Defender Antivirus' -and $t -match '(?i)s.lection disjointe|renseignements de s.curit.|security intelligence|d.finitions?') { $t = 'Microsoft Defender Antivirus (définitions)' }
    else {
        $t = $t -replace '\s*\((?i:version)[^)]*\)', '' -replace '\s*\(?\bKB\d{6,8}\)?', '' -replace '\s*[-\u2013]?\s*\b\d{6,8}\s*Ko\b', ''
        $t = $t -replace '\s*[-\u2013]\s*(Canal|Current Channel|Channel)\b.*$', '' -replace '(?i)\s+(pour les systèmes|for)\s+(x64|x86|arm64)(-based systems)?\b', ''
        $t = $t.Trim(' ', '-', [char]0x2013)
    }
    $parts = @($t)
    if ($ver) { $parts += "version $ver" }
    $parts -join '  ·  '
}
function Show-WuPending {
    $w = $Sync.WuPending
    $InfoUI.WuPanel.Children.Clear()
    $InfoUI.WuBtn.Visibility = 'Collapsed'; Update-WuButton
    $hasRb = $w -and -not $w.Error -and @($w.Reboot | Where-Object { $_ }).Count
    # 2.0 b36 : redémarrage programmé par l'application OU par Windows Update (avant : « Programmer un redémarrage » proposé
    # alors que la fiche du PC affichait « Redémarrage programmé à 03:00 par Windows Update »)
    $planned = [bool]($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now)
    if (-not $planned -and $hasRb) { try { $planned = [bool](Get-RebootState).WuAt } catch { Write-Ignored 'Redémarrage programmé par Windows Update' $_ } }
    $InfoUI.WuRebootBtn.Visibility = $(if ($hasRb -and -not $planned) { 'Visible' } else { 'Collapsed' })
    if (-not $w) {
        if ($Sync.WuCancel -or -not $Sync.WuSearching) { Add-StateLine $InfoUI.WuPanel $(if ($Sync.WuCancel) { 'Recherche annulée' } elseif ($Sync.WuSearchDeferred) { 'Nouvelle lecture de Windows Update après les mises à jour constructeur' } else { 'Lecture de Windows Update...' }) 'MutedBrush' }
        else { Add-StateLine $InfoUI.WuPanel 'Recherche en cours : avancement en bas de la fenêtre' 'MutedBrush'; Update-WuProgress }
        $InfoUI.WuBtn.IsEnabled = $false; $InfoUI.WuAge.Text = ''; return
    }
    foreach ($it in @($InfoUI.WuHist)) { if ($it) { $hv = Add-KV $InfoUI.WuPanel ("$($it.K)" -replace '^Dernière mise à jour ', 'Dernière ') $it.V $it.B; if ($it.T) { $hv.ToolTip = $it.T }; Add-IgnoreMenu $hv $it } }
    # suspension en cours : signalée par la tuile de la vue d'ensemble, à ignorer ici si elle est voulue
    $wz = Get-WuPauseItem
    if ($wz) { Add-IgnoreMenu (Add-KV $InfoUI.WuPanel $wz.K $wz.V $wz.B) $wz }
    if ($w.Error) { Add-StateLine $InfoUI.WuPanel ('Lecture impossible : ' + (Format-ErrorText "$($w.Error)")) 'ErrFgBrush'; $InfoUI.WuBtn.IsEnabled = $false; return }
    $rb = @($w.Reboot | Where-Object { $_ })
    if ($rb.Count) {
        # 2.0 b13 : l'alerte « Redémarrage en attente » est la puce en haut de l'Accueil ; ici une ligne neutre, le détail au survol
        $rl = Add-KV $InfoUI.WuPanel 'Au redémarrage' ('{0} {1}' -f $rb.Count, $(if ($rb.Count -gt 1) { 'mises à jour installées, finalisées' } else { 'mise à jour installée, finalisée' }))
        $rl.ToolTip = (@($rb | ForEach-Object { "$($_.Title)" }) -join "`n")
        # 2.0 b35 : heure du redémarrage programmé dans la fiche du PC (pastille) et le bandeau du compte à rebours, plus ici

    }
    $n = @($w.Items).Count
    if ($n -eq 0) { if (-not $rb.Count) { Add-StateLine $InfoUI.WuPanel 'Aucune mise à jour disponible' 'OkFgBrush' } }
    else {
        Add-StateLine $InfoUI.WuPanel ('{0} {1}{2}' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles'), '') 'WarnFgBrush'
        $all = @($w.Items)
        # tout décoché par défaut ; cases cochées conservées d'une recherche à l'autre tant que la mise à jour est proposée
        if (-not $InfoUI.WuSel) { $InfoUI.WuSel = @{} }
        foreach ($k in @($InfoUI.WuSel.Keys)) { if (-not ($all | Where-Object { $_.Id -eq $k })) { $InfoUI.WuSel.Remove($k) } }
        $list = [Windows.Controls.StackPanel]::new(); $list.Margin = New-Thickness 38 0 10 0; [void]$InfoUI.WuPanel.Children.Add($list)
        $more = [Windows.Controls.StackPanel]::new(); $more.Margin = New-Thickness 38 0 10 0
        $InfoUI.WuChecks = [Collections.ArrayList]::new(); $idx = 0
        foreach ($x in $all) {
            $dst = $(if ($idx -lt $ListMax) { $list } else { $more }); $idx++
            $tip = "{0}`n{1}" -f $x.Title, $(if ($x.Done) { 'déjà téléchargée sur ce poste' } else { 'taille réelle sur ce poste : déterminée par Windows au téléchargement' })
            if ($x.Id) {
                $cb = New-HoverCheck $dst (Get-WuShortTitle $x) $tip {
                    foreach ($c in $InfoUI.WuChecks) { $InfoUI.WuSel[$c.Tag] = [bool]$c.IsChecked }
                    Update-WuInstallButton
                }
                $cb.Tag = $x.Id; $cb.IsChecked = [bool]$InfoUI.WuSel[$x.Id]; [void]$InfoUI.WuChecks.Add($cb)
                # clic droit : masquer (Windows Update ne la propose plus, ni ici ni dans Paramètres)
                $cm = [Windows.Controls.ContextMenu]::new(); $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = 'Masquer cette mise à jour'; $mi.Tag = @{ Id = $x.Id; T = $x.Title; Kb = "$($x.KB)"; Rev = [int]$x.Rev }
                $mi.Add_Click({ param($m, $e) Start-WuHide $m.Tag.Id $m.Tag.T $true $false $m.Tag.Kb '' $m.Tag.Rev }); [void]$cm.Items.Add($mi); $cb.ContextMenu = $cm
            } else {
                $v = Add-KV $dst $(if ($x.KB) { $x.KB } else { 'Mise à jour' }) (Get-WuShortTitle $x)
                $v.ToolTip = $tip
                $v.Parent.Parent.Margin = New-Thickness 0 0 0 0
            }
        }
        Add-FoldMore $InfoUI.WuPanel $more $all.Count 'Wu'
        $hn = New-Text 'Clic droit sur une mise à jour pour la masquer, ici et dans Windows Update.' 'Muted'; $hn.Margin = New-Thickness 46 4 10 0; [void]$InfoUI.WuPanel.Children.Add($hn)
    }
    # mises à jour masquées : liste lue à la demande, réaffichage
    $hb = New-Button $(if ($BgJobs.ContainsKey('WuHide')) { 'Mises à jour masquées...' } else { 'Mises à jour masquées' }); $hb.Height = 28; $hb.Padding = New-Thickness 10 0 10 0; $hb.Margin = New-Thickness 46 6 10 0; $hb.HorizontalAlignment = 'Left'
    $hb.ToolTip = 'Mises à jour masquées sur ce poste (ici ou par l''outil de Microsoft), à réafficher'
    $hb.Add_Click({ param($s, $e) $InfoUI.WuHiddenBtn = $s; Start-WuHide $null $null $false }); [void]$InfoUI.WuPanel.Children.Add($hb)
    # bouton affiché seulement s'il existe des mises à jour masquées (comptées en arrière-plan une fois, puis tenues à jour)
    $InfoUI.WuHiddenBtn = $hb; $hb.Visibility = $(if ($Sync.WuHiddenN -gt 0) { 'Visible' } else { 'Collapsed' })
    if ($null -eq $Sync.WuHiddenN -and -not $BgJobs.ContainsKey('WuHide')) { Start-WuHide $null $null $false $true }
    $InfoUI.WuBtn.Visibility = $(if ($n -gt 0) { 'Visible' } else { 'Collapsed' })
    Update-WuInstallButton; Update-WuButton
    Update-WuAge
}
# ---------- Suspension des mises à jour Windows (bouton à côté de Rechercher) : mêmes valeurs que Paramètres > Windows Update >
# Suspendre (HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings, chaînes UTC « yyyy-MM-ddTHH:mm:ssZ »), 35 jours au plus
# comme Windows (support.microsoft.com, « Pause updates in Windows ») ; reprise = valeurs retirées (équivalent du bouton
# Reprendre : méthode non documentée par Microsoft, état relu ensuite pour vérification)
$WuPauseKey = 'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
$WuPauseNames = 'PauseUpdatesStartTime', 'PauseUpdatesExpiryTime', 'PauseFeatureUpdatesStartTime', 'PauseFeatureUpdatesEndTime', 'PauseQualityUpdatesStartTime', 'PauseQualityUpdatesEndTime'
function Get-WuPauseItem {
    $e = Get-WuPauseEnd; if (-not $e) { return }
    $it = @{ K = 'Mises à jour suspendues'; V = 'jusqu''au {0:dd/MM/yyyy}' -f $e; B = 'WarnFgBrush'; End = $e }
    Set-DiagIgnoreList @($it) (Get-DiagIgnore)
    $it
}
function Get-WuPauseEnd {
    $v = "$(Get-RegValue $WuPauseKey 'PauseUpdatesExpiryTime')"; if (-not $v) { return $null }
    try { $t = [DateTime]::Parse($v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal).ToLocalTime() } catch { return $null }
    $(if ($t -gt [DateTime]::Now) { $t } else { $null })
}
# suspension imposée par stratégie de groupe (HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate) : noms des valeurs
# présentes, vide sinon
function Get-WuPolicyPause {
    $p = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    (@('PauseQualityUpdates', 'PauseFeatureUpdates', 'PauseQualityUpdatesStartTime', 'PauseFeatureUpdatesStartTime') | Where-Object { $v = Get-RegValue $p $_; $null -ne $v -and "$v" -ne '' -and "$v" -ne '0' }) -join ', '
}
function Update-WuPauseButton {
    $b = $InfoUI.WuPauseBtn; if (-not $b) { return }
    $end = Get-WuPauseEnd
    $b.Content = $(if ($end) { 'Suspendu jusqu''au {0:dd/MM}  ·  Reprendre' -f $end } else { 'Suspendre' })
    $b.Style = $Window.FindResource($(if ($end) { 'WarnBtn' } else { 'ActionBtn' }))
    $b.ToolTip = $(if ($end) { 'Mises à jour Windows suspendues jusqu''au {0:dd/MM/yyyy à HH:mm} : cliquer pour les reprendre' -f $end } else { 'Suspendre les mises à jour Windows jusqu''à une date (35 jours au plus)' })
    $b.IsEnabled = -not $Sync.Running
}
function Switch-WuPause {
    $end = Get-WuPauseEnd
    if ($end) {
        if (-not (Confirm-Action ("Reprendre les mises à jour Windows ?`n`nElles sont suspendues jusqu'au {0:dd/MM/yyyy à HH:mm}. Windows recommencera à les télécharger et les installer." -f $end))) { return }
        try {
            $k = Open-RegKey $WuPauseKey $true; if ($k) { try { foreach ($n in $WuPauseNames) { $k.DeleteValue($n, $false) } } finally { $k.Close() } }
            # contrôle réel : suspension imposée par stratégie (les valeurs retirées ici ne la lèvent pas). La relecture de
            # PauseUpdatesExpiryTime, valeur qu'on vient de supprimer, réussissait toujours
            $pol = Get-WuPolicyPause
            if ($pol) { throw "suspension imposée par une stratégie de groupe ($pol) : elle ne se lève pas ici" }
            Write-UiLog 'Mises à jour Windows : suspension retirée, Windows Update reprend à sa prochaine vérification.' 'OK'; Add-SessionEvent 'Windows Update' 'Suspension des mises à jour' 'reprise' 'ok'
        } catch { Write-UiLog "Reprise des mises à jour Windows impossible : $($_.Exception.Message)" 'ERROR'; Show-Info "Reprise impossible.`n`n$($_.Exception.Message)`n`nÀ faire dans Paramètres > Windows Update > Reprendre les mises à jour." 'Error' }
        Update-WuPauseButton; return
    }
    $dp = [Windows.Controls.DatePicker]::new(); $dp.Margin = New-Thickness 0 10 0 0; $dp.Width = 220; $dp.HorizontalAlignment = 'Left'
    $dp.DisplayDateStart = [DateTime]::Today.AddDays(1); $dp.DisplayDateEnd = [DateTime]::Today.AddDays(35); $dp.SelectedDate = [DateTime]::Today.AddDays(7)
    $dp.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
    $sp = [Windows.Controls.StackPanel]::new(); [void]$sp.Children.Add($dp)
    $v = Show-Dialog "Suspendre les mises à jour Windows jusqu'au :`n`nDu lendemain à 35 jours au plus (limite de Windows). Elles reprennent seules à la date choisie ; correctifs de sécurité compris pendant la suspension." 'Question' @(@{ T = 'Annuler'; V = 'no'; C = $true }, @{ T = 'Suspendre'; V = 'ok'; S = 'PrimaryBtn' }) $null $null 520 $sp
    if ($sp.Parent) { $sp.Parent.Content = $null }
    if ($v -ne 'ok' -or -not $dp.SelectedDate) { return }
    $d = [DateTime]$dp.SelectedDate
    if ($d -le [DateTime]::Today -or $d -gt [DateTime]::Today.AddDays(35)) { Show-Info 'Date hors limites : du lendemain à 35 jours au plus.' 'Warn'; return }
    try {
        # fin à 23:59 locale de la date choisie, enregistrée en UTC comme Windows
        $fmt = 'yyyy-MM-ddTHH:mm:ssZ'; $now = [DateTime]::UtcNow.ToString($fmt, [Globalization.CultureInfo]::InvariantCulture)
        $to = $d.Date.AddHours(23).AddMinutes(59).ToUniversalTime().ToString($fmt, [Globalization.CultureInfo]::InvariantCulture)
        foreach ($n in $WuPauseNames) { Set-RegValueDirect $WuPauseKey $n $(if ($n -match 'Start') { $now } else { $to }) 'String' }
        $e = Get-WuPauseEnd; if (-not $e) { throw 'valeurs écrites mais suspension non relue' }
        # valeurs de Paramètres > Windows Update relues ; prises en compte par le service à sa prochaine vérification
        Write-UiLog ('Mises à jour Windows : suspension enregistrée jusqu''au {0:dd/MM/yyyy à HH:mm} (appliquée par Windows Update à sa prochaine vérification).' -f $e) 'OK'; Add-SessionEvent 'Windows Update' 'Suspension des mises à jour' ('jusqu''au {0:dd/MM/yyyy}' -f $e) 'warn'
    } catch { Write-UiLog "Suspension des mises à jour Windows impossible : $($_.Exception.Message)" 'ERROR'; Show-Info "Suspension impossible.`n`n$($_.Exception.Message)" 'Error' }
    Update-WuPauseButton
}

# ---------- Masquer / réafficher une mise à jour, dans l'application et dans Windows Update (Set-WuHidden, $WuLib) ; ni Id ni
# Kb : liste des mises à jour masquées (menu sous le bouton « Mises à jour masquées »). Kb : exemplaire du dernier échec.
# Adopt : alertes d'échec déjà ignorées avant la 2.0.17, masquées à leur tour
$WuHiddenFile = Join-Path (Get-LogPath 'Etat') 'maj-masquees.json'
$Sync.WuHidden = @()
try { if ([IO.File]::Exists($WuHiddenFile)) { $wj = [IO.File]::ReadAllText($WuHiddenFile, [Text.Encoding]::UTF8) | ConvertFrom-Json; $Sync.WuHidden = @($wj | Where-Object { $_ -and $_.Id }) } } catch { Write-Ignored 'Mises à jour masquées' $_ }
function Get-WuHiddenNext($List, $Entry, [bool]$Hide) {
    foreach ($x in @($List)) { if ($x -and "$($x.Id)" -ne "$($Entry.Id)" -and ($Hide -or -not "$($Entry.Kb)" -or "$($x.Kb)" -ne "$($Entry.Kb)")) { $x } }
    if ($Hide -and "$($Entry.Id)") { [pscustomobject]@{ Id = "$($Entry.Id)"; Rev = [int]$Entry.Rev; Kb = "$($Entry.Kb)"; T = "$($Entry.T)" } }
}
function Set-WuHiddenList($Entry, [bool]$Hide) {
    $Sync.WuHidden = @(Get-WuHiddenNext $Sync.WuHidden $Entry $Hide)
    try { Write-FileAtomic $WuHiddenFile (ConvertTo-Json -InputObject @($Sync.WuHidden)) } catch { Write-Ignored 'Mises à jour masquées' $_ }
}
# mises à jour qui viennent d'être masquées : retirées de la carte tout de suite
function Remove-WuShown($Entries) { if ($Sync.WuPending) { $ids = @($Entries | Where-Object { $_ } | ForEach-Object { "$($_.Id)" }); $Sync.WuPending.Items = @($Sync.WuPending.Items | Where-Object { $_ -and $ids -notcontains "$($_.Id)" }); $Sync.WuShown = $null } }
# KB des alertes d'échec ignorées, pas encore masquées
function Get-WuAdopt([string[]]$Ignored, $List) {
    foreach ($k in $Ignored) { if ($k -match '^Dernière mise à jour en échec\|.*?(KB\d{6,8})') { $kb = $Matches[1]; if (-not @($List | Where-Object { "$($_.Kb)" -eq $kb }).Count) { $kb } } }
}
$WuHideScript = @'
$q = $Sync.WuHideReq; $q.Ok = $false; $q.List = @(); $q.State = ''; $q.Entry = $null; $q.Adopted = @()
try {
    if ($q.Id -or $q.Kb) {
        # réafficher : l'exemplaire masqué par l'application d'abord ; sinon celui du dernier échec
        $e = $(if ($q.Id) { @{ Id = $q.Id; Rev = [int]$q.Rev; Kb = $q.Kb; T = $q.T } } elseif (-not $q.Hide) { @($Sync.WuHidden | Where-Object { $_ -and "$($_.Kb)" -eq $q.Kb })[0] }); if (-not $e) { $e = Find-WuFailed $q.Kb }
        if (-not $e) { $q.State = 'unknown'; $q.Ok = $true } else { $r = Set-WuHidden $e ([bool]$q.Hide); $q.State = $r.State; $q.Entry = $r.Entry; $q.Ok = $true }
    } else {
        $q.Adopted = @(foreach ($kb in @($q.Adopt)) { try { $e = Find-WuFailed $kb; if ($e) { (Set-WuHidden $e $true).Entry } } catch { Write-Ignored "Mise à jour ignorée, à masquer ($kb)" $_ } })
        $l = @{}; $vis = @()
        $seen = 0; $why = ''
        foreach ($s in @(Get-WuCacheSearcher (New-Object -ComObject Microsoft.Update.Session))) {
            # un service en erreur n'efface pas les autres
            try {
                foreach ($u in @($s.Search('IsInstalled=0 and IsHidden=1').Updates)) { $l["$($u.Identity.UpdateID)"] = @{ Id = "$($u.Identity.UpdateID)"; Rev = [int]$u.Identity.RevisionNumber; T = "$($u.Title)"; Kb = (Get-KB "$($u.Title)") } }
                foreach ($u in @($s.Search('IsInstalled=0 and IsHidden=0').Updates)) { $vis += "$($u.Identity.UpdateID)"; $vis += (Get-KB "$($u.Title)") }
                $seen++
            } catch { $why = $_.Exception.Message; Write-Ignored 'Mises à jour masquées (un service)' $_ }
        }
        if (-not $seen) { throw "Windows Update ne répond pas ($why)" }
        # masquées par l'application mais pas proposées en ce moment ; rééditées depuis : plus dans la liste
        foreach ($e in @(@($Sync.WuHidden) + @($q.Adopted) | Where-Object { $_ })) { if (-not $l["$($e.Id)"] -and $vis -notcontains "$($e.Id)" -and (-not "$($e.Kb)" -or $vis -notcontains "$($e.Kb)")) { $l["$($e.Id)"] = @{ Id = "$($e.Id)"; Rev = [int]$e.Rev; T = "$($e.T)"; Kb = "$($e.Kb)" } } }
        $q.List = @($l.Values | Sort-Object { $_.T }); $q.Ok = $true
    }
} catch { $q.Msg = $_.Exception.Message }
'@
function Start-WuHide([string]$Id, [string]$Title, [bool]$Hide, [bool]$Quiet, [string]$Kb, [string]$Key, [int]$Rev = 0) {
    # lecture déjà en cours (comptage au premier affichage) : demande de l'utilisateur signalée (avant : clic sans effet)
    if ($BgJobs.ContainsKey('WuHide')) { if (-not $Quiet) { Show-Toast 'Lecture des mises à jour masquées en cours : réessayer dans un instant' $false }; return }
    if (($Id -or $Kb) -and $Hide -and -not (Confirm-Action "Masquer cette mise à jour ?`n`n$Title`n`nWindows Update ne la proposera plus, ni ici ni dans Paramètres. Si Microsoft la réédite, la nouvelle version sera de nouveau proposée.")) { return }
    $Sync.WuHideReq = [hashtable]::Synchronized(@{ Id = $Id; Rev = $Rev; Kb = $Kb; Key = $Key; T = $Title; Hide = $Hide; Quiet = $Quiet; Ok = $false; Msg = ''; List = @(); Adopt = @(Get-WuAdopt (Get-DiagIgnore) $Sync.WuHidden) })
    Start-BgJob 'WuHide' $WuHideScript
}
$BgJobDone['WuHide'] = {
    $q = $Sync.WuHideReq; if (-not $q) { return }
    if (-not $q.Id -and -not $q.Kb) {
        foreach ($e in @($q.Adopted | Where-Object { $_ })) { Set-WuHiddenList $e $true; Write-UiLog "Windows Update : « $($e.T) », déjà ignorée ici, masquée aussi dans Windows." 'OK' }
        if (@($q.Adopted | Where-Object { $_ }).Count) { Remove-WuShown $q.Adopted; Invoke-OutOfTick { Show-WuPending } }
        $Sync.WuHiddenN = $(if ($q.Ok) { @($q.List | Where-Object { $_ }).Count } else { @($Sync.WuHidden | Where-Object { $_ }).Count })
        if ($InfoUI.WuHiddenBtn) { $InfoUI.WuHiddenBtn.Visibility = $(if ($Sync.WuHiddenN -gt 0) { 'Visible' } else { 'Collapsed' }) }
        if ($q.Quiet) { return }
        if (-not $q.Ok) { Show-Info "Lecture des mises à jour masquées impossible : $($q.Msg)" 'Error'; return }
        $l = @($q.List | Where-Object { $_ })
        if (-not $l.Count) { Show-Info 'Aucune mise à jour masquée sur ce poste.'; return }
        $cm = [Windows.Controls.ContextMenu]::new()
        foreach ($u in $l) { $mi = [Windows.Controls.MenuItem]::new(); $ht = [Windows.Controls.TextBlock]::new(); $ht.Text = 'Réafficher : ' + $u.T; $mi.Header = $ht; $mi.Tag = $u; $mi.Add_Click({ param($m, $e) Start-WuHide $m.Tag.Id $m.Tag.T $false $false $m.Tag.Kb '' ([int]$m.Tag.Rev) }); [void]$cm.Items.Add($mi) }
        if ($InfoUI.WuHiddenBtn) { $cm.PlacementTarget = $InfoUI.WuHiddenBtn; $cm.Placement = 'Bottom' }
        $cm.IsOpen = $true; return
    }
    $w = $(if ($q.Hide) { 'masquée' } else { 'réaffichée' })
    if (-not $q.Ok) { Write-UiLog "Windows Update : « $($q.T) » non $w ($($q.Msg))." 'ERROR'; Show-Info "Opération impossible : $($q.Msg)" 'Error'; return }
    # révision inconnue : pas retenue (elle ferait masquer aussi les rééditions)
    if ($q.Entry -and (-not $q.Hide -or [int]$q.Entry.Rev -gt 0)) { Set-WuHiddenList $q.Entry $q.Hide }
    # ligne « Dernière en échec » : l'alerte suit l'état de la mise à jour
    $kb = $(if ($q.Entry.Kb) { "$($q.Entry.Kb)" } else { "$($q.Kb)" }); $key = "$($q.Key)"
    if (-not $key -and $kb) { $h = @($InfoUI.WuHist | Where-Object { $_ -and "$($_.K)" -eq 'Dernière mise à jour en échec' -and "$($_.V)" -match "$kb\b" -and [bool]$_.OB -ne [bool]$q.Hide })[0]; if ($h) { $key = Get-DiagIgnoreKey (Get-DiagRaw $h) } }
    if ($key) { Switch-DiagIgnore $key ([bool]$q.Hide) -Quiet }
    if (-not $q.Hide -and $kb) { Remove-DiagIgnoreKb $kb }
    # mise à jour masquée : plus à réparer
    if ($q.Hide -and $Sync.WuLastFail -and (($kb -and "$($Sync.WuLastFail.Kb)" -eq $kb) -or ($q.Entry.Id -and "$($Sync.WuLastFail.Id)" -eq "$($q.Entry.Id)"))) { $Sync.WuLastFail = $null; Hide-WuFailBanner }
    $m = $(if (-not $q.Hide) { if ($q.State -eq 'unknown') { 'de nouveau signalée ; rien trouvé à réafficher dans Windows Update' } else { 'réaffichée, ici et dans Windows Update' } } else { switch ("$($q.State)") { 'new' { 'version en échec masquée ; Microsoft en propose une nouvelle, laissée disponible' } 'later' { 'masquée : plus proposée par Windows en ce moment, elle ne le sera plus si elle revient' } 'unknown' { 'alerte ignorée ; Windows ne garde plus trace de cette mise à jour, rien à masquer' } default { 'masquée, ici et dans Windows Update' } } })
    Write-UiLog "Windows Update : « $($q.T) » $m." 'OK'; Add-SessionEvent 'Mises à jour' 'Windows Update' "$($q.T) $w" 'ok'; Show-Toast "$(if ($kb) { $kb } else { 'Mise à jour' }) $m"
    if ($q.Hide -and $q.Entry -and $q.State -in 'done', 'later') { Remove-WuShown @($q.Entry) }
    # nombre de mises à jour masquées recompté ; réaffichée : liste relue depuis le cache local de Windows Update (rapide), la mise
    # à jour y revient (avant : absente de la carte et de « Tout installer » jusqu'à la recherche suivante)
    $Sync.WuHiddenN = $null; $Sync.WuShown = $null
    if (-not $q.Hide) { $Sync.WuOnline = $false; if (-not (Start-WuSearch)) { $Sync.WuAgain = [bool]$Sync.WuSearching } } else { Invoke-OutOfTick { Show-WuPending } }
}
