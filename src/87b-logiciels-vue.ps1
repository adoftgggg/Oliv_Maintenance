# Logiciels : vue « Mes applications / Mettre à jour » (liste, sélection, lignes, états, historique)
$SoftOrphanTip = 'Logiciel absent du poste : entrée de désinstallation restée dans le registre (clic droit > Retirer l''entrée)'
function Initialize-SoftView {
    $w = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new([xml]$SoftXaml))
    foreach ($n in 'FBloat', 'Stop', 'Go', 'Head', 'FUpd', 'FAll', 'FExcl', 'FHist', 'H0', 'H1', 'H2', 'H3', 'FindBox', 'SumBox', 'SumTot', 'SumWg', 'SumMs', 'SumNo', 'PWg', 'PMs', 'PNo', 'Find', 'FindHint', 'Scroll', 'List', 'Hint', 'Empty', 'HintIcon', 'HintLink', 'Prog', 'HistClear', 'Run', 'Status') {
        $SoftUI[$n] = $w.FindName($n)
    }
    Register-IdleBar $SoftUI.Prog
    $SoftUI.Win = $w
    # contenu déplacé dans l'onglet Applications (marges de la page)
    $root = $w.Content; $w.Content = $null; $root.Margin = New-Thickness 0 0 0 0
    [void]$Ui.AppsUpdHost.Children.Add($root)
    # en-tête aligné sur les lignes : marge droite = largeur réelle de la barre de défilement (style de l'application) + marges des lignes
    $SoftUI.Head = $w.FindName('Head')
    $SoftUI.Scroll.Add_SizeChanged({
        $sb = [math]::Max([double]0, $SoftUI.Scroll.ActualWidth - $SoftUI.Scroll.ViewportWidth)
        $SoftUI.Head.Margin = New-Thickness 13 8 (10 + $sb) 6
    })
    $SoftUI.Scroll.Add_ScrollChanged({
        $sb = [math]::Max([double]0, $SoftUI.Scroll.ActualWidth - $SoftUI.Scroll.ViewportWidth)
        $SoftUI.Head.Margin = New-Thickness 13 8 (10 + $sb) 6
    })
    foreach ($f in @(@{ B = $SoftUI.FUpd; K = 'Upd' }, @{ B = $SoftUI.FAll; K = 'All' }, @{ B = $SoftUI.FExcl; K = 'Excl' }, @{ B = $SoftUI.FHist; K = 'Hist' })) {
        $f.B.DataContext = $f.K; $f.B.Add_Click({ param($s, $e) $SoftUI.Filter = $s.DataContext; Update-SoftView })
    }
    # recherche : vue recalculée 200 ms après la dernière frappe (pas à chaque caractère)
    $SoftUI.FindTimer = [Windows.Threading.DispatcherTimer]::new(); $SoftUI.FindTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $SoftUI.FindTimer.Add_Tick({ $SoftUI.FindTimer.Stop(); Update-SoftView })
    $SoftUI.Find.Add_TextChanged({
        $SoftUI.FindHint.Visibility = $(if ($SoftUI.Find.Text) { 'Collapsed' } else { 'Visible' })
        $SoftUI.FindTimer.Stop()
        $SoftUI.FindTimer.Start()
    })
    $SoftUI.Find.Add_GotKeyboardFocus({ $SoftUI.FindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush') })
    $SoftUI.Find.Add_LostKeyboardFocus({ $SoftUI.FindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') })
    $SoftUI.FindBox.Add_MouseLeftButtonDown({ [void]$SoftUI.Find.Focus() })
    $root.Add_PreviewMouseLeftButtonDown($ClearTextFocus)
    $SoftUI.Go.Add_Click({ Start-SoftSearch })
    $SoftUI.FBloat.Add_Click({ $SoftUI.BloatOnly = -not $SoftUI.BloatOnly; Update-SoftView })
    # pastilles de l'encart : filtre par gestionnaire (appui et relâchement sur la même pastille), nouveau clic : sans filtre
    foreach ($pb in $SoftUI.PWg, $SoftUI.PMs, $SoftUI.PNo) {
        $pb.Add_MouseEnter({ param($s, $e)
            if ($SoftUI.Filter -eq 'All' -and $SoftUI.SrcFilter -ne "$($s.Tag)") { $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') }
        })
        $pb.Add_MouseLeave({ param($s, $e) if ($SoftUI.SrcFilter -ne "$($s.Tag)") { $s.Background = [Windows.Media.Brushes]::Transparent } })
        $pb.Add_MouseLeftButtonDown({ param($s, $e) $SoftUI.PPress = $s })
        $pb.Add_MouseLeftButtonUp({ param($s, $e) if ($SoftUI.Filter -ne 'All' -or -not [object]::ReferenceEquals($SoftUI.PPress, $s)) { return }; $SoftUI.PPress = $null
            $SoftUI.SrcFilter = $(if ($SoftUI.SrcFilter -eq "$($s.Tag)") { $null } else { "$($s.Tag)" }); Update-SoftView })
    }
    $SoftUI.HintLink.Add_Click({ param($s, $e)
        switch ("$($s.Tag)") { 'q' { $SoftUI.Find.Text = '' } 'src' {
            $SoftUI.SrcFilter = $null
            Update-SoftView
        } 'search' { if ($SoftUI.Filter -eq 'All') { Start-SoftSearch -ListOnly } else { Start-SoftSearch } } default { Set-AppsMode 'Mine' } }
    })
    $SoftUI.Stop.Add_Click({ Stop-SoftSearch })
    $SoftUI.HistClear.Add_Click({ Clear-SoftHistory })
    # un seul bouton de mise à jour : sélection si des lignes sont en surbrillance, sinon toutes les mises à jour non exclues
    # (Mes applications : actions sur chaque ligne et clic droit, pas de bouton en bas)
    $SoftUI.Run.Add_Click({ Invoke-SoftUpgrade @(Get-SoftRunTarget) })
    # clic hors d'une ligne (zone vide de la liste, en-têtes, bas de fenêtre) : sélection vidée ;
    # boutons, barre de défilement et champ de filtre ignorés (le bouton Mettre à jour agit sur la sélection)
    $root.Add_PreviewMouseLeftButtonDown({
        param($s, $e)
        if (-not $SoftUI.SelSet -or -not $SoftUI.SelSet.Count) { return }
        $el = $e.OriginalSource
        while ($el) {
            if ($el -is [Windows.Controls.Primitives.ButtonBase] -or $el -is [Windows.Controls.Primitives.ScrollBar] -or $el -is [Windows.Controls.TextBox]) {
                return
            }
            $par = $(if ($el -is [Windows.Media.Visual] -or $el -is [Windows.Media.Media3D.Visual3D]) { [Windows.Media.VisualTreeHelper]::GetParent($el) } else { [Windows.LogicalTreeHelper]::GetParent($el) })
            if ($par -eq $SoftUI.List) { return }
            $el = $par
        }
        $SoftUI.SelSet.Clear(); Update-SoftSelection
    })
    # Ctrl+A : tout sélectionner dans la vue ; Échap : vider la sélection
    $root.Add_PreviewKeyDown({
        param($s, $e)
        if ($SoftUI.Find.IsKeyboardFocusWithin) { return }
        if ($e.Key -eq 'A' -and ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)) {
            foreach ($k in $SoftUI.Order) { [void]$SoftUI.SelSet.Add($k) }
            Update-SoftSelection
            $e.Handled = $true
        }
        elseif ($e.Key -eq 'Escape') { $SoftUI.SelSet.Clear(); Update-SoftSelection; $e.Handled = $true }
    })
    # vue dessinée par Set-SoftScope, appelé juste après par Set-AppsMode (avant : une vue complète de plus ici)
}
# sélection multiple (lignes en surbrillance) : ensemble de clés, ordre d'affichage pour Maj+clic
# nom court pour les boutons et titres : sans numéro de version ni architecture (« Microsoft Visual C++ v14 Redistributable (x86) »
# -> « Microsoft Visual C++ Redistributable »)
function Get-SoftShortName([string]$N) {
    $t = $N -replace '\((x64|x86|amd64|arm64|64[- ]?bits?|32[- ]?bits?)[^)]*\)', '' -replace '\b(x64|x86|amd64|arm64|64[- ]?bits?|32[- ]?bits?)\b', ''
    # retirés : « v14 », numéros à points (23.01, 14.40.33810), nombres de 3 chiffres et plus et plages d'années (401, 2015-2022)
    $t = $t -replace '\s+v\d+([._]\d+)*\b', '' -replace '\s+-?\s*\d+([._]\d+)+\S*', '' -replace '\s+\d{3,}(-\d{3,})?\b', ''
    $t = $t -replace '\s+\(\s*\)', '' -replace '\s{2,}', ' ' -replace '[\s\-_,]+$', ''
    $(if ($t.Trim()) { $t.Trim() } else { $N })
}
# cibles du bouton : lignes sélectionnées ayant une mise à jour (version inconnue seulement si choisie seule), sinon toutes les non exclues
# Applications : « Mes applications » (liste complète, sans onglets de filtre) ou « Mettre à jour » (mises à jour,
# exclus, historique ; dernier onglet conservé). Sélection vidée au changement.
function Set-SoftScope([string]$Mode) {
    if ($Mode -eq 'Mine') { if ($SoftUI.Filter -ne 'All') { $SoftUI.UpdFilter = $SoftUI.Filter }; $SoftUI.Filter = 'All' }
    elseif ($SoftUI.Filter -eq 'All') { $SoftUI.Filter = $(if ($SoftUI.UpdFilter) { $SoftUI.UpdFilter } else { 'Upd' }); $SoftUI.SrcFilter = $null }
    $v = $(if ($Mode -eq 'Mine') { 'Collapsed' } else { 'Visible' })
    foreach ($b in $SoftUI.FUpd, $SoftUI.FExcl, $SoftUI.FHist) { $b.Visibility = $v }
    # Mes applications : affichage du dernier inventaire, aucune recherche (simple lecture s'il n'y en a pas) ;
    # Mettre à jour : recherche complète à la 1re ouverture de la session
    if (-not $Sync.WgRunning -and -not (Test-SoftUpgrading)) {
        # résultat déjà connu (recherche de fond du lancement, inventaire enregistré) de moins de 12 h : affiché tel quel, sans
        # nouvelle recherche (bouton Rechercher pour relancer) ; recherche seulement s'il n'y a rien ou trop ancien
        if ($Mode -eq 'Upd' -and -not $SoftUI.Searched -and -not $Sync.WgRunning) {
            $r = $Sync.WgResult; $fresh = $false
            if ($r -and -not $r.Error) { try { $fresh = ([DateTime]::Now - [DateTime](Get-SoftSearchStamp $r)).TotalHours -lt 12 } catch { $fresh = $false } }
            if ($fresh) { $SoftUI.Searched = $true } else { Start-SoftSearch -NoView }
        }
        # liste relue au plus toutes les 10 min (les tâches qui installent ou désinstallent la relisent déjà à leur fin)
        elseif ($Mode -eq 'Mine' -and (-not $Sync.WgResult -or -not $SoftUI.ListRead -or ([DateTime]::Now - $SoftUI.ListRead).TotalMinutes -ge 10)) { Start-SoftSearch -ListOnly -NoView }
    }
    if ($SoftUI.SelSet -and $SoftUI.SelSet.Count) { $SoftUI.SelSet.Clear(); Update-SoftSelection }
    Update-SoftView
    Update-SoftStatus
}
function Get-SoftRunTarget {
    $sel = @(Get-SoftSelectedApp)
    if ($sel.Count) { return @($sel | Where-Object { $_.To -and $_.Src -and ($sel.Count -eq 1 -or -not $_.Unknown) }) }
    @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] })
}
function Get-SoftSelectedApp { if (-not $SoftUI.SelSet -or -not $SoftUI.Rows) { return @() }; @($SoftUI.Order | Where-Object { $SoftUI.SelSet.Contains($_) } | Where-Object { $SoftUI.Rows.ContainsKey($_) } | ForEach-Object { $SoftUI.Rows[$_].DataContext }) }
function Select-SoftOnly($Key) { $SoftUI.SelSet.Clear(); if ($Key) { [void]$SoftUI.SelSet.Add($Key) }; $SoftUI.Anchor = $Key; Update-SoftSelection }
function Select-SoftToggle($Key) { if (-not $SoftUI.SelSet.Remove($Key)) { [void]$SoftUI.SelSet.Add($Key) }; $SoftUI.Anchor = $Key; Update-SoftSelection }
function Select-SoftRange($Key) {
    $a = $SoftUI.Order.IndexOf("$($SoftUI.Anchor)"); $b = $SoftUI.Order.IndexOf($Key)
    if ($a -lt 0) { Select-SoftOnly $Key; return }
    $SoftUI.SelSet.Clear()
    foreach ($i in ([math]::Min($a, $b))..([math]::Max($a, $b))) { [void]$SoftUI.SelSet.Add($SoftUI.Order[$i]) }
    Update-SoftSelection
}
# surbrillance d'une ligne (ou carte) selon la sélection
function Set-SoftRowLook($R, [bool]$On) {
    if ($On) {
        $R.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BtnBrush')
        $R.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush')
    }
    # carte (vignettes, grille) : fond et contour de carte remis ; ligne : transparents
    elseif ($R.Uid -eq 'tile') { $R.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); $R.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') }
    else { $R.Background = [Windows.Media.Brushes]::Transparent; $R.BorderBrush = [Windows.Media.Brushes]::Transparent }
}
# sélection : seules les lignes entrées ou sorties de la sélection sont repeintes (ensemble précédent gardé) ; toutes les
# lignes après une nouvelle vue (autre table $SoftUI.Rows) ou à la fin de sa construction ($SoftUI.SelAll)
function Update-SoftSelection {
    if ($SoftUI.Rows) {
        $all = $SoftUI.SelAll -or -not $SoftUI.SelShown -or -not [object]::ReferenceEquals($SoftUI.SelRows, $SoftUI.Rows)
        if ($all) {
            foreach ($k in @($SoftUI.Rows.Keys)) { Set-SoftRowLook $SoftUI.Rows[$k] $SoftUI.SelSet.Contains($k) }
        } else {
            foreach ($k in @($SoftUI.SelShown)) { if (-not $SoftUI.SelSet.Contains($k) -and $SoftUI.Rows.ContainsKey($k)) { Set-SoftRowLook $SoftUI.Rows[$k] $false } }
            foreach ($k in @($SoftUI.SelSet)) { if (-not $SoftUI.SelShown.Contains($k) -and $SoftUI.Rows.ContainsKey($k)) { Set-SoftRowLook $SoftUI.Rows[$k] $true } }
        }
        $SoftUI.SelAll = $false; $SoftUI.SelRows = $SoftUI.Rows
        $SoftUI.SelShown = [Collections.Generic.HashSet[string]]::new([string[]]@($SoftUI.SelSet))
    }
    Update-SoftStatus
}
function Set-SoftExcluded($Apps, [bool]$On) {
    foreach ($a in @($Apps | Where-Object { $_.Src })) {
        $k = Get-SoftKey $a
        if ($On) {
            $SoftExcl[$k] = $true
            # tâche de mise à jour en cours : logiciel retiré de ce qui reste à faire (Invoke-Task_SoftUpgrade)
            if (-not $Sync.SoftSkip) { $Sync.SoftSkip = [hashtable]::Synchronized(@{}) }
            $Sync.SoftSkip["$($a.Id)"] = $true
            Write-UiLog "Logiciel exclu des mises à jour : $($a.Name)."
        } elseif ($SoftExcl.ContainsKey($k)) {
            $SoftExcl.Remove($k)
            if ($Sync.SoftSkip) { $Sync.SoftSkip.Remove("$($a.Id)") }
            Write-UiLog "Logiciel réintégré aux mises à jour : $($a.Name)."
        }
    }
    Save-SoftExcl; Update-SoftView; Update-SoftCard
    $n = @($Apps | Where-Object { $_.Src }).Count
    if ($n) { Show-Toast $(if ($n -eq 1) { $(if ($On) { '{0} exclu des mises à jour' } else { '{0} réintégré aux mises à jour' }) -f @($Apps | Where-Object { $_.Src })[0].Name } else { '{0} logiciels {1}' -f $n, $(if ($On) { 'exclus des mises à jour' } else { 'réintégrés aux mises à jour' }) }) }
}
function Show-SoftMenu($Row) {
    $sel = @(Get-SoftSelectedApp); if (-not $sel.Count) { $sel = @($Row.DataContext) }
    $one = $sel.Count -eq 1; $busy = $Sync.Running -or $Sync.WgRunning
    $up = @($sel | Where-Object { $_.To -and $_.Src -and ($one -or -not $_.Unknown) })
    $exIn = @($sel | Where-Object { $_.Src -and -not $SoftExcl[(Get-SoftKey $_)] })
    $exOut = @($sel | Where-Object { $_.Src -and $SoftExcl[(Get-SoftKey $_)] })
    $m = [Windows.Controls.ContextMenu]::new(); $m.PlacementTarget = $Row
    $add = {
        param([string]$Head, [scriptblock]$Act, $Data, [bool]$On = $true)
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $Head; $mi.IsEnabled = $On; $mi.Tag = $Data
        if ($Act) { $mi.Add_Click($Act) }
        [void]$m.Items.Add($mi)
    }
    # un seul logiciel : Modifier (logiciel classique) ou Options avancées (application du Store) en tête, comme le menu « ... »
    if ($one -and -not $sel[0].Orphan) {
        if ($sel[0].Pfn) { & $add 'Options avancées' { param($s, $e) Show-SoftAdvanced $s.Tag } $sel[0] }
        else { & $add 'Modifier' { param($s, $e) try { Invoke-SoftModify $s.Tag } catch { Write-UiLog "Modifier : $($_.Exception.Message)" 'ERROR' } } $sel[0] }
        [void]$m.Items.Add([Windows.Controls.Separator]::new())
    }
    if ($up.Count) {
        $h = $(if ($one -and $up[0].Unknown) { 'Réinstaller la dernière version' } elseif ($one) { 'Mettre à jour ce logiciel' } else { "Mettre à jour les $($up.Count) logiciels sélectionnés" })
        # mise à jour : mise en file pendant une autre tâche (Request-Run), comme le bouton Installer ; seule la recherche bloque
        & $add $h { param($s, $e) Invoke-SoftUpgrade $s.Tag } $up (-not $Sync.WgRunning)
    }
    # nouveautés de la version proposée (manifeste du dépôt winget), avant de l'installer
    if ($one -and $sel[0].To -and (Test-WingetRepoId "$($sel[0].Id)")) {
        & $add ('Voir les nouveautés de la version {0}' -f $sel[0].To) { param($s, $e) Show-SoftNote $s.Tag } $sel[0] (-not $BgJobs.ContainsKey('SoftNotes'))
    }
    if ($exIn.Count) {
        & $add $(if ($exIn.Count -eq 1) { 'Exclure des mises à jour' } else { "Exclure les $($exIn.Count) logiciels des mises à jour" }) { param($s, $e) Set-SoftExcluded $s.Tag $true } $exIn
    }
    if ($exOut.Count) {
        & $add $(if ($exOut.Count -eq 1) { 'Réintégrer aux mises à jour' } else { "Réintégrer les $($exOut.Count) logiciels aux mises à jour" }) { param($s, $e) Set-SoftExcluded $s.Tag $false } $exOut
    }
    # désinstaller (tout logiciel de l'inventaire) / réinstaller (paquet winget ou application du Store) / retirer une
    # entrée orpheline (logiciel déjà absent du poste)
    $orph = @($sel | Where-Object { $_.Orphan -and $_.RegKey })
    $uni = @($sel | Where-Object { -not $_.Orphan -and (Get-SoftLocalId $_) })
    $rei = @($uni | Where-Object { $_.Src -eq 'winget' -or $_.Pfn })
    if ($m.Items.Count -and ($uni.Count -or $orph.Count)) { [void]$m.Items.Add([Windows.Controls.Separator]::new()) }
    if ($rei.Count) {
        & $add $(if ($rei.Count -eq 1) { 'Réinstaller (désinstaller puis installer la dernière version)' } else { "Réinstaller les $($rei.Count) logiciels" }) { param($s, $e) Invoke-SoftRemove $s.Tag 'reinstall' } $rei (-not $busy)
    }
    if ($uni.Count) {
        & $add $(if ($uni.Count -eq 1) { 'Désinstaller' } else { "Désinstaller les $($uni.Count) logiciels" }) { param($s, $e) Invoke-SoftRemove $s.Tag 'uninstall' } $uni (-not $busy)
    }
    if ($orph.Count) {
        & $add $(if ($orph.Count -eq 1) { 'Retirer l''entrée (reste d''installation)' } else { "Retirer les $($orph.Count) entrées (restes d'installation)" }) { param($s, $e) Remove-SoftOrphan $s.Tag } $orph (-not $busy)
    }
    if ($m.Items.Count) { [void]$m.Items.Add([Windows.Controls.Separator]::new()) }
    # logiciels en échec lors de la dernière mise à jour : détail de l'erreur copiable
    $failed = @($sel | Where-Object { $Sync.SoftRun -and $Sync.SoftRun.Items["$($_.Id)"] -and $Sync.SoftRun.Items["$($_.Id)"].State -eq 'fail' })
    if ($failed.Count) {
        & $add $(if ($failed.Count -eq 1) { 'Copier l''erreur' } else { "Copier les $($failed.Count) erreurs" }) { param($s, $e) [void](Set-ClipText ((@($s.Tag | ForEach-Object { Get-SoftErrorText "$($_.Id)" }) -join "`r`n`r`n")) (Get-CopyDone "$($s.Header)")) } $failed
    }
    & $add 'Copier la version installée' { param($s, $e) [void](Set-ClipText ((@($s.Tag | ForEach-Object { "$($_.From)" }) -join "`r`n")) (Get-CopyDone "$($s.Header)")) } $sel
    & $add $(if ($one) { 'Copier la ligne' } else { 'Copier les lignes' }) { param($s, $e) [void](Set-ClipText ((@($s.Tag | ForEach-Object { Format-SoftAppLine $_ }) -join "`r`n")) (Get-CopyDone "$($s.Header)")) } $sel
    & $add $(if ($one) { 'Copier le nom' } else { 'Copier les noms' }) { param($s, $e) [void](Set-ClipText ((@($s.Tag | ForEach-Object { "$($_.Name)" }) -join "`r`n")) (Get-CopyDone "$($s.Header)")) } $sel
    & $add $(if ($one) { 'Copier l''identifiant' } else { 'Copier les identifiants' }) { param($s, $e) [void](Set-ClipText ((@($s.Tag | Where-Object { $_.Id } | ForEach-Object { "$($_.Id)" }) -join "`r`n")) (Get-CopyDone "$($s.Header)")) } $sel
    $m.IsOpen = $true
}
# codes de retour de winget (APPINSTALLER_CLI_ERROR_*, documentation winget-cli) : signification et conduite à tenir
$WingetErr = @{
    '0x8A150006' = @('SHELLEXEC_INSTALL_FAILED', 'l''installeur du logiciel s''est arrêté en erreur (souvent : logiciel ou composant en cours d''utilisation)')
    '0x8A150101' = @('INSTALL_PACKAGE_IN_USE', 'le logiciel est ouvert : le fermer puis relancer la mise à jour')
    '0x8A150102' = @('INSTALL_INSTALL_IN_PROGRESS', 'une autre installation est déjà en cours : réessayer plus tard')
    '0x8A150103' = @('INSTALL_FILE_IN_USE', 'des fichiers du logiciel sont utilisés : le fermer puis relancer la mise à jour')
    '0x8A150104' = @('INSTALL_MISSING_DEPENDENCY', 'un composant requis par le logiciel est absent du poste')
    '0x8A150105' = @('INSTALL_DISK_FULL', 'espace disque insuffisant')
    '0x8A150106' = @('INSTALL_INSUFFICIENT_MEMORY', 'mémoire insuffisante : fermer des applications puis réessayer')
    '0x8A150107' = @('INSTALL_NO_NETWORK', 'connexion Internet requise')
    '0x8A150108' = @('INSTALL_CONTACT_SUPPORT', 'erreur de l''installeur : voir la sortie ci-dessous ou l''éditeur')
    '0x8A150109' = @('INSTALL_REBOOT_REQUIRED_TO_FINISH', 'redémarrage du poste nécessaire pour terminer l''installation')
    '0x8A15010A' = @('INSTALL_REBOOT_REQUIRED_TO_INSTALL', 'redémarrer le poste puis relancer la mise à jour')
    '0x8A15010B' = @('INSTALL_REBOOT_INITIATED', 'le poste va redémarrer pour terminer l''installation')
    '0x8A15010C' = @('INSTALL_CANCELLED_BY_USER', 'installation annulée')
    '0x8A15010D' = @('INSTALL_ALREADY_INSTALLED', 'une autre version du logiciel est déjà installée')
    '0x8A15010E' = @('INSTALL_DOWNGRADE', 'une version plus récente est déjà installée')
    '0x8A150114' = @('INSTALL_UPGRADE_NOT_SUPPORTED', 'mise à jour possible seulement depuis le logiciel lui-même (choix de son éditeur)')
    '0x8A15000F' = @('SOURCE_DATA_MISSING', 'catalogue de winget absent ou abîmé : relancer la recherche des logiciels')
    '0x8A15002B' = @('UPDATE_NOT_APPLICABLE', 'aucune mise à jour applicable selon winget')
    '0x8A150011' = @('INSTALLER_HASH_MISMATCH', 'le fichier téléchargé ne correspond pas au catalogue (hachage) : réessayer plus tard')
    '0x8A150014' = @('NO_APPLICATIONS_FOUND', 'paquet introuvable dans le catalogue winget')
    '0x8A150056' = @('INSTALLER_PROHIBITS_ELEVATION', 'l''installeur refuse de s''exécuter en administrateur')
    '0x8A150061' = @('PACKAGE_ALREADY_INSTALLED', 'au moins une version du paquet est déjà installée')
}
function Format-WingetCode($Code) { $c = [int64]$Code; if ($c -lt 0) { $c += 4294967296 }; '0x{0:X8}' -f $c }
# texte d'erreur complet (clic droit > Copier l'erreur) depuis un enregistrement : Name, Id, From, To, Date, Code, Out, User, Computer
function Format-SoftError($R) {
    $c = Format-WingetCode $R.Code; $m = $WingetErr[$c]
    $d = try { '{0:dd/MM/yyyy HH:mm}' -f [DateTime]$R.Date } catch { "$($R.Date)" }
    $l = @(
        ('{0} ({1})' -f $R.Name, $R.Id),
        ('Mise à jour {0} > {1} : échec le {2} (winget, poste {3}{4})' -f $R.From, $R.To, $d, $(if ($R.Computer) { $R.Computer } else { $env:COMPUTERNAME }), $(if ($R.User) { ", utilisateur $($R.User)" } else { '' })),
        ('Code de retour : {0}{1}' -f $c, $(if ($m) { " (APPINSTALLER_CLI_ERROR_$($m[0])) - $($m[1])" } elseif ([int64]$R.Code -gt 0 -and [int64]$R.Code -lt 65536) { ' (code de sortie de l''installeur du logiciel)' } else { '' }))
    )
    if (@($R.Out).Count) { $l += 'Sortie de winget :'; $l += @($R.Out | ForEach-Object { '  ' + $_ }) }
    $l -join "`r`n"
}
# erreur de la mise à jour en cours / dernière mise à jour (fenêtre ouverte)
function Get-SoftErrorText([string]$Id) {
    $it = $Sync.SoftRun.Items[$Id]; if (-not $it -or $it.State -ne 'fail') { return '' }
    Format-SoftError @{ Name = $it.Name; Id = $Id; From = $it.From; To = $it.To; Date = $it.End; Code = $it.Code; Out = $it.Out }
}
# ligne copiée : historique « date · logiciel (id) · avant > après · résultat · utilisateur » ; liste « logiciel (id) · versions · source »
function Format-SoftHistLine($H) {
    $d = try { '{0:dd/MM/yyyy HH:mm}' -f [DateTime]$H.Date } catch { "$($H.Date)" }
    '{0}  ·  {1} ({2})  ·  {3} > {4}  ·  {5}{6}' -f $d, $H.Name, $H.Id, $H.From, $H.To, $(if ($H.Ok) { 'mis à jour' } else { 'échec ({0})' -f (Format-WingetCode $H.Code) }), $(if ($H.User) { "  ·  $($H.User)" } else { '' })
}
function Format-SoftAppLine($A) {
    '{0} ({1})  ·  installée {2}{3}  ·  {4}' -f $A.Name, $A.Id, $A.From, $(if ($A.To) { "  ·  disponible $($A.To)" } else { '' }), $A.SrcLabel
}
# purge de l'historique des mises à jour de logiciels (fichier _etat\logiciels-historique.jsonl supprimé après confirmation)
function Clear-SoftHistory {
    if ($Sync.WgRunning -or $Sync.Running) { return }
    $n = @(Get-SoftHistory).Count; if (-not $n) { return }
    $msg = "Vider l'historique des mises à jour ?`n`n{0} {1} définitivement : dates, versions, résultats et détails des erreurs." -f $n, (Get-Plural $n 'entrée supprimée' 'entrées supprimées')
    if ((Show-Dialog $msg 'Warn' @(@{ T = 'Vider'; V = $true; S = 'WarnBtn' }, @{ T = 'Annuler'; V = $false; S = 'PrimaryBtn'; D = $true; C = $true })) -ne $true) {
        return
    }
    try {
        Remove-Item -LiteralPath $SoftHistFile -Force -ErrorAction Stop
        Write-UiLog "Historique des mises à jour de logiciels vidé ($n $(Get-Plural $n 'entrée' 'entrées'))."
    }
    catch {
        Write-UiLog "Historique des logiciels : $($_.Exception.Message)" 'ERROR'
        Show-Info "Impossible de vider l'historique : $($_.Exception.Message)" 'Error'
    }
    Update-SoftView
}
function Show-SoftHistMenu($Row) {
    $h = $Row.DataContext
    $Row.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BtnBrush')
    $Row.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush')
    $m = [Windows.Controls.ContextMenu]::new(); $m.PlacementTarget = $Row; $m.Tag = $Row
    $m.Add_Closed({ param($s, $e)
        $r = $s.Tag
        $r.ClearValue([Windows.Controls.Border]::BackgroundProperty)
        $r.BorderBrush = [Windows.Media.Brushes]::Transparent
    })
    $add = { param([string]$Head, [string]$Text)
        $mi = [Windows.Controls.MenuItem]::new()
        $mi.Header = $Head
        $mi.Tag = $Text
        $mi.Add_Click({ param($s, $e) [void](Set-ClipText ("$($s.Tag)") (Get-CopyDone "$($s.Header)")) })
        [void]$m.Items.Add($mi)
    }
    # retour à la version d'avant une mise à jour réussie (winget install --version)
    if (Test-SoftRollback $h) {
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = 'Revenir à la version {0}' -f $h.From; $mi.Tag = $h; $mi.IsEnabled = -not $Sync.WgRunning
        $mi.Add_Click({ param($s, $e) try { Invoke-SoftRollback $s.Tag } catch { Write-UiLog "Retour à la version précédente : $($_.Exception.Message)" 'ERROR' } })
        [void]$m.Items.Add($mi); [void]$m.Items.Add([Windows.Controls.Separator]::new())
    }
    if (-not $h.Ok) { & $add 'Copier l''erreur' (Format-SoftError $h) }
    # mise à jour réussie : nouvelle version installée ; échec : rien n'a changé, version installée sans objet ici
    if ($h.Ok) { & $add 'Copier la version installée' "$($h.To)" }
    & $add 'Copier la ligne' (Format-SoftHistLine $h)
    [void]$m.Items.Add([Windows.Controls.Separator]::new())
    & $add 'Copier le nom' "$($h.Name)"
    & $add 'Copier l''identifiant' "$($h.Id)"
    $m.IsOpen = $true
}
function Test-SoftUpgrading { [bool]($Sync.Running -and $Sync.Selected -contains 'SoftUpgrade') }
# texte et couleur d'état d'un logiciel pendant / après une mise à jour (colonne SOURCE)
# octets du téléchargement en cours (fichier le plus gros modifié depuis le début de l'étape dans les dossiers temporaires
# de winget : compte administrateur, et compte de l'utilisateur pour les logiciels installés dans son profil) ; relu au plus
# une fois par seconde
# octets déjà téléchargés par winget : taille du fichier en cours (lecture instantanée) ; le parcours des dossiers
# %TEMP%\WinGet, qui repère ce fichier, se fait en arrière-plan toutes les 5 s (avant : sur le fil de l'interface, fenêtre
# figée avec un gros dossier de téléchargement)
$SoftDlScanScript = @'
$q = $Sync.SoftDlReq; $max = [double]0; $file = $null
foreach ($d in @($q.Dirs)) {
    if (-not $d -or -not [IO.Directory]::Exists($d)) { continue }
    try { foreach ($f in [IO.DirectoryInfo]::new($d).EnumerateFiles('*', 'AllDirectories')) { if ($f.LastWriteTime -ge $q.Since -and $f.Length -gt $max) { $max = [double]$f.Length; $file = $f.FullName } } } catch { Write-Ignored 'Dossier de téléchargement de winget' $_ }
}
$Sync.SoftDlRes = @{ Id = $q.Id; File = $file; Size = $max }
'@
function Get-SoftDownloadByte($It) {
    if ($It.DlAt -and ([DateTime]::Now - $It.DlAt).TotalMilliseconds -lt 1000) { return [double]$It.DlBytes }
    $It.DlAt = [DateTime]::Now
    $r = $Sync.SoftDlRes
    if ($r -and "$($r.Id)" -eq "$($It.Name)" -and $r.File) { $It.DlFile = $r.File }
    if ($It.DlFile) { $fi = [IO.FileInfo]::new($It.DlFile); if ($fi.Exists) { $It.DlBytes = [double]$fi.Length } }
    if ((-not $It.DlScan -or ([DateTime]::Now - $It.DlScan).TotalSeconds -ge 5) -and -not $BgJobs.ContainsKey('SoftDl')) {
        $It.DlScan = [DateTime]::Now
        $Sync.SoftDlReq = @{ Id = "$($It.Name)"; Since = $It.PhaseT.AddSeconds(-5); Dirs = @(@("$env:TEMP\WinGet", $(if ($Sync.UserProfile) { "$($Sync.UserProfile)\AppData\Local\Temp\WinGet" })) | Where-Object { $_ } | Select-Object -Unique) }
        Start-BgJob 'SoftDl' $SoftDlScanScript
    }
    [double]$It.DlBytes
}
function Get-SoftItemText($It) {
    switch ("$($It.State)") {
        'wait' { @{ Text = 'en attente'; Brush = 'MutedBrush' } }
        'run'  {
            $ph = $(if ($It.Phase) { "$($It.Phase)" } else { 'préparation' })
            if ($It.PhaseK -ne $ph) { $It.PhaseK = $ph; $It.PhaseT = [DateTime]::Now }
            $el = [DateTime]::Now - $It.PhaseT
            $t = "$ph..."
            if ($ph -eq 'téléchargement') {
                # winget n'affiche pas sa progression quand sa sortie est redirigée : taille du fichier en cours de
                # téléchargement (dossier temporaire de winget) rapportée à la taille de l'installeur (en-tête HTTP)
                $b = Get-SoftDownloadByte $It
                if ($It.Pct -gt 0) { $t = "téléchargement $($It.Pct) %" }
                elseif ($b -gt 0 -and $It.Total -gt 0) { $t = 'téléchargement {0} %  ({1} / {2})' -f [int][math]::Min([double]99, [math]::Floor(100 * $b / $It.Total)), (Format-SizeUi $b), (Format-SizeUi $It.Total) }
                elseif ($b -gt 0) { $t = 'téléchargement  {0}' -f (Format-SizeUi $b) }
            }
            elseif ($ph -eq 'installation') {
                # installeur silencieux : aucune progression publiée, durée écoulée (réelle) pour montrer qu'il travaille
                $t = $(if ($It.Pct -gt 0 -and $It.Pct -lt 100) { "installation $($It.Pct) %" } else { 'installation  {0:m\:ss}' -f $el })
            }
            elseif ($el.TotalSeconds -ge 5) { $t = '{0}  {1:m\:ss}' -f $ph, $el }
            @{ Text = $t; Brush = 'AccentBrush' }
        }
        'ok'   { @{ Text = $(if ($It.Note) { "$($It.Note)" } else { 'mis à jour' }); Brush = $(if ($It.NoteBrush) { "$($It.NoteBrush)" } else { 'OkFgBrush' }) } }
        'pend' { @{ Text = $(if ($It.Note) { "$($It.Note)" } else { 'à rouvrir pour finir' }); Brush = 'WarnFgBrush' } }
        'fail' { @{ Text = 'échec ({0})' -f (Format-WingetCode $It.Code); Brush = 'ErrFgBrush' } }
        'skip' { @{ Text = $(if ($It.Phase -eq 'interrompu') { 'interrompu' } elseif ($It.Phase -eq 'editeur') { 'à mettre à jour depuis le logiciel' } else { 'annulé' }); Brush = 'WarnFgBrush' } }
        default { $null }
    }
}
# ligne d'état : en cours « Mise à jour 3/7 · Google Chrome · téléchargement 42 % · 2 mis à jour » ; après : bilan
function Get-SoftRunSummary([bool]$Running) {
    $r = $Sync.SoftRun; if (-not $r) { return '' }
    $its = @($r.Items.Values)
    $nOk = @($its | Where-Object { $_.State -eq 'ok' }).Count
    $nKo = @($its | Where-Object { $_.State -eq 'fail' }).Count
    $nEd = @($its | Where-Object { $_.State -eq 'skip' -and $_.Phase -eq 'editeur' }).Count; $nSk = @($its | Where-Object { $_.State -eq 'skip' }).Count - $nEd; $nWt = @($its | Where-Object { $_.State -eq 'pend' }).Count
    $tot = @()
    if ($nOk) { $tot += '{0} {1}' -f $nOk, (Get-Plural $nOk 'mis à jour' 'mis à jour') }
    if ($nWt) { $tot += '{0} à rouvrir pour finir' -f $nWt }
    if ($nKo) { $tot += '{0} en échec' -f $nKo }
    if ($nEd) { $tot += '{0} à mettre à jour depuis le logiciel' -f $nEd }
    if ($nSk) { $tot += '{0} {1}' -f $nSk, (Get-Plural $nSk 'annulé' 'annulés') }
    if ($Running) {
        $cur = $r.Items["$($r.Cur)"]
        $t = 'Mise à jour {0}/{1}' -f $r.Index, $r.Count
        if ($cur) { $t += '  ·  {0}  ·  {1}' -f (Get-SoftShortName $cur.Name), (Get-SoftItemText $cur).Text }
        if ($Sync.Cancel) { $t += '  ·  arrêt demandé' }
        if ($tot.Count) { $t += '  ·  ' + ($tot -join ', ') }
        return $t
    }
    'Dernière mise à jour : ' + $(if ($tot.Count) { $tot -join ', ' } else { 'aucun logiciel traité' })
}
# états appliqués aux lignes affichées (sans reconstruire la liste)
# intitulé de la 4e colonne : ÉTAT dès qu'une ligne affichée porte l'état d'une mise à jour (en cours ou dernière), sinon SOURCE
function Get-SoftColTitle([bool]$Hist, [bool]$Shown) { if ($Hist) { 'RÉSULTAT' } elseif ($Shown) { 'ÉTAT' } elseif ($SoftUI.Filter -eq 'All') { '' } else { 'SOURCE' } }
function Update-SoftRunRow {
    if (-not $SoftUI.SrcCells) { return }
    $shown = $false
    if ($Sync.SoftRun) { foreach ($id in @($Sync.SoftRun.Items.Keys)) { if ($SoftUI.SrcCells[$id]) { $shown = $true; break } } }
    if ($SoftUI.H3 -and $SoftUI.Filter -ne 'Hist') { $t = Get-SoftColTitle $false $shown; if ($SoftUI.H3.Text -ne $t) { $SoftUI.H3.Text = $t } }
    if (-not $shown) { return }
    foreach ($id in @($Sync.SoftRun.Items.Keys)) {
        $c = $SoftUI.SrcCells[$id]; if (-not $c) { continue }
        $x = Get-SoftItemText $Sync.SoftRun.Items[$id]; if (-not $x) { continue }
        if ($c.Text -ne $x.Text) {
            # résultat lisible en entier : texte renvoyé à la ligne (« mis à jour (2.45.1 > 2.47.0) ») et infobulle
            $c.Text = $x.Text; $c.TextWrapping = 'Wrap'; $c.TextTrimming = 'None'
            $c.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $x.Brush)
            $c.FontWeight = [Windows.FontWeights]::SemiBold
            $m = $(if ($Sync.SoftRun.Items[$id].State -eq 'fail') { $WingetErr[(Format-WingetCode $Sync.SoftRun.Items[$id].Code)] } else { $null })
            $c.ToolTip = $(if ($m) { "$($m[1])`nClic droit > Copier l'erreur pour le détail" } elseif ($Sync.SoftRun.Items[$id].State -eq 'fail') { "Clic droit > Copier l'erreur pour le détail" } else { $x.Text })
        }
    }
}
function Update-SoftStatus {
    if (-not $SoftUI.Win) { return }
    # simple lecture de la liste en arrière-plan : le bouton Rechercher reste disponible (avant : remplacé par « Annuler »)
    $read = [bool]$Sync.WgListOnly -and -not $SoftUI.SearchAfter
    $run = [bool]$Sync.WgRunning -and -not $Sync.WgCancel -and -not $read
    $mineV = $SoftUI.Filter -eq 'All'
    $SoftUI.Go.Visibility = $(if ($run -or $mineV) { 'Collapsed' } else { 'Visible' }); $SoftUI.Stop.Visibility = $(if ($run -and -not $mineV) { 'Visible' } else { 'Collapsed' })
    $SoftUI.Go.IsEnabled = -not $Sync.WgRunning -or ($read -and -not $Sync.WgCancel)
    $SoftUI.Go.Content = $(if ($SoftUI.Done) { 'Nouvelle recherche' } else { 'Rechercher' })
    $upg = Test-SoftUpgrading
    # mise à jour en cours : avancement et bouton Interrompre du panneau d'exécution global (bas de la fenêtre), pas de doublon ici
    $SoftUI.Prog.Visibility = $(if ($Sync.WgRunning) { 'Visible' } else { 'Collapsed' })
    # mise à jour : avancement réel (logiciels terminés + étape du logiciel en cours), bouton d'arrêt à la place du bouton principal
    $SoftUI.Prog.IsIndeterminate = -not $upg; if ($upg) { $SoftUI.Prog.Value = [math]::Max([double]0, [double]$Sync.TaskPct) }
    $SoftUI.Run.Visibility = $(if ($upg -or $SoftUI.Filter -eq 'Hist') { 'Collapsed' } else { 'Visible' })
    # onglet Historique : bouton de purge à la place du bouton de mise à jour (grisé si l'historique est vide)
    $SoftUI.HistClear.Visibility = $(if ($SoftUI.Filter -eq 'Hist' -and -not $upg) { 'Visible' } else { 'Collapsed' })
    # grisé si l'historique est vide, pendant une recherche ou pendant une tâche (une mise à jour ajoute des entrées)
    $hx = [IO.File]::Exists($SoftHistFile)
    $SoftUI.HistClear.IsEnabled = $hx -and -not $Sync.WgRunning -and -not $Sync.Running
    $SoftUI.HistClear.ToolTip = $(if (-not $hx) { 'Historique vide' } elseif (-not $SoftUI.HistClear.IsEnabled) { 'Indisponible pendant une recherche ou une mise à jour' } else { $null })
    $r = $Sync.WgResult
    # bouton principal : logiciel en surbrillance ; secondaire : toutes les mises à jour non exclues
    # même logique que les cartes de mises à jour : rien de sélectionné = tout, sinon la sélection
    $busy = $Sync.Running -or $Sync.WgRunning
    $sel = @(Get-SoftSelectedApp); $tg = @(Get-SoftRunTarget)
    # rien à installer (aucune mise à jour, ou sélection sans mise à jour) : bouton masqué plutôt que grisé à « (0) »
    if (-not $tg.Count -and $SoftUI.Run.Visibility -eq 'Visible') { $SoftUI.Run.Visibility = 'Collapsed' }
    # même libellé que les cartes de mises à jour de l'Accueil
    $SoftUI.Run.Content = $(if ($sel.Count) { "Installer la sélection ($($tg.Count))" } else { Get-InstallLabel $tg.Count 0 })
    $SoftUI.Run.ToolTip = $(if ($tg.Count) { (@($tg | Select-Object -First 15 | ForEach-Object { Get-SoftShortName $_.Name }) -join "`n") + $(if ($tg.Count -gt 15) { "`n..." } else { '' }) } else { $null })
    # pendant une autre tâche : mise en file d'attente (seule la recherche en cours bloque)
    $SoftUI.Run.IsEnabled = $tg.Count -gt 0 -and -not $Sync.WgRunning
    if (-not $SoftUI.Run.IsEnabled) {
        $SoftUI.Run.ToolTip = $(if ($Sync.WgRunning) { 'Recherche des mises à jour en cours' } else { 'Aucune mise à jour à installer' })
    }
    # Mes applications : actions sur chaque ligne (et clic droit pour la sélection multiple), pas de bouton en bas ; boutons
    # des lignes repris seulement quand l'état d'occupation change (avant : toutes les lignes à chaque clic et chaque seconde
    # de recherche). Ligne créée ou réutilisée : état posé par Set-SoftRowMode
    $bs = '{0}|{1}' -f (Test-SoftActBusy $true), (Test-SoftActBusy $false)
    if ($SoftUI.ActSig -ne $bs) { $SoftUI.ActSig = $bs; foreach ($e in @($SoftUI.RowCache.Values)) { if ($e -and $e.Acts) { Set-SoftActEnabled $e } } }
    if ($SoftUI.Filter -eq 'All') { $SoftUI.Run.Visibility = 'Collapsed' }
    $st = $(if ($Sync.WgRunning) { $(if ($Sync.WgCancel) { 'Arrêt de la recherche...' } elseif ($read) { $(if ($SoftUI.Done) { (Get-SoftRunSummary $false) + '  ·  ' } else { '' }) + 'Actualisation de la liste...' } else { 'Recherche en cours  ·  {0}  ·  {1}' -f (Format-Elapsed ([DateTime]::Now - $Sync.WgStart)), $Sync.WgStatus }) }
        elseif ($upg) { Get-SoftRunSummary $true }
        elseif (-not $r) { 'Aucun inventaire.' }
        elseif ($r.Error) { 'Recherche impossible : ' + (Format-ErrorText "$($r.Error)") }
        else {
            $age = try { Format-Age ([DateTime](Get-SoftSearchStamp $r)) } catch { '' }
            $(if ($Sync.SoftRun) { (Get-SoftRunSummary $false) + '  ·  ' } else { '' }) + ('Dernière recherche : {0}  ·  winget {1}' -f $age, $(if ($r.WingetVer) { $r.WingetVer } else { '?' })) +
                $(if ($r.InvUser) { '  ·  applications du Store : compte administrateur et préinstallées de {0}' -f $r.InvUser } else { '' })
        })
    if ($SoftUI.Status.Text -ne $st) { $SoftUI.Status.Text = $st }
}
# Ligne de la liste des logiciels : construite une fois par inventaire et conservée (filtres, recherche, exclusions ne
# recréent que les lignes qui changent). Signature = inventaire, exclusion, versions, source.
# Mes applications : source non affichée (seul « reste d'installation » est signalé), actions sur la ligne à la place
# application préinstallée par Windows (liste $AppxCatalog : Actualités, Clipchamp, Copilot...) : nom du paquet, sinon $null.
# Dans Mes applications, signalée et désinstallée pour tous les utilisateurs, provisionnement compris (ancienne vue
# « Préinstallées » de l'onglet Applications, fusionnée ici)
$AppxNames = @{}; foreach ($a in $AppxCatalog) { $AppxNames["$($a.N)"] = $a }
# Nom de famille du paquet (Pfn, tiré de l'identifiant MSIX) : identité exacte. Identifiant winget seul (ex.
# Microsoft.PowerAutomateDesktop, aussi porté par la version MSI Win32) : retenu seulement si le paquet Appx de ce nom est
# installé ($Installed = noms relevés par l'inventaire) ; liste inconnue (ancien inventaire enregistré) : comme avant
function Get-SoftAppx($App, $Installed = $Sync.WgResult.Appx) {
    $n = ("$($App.Pfn)" -split '_')[0]; if ($n -and $AppxNames.ContainsKey($n)) { return $AppxNames[$n] }
    foreach ($v in "$($App.Id)", "$($App.LocalId)") {
        # paquets MSIX de l'inventaire : identifiant « MSIX\<nom complet du paquet> » (avant : préfixe gardé, Lecteur
        # multimédia, Mobile connecté, Teams, Outlook... absents du filtre Bloatwares)
        $n = (($v -replace '^(?i)MSIX\\', '') -split '_')[0]
        if ($n -and $AppxNames.ContainsKey($n) -and ($null -eq $Installed -or @($Installed) -contains $n)) { return $AppxNames[$n] }
    }
    $null
}
function Get-SoftSrcText($App) {
    if ($SoftUI.Filter -eq 'All') { return $(if ($App.Orphan) { 'reste d''installation' } else { '' }) }
    if (Test-SoftWait $App) { return 'à rouvrir pour finir' }
    "$($App.SrcLabel)" + $(if ($App.Orphan) { '  ·  reste d''installation' } else { '' })
}
# action indisponible ? Recherche complète des mises à jour en cours : toujours ; autre tâche : seulement pour les actions
# lancées directement (désinstallation winget, Modifier / réparer). Les actions qui passent par la file (Request-Run :
# mise à jour, désinstallation d'une application préinstallée) restent possibles, comme le bouton Installer (avant :
# grisées pendant toute tâche alors que la file les accepte). Une actualisation de la liste en arrière-plan ne bloque rien.
function Test-SoftActBusy([bool]$Queued) {
    $search = [bool]($Sync.WgRunning -and -not $Sync.WgListOnly)
    if ($Queued) { $search } else { $search -or [bool]$Sync.Running }
}
function Set-SoftActEnabled($E) {
    $ax = [bool](Get-SoftAppx $E.Row.DataContext)
    foreach ($b in $E.Acts.Children) { $b.IsEnabled = -not (Test-SoftActBusy ($ax -and $b -eq $E.BRm)) }
}
# colonne 3 selon la vue : Mes applications = 250 px (boutons Modifier / réparer et Désinstaller), sinon 170 px (source / état)
function Set-SoftRowMode($E) {
    $mine = $SoftUI.Filter -eq 'All'
    $E.Grid.ColumnDefinitions[3].Width = [Windows.GridLength]::new($(if ($mine) { 250 } else { 170 }))
    $E.Acts.Visibility = $(if ($mine -and -not $E.Row.DataContext.Orphan) { 'Visible' } else { 'Collapsed' })
    Set-SoftActEnabled $E
    $E.BRm.ToolTip = $(if (-not (Get-SoftLocalId $E.Row.DataContext)) { 'Inconnu de winget : ouvre le désinstalleur du logiciel (Paramètres > Applications)' } else { $null })
}
# Modifier / réparer : commande de modification de l'éditeur (clé de désinstallation : ModifyPath), sinon réparation
# Windows Installer (msiexec /fa), application du Store : Paramètres > Applications installées (Options avancées > Réparer)
# entrée de désinstallation (clé ouverte, nom) ; User = clé du profil (HKCU), modifiable par l'utilisateur sans élévation
function Get-SoftArpKey($App) {
    $id = "$(Get-SoftLocalId $App)"
    $cand = [Collections.Generic.List[object]]::new()
    if ($id -match '^ARP\\(Machine|User)\\(X64|X86)\\(.+)$') {
        # ARP\User : ruche du compte qui exécute l'application, celle que winget (processus élevé) a inventoriée (comme
        # Remove-SoftOrphan) ; avant : ruche de l'utilisateur ciblé, autre compte quand l'administrateur est différent
        $root = $(if ($Matches[1] -eq 'User') { "HKU\$AccSelf\Software" } elseif ($Matches[2] -eq 'X86' -and [Environment]::Is64BitOperatingSystem) { 'HKLM\SOFTWARE\WOW6432Node' } else { 'HKLM\SOFTWARE' })
        $cand.Add(@{ R = $root + '\Microsoft\Windows\CurrentVersion\Uninstall'; N = $Matches[3] })
    }
    foreach ($c in $cand) { $k = Open-RegKey ($c.R + '\' + $c.N); if ($k) { return @{ Key = $k; Name = $c.N; User = ($c.R -like 'HKCU\*' -or $c.R -like 'HKU\*') } } }
    foreach ($root in 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        $k = Open-RegKey $root; if (-not $k) { continue }
        try {
            foreach ($n in $k.GetSubKeyNames()) {
                $sk = $k.OpenSubKey($n); if (-not $sk) { continue }
                if ("$($sk.GetValue('DisplayName'))" -eq "$($App.Name)") { return @{ Key = $sk; Name = $n; User = $root.StartsWith('HKCU') } }
                $sk.Close()
            }
        } finally { $k.Close() }
    }
    $null
}
function Split-SoftCommand([string]$Cmd) {
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    if ($c -match '^"([^"]+)"\s*(.*)$') { return @($Matches[1], $Matches[2]) }
    if ($c -match '^(.+?\.exe)\s*(.*)$') { return @($Matches[1], $Matches[2]) }
    @($c, '')
}
function Invoke-SoftModify($App) {
    $nm = Get-SoftShortName "$($App.Name)"
    # maintenance de l'éditeur ou Paramètres, qui proposent aussi « Supprimer » : ligne retirée si le logiciel disparaît
    try { Watch-SoftRemoval @(@{ Id = "$($App.Id)"; Name = "$($App.Name)" }) 30 } catch { Write-Ignored 'Suivi des désinstallations' $_ }
    if ($App.Pfn) {
        Start-Process 'ms-settings:appsfeatures'
        Show-Info "$nm est une application du Microsoft Store : dans Paramètres > Applications installées, menu ... de $nm > Options avancées > Réparer (ou Réinitialiser)."
        return
    }
    $a = Get-SoftArpKey $App
    if (-not $a) { Start-Process 'ms-settings:appsfeatures'; Show-Info "Entrée de désinstallation de $nm introuvable : modification depuis Paramètres > Applications installées."; return }
    try {
        $mp = "$($a.Key.GetValue('ModifyPath'))".Trim(); $msi = [int]('0' + $a.Key.GetValue('WindowsInstaller')) -eq 1
        $noMod = [int]('0' + $a.Key.GetValue('NoModify')) -eq 1; $noRep = [int]('0' + $a.Key.GetValue('NoRepair')) -eq 1
        $guid = $(if ($a.Name -match '^\{[0-9A-Fa-f\-]{36}\}$') { $a.Name } else { $null })
    } finally { $a.Key.Close() }
    try {
        if ($msi -and $guid -and ($mp -match '(?i)msiexec' -or -not $mp)) {
            # MSI : interface de maintenance de l'éditeur (Modifier / Réparer / Supprimer), réparation directe si l'éditeur la masque
            $arg = $(if ($noMod -and -not $noRep) { "/fa $guid" } else { "/i $guid" })
            Start-Process "$env:windir\System32\msiexec.exe" $arg
            Write-UiLog ('{0} : {1} (msiexec {2}).' -f $nm, $(if ($arg -like '/fa*') { 'réparation lancée' } else { 'maintenance lancée' }), $arg) 'INFO'
        }
        elseif ($mp -and -not $noMod -and $a.User) {
            # commande lue dans le profil (HKCU) : écrite sans élévation, jamais lancée par l'application (administrateur) ;
            # modification depuis Paramètres, sous le compte de l'utilisateur
            Start-Process 'ms-settings:appsfeatures'
            Write-UiLog "$nm : modification depuis Paramètres > Applications installées (programme installé dans le profil, non lancé en administrateur)." 'INFO'
            Show-Info "$nm est installé dans le profil de l'utilisateur : sa modification se fait depuis Paramètres > Applications installées, menu ... de $nm > Modifier (l'application ne lance pas en administrateur un programme déclaré par le profil)."
        }
        elseif ($mp -and -not $noMod -and -not (Test-SoftExeTrusted (Split-SoftCommand $mp)[0])) {
            # programme de modification remplaçable sans élévation (dans le profil, dossier modifiable par les utilisateurs) :
            # jamais lancé en administrateur, modification depuis Paramètres sous le compte de l'utilisateur
            Start-Process 'ms-settings:appsfeatures'
            Write-UiLog "$nm : programme de modification dans un dossier modifiable sans droits d'administrateur, non lancé ; modification depuis Paramètres > Applications installées." 'WARN'
        }
        elseif ($mp -and -not $noMod) {
            $x = Split-SoftCommand $mp
            if ($x[1]) { Start-Process $x[0] $x[1] } else { Start-Process $x[0] }
            Write-UiLog "$nm : modification lancée ($mp)." 'INFO'
        }
        else { Show-Info "$nm ne propose ni modification ni réparation : pour repartir d'une installation propre, utiliser Réinstaller (clic droit sur la ligne)." }
    } catch { Write-UiLog "$nm : modification impossible : $($_.Exception.Message)" 'ERROR'; Show-Info "Modification de $nm impossible : $($_.Exception.Message)" }
}
# Programme déclaré par une entrée de désinstallation, lancé en administrateur : seulement s'il ne peut pas être remplacé
# sans élévation. Refusé : hors d'un lecteur local, dans le profil, ou fichier (ou dossier qui le contient, ou un dossier
# parent) modifiable par les utilisateurs ordinaires (Tout le monde, Utilisateurs authentifiés, Utilisateurs, Interactif,
# Utilisateurs du domaine, compte de la session) ou leur appartenant. Droits « hériter seulement » ignorés (C:\ donne aux
# utilisateurs le droit de créer des dossiers, pas de remplacer Program Files). Droits illisibles : refusé.
function Test-SoftExeTrusted([string]$Exe) {
    try {
        if (-not $Exe -or $Exe -notmatch '^[A-Za-z]:\\' -or -not [IO.File]::Exists($Exe)) { return $false }
        $full = [IO.Path]::GetFullPath($Exe)
        if (Test-SoftDirInProfile $full) { return $false }
        $bad = { param($s) $s -in 'S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-4', 'S-1-5-32-547', 'S-1-2-0' -or $s -match '^S-1-5-21-.+-513$' -or ($UserSid -and $s -eq $UserSid) }
        $chk = { param($Sec, [int64]$Mask)
            if (& $bad $Sec.GetOwner([Security.Principal.SecurityIdentifier]).Value) { return $false }
            foreach ($r in $Sec.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
                if ($r.AccessControlType -ne 'Allow' -or ($r.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) { continue }
                if ((& $bad $r.IdentityReference.Value) -and ([int64][int]$r.FileSystemRights -band $Mask)) { return $false }
            }
            $true
        }
        # fichier : toute écriture ; dossier du programme : ajout de fichiers aussi (DLL placée à côté de l'exe) ; dossiers
        # parents : suppression, renommage, droits, propriétaire
        if (-not (& $chk ([IO.File]::GetAccessControl($full)) 0x500D0156)) { return $false }
        $d = [IO.Path]::GetDirectoryName($full); $first = $true
        while ($d) {
            if (-not (& $chk ([IO.Directory]::GetAccessControl($d)) $(if ($first) { 0x500D0156 } else { 0x100D0040 }))) { return $false }
            $first = $false; $d = [IO.Path]::GetDirectoryName($d)
        }
        $true
    } catch { Write-Ignored 'Programme de modification (droits)' $_; $false }
}
# Désinstaller : winget si le logiciel lui est connu, sinon page Applications installées de Windows
function Invoke-SoftRowRemove($App) {
    $ax = Get-SoftAppx $App
    if ($ax) {
        $msg = "Désinstaller {0} pour tous les utilisateurs ?`n`nApplication préinstallée par Windows : retirée aussi du provisionnement (pas de retour pour les nouveaux comptes). Réinstallation possible depuis le Microsoft Store ou winget.{1}" -f $ax.L, $(if ($ax.C) { "`n`nApplication souvent utilisée (assistance, messagerie, jeux) : ne la supprimer que si elle ne sert pas." } else { '' })
        if (-not (Confirm-Action $msg)) { return }
        [void](Request-Run @{ Kind = 'Worker'; Ids = @('AppxRemove'); Params = @{ Appx = @("$($ax.N)") }; Label = "Désinstallation de $($ax.L)" })
        return
    }
    if (Get-SoftLocalId $App) { Invoke-SoftRemove @($App) 'uninstall'; return }
    Start-Process 'ms-settings:appsfeatures'
    # désinstallation faite dans Paramètres : ligne retirée dès que l'entrée disparaît (suivie 30 min)
    try { Watch-SoftRemoval @(@{ Id = "$($App.Id)"; Name = "$($App.Name)" }) 30 } catch { Write-Ignored 'Suivi des désinstallations' $_ }
    Show-Info ('{0} est inconnu de winget : désinstallation depuis Paramètres > Applications installées.' -f (Get-SoftShortName "$($App.Name)"))
}
# écart de version : major si le premier numéro change (1.x -> 2.x), minor sinon, '' si illisible
function Get-SoftBump([string]$From, [string]$To) {
    $a = [regex]::Match($From, '\d+'); $b = [regex]::Match($To, '\d+')
    if (-not $a.Success -or -not $b.Success) { return '' }
    $(if ([long]$a.Value -ne [long]$b.Value) { 'major' } else { 'minor' })
}
function Get-SoftRowEntry($App, [bool]$Avail) {
    $k = Get-SoftKey $App; $ex = [bool]$SoftExcl[$k]
    # liste détaillée (Mes applications, affichage Liste) : logo, version · éditeur · date, taille
    $rich = $SoftUI.Filter -eq 'All' -and $SoftUI.View -eq 'List'; $meta = Get-SoftMeta $App
    # détails compris (logo, taille, date, éditeur) : seules les lignes dont les détails ont changé sont reconstruites à
    # l'arrivée de la tâche SoftMeta
    $sig = '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}|{9}' -f $App.Name, $ex, $App.From, $App.To, $App.SrcLabel, $App.Unknown, $App.Orphan, $App.Id, ('{0}{1}' -f $rich, $Avail), $(if ($meta) { '{0}|{1}|{2}|{3}' -f $meta.Icon, $meta.Size, $meta.Date, $meta.Pub } else { '' })
    $e = $SoftUI.RowCache[$k]
    if ($e -and $e.Sig -eq $sig) {
        # réutilisation : colonne DISPONIBLE selon l'onglet, cellule SOURCE / ÉTAT remise à l'état de l'inventaire
        $e.Grid.ColumnDefinitions[2].Width = [Windows.GridLength]::new($(if ($Avail) { 150 } else { 0 }))
        $c4 = $e.C4
        $c4.Text = Get-SoftSrcText $App
        $c4.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($App.Orphan) { 'WarnFgBrush' } else { 'MutedBrush' }))
        $c4.FontWeight = [Windows.FontWeights]::Normal
        # infobulle d'une entrée orpheline gardée (avant : effacée dès le 2e affichage de la ligne)
        $c4.ToolTip = $(if ($App.Match) { "Rattaché par le nom au paquet winget $($App.Id)" } elseif ($App.Orphan) { $SoftOrphanTip } else { $null })
        # données de la ligne remplacées par celles de l'inventaire actualisé (actions, double clic, menu)
        $e.Row.DataContext = $App; foreach ($b in $e.Acts.Children) { $b.DataContext = $App }
        Set-SoftRowMode $e
        return $e
    }
    $k = Get-SoftKey $App; $ex = [bool]$SoftExcl[$k]; $hasUp = [bool]($App.To -and $App.Src)
    $row = [Windows.Controls.Border]::new()
    $row.CornerRadius = [Windows.CornerRadius]::new(4)
    $row.Padding = New-Thickness 6 5 6 5
    $row.Margin = New-Thickness 0 0 0 1
    $row.BorderThickness = New-Thickness 3 0 0 0; $row.BorderBrush = [Windows.Media.Brushes]::Transparent
    $row.Background = [Windows.Media.Brushes]::Transparent; $row.Cursor = [Windows.Input.Cursors]::Hand; $row.DataContext = $App; $row.Tag = $k
    $g = [Windows.Controls.Grid]::new()
    foreach ($wd in 0, 150, $(if ($Avail) { 150 } else { -1 }), 170, 80) {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        if ($wd -gt 0) { $cd.Width = [Windows.GridLength]::new($wd) } elseif ($wd -lt 0) { $cd.Width = [Windows.GridLength]::new(0) }
        [void]$g.ColumnDefinitions.Add($cd)
    }
    $nm = [Windows.Controls.StackPanel]::new()
    $t1 = New-Text "$($App.Name)"; $t1.TextWrapping = 'NoWrap'; $t1.TextTrimming = 'CharacterEllipsis'; $t1.ToolTip = "$($App.Name)"
    # application préinstallée par Windows : étiquette sur la ligne du nom (la colonne de droite porte les boutons)
    $ax = Get-SoftAppx $App
    if ($ax) {
        $hp = [Windows.Controls.StackPanel]::new(); $hp.Orientation = 'Horizontal'
        [void]$hp.Children.Add($t1)
        $tg = New-Text $(if ($ax.C) { 'préinstallée par Windows  ·  à conserver si utilisée' } else { 'préinstallée par Windows' }); $tg.FontSize = 11; $tg.Margin = New-Thickness 10 1 0 0; $tg.VerticalAlignment = 'Center'
        $tg.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush')
        [void]$hp.Children.Add($tg); [void]$nm.Children.Add($hp)
    } else { [void]$nm.Children.Add($t1) }
    if ($rich) {
        $t2 = New-Text (Get-SoftDetailText $App) 'Muted'; $t2.FontSize = 11; $t2.TextWrapping = 'NoWrap'; $t2.TextTrimming = 'CharacterEllipsis'; $t2.ToolTip = "$($App.Id)"
        [void]$nm.Children.Add($t2)
        $dk = [Windows.Controls.DockPanel]::new()
        $lg = Get-SoftLogo $App 28; $lg.Margin = New-Thickness 2 0 12 0; [Windows.Controls.DockPanel]::SetDock($lg, 'Left'); [void]$dk.Children.Add($lg)
        $szt = New-Text $(if ($meta) { Format-SoftSize ([long]$meta.Size) } else { '' }) 'Muted'; $szt.VerticalAlignment = 'Center'; $szt.Margin = New-Thickness 10 0 10 0; [Windows.Controls.DockPanel]::SetDock($szt, 'Right'); [void]$dk.Children.Add($szt)
        $nm.VerticalAlignment = 'Center'; [void]$dk.Children.Add($nm)
        $nm = $dk
    }
    elseif ($Avail -and $hasUp) {
        # 2.0 b18 : onglet Mettre à jour : logo de l'application devant le nom (comme Mes applications)
        if ($App.Id -and $App.Id -ne $App.Name) { $t2 = New-Text "$($App.Id)" 'Muted'; $t2.FontSize = 11; $t2.TextWrapping = 'NoWrap'; $t2.TextTrimming = 'CharacterEllipsis'; [void]$nm.Children.Add($t2) }
        $dk = [Windows.Controls.DockPanel]::new()
        $lg = Get-SoftLogo $App 24; $lg.Margin = New-Thickness 2 0 10 0; [Windows.Controls.DockPanel]::SetDock($lg, 'Left'); [void]$dk.Children.Add($lg)
        $nm.VerticalAlignment = 'Center'; [void]$dk.Children.Add($nm); $nm = $dk
    }
    elseif ($App.Id -and $App.Id -ne $App.Name) {
        $t2 = New-Text "$($App.Id)" 'Muted'
        $t2.FontSize = 11
        $t2.TextWrapping = 'NoWrap'
        $t2.TextTrimming = 'CharacterEllipsis'
        [void]$nm.Children.Add($t2)
    }
    $c2 = New-Text "$($App.From)"; [Windows.Controls.Grid]::SetColumn($c2, 1)
    # 2.0 b18 : « -> 1.3.0 », et « majeure » quand le premier numéro change (nouveautés, parfois licence ou réglages revus)
    $c3 = New-Text ''; [Windows.Controls.Grid]::SetColumn($c3, 2)
    if ($hasUp) {
        $ar = [Windows.Documents.Run]::new([string][char]0x2192 + ' '); $ar.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush'); [void]$c3.Inlines.Add($ar)
        [void]$c3.Inlines.Add([Windows.Documents.Run]::new("$($App.To)"))
        if ((Get-SoftBump "$($App.From)" "$($App.To)") -eq 'major') {
            $mj = [Windows.Documents.Run]::new('  majeure'); $mj.FontSize = 11; $mj.FontWeight = [Windows.FontWeights]::Normal; $mj.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush'); [void]$c3.Inlines.Add($mj)
            $c3.ToolTip = 'Nouvelle version majeure : nouveautés, parfois réglages ou licence revus'
        }
    }
    # mise à jour du Store sans numéro dans le catalogue public : libellé court, explication en info-bulle
    if ("$($App.To)" -eq 'non publiée') { $c3.ToolTip = 'Le Microsoft Store propose une mise à jour pour ce poste mais ne publie pas son numéro de version (catalogue public). Version réelle affichée après installation.' }
    if ($hasUp -and -not $App.Unknown) {
        $c3.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($ex) { 'MutedBrush' } else { 'WarnFgBrush' }))
        $c3.FontWeight = [Windows.FontWeights]::SemiBold
    }
    elseif ($App.Unknown) {
        $c3.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush')
        $c3.ToolTip = 'Version installée non détectable : mise à jour possible à la demande (réinstallation de la dernière version)'
    }
    $c4 = New-Text (Get-SoftSrcText $App) 'Muted'; [Windows.Controls.Grid]::SetColumn($c4, 3); $SoftUI.SrcCells["$($App.Id)"] = $c4
    if ($App.Orphan) { $c4.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush'); $c4.ToolTip = $SoftOrphanTip }
    if ($App.Match) { $c4.ToolTip = "Rattaché par le nom au paquet winget $($App.Id)" }
    $c5 = New-Text $(if ($ex) { 'exclu' } else { '' }) 'Muted'; [Windows.Controls.Grid]::SetColumn($c5, 4)
    # 2.0 b18 : bouton « Mettre à jour » sur la ligne (avant : double clic ou menu seulement)
    $bUp = $null
    if ($Avail -and $hasUp -and -not $ex) {
        $bUp = [Windows.Controls.Button]::new(); $bUp.Style = $Window.FindResource('IconBtn'); $bUp.Content = [string][char]0xE896; $bUp.Width = 32; $bUp.HorizontalAlignment = 'Right'
        $bUp.ToolTip = 'Mettre à jour cette application'; $bUp.DataContext = $App; [Windows.Controls.Grid]::SetColumn($bUp, 4)
        $bUp.Add_Click({ param($s, $e) $e.Handled = $true; try { Invoke-SoftUpgrade @($s.DataContext) } catch { Write-UiLog "Mise à jour : $($_.Exception.Message)" 'ERROR' } })
    }
    foreach ($x in $c2, $c3, $c4, $c5) { $x.VerticalAlignment = 'Center'; $x.TextWrapping = 'NoWrap'; $x.TextTrimming = 'CharacterEllipsis' }
    # actions de la ligne (Mes applications) : clic sur un bouton sans changer la sélection
    $acts = [Windows.Controls.StackPanel]::new(); $acts.Orientation = 'Horizontal'; $acts.HorizontalAlignment = 'Right'; $acts.VerticalAlignment = 'Center'
    $bMod = New-Button 'Modifier / réparer'; $bRm = New-Button 'Désinstaller' 'WarnBtn'
    foreach ($x in $bMod, $bRm) { $x.MinWidth = 0; $x.Height = 26; $x.Padding = New-Thickness 8 0 8 0; $x.Margin = New-Thickness 4 0 0 0; $x.DataContext = $App; [void]$acts.Children.Add($x) }
    $bMod.Add_Click({ param($s, $e) $e.Handled = $true; try { Invoke-SoftModify $s.DataContext } catch { Write-UiLog "Modifier / réparer : $($_.Exception.Message)" 'ERROR' } })
    $bRm.Add_Click({ param($s, $e) $e.Handled = $true; try { Invoke-SoftRowRemove $s.DataContext } catch { Write-UiLog "Désinstaller : $($_.Exception.Message)" 'ERROR' } })
    # liste détaillée : menu « ... » comme Paramètres (Modifier ou Options avancées, Désinstaller) à la place des 2 boutons
    if ($rich) { $bMod.Visibility = 'Collapsed'; $bRm.Visibility = 'Collapsed'; [void]$acts.Children.Add((New-SoftDotsButton $row $true)) }
    $cc = [Windows.Controls.Grid]::new(); [void]$cc.Children.Add($c4); [void]$cc.Children.Add($acts); [Windows.Controls.Grid]::SetColumn($cc, 3)
    foreach ($x in $nm, $c2, $c3, $cc, $c5) { [void]$g.Children.Add($x) }
    if ($bUp) { [void]$g.Children.Add($bUp) }
    if ($ex) { $g.Opacity = 0.6 }
    $row.Child = $g
    # survol, sélection maintenue (surbrillance), double clic = mettre à jour, clic droit = menu
    $row.Add_MouseEnter({ param($s, $e)
        if (-not $SoftUI.SelSet.Contains($s.Tag)) { $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') }
    })
    $row.Add_MouseLeave({ param($s, $e) if (-not $SoftUI.SelSet.Contains($s.Tag)) { $s.Background = [Windows.Media.Brushes]::Transparent } })
    # clic : sélection seule ; Ctrl+clic : ajout / retrait ; Maj+clic : plage depuis la dernière ligne cliquée ; double clic : mise à jour
    $row.Add_MouseLeftButtonDown({
        param($s, $e)
        $mod = [Windows.Input.Keyboard]::Modifiers
        if ($mod -band [Windows.Input.ModifierKeys]::Shift) { Select-SoftRange $s.Tag }
        elseif ($mod -band [Windows.Input.ModifierKeys]::Control) { Select-SoftToggle $s.Tag }
        else { Select-SoftOnly $s.Tag }
        if ($e.ClickCount -eq 2) { $App = $s.DataContext; if ($App.To -and $App.Src) { Invoke-SoftUpgrade @($App) } }
    })
    $row.Add_MouseRightButtonUp({ param($s, $e)
        if (-not $SoftUI.SelSet.Contains($s.Tag)) { Select-SoftOnly $s.Tag }
        Show-SoftMenu $s
        $e.Handled = $true
    })
    $e = @{ Row = $row; Grid = $g; C4 = $c4; Sig = $sig; Key = $k; Acts = $acts; BRm = $bRm }
    Set-SoftRowMode $e
    $SoftUI.RowCache[$k] = $e
    $e
}
# ajout de lignes à la liste (au plus $Max, et au plus $Ms millisecondes si $Ms > 0 : au moins une ligne), depuis la file
# de la vue courante
function Add-SoftRow($Todo, [bool]$Avail, [int]$Max, [int]$Ms = 0) {
    $n = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
    $tiles = $SoftUI.Filter -eq 'All' -and $SoftUI.View -in 'Tiles', 'Table' -and $SoftUI.TileHost; $big = $SoftUI.View -eq 'Tiles'
    while ($Todo.Count -and $n -lt $Max -and ($Ms -le 0 -or $n -eq 0 -or $sw.ElapsedMilliseconds -lt $Ms)) {
        $a = $Todo.Dequeue(); if ($SoftUI.Rows.ContainsKey((Get-SoftKey $a))) { continue }
        $e = $(if ($tiles) { New-SoftTile $a $big } else { Get-SoftRowEntry $a $Avail })
        if ($tiles) { [void]$SoftUI.TileHost.Children.Add($e.Row) } else { [void]$SoftUI.List.Children.Add($e.Row) } $SoftUI.Rows[$e.Key] = $e.Row; $SoftUI.SrcCells["$($a.Id)"] = $e.C4; $n++
        Update-WinTextZoom $SoftUI.Win $e.Row
    }
}
# état de liste vide : icône (à jour, recherche, historique, erreur, recherche en cours), message et action utile
# gestionnaire des mises à jour d'un logiciel (pastilles de l'encart) : wg = winget, ms = Microsoft Store, no = non géré
function Get-SoftSrcKind($A) { $l = "$($A.SrcLabel)"; if ($l -eq 'Microsoft Store') { 'ms' } elseif ($l -like 'winget*') { 'wg' } else { 'no' } }
function Update-SoftEmpty {
    $c = $SoftUI.EmptyCtx; $t = "$($SoftUI.Hint.Text)"
    $SoftUI.Empty.Visibility = $(if ($t) { 'Visible' } else { 'Collapsed' }); if (-not $t) { return }
    $ic, $br = $(if ($c.Run) { 0xE895, 'AccentBrush' } elseif ($c.Err) { 0xE7BA, 'ErrFgBrush' } elseif ($c.Q) { 0xE721, 'MutedBrush' } elseif ($c.Hist) { 0xE81C, 'MutedBrush' }
        elseif ($SoftUI.Filter -eq 'Upd' -and -not $c.NoInv) { 0xE73E, 'OkFgBrush' } else { 0xE71D, 'MutedBrush' })
    $SoftUI.HintIcon.Text = [string][char]$ic; $SoftUI.HintIcon.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $br)
    $lk = $(if ($c.Run) { $null } elseif ($c.Q) { 'Effacer la recherche' } elseif ($c.Src) { 'Retirer le filtre' } elseif ($c.Err -or $c.NoInv) { $(if ($SoftUI.Filter -eq 'All') { 'Lire les applications installées' } else { 'Lancer la recherche' }) }
        elseif ($SoftUI.Filter -in 'Upd', 'Excl' -and $c.All) { 'Voir les {0} logiciels' -f $c.All } else { $null })
    $SoftUI.HintLink.Content = $lk; $SoftUI.HintLink.Visibility = $(if ($lk) { 'Visible' } else { 'Collapsed' })
    $SoftUI.HintLink.Tag = $(if ($c.Q) { 'q' } elseif ($c.Src) { 'src' } elseif ($c.Err -or $c.NoInv) { 'search' } else { 'all' })
}
function Update-SoftView {
    if (-not $SoftUI.Win) { return }
    $r = $Sync.WgResult
    $apps = @(); if ($r -and -not $r.Error) { $apps = @($r.Apps | Where-Object { $_ }) }
    # sécurité (inventaire enregistré par une version précédente) : correspondance en double d'un paquet déjà géré par winget écartée
    $own = @{}; foreach ($x in $apps) { if (-not $x.Match -and $x.Src) { $own["$($x.Id)"] = 1 } }
    $apps = @($apps | Where-Object { -not ($_.Match -and $own.ContainsKey("$($_.Id)")) })
    # mises à jour comptées comme Get-SoftUpdate (bouton « Installer tout », onglet Applications) : version installée inconnue
    # à part ($updUnk), affichées dans l'onglet Mises à jour mais pas comptées (avant : « Mises à jour (7) », « Installer tout (4) »)
    $upd = @($apps | Where-Object { $_.To -and $_.Src -and -not $_.Unknown -and -not $SoftExcl[(Get-SoftKey $_)] })
    # déjà installées, à finir en rouvrant le logiciel : affichées à la suite, jamais comptées ni relancées par « Installer tout »
    $updWait = @($upd | Where-Object { Test-SoftWait $_ }); $upd = @($upd | Where-Object { -not (Test-SoftWait $_) })
    $updUnk = @($apps | Where-Object { $_.To -and $_.Src -and $_.Unknown -and -not $SoftExcl[(Get-SoftKey $_)] })
    $exc = @($apps | Where-Object { $SoftExcl[(Get-SoftKey $_)] })
    $hist = @(Get-SoftHistory)
    $SoftUI.FUpd.Content = 'Mises à jour ({0})' -f $upd.Count
    $SoftUI.FAll.Content = 'Tous ({0})' -f $apps.Count
    $mt = $(if ($apps.Count) { 'Mes applications ({0})' -f $apps.Count } else { 'Mes applications' }); if ($Ui.AppsModeMineTxt.Text -ne $mt) { $Ui.AppsModeMineTxt.Text = $mt }
    $SoftUI.FExcl.Content = 'Exclus ({0})' -f $exc.Count
    $SoftUI.FHist.Content = 'Historique ({0})' -f $hist.Count
    foreach ($b in $SoftUI.FUpd, $SoftUI.FAll, $SoftUI.FExcl, $SoftUI.FHist) { $b.Tag = $(if ($b.DataContext -eq $SoftUI.Filter) { 'on' } else { '' }) }
    $isHist = $SoftUI.Filter -eq 'Hist'
    # recherche en cours : aucune interaction tant que le résultat n'est pas là (onglets, filtre, encart et liste masqués ou
    # grisés, ancien résultat non affiché), seul état visible : recherche en cours
    # recherche en cours : liste précédente gardée à l'écran (actualisée à l'arrivée du résultat) ; écran d'attente seulement
    # sans aucun inventaire
    $busy = [bool]$Sync.WgRunning -and -not $Sync.WgCancel -and $SoftUI.Filter -ne 'All' -and -not $apps.Count
    # onglets non désactivés (le style désactivé effaçait le bleu de l'onglet actif et rendait son texte illisible) : clics et
    # clavier bloqués, onglets inactifs et filtre estompés, onglet actif inchangé
    foreach ($c in $SoftUI.FUpd, $SoftUI.FAll, $SoftUI.FExcl, $SoftUI.FHist, $SoftUI.FindBox) {
        $c.IsHitTestVisible = -not $busy; if ($c -ne $SoftUI.FindBox) { $c.Focusable = -not $busy }
        $c.Opacity = $(if ($busy -and "$($c.Tag)" -ne 'on') { 0.5 } else { 1 })
    }
    if ($busy -and $SoftUI.Find.IsKeyboardFocusWithin) { [void]$SoftUI.Win.Focus() }
    $SoftUI.Find.IsEnabled = -not $busy
    if ($busy) {
        $SoftUI.Gen = 1 + [int]$SoftUI.Gen
        $SoftUI.List.Children.Clear()
        $SoftUI.Rows = @{}
        $SoftUI.Order = [Collections.ArrayList]::new()
        $SoftUI.SrcCells = @{}
        if ($SoftUI.SelSet -and $SoftUI.SelSet.Count) { $SoftUI.SelSet.Clear(); Update-SoftSelection }
        $SoftUI.SumBox.Visibility = 'Collapsed'; $SoftUI.Head.Visibility = 'Hidden'
        $SoftUI.EmptyCtx = @{ Run = $true }; $SoftUI.Hint.Text = 'Recherche des mises à jour en cours...'
        Update-SoftEmpty; Update-SoftStatus; return
    }
    $SoftUI.Head.Visibility = 'Visible'
    # encart de répartition : SrcLabel (winget, winget (correspondance), Microsoft Store, non géré) calculé à l'inventaire
    # gestionnaire de chaque logiciel calculé une fois par affichage (compteurs, filtre)
    $kind = @{}; foreach ($x in $apps) { $kind[(Get-SoftKey $x)] = Get-SoftSrcKind $x }
    $nMs = @($apps | Where-Object { $kind[(Get-SoftKey $_)] -eq 'ms' }).Count
    $nWg = @($apps | Where-Object { $kind[(Get-SoftKey $_)] -eq 'wg' }).Count
    $nNo = $apps.Count - $nMs - $nWg
    foreach ($pb in $SoftUI.PWg, $SoftUI.PMs, $SoftUI.PNo) {
        if ($SoftUI.Filter -eq 'All' -and $SoftUI.SrcFilter -eq "$($pb.Tag)") {
            $pb.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush')
            $pb.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush')
        }
        else { $pb.BorderBrush = [Windows.Media.Brushes]::Transparent; $pb.Background = [Windows.Media.Brushes]::Transparent }
    }
    # Tous : répartition de l'inventaire, pastilles cliquables (filtre) ; Mises à jour : répartition des mises à jour
    # disponibles, simple information ; Exclus / Historique : pas d'encart
    $isAll = $SoftUI.Filter -eq 'All'; $isUpd = $SoftUI.Filter -eq 'Upd'
    # bilan de la dernière installation (jusqu'à la prochaine recherche) à la place de la répartition
    $done = $(if ($isUpd -and $SoftUI.Done -and -not $Sync.Running) { $SoftUI.Done } else { $null })
    foreach ($pb in $SoftUI.PWg, $SoftUI.PMs) { $pb.Visibility = $(if ($done) { 'Collapsed' } else { 'Visible' }) }
    if ($done) {
        $parts = @('{0} {1}' -f $done.Ok, (Get-Plural $done.Ok 'installée' 'installées'))
        if ($done.Wait) { $parts += '{0} à finir : fermer puis rouvrir {1}' -f $done.Wait, (Get-Plural $done.Wait 'le logiciel' 'les logiciels') }
        if ($done.Fail) { $parts += '{0} en échec' -f $done.Fail }
        if ($done.Skip) { $parts += '{0} non {1}' -f $done.Skip, (Get-Plural $done.Skip 'installée' 'installées') }
        $SoftUI.SumTot.Text = $(if (-not $done.Fail -and -not $done.Skip -and -not $done.Wait) { 'Toutes les mises à jour disponibles ont été installées.' } else { ($parts -join ', ') + '.' }) + '  Nouvelle recherche : bouton en haut à droite.'
        $SoftUI.SumTot.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($done.Fail -or $done.Wait) { 'WarnFgBrush' } else { 'OkFgBrush' }))
    } else { $SoftUI.SumTot.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FgBrush') }
    if ($isUpd -and -not $done) {
        $uMs = @($upd | Where-Object { $kind[(Get-SoftKey $_)] -eq 'ms' }).Count; $uWg = $upd.Count - $uMs
        $SoftUI.SumTot.Text = ('{0} {1}' -f $upd.Count, (Get-Plural $upd.Count 'mise à jour disponible' 'mises à jour disponibles')) + $(if ($updUnk.Count) { '  ·  + {0} à version inconnue (réinstallation à la demande)' -f $updUnk.Count } else { '' }) + $(if ($updWait.Count) { '  ·  {0} à finir : fermer puis rouvrir {1}' -f $updWait.Count, (Get-Plural $updWait.Count 'le logiciel' 'les logiciels') } else { '' })
        $SoftUI.SumWg.Text = '{0} par winget' -f $uWg; $SoftUI.SumMs.Text = '{0} par le Microsoft Store' -f $uMs
    } elseif (-not $done) {
        $SoftUI.SumTot.Text = '{0} sur {1} {2}' -f ($nWg + $nMs), $apps.Count, (Get-Plural ($nWg + $nMs) 'logiciel géré' 'logiciels gérés')
        $SoftUI.SumWg.Text = '{0} par winget' -f $nWg
        $SoftUI.SumMs.Text = '{0} par le Microsoft Store' -f $nMs
        $SoftUI.SumNo.Text = '{0} non {1}' -f $nNo, (Get-Plural $nNo 'géré' 'gérés')
    }
    $SoftUI.PNo.Visibility = $(if ($isAll) { 'Visible' } else { 'Collapsed' })
    foreach ($pb in $SoftUI.PWg, $SoftUI.PMs, $SoftUI.PNo) {
        $pb.Cursor = $(if ($isAll) { [Windows.Input.Cursors]::Hand } else { [Windows.Input.Cursors]::Arrow })
        if (-not $pb.Uid) { $pb.Uid = "$($pb.ToolTip)" }
        $pb.ToolTip = $(if ($isAll) { "$($pb.Uid)" } else { $null })
    }
    # Mes applications : pas d'encart de répartition (winget / Store / non géré)
    $SoftUI.SumBox.Visibility = $(if ($done -or ($apps.Count -and $isUpd -and ($upd.Count + $updUnk.Count + $updWait.Count))) { 'Visible' } else { 'Collapsed' })
    if ($isAll -and $SoftUI.SrcFilter) { $SoftUI.SrcFilter = $null }
    $SoftUI.H3.Parent.ColumnDefinitions[3].Width = [Windows.GridLength]::new($(if ($isAll) { 250 } else { 170 }))
    $SoftUI.H1.Text = $(if ($isHist) { 'VERSION AVANT' } else { 'VERSION INSTALLÉE' })
    $SoftUI.H2.Text = $(if ($isHist) { 'VERSION APRÈS' } else { 'DISPONIBLE' })
    $SoftUI.H3.Text = Get-SoftColTitle $isHist $false
    if ($isHist) { $SoftUI.H2.Parent.ColumnDefinitions[2].Width = [Windows.GridLength]::new(150); Show-SoftHistory $hist; return }
    $show = $(switch ($SoftUI.Filter) { 'Upd' { @($upd) + @($updWait) + @($updUnk) } 'Excl' { $exc } default { $apps } })
    # colonne DISPONIBLE seulement dans l'onglet Mises à jour (Tous / Exclus : simple inventaire)
    $avail = $SoftUI.Filter -eq 'Upd'
    $SoftUI.H2.Parent.ColumnDefinitions[2].Width = [Windows.GridLength]::new($(if ($avail) { 150 } else { 0 }))
    $q = "$($SoftUI.Find.Text)".Trim()
    if ($q) { $show = @($show | Where-Object { (Test-TextHas "$($_.Name)" $q) -or (Test-TextHas "$($_.Id)" $q) }) }
    $sf = $(if ($SoftUI.Filter -eq 'All') { $SoftUI.SrcFilter } else { $null })
    if ($sf) { $show = @($show | Where-Object { $kind[(Get-SoftKey $_)] -eq $sf }) }
    # Mes applications : bascule « Bloatwares » (applications préinstallées par Windows seulement)
    $nBl = @($apps | Where-Object { Get-SoftAppx $_ }).Count
    # plus aucune application préinstallée : filtre retiré (son bouton est masqué, la liste restait vide)
    if (-not $nBl) { $SoftUI.BloatOnly = $false }
    $SoftUI.FBloat.Visibility = $(if ($SoftUI.Filter -eq 'All' -and $nBl) { 'Visible' } else { 'Collapsed' })
    $SoftUI.FBloat.Content = 'Préinstallées ({0})' -f $nBl; $SoftUI.FBloat.Tag = $(if ($SoftUI.BloatOnly) { 'on' } else { '' })
    if ($SoftUI.Filter -eq 'All' -and $SoftUI.BloatOnly) { $show = @($show | Where-Object { Get-SoftAppx $_ }) }
    # Mes applications : tri et affichage choisis (liste détaillée, vignettes, tableau), détails lus en arrière-plan si absents
    Update-SoftViewBar
    if ($SoftUI.Filter -eq 'All') { $show = @(Get-SoftSorted $show); try { Start-SoftMeta } catch { Write-Ignored 'Détails des logiciels' $_ } }
    $SoftUI.List.Children.Clear(); $SoftUI.Rows = @{}; $SoftUI.Order = [Collections.ArrayList]::new(); $SoftUI.SrcCells = @{}
    $SoftUI.TileHost = $null
    if ($SoftUI.Filter -eq 'All' -and $SoftUI.View -in 'Tiles', 'Table') { $SoftUI.TileHost = [Windows.Controls.WrapPanel]::new(); [void]$SoftUI.List.Children.Add($SoftUI.TileHost); $SoftUI.Head.Visibility = 'Collapsed' }
    $SoftUI.H0.Text = $(if ($SoftUI.Filter -eq 'All' -and $SoftUI.View -eq 'List') { 'NOM  ·  ÉDITEUR, INSTALLATION, TAILLE' } else { 'NOM' })
    if (-not $SoftUI.SelSet) { $SoftUI.SelSet = [Collections.Generic.HashSet[string]]::new() }
    # nouvel inventaire : lignes conservées de l'inventaire précédent libérées
    # lignes gardées d'un inventaire à l'autre (signature : nom, versions, source...) ; lignes des logiciels disparus libérées
    if (-not $SoftUI.RowCache) { $SoftUI.RowCache = @{} }
    $stamp = "$($r.Stamp)"
    if ($SoftUI.CacheStamp -ne $stamp) {
        $SoftUI.CacheStamp = $stamp; $live = @{}; foreach ($a in $apps) { $live[(Get-SoftKey $a)] = 1 }
        foreach ($k in @($SoftUI.RowCache.Keys)) { if (-not $live.ContainsKey($k)) { $SoftUI.RowCache.Remove($k) } }
    }
    foreach ($a in $show) { [void]$SoftUI.Order.Add((Get-SoftKey $a)) }
    # affichage progressif : un écran tout de suite (40 lignes, 80 ms au plus), la suite par tranches de 35 ms quand
    # l'interface est libre (avant : lots de 60 lignes, plusieurs centaines de ms sans rendu ni saisie) ; une vue plus
    # récente, filtre ou recherche, annule les tranches restantes
    $SoftUI.Gen = 1 + [int]$SoftUI.Gen; $gen = $SoftUI.Gen
    $todo = [Collections.Generic.Queue[object]]::new(); foreach ($a in $show) { $todo.Enqueue($a) }
    Add-SoftRow $todo $avail 40 80
    if ($todo.Count) {
        $SoftUI.Next = {
            if ($SoftUI.Gen -ne $gen -or -not $SoftUI.Win) { return }
            Add-SoftRow $todo $avail 1000 35
            if ($todo.Count) { [void]$SoftUI.Win.Dispatcher.BeginInvoke([Action]$SoftUI.Next, [Windows.Threading.DispatcherPriority]::Background) }
            else { Update-SoftRunRow; $SoftUI.SelAll = $true; Update-SoftSelection }
        }.GetNewClosure()
        [void]$SoftUI.Win.Dispatcher.BeginInvoke([Action]$SoftUI.Next, [Windows.Threading.DispatcherPriority]::Background)
    }
    foreach ($k in @($SoftUI.SelSet)) { if (-not $SoftUI.Order.Contains($k)) { [void]$SoftUI.SelSet.Remove($k) } }
    Update-SoftRunRow
    Update-SoftSelection
    $SoftUI.EmptyCtx = @{ Src = [bool]$sf; Q = $q; Upd = $upd.Count; All = $apps.Count; Hist = $false; Err = [bool]($r -and $r.Error); NoInv = -not $r; Run = [bool]($Sync.WgRunning -and -not $apps.Count) }
    $SoftUI.Hint.Text = $(if ($Sync.WgRunning -and -not $apps.Count) { $(if ($Sync.WgListOnly) { 'Lecture des applications installées...' } else { 'Recherche en cours...' }) } elseif ($r -and $r.Error) { 'Recherche impossible : ' + (Format-ErrorText "$($r.Error)") } elseif (-not $r) { 'Aucun inventaire.' } elseif (-not $show.Count -and $sf -and -not $q) { 'Aucun logiciel {0} dans cet onglet.' -f $(switch ($sf) { 'wg' { 'géré par winget' } 'ms' { 'géré par le Microsoft Store' } default { 'non géré' } }) } elseif (-not $show.Count) { $(switch ($SoftUI.Filter) { 'Upd' { $(if ($q) { 'Aucune mise à jour pour cette recherche.' } else { 'Tous les logiciels sont à jour.' }) } 'Excl' { 'Aucun logiciel exclu.' } default { 'Aucun logiciel pour cette recherche.' } }) } else { '' })
    Update-SoftEmpty
    Update-SoftStatus
}
# historique : date et utilisateur sous le nom, versions avant / après, résultat (mis à jour / échec avec code winget)
function Show-SoftHistory($Hist) {
    $q = "$($SoftUI.Find.Text)".Trim()
    $show = @($Hist | Where-Object { -not $q -or (Test-TextHas "$($_.Name)" $q) -or (Test-TextHas "$($_.Id)" $q) })
    $SoftUI.List.Children.Clear(); $SoftUI.Rows = @{}; $SoftUI.Order = [Collections.ArrayList]::new(); if ($SoftUI.SelSet) { $SoftUI.SelSet.Clear() }
    foreach ($h in $show) {
        $row = [Windows.Controls.Border]::new()
        $row.CornerRadius = [Windows.CornerRadius]::new(4)
        $row.Padding = New-Thickness 6 5 6 5
        $row.Margin = New-Thickness 0 0 0 1
        $row.BorderThickness = New-Thickness 3 0 0 0
        $row.BorderBrush = [Windows.Media.Brushes]::Transparent
        $row.Style = $Window.FindResource('HoverLine')
        $row.DataContext = $h
        $row.Add_MouseRightButtonUp({ param($s, $e) Show-SoftHistMenu $s; $e.Handled = $true })
        $g = [Windows.Controls.Grid]::new()
        foreach ($wd in 0, 150, 150, 170, 80) {
            $cd = [Windows.Controls.ColumnDefinition]::new()
            if ($wd) { $cd.Width = [Windows.GridLength]::new($wd) }
            [void]$g.ColumnDefinitions.Add($cd)
        }
        $nm = [Windows.Controls.StackPanel]::new()
        $t1 = New-Text "$($h.Name)"; $t1.TextWrapping = 'NoWrap'; $t1.TextTrimming = 'CharacterEllipsis'; [void]$nm.Children.Add($t1)
        $dt = try { '{0:dd/MM/yyyy HH:mm}' -f [DateTime]$h.Date } catch { "$($h.Date)" }
        $t2 = New-Text ('{0}  ·  {1}{2}' -f $dt, $h.Id, $(if ($h.User) { "  ·  $($h.User)" } else { '' })) 'Muted'
        $t2.FontSize = 11
        $t2.TextWrapping = 'NoWrap'
        $t2.TextTrimming = 'CharacterEllipsis'
        [void]$nm.Children.Add($t2)
        $c2 = New-Text "$($h.From)"; [Windows.Controls.Grid]::SetColumn($c2, 1)
        $c3 = New-Text "$($h.To)"; [Windows.Controls.Grid]::SetColumn($c3, 2)
        $c4 = New-Text $(if ($h.Ok) { 'mis à jour' } else { 'échec ({0})' -f (Format-WingetCode $h.Code) }); [Windows.Controls.Grid]::SetColumn($c4, 3)
        if (-not $h.Ok) {
            $em = $WingetErr[(Format-WingetCode $h.Code)]
            $c4.ToolTip = $(if ($em) { "$($em[1])`n" } else { '' }) + 'Clic droit > Copier l''erreur pour le détail'
        }
        if (Test-SoftRollback $h) { $c4.ToolTip = 'Clic droit > Revenir à la version {0}' -f $h.From }
        $c4.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($h.Ok) { 'OkFgBrush' } else { 'ErrFgBrush' }))
        $c4.FontWeight = [Windows.FontWeights]::SemiBold
        foreach ($x in $c2, $c3, $c4) { $x.VerticalAlignment = 'Center'; $x.TextWrapping = 'NoWrap'; $x.TextTrimming = 'CharacterEllipsis' }
        foreach ($x in $nm, $c2, $c3, $c4) { [void]$g.Children.Add($x) }
        $row.Child = $g; [void]$SoftUI.List.Children.Add($row)
    }
    Update-WinTextZoom $SoftUI.Win $SoftUI.List
    $SoftUI.EmptyCtx = @{ Q = $q; Upd = 0; All = 0; Hist = $true; Err = $false; NoInv = $false; Run = $false }
    $SoftUI.Hint.Text = $(if (-not $Hist.Count) { 'Aucune mise à jour effectuée par l''application sur ce poste.' } elseif (-not $show.Count) { 'Aucune entrée pour cette recherche.' } else { '' })
    Update-SoftEmpty
    Update-SoftStatus
}
