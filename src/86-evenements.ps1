# position et taille mémorisées de la fenêtre principale (sinon taille par défaut, ramenée à la zone de travail)
$script:MainRestored = Restore-WindowPlacement 'Principale' $Window
Add-WindowAnim $Window -NoClose
$Window.Add_Loaded({
    $a = [System.Windows.SystemParameters]::WorkArea
    if (-not $script:MainRestored -and ($Window.Height -gt $a.Height -or $Window.Width -gt $a.Width)) {
        $Window.Width  = [math]::Min($Window.Width, $a.Width)
        $Window.Height = [math]::Min($Window.Height, $a.Height)
        $Window.Left = $a.Left + ($a.Width - $Window.Width) / 2
        $Window.Top  = $a.Top + ($a.Height - $Window.Height) / 2
    }
    Update-Responsive
})

foreach ($p in $PageNames) {
    $Ui["Nav$p"].Add_Click({ param($s, $e) Show-Page ($s.Name -replace '^Nav', '') })
}

$Ui.ThemeBtn.Add_Click({ if ($Sync.CurPage -eq 'Settings') { Show-Page $Sync.LastPage } else { Show-Page 'Settings' } })
$Ui.MinBtn.Add_Click({ $Window.WindowState = 'Minimized' })
$Ui.MaxBtn.Add_Click({ $Window.WindowState = $(if ($Window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
$Ui.CloseBtn.Add_Click({ $Window.Close() })

function Confirm-Repair([string]$Verb, [string[]]$Tools) {
    $live = @($Tools | Where-Object { $_ -ne 'disque' })
    $fix  = $Verb -eq 'la réparation'
    if (-not $live.Count) {
        if ($fix) { return Confirm-Action "Programmer l'analyse du disque au prochain démarrage du poste ?" } else { return $true }
    }
    $msg = "Lancer $Verb : $($live -join ', ') ?`n`nAttention : la durée dépend du poste (état du système, type de disque) ; le poste reste utilisable mais peut être ralenti."
    if ($fix -and $Tools -contains 'disque') { $msg += "`n`nLe disque sera vérifié au prochain démarrage du PC." }
    Confirm-Action $msg
}
$Ui.RepairScanBtn.Add_Click({
    $ids = @(); $tools = @()
    if ($RepDism.IsChecked) { $ids += 'DismScan';  $tools += 'image de Windows' }
    if ($RepSfc.IsChecked)  { $ids += 'SfcVerify'; $tools += 'fichiers de Windows' }
    if ($RepChk.IsChecked)  { $ids += 'ChkState';  $tools += 'disque' }
    if (-not $ids) { return }
    if (-not (Confirm-Repair "l'analyse" $tools)) { return }
    [void](Request-Run @{ Kind = 'Worker'; Ids = $ids; Params = @{}; Repair = @{ Mode = 'Analyse'; Tools = ($tools -join ', ') }; Label = 'Analyse : ' + ($tools -join ', ') })
})
$Ui.RepairFixBtn.Add_Click({
    $ids = @(); $tools = @()
    if ($RepDism.IsChecked) { $ids += 'DismRestore'; $tools += 'image de Windows' }
    if ($RepSfc.IsChecked)  { $ids += 'Sfc';         $tools += 'fichiers de Windows' }
    if ($RepChk.IsChecked)  { $ids += 'ChkBoot';     $tools += 'disque' }
    if (-not $ids) { return }
    if (-not (Confirm-Repair 'la réparation' $tools)) { return }
    [void](Request-Run @{ Kind = 'Worker'; Ids = $ids; Params = @{}; Repair = @{ Mode = 'Réparation'; Tools = ($tools -join ', ') }; Label = 'Réparation : ' + ($tools -join ', ') })
})

$Ui.RunBtn.Add_Click({
    $staged = @(Get-StagedRow)
    $sel = @(Get-CleanSelection)
    if ($staged.Count -eq 0 -and $sel.Count -eq 0) { return }
    $lines = @()
    $tw = @($staged | Where-Object { $_.Tweak })
    $st = @($staged | Where-Object { $_.Entry })
    if ($tw.Count) {
        $lines += "Réglages ($($tw.Count)) :"
        $lines += $tw | ForEach-Object { '   - {0} : {1}' -f $_.Tweak.Label, (Format-TweakValue $_.Tweak $_.Staged) }
        $lines += ''
    }
    if ($st.Count) {
        $lines += "Applications au démarrage ($($st.Count)) :"
        $lines += $st | ForEach-Object { '   - {0} : {1}' -f $_.Entry.Name, $(if ($_.Staged) { 'activer' } else { 'désactiver' }) }
        $lines += ''
    }
    if ($sel.Count) {
        $lines += "Nettoyage ($($sel.Count)) :"
        $lines += $sel | ForEach-Object { '   - {0} / {1}{2}' -f $CleanUI[$_].Group, $CleanUI[$_].Item.Label, $(if ($Sync.CleanSizes.ContainsKey($_)) { '  (' + (Format-SizeUi $Sync.CleanSizes[$_]) + ')' } else { '' }) }
        $lines += ''
    }
    $risky = @()
    if ($sel -contains 'WindowsOld')  { $risky += '- Suppression de Windows.old (retour à la version précédente impossible)' }
    if ($sel -contains 'Recycle')     { $risky += '- Vidage des corbeilles de tous les utilisateurs' }
    if ($sel -contains 'RestorePoints') { $risky += '- Suppression des anciens points de restauration (le plus récent est conservé)' }
    # réglage désactivé qui efface des données de l'utilisateur (Recall : captures enregistrées)
    foreach ($x in @(Get-TweakDataLossLine @($tw | ForEach-Object { @{ R = $_; V = $_.Staged } }))) { $risky += '- ' + $x }
    if ($risky.Count) { $lines += 'Attention, actions sans retour arrière :'; $lines += $risky; $lines += '' }
    $nb = $tw.Count + $st.Count + $sel.Count
    $q = $(
        if ($nb -lt 2){ 'Appliquer la modification suivante ?' }
        else { 'Appliquer les modifications suivantes ?' }
    )
    if (-not (Confirm-Action ($q + "`n`n" + ($lines -join "`n")))) { return }
    if ($tw.Count) {
        Save-TweakSnapshot 'Avant application' @($tw | ForEach-Object { '{0} : {1} > {2}' -f $_.Tweak.Label, (Format-TweakValue $_.Tweak $_.Current), (Format-TweakValue $_.Tweak $_.Staged) })
    }
    Invoke-TweakBatch @($tw | ForEach-Object { @{ R = $_; V = $_.Staged } })
    foreach ($r in $st) { Invoke-StartupChange $r }
    if ($staged.Count) { Write-UiLog ('{0} {1}.' -f $staged.Count, (Get-Plural $staged.Count 'changement appliqué' 'changements appliqués')) 'OK' }
    Update-ApplyButton
    if ($sel.Count) { [void](Request-Run @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = $sel }; Label = 'Nettoyage' }) }
})
function Confirm-RecentReport([string]$Btn, [string]$What) {
    $path = "$($Ui[$Btn].Tag)"
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $true }
    $age = [DateTime]::Now - (Get-Item -LiteralPath $path).LastWriteTime
    if ($age.TotalDays -ge 7) { return $true }
    $quand = if ($age.TotalHours -lt 1) { 'il y a moins d''une heure' } elseif ($age.TotalDays -lt 1) { 'il y a {0:N0} h' -f [math]::Floor($age.TotalHours) } else {
        $d = [math]::Floor($age.TotalDays)
        'il y a {0:N0} {1}' -f $d, (Get-Plural $d 'jour' 'jours')
    }
    $r = Show-Dialog ('Un {0} a déjà été généré {1} ({2:dd/MM/yyyy HH:mm}).' -f $What, $quand, (Get-Item -LiteralPath $path).LastWriteTime) 'Question' @(
        @{ T = 'Fermer'; V = 'Cancel'; C = $true }, @{ T = 'Ouvrir le rapport existant'; V = 'No' }, @{ T = 'Générer un nouveau rapport'; V = 'Yes'; S = 'PrimaryBtn'; D = $true })
    if ("$r" -eq 'No') { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $path) }
    "$r" -eq 'Yes'
}
$Ui.SmartBtn.Add_Click({ if (Confirm-RecentReport 'SmartOpenBtn' 'rapport SMART') { Request-Task 'Smart' } })
# poste fixe : pas de rapport de batterie ni de batterie dans le titre de la carte. Capot présent = portable, décidé tout
# de suite ; sinon décision à l'arrivée de la détection d'arrière-plan (type de châssis), sans requête WMI au premier plan
function Update-BatteryCard {
    if ($script:BatteryCardDone) { return }
    $pc = Get-PowerCapability
    if (-not ($pc -and $pc.Lid) -and $null -eq (Get-NeedPre 'LaptopCim') -and -not $Sync.InfoBaseDone) { return }
    $script:BatteryCardDone = $true
    if (-not (Test-IsLaptop)) { $Ui.BatteryBtn.Parent.Parent.Parent.Visibility = 'Collapsed'; $Window.FindName('DiskCardTitle').Text = 'Disques' }
}
Update-BatteryCard
# réglages de l'entreprise (stratégies de groupe) : carte affichée seulement sur un PC membre d'un domaine, une fois la
# détection d'arrière-plan arrivée (aucune requête au premier plan)
function Update-DomainCard {
    if ($script:DomainCardDone -or -not $Sync.InfoSlow -or -not $Sync.InfoSlow.ContainsKey('InDomain')) { return }
    $script:DomainCardDone = $true
    if ($Sync.InfoSlow.InDomain -and "$($Ui.GpForceCard.Visibility)" -ne 'Visible') { $Ui.GpForceCard.Visibility = 'Visible'; $SearchUI.Dirty = $true }
}
$Ui.BatteryBtn.Add_Click({ if (Confirm-RecentReport 'BatteryOpenBtn' 'rapport de batterie') { Request-Task 'Battery' } })
$Ui.SmartOpenBtn.Add_Click({ if ($Ui.SmartOpenBtn.Tag) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $Ui.SmartOpenBtn.Tag) } })
$Ui.BatteryOpenBtn.Add_Click({ if ($Ui.BatteryOpenBtn.Tag) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $Ui.BatteryOpenBtn.Tag) } })
$Ui.OptimizeBtn.Add_Click({ Request-Task 'Optimize' })
$Ui.WuResetBtn.Add_Click({ Start-WuRepair })
$Ui.NetCheckBtn.Add_Click({ Request-Task 'NetCheck' })
$Ui.GpForceBtn.Add_Click({
    if (Confirm-Action "Réappliquer les réglages imposés par l'entreprise ?`n`nPeut prendre plusieurs minutes. Si un réglage demande une déconnexion ou un redémarrage, l'application répond non : à faire ensuite manuellement.") {
        Request-Task 'GpForce'
    }
})
$Ui.AadResetBtn.Add_Click({
    if (Confirm-Action "Réinitialiser la connexion Microsoft 365 de $UserName ?`n`nOutlook, Teams et les applications Office sont fermés (enregistrer le travail avant). La connexion enregistrée sur le PC est effacée : il faudra se reconnecter au compte professionnel à la prochaine ouverture d'Outlook ou de Teams. Les courriels, fichiers et paramètres ne sont pas touchés.") {
        Request-Task 'AadReset'
    }
})
$Ui.StoreResetBtn.Add_Click({
    if (Confirm-Action "Réparer le Microsoft Store de $UserName ?`n`nLe Store est fermé s'il est ouvert et ses fichiers temporaires sont supprimés. Les applications installées et le compte Microsoft ne sont pas affectés.") {
        Request-Task 'StoreReset'
    }
})
$Ui.GpuResetBtn.Add_Click({
    if (Confirm-Action "Redémarrer le pilote graphique ?`n`nL'écran s'éteint quelques secondes. Les jeux, applications 3D et visioconférences en cours peuvent se fermer : enregistrer le travail au préalable.") {
        Request-Task 'GpuReset'
    }
})
$Ui.NetResetBtn.Add_Click({
    if (Confirm-Action "Réparer la connexion ?`n`nLa connexion de Windows est remise à neuf. Les réseaux Wi-Fi enregistrés sont gardés.`n`nUn redémarrage du PC sera nécessaire. Certains VPN ou antivirus peuvent devoir être réinstallés ensuite.") {
        Request-Task 'NetReset'
    }
})
$Ui.SpoolResetBtn.Add_Click({
    if (Confirm-Action "Débloquer l'impression ?`n`nTous les documents en attente sont supprimés, puis le service d'impression est redémarré.") {
        Request-Task 'SpoolReset'
    }
})
$Ui.TimeSyncBtn.Add_Click({
        if (Confirm-Action "Remettre le PC à l'heure ?`n`nHeure prise sur le serveur de l'entreprise, sinon sur Internet.`n`nL'horloge est corrigée immédiatement.") {
            Request-Task 'TimeSync'
        }
    })
