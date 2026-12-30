# ---------- Pilotes graphiques NVIDIA et AMD : recherche, tuile et section dédiées, choix des composants (2.0.15 ; avant :
# mêlés aux mises à jour du constructeur). 2.0.16 : AMD sans fenêtre, choix de la version, retrait des composants. Lecture des versions et installation : 52-constructeur ($OemLogLib,
# $OemInstallScript), même file d'attente. Dernier résultat gardé dans graphique.json
$GpuFile = Join-Path (Get-LogPath 'Etat') 'graphique.json'
$GpuChoiceFile = Join-Path (Get-LogPath 'Etat') 'graphique-choix.json'
$GpuVendor = @{ nvidia = 'NVIDIA'; amd = 'AMD' }
# résultat gardé par une version précédente : fiches converties en tables, champs absents ajoutés (avant : l'état relu après une
# action ne pouvait pas y être écrit, résultat et redémarrage nécessaire jamais affichés)
function ConvertTo-GpuCard($Card) {
    $h = @{ Has = @(); List = @(); Item = $null; Real = $null; Tel = ''; Mpo = $null; Maker = '' }
    foreach ($p in $Card.PSObject.Properties) { $h[$p.Name] = $p.Value }; $h
}
try { if ([IO.File]::Exists($GpuFile)) { $gj = [IO.File]::ReadAllText($GpuFile, [Text.Encoding]::UTF8) | ConvertFrom-Json; $Sync.GpuResult = @{ Time = "$($gj.Time)"; Cards = @($gj.Cards | Where-Object { $_ -and $_.Vendor } | ForEach-Object { ConvertTo-GpuCard $_ }) } } } catch { Write-Ignored 'Dernière recherche des pilotes graphiques' $_ }
$GpuScript = @'
$c = @(Get-GpuState | Where-Object { $_ })
$Sync.GpuResult = @{ Cards = $c; Time = [DateTime]::Now.ToString('o') }
'@
function Start-GpuScan {
    # recherche déjà partie avec l'ancien état : refaite à sa fin
    if ($BgJobs.ContainsKey('Gpu')) { $Sync.GpuAgain = $true; return }; if ($Sync.OemInstalling) { return }
    $Sync.GpuAgain = $false
    if (-not $Sync.OemLog) { $Sync.OemLog = Join-Path (Get-LogPath 'AccueilOem') ('{0}_{1:yyyyMMdd-HHmmss}_graphique.log' -f $env:COMPUTERNAME, (Get-Date)) }
    $Sync.GpuKind = "$($GpuPref.nvidia.Kind)"; Start-OemJob 'Gpu' $GpuScript; Show-GpuResult
}
# au lancement : dernière recherche de plus d'un jour, ou jamais faite
function Test-GpuScanDue($Result, [DateTime]$Now) {
    $t = [DateTime]::MinValue
    if (-not $Result -or -not [DateTime]::TryParse("$($Result.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$t)) { return $true }
    # carte non vérifiée la dernière fois (hors ligne...) : refaite à l'ouverture
    ($Now - $t).TotalHours -ge 24 -or @($Result.Cards | Where-Object { $_ -and "$($_.State)" -eq 'err' }).Count -gt 0
}
$BgJobDone['Gpu'] = {
    foreach ($c in @(Get-GpuCardState)) {
        $n = "Pilote graphique $($c.Name)"
        if ((Get-GpuLevel $c $GpuPref["$($c.Vendor)"]) -eq 'new') { Write-UiLog "$n : version $($c.New) disponible (installée : $($c.Cur))." 'APP' } elseif ($c.State -eq 'err') { Write-FileLog "$n : non vérifié - $($c.Msg)" 'WARN' }
    }
    try { if ($Sync.GpuResult) { Write-FileAtomic $GpuFile (ConvertTo-Json -InputObject $Sync.GpuResult -Depth 6) } } catch { Write-Ignored 'Enregistrement de la recherche des pilotes graphiques' $_ }
    Show-GpuResult; Request-OvUpdate
    if ($Sync.GpuAgain) { Invoke-OutOfTick { Start-GpuScan } }
}
function Get-GpuCardState { @($Sync.GpuResult.Cards | Where-Object { $_ -and $_.Vendor }) }
# installation en cours ou en file qui ne porte que sur des pilotes graphiques
function Test-GpuIdOnly($Ids) { $l = @($Ids | Where-Object { $_ }); $l.Count -gt 0 -and @($l | Where-Object { "$_" -notlike 'gpu:*' }).Count -eq 0 }
function Test-GpuRun { [bool](Test-GpuIdOnly $Sync.OemInstallIds) }
function Test-GpuBusy { [bool](($Sync.OemInstalling -and (Test-GpuRun)) -or @($RunQueue | Where-Object { $_.Kind -eq 'Oem' -and (Test-GpuIdOnly $_.Ids) }).Count) }
# tuile de l'Accueil : $null sans carte NVIDIA ni AMD (tuile masquée)
function Get-GpuOvState($Cards, [bool]$Busy, [bool]$Scan, [string]$Age) {
    $l = @($Cards | Where-Object { $_ }); if (-not $l.Count) { return $null }
    if ($Busy) { return @{ Lvl = 'busy'; Main = 'Installation en cours'; Sub = 'Avancement en bas de la fenêtre'; Btn = 'Installer'; On = $false } }
    if ($Scan) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = 'Sites de NVIDIA et AMD'; Btn = 'Rechercher'; On = $false } }
    $new = @($l | Where-Object { (Get-GpuLevel $_ $GpuPref["$($_.Vendor)"]) -eq 'new' }); $ch = $(if (@($l | Where-Object { $_.Item }).Count) { 'Personnaliser' } else { 'Rechercher' })
    if ($new.Count) { return @{ Lvl = 'warn'; Main = "$($new[0].New) disponible"; Sub = "$($new[0].Name) · installée : $($new[0].Cur)"; Btn = 'Installer'; On = $true } }
    if (@($l | Where-Object { $_.State -eq 'err' }).Count -eq $l.Count) { return @{ Lvl = 'idle'; Main = 'Non vérifié'; Sub = "$($l[0].Msg)"; Btn = 'Rechercher'; On = $true } }
    $er = @($l | Where-Object { $_.State -eq 'err' })[0]; if ($er) { return @{ Lvl = 'idle'; Main = 'Une carte non vérifiée'; Sub = "$($er.Name) : $($er.Msg)"; Btn = 'Rechercher'; On = $true } }
    $v = @($l | ForEach-Object { "$($_.Name) : $($_.Cur)" }) -join [Environment]::NewLine; if ($Age) { $v += "$([Environment]::NewLine)Vérifié $Age" }
    if (@($l | Where-Object { $_.State -eq 'new' }).Count) { return @{ Lvl = 'ok'; Main = 'Version choisie'; Sub = $v; Btn = $ch; On = $true } }
    if (@($l | Where-Object { $_.State -eq 'ok' }).Count) { return @{ Lvl = 'ok'; Main = 'À jour'; Sub = $v; Btn = $ch; On = $true } }
    @{ Lvl = 'ok'; Main = "Pilote $(if ($l[0].Maker) { $l[0].Maker } else { 'du fabricant' })"; Sub = "$v$([Environment]::NewLine)Adapté à ce PC par son fabricant. Celui d'AMD est au choix."; Btn = $ch; On = $true }
}
# section de la carte Mises à jour (masquée sans carte NVIDIA ni AMD)
function Add-GpuSection($Body) {
    $InfoUI.GpuBox = [Windows.Controls.StackPanel]::new(); $InfoUI.GpuBox.Visibility = 'Collapsed'; [void]$Body.Children.Add($InfoUI.GpuBox)
    $InfoUI.GpuAge = Add-UpdSection $InfoUI.GpuBox 'Pilote graphique' $true
    $InfoUI.GpuPanel = [Windows.Controls.StackPanel]::new(); [void]$InfoUI.GpuBox.Children.Add($InfoUI.GpuPanel)
    $InfoUI.GpuBar = [Windows.Controls.WrapPanel]::new(); $InfoUI.GpuBar.Margin = New-Thickness 46 6 16 0; [void]$InfoUI.GpuBox.Children.Add($InfoUI.GpuBar)
}
function Show-GpuResult {
    if (-not $InfoUI.GpuBox) { return }
    $l = @(Get-GpuCardState); $InfoUI.GpuBox.Visibility = $(if ($l.Count) { 'Visible' } else { 'Collapsed' }); if (-not $l.Count) { return }
    $scan = $BgJobs.ContainsKey('Gpu'); $busy = Test-GpuBusy
    $InfoUI.GpuAge.Text = $(if ($scan) { 'recherche en cours' } else { 'vérifié ' + (Format-OvAge $Sync.GpuResult.Time) })
    $InfoUI.GpuPanel.Children.Clear(); $InfoUI.GpuBar.Children.Clear()
    if ($Sync.OemInstalling -and (Test-GpuRun) -and $Sync.OemRun) { Add-OemRunRow $InfoUI.GpuPanel $Sync.OemRun }
    else {
        foreach ($c in $l) {
            $t = switch (Get-GpuLevel $c $GpuPref["$($c.Vendor)"]) { 'kept' { @("$($c.Cur), version choisie ($($c.New) existe)", 'OkFgBrush') } 'new' { @("$($c.New) disponible (installée : $($c.Cur))", 'WarnFgBrush') } 'ok' { @("à jour ($($c.Cur))", 'OkFgBrush') } 'oem' { @("$($c.Cur), adapté à ce PC par $($c.Maker)", 'OkFgBrush') } default { @("non vérifié : $($c.Msg)", 'MutedBrush') } }
            $v = Add-KV $InfoUI.GpuPanel "$($c.Name)" $t[0] $t[1]
            if ($c.State -eq 'oem') { $v.ToolTip = "Pilote $($c.Cur) adapté à ce PC par son fabricant : laissé en place, sauf choix du pilote d'AMD." }
        }
        foreach ($c in $l) { $bn = @(Get-GpuBootName "$($c.Vendor)"); if ($bn.Count) { [void](Add-KV $InfoUI.GpuPanel 'Au redémarrage du poste' ($bn -join ', ') 'WarnFgBrush') } }
        # dernière installation : échec dit avec sa raison (la réussite se voit à la version)
        if ((Test-GpuRun) -and $Sync.OemRun) { foreach ($it in @($Sync.OemRun.Items.Values | Where-Object { $_.State -eq 'fail' })) { [void](Add-KV $InfoUI.GpuPanel 'Dernière installation' "échec : $($it.Phase)" 'ErrFgBrush') }
            foreach ($it in @($Sync.OemRun.Items.Values | Where-Object { $_.State -eq 'ok' -and @($_.Bad | Where-Object { $_ }).Count })) { [void](Add-KV $InfoUI.GpuPanel 'Dernière installation' ('faite, sauf : ' + (@(Get-GpuFailName $it.Bad) -join ', ')) 'WarnFgBrush') } }
    }
    foreach ($c in $l) {
        if (-not $c.Item) { continue }
        $n = (Get-GpuLevel $c $GpuPref["$($c.Vendor)"]) -eq 'new'; $b = New-Button ('{0} {1}...' -f $(if ($n) { 'Installer le pilote' } else { 'Personnaliser et MAJ' }), $GpuVendor["$($c.Vendor)"]) $(if ($n) { 'PrimaryBtn' } else { 'ActionBtn' })
        $b.Margin = New-Thickness 0 0 8 4; $b.Tag = "$($c.Vendor)"; $b.IsEnabled = -not $busy; $b.Add_Click({ param($s, $e) Show-GpuInstall "$($s.Tag)" }); [void]$InfoUI.GpuBar.Children.Add($b)
    }
    $b = New-Button 'Rechercher'; $b.Margin = New-Thickness 0 0 8 4; $b.IsEnabled = -not $scan -and -not $busy; $b.Add_Click({ Start-GpuScan }); [void]$InfoUI.GpuBar.Children.Add($b)
}
# composants au choix : clé, titre, explication, coché avec « Recommandé »
$NvPart = @(
    @('App', 'NVIDIA App', 'Superposition, captures et réglages de jeux. Contient la télémétrie de NVIDIA.', $false),
    @('Audio', 'Son par HDMI et DisplayPort', 'Pour le son d''un écran ou d''un téléviseur branché à la carte.', $true),
    @('PhysX', 'PhysX', 'Effets physiques de certains jeux.', $true),
    @('Pcf', 'Gestion d''énergie des portables', 'Répartit la puissance entre processeur et carte graphique.', $true),
    @('Usbc', 'USB-C de la carte graphique', 'Seulement pour les cartes avec une prise USB-C.', $false))
