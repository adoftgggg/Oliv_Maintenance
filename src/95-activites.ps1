# ---------- Opérations longues en arrière-plan : pied de page, visible depuis tous les onglets
# 2.0 b34 : en bas, au même endroit que l'avancement des tâches (avant : bandeau du haut, à part des autres avancements ;
# retour de l'auteur). En haut ne restent que les messages à lire ou à traiter (erreur, mises à jour, redémarrage programmé).
# Une ligne par opération (texte, barre d'avancement, bouton d'arrêt si l'opération le permet), une seule affichée à la fois
# (Update-Footer) ; les autres dans la fenêtre de la file d'attente.
# - BitLocker : avancement réel relu toutes les 4 s (Get-BitLockerVolume, VolumeStatus / EncryptionPercentage) tant que le
#   volume système est en chiffrement, déchiffrement ou pause ; fin signalée (journal, notification), diagnostic actualisé.
# - Analyse antivirus : Microsoft Defender et Sophos ne publient pas l'avancement d'une analyse en cours (ni pourcentage
#   ni nombre de fichiers) : temps écoulé réel et barre continue, sans pourcentage inventé ; Defender interrompable
#   (MpCmdRun.exe -Scan -Cancel).
# 2.0 b13 : modèle commun des bandeaux du haut (comme Redémarrage nécessaire dans le XAML) : carte
# teintée arrondie, pastille d'icône, titre + détail, actions à droite, croix facultative. Kind : Info, Err, Warn.
$NoticeLook = @{ Info = @('AccentSoftBrush', 'HeadBrush'); Err = @('ErrBgBrush', 'ErrFgBrush'); Warn = @('WarnBgBrush', 'WarnFgBrush') }
function New-NoticeRow([string]$Kind, [int]$Glyph, [scriptblock]$Close, [string]$CloseTip = 'Masquer') {
    $lk = $NoticeLook[$Kind]
    $row = [Windows.Controls.Border]::new(); $row.CornerRadius = [Windows.CornerRadius]::new(10); $row.Padding = New-Thickness 12 10 10 10; $row.Margin = New-Thickness 0 0 0 8
    $row.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $lk[0])
    $g = [Windows.Controls.Grid]::new(); $row.Child = $g
    foreach ($w in 'Auto', '*', 'Auto', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $ic = [Windows.Controls.Border]::new(); $ic.Width = 32; $ic.Height = 32; $ic.CornerRadius = [Windows.CornerRadius]::new(16); $ic.Margin = New-Thickness 0 0 12 0; $ic.VerticalAlignment = 'Center'
    $ic.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $lk[0])
    $gl = [Windows.Controls.TextBlock]::new(); $gl.Text = [string][char]$Glyph; $gl.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $gl.FontSize = 15
    $gl.HorizontalAlignment = 'Center'; $gl.VerticalAlignment = 'Center'; $gl.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $lk[1]); $ic.Child = $gl
    [void]$g.Children.Add($ic)
    $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($sp, 1)
    $tt = New-Text ''; $tt.FontWeight = [Windows.FontWeights]::SemiBold; $tt.TextTrimming = 'CharacterEllipsis'
    $st = New-Text '' 'Muted'; $st.TextTrimming = 'CharacterEllipsis'; $st.Margin = New-Thickness 0 1 0 0
    [void]$sp.Children.Add($tt); [void]$sp.Children.Add($st); [void]$g.Children.Add($sp)
    $act = [Windows.Controls.StackPanel]::new(); $act.Orientation = 'Horizontal'; $act.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($act, 2); [void]$g.Children.Add($act)
    if ($Close) {
        $x = [Windows.Controls.Button]::new(); $x.Style = $Window.FindResource('IconBtn'); $x.Content = [string][char]0xE711; $x.Width = 32; $x.Height = 32; $x.Margin = New-Thickness 6 0 0 0
        $x.VerticalAlignment = 'Center'; $x.ToolTip = $CloseTip; $x.Tag = $Close; $x.Add_Click({ param($s, $e) & $s.Tag })
        [Windows.Controls.Grid]::SetColumn($x, 3); [void]$g.Children.Add($x)
    }
    @{ Row = $row; Title = $tt; Sub = $st; Actions = $act; Body = $sp }
}
function Add-NoticeButton($N, [string]$Text, [scriptblock]$Click, [string]$Style = 'ActionBtn', [string]$Tip = '') {
    $b = New-Button $Text $Style; $b.Margin = New-Thickness 6 0 0 0; $b.VerticalAlignment = 'Center'; if ($Tip) { $b.ToolTip = $Tip }
    $b.Add_Click($Click); [void]$N.Actions.Children.Add($b); $b
}
function Update-BgBarVisibility { $Ui.BgBar.Visibility = $(if ($Ui.BgList.Children.Count) { 'Visible' } else { 'Collapsed' }) }
function Set-BgActivity([string]$Key, [string]$Text, [double]$Pct, [string]$Tip, [scriptblock]$Stop) {
    $a = $Activities[$Key]
    if (-not $a) {
        # ligne du pied de page : texte et barre comme l'avancement d'une tâche (StatusText / ProgressBar), bouton à droite
        $row = [Windows.Controls.DockPanel]::new(); $row.Margin = New-Thickness 0 8 0 8; $row.Background = [Windows.Media.Brushes]::Transparent
        $b = New-Button 'Interrompre'; $b.Margin = New-Thickness 12 0 0 0; $b.VerticalAlignment = 'Center'; $b.Visibility = 'Collapsed'
        $b.Add_Click({ param($s, $e) if ($s.Tag) { & $s.Tag } }); [Windows.Controls.DockPanel]::SetDock($b, 'Right'); [void]$row.Children.Add($b)
        $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'
        $tx = New-Text '' 'Muted'; $tx.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($tx)
        $bar = [Windows.Controls.ProgressBar]::new(); Register-IdleBar $bar; $bar.Height = 6; $bar.Margin = New-Thickness 0 6 0 0; $bar.Minimum = 0; $bar.Maximum = 100; $bar.BorderThickness = New-Thickness 0 0 0 0
        $bar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'AccentBrush'); $bar.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'LineBrush')
        [void]$sp.Children.Add($bar); [void]$row.Children.Add($sp)
        [void]$Ui.FooterActs.Children.Add($row)
        $a = @{ Row = $row; Text = $tx; Bar = $bar; Btn = $b }; $Activities[$Key] = $a
        Update-Footer
    }
    # action de la file : rang dans la chaîne ajouté, comme les tâches (tenu à jour par Update-Footer : la file change)
    $a.Raw = $Text; if ($Key -eq (Get-RunJob)) { $Text = (Get-ChainPrefix) + $Text }
    if ($a.Text.Text -ne $Text) { $a.Text.Text = $Text }
    $a.Row.ToolTip = $(if ($Tip) { $Tip } else { $null })
    # 2.0 b36 : NaN = sans barre (attente, file d'attente : rien qui avance)
    $nb = [double]::IsNaN($Pct); $a.Bar.Visibility = $(if ($nb) { 'Collapsed' } else { 'Visible' })
    if (-not $nb) { $a.Bar.IsIndeterminate = $Pct -lt 0; if ($Pct -ge 0) { $a.Bar.Value = [math]::Min([double]100, $Pct) } }
    $a.Btn.Tag = $Stop; $a.Btn.Visibility = $(if ($Stop) { 'Visible' } else { 'Collapsed' })
}
# bandeau « logiciels à mettre à jour » : affiché tant qu'il en reste (hors exclusions), masquable jusqu'au prochain changement du nombre
$UpdBanner = @{ Row = $null; Text = $null; Hidden = ''; Key = ''; N = 0 }
# clé d'une liste de mises à jour : noms et versions disponibles triés ; masquée = aucune entrée nouvelle par rapport à la
# liste vue (une mise à jour faite, donc retirée, ne fait pas réapparaître le bandeau)
function Get-SoftUpdKey($Ups) { (@($Ups | ForEach-Object { '{0}={1}' -f $_.Name, $_.To } | Sort-Object -Unique) -join '|') }
function Test-SoftUpdHidden([string]$Key, [string]$Hidden) {
    if (-not $Hidden -or -not $Key) { return $false }
    $seen = [Collections.Generic.HashSet[string]]::new([string[]]@($Hidden -split '\|'))
    foreach ($k in @($Key -split '\|')) { if (-not $seen.Contains($k)) { return $false } }
    $true
}
function Test-SoftUpdViewShown { [bool]("$($Sync.CurPage)" -eq 'Apps' -and "$($AppsUI.Mode)" -eq 'Upd') }
# mises à jour de logiciels lancées ou en file d'attente (pas une désinstallation, même tâche du worker)
function Test-SoftUpdBusy { [bool](($Sync.Running -and $Sync.Selected -contains 'SoftUpgrade' -and $RunCur.Upd) -or @($RunQueue | Where-Object { $_.Upd }).Count) }
function Update-SoftUpdBanner {
    if (-not $Ui.BgList) { return }
    $ups = @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] }); $n = $ups.Count; $UpdBanner.N = $n
    # bandeau masqué (croix ou « Voir les mises à jour ») tant qu'aucune nouvelle mise à jour n'apparaît : liste des
    # logiciels mémorisée (avant : leur nombre, une mise à jour remplacée par une autre restait masquée ; et le bandeau
    # restait affiché au-dessus de la liste qu'il venait d'ouvrir)
    $UpdBanner.Key = Get-SoftUpdKey $ups
    # 2.0 b22 : liste des mises à jour affichée (onglet Applications > Mettre à jour, par n'importe quel chemin) = vue :
    # bandeau retiré, et pas réaffiché pour les mises à jour trouvées pendant qu'on la regarde
    # 2.0.13 : mises à jour lancées ou en file d'attente : demande faite, bandeau retiré ; de retour seulement pour une nouveauté
    if ($n -and ((Test-SoftUpdViewShown) -or (Test-SoftUpdBusy))) { $UpdBanner.Hidden = $UpdBanner.Key }
    # mode Simple : jamais affiché (même information dans la carte Logiciels de l'Accueil, juste dessous, et son bouton
    # « Voir les mises à jour » faisait passer en mode Expert) ; choix « masqué » gardé pour le retour en Expert
    # 2.0 b36 : ni sur l'Accueil, quel que soit le mode (tuile Logiciels de la vue d'ensemble, juste dessous ; avant : 3 fois
    # « N logiciels à mettre à jour » sur l'Accueil en mode Expert)
    if ("$($OvUI.Mode)" -eq 'Simple' -or "$($Sync.CurPage)" -eq 'Info') {
        if ($UpdBanner.Row) { [void]$Ui.BgList.Children.Remove($UpdBanner.Row); $UpdBanner.Row = $null; Update-BgBarVisibility }
        return
    }
    if (-not $n -or (Test-SoftUpdHidden $UpdBanner.Key $UpdBanner.Hidden)) {
        if ($UpdBanner.Row) { [void]$Ui.BgList.Children.Remove($UpdBanner.Row); $UpdBanner.Row = $null; Update-BgBarVisibility }
        if (-not $n) { $UpdBanner.Hidden = '' }
        return
    }
    if (-not $UpdBanner.Row) {
        $nr = New-NoticeRow 'Info' 0xE895 { $UpdBanner.Hidden = $UpdBanner.Key; Update-SoftUpdBanner } 'Masquer jusqu''à la prochaine mise à jour trouvée'
        [void](Add-NoticeButton $nr 'Voir les mises à jour' { $UpdBanner.Hidden = $UpdBanner.Key; Update-SoftUpdBanner; Show-Page 'Apps'; Set-AppsMode 'Upd' } 'PrimaryBtn')
        $Ui.BgList.Children.Insert(0, $nr.Row); $UpdBanner.Row = $nr.Row; $UpdBanner.Text = $nr.Title; $UpdBanner.Sub = $nr.Sub
    }
    $names = @(foreach ($u in $ups) { $u.Name })
    $UpdBanner.Text.Text = '{0} {1}' -f $n, (Get-Plural $n 'logiciel à mettre à jour' 'logiciels à mettre à jour')
    $UpdBanner.Sub.Text = $names -join ', '
    $UpdBanner.Row.ToolTip = ($names -join "`n")
    $Ui.BgBar.Visibility = 'Visible'
}
# erreur lisible : codes Windows courants (HRESULT) traduits, le code reste en fin de texte pour le support
$HresultText = @{
    '8024002E' = 'Windows Update est désactivé sur ce PC'
    '8024001E' = 'le service Windows Update s''est arrêté'
    '80240034' = 'téléchargement en échec'
    '8024402C' = 'serveur de mises à jour injoignable (pas de connexion Internet ou proxy)'
    '80072EE7' = 'nom du serveur introuvable (pas de connexion Internet ou DNS)'
    '80072EFD' = 'connexion au serveur impossible'
    '80072EE2' = 'le serveur ne répond pas (délai dépassé)'
    '80070005' = 'accès refusé par Windows'
    '80070002' = 'fichier introuvable'
    '80070003' = 'dossier introuvable'
    '80070070' = 'espace disque insuffisant'
    '800704C7' = 'opération annulée'
    '80240022' = 'aucune mise à jour applicable'
}
function Format-ErrorText([string]$Msg) {
    $m = [regex]::Match($Msg, '\(?\s*Exception from HRESULT:\s*0x([0-9A-Fa-f]{8})\s*\)?')
    if (-not $m.Success) { return $Msg.Trim() }
    $code = $m.Groups[1].Value.ToUpper(); $txt = $HresultText[$code]
    $rest = $Msg.Remove($m.Index, $m.Length).Trim().TrimEnd(':', ' ', '.')
    $what = $(if ($txt) { $txt } else { 'erreur Windows' })
    $(if ($rest) { '{0} : {1}' -f $rest, $what } else { $what }) + (' (code 0x{0})' -f $code)
}
# Bandeau d'erreur : dernière erreur (texte complet en infobulle), « Voir le journal », « Signaler », croix ; erreurs
# suivantes comptées. Visible depuis tous les onglets, ne bloque rien.
$ErrBanner = @{ Row = $null; N = 0 }
function Close-ErrorBanner {
    if (-not $ErrBanner.Row) { return }
    [void]$Ui.BgList.Children.Remove($ErrBanner.Row); $ErrBanner.Row = $null; $ErrBanner.N = 0; Update-BgBarVisibility
}
function Show-ErrorBanner([string]$Msg) {
    if (-not $Ui.BgList) { return }
    if (-not $ErrBanner.Row) {
        $nr = New-NoticeRow 'Err' 0xE783 { Close-ErrorBanner } 'Fermer'
        [void](Add-NoticeButton $nr 'Voir le journal' { Show-Page 'Log' })
        # rapport anonymisé à copier ou à envoyer sur GitHub (95b-rapport-erreur)
        [void](Add-NoticeButton $nr 'Signaler' { Show-ErrorReport "$($ErrBanner.Last)" } 'ActionBtn' 'Envoyer un rapport de cette erreur pour qu''elle soit corrigée')
        $Ui.BgList.Children.Insert(0, $nr.Row); $ErrBanner.Row = $nr.Row; $ErrBanner.Text = $nr.Title; $ErrBanner.Sub = $nr.Sub
    }
    $ErrBanner.N++; $ErrBanner.Last = $Msg
    $ErrBanner.Text.Text = Format-ErrorText $Msg
    $ErrBanner.Sub.Text = $(if ($ErrBanner.N -gt 1) { 'Et {0} autre{1} erreur{1} depuis l''ouverture : détail dans le Journal' -f ($ErrBanner.N - 1), $(if ($ErrBanner.N -gt 2) { 's' } else { '' }) } else { 'Le reste de l''application fonctionne ; détail dans le Journal' })
    $ErrBanner.Row.ToolTip = $Msg
    $Ui.BgBar.Visibility = 'Visible'
}# Surveillance de l'interface : un fil de fond vérifie toutes les 500 ms que la fenêtre répond (battement posé par le
# minuteur de l'interface) ; blocage de plus de 2 s consigné avec l'étape en cours (avertissement, erreur au-delà de
# 10 s), pour repérer et corriger chaque traitement trop long fait dans l'interface.
# Horloge monotone partagée (Stopwatch, $Sync.UiWatch) : un changement d'heure (synchronisation, heure d'hiver) n'est plus
# un blocage. Le fil de surveillance contrôle aussi son propre retard : en retard lui-même (veille, veille moderne,
# processus suspendu ou privé de processeur), ce n'est pas un blocage de l'interface ; les battements d'avant sont
# ignorés jusqu'au suivant (numéro d'époque).
$Sync.UiWatch = [Diagnostics.Stopwatch]::StartNew()
$WatchdogScript = @'
$sw = $Sync.UiWatch; $prev = $sw.Elapsed.TotalSeconds
while (-not $Sync.InfoStop) {
    Start-Sleep -Milliseconds 500
    $now = $sw.Elapsed.TotalSeconds; $gap = $now - $prev; $prev = $now
    if ($gap -gt 1.5) { $Sync.UiPingEpoch = 1 + [int]$Sync.UiPingEpoch; continue }
    $p = $Sync.UiPingT; if ($null -eq $p -or [int]$Sync.UiPingEpochSeen -ne [int]$Sync.UiPingEpoch) { continue }
    if ($now - $p -gt 2 -and -not $Sync.UiFreeze) { $Sync.UiFreeze = @{ Start = $p; Step = "$($Sync.UiStep)"; Page = "$($Sync.ShownPage)"; Last = "$($Sync.UiLast)" } }
}
'@
function Watch-UiFreeze {
    $now = $Sync.UiWatch.Elapsed.TotalSeconds; $f = $Sync.UiFreeze
    if ($f) {
        $Sync.UiFreeze = $null; $d = $now - [double]$f.Start
        # blocages de l'interface : plus signalés à l'écran (ni Journal ni bandeau), demande de l'utilisateur ; consignés dans
        # le fichier journal seulement, avec l'étape en cours, l'onglet, l'état de la fenêtre et la dernière étape terminée
        try {
            Write-FileLog ('Interface bloquée {0:N1} s ({1} ; onglet {2} ; fenêtre {3} ; dernière étape terminée : {4})' -f $d,
                $(if ($f.Step) { $f.Step } else { 'hors minuteur, opération non repérée' }), $(if ($f.Page) { $f.Page } else { '-' }),
                $(if (-not $Window.IsVisible) { 'masquée' } elseif ($Window.WindowState -eq 'Minimized') { 'réduite' } else { 'affichée' }),
                $(if ($f.Last) { $f.Last } else { '-' })) $(if ($d -gt 10) { 'ERROR' } else { 'WARN' })
        } catch { $null = $_ }
    }
    # passage du minuteur : plus aucune opération en cours (clic ou touche repérés avant, terminés)
    $Sync.UiPingT = $now; $Sync.UiPingEpochSeen = [int]$Sync.UiPingEpoch; $Sync.UiStep = ''
}
# opération du fil d'interface hors minuteur (clic, touche) : repérée pour le message de blocage (fichier seulement) ;
# gestionnaires « tunnel » de la fenêtre, exécutés avant ceux des boutons, remis à vide par le passage suivant du minuteur
$Window.AddHandler([Windows.UIElement]::PreviewMouseLeftButtonDownEvent, [Windows.Input.MouseButtonEventHandler]{
    param($s, $e)
    try {
        $o = $e.OriginalSource; $n = 0
        while ($o -and -not ($o -is [Windows.Controls.Primitives.ButtonBase]) -and $n -lt 40) {
            $o = $(if ($o -is [Windows.Media.Visual] -or $o -is [Windows.Media.Media3D.Visual3D]) { [Windows.Media.VisualTreeHelper]::GetParent($o) } elseif ($o -is [Windows.DependencyObject]) { [Windows.LogicalTreeHelper]::GetParent($o) } else { $null }); $n++
        }
        if ($o -is [Windows.Controls.Primitives.ButtonBase]) {
            $Sync.UiStep = 'clic sur « {0} » (onglet {1})' -f $(if ($o.Content -is [string]) { $o.Content } elseif ($o.ToolTip -is [string]) { $o.ToolTip } elseif ($o.Name) { $o.Name } else { $o.GetType().Name }), $Sync.ShownPage
        }
    } catch { $null = $_ }
}, $true)
$Window.Add_PreviewKeyDown({ param($s, $e) $Sync.UiStep = 'touche {0} (onglet {1})' -f $e.Key, $Sync.ShownPage })
function Remove-BgActivity([string]$Key) {
    $a = $Activities[$Key]; if (-not $a) { return }
    [void]$Ui.FooterActs.Children.Remove($a.Row); $Activities.Remove($Key)
    Update-Footer
}

