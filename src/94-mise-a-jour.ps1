# ---------- Mises à jour de l'application : dernière version publiée sur GitHub (Releases du dépôt public)
# Recherche à l'ouverture (toujours, sans option depuis la 2.0.1), toutes les 6 h et par le bouton des Paramètres.
# 2.0.5 : mise à jour obligatoire et automatique (avant : bandeau « Nouvelle version » avec Mettre à jour / Plus tard, puis
# confirmation). Version plus récente trouvée : téléchargement aussitôt de l'exe publié (pièce jointe de la version, sinon
# branche « binaires » du dépôt) dans le dossier protégé C:\ProgramData\Oliv_Maintenance\MiseAJour, contrôle de la taille
# et de l'empreinte SHA-256 publiées, puis fermeture et relance sur la nouvelle version par l'exe stable (copie pour
# l'utilisateur à côté de l'exe en cours, ancien exe supprimé après fermeture) aussitôt le fichier vérifié (Get-UpdAction :
# seules une opération en cours et une boîte ouverte font attendre ; 2.0.6 : plus d'attente de 5 min sans utilisation de
# la fenêtre, installation forcée). Aucun moyen de reporter.
$UpdRepo = 'adoftgggg/Oliv_Maintenance'
# Éditeurs acceptés pour une mise à jour (N2) : empreintes (SHA-1, comme Get-AuthenticodeSignature) des certificats de
# signature de code Oliv (tools\New-CertificatSignature.ps1), à inscrire ici dès le premier livrable signé (build.ps1
# avertit si le certificat de signature n'y figure pas). S'y ajoute l'éditeur de l'exe stable déjà installé (dossier
# protégé). Changement de certificat : publier d'abord une version signée par l'ancien qui liste les deux empreintes.
$UpdSigners = @()
# 2.0.9 : clés publiques de publication (tools\Signature-Publication.ps1). Chaque version publiée porte dans ses notes une
# signature de son numéro et de son empreinte, faite avec une clé privée qui n'est ni sur GitHub ni dans OneDrive : un compte
# GitHub piraté ne suffit plus à installer un exe en administrateur sur tous les postes. Liste vide : contrôle désactivé.
# Changement de clé : publier d'abord une version signée par l'ancienne qui liste les deux.
$UpdKeys = @('<RSAKeyValue><Modulus>vyHKcO22efWvJDC2bFr7sOaEOwDwVWPqvsHO0wfhWqhlOoRXI70u+s7aT+V/VZtF8J4zf14mq5eJTauthtc5RDgUfLap4WxV/yqS4exEokHo66EGHmaPHJql9X9nUuPouzuoZr/kuHiz9STCVMQsFg1vzLuhXg0113JszlOdOylnFhWYnN0tnXctMxSZW5HCCYsbTfG29vEgqNN7lYUb0TJt0cJrnAcj+7DcDy9d+LK6KgFVNmtAiJDoQusXdOv9TbthDATwlORzIUnb7FZ91uvEmqwMWWEuF3dCEG9pif790fiH+cxBEiNJ3Xwe5Q0/sbuX+ODAlq+Ks3iLUNz5oYblsZn1BjOAETDdNKSa2wSaW1cC1u3glwAZ0K9lhkzTJpoKmb555do+UyOGibxvWRu54l+k4+E09mhD1Gs9BrU5glFLBTkt+ADsFs3FuheW6WhfGsyfR4Mpc7Mpe0Grn7C+8IDaJZzJBT5DrNcycr4t8QZLaAoMRPaAM+e+4apR</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>')
# Info : version plus récente publiée ($null sinon) ; Ready : version du fichier téléchargé et vérifié, prêt à installer ;
# DlVer : version en cours de téléchargement ; Hold : version mise de côté jusqu'à la vérification suivante (téléchargement
# en échec ou refusé : sinon nouvel essai toutes les 15 s) ; Saved : version déjà enregistrée pour l'utilisateur (lancement
# par le .cmd, une fois par session) ; Fail : dernier remplacement non abouti (_etat\maj-echec.json)
$UpdUI = @{ Info = $null; Checked = $null; Ready = $null; DlVer = $null; Hold = $null; Saved = $null; Fail = $null }
# numéro sans suffixe de bêta (v2.0.0-beta.3 : 2.0.0)
function Get-UpdVersion([string]$Tag) { $t = ($Tag -replace '^[vV]', '') -replace '-.*$', ''; try { [version]$t } catch { $null } }
# version publiée plus récente que celle lancée ; une bêta est plus ancienne que la version finale du même numéro (bêtas
# publiées en préversion : jamais proposées par releases/latest)
function Test-UpdNewer([string]$Tag, [string]$Cur) {
    $n = Get-UpdVersion $Tag; $c = Get-UpdVersion $Cur
    if (-not $n -or -not $c) { return $false }
    ($n -gt $c) -or ($n -eq $c -and $Cur -match '-beta' -and $Tag -notmatch '-beta')
}
# décision de la mise à jour obligatoire : 'none' (rien à faire : pas de version plus récente, ou échec récent, délai
# pas écoulé), 'download' (télécharger, même pendant une tâche), 'wait' (téléchargement en cours, ou version prête mais tâche en
# cours ou activité du pied de page autre que le téléchargement de la mise à jour ($Busy : la couper laisserait le poste à
# moitié modifié), ou boîte de dialogue ouverte), 'install' (installer et relancer, fenêtre affichée et utilisée comprise :
# 2.0.6, avant attente de 5 min sans utilisation de la fenêtre)
function Get-UpdAction([bool]$Newer, [bool]$RecentFail, [bool]$Ready, [bool]$Downloading, [bool]$Busy, [bool]$Dialog) {
    if (-not $Newer -or $RecentFail) { return 'none' }
    if (-not $Ready) { if ($Downloading) { return 'wait' } else { return 'download' } }
    if ($Busy -or $Dialog) { return 'wait' }
    'install'
}
# nombre d'essais déjà en échec pour cette version ($Fail = { Version; Date; Essais }) : 0 pour une autre version ou
# sans échec ; Essais absent (enregistrement plus ancien) ou illisible = 1. Champ « Essais » et non « Count » : tout
# objet a une propriété Count implicite en PowerShell (valeur 1, ou nombre d'entrées d'une table de hachage)
function Get-UpdFailCount($Fail, [string]$Version) {
    if (-not $Fail -or -not $Version -or "$($Fail.Version)" -ne $Version) { return 0 }
    $v = $(if ($Fail -is [hashtable]) { $Fail['Essais'] } elseif ($Fail.PSObject.Properties['Essais']) { $Fail.PSObject.Properties['Essais'].Value } else { $null })
    $n = 0; if (-not [int]::TryParse("$v", [ref]$n) -or $n -lt 1) { $n = 1 }
    $n
}
# délai avant de retenter une version en échec : 6 h au 1er échec, 24 h au 2e, 72 h à partir du 3e (plafond). Un
# remplacement refusé à chaque fois (antivirus) ne ferme plus l'application toutes les 6 h ; remis à zéro par une
# nouvelle version publiée ou par une mise à jour réussie (échec mémorisé effacé)
function Get-UpdFailDelay([int]$Count) { if ($Count -ge 3) { 72 } elseif ($Count -eq 2) { 24 } else { 6 } }
# version en échec récent : remplacement non abouti de cette même version, délai (Get-UpdFailDelay) pas encore écoulé
# ($Fail relu de _etat\maj-echec.json, $null si absent). Sans cela, un remplacement refusé à chaque fois fermait et
# relançait l'application en boucle. Date illisible ou dans le futur (horloge reculée) : pas d'échec récent, au pire un
# essai de plus (l'échec suivant réécrit la date). Date déjà convertie (ConvertFrom-Json de PowerShell 7) acceptée.
function Test-UpdFailRecent([string]$Version, $Fail, [datetime]$Now) {
    $n = Get-UpdFailCount $Fail $Version; if (-not $n) { return $false }
    $d = [datetime]::MinValue
    if ($Fail.Date -is [datetime]) { $d = $Fail.Date }
    elseif (-not [datetime]::TryParse("$($Fail.Date)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $false }
    $age = $Now - $d
    ($age -ge [TimeSpan]::Zero) -and ($age.TotalHours -lt (Get-UpdFailDelay $n))
}
# relance dans le même état que la fenêtre au moment de la mise à jour : 'hidden' (pas visible : cachée dans la zone de
# notification), 'min' (réduite dans la barre des tâches, $State = 'Minimized') ou '' (affichée). Revue finale : avant,
# Test-UpdRelaunchHidden ne connaissait que la fenêtre cachée ; réduite, elle était relancée affichée et activée, au
# premier plan devant le travail de l'utilisateur
function Get-UpdRelaunchMode([bool]$Visible, [string]$State) {
    if (-not $Visible) { return 'hidden' }
    if ($State -eq 'Minimized') { return 'min' }
    ''
}
# activités du pied de page qui font attendre l'installation : seules les opérations lancées par l'utilisateur (DNS,
# pare-feu du Bureau à distance, analyse antivirus, file d'attente). Ne font pas attendre : le téléchargement de la mise à
# jour elle-même, le suivi BitLocker (simple relevé, affiché aussi en pause, parfois indéfiniment : il bloquait la mise à
# jour) et les recherches Windows Update / constructeur (lecture seule, interrompues sans conséquence, relancées à
# l'ouverture de la nouvelle version). Activité inconnue : attente (une nouvelle opération est protégée par défaut)
function Test-UpdActBusy([string[]]$Keys) {
    $passive = 'UpdDl', 'BitLocker', 'WuSearch', 'OemSearch'
    [bool](@($Keys | Where-Object { $_ -and $_ -notin $passive }).Count)
}
# tâches de fond ($BgJobs, hors pied de page) : 'wait' (opération qui change le poste ou les données de l'utilisateur, ou
# opération visible lancée par lui : la fermeture la couperait, Exit-App arrête les tâches et les processus enfants),
# 'passive' (lecture, recherche, relevé : interrompue sans conséquence, refaite à l'ouverture de la nouvelle version ;
# tâches de la mise à jour elle-même, statistiques, surveillance de l'interface) ou 'unknown'. Revue finale : avant,
# seules la tâche principale, les activités du pied de page et Get-CloseWarning comptaient (installation du pilote PawnIO
# lancée seule, langue de Windows ou d'Office, suppression de doublons, commande du terminal... coupées). Toute clé de
# Start-BgJob / Start-OemJob doit figurer ici (contrôlé par les tests)
function Get-UpdJobClass([string]$Key) {
    $wait = 'AvAct', 'AvScan', 'BitLocker', 'BtOp', 'Dns', 'DupDel', 'Game', 'LeftDel', 'NvTweak', 'OemInst', 'OemTool', 'OffLang', 'PawnSetup',
        'Port', 'Rapport', 'RdpFw', 'Reboot', 'Shell', 'SoftFix', 'SvcAct', 'TreeDel', 'TskAct', 'Usb', 'W11', 'WinLang', 'WuHide'
    $passive = 'Acc', 'Appx', 'AppsIcons', 'AppsInv', 'AvThreats', 'BlPoll', 'Bt', 'Clean', 'Ctx', 'Diag', 'Gpu', 'GpuNow', 'SuImpact', 'Hist', 'Info', 'InfoDisk',
        'InfoPrn', 'Lic', 'NetConn', 'Oem', 'RestPts', 'ScrBright', 'Soft', 'SoftAdv', 'SoftDl', 'SoftExtra', 'SoftMeta', 'SoftNotes', 'SoftVer',
        'Ssid', 'Stat', 'SvcRead', 'Temp', 'TskRead', 'TwPrefetch', 'Upd', 'UpdDl', 'Watchdog', 'Wifi', 'WinPacks', 'Wu', 'WuHist'
    if ($Key -cin $wait) { 'wait' } elseif ($Key -cin $passive) { 'passive' } else { 'unknown' }
}
# une tâche de fond fait attendre l'installation : toute clé non passive (clé inconnue : attente, une nouvelle opération
# est protégée par défaut)
function Test-UpdJobBusy([string[]]$Keys) {
    [bool](@($Keys | Where-Object { $_ -and (Get-UpdJobClass $_) -ne 'passive' }).Count)
}
# échec mémorisé relu au lancement sans résultat du script de remplacement : 'stale' (version pas plus récente que celle
# lancée, Test-UpdNewer, ou numéro illisible : à effacer), 'blocked' (échec écrit juste avant la fermeture, Pending, et la
# version attendue n'est pas lancée : script de remplacement jamais exécuté ou interrompu, antivirus par exemple), 'keep'
# (échec déjà signalé). Revue finale : une bêta (2.0.6-beta.2) en échec vers la finale du même numéro (2.0.6) garde son
# échec (avant : numéros comparés sans le suffixe, échec effacé comme si la finale était installée)
function Get-UpdFailState([string]$FailVersion, [bool]$Pending, [string]$Current) {
    if (-not (Test-UpdNewer $FailVersion $Current)) { return 'stale' }
    if ($Pending) { 'blocked' } else { 'keep' }
}
# empreinte SHA-256 et taille publiées dans les notes de la version (exe de la branche « binaires ») : Digest
# 'sha256:<hex>' en minuscules ou $null, Size en octets ou $null. Bibliothèque préfixée aux deux tâches de fond ci-dessous ;
# lancer.ps1 (autonome) lit l'empreinte avec la même expression (contrôlé par les tests)
$UpdNoteLib = @'
function ConvertFrom-ReleaseNote([string]$Body) {
    $n = @{ Digest = $null; Size = $null; Sig = $null }
    if ($Body -match '(?i)Signature\W+([A-Za-z0-9+/]{300,}={0,2})') { $n.Sig = $Matches[1] }
    if ($Body -match '(?i)SHA-?256\W+([0-9a-f]{64})') { $n.Digest = 'sha256:' + $Matches[1].ToLower() }
    if ($Body -match '(?i)taille\W+(\d+)\s*octets') { $n.Size = [long]$Matches[1] }
    $n
}
# signature de publication : $null si acceptée, sinon le motif. Numéro de version signé avec l'empreinte : une ancienne
# version signée ne peut pas être republiée sous un nouveau numéro
function Test-UpdSignature([string]$Version, [string]$Sha, [string]$Sig, [string[]]$Keys) {
    $k = @($Keys | Where-Object { $_ }); if (-not $k.Count) { return $null }
    if (-not $Sig) { return 'version publiée sans signature' }
    $b = [Text.Encoding]::UTF8.GetBytes(('Oliv_Maintenance|{0}|{1}' -f $Version, $Sha.ToLower()))
    foreach ($x in $k) {
        $rsa = [Security.Cryptography.RSACryptoServiceProvider]::new()
        try { $rsa.PersistKeyInCsp = $false; $rsa.FromXmlString($x); if ($rsa.VerifyData($b, 'SHA256', [Convert]::FromBase64String($Sig))) { return $null } }
        catch { $null = $_ } finally { $rsa.Dispose() }
    }
    'signature de la version non reconnue'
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
    # 2.0.5 : notes et page de la version plus lues (avant : fenêtre « Nouveautés » du bandeau retiré)
    $r.Tag = "$($j.tag_name)"; $rn = ConvertFrom-ReleaseNote "$($j.body)"; $r.Sig = $rn.Sig
    $a = @($j.assets | Where-Object { "$($_.name)" -like '*.exe' })[0]
    if ($a) { $r.Url = "$($a.browser_download_url)"; $r.Name = "$($a.name)"; $r.Size = [long]$a.size; $r.Digest = "$($a.digest)" }
    else {
        # exe hors des pièces jointes de la version : branche « binaires » du dépôt, empreinte SHA-256 dans les notes
        $v = "$($j.tag_name)" -replace '^[vV]', ''; $r.Name = "Oliv_Maintenance_$v.exe"
        $r.Url = 'https://raw.githubusercontent.com/{0}/binaires/{1}' -f $Sync.UpdRepo, $r.Name
        $r.Digest = $rn.Digest; $r.Size = $rn.Size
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
        $nv = $null; $cv = $null; [void][version]::TryParse($v, [ref]$nv); [void][version]::TryParse(("$($p.Cur)" -replace '-beta.*$', ''), [ref]$cv)
        # bêta lancée : la finale du même numéro est plus récente
        if (-not $nv -or ($cv -and ($nv -lt $cv -or ($nv -eq $cv -and "$($p.Cur)" -notmatch '-beta')))) { throw "la dernière version publiée ($v) n'est pas plus récente que celle installée ($($p.Cur)) : rien à installer" }
        $p.Url = 'https://raw.githubusercontent.com/{0}/binaires/{1}' -f $p.Repo, $name; $p.Tag = "$($j.tag_name)"
        $rn = ConvertFrom-ReleaseNote "$($j.body)"; $p.Digest = $rn.Digest; $p.Size = $rn.Size; $p.Sig = $rn.Sig
        $st.Retarget = $v
        $rq = [Net.HttpWebRequest]::Create($p.Url); $rq.UserAgent = 'Oliv_Maintenance'; $rq.Timeout = 20000; $rq.ReadWriteTimeout = 30000
        $rs = $rq.GetResponse()
    }
    $part = $p.Dest + '.part'; $in = $null; $out = $null; $ok = $false
    # délais : 30 s sans aucun octet reçu (ReadWriteTimeout, avant 5 min par défaut) et 15 min au total (avant : aucune limite,
    # un réseau au compte-gouttes gardait le téléchargement ouvert indéfiniment) ; .part supprimé en cas d'échec. Dossier et
    # .part créés dans le try : un échec (fichier verrouillé par l'antivirus) ferme aussi la connexion. 2.0.5 : plus
    # d'annulation (mise à jour obligatoire ; avant : Interrompre dans le pied de page, lu entre deux blocs)
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $p.Dest))
        $tot = [long]$rs.ContentLength; $in = $rs.GetResponseStream()
        $out = [IO.File]::Create($part); $buf = New-Object byte[] 65536; $done = 0L; $limit = [DateTime]::Now.AddMinutes(15)
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $n); $done += $n; if ($tot -gt 0) { $st.Pct = [int](100 * $done / $tot) }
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
    $why = Test-UpdSignature ("$($p.Tag)" -replace '^[vV]', '') $got "$($p.Sig)" @($p.Keys)
    if ($why) { throw "mise à jour refusée : $why" }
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
# délai (minutes) avant de refaire une recherche en échec : 2, 10 puis 30 ; 0 = attendre la recherche suivante (6 h)
function Get-UpdRetryDelay([int]$Tries) { switch ($Tries) { 1 { 2 } 2 { 10 } 3 { 30 } default { 0 } } }
# message de l'utilisateur : la cause en clair, le détail technique reste dans le fichier journal
function Get-UpdErrorText([string]$Raw, [int]$Min) {
    $c = $(if ($Raw -match 'aucune version publiée') { 'aucune version publiée' } elseif ($Raw -match '\(?(403|429)\)?') { 'trop de demandes, GitHub fait patienter' } elseif ($Raw -match '\(?5\d\d\)?') { 'GitHub est momentanément indisponible' } else { 'pas de connexion à Internet, ou GitHub est bloqué sur ce réseau' })
    'Recherche de mise à jour impossible : {0}.{1}' -f $c, $(if ($Min) { " Nouvel essai dans $Min min." } else { ' Nouvel essai automatique plus tard.' })
}
function Start-UpdCheck([bool]$Manual = $false) {
    if ($Manual) { $UpdUI.Tries = 0 }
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
        $raw = $(if ($r) { "$($r.Error)" } else { 'tâche interrompue' })
        # nouvel essai rapproché (avant : 6 h après, alors que le réseau n'est souvent pas encore prêt à l'ouverture de session)
        $UpdUI.Tries = [int]$UpdUI.Tries + 1; $min = Get-UpdRetryDelay $UpdUI.Tries
        $UpdUI.Retry.Stop(); if ($min) { $UpdUI.Retry.Interval = [TimeSpan]::FromMinutes($min); $UpdUI.Retry.Start() }
        Write-FileLog "Recherche de mise à jour impossible : $raw" 'WARN'
        $m = Get-UpdErrorText $raw $min
        if ($UpdUI.Manual) { Write-UiLog $m 'WARN' }
        Update-UpdStatus $m; return
    }
    $UpdUI.Tries = 0; $UpdUI.Retry.Stop()
    $new = Get-UpdVersion $r.Tag
    # dernière version publiée mémorisée : affichée dès l'ouverture des Paramètres, sans nouvelle vérification
    $UpdUI.Latest = $new
    # chaque vérification réussie (ouverture, 6 h, bouton Rechercher des Paramètres) redonne sa chance à une version mise de
    # côté après un téléchargement en échec ou refusé
    $UpdUI.Hold = $null
    if ((Test-UpdNewer "$($r.Tag)" $AppVersion) -and $r.Url) {
        $chg = -not $UpdUI.Info -or "$($UpdUI.Info.Tag)" -ne "$($r.Tag)"
        # autre version que celle déjà téléchargée (nouvelle publication entre-temps) : fichier prêt abandonné, la nouvelle
        # version est téléchargée et vérifiée à son tour
        if ($chg) { $UpdUI.Ready = $null }
        $UpdUI.Info = $r
        if ($chg -or $UpdUI.Manual) { Write-UiLog ('Nouvelle version disponible : {0} (installée : {1}).' -f $new, $AppVersionLabel) 'APP' }
        # 2.0.5 : plus de bandeau ; même circuit automatique pour une recherche demandée (avant : bandeau « Mettre à jour »)
        Update-UpdStatus (Get-UpdAvailText "$new" $UpdUI.Fail ([DateTime]::Now))
        # minuteur démarré avant la décision : arrêté par elle s'il n'y a rien à attendre (version mise de côté)
        $UpdUI.Auto.Start(); Invoke-UpdAuto
    } else {
        # version annoncée retirée du dépôt : fichier déjà téléchargé abandonné (retiré du dossier protégé au lancement suivant)
        $UpdUI.Info = $null; $UpdUI.Ready = $null; $UpdUI.Auto.Stop()
        if ($UpdUI.Manual) { Write-UiLog "Oliv_Maintenance $AppVersionLabel est à jour." 'APP' }
        Update-UpdStatus (Get-UpdUpToDate)
    }
}
# 2.0.5 : statistiques d'utilisation anonymes. Rien n'est enregistré sur le poste ; seul le nom de l'application et sa
# version partent vers le relais des rapports ($ReportRelay, défini dans 95b, lu à l'exécution seulement), route /stat :
# le relais compte les postes actifs par jour sans garder d'identifiant. Actives par défaut, désactivables depuis la
# 2.0.13 (Paramètres > Général > Confidentialité) ; rien dans le Journal affiché (échec : fichier journal seulement, un seul nouvel essai 10 min après, puis à l'occasion suivante).
# adresse /stat du relais (même hôte, https seulement) ; '' si le relais est vide ou illisible
function Get-StatUrl([string]$Relay) {
    $u = $null
    if (-not $Relay -or -not [uri]::TryCreate($Relay, [UriKind]::Absolute, [ref]$u) -or $u.Scheme -ne 'https') { return '' }
    'https://{0}/stat' -f $u.Authority
}
# JSON compact envoyé : application et version, rien d'autre (ConvertTo-Json échappe les caractères spéciaux)
function Get-StatBody([string]$Version) {
    ConvertTo-Json -Compress -InputObject ([ordered]@{ app = 'Oliv_Maintenance'; version = "$Version" })
}
$StatScript = @'
$Sync.StatErr = $null
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $b = [Text.Encoding]::UTF8.GetBytes($Sync.StatBody)
    [void](Invoke-RestMethod -Uri $Sync.StatUrl -Method Post -Body $b -ContentType 'application/json; charset=utf-8' -Headers @{ 'User-Agent' = 'Oliv_Maintenance' } -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop)
} catch { $Sync.StatErr = $_.Exception.Message }
'@
# $Retry : envoi du nouvel essai (Test-StatRetry : pas d'autre essai après lui)
function Start-StatPing([bool]$Retry = $false) {
    if (-not $Tray.Stats) { return }
    if ($BgJobs.ContainsKey('Stat')) { return }
    $url = Get-StatUrl $ReportRelay
    if (-not $url) { return }
    $Sync.StatUrl = $url; $Sync.StatBody = Get-StatBody "$AppVersion"; $Sync.StatErr = $null; $StatUI.Retry = $Retry
    Start-BgJob 'Stat' $StatScript
}
# nouvel essai après un échec : un seul (réseau pas encore prêt à l'ouverture de session : sinon poste non compté de la
# journée), jamais après l'échec du nouvel essai lui-même (pas de boucle) ; le minuteur de 6 h continue comme avant
function Test-StatRetry([string]$Err, [bool]$WasRetry) { [bool]$Err -and -not $WasRetry }
# revue finale : envoi du démarrage 60 s après l'ouverture (Start), une fois les collectes de l'ouverture passées (avant :
# au premier repos, un runspace de plus au milieu des collectes) ; nouvel essai 10 min après un échec (Again)
$StatUI = @{ Retry = $false }
$StatUI.Start = [Windows.Threading.DispatcherTimer]::new(); $StatUI.Start.Interval = [TimeSpan]::FromSeconds(60)
$StatUI.Start.Add_Tick({ $StatUI.Start.Stop(); try { Start-StatPing } catch { Write-Ignored 'Statistiques d''utilisation' $_ } })
$StatUI.Again = [Windows.Threading.DispatcherTimer]::new(); $StatUI.Again.Interval = [TimeSpan]::FromMinutes(10)
$StatUI.Again.Add_Tick({ $StatUI.Again.Stop(); try { Start-StatPing $true } catch { Write-Ignored 'Statistiques d''utilisation' $_ } })
$BgJobDone['Stat'] = {
    if (-not $Sync.StatErr) { return }
    Write-FileLog "Statistiques : envoi impossible ($($Sync.StatErr))." 'WARN'
    if (Test-StatRetry "$($Sync.StatErr)" ([bool]$StatUI.Retry)) { $StatUI.Again.Stop(); $StatUI.Again.Start() }
}
# version disponible (en-tête des Paramètres, à l'ouverture des Paramètres et après chaque recherche : même texte partout).
# 2.0.6 : installation immédiate (avant : « dès que l'application ne sert plus », attente de 5 min sans utilisation)
function Get-UpdAvailText([string]$Ver, $Fail, [datetime]$Now) {
    if (Test-UpdFailRecent $Ver $Fail $Now) { 'Version {0} disponible : installation non aboutie, nouvel essai automatique plus tard.' -f $Ver }
    else { 'Version {0} disponible : téléchargement et installation immédiats, puis redémarrage de l''application.' -f $Ver }
}
function Get-UpdUpToDate { 'À jour' + $(if ($UpdUI.Latest) { '  ·  dernière version publiée : {0}' -f $UpdUI.Latest } else { '' }) }
function Update-UpdStatus([string]$Text) {
    $t = $Text + $(if ($UpdUI.Checked) { '  ·  vérifié {0:HH:mm}' -f $UpdUI.Checked } else { '' })
    if ($SetUI.HeroStatus) { $SetUI.HeroStatus.Text = $t; $SetUI.HeroStatus.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($UpdUI.Info) { 'WarnFgBrush' } elseif ($UpdUI.Checked) { 'OkFgBrush' } else { 'MutedBrush' })) }
}
# téléchargement dans le dossier protégé de l'application (C:\ProgramData\Oliv_Maintenance\MiseAJour, écriture réservée
# aux administrateurs : le fichier vérifié ne peut pas être remplacé avant son lancement en administrateur), puis bascule ;
# copie pour l'utilisateur à côté de l'exe en cours (sinon dans Téléchargements), jamais lancée par l'application
$UpdDlDir = Join-Path $env:ProgramData 'Oliv_Maintenance\MiseAJour'
$UpdResultFile = Join-Path $UpdDlDir 'resultat.txt'
# 2.0.9 : version précédente gardée et témoin d'ouverture de la nouvelle (retour en arrière, Get-UpdHelperText)
$UpdPrevFile = Join-Path $UpdDlDir 'precedent.exe'
$UpdOkFile = Join-Path $UpdDlDir 'ouverte.txt'
# 2.0.10 : version mise en place mais pas encore vue ouverte (« version|heure UTC en ticks ») : lue par le lanceur
# (Lanceur.cs), qui remet la version précédente si le script de remplacement a été coupé (redémarrage du PC pendant l'attente)
$UpdTryFile = Join-Path $UpdDlDir 'essai.txt'
# 2.0.10 : copie pour l'utilisateur à faire une fois la nouvelle version ouverte (Complete-UpdOpen)
$UpdCopyFile = Join-Path $UpdDlDir 'copie.json'
# fichier témoin de la relance dans le même état (2.0.5) : écrit juste avant la fermeture pour mise à jour quand la fenêtre
# est cachée dans la zone de notification ou réduite dans la barre des tâches (contenu : 'hidden' ou 'min',
# Get-UpdRelaunchMode), lu puis supprimé au démarrage suivant (Read-UpdRelaunchMode, appelé par Start-MainWindow).
# Dossier protégé : aucun programme de l'utilisateur ne peut faire démarrer l'application cachée
$UpdRelaunchFile = Join-Path $UpdDlDir 'relance-etat'
# dernier remplacement non abouti { Version; Date; Essais; Pending } (2.0.5) : cette version n'est retentée qu'après un
# délai croissant (Test-UpdFailRecent : 6 h, 24 h, puis 72 h) ; écrit par Complete-UpdInstall et Test-UpdResult,
# supprimé par une mise à jour réussie, relu à chaque lancement
$UpdFailFile = Join-Path (Get-LogPath 'Etat') 'maj-echec.json'
try { $UpdUI.Fail = (Read-JsonState $UpdFailFile 'Mise à jour : échec mémorisé').Data } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
# résultat de la dernière mise à jour (écrit par le script de remplacement) : lu une fois au lancement puis supprimé.
# Renvoie le message du Journal ($null si tout va bien ou rien à signaler). 2.0.5 : une seule ligne, nouvel essai
# automatique (avant : boîte qui renvoyait au bandeau « Mettre à jour », retiré)
function Get-UpdResultText([string]$Line, [string]$Current) {
    $f = "$Line".Trim() -split '\|'; if ($f.Count -lt 2 -or -not $f[0]) { return $null }
    $want = $f[0]; $res = $f[1]
    $cv = $null; $wv = $null; [void][version]::TryParse($Current, [ref]$cv); [void][version]::TryParse($want, [ref]$wv)
    if ($res -eq 'ok' -and ($null -eq $wv -or ($cv -and $cv -ge $wv))) { return $null }
    switch ($res) {
        'empreinte' { "La mise à jour vers la version $want n'a pas été appliquée : le fichier téléchargé a été modifié avant son installation (empreinte différente). La version $Current est toujours en place." }
        'verrou' { "La mise à jour vers la version $want n'a pas été appliquée : le fichier de l'application est resté verrouillé (antivirus, autre lancement en cours). La version $Current est toujours en place." }
        'plantage' { "La version $want ne s'ouvrait pas sur ce PC : la version $Current a été remise en place. Utiliser le raccourci habituel ; une version corrigée sera installée dès sa publication." }
        'ok' { "La version $want a été installée, mais c'est la version $Current qui est ouverte (ancien fichier de l'application lancé ?) : relancer l'application par son raccourci habituel." }
        default { $null }
    }
}
# 2.0.5 : ligne WARN dans le Journal, sans boîte (avant : Show-Info). Remplacement non abouti, y compris « ok » avec
# l'ancienne version ouverte (exe publié sous un mauvais numéro : sinon téléchargé et installé de nouveau à chaque
# lancement) : version, heure et nombre d'essais mémorisés (_etat\maj-echec.json), pas de nouvel essai avant le délai
# (Get-UpdFailDelay). Essai déjà compté par l'échec écrit avant la fermeture (Complete-UpdInstall, Pending) : repris tel
# quel. Mise à jour appliquée : échec mémorisé supprimé (compteur remis à zéro). Sans résultat : échec écrit avant la
# fermeture alors que la version attendue n'est pas lancée = script de remplacement jamais exécuté (bloqué par
# l'antivirus) ou interrompu : signalé une fois (avant ce contrôle, l'application se fermait sans revenir à chaque
# ouverture de session) ; échec d'une version déjà installée : effacé.
function Test-UpdResult {
    if ([AppDomain]::CurrentDomain.GetData('OlivMFatal')) { return }
    if (-not (Test-Path -LiteralPath $UpdResultFile)) {
        $f = $UpdUI.Fail; if (-not $f) { return }
        switch (Get-UpdFailState "$($f.Version)" ([bool]$f.Pending) "$AppVersion") {
            'stale' {
                $UpdUI.Fail = $null
                try { if ([IO.File]::Exists($UpdFailFile)) { [IO.File]::Delete($UpdFailFile) } } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
            }
            'blocked' {
                # même date (délai compté depuis la tentative) et même nombre d'essais, Pending retiré : signalé une seule fois
                $n = Get-UpdFailCount $f "$($f.Version)"
                $UpdUI.Fail = [pscustomobject]@{ Version = "$($f.Version)"; Date = "$($f.Date)"; Essais = $n }
                try { Write-FileAtomic $UpdFailFile ($UpdUI.Fail | ConvertTo-Json -Compress) -NoBackup } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
                Write-UiLog ("La mise à jour vers la version {0} n'a pas été appliquée : le programme de remplacement n'a pas pu s'exécuter (bloqué par l'antivirus ?). La version {1} est toujours en place, nouvel essai automatique dans {2} h." -f $f.Version, $AppVersion, (Get-UpdFailDelay $n)) 'WARN'
            }
        }
        return
    }
    $l = ''; try { $l = [IO.File]::ReadAllText($UpdResultFile) } catch { Write-Ignored 'Résultat de la mise à jour' $_ }
    try { Remove-Item -LiteralPath $UpdResultFile -Force -ErrorAction Stop } catch { Write-Ignored 'Résultat de la mise à jour' $_ }
    $m = Get-UpdResultText $l "$AppVersion"
    Write-FileLog "Mise à jour : résultat « $("$l".Trim()) », version lancée $AppVersion." 'INFO'
    if (-not $m) {
        $UpdUI.Fail = $null
        try { if ([IO.File]::Exists($UpdFailFile)) { [IO.File]::Delete($UpdFailFile) } } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
        return
    }
    $lf = "$l".Trim() -split '\|'
    # version qui ne s'ouvre pas : délai le plus long d'emblée (72 h), chaque essai ferme l'application plusieurs minutes
    $n = [math]::Max($(if ($lf[1] -eq 'plantage') { 3 } else { 1 }), [int](Get-UpdFailCount $UpdUI.Fail $lf[0]))
    $UpdUI.Fail = [pscustomobject]@{ Version = $lf[0]; Date = [DateTime]::Now.ToString('s'); Essais = $n }
    try { Write-FileAtomic $UpdFailFile ($UpdUI.Fail | ConvertTo-Json -Compress) -NoBackup } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
    # délai du nouvel essai annoncé (remplacement refusé) ; ancienne version ouverte : le message dit déjà quoi faire
    Write-UiLog ($m + $(if ($lf[1] -notin 'ok', 'plantage') { ' Nouvel essai automatique dans {0} h.' -f (Get-UpdFailDelay $n) } else { '' })) 'WARN'
}
# état de relance demandé par la mise à jour : 'hidden', 'min' ou '' ; témoin lu puis supprimé (une seule fois). Pris en
# compte seulement si le script de remplacement a tourné (résultat écrit juste avant la relance, lu plus tard par
# Test-UpdResult) et dans les 10 min : script bloqué ou interrompu, l'ouverture suivante par l'utilisateur doit afficher
# la fenêtre. Contenu autre que 'hidden' ou 'min' : ''
function Read-UpdRelaunchMode {
    $f = [IO.FileInfo]::new($UpdRelaunchFile); if (-not $f.Exists) { return '' }
    $age = [DateTime]::Now - $f.LastWriteTime
    $m = ''; try { $m = [IO.File]::ReadAllText($f.FullName).Trim() } catch { Write-Ignored 'Mise à jour : relance dans le même état' $_ }
    try { $f.Delete() } catch { Write-Ignored 'Mise à jour : relance dans le même état' $_ }
    if ($m -cnotin 'hidden', 'min' -or -not [IO.File]::Exists($UpdResultFile) -or $age.TotalMinutes -lt 0 -or $age.TotalMinutes -ge 10) { return '' }
    $m
}
# téléchargement coupé par une fermeture de l'application (le runspace est arrêté sans son finally) : .part retiré au démarrage
try { Get-ChildItem -LiteralPath $UpdDlDir -Filter '*.part' -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction Stop } catch { Write-Ignored 'Mise à jour : fichier partiel' $_ }
# mise à jour téléchargée mais pas installée (application fermée avant l'installation) : .new retiré au démarrage
# (retéléchargé et revérifié aussitôt par le circuit automatique)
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
    $ver = "$(Get-UpdVersion $r.Tag)"
    # 2.0.5 : refus consigné dans le Journal, sans boîte (avant : boîte d'avertissement), version mise de côté jusqu'à la
    # vérification suivante (sinon nouvel essai et nouvelle ligne toutes les 15 s). Tâche en cours : plus de refus (avant :
    # « Mettre à jour une fois terminée »), le téléchargement se fait pendant la tâche, seule la fermeture attend
    # (Get-UpdAction)
    if ("$($r.Digest)" -notmatch '^sha256:[0-9a-fA-F]{64}$') {
        $UpdUI.Hold = $ver
        Write-UiLog ('Mise à jour {0} refusée : empreinte SHA-256 non publiée avec la version, intégrité du fichier invérifiable.' -f $ver) 'WARN'; return
    }
    if (-not $AppDirSafe) {
        $UpdUI.Hold = $ver
        Write-UiLog 'Mise à jour impossible : droits du dossier C:\ProgramData\Oliv_Maintenance non sécurisés (fermer puis relancer l''application pour les remettre en conformité).' 'WARN'; return
    }
    $exe = "$env:_OLIVM_EXE"
    $dir = $(if ($exe -and (Test-Path -LiteralPath $exe)) { Split-Path -Parent $exe } else { Join-Path $UserProfilePath 'Downloads' })
    # nom fixe sur le poste (Oliv_Maintenance.exe), sans numéro de version : version et logo portés par le fichier lui-même.
    # Téléchargé dans le dossier protégé (.new), substitué après la fermeture
    $Sync.UpdDl = [hashtable]::Synchronized(@{ Signers = @(Get-UpdSigner); Keys = @($UpdKeys); Sig = $r.Sig; Tag = $r.Tag; Url = $r.Url; Size = $r.Size; Digest = $r.Digest; Dest = (Join-Path $UpdDlDir 'Oliv_Maintenance.exe.new'); Target = (Join-Path $dir 'Oliv_Maintenance.exe'); Old = $exe; Repo = $UpdRepo; Cur = $AppVersion })
    $Sync.UpdDlState = [hashtable]::Synchronized(@{ Pct = 0; Ok = $false; Msg = ''; Hash = $false; Sha = '' })
    $UpdUI.DlVer = $ver; $UpdUI.Ready = $null
    # 2.0 b36 : avancement dans le pied de page avec les autres opérations (avant : dans le bandeau du haut)
    $UpdUI.DlLabel = 'Téléchargement de la version {0}' -f $ver
    Update-UpdDlActivity
    Write-UiLog ('Mise à jour : téléchargement de {0}.' -f $r.Url) 'APP'
    # notification brève au début, une fois par version (fenêtre affichée seulement : cachée, personne ne la verrait)
    if ($UpdUI.Toasted -ne $ver -and (Test-UpdShown)) { $UpdUI.Toasted = $ver; Show-Toast ('Mise à jour vers {0} en cours' -f $ver) }
    Start-BgJob 'UpdDl' ($UpdNoteLib + "`n" + $UpdDlScript)
    if (-not $UpdUI.Timer) { $UpdUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Timer.Interval = [TimeSpan]::FromMilliseconds(300); $UpdUI.Timer.Add_Tick({ try { Update-UpdDlActivity } catch { Write-Ignored 'Avancement du téléchargement' $_ } }) }
    $UpdUI.Timer.Start()
}
# ligne du pied de page : version et pourcentage. 2.0.5 : sans bouton d'arrêt (mise à jour obligatoire ; avant : Interrompre)
function Update-UpdDlActivity {
    $pct = $(if ($Sync.UpdDlState) { [double]$Sync.UpdDlState.Pct } else { [double]0 })
    Set-BgActivity 'UpdDl' ('{0}  ·  {1:N0} %  ·  fichier vérifié (empreinte publiée) avant toute installation' -f $UpdUI.DlLabel, $pct) $pct 'Mise à jour de Oliv_Maintenance : paramètres, historique et sauvegardes conservés' $null
}
$BgJobDone['UpdDl'] = {
    if ($UpdUI.Timer) { $UpdUI.Timer.Stop() }
    Remove-BgActivity 'UpdDl'
    $st = $Sync.UpdDlState; $p = $Sync.UpdDl
    # version de repli téléchargée (version annoncée retirée du dépôt) : relance sur la version réelle
    if ($st -and $st.Retarget -and $UpdUI.Info -and $p) { $UpdUI.Info.Tag = $p.Tag; $UpdUI.Info.Url = $p.Url; $UpdUI.Info.Size = $p.Size; $UpdUI.Info.Digest = $p.Digest; $UpdUI.Info.Sig = $p.Sig }
    $ver = "$(if ($st -and $st.Retarget) { $st.Retarget } else { $UpdUI.DlVer })"
    if (-not $st -or -not $st.Ok) {
        # 2.0.5 : ligne dans le Journal, sans boîte ni bandeau (avant : Show-Info puis bandeau « Mettre à jour ») ; rien n'est
        # installé, nouvel essai à la vérification suivante (6 h, bouton Rechercher ou prochain lancement)
        $m = $(if ($st -and $st.Msg) { $st.Msg } else { 'tâche interrompue' })
        $UpdUI.Hold = $ver
        Write-UiLog "Mise à jour : échec du téléchargement - $m. Nouvel essai à la prochaine vérification." 'WARN'
        return
    }
    if ($st.Retarget) { Write-UiLog ('Mise à jour : la version annoncée a été remplacée sur le dépôt, version {0} téléchargée à la place.' -f $st.Retarget) 'APP' }
    Write-UiLog ('Mise à jour téléchargée et vérifiée (empreinte SHA-256 publiée{1}) : version {0}.' -f $ver, $(if ($st.Signed) { ', éditeur vérifié' } else { '' })) 'OK'
    # lancé par le fichier .cmd : nouvel exe copié pour l'utilisateur (Téléchargements) et dossier ouvert, lancement par
    # l'utilisateur (invite UAC). 2.0.5 : une fois par session (Saved), le circuit automatique ne le refait pas toutes les 15 s
    if (-not $p.Old) {
        # dossier de l'utilisateur (modifiable sans élévation) : copie par handle, chemin réel contrôlé (Copy-UpdUserExe)
        try { Copy-UpdUserExe $p.Dest $p.Target $null $Sync.UpdDlState.Sha; Remove-Item -LiteralPath $p.Dest -Force -ErrorAction SilentlyContinue }
        catch {
            # copie impossible : message d'erreur (avant : Explorateur ouvert sur le .exe.new du dossier protégé, non lançable)
            $UpdUI.Hold = $ver
            Write-UiLog "Mise à jour : copie dans $(Split-Path $p.Target) impossible ($($_.Exception.Message))." 'ERROR'
            Show-Info "Nouvelle version téléchargée mais non enregistrée dans $(Split-Path $p.Target).`n`n$($_.Exception.Message)`n`nTélécharger l'exe depuis la page du projet." 'Error'
            return
        }
        $UpdUI.Saved = $ver
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $p.Target)
        Show-Info ("Nouvelle version enregistrée : {0}`n`nLa lancer (fichier sélectionné dans l'Explorateur) pour terminer la mise à jour." -f $p.Target)
        return
    }
    # 2.0.5 : fichier prêt, installation dès que rien ne s'y oppose (avant : confirmation « Mise à jour prête »)
    $UpdUI.Ready = $ver
    Invoke-UpdAuto
}
# fenêtres de l'application : principale et secondaires (Logiciels, Espace disque, Variables...), ouvertes ou non
function Get-UpdAppWindow { @($Window, $TreeUI.Win, $SoftUI.Win, $EnvUI.Win, $MonUI.Win, $DupUI.Win, $LeftUI.Win, $AvUI.Win) | Where-Object { $_ } }
# tâche ou opération en cours : tâche (mise à jour de logiciels comprise), activité du pied de page lancée par
# l'utilisateur (Test-UpdActBusy : analyse antivirus, file d'attente, DNS... ; pas le suivi BitLocker ni les recherches),
# tâche de fond qui change le poste ou visible (Test-UpdJobBusy : pilote PawnIO, langue, suppression, commande du
# terminal... ; pas les lectures ni les recherches), ou tout ce qui ferait demander une confirmation à la fermeture (Get-CloseWarning : suppression en cours, installation
# constructeur, file d'attente...) : la fermeture pour mise à jour ne pose ainsi jamais de question, ni n'interrompt rien.
# Tout cela finit sans action de l'utilisateur : tâche, suppression, installation, file d'attente (lancée à la fin de
# ce qui tourne ; derrière un redémarrage programmé, jusqu'à ce redémarrage ou son annulation, Test-QueueBlocked)
function Test-UpdBusy {
    [bool]($Sync.Running -or (Test-SoftUpgrading) -or (Test-UpdActBusy @($Activities.Keys)) -or (Test-UpdJobBusy @($BgJobs.Keys)) -or (Get-CloseWarning))
}
# boîte de dialogue ouverte : boucle modale en cours (Show-Dialog et toute fenêtre ouverte par ShowDialog, même sans
# propriétaire), ou fenêtre possédée par une fenêtre de l'application et visible
function Test-UpdDialog {
    if ([Windows.Interop.ComponentDispatcher]::IsThreadModal) { return $true }
    foreach ($w in @(Get-UpdAppWindow)) { foreach ($o in $w.OwnedWindows) { if ($o.IsVisible) { return $true } } }
    $false
}
# une fenêtre de l'application est affichée (ni cachée dans la zone de notification ni réduite) : la principale, ou une
# fenêtre secondaire restée ouverte (utilisable même fenêtre principale cachée)
function Test-UpdShown {
    foreach ($w in @(Get-UpdAppWindow)) { if ($w.IsVisible -and "$($w.WindowState)" -ne 'Minimized') { return $true } }
    $false
}
# mise à jour obligatoire : point de décision unique (Get-UpdAction) sur l'état actuel ; Recent = échec récent (le
# minuteur continue pour retenter dès le délai écoulé)
function Get-UpdDecision {
    $r = $UpdUI.Info
    $ver = $(if ($r) { "$(Get-UpdVersion $r.Tag)" } else { '' })
    $ready = [bool]($ver -and $UpdUI.Ready -eq $ver -and $Sync.UpdDl -and [IO.File]::Exists("$($Sync.UpdDl.Dest)"))
    $recent = Test-UpdFailRecent $ver $UpdUI.Fail ([DateTime]::Now)
    $held = [bool]($ver -and ($ver -eq $UpdUI.Hold -or $ver -eq $UpdUI.Saved))
    @{ Action = (Get-UpdAction ([bool]$r) ($recent -or $held) $ready $BgJobs.ContainsKey('UpdDl') (Test-UpdBusy) (Test-UpdDialog)); Recent = $recent }
}
# appelé à la fin de chaque vérification, à la fin du téléchargement et toutes les 15 s par $UpdUI.Auto tant qu'une
# version plus récente est connue
function Invoke-UpdAuto {
    $d = Get-UpdDecision
    switch ($d.Action) {
        # plus rien à faire : minuteur arrêté (relancé par la vérification suivante), sauf échec récent, retenté ici dès
        # le délai écoulé (Get-UpdFailDelay)
        'none' { if (-not $d.Recent) { $UpdUI.Auto.Stop() } }
        'download' { Start-UpdInstall }
        'install' { Install-UpdReady }
    }
}
# installation : fenêtre affichée = notification « Redémarrage dans la nouvelle version » puis fermeture 3 s après (sinon
# fermée avec la fenêtre avant d'être lue) ; fenêtre cachée ou réduite = fermeture aussitôt
function Install-UpdReady {
    if ($UpdUI.Go.IsEnabled) { return }
    if (Test-UpdShown) { Show-Toast 'Redémarrage dans la nouvelle version'; $UpdUI.Go.Start() }
    else { Complete-UpdInstall }
}
# Script de remplacement (texte), exécuté une fois l'application fermée. $V : n = fichier téléchargé, s = exe stable, h =
# empreinte, v = version, rf = résultat, pv = version précédente gardée, okf = témoin d'ouverture. Résultat (version|ok,
# empreinte, verrou ou plantage) écrit dans le dossier protégé, lu au lancement suivant (Test-UpdResult).
# 2.0.9 : version précédente gardée ; nouvelle version pas ouverte au bout de $Wait secondes (témoin absent) = arrêtée,
# précédente remise et relancée. Avant : une version qui plantait au démarrage bloquait le poste, la recherche d'un
# correctif n'étant jamais atteinte. Processus arrêtés : ceux de l'application lancés depuis le remplacement seulement, dans
# cette session Windows. 2.0.10 : attente comptée en tours (une mise en veille ne compte pas), prolongée tant que
# l'application tourne sans erreur fatale (PC lent, question « déjà ouvert » sans réponse) ; un seul remplacement à la fois
# sur le poste, et rien n'est refait si une autre session vient d'installer cette version
function Get-UpdHelperText([hashtable]$V, [int]$Wait) {
    $q = { param($s) "'" + ("$s" -replace "'", "''") + "'" }
    (@(foreach ($k in 'n', 's', 'h', 'v', 'rf', 'pv', 'okf', 'tf', 'cl') { '${0} = {1}' -f $k, (& $q $V[$k]) }) -join '; ') + "; `$wait = $Wait" + @'

$mx = $null; try { $mx = [Threading.Mutex]::new($false, 'Global\Oliv_Maintenance_Remplacement'); [void]$mx.WaitOne(40000) } catch { $null = $_ }
$done = $h -and (Test-Path -LiteralPath $s) -and ((Get-FileHash -LiteralPath $s -Algorithm SHA256).Hash -eq $h)
$ok = -not $done -and $h -and (Test-Path -LiteralPath $n) -and ((Get-FileHash -LiteralPath $n -Algorithm SHA256).Hash -eq $h)
$res = $(if ($done) { 'ok' } else { 'empreinte' }); $kept = $false
if ($ok) {
    $res = 'verrou'
    try { Remove-Item -LiteralPath $okf, $pv -Force -ErrorAction SilentlyContinue; if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination $pv -Force -ErrorAction Stop; $kept = $true } } catch { $kept = $false }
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
if ($res -eq 'ok' -and $kept) { try { [IO.File]::WriteAllText($tf, "$v|$([DateTime]::UtcNow.Ticks)") } catch { $null = $_ } }
try { $mx.ReleaseMutex() } catch { $null = $_ }
$t0 = [DateTime]::Now; $ses = (Get-Process -Id $PID).SessionId
$app = { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.SessionId -eq $ses -and $_.CreationDate -ge $t0 -and "$($_.CommandLine)" -like '*_OlivMScriptPath=$env:_OLIVM_SELF*' }) }
$crash = { (Test-Path -LiteralPath $cl) -and (Get-Item -LiteralPath $cl).LastWriteTime -ge $t0 }
if (Test-Path -LiteralPath $s) { Start-Process -FilePath $s }
if ($res -eq 'ok' -and $kept) {
    for ($k = 0; -not (Test-Path -LiteralPath $okf) -and $k -lt 5 * $wait; $k++) {
        if ($k -ge $wait -and ($k - $wait) % 10 -eq 0 -and ((& $crash) -or -not (& $app).Count)) { break }
        Start-Sleep -Seconds 1
    }
    Remove-Item -LiteralPath $tf -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $okf)) {
        foreach ($p in (& $app)) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        for ($i = 0; $i -lt 60; $i++) {
            try {
                Copy-Item -LiteralPath $pv -Destination ($s + '.maj') -Force -ErrorAction Stop
                [IO.File]::Replace($s + '.maj', $s, [NullString]::Value)
                [IO.File]::WriteAllText($rf, "$v|plantage"); Start-Process -FilePath $s; break
            } catch { Start-Sleep -Milliseconds 500 }
        }
    }
}
'@
}
function Complete-UpdInstall {
    # décision revue juste avant la fermeture, toutes ses entrées comprises : tâche lancée, boîte ouverte ou clic pendant les
    # 3 s de l'annonce, fichier abandonné (nouvelle version publiée entre-temps) : rien n'est fermé ni écrit, nouvel essai
    # par le minuteur (avant : tâche et boîte seulement, un clic pendant l'annonce n'empêchait pas la fermeture)
    if ((Get-UpdDecision).Action -ne 'install') { return }
    $p = $Sync.UpdDl; $want = "$($UpdUI.Ready)"
    # échec mémorisé d'avance (Pending), avant la fermeture : le script de remplacement l'efface par son résultat
    # (Test-UpdResult) ; s'il ne s'exécute jamais (bloqué par l'antivirus), l'échec reste et cette version n'est retentée
    # qu'après le délai (Get-UpdFailDelay : 6 h, 24 h, puis 72 h, un essai de plus compté à chaque tentative ; avant :
    # rien n'était écrit, l'application se fermait sans revenir à chaque lancement). Écriture impossible : pas
    # d'installation (sinon ce cas redevient une boucle), version mise de côté jusqu'à la vérification suivante
    $prevFail = $UpdUI.Fail
    $UpdUI.Fail = [pscustomobject]@{ Version = $want; Date = [DateTime]::Now.ToString('s'); Essais = (Get-UpdFailCount $prevFail $want) + 1; Pending = $true }
    try { Write-FileAtomic $UpdFailFile ($UpdUI.Fail | ConvertTo-Json -Compress) -NoBackup }
    catch { $UpdUI.Fail = $prevFail; $UpdUI.Hold = $want; Write-Ignored 'Mise à jour : échec mémorisé, installation reportée' $_; return }
    # script de remplacement (administrateur) : empreinte du fichier du dossier protégé recontrôlée, exe stable
    # (C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe, raccourcis et ouverture de session) remplacé puis lancé.
    # Empreinte différente : rien n'est remplacé, exe stable (ancienne version) relancé. Substitution répétée jusqu'à 30 s
    # (exe stable ouvert par l'antivirus ou par un lancement en cours). Le script ne touche qu'au dossier protégé : la copie
    # pour l'utilisateur (dossier de l'ancien exe, modifiable sans élévation) est faite avant par l'application, par handle
    # (Start-UpdHelper, Copy-UpdUserExe) ; avant, ce script la copiait et supprimait l'ancien exe par nom, en administrateur,
    # pendant jusqu'à 30 s d'attente (jonction posée entre-temps = écriture ou suppression d'un fichier système)
    $ps = Get-UpdHelperText @{ n = $p.Dest; s = $StableExe; h = $Sync.UpdDlState.Sha; v = $want; rf = $UpdResultFile; pv = $UpdPrevFile; okf = $UpdOkFile; tf = $UpdTryFile; cl = (Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\Erreurs\crash.log') } 180
    # script lancé par Exit-App, une fois la fenêtre réellement fermée (Start-UpdHelper) : lancé ici, il remplaçait l'exe et
    # ouvrait une 2e instance même si la fermeture était annulée ; son PID est gardé par Exit-App (arrêt des processus enfants)
    $Sync.UpdHelper = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($ps))
    # copie pour l'utilisateur sous le nom fixe à côté de l'ancien exe (Oliv_Maintenance_1.x.y.exe supprimé), jamais lancée,
    # faite par la nouvelle version une fois ouverte (Complete-UpdOpen) :
    # un fichier d'un dossier modifiable sans élévation n'est pas exécuté en administrateur. Sans objet si l'exe lancé est
    # l'exe stable
    $Sync.UpdUser = $(if ($p.Target -ne $StableExe) { @{ V = $want; T = $p.Target; O = $p.Old } } else { $null })
    # 2.0.5 : relancée dans le même état (fenêtre cachée dans la zone de notification = relance cachée, sinon la fenêtre
    # surgirait la nuit sur les postes lancés à l'ouverture de session ; réduite = relance réduite, sans prendre la main) :
    # témoin lu par le démarrage suivant
    $mode = Get-UpdRelaunchMode $Window.IsVisible "$($Window.WindowState)"
    if ($mode) { try { [IO.File]::WriteAllText($UpdRelaunchFile, $mode) } catch { Write-Ignored 'Mise à jour : relance dans le même état' $_ } }
    Write-UiLog ('Fermeture pour mise à jour vers la version {0}.' -f $want) 'APP'
    $UpdUI.Closed = $false
    # erreur pendant la fermeture (gestionnaire Closing, enregistrement de la position par exemple) : traitée comme une
    # fermeture annulée (revue finale ; avant : erreur propagée, Quit resté actif et échec mémorisé d'avance laissé, le
    # lancement suivant parlait à tort d'un remplacement bloqué par l'antivirus)
    $Tray.Quit = $true
    try { $Window.Close() } catch { Write-FileLog "Mise à jour : fermeture de l'application en erreur ($($_.Exception.Message))." 'WARN' }
    # fermeture annulée : rien n'est remplacé, la croix réduit de nouveau la fenêtre, nouvel essai par le minuteur. Testé par
    # l'événement Closed et non par IsVisible : une fenêtre cachée dans la zone de notification n'est pas visible non plus
    if (-not $UpdUI.Closed) {
        $Tray.Quit = $false; $Sync.UpdHelper = $null; $Sync.UpdUser = $null
        if ($mode) { try { [IO.File]::Delete($UpdRelaunchFile) } catch { Write-Ignored 'Mise à jour : relance dans le même état' $_ } }
        # échec mémorisé d'avance retiré : état d'avant rétabli (fichier réécrit ou supprimé)
        $UpdUI.Fail = $prevFail
        try {
            if ($prevFail) { Write-FileAtomic $UpdFailFile ($prevFail | ConvertTo-Json -Compress) -NoBackup }
            elseif ([IO.File]::Exists($UpdFailFile)) { [IO.File]::Delete($UpdFailFile) }
        } catch { Write-Ignored 'Mise à jour : échec mémorisé' $_ }
        # une seule ligne par version dans le Journal (nouvel essai toutes les 15 s)
        if ($UpdUI.CloseWarned -ne $want) { $UpdUI.CloseWarned = $want; Write-UiLog 'Mise à jour en attente : fermeture de l''application annulée, nouvel essai automatique.' 'WARN' }
        else { Write-FileLog 'Mise à jour : fermeture annulée, nouvel essai automatique.' 'WARN' }
    }
}
# minuteurs de la mise à jour obligatoire : décision toutes les 15 s (comme $SoftAutoTimer), annonce de la relance (3 s)
$UpdUI.Auto = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Auto.Interval = [TimeSpan]::FromSeconds(15)
$UpdUI.Auto.Add_Tick({ try { Invoke-UpdAuto } catch { Write-Ignored 'Mise à jour automatique' $_ } })
$UpdUI.Go = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Go.Interval = [TimeSpan]::FromSeconds(3)
$UpdUI.Go.Add_Tick({ $UpdUI.Go.Stop(); try { Complete-UpdInstall } catch { Write-Ignored 'Mise à jour automatique' $_ } })
$Window.Add_Closed({ $UpdUI.Closed = $true })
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
        if ($Old -and $Old -ne $Target -and $Old -ne $StableExe -and (Split-Path -Parent $Old) -eq $dir) { [void][_OlivM.SafeFs]::RemoveFile($Old, $dir) }
    } catch [Management.Automation.MethodInvocationException] { throw $_.Exception.InnerException }
}
# Application ouverte pour de bon, appelé en fin de démarrage (99) une fois la boucle de messages active, et à la fermeture
# (application refermée aussitôt) : témoin lu par le script de remplacement, puis copie pour l'utilisateur. Jamais après une
# erreur fatale. Avant : témoin mis en file bien avant la fin du démarrage, écrit pendant l'affichage de l'erreur fatale
function Complete-UpdOpen {
    if ([AppDomain]::CurrentDomain.GetData('OlivMFatal') -or $UpdUI.Opened) { return }
    $UpdUI.Opened = $true
    try {
        if (-not [IO.Directory]::Exists($UpdDlDir)) { return }
        [IO.File]::WriteAllText($UpdOkFile, "$AppVersion")
        if ([IO.File]::Exists($UpdTryFile)) { [IO.File]::Delete($UpdTryFile) }
    } catch { Write-Ignored 'Mise à jour : témoin d''ouverture' $_ }
    if (-not [IO.File]::Exists($UpdCopyFile)) { return }
    try {
        $u = [IO.File]::ReadAllText($UpdCopyFile) | ConvertFrom-Json; [IO.File]::Delete($UpdCopyFile)
        # mise à jour non appliquée ou retour en arrière : fichier de l'utilisateur laissé tel quel
        if ("$($u.V)" -eq "$AppVersion" -and $u.T -and [IO.File]::Exists($StableExe)) { Copy-UpdUserExe $StableExe "$($u.T)" "$($u.O)" (Get-FileSha256 $StableExe) }
    } catch { Write-FileLog "Mise à jour : copie de la nouvelle version pour l'utilisateur impossible ($($_.Exception.Message))." 'WARN' }
}
# script de remplacement de la mise à jour prête ; PID renvoyé (gardé par Exit-App), $null si rien à lancer
function Start-UpdHelper {
    if (-not $Sync.UpdHelper) { return $null }
    $enc = $Sync.UpdHelper; $Sync.UpdHelper = $null
    # copie pour l'utilisateur notée, faite par la nouvelle version une fois ouverte (Complete-UpdOpen). Avant : faite ici, le
    # fichier de Téléchargements restait la version en panne après un retour en arrière
    $u = $Sync.UpdUser; $Sync.UpdUser = $null
    try { if ($u) { [IO.File]::WriteAllText($UpdCopyFile, (ConvertTo-Json -Compress -InputObject $u)) } elseif ([IO.File]::Exists($UpdCopyFile)) { [IO.File]::Delete($UpdCopyFile) } }
    catch { Write-FileLog "Mise à jour : copie dans $(Split-Path $u.T) non préparée ($($_.Exception.Message))." 'WARN' }
    $p = Start-Process -FilePath (Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand', $enc) -WindowStyle Hidden -PassThru
    $p.Id
}
# 2.0.5 : bandeau « Nouvelle version » retiré (Mettre à jour, Nouveautés, Plus tard) : l'installation est automatique,
# l'avancement est dans le pied de page ; notes des versions publiées : Paramètres > Versions publiées (page GitHub)
# 2.0.1 : mises à jour des logiciels recherchées dès l'ouverture (avant : 30 s après, et désactivables), une fois
# l'interface prête (réseau en tâche de fond, sans effet sur l'ouverture), puis toutes les 12 h (application gardée
# ouverte dans la zone de notification) ; tâche déjà en cours (lecture de la liste, installation) : nouvel essai 15 s après
$SoftAutoTimer = [Windows.Threading.DispatcherTimer]::new(); $SoftAutoTimer.Interval = [TimeSpan]::FromHours(12)
function Invoke-SoftAutoSearch {
    try {
        if ($Sync.WgRunning -or $Sync.Running -or (Test-SoftUpgrading)) { $SoftAutoTimer.Interval = [TimeSpan]::FromSeconds(15); $SoftAutoTimer.Start(); return }
        $SoftAutoTimer.Interval = [TimeSpan]::FromHours(12); $SoftAutoTimer.Start()
        Write-FileLog 'Recherche des mises à jour des logiciels installés en arrière-plan (automatique).' 'APP'
        Start-SoftSearch
    } catch { Write-Ignored 'Recherche des mises à jour des logiciels à l''ouverture' $_ }
}
$SoftAutoTimer.Add_Tick({ $SoftAutoTimer.Stop(); Invoke-SoftAutoSearch })
[void]$Window.Dispatcher.BeginInvoke([Action]{ Invoke-SoftAutoSearch }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
# application restée ouverte (zone de notification, lancement à l'ouverture de session) : nouvelle vérification toutes les 6 h,
# sinon la version annoncée au lancement peut avoir été remplacée sur le dépôt. Téléchargement en cours : vérification
# sautée ; installation en attente : version relue (même version gardée prête, autre version téléchargée à son tour)
$UpdUI.Recheck = [Windows.Threading.DispatcherTimer]::new(); $UpdUI.Recheck.Interval = [TimeSpan]::FromHours(6)
$UpdUI.Recheck.Add_Tick({
    try { Start-StatPing } catch { Write-Ignored 'Statistiques d''utilisation' $_ }
    if (-not $BgJobs.ContainsKey('UpdDl')) { try { Start-UpdCheck $false } catch { Write-Ignored 'Recherche de mise à jour' $_ } }
})
$UpdUI.Recheck.Start()
$UpdUI.Retry = [Windows.Threading.DispatcherTimer]::new()
$UpdUI.Retry.Add_Tick({ $UpdUI.Retry.Stop(); if (-not $BgJobs.ContainsKey('UpdDl')) { try { Start-UpdCheck $false } catch { Write-Ignored 'Recherche de mise à jour' $_ } } })
# mise à jour de la session précédente non appliquée : expliquée dans le Journal une fois la fenêtre prête, avant le
# résultat de la recherche (réseau) qui en dépend (échec récent)
[void]$Window.Dispatcher.BeginInvoke([Action]{ try { Test-UpdResult } catch { Write-Ignored 'Résultat de la mise à jour' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
[void]$Window.Dispatcher.BeginInvoke([Action]{ try { Start-UpdCheck $false } catch { Write-Ignored 'Recherche de mise à jour' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
# statistiques : minuteur de 60 s démarré une fois la fenêtre prête
[void]$Window.Dispatcher.BeginInvoke([Action]{ try { $StatUI.Start.Start() } catch { Write-Ignored 'Statistiques d''utilisation' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