$AmdPart = @(
    @('Audio', 'Son par HDMI et DisplayPort', 'Pour le son d''un écran ou d''un téléviseur branché à la carte.', $true),
    @('App', 'AMD Software: Adrenalin Edition', 'Réglages de la carte et des jeux, captures, superposition.', $true))
$GpuPart = @{ nvidia = $NvPart; amd = $AmdPart }
# ---------- ce qui attend vraiment un redémarrage ($Sync.GpuBoot : « fabricant:ligne » -> état d'avant), gardé jusqu'au
# redémarrage du poste, même si l'application est fermée entre-temps (2.0.17 ; avant : dit une fois, puis oublié)
$GpuBootFile = Join-Path (Get-LogPath 'Etat') 'graphique-redemarrage.json'
# encore valable : le poste n'a pas redémarré depuis
function Test-GpuBootValid($Saved, $Boot, [long]$Tick = 0) {
    $t = [DateTime]::MinValue; if (-not $Saved -or -not $Boot -or $Boot -eq [DateTime]::MinValue) { return $false }
    # durée de fonctionnement plus courte qu'à l'enregistrement : redémarré, même si l'horloge a changé entre-temps
    if ($Tick -and $Saved.Tick -and $Tick -lt [long]$Saved.Tick) { return $false }
    [DateTime]::TryParse("$($Saved.T)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$t) -and $Boot -lt $t
}
$Sync.GpuBoot = [hashtable]::Synchronized(@{})
try {
    if ([IO.File]::Exists($GpuBootFile)) {
        $gb = [IO.File]::ReadAllText($GpuBootFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if (Test-GpuBootValid $gb $BootTime ([_OlivM.Duree]::Allume())) { foreach ($p in $gb.Map.PSObject.Properties) { $Sync.GpuBoot[$p.Name] = "$($p.Value)" } } else { [IO.File]::Delete($GpuBootFile) }
    }
} catch { Write-Ignored 'Pilote graphique, redémarrage en attente' $_ }
function Save-GpuBoot {
    try { if ($Sync.GpuBoot.Count) { Write-FileAtomic $GpuBootFile (ConvertTo-Json -InputObject @{ T = [DateTime]::Now.ToString('o'); Tick = [_OlivM.Duree]::Allume(); Map = $Sync.GpuBoot.Clone() }) } elseif ([IO.File]::Exists($GpuBootFile)) { [IO.File]::Delete($GpuBootFile) } } catch { Write-Ignored 'Pilote graphique, redémarrage en attente' $_ }
    # pastille de l'Accueil, barre du bas et carte mises à jour tout de suite
    $Sync.RebootState = $null; try { Update-PendingBar } catch { Write-Ignored 'Bandeau des réglages en attente' $_ }
}
# ce qui prendra effet au redémarrage, en nom (« désactivation de... ») : quand le réglage est posé, quand il est retiré ; valeur du réglage posé
$GpuBootText = @{
    TMpo = @('désactivation des plans superposés MPO', 'retour des plans superposés MPO', '=5$'); TAudio = @('fin de la mise en veille du son HDMI', 'retour de la mise en veille du son HDMI', '=0\.0\.0\.0')
    TMsi = @('passage en ligne directe MSI', 'retour aux interruptions d''origine', '=1'); THdcp = @('désactivation de HDCP', 'réactivation de HDCP', '=1')
}
function Get-GpuBootName([string]$Vendor) {
    # copie : la table est aussi modifiée par la tâche de fond
    foreach ($k in @($Sync.GpuBoot.Clone().Keys | Sort-Object)) {
        $v, $id = "$k" -split ':', 2; if ($v -ne $Vendor) { continue }
        $n = $(if ($id -eq 'Driver') { 'fin de l''installation du pilote' } elseif ($id -eq 'Uep') { 'retrait des statistiques d''AMD' } else { $p = @($GpuPart[$v] | Where-Object { $_[0] -eq $id })[0]; if ($p) { "retrait de $($p[1])" } elseif ($GpuBootText[$id]) { $x = $GpuBootText[$id]; $(if ("$($Sync.GpuBoot[$k])" -match $x[2]) { $x[1] } else { $x[0] }) } }); if ($n) { $n }
    }
}
function Get-GpuBootWhy { foreach ($v in 'nvidia', 'amd') { $n = @(Get-GpuBootName $v); if ($n.Count) { "$($n -join ', ') (pilote $($GpuVendor[$v]))" } } }
# réglages avancés (Set-NvTweak, 52-constructeur) : clé, titre, explication ; tous décochés d'origine
$NvTweak = @(
    @('Ansel', 'Désactiver Ansel', 'Outil de captures d''écran de NVIDIA dans les jeux.'),
    @('Mpo', 'Désactiver les plans superposés (MPO)', 'Contre les clignotements et écrans noirs avec plusieurs écrans.'),
    @('Audio', 'Empêcher la mise en veille du son HDMI', 'Contre le début des sons coupé sur un téléviseur ou un ampli.'),
    @('Msi', 'Ligne directe avec le processeur (MSI)', 'Peut réduire de petites saccades.'),
    @('Hdcp', 'Désactiver HDCP', 'Netflix, Prime Video et les Blu-ray ne passent plus en haute définition, ou plus du tout.'),
    @('Dlss', 'Afficher l''indicateur DLSS', 'Montre la version de DLSS à l''écran dans les jeux.'),
    @('Container', 'Désactiver le service NVIDIA Container', 'Le panneau de configuration NVIDIA ne s''ouvre plus. À réserver aux essais.'))
# explication de chaque ligne, au survol : à quoi ça sert, quand la cocher, ce que ça change. Clé : « fabricant:ligne »
$GpuHelp = @{
    'nvidia:Driver'     = @('Fait fonctionner la carte : affichage, jeux, lecture des vidéos.', 'Toujours installé : sans lui, l''image est basique et les jeux 3D ne marchent pas.')
    'nvidia:App'        = @('Programme de NVIDIA pour filmer ses parties, afficher les images par seconde et régler les jeux automatiquement.', 'À cocher si : ces fonctions servent. Certains réglages DLSS par jeu ne se trouvent que là.', 'Sans elle : les jeux marchent pareil, avec moins de programmes en arrière-plan.')
    'nvidia:Audio'      = @('Fait passer le son dans le câble HDMI ou DisplayPort, vers un écran, un téléviseur ou un ampli.', 'À cocher si : le son sort de l''écran ou du téléviseur.', 'Inutile si : le casque ou les enceintes sont branchés au PC.')
    'nvidia:PhysX'      = @('Calcule les débris, la fumée ou les tissus dans certains jeux, surtout anciens (Batman Arkham, Borderlands 2...).', 'À cocher si : dans le doute. Il prend peu de place et ne tourne pas en permanence.', 'Sans lui : un jeu qui en a besoin peut refuser de démarrer.')
    'nvidia:Pcf'        = @('Sur un portable, partage la puissance électrique entre le processeur et la carte graphique, selon ce qui en a besoin.', 'Conseil : à garder. Sans lui, les jeux peuvent être moins fluides.')
    'nvidia:Usbc'       = @('Fait marcher la prise USB-C placée sur la carte graphique elle-même (surtout des RTX 20).', 'Inutile si : la carte n''a que des prises HDMI et DisplayPort.', 'Les prises USB-C du PC ne sont pas concernées.')
    'nvidia:NoTel'      = @('Le pilote envoie à NVIDIA des informations sur son utilisation et ses erreurs. Coché : le module qui les envoie n''est plus lancé.', 'Aucun effet sur les jeux ni sur l''affichage.')
    'nvidia:Clean'      = @('Pendant l''installation, efface les réglages NVIDIA (couleurs, image, profils des jeux) et repart de zéro.', 'À cocher si : affichage anormal ou plantages depuis une mise à jour.', 'Inutile pour une mise à jour normale : les réglages seraient à refaire.')
    'nvidia:TAnsel'     = @('Ansel met certains jeux en pause pour prendre des photos sous tous les angles.', 'À cocher si : cette fonction ne sert pas, ou si un jeu a du mal à se lancer.', 'Effet : au prochain lancement du jeu.')
    'nvidia:TMpo'       = @('Pour économiser du travail, Windows laisse la carte superposer elle-même les fenêtres et les vidéos. Avec certains écrans, cela provoque des clignotements ou de brefs écrans noirs.', 'À cocher si : ces problèmes apparaissent, surtout avec plusieurs écrans.', 'Sinon : laisser décoché.')
    'nvidia:TAudio'     = @('Après quelques secondes de silence, le son HDMI se met en veille. Au son suivant, il se réveille trop tard et le début est coupé.', 'À cocher si : le début des sons manque sur un téléviseur ou un ampli.', 'Coût : un peu d''électricité en plus.')
    'nvidia:TMsi'       = @('Façon dont la carte prévient le processeur qu''elle a fini un calcul. Coché : elle a sa ligne directe au lieu d''attendre son tour.', 'À cocher si : de petites saccades apparaissent dans les jeux.', 'Déjà actif d''origine sur les cartes récentes : la ligne n''est alors pas affichée.')
    'nvidia:THdcp'      = @('HDCP est la protection contre la copie, entre la carte et l''écran.', 'À cocher si : un vieil écran ou un boîtier HDMI affiche un écran noir à cause d''elle.', 'Coût : Netflix, Prime Video et les Blu-ray perdent la haute définition, ou ne passent plus.')
    'nvidia:TDlss'      = @('DLSS calcule une image plus petite puis l''agrandit, pour gagner en fluidité. Coché : un texte dans le jeu montre sa version et son mode.', 'À cocher si : on veut vérifier que DLSS fonctionne vraiment.', 'Effet : au prochain lancement du jeu. À décocher ensuite, le texte reste affiché en jouant.')
    'nvidia:TContainer' = @('Service qui fait tourner le panneau de configuration NVIDIA et ses menus.', 'Conseil : laisser décoché. Le couper empêche d''ouvrir le panneau, pour un gain très faible.')
    'amd:Driver'        = @('Fait fonctionner la carte : affichage, jeux, lecture des vidéos.', 'Toujours installé : sans lui, l''image est basique et les jeux 3D ne marchent pas.')
    'amd:App'           = @('Programme d''AMD pour régler l''image et la fluidité des jeux, filmer ses parties et suivre la température.', 'À cocher si : on veut modifier ces réglages.', 'Sans lui : la carte marche avec ses réglages d''origine.')
    'amd:Audio'         = @('Fait passer le son dans le câble HDMI ou DisplayPort, vers un écran, un téléviseur ou un ampli.', 'À cocher si : le son sort de l''écran ou du téléviseur.', 'Inutile si : le casque ou les enceintes sont branchés au PC.')
    'amd:NoTel'         = @('AMD installe un petit programme qui lui envoie des informations sur l''utilisation de la carte. Coché : il est retiré, et n''est plus installé.', 'Aucun effet sur les jeux ni sur l''affichage.')
}
# affichée vite, et le temps de lire ; texte simple, mis en forme par le style des infobulles de l'application
function Set-GpuTip($El, [string[]]$Lines) { $El.ToolTip = ($Lines -join ([Environment]::NewLine * 2)); [Windows.Controls.ToolTipService]::SetInitialShowDelay($El, 250); [Windows.Controls.ToolTipService]::SetShowDuration($El, 60000); [Windows.Controls.ToolTipService]::SetShowOnDisabled($El, $true) }
# interruptions MSI activées par l'application (et non d'origine) : seule raison d'afficher la ligne quand elles sont actives
function Test-NvMsiMine($Backup) { @($Backup.PSObject.Properties | Where-Object { $_.Name -like '*|MSISupported' -and -not ($_.Value.Has -and "$($_.Value.V)" -eq '1') }).Count -gt 0 }
$NvBackupFile = Join-Path (Get-LogPath 'Etat') 'graphique-reglages.json'
# interruptions MSI déjà actives (cas d'origine des cartes récentes) : réglage sans objet, non proposé
function Test-NvMsiOn {
    $r = @(Get-CimInstance Win32_VideoController -Property PNPDeviceID -ErrorAction SilentlyContinue | Where-Object { "$($_.PNPDeviceID)" -match '^PCI\\VEN_10DE&' } | ForEach-Object { Get-RegValue "HKLM\SYSTEM\CurrentControlSet\Enum\$($_.PNPDeviceID)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties" 'MSISupported' })
    [bool]($r.Count -and @($r | Where-Object { "$_" -ne '1' }).Count -eq 0)
}
# pilote en place gardé : composants décochés retirés et réglages avancés appliqués, sans rien télécharger ni réinstaller
$NvTweakScript = '$o = $Sync.GpuOpt; $Sync.NvFail = @(@(Remove-GpuPart $o.Vendor @($o.Drop)) + @(if ($o.Vendor -eq ''nvidia'') { Set-NvTweak (@($o.Tweaks) + $(if ($o.Telemetry) { @() } else { ''Tel'' })) (@($o.Was) + ''Tel'') }) | Where-Object { $_ }); $Sync.GpuReal = @(if ($o.Vendor -eq ''nvidia'') { Get-NvReal }); $Sync.GpuTel = $(if ($o.Vendor -eq ''nvidia'') { Get-NvTelState } else { '''' }); $Sync.GpuHas = @(Get-GpuHas $o.Vendor)'
function Start-NvTweakJob($Opt) {
    $Sync.GpuOpt = $Opt; $Sync.NvBackup = $NvBackupFile; $Sync.NvFail = $null; $Sync.GpuHas = $null; $n = $(if ($Opt.Title) { "$($Opt.Title)" } else { "Pilote $($GpuVendor["$($Opt.Vendor)"]) : application des choix" })
    if (-not $Sync.OemLog) { $Sync.OemLog = Join-Path (Get-LogPath 'AccueilOem') ('{0}_{1:yyyyMMdd-HHmmss}_graphique.log' -f $env:COMPUTERNAME, (Get-Date)) }
    Write-UiLog "$n." 'APP'; Start-OemJob 'NvTweak' $NvTweakScript; Set-BgActivity 'NvTweak' "$n..." -1 ''
}
# composants ou réglages non appliqués, en clair
function Get-GpuFailName($List) {
    foreach ($x in @($List | Where-Object { $_ })) { $w = @($NvTweak | Where-Object { $_[0] -eq "$x" } | ForEach-Object { $_[1] })[0]; $(if ("$x" -eq 'Tel') { 'télémétrie du pilote' } elseif ("$x" -match '^Display\.(NvApp|GFExperience)') { 'NVIDIA App' } elseif ($w) { $w } else { "$x" }) }
}
$BgJobDone['NvTweak'] = {
    Remove-BgActivity 'NvTweak'; $f = @(Get-GpuFailName $Sync.NvFail); $ti = [bool]$Sync.GpuOpt.Title; $n = $(if ($ti) { 'NVIDIA App' } else { "Pilote $($GpuVendor["$($Sync.GpuOpt.Vendor)"])" })
    Save-GpuBoot; $v = "$($Sync.GpuOpt.Vendor)"; $ko = $null -eq $Sync.NvFail -or $f.Count
    $m = $(if ($null -eq $Sync.NvFail) { 'action non terminée (voir le Journal)' } elseif ($f.Count) { "non terminé, reste : $($f -join ', ')" } else { $(if ($ti) { 'supprimée, pilote gardé' } else { 'choix appliqués' }) + $(if (@(Get-GpuBootName $v).Count) { ', redémarrage nécessaire' }) })
    Show-RunToast $n $m (-not $ko)
    # fenêtre encore ouverte : résultat affiché dedans, composants relus
    if ($GpuDlg.Open -and "$($GpuDlg.Card.Vendor)" -eq $v) { if ($null -ne $Sync.GpuHas) { $GpuDlg.Card.Has = @($Sync.GpuHas); $GpuDlg.Card.Real = @($Sync.GpuReal | Where-Object { $_ -ne 'Msi' -or -not $GpuDlg.NoMsi }); $GpuDlg.Card.Tel = "$($Sync.GpuTel)"; $GpuDlg.Ch.Was = @(@($GpuDlg.Card.Real) + @($Sync.GpuOpt.Tweaks | Where-Object { $_ -eq 'Ansel' -and @($Sync.NvFail) -notcontains 'Ansel' }) | Where-Object { $_ }) }; Update-GpuDlgState "$n : $m." $(if ($ko) { 'ErrFgBrush' } else { 'OkFgBrush' }) }
    Start-GpuScan
}
# « Installation propre » jamais enregistrée : cochée une fois, elle effaçait les réglages NVIDIA à chaque mise à jour suivante.
# choix enregistrés par fabricant : composants, gamme NVIDIA, télémétrie, réglages avancés. Skip : version récente écartée en
# choisissant une plus ancienne, plus proposée ensuite ; la suivante le sera
$GpuPref = @{ nvidia = $null; amd = $null }
function Get-GpuChoiceFile([string]$Vendor) { if ($Vendor -eq 'nvidia') { $GpuChoiceFile } else { $GpuChoiceFile -replace '\.json$', '-amd.json' } }
foreach ($vd in 'nvidia', 'amd') { try { $gf = Get-GpuChoiceFile $vd; if ([IO.File]::Exists($gf)) { $GpuPref[$vd] = [IO.File]::ReadAllText($gf, [Text.Encoding]::UTF8) | ConvertFrom-Json } } catch { Write-Ignored 'Choix du pilote graphique' $_ } }
# 1er choix : composants déjà installés (rien n'est retiré sans le demander), sinon « Recommandé »
function Get-GpuChoice($Card, $Pref) {
    $all = @($GpuPart["$($Card.Vendor)"] | Where-Object { $Card.Laptop -or $_[0] -ne 'Pcf' }); $has = @($Card.Has | Where-Object { $_ })
    $p = $(if ($Pref) { @($Pref.Parts) } else { @($all | Where-Object { $_[3] -or $has -contains $_[0] } | ForEach-Object { $_[0] }) }); $tw = @($Pref.Tweaks | Where-Object { $_ })
    $o = @{ Vendor = "$($Card.Vendor)"; Item = $Card.Item; Kind = "$($Pref.Kind)"; Skip = "$($Pref.Skip)"; Parts = @($all | ForEach-Object { $_[0] } | Where-Object { $p -contains $_ }); Clean = $false; Telemetry = [bool]$Pref.Telemetry; Tweaks = $tw; Was = $tw }
    $o.Drop = @(Get-GpuDrop $Card $o.Parts $o.Telemetry); $o
}
# composants à retirer : décochés et déjà installés ; programme de statistiques d'AMD, avec « Couper la télémétrie »
function Get-GpuDrop($Card, [string[]]$Parts, [bool]$Telemetry) {
    @(@($GpuPart["$($Card.Vendor)"] | ForEach-Object { $_[0] }) + $(if ($Telemetry) { @() } else { 'Uep' }) + $(if ($Parts -contains 'App') { @() } else { 'Rest' }) | Where-Object { $_ -and @($Card.Has) -contains $_ -and $Parts -notcontains $_ })
}
function Save-GpuChoice($Opt) {
    $o = @{ Parts = @($Opt.Parts); Kind = "$($Opt.Kind)"; Skip = "$($Opt.Skip)"; Telemetry = [bool]$Opt.Telemetry; Tweaks = @($Opt.Tweaks) }
    $GpuPref["$($Opt.Vendor)"] = [pscustomobject]$o
    try { Write-FileAtomic (Get-GpuChoiceFile "$($Opt.Vendor)") (ConvertTo-Json -InputObject $o) } catch { Write-Ignored 'Choix du pilote graphique' $_ }
}
# état affiché : version récente écartée par un choix plus ancien = « kept »
function Get-GpuLevel($Card, $Pref) { if ("$($Card.State)" -eq 'new' -and "$($Pref.Skip)" -and "$($Pref.Skip)" -eq "$($Card.New)") { 'kept' } else { "$($Card.State)" } }
function Start-GpuInstall($Card, $Opt) {
    $Sync.NvBackup = $NvBackupFile
    [void](Request-Run @{ Kind = 'Oem'; Ids = @("$($Opt.Item.Id)"); Gpu = $Opt; Label = 'Pilote graphique {0} {1}' -f $GpuVendor["$($Card.Vendor)"], $Opt.Item.Version })
    Show-GpuResult; Request-OvUpdate
}
# ligne d'une version dans la liste : numéro, date, puis ce qui la distingue
function Format-GpuItem($It, $Card) {
    $d = [DateTime]::MinValue; $l = @("$($It.Version)")
    if ([DateTime]::TryParse("$($It.Date)", [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$d)) { $l += $d.ToString('d MMM yyyy', [Globalization.CultureInfo]::GetCultureInfo('fr-FR')) }
    if ($It.Inf) { if ($It.Maker) { $l += "$($It.Maker)" }; $l += 'déjà sur ce PC' }
    else { if ("$($It.Version)" -eq "$($Card.Cur)") { $l += 'installée' }; if ("$($It.Version)" -eq "$($Card.New)") { $l += 'conseillée' } elseif ("$($It.Kind)" -eq 'Optionnelle') { $l += 'optionnelle' } }
    $l -join '  ·  '
}
# versions de la gamme choisie, puis celles encore présentes dans Windows
function Get-GpuVersion($Card, [string]$Kind) {
    @($Card.List | Where-Object { $_ -and -not $_.Inf -and ($Card.Vendor -ne 'nvidia' -or "$($_.Kind)" -eq $Kind) }) + @($Card.List | Where-Object { $_ -and $_.Inf })
}
$GpuDlg = @{ Open = $false; Card = $null; Ch = $null; Combo = $null; Info = $null; Parts = $null; Box = @{}; Name = @{}; Boot = @{}; Kind = @{}; Rm = $null; St = $null; Tel = $null; Init = @{}; Inst = $null; Rows = @{}; NoMsi = $false; Read = $false; Color = 'MutedBrush' }
# fenêtre du pilote ouverte : composants en place, lignes en attente d'un redémarrage et message d'avancement remis à jour
function Update-GpuDlgState([string]$Msg, [string]$Color = 'MutedBrush') {
    if (-not $GpuDlg.Open) { return }
    $GpuDlg.Color = $Color; $c = $GpuDlg.Card; $v = "$($c.Vendor)"; $run = $BgJobs.ContainsKey('NvTweak')
    foreach ($k in @($GpuDlg.Box.Keys)) {
        $GpuDlg.Box[$k].Content.Text = "$($GpuDlg.Name[$k])$(if (@($c.Has) -contains $k) { '  ·  en place' } elseif ($k -like 'T*' -and @($c.Real | ForEach-Object { "T$_" }) -contains $k) { $(if ($Sync.GpuBoot.ContainsKey("${v}:$k")) { '  ·  réglage appliqué' } else { '  ·  réglage actif' }) })"
        # appliqué, en attente du redémarrage ; ou case changée qui en demandera un
        $wait = $Sync.GpuBoot.ContainsKey("${v}:$k"); $ask = $k -like 'T*' -and $NvBootUi -contains $k.Substring(1) -and [bool]$GpuDlg.Box[$k].IsChecked -ne (@($c.Real) -contains $k.Substring(1))
        $GpuDlg.Boot[$k].Text = $(if ($ask) { 'Une fois appliqué, demandera un redémarrage' } else { 'Effectif après un redémarrage' }); $GpuDlg.Boot[$k].Visibility = $(if ($wait -or $ask) { 'Visible' } else { 'Collapsed' })
        # AMD : Adrenalin s'installe avec le son HDMI, case du son sans effet dans ce cas
        if ($v -eq 'amd' -and $k -eq 'Audio' -and $GpuDlg.Box.App.IsChecked -and -not $GpuDlg.Box.Audio.IsChecked) { $GpuDlg.Boot[$k].Text = 'Installé quand même : Adrenalin le contient'; $GpuDlg.Boot[$k].Visibility = 'Visible' }
        # composant : ajout ou retrait à venir (en attente d'un redémarrage : déjà dit)
        $pn = $(if ($wait -or $k -like 'T*') { '' } else { Get-GpuPartNote $v $k ([bool]$GpuDlg.Box[$k].IsChecked) $c.Has }); if ($pn) { $GpuDlg.Boot[$k].Text = $pn; $GpuDlg.Boot[$k].Visibility = 'Visible' }
    }
    if ($GpuDlg.Rm) { $rt = Get-NvAppButton $c; if ($rt) { $GpuDlg.Rm.B.Content = $rt; $GpuDlg.Rm.B.IsEnabled = -not $run } else { $GpuDlg.Rm.B.Visibility = 'Collapsed'; $GpuDlg.Rm.X.Visibility = 'Collapsed' } }
    # état mesuré de la télémétrie, pas le choix coché
    if ($GpuDlg.Tel) {
        $on = $(if ($v -eq 'nvidia') { "$($c.Tel)" -eq 'on' } else { @($c.Has) -contains 'Uep' }); $un = $v -eq 'nvidia' -and -not "$($c.Tel)"
        $GpuDlg.Tel.Text = $(if ($GpuDlg.Read) { 'État actuel : lecture...' } elseif ($un) { 'État actuel : Windows refuse la lecture du service NVIDIA (voir le Journal).' } elseif ($v -eq 'nvidia' -and $c.Tel -eq 'none') { 'État actuel : coupée (service NVIDIA absent).' } elseif ($on) { 'État actuel : active' + $(if ($v -eq 'nvidia') { ' (module d''envoi du pilote chargé).' } else { ' (programme de statistiques installé).' }) } else { 'État actuel : coupée' + $(if ($v -eq 'nvidia') { ' (module d''envoi du pilote non chargé).' } else { ' (programme de statistiques absent).' }) }) + $(if ($v -eq 'nvidia' -and @($c.Has) -contains 'App') { ' NVIDIA App envoie les siennes tant qu''elle est installée.' })
        $GpuDlg.Tel.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($un) { 'MutedBrush' } elseif ($on -or ($v -eq 'nvidia' -and @($c.Has) -contains 'App')) { 'WarnFgBrush' } else { 'OkFgBrush' }))
    }
    $s = $GpuDlg.St; $n = @(Get-GpuBootName $v)
    $s.Msg.Text = $Msg; $s.Msg.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $Color); $s.Msg.Visibility = $(if ($Msg) { 'Visible' } else { 'Collapsed' })
    $s.Boot.Text = $(if ($n.Count) { "Redémarrage nécessaire : $($n -join ', ')" } else { 'Aucun redémarrage en attente pour le pilote' }); $s.Boot.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($n.Count) { 'WarnFgBrush' } else { 'OkFgBrush' })); $s.Btn.Visibility = $(if ($n.Count) { 'Visible' } else { 'Collapsed' })
}
# état réel relu à chaque ouverture de la fenêtre (avant : celui de la dernière recherche, jusqu'à 24 h plus tôt)
$GpuNowScript = '$v = $Sync.GpuNowV; $nv = $v -eq ''nvidia''; $Sync.GpuNow = @{ Vendor = $v; Has = @(Get-GpuHas $v); Real = @(if ($nv) { Get-NvReal }); Tel = $(if ($nv) { Get-NvTelState } else { '''' }); Mpo = [bool](Test-MpoRead) }'
function Start-GpuNow {
    $GpuDlg.Read = -not $BgJobs.ContainsKey('NvTweak'); if (-not $GpuDlg.Read -or $BgJobs.ContainsKey('GpuNow')) { return }
    $Sync.GpuNow = $null; $Sync.GpuNowV = "$($GpuDlg.Card.Vendor)"
    if (-not $Sync.OemLog) { $Sync.OemLog = Join-Path (Get-LogPath 'AccueilOem') ('{0}_{1:yyyyMMdd-HHmmss}_graphique.log' -f $env:COMPUTERNAME, (Get-Date)) }
    Start-OemJob 'GpuNow' $GpuNowScript
}
$BgJobDone['GpuNow'] = {
    $n = $Sync.GpuNow; $GpuDlg.Read = $false; if (-not $GpuDlg.Open) { return }
    # autre carte ouverte pendant la lecture : la sienne
    if ($n -and "$($GpuDlg.Card.Vendor)" -ne $n.Vendor) { Invoke-OutOfTick { if ($GpuDlg.Open) { Start-GpuNow; Update-GpuDlgState "$($GpuDlg.St.Msg.Text)" $GpuDlg.Color } }; return }
    # action lancée entre-temps : c'est elle qui donnera l'état
    if ($n -and $GpuDlg.NoMsi) { $n.Real = @($n.Real | Where-Object { $_ -ne 'Msi' }) }
    if ($n -and "$($GpuDlg.Card.Vendor)" -eq $n.Vendor -and -not $BgJobs.ContainsKey('NvTweak')) {
        foreach ($k in 'Has', 'Real', 'Tel', 'Mpo') { $GpuDlg.Card[$k] = $n[$k] }
        $GpuDlg.Ch.Was = @(@($GpuDlg.Ch.Was) + @($n.Real) | Where-Object { $_ } | Select-Object -Unique)
        # cases pas encore touchées : mises à l'état constaté
        foreach ($x in $NvTweak) { $k = "T$($x[0])"; $b = $GpuDlg.Box[$k]; if ($b -and $x[0] -ne 'Ansel' -and [bool]$b.IsChecked -eq [bool]$GpuDlg.Init[$k]) { $b.IsChecked = @($n.Real) -contains $x[0]; $GpuDlg.Init[$k] = [bool]$b.IsChecked } }
    }
    Update-GpuDlgState "$($GpuDlg.St.Msg.Text)" $GpuDlg.Color
}
# réglages lus au démarrage (même liste que $NvBootTweak, 52-constructeur)
$NvBootUi = @('Mpo', 'Audio', 'Msi', 'Hdcp')
# choix en cours dans la fenêtre
function Get-GpuDlgOpt {
    $c = $GpuDlg.Card; $v = "$($c.Vendor)"; $nv = $v -eq 'nvidia'; $b = $GpuDlg.Box; $on = { param($k) [bool]($b[$k] -and $b[$k].IsChecked) }
    $o = @{ Vendor = $v; Item = $GpuDlg.Combo.SelectedItem.Tag; Kind = $(if (-not $nv) { '' } elseif ($GpuDlg.Kind.Studio -and $GpuDlg.Kind.Studio.IsChecked) { 'Studio' } else { 'Game Ready' }); Skip = $GpuDlg.Ch.Skip; Was = @($GpuDlg.Ch.Was); Clean = (& $on 'Clean'); Telemetry = -not (& $on 'NoTel')
            Parts = @($GpuPart[$v] | Where-Object { & $on $_[0] } | ForEach-Object { $_[0] }); Tweaks = @($NvTweak | Where-Object { & $on "T$($_[0])" } | ForEach-Object { $_[0] }) }
    # PC fixe : gestion d'énergie des portables sans objet ; tout le reste coché = paquet complet
    if ($nv -and -not $c.Laptop -and $o.Parts.Count -eq $NvPart.Count - 1) { $o.Parts = @($o.Parts) + 'Pcf' }
    $o.Drop = @(Get-GpuDrop $c $o.Parts $o.Telemetry); $o
}
# action lancée sans fermer la fenêtre : avancement, puis résultat, affichés dedans
function Start-GpuDlgRun($Opt, [string]$Label) {
    if ((Test-GpuBusy) -or $BgJobs.ContainsKey('NvTweak')) { Update-GpuDlgState 'Une action est déjà en cours sur le pilote : attendre la fin.' 'WarnFgBrush'; return $false }
    if (-not (Request-Run @{ Kind = 'Job'; Key = 'NvTweak'; Ids = @('NvTweak'); Go = 'Start-NvTweakJob'; Arg = $Opt; Label = $Label })) { Update-GpuDlgState 'Déjà demandé, ou impossible pour l''instant.' 'WarnFgBrush'; return $false }
    Update-GpuDlgState $(if ($BgJobs.ContainsKey('NvTweak')) { "$Label en cours..." } else { "$Label : en file d'attente, après l'action en cours." }) 'AccentBrush'; $true
}
function Invoke-GpuApply {
    $o = Get-GpuDlgOpt
    # télémétrie déjà dans l'état voulu : rien à faire pour elle
    $tel = $o.Vendor -eq 'nvidia' -and "$($GpuDlg.Card.Tel)" -ne 'none' -and (-not "$($GpuDlg.Card.Tel)" -or [bool]$o.Telemetry -ne ("$($GpuDlg.Card.Tel)" -eq 'on'))
    $chg = @(@($o.Tweaks | Where-Object { $o.Was -notcontains $_ }) + @($o.Was | Where-Object { $o.Tweaks -notcontains $_ })).Count
    if (-not $tel -and -not $chg -and -not @($o.Drop).Count) {
        $add = @($o.Parts | Where-Object { (Get-GpuPartNote $o.Vendor $_ $true $GpuDlg.Card.Has) }).Count
        Update-GpuDlgState $(if ($add) { 'Rien à appliquer au pilote actuel. Pour ajouter un composant : « Télécharger et installer ».' } else { 'Rien à changer : le PC est déjà dans cet état.' }) $(if ($add) { 'WarnFgBrush' } else { 'MutedBrush' }); return
    }
    if (Start-GpuDlgRun $o 'Application des choix') { Save-GpuChoice $o; $GpuDlg.Ch.Was = @($o.Tweaks) }
}
function Update-GpuVersionList([string]$Kind, [string]$Id) {
    $GpuDlg.Combo.Items.Clear()
    foreach ($x in @(Get-GpuVersion $GpuDlg.Card $Kind)) { $it = [Windows.Controls.ComboBoxItem]::new(); $it.Content = Format-GpuItem $x $GpuDlg.Card; $it.Tag = $x; [void]$GpuDlg.Combo.Items.Add($it); if ("$($x.Id)" -eq $Id) { $GpuDlg.Combo.SelectedItem = $it } }
    if (-not $GpuDlg.Combo.SelectedItem -and $GpuDlg.Combo.Items.Count) { $GpuDlg.Combo.SelectedIndex = 0 }
}
# bouton d'installation : dit ce qu'il fait et pour quelle version
function Get-GpuInstText($It, [string]$Cur) {
    if ($It.Inf) { "Remettre la version $($It.Version)" } elseif ("$($It.Version)" -eq $Cur) { "Télécharger et réinstaller $($It.Version)" } else { "Télécharger et installer $($It.Version)" }
}
# ce qui va arriver à un composant selon sa case ; vide : rien. AMD : seul Adrenalin est repérable une fois installé
function Get-GpuPartNote([string]$Vendor, [string]$Key, [bool]$On, $Has) {
    if ($Key -eq 'Clean') { return $(if ($On) { 'Seulement avec « Télécharger et installer »' } else { '' }) }
    if ($Key -notin $(if ($Vendor -eq 'nvidia') { 'App', 'Audio', 'PhysX', 'Pcf', 'Usbc' } else { 'App' })) { return '' }
    $in = @($Has) -contains $Key
    if ($On -and -not $in) { 'Sera ajouté avec « Télécharger et installer »' } elseif (-not $On -and $in) { 'Sera retiré' } else { '' }
}
function Update-GpuVersionInfo {
    $x = $GpuDlg.Combo.SelectedItem.Tag; if (-not $x) { return }
    if ($GpuDlg.Inst) { $GpuDlg.Inst.Content = Get-GpuInstText $x "$($GpuDlg.Card.Cur)" }
    $GpuDlg.Parts.IsEnabled = -not $x.Inf
    $GpuDlg.Info.Text = $(if ($x.Inf) { 'Remis en place sans téléchargement. Les composants déjà installés ne changent pas.' } elseif ("$($x.Size)" -match '^\d+$') { "Téléchargement : $(Format-SizeUi ([double]$x.Size))" } else { 'Téléchargé chez le fabricant de la carte.' })
}
function Show-GpuInstall([string]$Vendor) {
    $cards = @(Get-GpuCardState | Where-Object { $_.Item }); $c = @($cards | Where-Object { $_.Vendor -eq $Vendor })[0]; if (-not $c) { return }
    if (Test-GpuBusy) { Show-Toast 'Installation déjà en cours ou en file d''attente' $false; return }
    $vn = $GpuVendor[$Vendor]; $nv = $Vendor -eq 'nvidia'; $list = $GpuPart[$Vendor]; $ch = Get-GpuChoice $c $GpuPref[$Vendor]
    # cases des réglages avancés : état constaté sur le poste, pas le dernier choix (Ansel : pas d'état lisible)
    if ($nv) { $bk = $null; try { if ([IO.File]::Exists($NvBackupFile)) { $bk = [IO.File]::ReadAllText($NvBackupFile, [Text.Encoding]::UTF8) | ConvertFrom-Json } } catch { Write-Ignored 'Réglages NVIDIA d''avant' $_ }; $GpuDlg.NoMsi = (Test-NvMsiOn) -and -not ($bk -and (Test-NvMsiMine $bk)); if ($GpuDlg.NoMsi) { $ch.Tweaks = @($ch.Tweaks | Where-Object { $_ -ne 'Msi' }); $ch.Was = @($ch.Was | Where-Object { $_ -ne 'Msi' }); $c.Real = $(if ($null -ne $c.Real) { , @($c.Real | Where-Object { $_ -ne 'Msi' }) } else { $null }) } }
    if ($nv -and $null -ne $c.Real) { $ch.Was = @(@($ch.Tweaks) + @($c.Real) | Where-Object { $_ } | Select-Object -Unique); $ch.Tweaks = @(@($c.Real) + @($ch.Tweaks | Where-Object { $_ -eq 'Ansel' }) | Where-Object { $_ }) }
    $box = @{}; $GpuDlg.Card = $c; $GpuDlg.Ch = $ch; $GpuDlg.Box = $box; $GpuDlg.Name = @{}; $GpuDlg.Boot = @{}; $GpuDlg.Rm = $null; $GpuDlg.Tel = $null; $GpuDlg.Inst = $null; $GpuDlg.Rows = @{}; $sp = [Windows.Controls.StackPanel]::new()
    # version : gamme (NVIDIA) et liste
    $kd = $(if ($nv -and @($c.List | Where-Object { $_.Kind -eq 'Studio' }).Count) { if ($ch.Kind -eq 'Studio') { 'Studio' } else { 'Game Ready' } } elseif ($nv) { 'Game Ready' } else { '' })
    $vp = [Windows.Controls.StackPanel]::new(); $vt = New-Text 'Version'; $vt.FontWeight = [Windows.FontWeights]::SemiBold; $vt.Margin = New-Thickness 0 0 0 6; [void]$vp.Children.Add($vt)
    $rd = @{}; $GpuDlg.Kind = $rd
    if ($nv -and @($c.List | Where-Object { $_.Kind -eq 'Studio' }).Count) {
        $kp = [Windows.Controls.WrapPanel]::new(); $kp.Margin = New-Thickness 0 0 0 8; [void]$vp.Children.Add($kp)
        foreach ($k in @(@('Game Ready', 'Game Ready (jeux)', @('Pilote prêt pour les nouveaux jeux dès leur sortie.', 'Le bon choix dans la plupart des cas.')), @('Studio', 'Studio (création)', @('Pilote moins souvent mis à jour, vérifié avec Photoshop, Premiere, Blender...', 'À choisir si : le PC sert surtout à créer. Les jeux marchent aussi.')))) { $r = New-RadioButton $k[1] 'GpuKind' ($kd -eq $k[0]); $r.Margin = New-Thickness 0 0 20 0; $r.Tag = $k[0]; Set-GpuTip $r $k[2]; $r.Add_Checked({ param($s, $e) Update-GpuVersionList "$($s.Tag)" '' }); [void]$kp.Children.Add($r); $rd[$k[0]] = $r }
    }
    $cb = [Windows.Controls.ComboBox]::new(); $cb.Height = 32; $cb.VerticalContentAlignment = 'Center'; $cb.MaxDropDownHeight = 320; [Windows.Automation.AutomationProperties]::SetName($cb, 'Version du pilote'); [void]$vp.Children.Add($cb)
    $GpuDlg.Combo = $cb; $GpuDlg.Info = New-NoteText '' 'Muted' (New-Thickness 0 6 0 14) $vp; [void]$sp.Children.Add($vp)
    # composants, avec choix rapides
    $pp = [Windows.Controls.StackPanel]::new(); $GpuDlg.Parts = $pp; [void]$sp.Children.Add($pp)
    $qk = [Windows.Controls.WrapPanel]::new(); $qk.Margin = New-Thickness 0 0 0 12; [void]$pp.Children.Add($qk)
    foreach ($q in @(@('Minimum', @(), 'Coche seulement le pilote d''affichage'), @('Recommandé', @($list | Where-Object { $_[3] } | ForEach-Object { $_[0] }), 'Coche ce qui sert à la plupart des PC'), @('Tout', @($list | ForEach-Object { $_[0] }), 'Coche tous les composants du fabricant'))) {
        $qb = New-Button $q[0]; $qb.Margin = New-Thickness 0 0 8 0; $qb.Tag = @{ P = $q[1]; B = $box; L = $list }; $qb.ToolTip = $q[2]
        $qb.Add_Click({ param($s, $e) foreach ($x in $s.Tag.L) { if ($s.Tag.B[$x[0]]) { $s.Tag.B[$x[0]].IsChecked = $s.Tag.P -contains $x[0] } } }); [void]$qk.Children.Add($qb)
    }
    $dst = $pp; $add = { param($Key, [string]$T, [string]$D, [bool]$On)
        # une ligne = un bloc : l'explication s'affiche partout dessus, « i » compris
        $row = [Windows.Controls.StackPanel]::new(); $row.Background = [Windows.Media.Brushes]::Transparent; [void]$dst.Children.Add($row); $GpuDlg.Rows[$Key] = $row
        $hd = [Windows.Controls.StackPanel]::new(); $hd.Orientation = 'Horizontal'; [void]$row.Children.Add($hd)
        $t1 = New-Text $T; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $bx = New-CheckBox $t1 $On; [Windows.Automation.AutomationProperties]::SetName($bx, $T); [void]$hd.Children.Add($bx)
        $hl = $GpuHelp["${Vendor}:$Key"]
        if ($hl) { $ic = New-Text ([string][char]0xE946) 'Muted'; $ic.FontFamily = $FontIconUi; $ic.FontSize = 13; $ic.Margin = New-Thickness 8 0 0 0; $ic.VerticalAlignment = 'Center'; [void]$hd.Children.Add($ic); Set-GpuTip $row $hl; [Windows.Automation.AutomationProperties]::SetHelpText($bx, ($hl -join ' ')) }
        [void](New-NoteText $D 'Muted' (New-Thickness 28 1 0 0) $row); $GpuDlg.Boot[$Key] = New-NoteText 'Effectif après un redémarrage' 'Warn' (New-Thickness 28 2 0 0) $row
        $sp0 = [Windows.Controls.Border]::new(); $sp0.Height = 10; [void]$row.Children.Add($sp0); $box[$Key] = $bx; $GpuDlg.Name[$Key] = $T }
    & $add 'Driver' 'Pilote d''affichage' $(if ($nv) { 'Toujours installé, avec DLSS et ray tracing.' } else { 'Toujours installé, avec Vulkan, OpenGL et OpenCL.' }) $true; $box.Driver.IsEnabled = $false
    foreach ($x in $list) { if ($x[0] -eq 'Pcf' -and -not $c.Laptop) { continue }; & $add $x[0] $x[1] $x[2] ($ch.Parts -contains $x[0]); if ($x[0] -eq 'App') { Add-NvAppRemove $pp $c } }
    $ln = [Windows.Controls.Border]::new(); $ln.Height = 1; $ln.Margin = New-Thickness 0 4 0 12; $ln.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush'); [void]$pp.Children.Add($ln)
    & $add 'NoTel' 'Couper la télémétrie' $(if ($nv) { 'Le module du pilote qui envoie des statistiques à NVIDIA n''est plus chargé, et l''installateur n''en envoie pas.' } else { 'Le programme de statistiques d''AMD n''est pas installé ; s''il est présent, il est retiré.' }) (-not $ch.Telemetry)
    $rw = $GpuDlg.Rows.NoTel; $rw.Children.RemoveAt($rw.Children.Count - 1); $GpuDlg.Tel = New-NoteText '' 'Muted' (New-Thickness 28 2 0 10) $rw
    if ($nv) {
        & $add 'Clean' 'Installation propre' 'Remet les réglages NVIDIA à zéro (profils des jeux, couleurs). À cocher en cas de problème.' $ch.Clean
        # réglages avancés, repliés ; ouverts si l'un d'eux est déjà choisi
        $dst = [Windows.Controls.StackPanel]::new(); $dst.Margin = New-Thickness 24 8 0 0
        foreach ($x in $NvTweak) { if (($x[0] -eq 'Msi' -and $GpuDlg.NoMsi) -or ($x[0] -eq 'Mpo' -and $null -ne $c.Mpo -and -not $c.Mpo)) { continue }; & $add "T$($x[0])" $x[1] $x[2] ($ch.Tweaks -contains $x[0]) }
        [void](New-NoteText 'Appliqués à côté du pilote, sans le modifier : sa signature reste celle de NVIDIA (anti-triche compatibles). Décocher remet la valeur d''avant.' 'Muted' (New-Thickness 0 2 0 0) $dst)
        $fh = New-FoldHeader (New-Text 'Réglages avancés (facultatif)') $dst ([bool]$ch.Tweaks.Count); [void]$sp.Children.Add($fh)
    }
    Update-GpuVersionList $kd "$($c.Item.Id)"; Update-GpuVersionInfo; $cb.Add_SelectionChanged({ Update-GpuVersionInfo })
    $sv = [Windows.Controls.ScrollViewer]::new(); $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Focusable = $false; $sv.Content = $sp; $sp.Margin = New-Thickness 0 0 12 0
    # toujours visibles : redémarrage en attente au-dessus de la liste, avancement ou résultat dessous ; petit écran : la liste rétrécit
    $ex = [Windows.Controls.DockPanel]::new(); $sb = [Windows.Controls.StackPanel]::new(); [Windows.Controls.DockPanel]::SetDock($sb, 'Bottom'); [void]$ex.Children.Add($sb); [void]$ex.Children.Add($sv)
    $st = @{ Msg = (New-NoteText '' 'Muted' (New-Thickness 0 12 0 0) $sb); Row = [Windows.Controls.DockPanel]::new() }
    $st.Msg.FontSize = 13; $st.Msg.FontWeight = [Windows.FontWeights]::SemiBold; [Windows.Controls.DockPanel]::SetDock($st.Row, 'Top'); $ex.Children.Insert(0, $st.Row); $st.Row.Margin = New-Thickness 0 0 0 12
    $rb = New-Button 'Redémarrer...'; $rb.Margin = New-Thickness 12 0 0 0; [Windows.Controls.DockPanel]::SetDock($rb, 'Right'); $rb.Add_Click({ Request-Reboot 'Des changements du pilote graphique attendent un redémarrage du poste.' 'pour finaliser le pilote graphique' }); [void]$st.Row.Children.Add($rb); $st.Btn = $rb
    $st.Boot = New-NoteText '' 'Warn' (New-Thickness 0 0 0 0) $st.Row; $st.Boot.VerticalAlignment = 'Center'; $GpuDlg.St = $st
    $bt = @(); $ot = @($cards | Where-Object { $_.Vendor -ne $Vendor })[0]; if ($ot) { $bt += @{ T = "Carte $($GpuVendor["$($ot.Vendor)"])"; V = 'other'; S = 'ActionBtn' } }
    $bt += @{ T = 'Fermer'; V = $false; C = $true }, @{ T = 'Appliquer au pilote actuel'; V = 'apply'; S = 'ActionBtn'; Go = { Invoke-GpuApply } }, @{ T = (Get-GpuInstText $cb.SelectedItem.Tag "$($c.Cur)"); V = $true; S = 'PrimaryBtn' }
    $txt = "$($c.Name)  ·  version installée : $($c.Cur)"
    if ($c.Maker) { $txt += "`nPilote adapté à ce PC par $($c.Maker). Celui d'AMD est mis à jour plus souvent, mais des réglages propres à ce modèle peuvent se perdre. En cas de souci, la version de $($c.Maker) reste proposée dans la liste tant que Windows la garde." }
    $GpuDlg.Init = @{}; foreach ($k in @($box.Keys)) { $GpuDlg.Init[$k] = [bool]$box[$k].IsChecked; if ($k -ne 'Driver') { $box[$k].Add_Checked({ Update-GpuDlgState "$($GpuDlg.St.Msg.Text)" $GpuDlg.Color }); $box[$k].Add_Unchecked({ Update-GpuDlgState "$($GpuDlg.St.Msg.Text)" $GpuDlg.Color }) } }
    $GpuDlg.Open = $true; Start-GpuNow
    Update-GpuDlgState ''
    $r = Show-Dialog "Pilote graphique $vn`n`n$txt" 'Question' $bt $null '« Appliquer au pilote actuel » : retraits et réglages, sans rien télécharger. « Télécharger et installer » : change de version ou ajoute des composants ; fermer les jeux avant, l''écran peut devenir noir quelques secondes.' 760 $ex { param($d, $p) $GpuDlg.Inst = @($p.Children | Where-Object { $_.Tag.V -eq $true })[0]; Enable-DialogResize $d 'Pilote' 690 }
    $GpuDlg.Open = $false
    if ("$r" -eq 'other') { Show-GpuInstall "$($ot.Vendor)"; return }
    if ($r -ne $true) { return }
    $opt = Get-GpuDlgOpt
    if ($opt.Item.Inf) { $opt.Drop = @() }
    $opt.Skip = Get-GpuSkip $c $opt.Item; Save-GpuChoice $opt; Start-GpuInstall $c $opt
}
# bouton dédié : NVIDIA App (ou ses restes) retirée d'un coup, pilote gardé ; elle n'est plus réinstallée avec les pilotes suivants
function Get-NvAppButton($Card) { $h = @($Card.Has); if ("$($Card.Vendor)" -ne 'nvidia') { '' } elseif ($h -contains 'App') { 'Supprimer NVIDIA App' } elseif ($h -contains 'Rest') { 'Supprimer les restes de NVIDIA App' } else { '' } }
function Start-NvAppRemove {
    $c = $GpuDlg.Card; $opt = Get-GpuChoice $c $GpuPref.nvidia; $opt.Parts = @($opt.Parts | Where-Object { $_ -ne 'App' })
    $run = $opt.Clone(); $run.Drop = @('App', 'Rest'); $run.Tweaks = @(); $run.Was = @(); $run.Title = 'Suppression de NVIDIA App'
    if (Start-GpuDlgRun $run $run.Title) { Save-GpuChoice $opt; $GpuDlg.Box.App.IsChecked = $false }
}
# suppression dans la fenêtre du pilote : le bouton laisse place à ce qui part et ce qui reste, à confirmer sur place
function Add-NvAppRemove($Panel, $Card) {
    $rt = Get-NvAppButton $Card; if (-not $rt) { return }
    $b = New-Button $rt; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Thickness 28 0 0 14; [void]$Panel.Children.Add($b)
    $bx = [Windows.Controls.Border]::new(); $bx.CornerRadius = [Windows.CornerRadius]::new(8); $bx.BorderThickness = New-Thickness 1 1 1 1; $bx.Padding = New-Thickness 14 12 14 12; $bx.Margin = New-Thickness 28 0 0 14; $bx.Visibility = 'Collapsed'
    $bx.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $bx.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); [void]$Panel.Children.Add($bx)
    $s = [Windows.Controls.StackPanel]::new(); $bx.Child = $s
    [void](New-NoteText 'Supprimés : application, télémétrie, ShadowPlay, FrameView, services NvContainer, tâches de mise à jour, pilotes téléchargés et caches.' 'Warn' (New-Thickness 0 0 0 6) $s)
    [void](New-NoteText 'Gardés : pilote, profils des jeux, vidéos et captures. Rien n''est téléchargé.' 'Muted' (New-Thickness 0 0 0 10) $s)
    $w = [Windows.Controls.WrapPanel]::new(); [void]$s.Children.Add($w)
    $y = New-Button 'Confirmer la suppression' 'WarnBtn'; $y.Margin = New-Thickness 0 0 8 0; $y.Add_Click({ $GpuDlg.Rm.X.Visibility = 'Collapsed'; $GpuDlg.Rm.B.Visibility = 'Visible'; Start-NvAppRemove }); [void]$w.Children.Add($y)
    $n = New-Button 'Garder'; $n.Tag = @{ B = $b; X = $bx }; $n.Add_Click({ param($s, $e) $s.Tag.X.Visibility = 'Collapsed'; $s.Tag.B.Visibility = 'Visible' }); [void]$w.Children.Add($n)
    $GpuDlg.Rm = @{ B = $b; X = $bx }; $b.Tag = $bx; $b.Add_Click({ param($s, $e) $s.Visibility = 'Collapsed'; $s.Tag.Visibility = 'Visible'; $s.Tag.UpdateLayout(); $s.Tag.BringIntoView() })
}
# version plus ancienne choisie : la plus récente du moment n'est plus proposée
function Get-GpuSkip($Card, $It) { if ("$($It.Version)" -ne "$($Card.New)" -and "$($It.Kind)" -ne 'Optionnelle') { "$($Card.New)" } else { '' } }
# « Tout corriger » : derniers choix repris
function Get-GpuFixPlan {
    foreach ($c in @(Get-GpuCardState | Where-Object { $_.Item -and (Get-GpuLevel $_ $GpuPref["$($_.Vendor)"]) -eq 'new' })) {
    $ch = Get-GpuChoice $c $GpuPref["$($c.Vendor)"]; $nm = { param($k) @($GpuPart["$($c.Vendor)"] | Where-Object { $_[0] -eq $k } | ForEach-Object { $_[1] })[0] }
    @{ T = 'Installer le pilote graphique {0} {1}' -f $GpuVendor["$($c.Vendor)"], $c.New; D = 'Fermer les jeux avant : l''écran peut devenir noir quelques secondes.'; W = ''
       L = @(@("$($c.Name) : $($c.Cur) > $($c.New)") + @($ch.Parts | ForEach-Object { "avec $(& $nm $_)" }) + @($ch.Drop | Where-Object { $_ -ne 'Uep' } | ForEach-Object { "retrait de $(& $nm $_)" }) + $(if (-not $ch.Telemetry) { 'télémétrie coupée' })); On = $true; Do = { param($a) Start-GpuInstall $a.C $a.O }; A = @{ C = $c; O = $ch } }
    }
}