$Ui.CleanRescan.Add_Click({ Start-CleanScan })
# ---------- Raccourcis clavier : Ctrl+1 à Ctrl+9 = onglets, F5 = actualiser la page affichée, Ctrl+Entrée = appliquer la sélection
# (Ctrl+F : recherche globale, Ctrl+molette / Ctrl+ / Ctrl- (pavé numérique) / Ctrl+0 : taille de l'interface, définis ailleurs)
# retour visuel dans tous les cas (avant : rien d'affiché, trace dans le fichier journal seulement, et aucune réaction sur
# les pages sans actualisation)
# « Page actualisée » dit à la vraie fin des lectures lancées par F5 ($PageRefresh, suivi par le minuteur : Watch-PageRefresh)
$PageRefresh = @{ Page = ''; Start = $null }
function Test-PageRefreshBusy([string]$Page) {
    [bool]$(switch ($Page) {
        'Info'  { $Sync.DiagRunning -or $Sync.PrnRequest -or $Sync.DiskRequest -or $BgJobs.ContainsKey('InfoPrn') -or $BgJobs.ContainsKey('InfoDisk') }
        'Maint' { -not $Sync.CleanScanDone }
        'Svc'   { $SvcUI.Reading -or $TskUI.Reading }
        'Apps'  { $Sync.WgRunning -or $BgJobs.ContainsKey('Soft') }
    })
}
# lecture plus longue que 5 min ou page quittée : suivi abandonné sans message
function Watch-PageRefresh {
    $p = $PageRefresh.Page; if (-not $p) { return }
    if ($Sync.CurPage -ne $p -or ([DateTime]::Now - $PageRefresh.Start).TotalMinutes -ge 5) { $PageRefresh.Page = ''; return }
    if (Test-PageRefreshBusy $p) { return }
    $PageRefresh.Page = ''; Show-Toast 'Page actualisée'
}
function Invoke-PageRefresh {
    $done = $true
    if ($PageRefresh.Page -and $PageRefresh.Page -eq $Sync.CurPage) { Show-Toast 'Actualisation déjà en cours'; return }
    switch ($Sync.CurPage) {
        # collecteur d'informations déjà en boucle : relectures demandées par drapeaux (imprimantes, disques)
        'Info'  {
            try { Update-InfoFast -Force } catch { Write-Ignored 'Accueil' $_ }
            Start-DiagCollector
            $Sync.PrnRequest = $true
            $Sync.DiskRequest = $true
            Write-FileLog 'Accueil actualisé (F5).' 'APP'
        }
        'Maint' { Start-CleanScan; Write-FileLog 'Tailles du nettoyage recalculées (F5).' 'APP' }
        'Perf'  { if ($Lazy.Done) { Update-StartupList; Update-PendingBar; Write-FileLog 'Applications au démarrage relues (F5).' 'APP' } else { $done = $false } }
        # applications préinstallées : carte de l'onglet Applications (avant : relues par F5 dans Personnalisation, où rien
        # de visible ne changeait, et « Rien à actualiser » dans Applications)
        'Svc'   { if ($SvcUI.Mode -eq 'Tsk') { Start-TskRead } else { Start-SvcRead } }
        # Mes applications / Mettre à jour : liste des logiciels relue (désinstallation faite hors de l'application...)
        'Apps'  { if ($AppsUI.Mode -in 'Mine', 'Upd' -and -not $Sync.WgRunning -and -not $BgJobs.ContainsKey('Soft')) { Start-SoftSearch -ListOnly } else { $done = $false } }
        'Log'   { [void](Update-LogStatistic) }
        default { $done = $false }
    }
    if ($done -and (Test-PageRefreshBusy "$($Sync.CurPage)")) { $PageRefresh.Page = "$($Sync.CurPage)"; $PageRefresh.Start = [DateTime]::Now; Show-Toast 'Actualisation en cours...'; return }
    Show-Toast $(if ($done) { 'Page actualisée' } else { 'Rien à actualiser sur cette page pour l''instant' }) $done
}
$Window.Add_PreviewKeyDown({
    param($s, $e)
    $ctrl = [bool]([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)
    $k = "$($e.Key)"
    # Ctrl+1 à Ctrl+9 : 9 premiers onglets, pavé numérique compris pour rester uniforme. Ctrl+0 reste au zoom de
    # l'interface ($ZoomKeys, appelé avant ce gestionnaire, sans Ctrl+6 depuis la 1.21.40). Onglet absent de la barre (masqué
    # dans les Paramètres, ou mode Simple) : sans effet
    if ($ctrl -and $k -match '^(D|NumPad)([1-9])$') { $ix = [int]$Matches[2] - 1; if ($ix -lt $PageNames.Count -and (Test-NavShown $PageNames[$ix] $OvUI.Mode)) { Show-Page $PageNames[$ix] }; $e.Handled = $true; return }
    if ($k -eq 'F5' -and -not $ctrl) { Invoke-PageRefresh; $e.Handled = $true; return }
    if ($ctrl -and $k -eq 'Return' -and $Ui.RunBtn.IsVisible -and $Ui.RunBtn.IsEnabled) {
        $Ui.RunBtn.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)); $e.Handled = $true
    }
})
$Ui.RunBtn.ToolTip = 'Appliquer la sélection (Ctrl+Entrée)'
# Même habitude dans toutes les fenêtres (2.0) : Échap dans un champ de recherche efface la recherche (avant : seulement
# dans le Journal et les Paramètres). Champ de recherche = nommé *Find* ou info-bulle « Rechercher... » ; recherche de
# l'en-tête exclue (sa propre touche Échap ferme aussi la liste des résultats)
function Test-SearchField($Box) {
    $Box -is [Windows.Controls.TextBox] -and -not $Box.IsReadOnly -and -not $Box.AcceptsReturn -and $Box.Name -ne 'GlobalSearch' -and
        ($Box.Name -match 'Find' -or "$($Box.ToolTip)" -like 'Rechercher*')
}
[Windows.EventManager]::RegisterClassHandler([Windows.Controls.TextBox], [Windows.UIElement]::PreviewKeyDownEvent, [Windows.Input.KeyEventHandler]{
    param($s, $e)
    if ("$($e.Key)" -eq 'Escape' -and $s.Text -and (Test-SearchField $s)) { $s.Text = ''; $e.Handled = $true }
})
