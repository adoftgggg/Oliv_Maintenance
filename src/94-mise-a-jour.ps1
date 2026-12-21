# ---------- Mises à jour de l'application : dernière version publiée sur GitHub (Releases du dépôt public)
# Recherche au lancement (Paramètres > Mises à jour de l'application, activée par défaut) puis bandeau « Version X
# disponible » : Mettre à jour = téléchargement de l'exe publié (pièce jointe de la version, sinon branche « binaires »
# du dépôt) dans le dossier protégé C:\ProgramData\Oliv_Maintenance\MiseAJour, contrôle de la taille et de l'empreinte
# SHA-256 publiées, puis relance sur la nouvelle version par l'exe stable (copie pour l'utilisateur à côté de l'exe en
# cours, ancien exe supprimé après fermeture).
# Choix enregistré dans HKCU\Software\Oliv_Maintenance\Affichage\MajAuLancement (conservé d'une version à l'autre).
$UpdRepo = 'adoftgggg/Oliv_Maintenance'
# Éditeurs acceptés pour une mise à jour (N2) : empreintes (SHA-1, comme Get-AuthenticodeSignature) des certificats de
# signature de code Oliv (tools\New-CertificatSignature.ps1), à inscrire ici dès le premier livrable signé (build.ps1
# avertit si le certificat de signature n'y figure pas). S'y ajoute l'éditeur de l'exe stable déjà installé (dossier
# protégé). Changement de certificat : publier d'abord une version signée par l'ancien qui liste les deux empreintes.
$UpdSigners = @()
$UpdUI = @{ Info = $null; Dismissed = $false; Checked = $null }
function Set-SoftAuto([bool]$On) { $ok = Set-AffichageValue 'MajLogicielsAuLancement' ([int]$On); if ($ok -and $On) { Start-SoftAutoTimer }; $ok }
function Set-UpdAuto([bool]$On) { Set-AffichageValue 'MajAuLancement' ([int]$On) }
# numéro sans suffixe de bêta (v2.0.0-beta.3 : 2.0.0)
function Get-UpdVersion([string]$Tag) { $t = ($Tag -replace '^[vV]', '') -replace '-.*$', ''; try { [version]$t } catch { $null } }
# version publiée plus récente que celle lancée ; une bêta est plus ancienne que la version finale du même numéro (bêtas
# publiées en préversion : jamais proposées par releases/latest)
function Test-UpdNewer([string]$Tag, [string]$Cur) {
    $n = Get-UpdVersion $Tag; $c = Get-UpdVersion $Cur
    if (-not $n -or -not $c) { return $false }
    ($n -gt $c) -or ($n -eq $c -and $Cur -match '-beta' -and $Tag -notmatch '-beta')
}
# empreinte SHA-256 et taille publiées dans les notes de la version (exe de la branche « binaires ») : Digest
# 'sha256:<hex>' en minuscules ou $null, Size en octets ou $null. Bibliothèque préfixée aux deux tâches de fond ci-dessous ;
# lancer.ps1 (autonome) lit l'empreinte avec la même expression (contrôlé par les tests)
$UpdNoteLib = @'
function ConvertFrom-ReleaseNote([string]$Body) {
    $n = @{ Digest = $null; Size = $null }
    if ($Body -match '(?i)SHA-?256\W+([0-9a-f]{64})') { $n.Digest = 'sha256:' + $Matches[1].ToLower() }
    if ($Body -match '(?i)taille\W+(\d+)\s*octets') { $n.Size = [long]$Matches[1] }
    $n
}
# Signature Authenticode du nouvel exe (N2) : $null si acceptée, sinon le motif du refus. $Pinned : éditeurs attendus.
# Aucun éditeur attendu (livrables jamais signés) : exe non signé accepté, l'empreinte SHA-256 publiée suffit. Dès qu'un
# éditeur est attendu : signature obligatoire et certificat parmi les attendus (empreinte comparée : le certificat interne
# auto-signé n'est pas approuvé sur la plupart des postes, état UnknownError, signature contrôlée quand même par Windows).
# Signature altérée (HashMismatch) : toujours refusée. L'empreinte publiée et la signature viennent ainsi de deux secrets
# distincts (compte GitHub, clé privée de signature) : un seul compromis ne suffit plus à installer un exe en administrateur.
function Test-UpdSigner([string]$Status, [string]$Thumb, [string[]]$Pinned) {
    $pin = @($Pinned | Where-Object { $_ } | ForEach-Object { ("$_" -replace '\s', '').ToUpper() })
    if ($Status -eq 'HashMismatch') { return 'signature du fichier altérée' }
    if (-not $pin.Count) { return $null }
    if ($Status -eq 'NotSigned' -or -not $Thumb) { return 'fichier non signé alors que la version installée est signée' }
    if ($Status -notin 'Valid', 'UnknownError', 'NotTrusted') { return "signature invalide ($Status)" }
    if ($pin -notcontains $Thumb.ToUpper()) { return "éditeur inattendu (certificat $Thumb)" }
    $null
}
'@
$UpdScript = @'
$r = @{}
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $h = @{ 'User-Agent' = 'Oliv_Maintenance'; 'Accept' = 'application/vnd.github+json' }
    $j = Invoke-RestMethod -Uri ('https://api.github.com/repos/{0}/releases/latest' -f $Sync.UpdRepo) -Headers $h -TimeoutSec 12 -UseBasicParsing -ErrorAction Stop
    $r.Tag = "$($j.tag_name)"; $r.Notes = "$($j.body)"; $r.Page = "$($j.html_url)"; $r.Date = "$($j.published_at)"
    $a = @($j.assets | Where-Object { "$($_.name)" -like '*.exe' })[0]
    if ($a) { $r.Url = "$($a.browser_download_url)"; $r.Name = "$($a.name)"; $r.Size = [long]$a.size; $r.Digest = "$($a.digest)" }
    else {
        # exe hors des pièces jointes de la version : branche « binaires » du dépôt, empreinte SHA-256 dans les notes
        $v = "$($j.tag_name)" -replace '^[vV]', ''; $r.Name = "Oliv_Maintenance_$v.exe"
        $r.Url = 'https://raw.githubusercontent.com/{0}/binaires/{1}' -f $Sync.UpdRepo, $r.Name
        $rn = ConvertFrom-ReleaseNote "$($j.body)"; $r.Digest = $rn.Digest; $r.Size = $rn.Size
    }
} catch {
    $m = $_.Exception.Message
    $r.Error = $(if ($m -match '404') { 'aucune version publiée sur le dépôt' } else { $m })
}
$Sync.Upd = $r
'@
$UpdDlScript = @'
$p = $Sync.UpdDl; $st = $Sync.UpdDlState
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $rq = [Net.HttpWebRequest]::Create($p.Url); $rq.UserAgent = 'Oliv_Maintenance'; $rq.Timeout = 20000; $rq.ReadWriteTimeout = 30000
    try { $rs = $rq.GetResponse() }
    catch [Net.WebException] {
        # 404 : version annoncée retirée du dépôt entre la recherche et le clic (nouvelle publication) -> dernière version relue puis téléchargée
        if (-not ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404)) { throw }
        $h = @{ 'User-Agent' = 'Oliv_Maintenance'; 'Accept' = 'application/vnd.github+json' }
        $j = Invoke-RestMethod -Uri ('https://api.github.com/repos/{0}/releases/latest' -f $p.Repo) -Headers $h -TimeoutSec 12 -UseBasicParsing -ErrorAction Stop
        $v = "$($j.tag_name)" -replace '^[vV]', ''; $name = "Oliv_Maintenance_$v.exe"
        if ($p.Url -like "*/$name") { throw }
        # version relue pas plus récente que celle installée (publication retirée, retour en arrière) : rien n'est installé
        $nv = $null; $cv = $null; [void][version]::TryParse($v, [ref]$nv); [void][version]::TryParse("$($p.Cur)", [ref]$cv)
        if (-not $nv -or ($cv -and $nv -le $cv)) { throw "la dernière version publiée ($v) n'est pas plus récente que celle installée ($($p.Cur)) : rien à installer" }
        $p.Url = 'https://raw.githubusercontent.com/{0}/binaires/{1}' -f $p.Repo, $name; $p.Tag = "$($j.tag_name)"
        $rn = ConvertFrom-ReleaseNote "$($j.body)"; $p.Digest = $rn.Digest; $p.Size = $rn.Size
        $st.Retarget = $v
        $rq = [Net.HttpWebRequest]::Create($p.Url); $rq.UserAgent = 'Oliv_Maintenance'; $rq.Timeout = 20000; $rq.ReadWriteTimeout = 30000
        $rs = $rq.GetResponse()
    }
    $part = $p.Dest + '.part'; $in = $null; $out = $null; $ok = $false
    # délais : 30 s sans aucun octet reçu (ReadWriteTimeout, avant 5 min par défaut) et 15 min au total (avant : aucune limite,
    # un réseau au compte-gouttes gardait le téléchargement ouvert indéfiniment) ; .part supprimé en cas d'échec. Dossier et
    # .part créés dans le try : un échec (fichier verrouillé par l'antivirus) ferme aussi la connexion. Annuler (bandeau) :
    # $Sync.UpdDlCancel lu entre deux blocs
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $p.Dest))
        $tot = [long]$rs.ContentLength; $in = $rs.GetResponseStream()
        $out = [IO.File]::Create($part); $buf = New-Object byte[] 65536; $done = 0L; $limit = [DateTime]::Now.AddMinutes(15)
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $n); $done += $n; if ($tot -gt 0) { $st.Pct = [int](100 * $done / $tot) }
            if ($Sync.UpdDlCancel) { $st.Cancelled = $true; throw 'téléchargement annulé' }
            if ([DateTime]::Now -gt $limit) { throw 'téléchargement trop lent (plus de 15 min) : interrompu, réessayer plus tard' }
        }
        $ok = $true
    }
    finally { if ($out) { $out.Close() }; if ($in) { $in.Close() }; $rs.Close(); if (-not $ok) { try { [IO.File]::Delete($part) } catch { $null = $_ } } }
    if ($p.Size -and $done -ne $p.Size) { throw "taille reçue $done octets, attendue $($p.Size)" }
    if ($p.Digest -match '^sha256:([0-9a-fA-F]{64})$') {
        $want = $Matches[1].ToLower(); $got = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLower()
        if ($got -ne $want) { throw 'empreinte SHA-256 différente de celle publiée : fichier rejeté' }
        $st.Hash = $true
    }
    # empreinte publiée obligatoire (comme lancer.ps1) : sans elle, rien ne garantit que le fichier reçu est celui publié
    if (-not $st.Hash) { throw 'empreinte SHA-256 non publiée avec cette version : fichier rejeté' }
    # empreinte du fichier reçu : recontrôlée par le script de remplacement juste avant la copie et le lancement
    $st.Sha = $got.ToUpper()
    # éditeur du fichier (N2), contrôlé sur le fichier reçu avant qu'il ne prenne sa place dans le dossier protégé
    $sg = Get-AuthenticodeSignature -LiteralPath $part
    $why = Test-UpdSigner "$($sg.Status)" "$(if ($sg.SignerCertificate) { $sg.SignerCertificate.Thumbprint })" @($p.Signers)
    if ($why) { throw "mise à jour refusée : $why" }
    $st.Signed = "$($sg.Status)" -ne 'NotSigned'
    if (Test-Path -LiteralPath $p.Dest) { Remove-Item -LiteralPath $p.Dest -Force }
    Move-Item -LiteralPath $part -Destination $p.Dest
    $st.Ok = $true
} catch { $st.Msg = $_.Exception.Message; try { Remove-Item -LiteralPath ($p.Dest + '.part') -Force -ErrorAction SilentlyContinue } catch { $null = $_ } }
'@
function Start-UpdCheck([bool]$Manual = $false) {
    # retour visuel dans l'en-tête des Paramètres dès le clic, recherche déjà en cours comprise (son résultat sera alors
    # signalé comme celui d'une recherche demandée)
    if ($SetUI.HeroStatus) { $SetUI.HeroStatus.Text = 'Recherche de mise à jour...'; $SetUI.HeroStatus.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush') }
    if ($BgJobs.ContainsKey('Upd')) { if ($Manual) { $UpdUI.Manual = $true }; return }
    $UpdUI.Manual = $Manual; $Sync.UpdRepo = $UpdRepo; $Sync.Upd = $null
    Start-BgJob 'Upd' ($UpdNoteLib + "`n" + $UpdScript)
}
$BgJobDone['Upd'] = {
    $r = $Sync.Upd; $UpdUI.Checked = [DateTime]::Now
    if (-not $r -or $r.Error) {
        $m = 'Recherche de mise à jour impossible : ' + $(if ($r) { $r.Error } else { 'tâche interrompue' })
        if ($UpdUI.Manual) { Write-UiLog $m 'WARN' }
        Update-UpdStatus $m; return
    }
    $new = Get-UpdVersion $r.Tag
    # dernière version publiée mémorisée : affichée dès l'ouverture des Paramètres, sans nouvelle vérification
    $UpdUI.Latest = $new
    if ((Test-UpdNewer "$($r.Tag)" $AppVersion) -and $r.Url) {
        $chg = -not $UpdUI.Info -or "$($UpdUI.Info.Tag)" -ne "$($r.Tag)"
        # recherche demandée : bandeau réaffiché même après « Plus tard » (sinon aucun moyen d'installer la version annoncée)
        if ($chg -or $UpdUI.Manual) { $UpdUI.Dismissed = $false }
        $UpdUI.Info = $r
        if ($chg -or $UpdUI.Manual) { Write-UiLog ('Nouvelle version disponible : {0} (installée : {1}).' -f $new, $AppVersionLabel) 'APP' }
        Show-UpdBar; Update-UpdStatus ('Version {0} disponible.' -f $new)
    } else {
        $UpdUI.Info = $null; if (-not $BgJobs.ContainsKey('UpdDl')) { $Ui.UpdBar.Visibility = 'Collapsed' }
        if ($UpdUI.Manual) { Write-UiLog "Oliv_Maintenance $AppVersionLabel est à jour." 'APP' }
        Update-UpdStatus (Get-UpdUpToDate)
    }
}
function Get-UpdUpToDate { 'À jour' + $(if ($UpdUI.Latest) { '  ·  dernière version publiée : {0}' -f $UpdUI.Latest } else { '' }) }
function Update-UpdStatus([string]$Text) {
    $t = $Text + $(if ($UpdUI.Checked) { '  ·  vérifié {0:HH:mm}' -f $UpdUI.Checked } else { '' })
    if ($SetUI.HeroStatus) { $SetUI.HeroStatus.Text = $t; $SetUI.HeroStatus.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($UpdUI.Info) { 'WarnFgBrush' } elseif ($UpdUI.Checked) { 'OkFgBrush' } else { 'MutedBrush' })) }
}
function Show-UpdBar {
    $r = $UpdUI.Info; if (-not $r -or $UpdUI.Dismissed) { return }
    # 2.0 b13 : titre court, détail en 2e ligne (installée, taille, ce qui est conservé)
    $Ui.UpdText.Text = 'Nouvelle version de Oliv_Maintenance : {0}' -f (Get-UpdVersion $r.Tag)
    $Ui.UpdSub.Text = 'Installée : {0}{1}  ·  paramètres, historique et sauvegardes conservés' -f $AppVersionLabel, $(if ($r.Size) { '  ·  {0:N1} Mo' -f ($r.Size / 1MB) } else { '' })
    $Ui.UpdGo.IsEnabled = $true; $Ui.UpdBar.Visibility = 'Visible'
}
# téléchargement dans le dossier protégé de l'application (C:\ProgramData\Oliv_Maintenance\MiseAJour, écriture réservée
# aux administrateurs : le fichier vérifié ne peut pas être remplacé avant son lancement en administrateur), puis bascule ;
# copie pour l'utilisateur à côté de l'exe en cours (sinon dans Téléchargements), jamais lancée par l'application
$UpdDlDir = Join-Path $env:ProgramData 'Oliv_Maintenance\MiseAJour'
$UpdResultFile = Join-Path $UpdDlDir 'resultat.txt'
# résultat de la dernière mise à jour (écrit par le script de remplacement) : lu une fois au lancement puis supprimé.
# Renvoie le message à afficher ($null si tout va bien ou rien à signaler)
function Get-UpdResultText([string]$Line, [string]$Current) {
    $f = "$Line".Trim() -split '\|'; if ($f.Count -lt 2 -or -not $f[0]) { return $null }
    $want = $f[0]; $res = $f[1]
    $cv = $null; $wv = $null; [void][version]::TryParse($Current, [ref]$cv); [void][version]::TryParse($want, [ref]$wv)
    if ($res -eq 'ok' -and ($null -eq $wv -or ($cv -and $cv -ge $wv))) { return $null }
    switch ($res) {
        'empreinte' { "La mise à jour vers la version $want n'a pas été appliquée : le fichier téléchargé a été modifié avant son installation (empreinte différente). La version $Current est toujours en place.`n`nRelancer la mise à jour depuis le bandeau." }
        'verrou' { "La mise à jour vers la version $want n'a pas été appliquée : le fichier de l'application est resté verrouillé (antivirus, autre lancement en cours). La version $Current est toujours en place.`n`nRelancer la mise à jour depuis le bandeau." }
        'ok' { "La version $want a été installée, mais c'est la version $Current qui est ouverte (ancien fichier de l'application lancé ?).`n`nRelancer l'application par son raccourci habituel." }
        default { $null }
    }
}
function Test-UpdResult {
    if (-not (Test-Path -LiteralPath $UpdResultFile)) { return }
    $l = ''; try { $l = [IO.File]::ReadAllText($UpdResultFile) } catch { Write-Ignored 'Résultat de la mise à jour' $_ }
    try { Remove-Item -LiteralPath $UpdResultFile -Force -ErrorAction Stop } catch { Write-Ignored 'Résultat de la mise à jour' $_ }
    $m = Get-UpdResultText $l "$AppVersion"
    Write-FileLog "Mise à jour : résultat « $("$l".Trim()) », version lancée $AppVersion." 'INFO'
    if (-not $m) { return }
    Write-UiLog ($m -split "`n")[0] 'WARN'
    Invoke-OutOfTick { param($a) Show-Info $a.M 'Warn' } @{ M = $m }
}
# téléchargement coupé par une fermeture de l'application (le runspace est arrêté sans son finally) : .part retiré au démarrage
try { Get-ChildItem -LiteralPath $UpdDlDir -Filter '*.part' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction Stop } catch { Write-Ignored 'Mise à jour : fichier partiel' $_ }
# mise à jour téléchargée puis refusée (« Non » à « Mise à jour prête ») : .new retiré au démarrage (retéléchargé et
# revérifié à la prochaine demande)
try { Get-ChildItem -LiteralPath $UpdDlDir -Filter '*.new' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction Stop } catch { Write-Ignored 'Mise à jour : fichier refusé' $_ }
# éditeurs attendus (N2) : certificats Oliv connus ($UpdSigners) et éditeur de l'exe stable (dossier protégé, copie de
# l'exe lancé contrôlée par empreinte, jamais rétrogradée). Exe lancé par l'utilisateur ignoré : son dossier est modifiable
# sans élévation.
function Get-UpdSigner {
    $l = [Collections.Generic.List[string]]::new()
    foreach ($x in $UpdSigners) { if ($x) { $l.Add("$x") } }
    if (Test-Path -LiteralPath $StableExe) {
        try {
            $s = Get-AuthenticodeSignature -LiteralPath $StableExe
            if ("$($s.Status)" -in 'Valid', 'UnknownError', 'NotTrusted' -and $s.SignerCertificate) { $l.Add($s.SignerCertificate.Thumbprint) }
        } catch { Write-Ignored 'Mise à jour : éditeur de l''exe installé' $_ }
    }
    @($l | Select-Object -Unique)
}
function Start-UpdInstall {
    $r = $UpdUI.Info; if (-not $r -or $BgJobs.ContainsKey('UpdDl')) { return }
    if ($Sync.Running) { Show-Info 'Une tâche est en cours. Mettre à jour une fois terminée.'; return }
    if ("$($r.Digest)" -notmatch '^sha256:[0-9a-fA-F]{64}$') {
        Write-UiLog ('Mise à jour {0} refusée : empreinte SHA-256 non publiée avec la version.' -f (Get-UpdVersion $r.Tag)) 'WARN'
        Show-Info "Mise à jour refusée : l'empreinte SHA-256 du fichier n'est pas publiée avec cette version, son intégrité ne peut pas être vérifiée.`n`nTélécharger la version depuis sa page GitHub (bandeau de mise à jour > Nouveautés > Voir sur GitHub)." 'Warn'; return
    }
    if (-not $AppDirSafe) {
        Write-UiLog 'Mise à jour impossible : dossier de l''application non sécurisé (C:\ProgramData\Oliv_Maintenance).' 'ERROR'
        Show-Info "Mise à jour impossible : les droits du dossier C:\ProgramData\Oliv_Maintenance n'ont pas pu être sécurisés.`n`nFermer puis relancer l'application pour les remettre en conformité." 'Error'; return
    }
    $exe = "$env:_OLIVM_EXE"
    $dir = $(if ($exe -and (Test-Path -LiteralPath $exe)) { Split-Path -Parent $exe } else { Join-Path $UserProfilePath 'Downloads' })
    # nom fixe sur le poste (Oliv_Maintenance.exe), sans numéro de version : version et logo portés par le fichier lui-même.
    # Téléchargé dans le dossier protégé (.new), substitué après la fermeture
    $Sync.UpdDl = [hashtable]::Synchronized(@{ Signers = @(Get-UpdSigner); Url = $r.Url; Size = $r.Size; Digest = $r.Digest; Dest = (Join-Path $UpdDlDir 'Oliv_Maintenance.exe.new'); Target = (Join-Path $dir 'Oliv_Maintenance.exe'); Old = $exe; Repo = $UpdRepo; Cur = $AppVersion })
    $Sync.UpdDlState = [hashtable]::Synchronized(@{ Pct = 0; Ok = $false; Msg = ''; Hash = $false; Sha = ''; Cancelled = $false }); $Sync.UpdDlCancel = $false
    # 2.0 b36 : avancement dans le pied de page avec les autres opérations (avant : dans le bandeau du haut, « Plus tard »
    # devenu « Annuler ») ; bandeau de nouveau affiché en cas d'échec ou d'annulation (Show-UpdBar)
    $Ui.UpdBar.Visibility = 'Collapsed'; $UpdUI.DlLabel = 'Téléchargement de la version {0}' -f (Get-UpdVersion $r.Tag)
    Update-UpdDlActivity
    Write-UiLog ('Mise à jour : téléchargement de {0}.' -f $r.Url) 'APP'
    Start-BgJob 'UpdDl' ($UpdNoteLib + "`n" + $UpdDlScript)
    if (-not $UpdUI.Timer) { $UpdUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Timer.Interval = [TimeSpan]::FromMilliseconds(300); $UpdUI.Timer.Add_Tick({ try { Update-UpdDlActivity } catch { Write-Ignored 'Avancement du téléchargement' $_ } }) }
    $UpdUI.Timer.Start()
}
# ligne du pied de page : version, pourcentage, Interrompre (annulation lue par la tâche : $Sync.UpdDlCancel)
function Update-UpdDlActivity {
    $pct = $(if ($Sync.UpdDlState) { [double]$Sync.UpdDlState.Pct } else { [double]0 })
    $txt = $(if ($Sync.UpdDlCancel) { 'Annulation du téléchargement...' } else { '{0}  ·  {1:N0} %  ·  fichier vérifié (empreinte publiée) avant toute installation' -f $UpdUI.DlLabel, $pct })
    Set-BgActivity 'UpdDl' $txt $pct 'Mise à jour de Oliv_Maintenance : paramètres, historique et sauvegardes conservés' $(if ($Sync.UpdDlCancel) { $null } else { { $Sync.UpdDlCancel = $true; Update-UpdDlActivity } })
}
$BgJobDone['UpdDl'] = {
    if ($UpdUI.Timer) { $UpdUI.Timer.Stop() }
    Remove-BgActivity 'UpdDl'
    $st = $Sync.UpdDlState; $p = $Sync.UpdDl
    # version de repli téléchargée (version annoncée retirée du dépôt) : bandeau et relance sur la version réelle
    if ($st -and $st.Retarget -and $UpdUI.Info -and $p) { $UpdUI.Info.Tag = $p.Tag; $UpdUI.Info.Url = $p.Url; $UpdUI.Info.Size = $p.Size; $UpdUI.Info.Digest = $p.Digest }
    if ($st -and $st.Cancelled) { Write-UiLog 'Mise à jour : téléchargement annulé.' 'APP'; Show-Toast 'Téléchargement de la mise à jour annulé'; Show-UpdBar; return }
    if (-not $st -or -not $st.Ok) {
        $m = $(if ($st -and $st.Msg) { $st.Msg } else { 'tâche interrompue' })
        Write-UiLog "Mise à jour : échec du téléchargement - $m" 'ERROR'; Show-Info "Téléchargement de la mise à jour impossible.`n`n$m" 'Error'
        Show-UpdBar; return
    }
    if ($st.Retarget) { Write-UiLog ('Mise à jour : la version annoncée a été remplacée sur le dépôt, version {0} téléchargée à la place.' -f $st.Retarget) 'APP' }
    Write-UiLog ('Mise à jour téléchargée et vérifiée (empreinte SHA-256 publiée{1}) : version {0}.' -f $(if ($st.Retarget) { $st.Retarget } else { Get-UpdVersion $UpdUI.Info.Tag }), $(if ($st.Signed) { ', éditeur vérifié' } else { '' })) 'OK'
    # lancé par le fichier .cmd : nouvel exe copié pour l'utilisateur (Téléchargements) et dossier ouvert, lancement par
    # l'utilisateur (invite UAC)
    if (-not $p.Old) {
        # dossier de l'utilisateur (modifiable sans élévation) : copie par handle, chemin réel contrôlé (Copy-UpdUserExe)
        try { Copy-UpdUserExe $p.Dest $p.Target $null $Sync.UpdDlState.Sha; Remove-Item -LiteralPath $p.Dest -Force -ErrorAction SilentlyContinue }
        catch {
            # copie impossible : message d'erreur (avant : Explorateur ouvert sur le .exe.new du dossier protégé, non lançable)
            Write-UiLog "Mise à jour : copie dans $(Split-Path $p.Target) impossible ($($_.Exception.Message))." 'ERROR'
            Show-Info "Nouvelle version téléchargée mais non enregistrée dans $(Split-Path $p.Target).`n`n$($_.Exception.Message)`n`nTélécharger l'exe depuis la page du projet." 'Error'
            Show-UpdBar; return
        }
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $p.Target); $Ui.UpdBar.Visibility = 'Collapsed'
        Show-Info ("Nouvelle version enregistrée : {0}`n`nLa lancer (fichier sélectionné dans l'Explorateur) pour terminer la mise à jour." -f $p.Target)
        return
    }
    if (-not (Confirm-Action "Mise à jour prête.`n`nL'application se ferme puis s'ouvre dans sa nouvelle version (quelques secondes).")) { $Ui.UpdBar.Visibility = 'Collapsed'; return }
    # script de remplacement (administrateur) : empreinte du fichier du dossier protégé recontrôlée, exe stable
    # (C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe, raccourcis et ouverture de session) remplacé puis lancé.
    # Empreinte différente : rien n'est remplacé, exe stable (ancienne version) relancé. Substitution répétée jusqu'à 30 s
    # (exe stable ouvert par l'antivirus ou par un lancement en cours). Le script ne touche qu'au dossier protégé : la copie
    # pour l'utilisateur (dossier de l'ancien exe, modifiable sans élévation) est faite avant par l'application, par handle
    # (Start-UpdHelper, Copy-UpdUserExe) ; avant, ce script la copiait et supprimait l'ancien exe par nom, en administrateur,
    # pendant jusqu'à 30 s d'attente (jonction posée entre-temps = écriture ou suppression d'un fichier système)
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    # résultat (version attendue|ok, empreinte ou verrou) écrit dans le dossier protégé, lu au lancement suivant
    # (Test-UpdResult) : avant, une mise à jour non appliquée relançait l'ancienne version sans aucune explication
    $want = "$(if ($st.Retarget) { $st.Retarget } else { Get-UpdVersion $UpdUI.Info.Tag })"
    $ps = "`$n = $(& $q $p.Dest); `$s = $(& $q $StableExe); `$h = $(& $q $Sync.UpdDlState.Sha); `$v = $(& $q $want); `$rf = $(& $q $UpdResultFile)" + @'

