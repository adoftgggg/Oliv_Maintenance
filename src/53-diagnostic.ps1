function Start-DiagCollector {
    Close-BgJob
    # analyse déjà en cours, commencée avant l'action qui la demande : relancée à sa fin (avant : demande ignorée, résultat
    # d'avant l'action affiché)
    if ($Sync.DiagRunning -or $BgJobs.ContainsKey('Diag')) { $Sync.DiagAgain = $true; return }
    $Sync.DiagRunning = $true; $Sync.DiagAgain = $false
    Start-BgJob 'Diag' $DiagScript
}
# Ancienneté affichée : « à l'instant », « il y a N min », puis l'heure précise au-delà d'une heure
function Format-Age($T) {
    $m = [int][math]::Floor(([DateTime]::Now - $T).TotalMinutes)
    if ($m -lt 1) {
        'à l''instant'
    } elseif ($m -lt 60) {
        "il y a $m min"
    } elseif ($T.Date -eq [DateTime]::Today) {
        'à {0:HH:mm}' -f $T
    } else {
        'le {0:dd/MM} à {0:HH:mm}' -f $T
    }
}
function Update-WuAge {
    if (-not $InfoUI.WuAge) { return }
    Update-WuButton
    $w = $Sync.WuPending
    if ($Sync.WuSearching) {
        $InfoUI.WuAge.Text = $(if ($Sync.WuCancel) { 'arrêt de la recherche...' } elseif ($Sync.WuOnline) { 'recherche en ligne...' } else { 'lecture...' })
        return
    }
    if ($w -and $w.OwnScan -and $w.OwnScan -ne $Sync.WuOwnLast) {
        $Sync.WuOwnLast = $w.OwnScan
        try {
            [IO.File]::WriteAllText($WuScanFile, $w.OwnScan.ToString('o'))
        } catch {
            Write-Ignored 'Enregistrement de la dernière recherche Windows Update' $_
        }
        $na = @($w.Items).Count; $nr = @($w.Reboot).Count
        $sum = 'Recherche Windows Update en ligne : {0} {1}, {2} en attente de redémarrage ({3}).' -f $na, (Get-Plural $na 'mise à jour disponible' 'mises à jour disponibles'), $nr, $w.Detail
        Write-UiLog $sum
        # journal de la carte : Accueil\Mises a jour Windows, un fichier par mois avec le détail des KB
        $lines = @($sum) + @($w.Items | ForEach-Object { '   en attente : {0}' -f $_.Title }) + @($w.Reboot | ForEach-Object { '   installée, redémarrage requis : {0}' -f $_.Title })
        $cf = Join-Path (Get-LogPath 'AccueilWu') ('{0}_recherches_{1:yyyy-MM}.log' -f $env:COMPUTERNAME, (Get-Date))
        try {
            [IO.File]::AppendAllText($cf, (($lines | ForEach-Object { '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $_ }) -join [Environment]::NewLine) + [Environment]::NewLine, [Text.Encoding]::UTF8)
        } catch {
            Write-Ignored 'Journal des recherches Windows Update' $_
        }
    }
    $last = @($w.LastScan, $Sync.WuOwnLast) | Where-Object { $_ } | Sort-Object -Descending | Select-Object -First 1
    if ($last) {
        $InfoUI.WuAge.Text = 'dernière recherche : ' + (Format-Age $last)
        $InfoUI.WuAge.ToolTip = 'Dernière recherche Windows Update : {0:dd/MM/yyyy HH:mm:ss}' -f $last
    } else { $InfoUI.WuAge.Text = '' }
}
function Update-DiagAge {
    if (-not $InfoUI.DiagAge) { return }
    $d = $Sync.Diag
    if ($Sync.DiagRunning) { $InfoUI.DiagAge.Text = 'actualisation...'; return }
    if (-not $d) { $InfoUI.DiagAge.Text = ''; return }
    $InfoUI.DiagAge.Text = Format-Age $d.Stamp
    $InfoUI.DiagAge.ToolTip = 'Dernière actualisation : {0:dd/MM/yyyy HH:mm:ss}' -f $d.Stamp
}
# 2.0 b13 : alertes ignorées (BitLocker désactivé voulu, par exemple) : clé « libellé|état », gardée dans le registre du
# compte ; l'alerte revient seule si l'état change (BitLocker suspendu au lieu de désactivé). Ligne grisée « ignoré »,
# plus comptée dans la vue d'ensemble ni dans le verdict. Toutes les alertes de l'Accueil peuvent l'être ; état = S (repère
# posé par la collecte : date du dernier écran bleu, palier d'usure...), à défaut X puis la valeur affichée.
function Get-DiagIgnore { @("$(Get-RegValue $CardRegKey 'AlertesIgnorees')" -split ';' | Where-Object { $_ }) }
function Get-DiagIgnoreKey($It) { '{0}|{1}' -f $It.K, ("$(if ($It.S) { $It.S } elseif ($It.X) { $It.X } else { $It.V })" -replace '[;\r\n]+', ',') }
function Set-DiagIgnoreList($Items, [string[]]$Ignored) {
    foreach ($it in @($Items)) {
        if (-not $it) { continue }
        if ($it.ContainsKey('OB')) { $it.B = $it.OB; $it.V = $it.OV; $it.Remove('OB'); $it.Remove('OV') }
        if ($Ignored -contains (Get-DiagIgnoreKey $it) -and "$($it.B)" -in 'WarnFgBrush', 'ErrFgBrush') {
            $it.OB = $it.B; $it.OV = $it.V; $it.B = 'MutedBrush'; $it.V = "$($it.V)  ·  $(if ("$($it.K)" -eq 'Dernière mise à jour en échec') { 'masquée' } else { 'alerte ignorée' })"
        }
    }
}
# élément tel qu'avant d'être ignoré : même clé qu'au moment du choix
function Get-DiagRaw($It) { if ($It.OB) { @{ K = $It.K; S = $It.S; X = $It.X; V = $It.OV; B = $It.OB } } else { $It } }
function Switch-DiagIgnore([string]$Key, [bool]$On, [switch]$Quiet) {
    $what = ($Key -split '\|')[0]
    Set-RegValue $CardRegKey 'AlertesIgnorees' ((Get-DiagIgnoreNext (Get-DiagIgnore) $Key $On) -join ';') 'String'
    if (-not $Quiet) { Write-UiLog $(if ($On) { "$what : alerte ignorée (elle revient si l'état change)." } else { "$what : alerte de nouveau signalée." }) 'APP' }
    if (-not $Quiet) { Show-Toast $(if ($On) { "$what : alerte ignorée" } else { "$what : alerte rétablie" }) }
    if ($Sync.Diag) { Show-DiagResult $Sync.Diag }
    try { Request-OvUpdate } catch { Write-Ignored 'Vue d''ensemble' $_ }
}
# échec d'une mise à jour réaffichée : plus ignoré, même si la ligne montre maintenant un autre échec (avant : l'ignorance
# restait au registre et la mise à jour était remasquée aussitôt)
function Remove-DiagIgnoreKb([string]$Kb) {
    $l = @(Get-DiagIgnore); $n = @($l | Where-Object { $_ -notmatch "^Dernière mise à jour en échec\|.*\b$Kb\b" }); if ($n.Count -eq $l.Count) { return }
    Set-RegValue $CardRegKey 'AlertesIgnorees' ($n -join ';') 'String'; if ($Sync.Diag) { Show-DiagResult $Sync.Diag }
    try { Request-OvUpdate } catch { Write-Ignored 'Vue d''ensemble' $_ }
}
# liste enregistrée après un choix : un seul état ignoré par alerte (le dernier), les anciens états de la même alerte retirés
function Get-DiagIgnoreNext([string[]]$List, [string]$Key, [bool]$On) {
    $pre = ($Key -split '\|')[0] + '|'
    foreach ($x in @($List)) { if ($x -and -not $x.StartsWith($pre, [StringComparison]::Ordinal)) { $x } }
    if ($On) { $Key }
}
# ---------- Points du poste hors diagnostic, sur le même modèle (K, V, B, S, Strong) : santé des disques et volumes presque
# pleins. Même liste pour la carte Sécurité et stabilité, la tuile « État du poste », le verdict et les notifications.
# Santé inconnue (disque ou contrôleur qui ne la donne pas) : pas d'alerte, et pas annoncée comme vérifiée (Test-DiskHealthKnown)
function Get-DiskHealthItem($Disks) {
    foreach ($d in @($Disks)) {
        if (-not $d) { continue }
        $k = 'Disque {0} ({1})' -f $d.Id, "$($d.Name)".Trim()
        if ($d.Predict -or "$($d.Health)" -eq 'Unhealthy') { @{ K = $k; V = 'défaillant : sauvegarder les fichiers maintenant, puis remplacer ce disque'; B = 'ErrFgBrush'; S = 'defaillant'; Strong = $true; N = 'Disque défaillant' } }
        elseif ("$($d.Health)" -eq 'Warning') { @{ K = $k; V = 'avertissement de Windows : sauvegarder les fichiers et surveiller ce disque'; B = 'WarnFgBrush'; S = 'avertissement'; N = 'Disque à surveiller' } }
        # usé (80 % de l'endurance prévue) : par dizaine, l'alerte ignorée revient au palier suivant
        if ($null -ne $d.Wear -and $d.Wear -ge 80) { @{ K = "Usure du disque $($d.Id)"; V = ('{0} % de l''endurance prévue consommée : prévoir une sauvegarde et son remplacement' -f $d.Wear); B = 'WarnFgBrush'; S = "$([math]::Floor($d.Wear / 10))"; N = 'Disque usé' } }
    }
}
function Test-DiskHealthKnown($Disks) {
    $l = @($Disks | Where-Object { $_ })
    [bool]($l.Count -and -not @($l | Where-Object { -not $_.Health -and -not $_.Predict }).Count)
}
# volume presque plein : moins de 10 % libres ET moins de 50 Go (10 % d'un disque de 4 To = 400 Go, rien à signaler) ;
# lecteur système : aussi sous 10 Go (place demandée par les mises à jour de Windows)
function Test-VolumeLow([double]$Free, [double]$Total, [bool]$System) {
    if ($Total -le 0) { return $false }
    ($Free / $Total -lt 0.1 -and $Free -lt 50GB) -or ($System -and $Free -lt 10GB)
}
# volume surveillé : volume fixe où l'on range des fichiers ; ni amovible, ni disque USB ou image montée, ni partition de
# récupération ou de démarrage (petite, ou nommée ainsi) à laquelle une lettre a été donnée
function Test-VolumeWatched($V, [string]$Bus, [bool]$System) {
    if ($System) { return $true }
    -not ($V.Rem -or $Bus -in 'USB', 'SD', 'Fichier' -or [double]$V.Total -lt 5GB -or "$($V.Label)" -match '(?i)r[ée]cup[ée]ration|recovery|winre|r[ée]serv[ée] au syst|system reserved|^(EFI|ESP|SYSTEM)$')
}
function Get-VolumeItem($Vols, $Disks, $VolDisk, [string]$SysDrive) {
    foreach ($v in @($Vols)) {
        if (-not $v -or -not $v.Total) { continue }
        $n = "$($v.Name)".TrimEnd('\'); $sys = $n -eq $SysDrive
        $id = $(if ($VolDisk) { "$(@($VolDisk[$n])[0])" } else { '' })
        # disque du volume pas encore lu : peut être un disque USB, attendu (avant : signalé « presque plein » puis retiré)
        if (-not $sys -and -not $id) { continue }
        $bus = "$(@($Disks | Where-Object { $_ -and $id -and "$($_.Id)" -eq $id })[0].Bus)"
        if (-not (Test-VolumeWatched $v $bus $sys) -or -not (Test-VolumeLow $v.Free $v.Total $sys)) { continue }
        $pct = 100 * [double]$v.Free / [double]$v.Total
        # Act : action qui correspond au volume (nettoyage de Windows pour le lecteur système, analyse de l'espace pour un autre)
        @{ K = "Espace libre sur $n"; V = ('{0:N1} Go libres sur {1:N0} Go' -f ($v.Free / 1GB), ($v.Total / 1GB)); B = 'WarnFgBrush'; S = $(if ($pct -lt 2) { 'moins de 2 %' } elseif ($pct -lt 5) { 'moins de 5 %' } else { 'moins de 10 %' }); N = 'Disque presque plein'
           Act = $(if ($sys) { 'clean' } else { 'space' }); Path = "$n\" }
    }
}
function Get-PcPoint {
    $s = $Sync.InfoSlow
    $l = @(Get-DiskHealthItem $s.Disks) + @(Get-VolumeItem $Sync.Vols $s.Disks $s.VolDisk $env:SystemDrive)
    Set-DiagIgnoreList $l (Get-DiagIgnore)
    $l
}
# liste changée (alerte apparue, aggravée, disparue, ignorée) ; pas le texte : l'espace libre varie sans arrêt
function Get-PointSig($Points) { @($Points | Where-Object { $_ } | ForEach-Object { '{0}|{1}' -f (Get-DiagIgnoreKey $_), $_.B }) -join "`n" }
function Invoke-PointAction([string]$Act, [string]$Path) {
    switch ($Act) {
        'clean' { Show-Page 'Maint' }
        'space' { Show-SpaceAnalyzer; if ($TreeUI.Win) { Set-TreeTarget $Path } }
        default { Show-OvDetail 'State' }
    }
}
# bouton « ... » au bout d'une ligne du diagnostic, ouvre le menu $Cm
function Add-RowMenu($V, $Cm, [string]$Tip) {
    $g = $V.Parent; $V.VerticalAlignment = 'Center'; $g.Children[0].VerticalAlignment = 'Center'
    $col = Add-AutoColumn $g
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('IconBtn')
    $b.Content = [string][char]0xE712; $b.Width = 30; $b.Height = 26; $b.Margin = New-Thickness 6 0 0 0; $b.VerticalAlignment = 'Center'
    $b.LayoutTransform = [Windows.Media.RotateTransform]::new(90); $b.ToolTip = $Tip
    $b.ContextMenu = $Cm
    $b.Add_Click({ param($s, $e) $s.ContextMenu.PlacementTarget = $s; $s.ContextMenu.Placement = 'Bottom'; $s.ContextMenu.IsOpen = $true })
    [Windows.Controls.Grid]::SetColumn($b, $col); [Windows.Controls.Grid]::SetRowSpan($b, 2); [void]$g.Children.Add($b)
}
# « Ignorer cette alerte » / « Signaler de nouveau cette alerte », le même choix pour toutes les alertes
function Add-IgnoreMenuItem($Cm, $It) {
    $ign = [bool]$It.OB; if (-not $ign -and "$($It.B)" -notin 'WarnFgBrush', 'ErrFgBrush') { return }
    if ($Cm.Items.Count) { [void]$Cm.Items.Add([Windows.Controls.Separator]::new()) }
    $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $(if ($ign) { 'Signaler de nouveau cette alerte' } else { 'Ignorer cette alerte' })
    $mi.ToolTip = $(if ($ign) { 'Compter de nouveau cet état comme un point à vérifier' } else { 'Ne plus compter cet état comme un point à vérifier ; l''alerte revient si l''état change' })
    # mise à jour Windows en échec : masquée aussi dans Windows Update (avant : alerte tue ici, mise à jour toujours proposée)
    $wf = $(if ("$($It.K)" -eq 'Dernière mise à jour en échec') { ConvertFrom-WuFailLine "$($It.V)" "$($It.T)" } else { $null })
    if ($wf) {
        $mi.Header = $(if ($ign) { 'Réafficher cette mise à jour' } else { 'Masquer cette mise à jour' }); $mi.ToolTip = 'Ici et dans Windows Update. Rééditée par Microsoft, elle est de nouveau proposée.'
        $mi.Tag = @{ Kb = $wf.Kb; T = $(if ($wf.Title) { $wf.Title } else { $wf.Kb }); K = (Get-DiagIgnoreKey (Get-DiagRaw $It)); On = -not $ign }
        $mi.Add_Click({ param($s, $e) Start-WuHide '' $s.Tag.T ([bool]$s.Tag.On) $false $s.Tag.Kb $s.Tag.K }); [void]$Cm.Items.Add($mi); return
    }
    $mi.Tag = @{ K = (Get-DiagIgnoreKey (Get-DiagRaw $It)); On = -not $ign }; $mi.Add_Click({ param($s, $e) Switch-DiagIgnore $s.Tag.K ([bool]$s.Tag.On) }); [void]$Cm.Items.Add($mi)
}
function Add-IgnoreMenu($V, $It) {
    $cm = [Windows.Controls.ContextMenu]::new(); Add-IgnoreMenuItem $cm $It
    if ($cm.Items.Count) { Add-RowMenu $V $cm 'Ignorer ou signaler cette alerte' }
}
function Show-DiagResult($D) {
    $InfoUI.DiagPanel.Children.Clear()
    Set-DiagIgnoreList $D.Items (Get-DiagIgnore)
    # historique Windows Update (dernière installée / en échec) : affiché dans la carte Mises à jour Windows
    $InfoUI.WuHist = @($D.Items | Where-Object { "$($_.K)" -like 'Dernière mise à jour*' })
    try { if ($InfoUI.WuPanel) { Show-WuPending } } catch { Write-Ignored 'Carte Mises à jour Windows' $_ }
    $pts = @(Get-PcPoint); $InfoUI.PtSig = Get-PointSig $pts; if ($OvUI.Cache) { $OvUI.Cache.Remove('Points') }
    foreach ($it in @($D.Items | Where-Object { "$($_.K)" -notlike 'Dernière mise à jour*' }) + $pts) {
        if ($it.K -eq 'Clé de récupération' -and $it.V -match '^\d{6}(-\d{6}){7}$') { Add-RecoveryKeyRow $it.V }
        else {
            $v = Add-TileKV $InfoUI.DiagPanel $it.K $it.V $it.B -Inline; if ($it.T) { $v.ToolTip = $it.T }
            if ("$($it.X)" -like 'av:*') { Add-AvScanMenu $v "$($it.X)".Substring(3) ([int]$it.TN) ([int]$it.TA) $it }
            elseif ($it.X) { Add-BitLockerMenu $v "$($it.X)" $it }
            else {
                if ($it.Act) {
                    $col = Add-AutoColumn $v.Parent; $b = New-Button $(if ($it.Act -eq 'clean') { 'Nettoyer' } else { 'Analyser' }); $b.Margin = New-Thickness 10 0 0 0; $b.VerticalAlignment = 'Center'
                    $b.ToolTip = $(if ($it.Act -eq 'clean') { 'Ouvrir le nettoyage de Windows' } else { "Voir ce qui occupe la place sur $($it.Path)" })
                    $b.Tag = $it; $b.Add_Click({ param($s, $e) Invoke-PointAction $s.Tag.Act $s.Tag.Path })
                    [Windows.Controls.Grid]::SetColumn($b, $col); [Windows.Controls.Grid]::SetRowSpan($b, 2); [void]$v.Parent.Children.Add($b)
                }
                Add-IgnoreMenu $v $it
            }
        }
    }
    Update-DiagAge
}

# ---------- Clé de récupération BitLocker : blocs 3 à 6 masqués, bouton Afficher / Masquer ----------
# clé de récupération BitLocker : même ligne que les clés de la licence Windows (points, œil, copier)
function Add-RecoveryKeyRow([string]$Key) {
    [void](Add-SecretKeyRow $InfoUI.DiagPanel 'Clé de récupération' $Key $null 'Clé de récupération BitLocker affichée.' 'Clé de récupération BitLocker copiée dans le presse-papiers.')
}
# ---------- BitLocker du volume système : menu « ... » de la ligne du diagnostic rapide ----------
# Activer : protecteur TPM + mot de passe de récupération numérique, espace utilisé seul, sans test matériel (chiffrement
# en arrière-plan dès maintenant), clé sauvegardée dans Entra ID / Active Directory si le poste y est joint.
# Désactiver : déchiffrement complet en arrière-plan, après confirmation. Reprendre : protection suspendue (mise à jour du
# BIOS...) réactivée ; reprendre le chiffrement : conversion en pause relancée. Opérations dans une tâche de fond (module
# BitLocker, CIM), diagnostic relancé à la fin.
function Add-BitLockerMenu($V, [string]$State, $It) {
    $InfoUI.BlValue = $V
    if ($State -in 'encrypting', 'decrypting') { Start-BlWatch }
    $cm = [Windows.Controls.ContextMenu]::new()
    $busy = $State -in 'encrypting', 'decrypting' -or (Test-JobPending 'BitLocker')
    $add = { param([string]$T, [string]$A, [bool]$On) $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $T; $mi.Tag = $A; $mi.IsEnabled = $On -and -not $busy; $mi.Add_Click({ param($s, $e) Invoke-BitLockerAction "$($s.Tag)" }); [void]$cm.Items.Add($mi) }
    if ($busy) { $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $(if ($State -eq 'encrypting') { 'Chiffrement en cours' } elseif ($State -eq 'decrypting') { 'Déchiffrement en cours' } else { 'Opération BitLocker en cours' }); $mi.IsEnabled = $false; [void]$cm.Items.Add($mi) }
    & $add 'Activer BitLocker...' 'enable' ($State -eq 'off')
    if ($State -eq 'suspended') { & $add 'Reprendre la protection' 'resume' $true }
    # chiffrement / déchiffrement en pause : reprise de la conversion (Resume-BitLocker ne reprend que la protection)
    if ($State -eq 'paused') { & $add 'Reprendre le chiffrement (ou déchiffrement)' 'resumeconv' $true }
    & $add 'Désactiver BitLocker...' 'disable' ($State -in 'on', 'suspended')
    # BitLocker désactivé voulu (poste fixe, chiffrement géré ailleurs) : alerte à ignorer, réversible
    Add-IgnoreMenuItem $cm $It
    Add-RowMenu $V $cm 'Actions BitLocker'
}
function Invoke-BitLockerAction([string]$Action) {
    if (Test-JobPending 'BitLocker') { Show-Toast 'Opération BitLocker déjà en cours ou en file d''attente' $false; return }
    $vol = $env:SystemDrive
    switch ($Action) {
        'enable' {
            $msg = "Activer BitLocker sur $vol ?`n`nChiffrement de l'espace utilisé du volume, en arrière-plan (le poste reste utilisable), avec la puce TPM et une clé de récupération numérique.`n`n" +
                   'La clé de récupération est à garder hors de ce PC : sans elle, les données sont perdues après un changement de carte mère, de TPM ou certains réglages du BIOS. Elle est sauvegardée dans Entra ID ou Active Directory si le poste y est joint ; sinon, une fenêtre propose de l''enregistrer à la fin.'
            if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Activer'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
        }
        'disable' {
            $msg = "Désactiver BitLocker sur $vol ?`n`nLe volume est entièrement déchiffré en arrière-plan (de quelques minutes à plus d'une heure selon le disque). Les données ne sont plus protégées en cas de perte ou de vol du poste."
            if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Désactiver'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
            Write-UiLog 'BitLocker : désactivation demandée.' 'WARN'
        }
        'resume' { }
        'resumeconv' { }
        default { return }
    }
    $w = @{ enable = 'activation'; disable = 'désactivation'; resume = 'reprise de la protection'; resumeconv = 'reprise du chiffrement' }[$Action]
    [void](Request-Run @{ Kind = 'Job'; Key = 'BitLocker'; Ids = @('BitLocker'); Go = 'Start-BitLockerJob'; Arg = @{ A = $Action; V = $vol; W = $w }; Label = "BitLocker ($vol) : $w" })
}
function Start-BitLockerJob($A) {
    $Sync.BlAction = $A.A; $Sync.BlVolume = $A.V; $Sync.BlResult = $null
    Write-UiLog ('BitLocker ({0}) : {1}...' -f $A.V, $A.W) 'APP'
    Start-BgJob 'BitLocker' $BitLockerScript
    Set-BgActivity 'BitLocker' ('BitLocker ({0}) : {1}...' -f $A.V, $A.W) -1 ''
}
$BitLockerScript = @'
$vol = $Sync.BlVolume; $r = @{ Ok = $false; Msg = ''; Backup = '' }
try {
    Import-Module BitLocker -ErrorAction Stop
    switch ($Sync.BlAction) {
        'enable' {
            $tpm = Get-Tpm -ErrorAction Stop
            if (-not ($tpm.TpmPresent -and $tpm.TpmReady)) { throw 'puce TPM absente ou non prête (activer le TPM dans le BIOS / UEFI).' }
            # mot de passe de récupération ajouté AVANT l'activation : l'ordre inverse lançait le chiffrement avec le TPM seul, et un
            # échec de l'ajout laissait le volume se chiffrer sans aucune clé de récupération. Ajout en échec : rien n'est activé
            [void](Add-BitLockerKeyProtector -MountPoint $vol -RecoveryPasswordProtector -WarningAction SilentlyContinue -ErrorAction Stop)
            [void](Enable-BitLocker -MountPoint $vol -TpmProtector -UsedSpaceOnly -SkipHardwareTest -ErrorAction Stop)
            $kp = @((Get-BitLockerVolume -MountPoint $vol -ErrorAction Stop).KeyProtector | Where-Object { "$($_.KeyProtectorType)" -eq 'RecoveryPassword' })
            # sauvegarde de la clé : Entra ID (poste joint) puis Active Directory (domaine), chacune tentée si possible
            $bk = @()
            foreach ($k in $kp) {
                try { [void](BackupToAAD-BitLockerKeyProtector -MountPoint $vol -KeyProtectorId $k.KeyProtectorId -ErrorAction Stop); $bk += 'Entra ID' } catch {}
                if ((Get-CimInstance Win32_ComputerSystem -Property PartOfDomain -ErrorAction SilentlyContinue).PartOfDomain) {
                    try { [void](Backup-BitLockerKeyProtector -MountPoint $vol -KeyProtectorId $k.KeyProtectorId -ErrorAction Stop); $bk += 'Active Directory' } catch {}
                }
            }
            $r.Backup = (@($bk | Select-Object -Unique) -join ' + ')
            # clé gardée en mémoire le temps de la proposer à l'enregistrement (jamais dans le Journal ni un rapport)
            if (-not $r.Backup) { $r.Keys = @($kp | ForEach-Object { @{ Id = "$($_.KeyProtectorId)"; Key = "$($_.RecoveryPassword)" } }) }
            $r.Ok = $true; $r.Msg = 'activé, chiffrement en cours en arrière-plan'
        }
        'disable' { [void](Disable-BitLocker -MountPoint $vol -ErrorAction Stop); $r.Ok = $true; $r.Msg = 'désactivé, déchiffrement en cours en arrière-plan' }
        'resume'  { [void](Resume-BitLocker -MountPoint $vol -ErrorAction Stop); $r.Ok = $true; $r.Msg = 'protection reprise' }
        # conversion en pause : ResumeConversion de Win32_EncryptableVolume (équivalent de manage-bde -resume)
        'resumeconv' {
            $ev = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume -Filter ("DriveLetter='{0}'" -f $vol) -ErrorAction Stop
            $rc = (Invoke-CimMethod -InputObject $ev -MethodName ResumeConversion -ErrorAction Stop).ReturnValue
            if ($rc -ne 0) { throw ('reprise refusée par Windows (code 0x{0:X8})' -f [int64]$rc) }
            $r.Ok = $true; $r.Msg = 'chiffrement (ou déchiffrement) repris en arrière-plan'
        }
    }
} catch { $r.Msg = $_.Exception.Message }
$Sync.BlResult = $r
'@
# contenu du fichier de la clé de récupération : tout ce que demande l'écran de récupération BitLocker
function Format-BitLockerKeyFile([string]$Computer, [string]$Vol, $Keys, [DateTime]$When) {
    $l = @('Clé de récupération BitLocker', '', "Ordinateur : $Computer", "Lecteur : $Vol", ('Enregistrée le : {0:dd/MM/yyyy HH:mm}' -f $When), '')
    foreach ($k in @($Keys)) { $l += "Identificateur : $("$($k.Id)".Trim('{}'))"; $l += "Clé de récupération : $($k.Key)"; $l += '' }
    $l += 'À garder hors de cet ordinateur (clé USB, papier, espace en ligne personnel). Toute personne qui a cette clé et le disque peut lire les données.'
    $l -join "`r`n"
}
# fichier choisi sur le lecteur qu'il doit débloquer : inutilisable le jour où la clé est demandée
function Test-KeyFileUseless([string]$Path, [string]$Vol) { "$([IO.Path]::GetPathRoot($Path))".TrimEnd('\') -eq $Vol.TrimEnd('\') }
function Save-BitLockerKey([string]$Vol, $Keys, $Status) {
    $dlg = [Microsoft.Win32.SaveFileDialog]::new(); $dlg.Title = 'Enregistrer la clé de récupération BitLocker (clé USB conseillée)'; $dlg.Filter = 'Fichier texte (*.txt)|*.txt'
    $dlg.FileName = 'Cle de recuperation BitLocker {0} {1}.txt' -f $env:COMPUTERNAME, $Vol.TrimEnd(':', '\')
    # clé USB branchée proposée d'abord
    $usb = @($Sync.Vols | Where-Object { $_ -and $_.Rem })[0]; if ($usb) { $dlg.InitialDirectory = "$($usb.Name)" }
    # boîte de dialogue ouverte (fin d'activation) comme parent : sinon l'enregistrement s'ouvrait derrière elle
    $own = [Windows.Window]::GetWindow($Status); if (-not $own) { $own = Get-ActiveAppWindow }
    if (-not $dlg.ShowDialog($own)) { return }
    try {
        [IO.File]::WriteAllText($dlg.FileName, (Format-BitLockerKeyFile $env:COMPUTERNAME $Vol $Keys ([DateTime]::Now)), [Text.UTF8Encoding]::new($true))
        $bad = Test-KeyFileUseless $dlg.FileName $Vol
        $Status.Text = $(if ($bad) { "Enregistrée sur $Vol, le disque chiffré : la copier aussi ailleurs, elle y serait illisible en cas de blocage." } else { "Clé enregistrée : $($dlg.FileName)" })
        $Status.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($bad) { 'WarnFgBrush' } else { 'OkFgBrush' }))
        Write-UiLog "BitLocker ($Vol) : clé de récupération enregistrée dans un fichier choisi par l'utilisateur." 'OK'
    } catch {
        $Status.Text = "Enregistrement impossible : $($_.Exception.Message)"; $Status.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'ErrFgBrush')
        Write-UiLog "BitLocker ($Vol) : enregistrement de la clé de récupération impossible - $($_.Exception.Message)" 'ERROR'
    }
    $Status.Visibility = 'Visible'
}
# fin d'activation sans sauvegarde de la clé (ni Entra ID ni Active Directory) : clé proposée tout de suite, à enregistrer ou à
# afficher (avant : une ligne du Journal, facile à manquer, et des données perdues le jour où la clé est demandée)
function Show-BitLockerKey([string]$Vol, $Keys) {
    $sp = [Windows.Controls.StackPanel]::new()
    foreach ($k in @($Keys)) { [void](Add-SecretKeyRow $sp 'Clé de récupération' $k.Key $null 'Clé de récupération BitLocker affichée.' 'Clé de récupération BitLocker copiée dans le presse-papiers.') }
    foreach ($c in $sp.Children) { $c.Margin = New-Thickness 0 0 0 0 }
    $st = New-Text ''; $st.TextWrapping = 'Wrap'; $st.Margin = New-Thickness 0 10 0 0; $st.Visibility = 'Collapsed'
    $b = New-Button 'Enregistrer la clé...' 'PrimaryBtn'; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Thickness 0 12 0 0
    $b.Tag = @{ V = $Vol; K = @($Keys); S = $st }; $b.Add_Click({ param($s, $e) Save-BitLockerKey $s.Tag.V $s.Tag.K $s.Tag.S })
    [void]$sp.Children.Add($b); [void]$sp.Children.Add($st)
    $msg = "BitLocker est activé : garder la clé de récupération de $Vol`n`nCette clé n'est sauvegardée nulle part ailleurs que sur ce PC. Sans elle, les données sont perdues si Windows la demande au démarrage (carte mère remplacée, mise à jour du BIOS...). L'enregistrer sur une clé USB, ou l'afficher et la noter."
    # hors du minuteur : appelée par Invoke-OutOfTick
    $null = Show-Dialog $msg 'Warn' @(@{ T = 'Fermer'; V = 'ok'; C = $true }) $null 'Elle reste consultable dans la carte Sécurité et stabilité de l''Accueil tant que Windows démarre.' 640 $sp
}
$BgJobDone['BitLocker'] = {
    $r = $Sync.BlResult; $vol = $Sync.BlVolume; Remove-BgActivity 'BitLocker'
    if ($r -and $r.Ok) {
        Write-UiLog ('BitLocker ({0}) : {1}.' -f $vol, $r.Msg) 'OK'; Show-RunToast "BitLocker ($vol)" $r.Msg
        if ($Sync.BlAction -eq 'enable') {
            Write-UiLog $(if ($r.Backup) { "Clé de récupération sauvegardée dans : $($r.Backup)." } else { 'Clé de récupération non sauvegardée hors du poste (ni Entra ID ni Active Directory) : la noter depuis la carte Sécurité et stabilité de l''Accueil (Afficher).' }) $(if ($r.Backup) { 'OK' } else { 'WARN' })
        }
        if ($r.Keys) { Invoke-OutOfTick { param($a) Show-BitLockerKey $a.V $a.K } @{ V = $vol; K = @($r.Keys) }; $r.Remove('Keys') }
        Add-SessionEvent 'Sécurité' "BitLocker ($vol)" $r.Msg 'ok'
        if ($Sync.BlAction -in 'enable', 'disable', 'resumeconv') { Start-BlWatch }
    } else {
        $m = $(if ($r) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog ('BitLocker ({0}) : échec - {1}' -f $vol, $m) 'ERROR'
        Invoke-OutOfTick { param($a) [void](Show-Dialog $a.T 'Error') } @{ T = "BitLocker ($vol) : échec.`n`n$m" }
    }
    Start-DiagCollector
}

# ---------- Analyse antivirus : clic sur la ligne Antivirus du diagnostic rapide ----------
# Antivirus principal détecté par la collecte :
#  - Microsoft Defender (mode Normal) : Start-MpScan QuickScan / FullScan, menaces détectées pendant l'analyse relues
#    ensuite (Get-MpThreatDetection) ;
#  - Sophos Intercept X / Sophos Endpoint : outil en ligne de commande installé avec l'agent
#    (Program Files\Sophos\Endpoint Defense\SophosInterceptXCLI.exe scan --system --quick|--full --noui --json),
#    exécuté avec les droits système ; codes de retour 0 aucune menace, 3 menace, 4 à 7 fichiers non analysés, 1-2 erreur
#    (documentation Sophos « Scan from the command line »). Détections remontées aussi dans Sophos Central.
#  - autre antivirus tiers : pas de commande d'analyse connue, menu informatif.
# Analyse dans une tâche de fond, un seul lancement à la fois.
$SophosCli = Join-Path $env:ProgramFiles 'Sophos\Endpoint Defense\SophosInterceptXCLI.exe'
# 2.0 b32 : Defender, bouton « Menaces (N) » (historique des détections, fenêtre 82d-menaces) avant « Analyser », orange
# s'il reste des menaces actives ; Sophos : console Sophos ouverte depuis le menu (l'outil en ligne de commande n'agit pas
# sur les détections)
$SophosUi = Join-Path $env:ProgramFiles 'Sophos\Sophos UI\Sophos UI.exe'
function Add-AvScanMenu($V, [string]$Main, [int]$Threats = 0, [int]$Active = 0, $It = $null) {
    $g = $V.Parent
    # 2.0.1 : un produit par ligne, noms alignés les uns sous les autres (avant : lignes calées à droite, noms décalés)
    $V.Uid = 'block'; $V.TextAlignment = 'Left'; $V.HorizontalAlignment = 'Right'
    $cm = [Windows.Controls.ContextMenu]::new()
    $eng = $(if ($Main -eq 'defender') { 'Defender' } elseif ($Main -match '(?i)^other:.*sophos' -and (Test-Path -LiteralPath $SophosCli)) { 'Sophos' } else { '' })
    $name = $(if ($eng -eq 'Defender') { 'Microsoft Defender' } elseif ($eng -eq 'Sophos') { 'Sophos' } else { $Main -replace '^other:', '' })
    if ($eng) {
        $busy = Test-JobPending 'AvScan'
        if ($busy) { $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $(if ($BgJobs.ContainsKey('AvScan')) { "Analyse $($Sync.AvScanLabel) $($Sync.AvScanName) en cours" } else { 'Analyse en file d''attente' }); $mi.IsEnabled = $false; [void]$cm.Items.Add($mi) }
        foreach ($o in @(@('Quick', 'Analyse rapide'), @('Full', 'Analyse complète'))) {
            $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = "$($o[1]) ($name)"; $mi.Tag = @{ Eng = $eng; Type = $o[0]; Name = $name }; $mi.IsEnabled = -not $busy
            $mi.Add_Click({ param($s, $e) Start-AvScan $s.Tag.Eng $s.Tag.Type $s.Tag.Name }); [void]$cm.Items.Add($mi)
        }
        $mi = [Windows.Controls.MenuItem]::new()
        if ($eng -eq 'Defender') { $mi.Header = 'Menaces détectées...'; $mi.Add_Click({ Show-AvThreat }) }
        else { $mi.Header = 'Ouvrir la console Sophos'; $mi.Add_Click({ Open-SophosConsole }) }
        [void]$cm.Items.Add([Windows.Controls.Separator]::new()); [void]$cm.Items.Add($mi)
        $g.ToolTip = "Antivirus principal : $name"
    } else {
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $(if ($Main -match '(?i)sophos') { "Analyse impossible : $SophosCli introuvable" } else { "Analyse à lancer depuis la console de $name" }); $mi.IsEnabled = $false; [void]$cm.Items.Add($mi)
        $g.ToolTip = "Antivirus principal : $name"
    }
    if ($It) { Add-IgnoreMenuItem $cm $It }
    # 2.0 : bouton « Analyser » au bout de la tuile, centré sur ses 2 lignes (avant : sous le libellé), ouvre le menu des analyses
    if ($eng -eq 'Defender' -and $Threats -gt 0) {
        $col = Add-AutoColumn $g
        $tb = New-Button ('Menaces ({0})' -f $Threats) $(if ($Active) { 'WarnBtn' } else { 'ActionBtn' }); $tb.Margin = New-Thickness 10 0 0 0; $tb.VerticalAlignment = 'Center'
        $tb.ToolTip = $(if ($Active) { '{0} {1} : choisir quoi faire' -f $Active, (Get-Plural $Active 'menace active' 'menaces actives') } else { 'Historique des menaces détectées par Microsoft Defender et ce qu''il en a fait' })
        $tb.Add_Click({ Show-AvThreat })
        [Windows.Controls.Grid]::SetColumn($tb, $col); [Windows.Controls.Grid]::SetRowSpan($tb, 2); [void]$g.Children.Add($tb)
    }
    $col = Add-AutoColumn $g
    $b = New-Button ('Analyser  ' + [char]0x25BE); $b.MinWidth = 96; $b.Margin = New-Thickness 10 0 0 0; $b.VerticalAlignment = 'Center'
    $b.ContextMenu = $cm; $b.ToolTip = $(if ($eng) { "Lancer une analyse $name" } else { $g.ToolTip })
    $b.Add_Click({ param($s, $e) $s.ContextMenu.PlacementTarget = $s; $s.ContextMenu.Placement = 'Bottom'; $s.ContextMenu.IsOpen = $true })
    [Windows.Controls.Grid]::SetColumn($b, $col); [Windows.Controls.Grid]::SetRowSpan($b, 2); [void]$g.Children.Add($b)
}
function Open-SophosConsole {
    try {
        if (Test-Path -LiteralPath $SophosUi) { Start-Process -FilePath $SophosUi } else { Start-Process 'https://central.sophos.com' }
    } catch { Write-UiLog "Sophos : ouverture de la console impossible - $($_.Exception.Message)" 'ERROR'; Show-Info "Ouverture de la console Sophos impossible.`n`n$($_.Exception.Message)" 'Error' }
}
function Start-AvScan([string]$Engine, [string]$Type, [string]$Name) {
    if (Test-JobPending 'AvScan') { Show-Toast 'Analyse déjà en cours ou en file d''attente' $false; return }
    $lbl = $(if ($Type -eq 'Full') { 'complète' } else { 'rapide' })
    if ($Type -eq 'Full' -and -not (Confirm-Action "Lancer une analyse complète $Name ?`n`nTous les fichiers du poste sont analysés : de plusieurs dizaines de minutes à plusieurs heures, disque et processeur fortement sollicités pendant l'analyse.")) { return }
    [void](Request-Run @{ Kind = 'Job'; Key = 'AvScan'; Ids = @('AvScan'); Go = 'Start-AvScanJob'; Arg = @{ Engine = $Engine; Type = $Type; Name = $Name; Label = $lbl }; Label = "Analyse $lbl $Name" })
}
function Start-AvScanJob($A) {
    $lbl = $A.Label; $Name = $A.Name
    $Sync.AvScan = @{ Engine = $A.Engine; Type = $A.Type; Cli = $SophosCli }
    $Sync.AvScanLabel = $lbl; $Sync.AvScanName = $Name; $Sync.AvScanResult = $null; $Sync.AvScanStart = [DateTime]::Now
    Write-UiLog "$Name : analyse $lbl lancée." 'APP'
    Start-BgJob 'AvScan' $AvScanScript
    Start-AvActivity
}
$AvScanScript = @'
$a = $Sync.AvScan; $r = @{ Ok = $false; Msg = ''; Threats = @(); Warn = '' }
try {
    $t0 = [DateTime]::Now
    if ($a.Engine -eq 'Defender') {
        Start-MpScan -ScanType $(if ($a.Type -eq 'Full') { 'FullScan' } else { 'QuickScan' }) -ErrorAction Stop
        $r.Threats = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -ge $t0.AddMinutes(-1) } | ForEach-Object {
            $id = $_.ThreatID; $n = "$((Get-MpThreat -ThreatID $id -ErrorAction SilentlyContinue).ThreatName)"
            '{0}{1}' -f $(if ($n) { $n } else { "menace $id" }), $(if ($_.Resources) { ' : ' + (@($_.Resources)[0] -replace '^file:_', '') } else { '' }) })
        $r.Ok = $true
    } else {
        $out = & $a.Cli scan --system $(if ($a.Type -eq 'Full') { '--full' } else { '--quick' }) --noui --json 2>&1 | Out-String
        $rc = $LASTEXITCODE
        if ($rc -in 1, 2) { throw ('SophosInterceptXCLI : code {0} ({1}) - {2}' -f $rc, $(if ($rc -eq 1) { 'erreur de commande' } else { 'erreur au démarrage de l''outil' }), $out.Trim()) }
        # résumé JSON d'une analyse système : { type, summary } ; détail des détections dans la console Sophos / Sophos Central
        $sum = ''
        try { $j = $out.Substring($out.IndexOf('{')) | ConvertFrom-Json; $sum = (@($j.summary.PSObject.Properties | ForEach-Object { '{0} : {1}' -f $_.Name, (ConvertTo-Json -Compress -InputObject $_.Value) })) -join ', ' } catch { $sum = $out.Trim() }
        if ($rc -eq 3) { $r.Threats = @('Au moins une menace détectée par Sophos - ' + $sum) }
        elseif ($rc -ge 4) { $r.Warn = "analyse terminée, certains fichiers non analysés (code $rc : " + @{ 4 = 'erreur d''analyse'; 5 = 'fichiers chiffrés'; 6 = 'formats non pris en charge'; 7 = 'fichiers inaccessibles' }[[int]$rc] + ')' }
        $r.Summary = $sum
        $r.Ok = $true
    }
} catch { $r.Msg = $_.Exception.Message }
$Sync.AvScanResult = $r
'@
$BgJobDone['AvScan'] = {
    $r = $Sync.AvScanResult; $lbl = $Sync.AvScanLabel; $nm = $Sync.AvScanName
    $dur = [DateTime]::Now - $Sync.AvScanStart
    Remove-BgActivity 'AvScan'
    if ($Sync.AvCancel) {
        $Sync.AvCancel = $false
        Write-UiLog ('{0} : analyse {1} interrompue après {2:hh\:mm\:ss}.' -f $nm, $lbl, $dur) 'WARN'; Add-SessionEvent 'Sécurité' "Analyse $lbl $nm" 'interrompue' 'warn'
        Start-DiagCollector; return
    }
    $where = $(if ($nm -eq 'Sophos') { 'console Sophos Endpoint sur le poste ou Sophos Central' } else { 'Sécurité Windows > Protection contre les virus et menaces > Historique de protection' })
    if ($r -and $r.Ok) {
        $n = @($r.Threats).Count
        if ($r.Summary) { Write-UiLog "$nm : résumé de l'analyse - $($r.Summary)" 'APP' }
        if ($n) {
            Write-UiLog ('{0} : analyse {1} terminée ({2:hh\:mm\:ss}), au moins une menace détectée.' -f $nm, $lbl, $dur) 'WARN'
            # 2.0 b32 : Defender, fenêtre des menaces pour choisir quoi faire (avant : liste à lire, traitement dans Sécurité
            # Windows) ; Sophos : console Sophos proposée
            if ($nm -ne 'Sophos') { Invoke-OutOfTick { Show-AvThreat } }
            else {
                Invoke-OutOfTick { param($a) if ((Show-Dialog $a.T 'Warn' @(@{ T = 'Fermer'; V = $false; C = $true }, @{ T = 'Ouvrir la console Sophos'; V = $true; S = 'PrimaryBtn'; D = $true }) $a.L) -eq $true) { Open-SophosConsole } } @{ T = "Analyse $lbl ${nm} : au moins une menace détectée.`n`nTraitement et détail : $where."; L = @($r.Threats) }
            }
        } else {
            Write-UiLog ('{0} : analyse {1} terminée ({2:hh\:mm\:ss}), aucune menace détectée{3}.' -f $nm, $lbl, $dur, $(if ($r.Warn) { " - $($r.Warn)" } else { '' })) $(if ($r.Warn) { 'WARN' } else { 'OK' })
            Show-RunToast "Analyse $lbl $nm" 'aucune menace détectée'
            Send-AppNotification "Analyse $lbl terminée" "${nm} : aucune menace détectée." 'Info' $dur
        }
        Add-SessionEvent 'Sécurité' "Analyse $lbl $nm" $(if ($n) { 'au moins une menace détectée' } else { 'aucune menace' }) $(if ($n) { 'warn' } else { 'ok' })
    } else {
        $m = $(if ($r) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog "${nm} : analyse $lbl en échec - $m" 'ERROR'
        Invoke-OutOfTick { param($a) [void](Show-Dialog $a.T 'Error') } @{ T = "Analyse $lbl ${nm} : échec.`n`n$m" }
    }
    Start-DiagCollector
}
