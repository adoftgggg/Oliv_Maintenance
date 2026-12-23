$cvTop = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$OsCaption = "$($cvTop.ProductName)"; if ([int]$cvTop.CurrentBuild -ge 22000) { $OsCaption = $OsCaption -replace '^Windows 10', 'Windows 11' }
$verTop = if ($cvTop.DisplayVersion) { $cvTop.DisplayVersion } else { $cvTop.ReleaseId }
# poste en bas de la barre latérale (2.0 ; avant : ligne sous les onglets) : nom, Windows, utilisateur ciblé ; version dans
# l'info-bulle et les Paramètres
$Ui.AppInfo.Text = ("{0}`n{1} {2}`n{3}" -f $env:COMPUTERNAME, ($OsCaption -replace '^Microsoft ', ''), $verTop, (("$UserName" -split '\\')[-1]))
$Ui.AppInfo.ToolTip = ('Oliv_Maintenance {0}  ·  Poste {1}  ·  {2} {3} (build {4}.{5})  ·  Utilisateur ciblé : {6}' -f `
    $AppVersionLabel, $env:COMPUTERNAME, $OsCaption, $verTop, $cvTop.CurrentBuild, $cvTop.UBR, $UserName)

# onglets dans l'ordre (Ctrl+1 à Ctrl+9) ; Journal sans onglet depuis la 1.21.50 (icône de l'en-tête, $NoTabPages)
$PageNames = 'Info', 'Maint', 'Perf', 'Secu', 'Perso', 'Hw', 'Apps', 'Svc', 'Net', 'Log'
# Repère de la page en cours : trait bleu vertical à gauche de l'entrée de la barre latérale, qui glisse d'une entrée à
# l'autre (animation de Canvas.Top, 280 ms, décélération ; avant : trait sous l'onglet, animation de Canvas.Left)
function Move-TabIndicator([string]$Name, [bool]$Animate = $true) {
    $b = $Ui["Nav$Name"]; $ind = $Ui.TabIndicator; $cv = $Ui.TabCanvas
    if (-not $b -or $b.ActualHeight -le 0 -or $b.Visibility -ne 'Visible') { return }
    $p = $b.TranslatePoint([Windows.Point]::new(0, 0), $cv)
    $y = $p.Y + ($b.ActualHeight - $ind.Height) / 2
    [Windows.Controls.Canvas]::SetLeft($ind, $p.X + 1)
    $from = [Windows.Controls.Canvas]::GetTop($ind)
    if ($Animate -and $ind.Visibility -eq 'Visible' -and -not [double]::IsNaN($from)) {
        $ind.BeginAnimation([Windows.Controls.Canvas]::TopProperty, (New-Anim $from $y 280))
        Lock-Anim 280
    } else {
        $ind.BeginAnimation([Windows.Controls.Canvas]::TopProperty, $null)
        [Windows.Controls.Canvas]::SetTop($ind, $y)
    }
    $ind.Visibility = 'Visible'
}
# Changement d'onglet : page affichée (avec son effet de glissement) puis trait déplacé sous l'onglet
function Show-Page([string]$Name) {
    # étape remise à vide à la fin (avant : gardée, un blocage suivant hors minuteur était attribué à l'ouverture de l'onglet)
    $Sync.UiStep = "ouverture de l'onglet $Name"
    try { Show-PageCore $Name } finally { $Sync.UiLast = "ouverture de l'onglet $Name"; $Sync.UiStep = '' }
}
function Show-PageCore([string]$Name) {
    Write-PerfMark 'page' $Name; Write-PerfIdle 'page-idle' $Name
    # mode Simple : la page demandée (recherche, notification, lien) s'ouvre sans changer le mode choisi par l'utilisateur ;
    # cartes détaillées de l'Accueil montrées par un lien (Show-OvDetail) : remasquées
    if ($OvUI.Mode -eq 'Simple') { $Ui.InfoGrid.Visibility = 'Collapsed' }
    foreach ($p in $PageNames) { $Ui["Nav$p"].Tag = $(if ($p -eq $Name) { 'on' } else { '' }) }
    $Sync.CurPage = $Name
    if ($Name -eq 'Net') { try { Add-WifiCardLate } catch { Write-Ignored 'Carte Wi-Fi ajoutée' $_ } }
    # 2.0 b36 : bandeau des logiciels à mettre à jour relu à chaque changement d'onglet (masqué sur l'Accueil, qui le dit déjà)
    if ($UpdBanner.N -or $UpdBanner.Row) { try { Update-SoftUpdBanner } catch { Write-Ignored 'Bandeau des mises à jour des logiciels' $_ } }
    Update-Footer
    if ($Name -eq 'Settings') { $Ui.TabIndicator.Opacity = 0; Show-PageContent $Name; return }
    $Sync.LastPage = $Name
    # page sans onglet affiché (Journal, ouvert par l'icône de l'en-tête ; page hors du mode Simple) : trait masqué, comme pour
    # les Paramètres
    if (-not (Test-NavShown $Name $OvUI.Mode)) { $Ui.TabIndicator.Opacity = 0; Show-PageContent $Name; return }
    $back = $Ui.TabIndicator.Opacity -eq 0; $Ui.TabIndicator.Opacity = 1
    $Sync.TabMoveTime = [DateTime]::Now
    # page d'abord (sa mise en page est faite avant le départ des horloges), puis le trait : les 2 effets partent ensemble
    Show-PageContent $Name
    Move-TabIndicator $Name (-not $back)
}
function Show-PageContent([string]$Name) {
    if ($Name -in 'Perf', 'Secu', 'Perso' -and -not $Lazy.Done) {
        # détections d'arrière-plan ou lecture anticipée des réglages lents encore en cours : page affichée avec « Lecture
        # des réglages... », complétée à l'arrivée (fenêtre libre) ; sinon construction immédiate (avant : seule la lecture
        # anticipée était attendue, les détections WMI / Appx étaient refaites ici sur le fil d'interface)
        if ($Lazy.Steps -and (Test-LazyWait)) { Show-LazyWait $Name }
        else {
            $Window.Cursor = [Windows.Input.Cursors]::Wait
            try { New-DeferredPage } finally { $Window.Cursor = $null }
        }
    }
    # calcul du nettoyage reporté (ouverture de session, 99-demarrage) : lancé dès l'ouverture de l'onglet
    if ($Name -eq 'Maint' -and -not $Sync.CleanScanAt -and $Sync.Started) { try { Start-CleanScan } catch { Write-Ignored 'Calcul du nettoyage' $_ } }
    if ($Name -eq 'Settings' -and -not $SetUI.Built) { New-SettingsPage }
    if ($Name -eq 'Svc' -and -not $SvcUI.Fresh -and -not $SvcUI.Reading) { Start-SvcRead }
    # logiciels installés ou désinstallés depuis la dernière lecture : applications au démarrage relues
    if ($Name -eq 'Perf' -and $Sync.StartupDirty -and $Lazy.Done) { $Sync.StartupDirty = $false; try { Update-StartupList } catch { Write-Ignored 'Applications au démarrage' $_ } }
    if ($Name -eq 'Hw' -and -not $HwUI.Built) { New-HwPage }
    if ($Name -eq 'Net') { New-NetPage }
    # Applications : ouverture sur les applications installées (Mes applications)
    if ($Name -eq 'Apps' -and -not $AppsUI.Mode) { Set-AppsMode 'Mine' }
    foreach ($p in $PageNames) { $Ui["Page$p"].Visibility = $(if ($p -eq $Name) { 'Visible' } else { 'Collapsed' }) }
    $Ui.PageSettings.Visibility = $(if ($Name -eq 'Settings') { 'Visible' } else { 'Collapsed' })
    if ($Name -eq 'Settings') { Update-SnapshotList; try { Update-CardSetting } catch { Write-Ignored 'Cartes affichées' $_ } }
    try { Update-CardVisibility $Name } catch { Write-Ignored 'Cartes masquées' $_ }
    # cartes construites après coup (collectes de l'Accueil...) : 2e passage une fois la page affichée
    Invoke-AfterAnim { try { Update-CardVisibility "$($Sync.ShownPage)" } catch { Write-Ignored 'Cartes masquées' $_ } }
    # sens du glissement : Paramètres arrive par la droite et en repart vers la page d'avant (par la gauche) ;
    # d'onglet à onglet, la page arrive du côté de l'onglet choisi
    $prev = $Sync.ShownPage
    if ($prev -and $prev -ne $Name) {
        $dx = $(if ($Name -eq 'Settings') { 32 } elseif ($prev -eq 'Settings') { -32 }
                elseif ([array]::IndexOf([string[]]$PageNames, $Name) -ge [array]::IndexOf([string[]]$PageNames, [string]$prev)) { 24 } else { -24 })
        Show-PageTransition $Ui["Page$Name"] $dx
    }
    $Sync.ShownPage = $Name
    if ($Name -eq 'Log') { Sync-LogView }
    $Sync.InfoVisible = ($Name -eq 'Info'); if ($Sync.InfoVisible) { $Sync.VolRequest = $true }
    Update-Footer
    # rafraîchissement de l'Accueil après l'effet (le fil d'interface reste libre pendant le glissement)
    if ($Name -eq 'Info' -and $InfoUI.F) {
        Invoke-AfterAnim {
            if ($Sync.ShownPage -ne 'Info') { return }
            try { Update-InfoFast -Force } catch { Write-Ignored 'Accueil' $_ }
            if ($Sync.Diag -and ([DateTime]::Now - $Sync.Diag.Stamp).TotalMinutes -ge 5) { Start-DiagCollector }
        }
    }
}
# Journal : icône de l'en-tête (avant : onglet)
$Ui.LogIconBtn.Add_Click({ Show-Page 'Log' })