# ---- BitLocker
$BlWatch = @{ Timer = $null; Was = $null }
$BlPollScript = @'
try { $v = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop; $Sync.BlPoll = @{ St = "$($v.VolumeStatus)"; Pct = [double]$v.EncryptionPercentage } }
catch { $Sync.BlPoll = @{ Err = $_.Exception.Message } }
'@
function Start-BlWatch {
    if ($BlWatch.Timer -and $BlWatch.Timer.IsEnabled) { return }
    if (-not $BlWatch.Timer) {
        # relevé toutes les 10 s, toutes les 60 s fenêtre masquée ou réduite (avant : toutes les 4 s, un runspace et le module
        # BitLocker chargés à chaque relevé pendant les heures du chiffrement)
        $BlWatch.Timer = [Windows.Threading.DispatcherTimer]::new(); $BlWatch.Timer.Interval = [TimeSpan]::FromSeconds(10)
        $BlWatch.Timer.Add_Tick({
            $BlWatch.N = 1 + [int]$BlWatch.N
            $hid = -not $Window.IsVisible -or $Window.WindowState -eq 'Minimized'
            if ($hid -and $BlWatch.N % 6) { return }
            if (-not $BgJobs.ContainsKey('BlPoll')) { Start-BgJob 'BlPoll' $BlPollScript }
        })
    }
    $BlWatch.Timer.Start(); if (-not $BgJobs.ContainsKey('BlPoll')) { Start-BgJob 'BlPoll' $BlPollScript }
}
$BgJobDone['BlPoll'] = {
    $p = $Sync.BlPoll; $vol = $env:SystemDrive
    # lecture en échec 3 fois de suite : suivi arrêté (avant : une tâche relancée toutes les 4 s sans fin)
    if (-not $p -or $p.Err) {
        $BlWatch.Err = 1 + [int]$BlWatch.Err
        if ($BlWatch.Err -ge 3) { $BlWatch.Timer.Stop(); $BlWatch.Err = 0; Remove-BgActivity 'BitLocker'; Write-Ignored 'Suivi du chiffrement BitLocker' $(if ($p) { $p.Err } else { 'tâche interrompue' }) }
        return
    }
    $BlWatch.Err = 0
    $txt = $null; $pct = 0
    # états « en pause » : EncryptionPaused / DecryptionPaused (noms de Get-BitLockerVolume ; « Suspended », seuls testés
    # avant, n'existent pas : une pause arrêtait le suivi comme une fin)
    switch -Regex ($p.St) {
        '^EncryptionInProgress$' { $pct = $p.Pct; $txt = 'BitLocker ({0}) : chiffrement en cours  ·  {1:N1} %' -f $vol, $pct }
        '^DecryptionInProgress$' { $pct = 100 - $p.Pct; $txt = 'BitLocker ({0}) : déchiffrement en cours  ·  {1:N1} % effectué' -f $vol, $pct }
        '^Encryption(Paused|Suspended)$' { $pct = $p.Pct; $txt = 'BitLocker ({0}) : chiffrement en pause à {1:N1} % (reprise automatique par Windows)' -f $vol, $pct }
        '^Decryption(Paused|Suspended)$' { $pct = 100 - $p.Pct; $txt = 'BitLocker ({0}) : déchiffrement en pause à {1:N1} % effectué' -f $vol, $pct }
    }
    if ($txt) {
        $BlWatch.Was = $p.St
        Set-BgActivity 'BitLocker' $txt $pct 'Avancement réel du volume système, relu toutes les 10 secondes. Le PC reste utilisable ; un redémarrage ne fait que mettre en pause.' $null
        $ps = $(if ($p.St -match 'Paused|Suspended') { 'en pause' } else { 'en cours' })
        if ($InfoUI.BlValue) { $InfoUI.BlValue.Text = $(if ($p.St -like 'Encryption*') { 'chiffrement {0} ({1:N1} %)' -f $ps, $p.Pct } else { 'déchiffrement {0} ({1:N1} % restant chiffré)' -f $ps, $p.Pct }) }
        return
    }
    # terminé (FullyEncrypted / FullyDecrypted) : fin du suivi
    $BlWatch.Timer.Stop(); Remove-BgActivity 'BitLocker'
    if ($BlWatch.Was) {
        $m = $(if ($p.St -eq 'FullyEncrypted') { "BitLocker ($vol) : chiffrement terminé." } else { "BitLocker ($vol) : déchiffrement terminé." })
        Write-UiLog $m 'OK'; Add-SessionEvent 'Sécurité' "BitLocker ($vol)" $(if ($p.St -eq 'FullyEncrypted') { 'chiffrement terminé' } else { 'déchiffrement terminé' }) 'ok'
        try { Send-AppNotification 'BitLocker' $m 'Info' } catch { Write-Ignored 'Notification BitLocker' $_ }
        $BlWatch.Was = $null; Start-DiagCollector
    }
}