$ok = $h -and (Test-Path -LiteralPath $n) -and ((Get-FileHash -LiteralPath $n -Algorithm SHA256).Hash -eq $h)
$res = 'empreinte'
if ($ok) {
    $res = 'verrou'
    for ($i = 0; $i -lt 60; $i++) {
        # copie à côté, empreinte recontrôlée, puis substitution (avant : copie par-dessus l'exe stable, coupure pendant
        # l'écriture = exe tronqué, raccourcis et ouverture de session sur un exe inutilisable)
        $mj = $s + '.maj'
        try {
            Copy-Item -LiteralPath $n -Destination $mj -Force -ErrorAction Stop
            if ((Get-FileHash -LiteralPath $mj -Algorithm SHA256).Hash -ne $h) { throw 'copie altérée' }
            if (Test-Path -LiteralPath $s) { [IO.File]::Replace($mj, $s, [NullString]::Value) } else { [IO.File]::Move($mj, $s) }
            $res = 'ok'; break
        } catch { Remove-Item -LiteralPath $mj -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
    }
}
try { [IO.File]::WriteAllText($rf, "$v|$res") } catch { $null = $_ }
Remove-Item -LiteralPath $n -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $s) { Start-Process -FilePath $s }
'@
    # script lancé par Exit-App, une fois la fenêtre réellement fermée (Start-UpdHelper) : lancé ici, il remplaçait l'exe et
    # ouvrait une 2e instance même si la fermeture était annulée ; son PID est gardé par Exit-App (arrêt des processus enfants)
    $Sync.UpdHelper = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($ps))
    # copie pour l'utilisateur sous le nom fixe à côté de l'ancien exe (Oliv_Maintenance_1.x.y.exe supprimé), jamais lancée :
    # un fichier d'un dossier modifiable sans élévation n'est pas exécuté en administrateur. Sans objet si l'exe lancé est
    # l'exe stable
    $Sync.UpdUser = $(if ($p.Target -ne $StableExe) { @{ N = $p.Dest; T = $p.Target; O = $p.Old; H = $Sync.UpdDlState.Sha } } else { $null })
    Write-UiLog 'Fermeture pour mise à jour.' 'APP'
    $Tray.Quit = $true; $Window.Close()
    # fermeture annulée (tâche en cours, réponse Non) : rien n'est remplacé, la croix réduit de nouveau la fenêtre
    if ($Window.IsVisible) {
        $Tray.Quit = $false; $Sync.UpdHelper = $null; $Sync.UpdUser = $null
        Write-UiLog 'Mise à jour reportée : fermeture annulée. Bouton Mettre à jour pour la relancer.' 'WARN'
        Show-UpdBar
    }
}
# Copie du nouvel exe (dossier protégé, empreinte recontrôlée) vers Target, dans un dossier de l'utilisateur modifiable sans
# élévation, puis ancien exe Old supprimé (sauf s'il est Target ou l'exe stable). Par handle, code natif _OlivM.SafeFs
# (native\Fichiers.cs) : dossier de Target ouvert et vérifié (chemin réel identique, aucune jonction), fichier existant
# supprimé par handle puis fichier créé neuf dans ce dossier ; ancien exe supprimé par handle, chemin réel contrôlé.
# L'exe lancé est déjà terminé (le lanceur s'arrête après avoir démarré l'application) : ni l'un ni l'autre n'est verrouillé.
function Copy-UpdUserExe([string]$New, [string]$Target, [string]$Old, [string]$Sha) {
    if (-not $Sha -or (Get-FileSha256 $New) -ne $Sha) { throw 'empreinte du fichier téléchargé différente : copie refusée' }
    $dir = Split-Path -Parent $Target
    try {
        [_OlivM.SafeFs]::CopyFile($New, $Target, $dir)
        if ($Old -and $Old -ne $Target -and $Old -ne $StableExe -and (Split-Path -Parent $Old) -eq $dir) { [void][_OlivM.SafeFs]::Remove($Old, $dir, $false) }
    } catch [Management.Automation.MethodInvocationException] { throw $_.Exception.InnerException }
}
# script de remplacement de la mise à jour prête ; PID renvoyé (gardé par Exit-App), $null si rien à lancer
function Start-UpdHelper {
    if (-not $Sync.UpdHelper) { return $null }
    $enc = $Sync.UpdHelper; $Sync.UpdHelper = $null
    # copie pour l'utilisateur faite ici, fenêtre fermée et avant le script (qui supprime le fichier téléchargé) ; échec :
    # fichier journal seulement (fenêtre fermée), la mise à jour de l'exe stable continue
    $u = $Sync.UpdUser; $Sync.UpdUser = $null
    if ($u) { try { Copy-UpdUserExe $u.N $u.T $u.O $u.H } catch { Write-FileLog "Mise à jour : copie de la nouvelle version dans $(Split-Path $u.T) impossible ($($_.Exception.Message))." 'WARN' } }
    $p = Start-Process -FilePath (Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand', $enc) -WindowStyle Hidden -PassThru
    $p.Id
}
function Show-UpdNote {
    $r = $UpdUI.Info; if (-not $r) { return }
    # pied technique de la publication (nom de l'exe, taille, SHA-256, lien) : lu par la vérification du téléchargement, non affiché
    $t = ("$($r.Notes)" -replace '(?m)^\s*(Exe|T.l.chargement)\s*:.*$', '').Trim()
    $n = $(if ($t) { $t -replace '(?m)^#+\s*', '' -replace '\*\*', '' } else { 'Pas de notes pour cette version.' })
    $v = Show-Dialog ("Nouveautés de la version {0}`n`n{1}" -f (Get-UpdVersion $r.Tag), $n) 'Info' @(@{ T = 'Voir sur GitHub'; V = 'web' }, @{ T = 'Mettre à jour'; V = 'go'; S = 'PrimaryBtn' }, @{ T = 'Fermer'; V = 'no'; C = $true }) $null $null 640
    if ($v -eq 'web') { try { Open-WebPage $r.Page } catch { Write-UiLog "Ouverture de la page GitHub : $($_.Exception.Message)" 'ERROR'; Show-Info "Ouverture de la page GitHub impossible.`n`n$($_.Exception.Message)" 'Error' } } elseif ($v -eq 'go') { Start-UpdInstall }
}
$Ui.UpdGo.Add_Click({ Start-UpdInstall })
$Ui.UpdNotes.Add_Click({ Show-UpdNote })
$Ui.UpdLater.Add_Click({
    # 2.0 b39 : bandeau masqué pendant le téléchargement (interrompu depuis le pied de page) : « Plus tard » seulement
    $UpdUI.Dismissed = $true; $Ui.UpdBar.Visibility = 'Collapsed'
})
# recherche au lancement, une fois l'interface prête (réseau en tâche de fond, sans effet sur l'ouverture) ; minuteur créé
# aussi quand l'option est activée dans Paramètres (avant : seulement si elle l'était au démarrage, sans effet avant relance)
$SoftAutoTimer = $null
function Start-SoftAutoTimer {
    if ($script:SoftAutoTimer) { return }
    $script:SoftAutoTimer = [Windows.Threading.DispatcherTimer]::new(); $SoftAutoTimer.Interval = [TimeSpan]::FromSeconds(30)
    # 30 s après l'ouverture puis toutes les 12 h (application gardée ouverte dans la zone de notification)
    $SoftAutoTimer.Add_Tick({
        $SoftAutoTimer.Interval = [TimeSpan]::FromHours(12)
        if (-not (Get-SoftAuto)) { return }
        try {
            if ($Sync.WgRunning -or $Sync.Running -or (Test-SoftUpgrading)) { $SoftAutoTimer.Interval = [TimeSpan]::FromMinutes(5); Write-FileLog 'Recherche automatique des mises à jour des logiciels : reportée de 5 minutes (tâche déjà en cours).' 'APP'; return }
            Write-FileLog 'Recherche des mises à jour des logiciels installés en arrière-plan (automatique).' 'APP'
            Start-SoftSearch
        } catch { Write-Ignored 'Recherche des mises à jour des logiciels au lancement' $_ }
    })
    $SoftAutoTimer.Start()
}
if (Get-SoftAuto) { Start-SoftAutoTimer }
# application restée ouverte (zone de notification, lancement à l'ouverture de session) : nouvelle vérification toutes les 6 h,
# sinon la version annoncée au lancement peut avoir été remplacée sur le dépôt
$UpdUI.Recheck = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Recheck.Interval = [TimeSpan]::FromHours(6)
$UpdUI.Recheck.Add_Tick({ if ((Get-UpdAuto) -and -not $BgJobs.ContainsKey('UpdDl')) { try { Start-UpdCheck $false } catch { Write-Ignored 'Recherche de mise à jour' $_ } } })
$UpdUI.Recheck.Start()
# mise à jour de la session précédente non appliquée : expliquée une fois la fenêtre prête
[void]$Window.Dispatcher.BeginInvoke([Action]{ try { Test-UpdResult } catch { Write-Ignored 'Résultat de la mise à jour' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
if (Get-UpdAuto) { [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Start-UpdCheck $false } catch { Write-Ignored 'Recherche de mise à jour' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) }
