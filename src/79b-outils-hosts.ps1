# ================= Fichier hosts : entrées personnelles (noms locaux, sites bloqués à la main), édition, sauvegarde ; ancien
# blocage par liste (versions précédentes, entre 2 repères) détecté et retiré sur demande, remplacé par le DNS AdGuard
# hosts lu et réécrit en ANSI (page de code du système, lecture de Windows) : octets des lignes de l'utilisateur gardés à
# l'identique (avant : lecture UTF-8 puis écriture ASCII, tout caractère accentué d'un commentaire devenait « ? »)
# fichier absent : contenu vide ; illisible (verrouillé par l'antivirus ou le service Client DNS, droits) : erreur levée,
# jamais un contenu vide (une modification réécrivait alors le fichier avec la seule nouvelle entrée, toutes les autres perdues)
function Read-HostsFile { if (-not [IO.File]::Exists($HostsFile)) { return '' }; [IO.File]::ReadAllText($HostsFile, [Text.Encoding]::Default) }
# contenu découpé pour une modification ; lecture impossible : message, Journal, $null (aucune modification)
function Read-HostsPart {
    try { Split-HostsContent (Read-HostsFile) }
    catch {
        Write-UiLog "Fichier hosts illisible : $($_.Exception.Message)" 'ERROR'
        Show-Info "Lecture du fichier hosts impossible (fichier ouvert par l'antivirus ou le service Client DNS ?) : aucune modification faite. Réessayer dans un instant.`n`n$($_.Exception.Message)" 'Error'
        $null
    }
}
# contenu hors bloc de blocage, et bloc (lignes) séparés
# Repère de fin absent (retiré à la main) : avant, tout ce qui suivait le repère de début était classé dans le bloc, et les
# entrées personnelles placées après étaient effacées par « Retirer l'ancien blocage ». Bloc limité alors au repère et aux
# lignes qui suivent jusqu'à la dernière ligne « 0.0.0.0 ... » (commentaires et lignes vides du milieu de la liste compris),
# avant la première entrée qui n'est pas un blocage ; le reste est gardé.
function Split-HostsContent([string]$Text) {
    $own = [Collections.Generic.List[string]]::new(); $blk = [Collections.Generic.List[string]]::new()
    $ls = @($Text -split "`r?`n"); $i = 0
    while ($i -lt $ls.Count) {
        $l = $ls[$i]
        if (-not $l.StartsWith($HostsMarkA)) { [void]$own.Add($l); $i++; continue }
        $end = -1; for ($j = $i + 1; $j -lt $ls.Count; $j++) { if ($ls[$j].StartsWith($HostsMarkB)) { $end = $j; break } }
        if ($end -lt 0) {
            $last = $i
            for ($j = $i + 1; $j -lt $ls.Count; $j++) {
                $t = $ls[$j].Trim()
                # en-tête de la liste (localhost, broadcasthost, ip6-...) : traversé sans fin du bloc
                if ($t -match '^0\.0\.0\.0\s') { $last = $j }
                elseif ($t -and -not $t.StartsWith('#') -and $t -notmatch '^\S+\s+(localhost(\.localdomain)?|local|broadcasthost|ip6-\S+)\s*$') { break }
            }
            $end = $last
        }
        for ($j = $i; $j -le $end; $j++) { [void]$blk.Add($ls[$j]) }
        $i = $end + 1
    }
    @{ Own = (($own -join "`r`n").TrimEnd()); Block = @($blk) }
}
function Write-HostsFile([string]$Own, [string[]]$Block) {
    # écriture déjà en attente (fichier occupé, fenêtre active pendant les nouveaux essais) : refusée. Avant, une restauration
    # lancée pendant l'attente réussissait, puis l'écriture en attente reprenait avec son texte calculé avant et l'écrasait
    if ($ToolsUI.HostsWriting) { throw 'une écriture du fichier hosts est déjà en attente (fichier occupé) : réessayer une fois celle-ci terminée.' }
    $ToolsUI.HostsWriting = $true
    try { Write-HostsFileCore $Own $Block } finally { $ToolsUI.HostsWriting = $false }
}
function Write-HostsFileCore([string]$Own, [string[]]$Block) {
    # contenu actuel gardé à chaque modification (20 dernières versions), restaurable depuis les Paramètres. Sauvegarde
    # impossible : rien n'est écrit (revue 1.20.16, X-12 : avant, le fichier était remplacé sans copie restaurable)
    if (Test-Path -LiteralPath $HostsFile) {
        try {
            [void][IO.Directory]::CreateDirectory($HostsBakDir)
            Copy-Item -LiteralPath $HostsFile -Destination (Join-Path $HostsBakDir ('hosts_{0:yyyyMMdd-HHmmss-fff}.txt' -f (Get-Date))) -Force -ErrorAction Stop
        } catch { throw "sauvegarde du contenu actuel impossible, fichier hosts laissé inchangé ($($_.Exception.Message))" }
        try { Get-ChildItem -LiteralPath $HostsBakDir -Filter 'hosts_*.txt' -File | Sort-Object Name -Descending | Select-Object -Skip 20 | Remove-Item -Force -ErrorAction SilentlyContinue } catch { Write-Ignored 'Anciennes sauvegardes du fichier hosts' $_ }
    }
    Update-HostsBackupButton
    # lecture seule (protection posée par l'utilisateur ou un outil contre les programmes qui modifient hosts) : retirée le
    # temps de l'écriture puis remise, même en cas d'échec (avant : retirée définitivement, sans avertissement)
    $fi = [IO.FileInfo]::new($HostsFile); $ro = $fi.Exists -and $fi.IsReadOnly
    if ($ro) { $fi.IsReadOnly = $false }
    $txt = $Own.TrimEnd() + "`r`n" + $(if ($Block -and $Block.Count) { "`r`n" + ($Block -join "`r`n").TrimEnd() + "`r`n" } else { '' })
    # fichier momentanément ouvert par le service Client DNS (relecture après modification) ou l'antivirus : nouvel essai
    # toutes les 250 ms, 15 s au plus, avant de signaler l'échec
    # écriture atomique (fichier temporaire substitué, droits du fichier conservés) : une coupure ne laisse jamais un hosts tronqué.
    # Fichier occupé : nouvel essai toutes les 250 ms sans figer la fenêtre (avant : Start-Sleep sur le fil d'interface,
    # jusqu'à 15 s figée), carte du fichier hosts désactivée pendant l'attente
    $body = $ToolsUI.HostsBody; $bak = $SetUI.HostsBakBtn
    try {
        for ($k = 0; ; $k++) {
            try { Write-FileAtomic $HostsFile $txt ([Text.Encoding]::Default) -NoBackup; break }
            catch [IO.IOException] {
                if ($k -ge 60) { throw 'fichier hosts occupé par un autre programme depuis 15 s (service Client DNS ou antivirus) : réessayer dans un instant.' }
                # carte du fichier hosts et bouton de restauration des Paramètres grisés pendant l'attente
                if ($k -eq 0) { if ($body) { $body.IsEnabled = $false }; if ($bak) { $bak.IsEnabled = $false }; Show-Toast 'Fichier hosts occupé par un autre programme : nouvel essai...' $false }
                Wait-UiDelay 250
            }
        }
    } finally {
        if ($body) { $body.IsEnabled = $true }
        if ($bak) { Update-HostsBackupButton }
        if ($ro) { try { [IO.FileInfo]::new($HostsFile).IsReadOnly = $true } catch { Write-Ignored 'Lecture seule du fichier hosts' $_ } }
    }
    # vidage du cache DNS sans attendre (Clear-DnsClientCache bloquait l'interface pendant la relecture du fichier par le service)
    try { Start-Process -FilePath (Join-Path $env:windir 'System32\ipconfig.exe') -ArgumentList '/flushdns' -WindowStyle Hidden } catch { Write-Ignored 'Vidage du cache DNS' $_ }
}
# entrées personnelles : « IP nom [nom...] [# commentaire] » ; une paire (IP, nom) par nom
function Get-HostsEntry([string]$Own) {
    $i = 0
    foreach ($l in ($Own -split "`r?`n")) {
        $t = $l.Trim()
        if ($t -and -not $t.StartsWith('#') -and $t -match '^(\S+)\s+([^#]+?)\s*(?:#\s*(.*))?$') { [pscustomobject]@{ Ip = $Matches[1]; Names = @($Matches[2].Trim() -split '\s+'); Comment = "$($Matches[3])".Trim(); Line = $i } }
        $i++
    }
}
function Get-HostsPair([string]$Own) { @(foreach ($e in (Get-HostsEntry $Own)) { foreach ($n in $e.Names) { '{0} {1}' -f $e.Ip, $n.ToLower() } }) }
function Get-HostsMeaning([string]$Ip) { $(if ($Ip -in '0.0.0.0', '127.0.0.1', '::', '::1', '0:0:0:0:0:0:0:0') { "bloqué ($Ip)" } else { "redirigé vers $Ip" }) }
# récapitulatif avant écriture : noms ajoutés, retirés, redirigés ailleurs ; $true si confirmé. Nom présent sur plusieurs
# lignes : la première compte, comme pour le résolveur de Windows (avant : la dernière, « modifié » annoncé à tort)
function Get-HostsMap([string]$Own) {
    $m = @{}; foreach ($x in (Get-HostsPair $Own)) { $p = $x -split ' ', 2; if (-not $m.ContainsKey($p[1])) { $m[$p[1]] = $p[0] } }
    $m
}
function Confirm-HostsChange([string]$Before, [string]$After, [string]$Head) {
    $a = Get-HostsMap $Before
    $b = Get-HostsMap $After
    $lines = @()
    foreach ($n in ($b.Keys | Sort-Object)) {
        if (-not $a.ContainsKey($n)) { $lines += '+ ajouté : {0}  ->  {1}' -f $n, (Get-HostsMeaning $b[$n]) }
        elseif ($a[$n] -ne $b[$n]) { $lines += '~ modifié : {0}  ->  {1} (avant : {2})' -f $n, (Get-HostsMeaning $b[$n]), (Get-HostsMeaning $a[$n]) }
    }
    foreach ($n in ($a.Keys | Sort-Object)) { if (-not $b.ContainsKey($n)) { $lines += '- retiré : {0}  (était {1})' -f $n, (Get-HostsMeaning $a[$n]) } }
    if (-not $lines.Count) {
        if ($Before.Trim() -ceq $After.Trim()) { Show-Toast 'Aucun changement : fichier hosts inchangé'; return $false }
        $lines = @('Aucune entrée modifiée : seuls les commentaires ou la mise en forme changent.')
    }
    $ToolsUI.HostsLast = $lines
    (Show-Dialog "$Head`n`nModifications du fichier hosts :" 'Question' @(@{ T = 'Annuler'; V = $false; C = $true }, @{ T = 'Enregistrer'; V = $true; S = 'PrimaryBtn' }) $lines) -eq $true
}
function Save-HostsOwn([string]$Own, $Block, [string]$What) {
    try {
        Write-HostsFile $Own $Block
        Write-UiLog ("Fichier hosts modifié ($What) : " + (@($ToolsUI.HostsLast) -join ' ; ')) 'OK'; Add-SessionEvent 'Réglages' 'Fichier hosts' $What 'ok'
        Show-Toast 'Fichier hosts enregistré'
    } catch {
        # échec tracé au Journal comme les autres écritures du fichier hosts (avant : message seulement)
        Write-UiLog "Fichier hosts : $($_.Exception.Message)" 'ERROR'
        Show-Info "Écriture du fichier hosts impossible (antivirus ?).`n`n$($_.Exception.Message)" 'Error'
    }
    Update-HostsCard
}
function Update-HostsCard {
    $b = $ToolsUI.HostsBody; $b.Children.Clear()
    $p = try { Split-HostsContent (Read-HostsFile) } catch {
        # illisible : rien d'affiché comme « aucune entrée » (trompeur), aucun bouton de modification ; relecture sur demande
        [void](New-NoteText ("Fichier hosts illisible pour l'instant (ouvert par l'antivirus ou le service Client DNS ?) : $($_.Exception.Message)") 'Warn' $null $b)
        [void]$b.Children.Add((New-ToolBar @(New-ToolButton 'Relire' $null { Update-HostsCard })))
        return
    }
    $nb = 0; foreach ($x in $p.Block) { if ($x.StartsWith('0.0.0.0 ') -or $x.StartsWith("0.0.0.0`t")) { $nb += @($x.Trim() -split '\s+').Count - 1 } }
    # blocage des pubs et traqueurs : par le DNS AdGuard (Sécurité > Réseau > Serveurs DNS), plus par le fichier hosts
    if ($nb) {
        # ancien blocage par liste (versions précédentes) : relu à chaque démarrage par le service Client DNS (mesuré sur un poste :
        # 140 s de processeur, session inutilisable et sans réseau ~3 min)
        $w = ('Ancien blocage par liste encore présent dans le fichier ({0:N0} domaines) : à chaque démarrage, le service Client DNS de Windows doit le relire en entier, le PC rame et reste sans réseau plusieurs minutes. À retirer : Restaurer l''original (le DNS AdGuard de Sécurité > Serveurs DNS bloque les pubs sans ce coût).' -f $nb)
        [void](New-NoteText $w 'Warn' $null $b)
    }
    try { $fi = [IO.FileInfo]::new($HostsFile); [void](Add-KV $b 'Fichier hosts' ('{0}  ·  modifié le {1:dd/MM/yyyy HH:mm}' -f (Format-SizeUi $fi.Length), $fi.LastWriteTime)) } catch { Write-Ignored 'Date du fichier hosts' $_ }
    # entrées personnelles : une ligne par entrée (nom, effet, commentaire), suppression à l'unité
    $ents = @(Get-HostsEntry $p.Own)
    $h = New-Text $(if ($ents.Count) { 'Mes entrées ({0})' -f $ents.Count } else { 'Mes entrées : aucune' }); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 46 10 10 4
    [void]$b.Children.Add($h)
    # même règle que les autres listes : $ListMax entrées, les suivantes sous « Afficher tout (N) » (avant : 12 puis un texte
    # « + N autres entrées » non cliquable)
    $more = [Windows.Controls.StackPanel]::new(); $i = 0
    foreach ($e in $ents) {
        $del = New-ToolIconButton 0xE74D 'Retirer cette entrée' $e { param($s, $e2) Remove-HostsEntry $s.Tag }
        $sub = (Get-HostsMeaning $e.Ip) + $(if ($e.Comment) { '  ·  ' + $e.Comment } else { '' })
        $r = New-ToolRow ($e.Names -join ', ') $sub @($del) $null
        if ($i -lt $ListMax) { [void]$b.Children.Add($r.Row) } else { [void]$more.Children.Add($r.Row) }; $i++
    }
    Add-FoldMore $b $more $ents.Count 'Hosts'
    $btns = @()
    $btns += New-ToolButton 'Ajouter une entrée' $null { Add-HostsEntry }
    $btns += New-ToolButton 'Modifier le texte' $null { Edit-HostsFile }
    $btns += New-ToolButton 'Restaurer l''original' $null { Restore-HostsFile }
    [void]$b.Children.Add((New-ToolBar $btns))
}
function Add-HostsEntry {
    $v = Read-ToolInput "Ajouter une entrée au fichier hosts`n`nBloquer un site : adresse 0.0.0.0. Nom local (NAS, serveur) : son adresse IP, ex. 192.168.1.20." @(@{ L = 'Nom (ex. nas.maison ou publicite.exemple.com)'; V = '' }, @{ L = 'Adresse IP'; V = '0.0.0.0' }, @{ L = 'Commentaire (facultatif)'; V = '' }) 'Suivant' 600
    if (-not $v) { return }
    $n = "$($v[0])".Trim().ToLower(); $ip = "$($v[1])".Trim(); $cm = "$($v[2])".Trim()
    $ipo = $null
    if ($n -notmatch '^[a-z0-9]([a-z0-9\-\.]*[a-z0-9])?$') { Show-Info 'Nom invalide : lettres, chiffres, tirets et points uniquement.' 'Warn'; return }
    if (-not [Net.IPAddress]::TryParse($ip, [ref]$ipo)) { Show-Info 'Adresse IP invalide.' 'Warn'; return }
    $p = Read-HostsPart; if (-not $p) { return }
    # nom déjà présent : son entrée est remplacée (avant : nouvelle ligne ajoutée à la fin, l'ancienne, première lue par Windows,
    # restait en vigueur)
    $base = Remove-HostsName $p.Own $n
    $new = $base.TrimEnd() + "`r`n" + ("{0}`t{1}{2}" -f $ip, $n, $(if ($cm) { "`t# $cm" } else { '' }))
    $q = $(if ($base -cne $p.Own) { "$n figure déjà dans le fichier hosts : remplacer son entrée ?" } else { 'Ajouter cette entrée ?' })
    if (Confirm-HostsChange $p.Own $new $q) { Save-HostsOwn $new $p.Block "ajout de $n" }
}
# nom retiré de toutes les entrées personnelles (ligne retirée si c'était son seul nom, commentaire gardé sinon)
function Remove-HostsName([string]$Own, [string]$Name) {
    $ls = [Collections.Generic.List[string]]::new([string[]]($Own -split "`r?`n"))
    foreach ($e in @(Get-HostsEntry $Own | Sort-Object Line -Descending)) {
        $keep = @($e.Names | Where-Object { $_ -ine $Name })
        if ($keep.Count -eq $e.Names.Count) { continue }
        if ($keep.Count) { $ls[$e.Line] = '{0}{1}{2}{3}' -f $e.Ip, "`t", ($keep -join ' '), $(if ($e.Comment) { "`t# $($e.Comment)" } else { '' }) }
        else { $ls.RemoveAt($e.Line) }
    }
    $ls -join "`r`n"
}
function Remove-HostsEntry($E) {
    $p = Read-HostsPart; if (-not $p) { return }
    $ls = [Collections.Generic.List[string]]::new([string[]]($p.Own -split "`r?`n"))
    # entrée retrouvée par son contenu dans le fichier relu (avant : numéro de ligne de l'affichage ; fichier modifié
    # entre-temps par un installeur ou un VPN = autre ligne retirée)
    $cur = @(Get-HostsEntry $p.Own | Where-Object { $_.Ip -eq $E.Ip -and ($_.Names -join ' ') -ieq ($E.Names -join ' ') })
    if (-not $cur.Count) { Show-Toast 'Entrée déjà modifiée dans le fichier hosts : liste relue' $false; Update-HostsCard; return }
    $ln = $(if (@($cur | Where-Object { $_.Line -eq $E.Line }).Count) { [int]$E.Line } else { [int]$cur[0].Line })
    $ls.RemoveAt($ln); $new = $ls -join "`r`n"
    if (Confirm-HostsChange $p.Own $new 'Retirer cette entrée ?') { Save-HostsOwn $new $p.Block ('retrait de ' + ($E.Names -join ', ')) }
}
# ---- ancien blocage par liste StevenBlack (versions précédentes) : retiré de l'application. Le DNS AdGuard le remplace (le fichier
# hosts de plusieurs dizaines de milliers de domaines était relu à chaque démarrage par le service Client DNS : PC bloqué et
# sans réseau plusieurs minutes). Bloc encore présent dans le fichier : signalé dans la carte, retiré sur demande ; tâche
# planifiée de mise à jour hebdomadaire et son script supprimés au lancement.
$HostsTaskName = 'Mise à jour du blocage pubs et traqueurs (hosts)'
function Remove-HostsLegacyTask {
    try {
        $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
        $f = $null; try { $f = $svc.GetFolder('\Oliv_Maintenance') } catch { $f = $null }
        if ($f) { $t = $null; try { $t = $f.GetTask($HostsTaskName) } catch { $t = $null }; if ($t) { $f.DeleteTask($HostsTaskName, 0); Write-UiLog 'Ancienne tâche de mise à jour de la liste hosts supprimée.' 'APP' } }
    } catch { Write-Ignored 'Ancienne tâche de mise à jour du fichier hosts' $_ }
    foreach ($x in 'hosts-maj.ps1', 'hosts-maj.log') { try { $fp = Join-Path $env:ProgramData "Oliv_Maintenance\Outils\$x"; if (Test-Path -LiteralPath $fp) { Remove-Item -LiteralPath $fp -Force } } catch { Write-Ignored 'Ancien script de mise à jour du fichier hosts' $_ } }
}
[void]$Window.Dispatcher.BeginInvoke([Action]{ Remove-HostsLegacyTask }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
function Edit-HostsFile {
    $p = Read-HostsPart; if (-not $p) { return }
    $v = Read-ToolInput "Fichier hosts : mes entrées (texte)`n`nUne entrée par ligne : adresse IP, espace, nom (ex. 192.168.1.20 nas.maison ; 0.0.0.0 site-a-bloquer.com). Lignes commençant par # = commentaires. La liste de blocage, si elle est active, est conservée à part. Récapitulatif des changements avant enregistrement." @(@{ V = $p.Own; M = $true; H = 380 }) 'Suivant' 860
    if (-not $v) { return }
    $new = "$($v[0])"
    if (Confirm-HostsChange $p.Own $new 'Enregistrer ces changements ?') { Save-HostsOwn $new $p.Block 'édition du texte' }
}
# fichier hosts livré par Microsoft avec Windows (texte d'exemple, aucune entrée active : localhost est résolu par le DNS)
$HostsMicrosoft = @(
    '# Copyright (c) 1993-2009 Microsoft Corp.', '#', '# This is a sample HOSTS file used by Microsoft TCP/IP for Windows.', '#',
    '# This file contains the mappings of IP addresses to host names. Each', '# entry should be kept on an individual line. The IP address should',
    '# be placed in the first column followed by the corresponding host name.', '# The IP address and the host name should be separated by at least one',
    '# space.', '#', '# Additionally, comments (such as these) may be inserted on individual', '# lines or following the machine name denoted by a ''#'' symbol.',
    '#', '# For example:', '#', '#      102.54.94.97     rhino.acme.com          # source server', '#       38.25.63.10     x.acme.com              # x client host',
    '', '# localhost name resolution is handled within DNS itself.', "#`t127.0.0.1       localhost", "#`t::1             localhost") -join "`r`n"
# Restaurer l'original : fichier d'origine de Microsoft (et non plus la copie prise avant la 1re modification par
# l'application) ; contenu actuel sauvegardé avant (Paramètres > Sauvegarde et réinitialisation > Fichier hosts)
function Restore-HostsFile {
    if (-not (Confirm-Action "Remettre le fichier hosts d'origine de Microsoft ?`n`nToutes les entrées sont retirées (sites bloqués, noms locaux, ancien blocage). Le contenu actuel est sauvegardé et restaurable depuis Paramètres > Sauvegarde et réinitialisation.")) { return }
    try {
        Write-HostsFile $HostsMicrosoft @()
        Write-UiLog 'Fichier hosts d''origine de Microsoft restauré (contenu précédent sauvegardé).' 'OK'; Add-SessionEvent 'Réglages' 'Fichier hosts' 'original de Microsoft restauré' 'ok'
        Show-Toast 'Fichier hosts d''origine restauré'
    } catch { Write-UiLog "Restauration du fichier hosts : $($_.Exception.Message)" 'ERROR'; Show-Info "Restauration impossible.`n`n$($_.Exception.Message)" 'Error' }
    Update-HostsCard
}


# Restauration d'une version sauvegardée du fichier hosts (Paramètres > Sauvegarde et réinitialisation) : 20 dernières
# versions, prises avant chaque modification ; la version actuelle est elle-même sauvegardée avant d'être remplacée
function Show-HostsBackupMenu($Btn) {
    $cm = [Windows.Controls.ContextMenu]::new(); $cm.PlacementTarget = $Btn; $cm.Placement = 'Bottom'
    $fs = @(Get-HostsBackupFile)
    if (-not $fs.Count) { Update-HostsBackupButton; return }
    foreach ($f in $fs) {
        $mi = [Windows.Controls.MenuItem]::new()
        $mi.Header = 'Version du {0:dd/MM/yyyy à HH:mm:ss}  ·  {1}' -f $f.LastWriteTime, (Format-SizeUi $f.Length); $mi.Tag = $f.FullName
        $mi.Add_Click({ param($s, $e) Restore-HostsBackup $s.Tag })
        [void]$cm.Items.Add($mi)
    }
    $cm.IsOpen = $true
}
function Restore-HostsBackup([string]$File) {
    $fi = [IO.FileInfo]::new($File)
    if (-not (Confirm-Action ("Remettre le fichier hosts dans sa version du {0:dd/MM/yyyy à HH:mm:ss} ?`n`nLe contenu actuel est sauvegardé avant." -f $fi.LastWriteTime))) { return }
    try {
        Write-HostsFile ([IO.File]::ReadAllText($File, [Text.Encoding]::Default)) @()
        Write-UiLog ('Fichier hosts restauré (version du {0:dd/MM/yyyy HH:mm:ss}).' -f $fi.LastWriteTime) 'OK'; Add-SessionEvent 'Réglages' 'Fichier hosts' 'version sauvegardée restaurée' 'ok'
        Show-Toast 'Fichier hosts restauré'
    } catch { Write-UiLog "Restauration du fichier hosts : $($_.Exception.Message)" 'ERROR'; Show-Info "Restauration impossible.`n`n$($_.Exception.Message)" 'Error' }
    try { if ($ToolsUI.Built -and $ToolsUI.HostsBody) { Update-HostsCard } } catch { Write-Ignored 'Carte du fichier hosts' $_ }
}
# bouton « Fichier hosts... » des Paramètres : grisé tant qu'aucune version n'est sauvegardée (rien à restaurer)
function Get-HostsBackupFile { @(Get-ChildItem -LiteralPath $HostsBakDir -Filter 'hosts_*.txt' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending) }
function Update-HostsBackupButton {
    $b = $SetUI.HostsBakBtn; if (-not $b) { return }
    $n = @(Get-HostsBackupFile).Count
    $b.IsEnabled = $n -gt 0
    $b.ToolTip = $(if ($n) { 'Remettre le fichier hosts dans une version sauvegardée ({0} {1})' -f $n, (Get-Plural $n 'version' 'versions') } else { 'Aucune version sauvegardée : le fichier hosts n''a pas encore été modifié par l''application' })
    [Windows.Controls.ToolTipService]::SetShowOnDisabled($b, $true)
}