# ---- analyse antivirus (temps écoulé, Defender interrompable)
# 2.0 b36 : MpCmdRun de la plateforme à jour (Get-MpCmdRun, 82d-menaces), comme la fenêtre des menaces (avant : celui de
# Program Files seulement, parfois ancien)
function Start-AvActivity {
    $Sync.AvCancel = $false
    if (-not $script:AvTimer) {
        $script:AvTimer = [Windows.Threading.DispatcherTimer]::new(); $script:AvTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:AvTimer.Add_Tick({ Update-AvActivity })
    }
    $script:AvTimer.Start(); Update-AvActivity
}
function Update-AvActivity {
    if (-not $BgJobs.ContainsKey('AvScan')) { $script:AvTimer.Stop(); Remove-BgActivity 'AvScan'; return }
    $el = [DateTime]::Now - $Sync.AvScanStart
    $txt = 'Analyse {0} {1} {2}  ·  {3:hh\:mm\:ss} écoulées' -f $Sync.AvScanLabel, $Sync.AvScanName, $(if ($Sync.AvCancel) { 'en cours d''arrêt' } else { 'en cours' }), $el
    if (-not $script:AvMp) { $script:AvMp = Get-MpCmdRun }
    $stop = $(if ($Sync.AvScanName -eq 'Microsoft Defender' -and -not $Sync.AvCancel -and (Test-Path -LiteralPath $script:AvMp)) { { Stop-AvScan } } else { $null })
    Set-BgActivity 'AvScan' $txt -1 ("$($Sync.AvScanName) ne publie pas d'avancement exploitable pour une analyse en cours : seul le temps écoulé réel est affiché (aucun pourcentage estimé). Résultat à la fin de l'analyse.") $stop
}
function Stop-AvScan {
    if (-not (Confirm-Action "Interrompre l'analyse $($Sync.AvScanLabel) Microsoft Defender ?")) { return }
    $Sync.AvCancel = $true; Update-AvActivity
    try { Start-Process -FilePath (Get-MpCmdRun) -ArgumentList '-Scan', '-Cancel' -WindowStyle Hidden -ErrorAction Stop; Write-UiLog 'Microsoft Defender : interruption de l''analyse demandée.' 'WARN' }
    catch { Write-UiLog "Microsoft Defender : interruption impossible - $($_.Exception.Message)" 'ERROR'; $Sync.AvCancel = $false }
}
