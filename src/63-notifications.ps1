# ---------- Notifications Windows en fin de tâche longue
# Icône dans la zone de notification + bulle (affichée comme notification par Windows 10 / 11), seulement si la fenêtre
# n'est pas au premier plan et si l'opération a duré au moins 20 s : inutile quand on regarde déjà l'écran.
# Clic sur la notification ou l'icône : fenêtre ramenée au premier plan. Icône retirée à la fermeture (Exit-App).
$script:Notif = $null
function Initialize-AppNotifier {
    if ($script:Notif) { return $true }
    try {
        if (-not $Sync.FormsLoaded) { Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $Sync.FormsLoaded = $true }
        $ni = [System.Windows.Forms.NotifyIcon]::new()
        try {
            $ms = [IO.MemoryStream]::new([Convert]::FromBase64String($LogoIcoB64))
            $ni.Icon = [System.Drawing.Icon]::new($ms, 32, 32)
        } catch {
            $ni.Icon = [System.Drawing.SystemIcons]::Information
        }
        $ni.Text = 'Oliv_Maintenance'
        # clic sur la notification : fenêtre ramenée et ouverte à l'endroit concerné (mises à jour, Accueil, Nettoyage...)
        $ni.Add_BalloonTipClicked({ try { Show-MainWindow; if ($script:NotifGo) { & $script:NotifGo } } catch { Write-Ignored 'Ouverture depuis la notification' $_ } })
        $ni.Add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { try { Show-MainWindow } catch { Write-Ignored 'Ouverture de la fenêtre' $_ } } })
        # clic droit : ouvrir / quitter (utile quand la fenêtre est réduite dans la zone de notification)
        $cm = [System.Windows.Forms.ContextMenuStrip]::new()
        $mo = $cm.Items.Add('Ouvrir Oliv_Maintenance'); $mo.Font = [System.Drawing.Font]::new($mo.Font, [System.Drawing.FontStyle]::Bold)
        $mo.Add_Click({ try { Show-MainWindow } catch { Write-Ignored 'Ouverture de la fenêtre' $_ } })
        [void]$cm.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())
        # lancement à l'ouverture de session : coché / décoché ici aussi
        $ma = [System.Windows.Forms.ToolStripMenuItem]::new('Ouvrir à l''ouverture de session'); $ma.Checked = [bool](Get-AutoStartTask)
        $ma.Add_Click({ param($s, $e) try { [void](Switch-AutoStart (-not $s.Checked)) } catch { Write-Ignored 'Ouverture de session (zone de notification)' $_ } })
        [void]$cm.Items.Add($ma); $script:NotifAuto = $ma
        # plan et mode d'alimentation, relus à chaque ouverture du sous-menu (changés ailleurs entre-temps)
        $mp = [System.Windows.Forms.ToolStripMenuItem]::new('Alimentation')
        [void]$mp.DropDownItems.Add('...')
        $mp.Add_DropDownOpening({ param($s, $e) try { Update-TrayPowerMenu $s } catch { Write-Ignored 'Menu Alimentation (zone de notification)' $_ } })
        [void]$cm.Items.Add($mp)
        [void]$cm.Items.Add([System.Windows.Forms.ToolStripSeparator]::new())
        $mq = $cm.Items.Add('Quitter'); $mq.Add_Click({ try { Exit-FromTray } catch { Write-Ignored 'Quitter depuis la zone de notification' $_; try { $Tray.Quit = $true; $Window.Close() } catch { [Environment]::Exit(0) } } })
        $ni.ContextMenuStrip = $cm
        $ni.Visible = $true
        $script:Notif = $ni
        $true
    } catch { Write-FileLog "Notifications Windows indisponibles : $($_.Exception.Message)" 'WARN'; $false }
}
# une fenêtre de l'application au premier plan : principale, secondaire (Logiciels, Espace disque, Variables, Moniteur) ou
# boîte de dialogue de la fenêtre principale (avant : fenêtre principale seule, bulle affichée pendant le travail dans le
# moniteur ou la fenêtre Logiciels)
function Test-AppForeground {
    if ($Window.IsActive -and $Window.WindowState -ne 'Minimized') { return $true }
    foreach ($w in @($TreeUI.Win, $SoftUI.Win, $EnvUI.Win, $MonUI.Win, $DupUI.Win, $LeftUI.Win, $AvUI.Win)) { if ($w -and $w.IsActive -and $w.WindowState -ne 'Minimized') { return $true } }
    foreach ($o in @($Window.OwnedWindows)) { if ($o.IsActive) { return $true } }
    $false
}
# Kind : Info | Warning | Error ; Duration : durée de l'opération (pas de notification sous 20 s)
function Send-AppNotification([string]$Title, [string]$Text, [string]$Kind = 'Info', $Duration = $null, [scriptblock]$Go = $null) {
    # $script:NotifShown : notification affichée ou non (action du clic remplacée seulement si affichée)
    $script:NotifShown = $false
    if ($Duration -and $Duration.TotalSeconds -lt 20) { return }
    if (Test-AppForeground) { return }
    if (-not (Initialize-AppNotifier)) { return }
    $script:NotifGo = $Go
    if ($Text.Length -gt 240) { $Text = $Text.Substring(0, 237) + '...' }
    try {
        $script:Notif.ShowBalloonTip(10000, $Title, $(if ($Text) { $Text } else { ' ' }), [System.Windows.Forms.ToolTipIcon]$Kind); $script:NotifShown = $true
    } catch {
        Write-Ignored 'Notification Windows' $_
    }
}
# « Redémarrer à la fin si nécessaire » (pied de page pendant une tâche, carte constructeur pendant une installation) :
# choix gardé pour toute la session, appliqué par Request-Reboot
$Sync.AutoReboot = $false
$Ui.AutoReboot.Add_Click({ param($s, $e)
    $Sync.AutoReboot = [bool]$s.IsChecked
    if ($InfoUI.OemPanel) { try { Show-OemResult } catch { Write-Ignored 'Carte constructeur' $_ } }
    Write-UiLog $(if ($Sync.AutoReboot) { 'Redémarrage automatique en fin de tâche activé (si un redémarrage est nécessaire).' } else { 'Redémarrage automatique en fin de tâche désactivé.' }) 'APP'
})
# Alertes du poste en notification Windows (application réduite ou dans la zone de notification) : redémarrage en
# attente, mises à jour Windows, mises à jour de logiciels, disque presque plein, défaillant, usé ou chaud. Une notification par alerte nouvelle
# (rien de répété tant que l'alerte reste la même), contrôle toutes les 60 s. Toujours actives depuis la 2.0.1 (plus d'option).
$AlertSeen = @{}
function Watch-PcAlert {
    $al = [ordered]@{}
    try { $rs = Get-RebootState; if ($rs -and @($rs.Why).Count) { $al['reboot|' + (@($rs.Why) -join ';')] = @('Redémarrage en attente', ((@($rs.Why) -join ' ; ') + '. Cliquer pour voir le détail.'), 'Warning', { Show-Page 'Info' }) } } catch { $null = $_ }
    try { $n = @($Sync.WuPending.Items | Where-Object { $_ }).Count; if ($n) { $al["wu|$n"] = @('Mises à jour Windows', ('{0} {1}. Cliquer pour les voir.' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles')), 'Info', { Show-Page 'Info' }) } } catch { $null = $_ }
    try { $n = @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] }).Count; if ($n -and -not (Test-SoftUpdBusy)) { $al["soft|$n"] = @('Mises à jour de logiciels', ('{0} {1}. Cliquer pour les mettre à jour.' -f $n, (Get-Plural $n 'logiciel à mettre à jour' 'logiciels à mettre à jour')), 'Info', { Show-Page 'Apps'; Set-AppsMode 'Upd' }) } } catch { $null = $_ }
    # santé et usure des disques, volumes presque pleins : mêmes points que l'Accueil (Get-PcPoint), alertes ignorées exclues ;
    # même disque et même palier : notifié une seule fois
    try {
        foreach ($p in @(Get-PcPoint)) {
            if (-not $p -or $p.OB) { continue }
            $do = [scriptblock]::Create("Invoke-PointAction '{0}' '{1}'" -f $p.Act, $p.Path)
            $al['point|' + (Get-DiagIgnoreKey $p)] = @($p.N, ('{0} : {1}. {2}' -f $p.K, $p.V, $(if ($p.Act -eq 'clean') { 'Cliquer pour nettoyer.' } elseif ($p.Act) { 'Cliquer pour voir ce qui occupe la place.' } else { 'Cliquer pour voir le détail.' })), $(if ($p.Strong) { 'Error' } else { 'Warning' }), $do)
        }
    } catch { Write-Ignored 'Alertes des disques' $_ }
    # santé relue toutes les 6 h (avant : au lancement seulement, une panne survenue ensuite n'était jamais signalée)
    if ($Sync.InfoSlow.DiskAt -and ([DateTime]::Now - [DateTime]$Sync.InfoSlow.DiskAt).TotalHours -ge 6) { $Sync.DiskRequest = $true }
    # disque chaud (60 °C), valeurs de la carte Stockage ; même disque et même palier de 5 °C : notifié une seule fois
    try {
        foreach ($d in @($Sync.InfoSlow.Disks)) {
            if (-not $d) { continue }
            $nm = ('Disque {0} ({1})' -f $d.Id, "$($d.Name)".Trim())
            if ($null -ne $d.Temp -and $d.Temp -ge 60) { $al["temp|$($d.Id)|$([math]::Floor($d.Temp / 5))"] = @('Disque chaud', ('{0} : {1} °C. Vérifier la ventilation du PC.' -f $nm, $d.Temp), 'Warning', { Show-Page 'Info' }) }
        }
    } catch { $null = $_ }
    # alerte disparue (redémarrage fait, disque nettoyé) : oubliée, de nouveau notifiée si elle revient (avant : jamais
    # répétée de toute la session)
    foreach ($k in @($AlertSeen.Keys)) { if (-not $al.Contains($k)) { $AlertSeen.Remove($k) } }
    foreach ($k in $al.Keys) {
        if ($AlertSeen.ContainsKey($k)) { continue }
        # une bulle par contrôle (une bulle chasse la précédente) ; alerte marquée vue seulement une fois affichée
        $a = $al[$k]; Send-AppNotification $a[0] $a[1] $a[2] $null $a[3]; if ($script:NotifShown) { $AlertSeen[$k] = 1; break }
    }
}

# ---------- Alimentation depuis la zone de notification : plans installés (powercfg /list, actif coché) et, sur le plan
# Utilisation normale, modes de Windows 11 (efficacité / équilibré / performances, superposition _OlivM.Alim)
$PowerOverlays = [ordered]@{ '961cc777-2547-4f9d-8174-7d86181b8a7a' = 'Meilleure efficacité énergétique'; '00000000-0000-0000-0000-000000000000' = 'Équilibré'; 'ded574b5-45a0-4f42-8737-46345c09c238' = 'Meilleures performances' }
# plan choisi depuis la zone de notification : ligne « Plan d'alimentation » relue (avant : ancienne valeur affichée, et
# « Appliquer la sélection » comparait à une valeur périmée) ; référence mise à jour (changement voulu, jamais signalé
# comme fait hors de l'application)
function Update-PowerPlanRow {
    foreach ($r in @($TweakRows | Where-Object { $_.Tweak -and $_.Tweak.Id -eq 'PowerPlan' })) {
        try { $v = Get-TweakValue $r.Tweak; if ("$v" -ne "$($r.Current)") { Complete-TweakChange $r $v $v } } catch { Write-Ignored 'Plan d''alimentation (relecture)' $_ }
    }
    try { Update-TweakReference @('PowerPlan') } catch { Write-Ignored 'Réglages de référence' $_ }
}
function Update-TrayPowerMenu($Item) {
    $Item.DropDownItems.Clear()
    # plans lus par l'API d'alimentation (avant : powercfg /list lancé à chaque ouverture du sous-menu, sur le fil de
    # l'interface) ; powercfg en secours si le code natif ne répond pas
    $plans = @()
    try { $plans = @(foreach ($l in [_OlivM.Alim]::Plans()) { $x = "$l" -split '\|'; if ($x.Count -ge 3) { @{ G = $x[0].ToLower(); N = $x[1]; On = $x[2] -eq '1' } } }) } catch { Write-Ignored 'Plans d''alimentation' $_ }
    if (-not $plans.Count) {
        $out = & "$env:windir\System32\powercfg.exe" /list 2>$null
        $plans = @(foreach ($l in @($out)) { if ("$l" -match '([0-9a-fA-F-]{36})\s+\((.+?)\)(\s*\*)?') { @{ G = $Matches[1].ToLower(); N = $Matches[2]; On = [bool]$Matches[3] } } })
    }
    $h = $Item.DropDownItems.Add('Plan'); $h.Enabled = $false
    foreach ($p in $plans) {
        $mi = [System.Windows.Forms.ToolStripMenuItem]::new($p.N); $mi.Checked = $p.On; $mi.Tag = $p
        $mi.Add_Click({ param($s, $e)
            $p = $s.Tag; & "$env:windir\System32\powercfg.exe" /setactive $p.G 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) { Write-UiLog "Alimentation : plan « $($p.N) » activé (zone de notification)." 'OK'; Show-Toast "Plan « $($p.N) » activé"; Update-PowerPlanRow }
            else { Write-UiLog "Alimentation : activation du plan « $($p.N) » refusée (code $LASTEXITCODE)." 'ERROR'; Show-Toast "Plan « $($p.N) » refusé (code $LASTEXITCODE)" $false } })
        [void]$Item.DropDownItems.Add($mi)
    }
    $act = @($plans | Where-Object { $_.On })[0]
    $ov = ''; try { $ov = [_OlivM.Alim]::GetOverlay() } catch { $ov = '' }
    if ($act -and $act.G -eq '381b4222-f694-41f0-9685-ff5bb260df2e' -and $ov) {
        [void]$Item.DropDownItems.Add([System.Windows.Forms.ToolStripSeparator]::new())
        $h = $Item.DropDownItems.Add('Mode'); $h.Enabled = $false
        foreach ($g in $PowerOverlays.Keys) {
            $mi = [System.Windows.Forms.ToolStripMenuItem]::new($PowerOverlays[$g]); $mi.Checked = $ov -eq $g; $mi.Tag = $g
            $mi.Add_Click({ param($s, $e)
                $rc = [_OlivM.Alim]::SetOverlay("$($s.Tag)")
                if ($rc -eq 0) { Write-UiLog "Alimentation : mode « $($s.Text) » (zone de notification)." 'OK'; Show-Toast "Mode « $($s.Text) » activé" }
                else { Write-UiLog "Alimentation : mode « $($s.Text) » refusé (code $rc)." 'ERROR'; Show-Toast "Mode « $($s.Text) » refusé (code $rc)" $false } })
            [void]$Item.DropDownItems.Add($mi)
        }
    }
}
