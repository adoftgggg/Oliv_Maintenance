$RepairFile = Join-Path (Get-LogPath 'Etat') 'reparation.json'
function Update-RepairButton {
    $n = @($RepDism, $RepSfc, $RepChk | Where-Object { $_.IsChecked }).Count
    $Ui.RepairScanBtn.IsEnabled = $n -gt 0
    $Ui.RepairFixBtn.IsEnabled  = $n -gt 0
    $t = $null; $sfx = ''
    if (Test-Path -LiteralPath $RepairFile) {
        try {
            $j = Get-Content -LiteralPath $RepairFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $t = [DateTime]::Parse("$($j.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
            $st = "$($j.Status)".ToLower()
            if ($st -and $st -notin 'terminé', 'interrompu', 'erreur', 'échec') { $st = 'interrompu' }
            # verdict des outils (« image saine », « fichiers réparés ») quand ils en ont donné un
            $sfx = '{0} : {1}{2}' -f "$($j.Mode)".ToLower(), $j.Tools, $(if ("$($j.Note)") { " - $($j.Note)" }) + $(if ($st -and $st -ne 'terminé') { " - $st" })
            $Ui.RepairLast.ToolTip = 'Dernière exécution : {0:dd/MM/yyyy HH:mm:ss} - {1} : {2} - {3}' -f $t, $j.Mode, $j.Tools, $j.Status
        } catch { Write-Ignored 'Lecture de la dernière réparation' $_ }
    }
    $Ui.RepairLast.Text = (Format-LastStamp 'Dernière exécution' $t $sfx).Replace("`n", ' le ')
    $Ui.RepairStatus.Text = $(if ($n) { "$n $(Get-Plural $n 'outil sélectionné' 'outils sélectionnés')" } else { 'Sélectionner au moins un outil' })
}
$RepairAfter = { Update-RepairButton }
# ordre affiché = ordre d'exécution : DISM répare d'abord le magasin de composants, puis SFC s'en sert pour réparer
# les fichiers système (ordre recommandé par Microsoft, KB929833), CHKDSK programmé en dernier
# 2.0 b10 : une tuile par outil (nom, rôle, durée), cochée = bordure et fond d'accent ; clic n'importe où sur la tuile
function Set-RepairTileLook($B) {
    $on = [bool]$B.Tag.Check.IsChecked
    $B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($on) { 'AccentBrush' } else { 'LineBrush' }))
    $B.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($on) { 'AccentSoftBrush' } else { 'InputBrush' }))
}
$RepairTileLook = { param($s, $e) Set-RepairTileLook $s.Parent.Parent }
function New-RepairTile($Parent, [string]$Label, [string]$Desc, [string]$Time, [string]$Tip, [scriptblock]$After) {
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(10); $b.BorderThickness = New-Thickness 1.5 1.5 1.5 1.5
    $b.Padding = New-Thickness 12 10 10 10; $b.Margin = New-Thickness 0 0 8 0; $b.Cursor = [Windows.Input.Cursors]::Hand; $b.ToolTip = $Tip
    [Windows.Controls.ToolTipService]::SetShowDuration($b, 30000)
    $g = [Windows.Controls.Grid]::new()
    foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }; [void]$g.ColumnDefinitions.Add($cd) }
    foreach ($i in 0..2) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    $n = New-Text $Label; $n.FontWeight = [Windows.FontWeights]::SemiBold; $n.TextWrapping = 'Wrap'; $n.VerticalAlignment = 'Center'
    $cb = New-CheckBox $null $false $After; $cb.Margin = New-Thickness 8 0 0 0; $cb.VerticalAlignment = 'Top'
    $d = New-Text $Desc 'Muted'; $d.TextWrapping = 'Wrap'; $d.Margin = New-Thickness 0 4 0 0
    $tm = New-Text $Time 'Muted'; $tm.FontSize = 11.5; $tm.Margin = New-Thickness 0 4 0 0
    [Windows.Controls.Grid]::SetColumn($cb, 1)
    foreach ($x in $d, $tm) { [Windows.Controls.Grid]::SetColumnSpan($x, 2) }
    [Windows.Controls.Grid]::SetRow($d, 1); [Windows.Controls.Grid]::SetRow($tm, 2)
    foreach ($x in $n, $cb, $d, $tm) { [void]$g.Children.Add($x) }
    $b.Child = $g
    $b.Tag = @{ Check = $cb; After = $After }
    $b.Add_MouseLeftButtonUp($HoverToggleUp)
    $cb.Add_Checked($RepairTileLook); $cb.Add_Unchecked($RepairTileLook)
    Set-RepairTileLook $b
    [void]$Parent.Children.Add($b)
    $cb
}
$RepDism = New-RepairTile $Ui.RepairList 'Image de Windows' 'Répare la réserve de fichiers sains de Windows' '10 à 20 min' 'Outil DISM de Windows. Réparer : les fichiers abîmés sont remplacés par ceux de Microsoft (connexion Internet nécessaire). Fait en premier : les fichiers de Windows sont ensuite réparés à partir de cette réserve.' $RepairAfter
$RepSfc  = New-RepairTile $Ui.RepairList 'Fichiers de Windows' 'Remplace les fichiers abîmés' '5 à 15 min' 'Outil SFC de Windows. Réparer : chaque fichier abîmé est remplacé par un fichier sain de l''image de Windows.' $RepairAfter
$RepChk  = New-RepairTile $Ui.RepairList 'Disque' 'Corrige les erreurs du disque' 'au prochain démarrage' 'Outil CHKDSK de Windows, sur le disque système. Analyser : état du disque, tout de suite. Réparer : vérification complète au prochain démarrage du PC.' $RepairAfter
Update-RepairButton

$LastRunFile = Join-Path (Get-LogPath 'Etat') 'dernieres-actions.json'
$LastRunIds  = [ordered]@{ Optimize = 'OptimizeStatus'; WuReset = 'WuResetStatus'; NetReset = 'NetResetStatus'; SpoolReset = 'SpoolResetStatus'; TimeSync = 'TimeSyncStatus'; StoreReset = 'StoreResetStatus'; GpuReset = 'GpuResetStatus'; NetCheck = 'NetCheckStatus'; GpForce = 'GpForceStatus'; AadReset = 'AadResetStatus' }
# dates lues dans le fichier, sinon sa version précédente (.bak) ; Ok faux si aucun n'est lisible
function Read-LastRunState {
    $st = Read-JsonState $LastRunFile 'Lecture des derniers passages'
    $h = @{}; if ($st.Data) { foreach ($p in $st.Data.PSObject.Properties) { $h[$p.Name] = $p.Value } }
    @{ Ok = $st.Ok; Runs = $h }
}
function Get-LastRun { (Read-LastRunState).Runs }
# fichier illisible : pas de réécriture avec la seule nouvelle date (toutes les autres auraient été perdues)
function Save-LastRun([string]$Id, [string]$Status) {
    $st = Read-LastRunState; if (-not $st.Ok) { return }
    $h = $st.Runs
    $h[$Id] = [pscustomobject]@{ Time = [DateTime]::Now.ToString('o'); Status = $Status }
    try {
        Write-FileAtomic $LastRunFile (ConvertTo-Json -InputObject ([pscustomobject]$h))
    } catch {
        Write-Ignored 'Enregistrement des derniers passages' $_
    }
}
# état réel de tâches d'une exécution d'après leur bilan ($Sync.TaskResults) ; tâche jamais lancée : état de l'exécution.
# Avant : « Terminé » pour toutes, même en échec
function Get-TaskState($Results, [string[]]$Ids, [string]$Run) {
    $l = @($Results | Where-Object { $_ -and $Ids -contains "$($_.Id)" })
    if (@($l | Where-Object { $_.Cancel }).Count) { return 'Interrompu' }
    if (@($l | Where-Object { $_.Err }).Count) { return 'Échec' }
    if ($l.Count -lt $Ids.Count -and $Run -notlike 'Terminé*') { return $Run }
    'Terminé'
}
$LastRunTips = @{
    Optimize   = 'SSD : blocs libérés signalés au disque. Disque dur : fichiers regroupés (défragmentation).'
    WuReset    = "Répare Windows Update ou l'image de Windows selon l'erreur, puis réessaie la mise à jour en échec."
    NetCheck   = "Tester ne change rien au PC.`nRéparer vide la mémoire des adresses (DNS) et remet à neuf la connexion de Windows : redémarrage nécessaire."
    SpoolReset = "Documents en attente supprimés, puis service d'impression redémarré."
    TimeSync   = "Heure prise sur le serveur de l'entreprise, sinon sur Internet (time.windows.com si aucune source n'est réglée)."
    GpForce    = 'Peut prendre plusieurs minutes. Déconnexion ou redémarrage demandé par un réglage : à faire ensuite.'
    AadReset   = 'Outlook, Teams et Office fermés, connexion au compte professionnel oubliée par le PC. Courriels et fichiers gardés.'
    StoreReset = 'Store fermé, fichiers temporaires supprimés. Applications et compte gardés.'
    GpuReset   = "Pilote de la carte graphique redémarré : l'écran s'éteint quelques secondes."
}
# date de dernière exécution en pastille courte (2.0 b10) : « il y a 2 jours », « jamais lancé », suivie de l'état s'il
# n'est pas « terminé » (« il y a 3 min · interrompu »)
function Format-LastChip($Time, [string]$Suffix = '', [string]$None = 'jamais lancé') {
    if ($null -eq $Time) { return $None }
    (Format-OvAge $Time) + $(if ($Suffix) { " · $Suffix" } else { '' })
}
function Update-LastRun {
    $h = Get-LastRun
    foreach ($id in $LastRunIds.Keys) {
        $tb = $Ui[$LastRunIds[$id]]
        $tb.Text = "$($tb.Tag)"
        $row = $tb.Parent.Parent.Parent
        # connexion : test et réparation dans la même carte, une seule infobulle
        if ($LastRunTips[$id]) { $row.ToolTip = $LastRunTips[$id] }
        [Windows.Controls.ToolTipService]::SetShowDuration($row, 30000)
        $t = $null; $st = ''
        if ($h.ContainsKey($id)) {
            try {
                $t = [DateTime]::Parse("$($h[$id].Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
                $st = "$($h[$id].Status)".ToLower()
            } catch {}
        }
        $Ui["${id}Last"].Text = Format-LastChip $t $(if ($st -ne 'terminé') { $st } else { '' }) $(if ($id -eq 'NetReset') { 'jamais lancée' } else { 'jamais lancé' })
        $Ui["${id}Last"].ToolTip = $(if ($t) { 'Dernière exécution : {0:dd/MM/yyyy HH:mm}' -f $t } else { $null })
    }
}
Update-LastRun

function Update-ReportStatus {
    foreach ($r in @(@{ Dir = $LogCats.Disques; Filter = '*_SMART_*.txt'; Btn = $Ui.SmartOpenBtn; Last = $Ui.SmartLast },
                     @{ Dir = $LogCats.Disques; Filter = '*_batterie_*.html'; Btn = $Ui.BatteryOpenBtn; Last = $Ui.BatteryLast })) {
        $f = Get-ChildItem -LiteralPath (Join-Path $LogDir $r.Dir) -Filter $r.Filter -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $r.Btn.IsEnabled = [bool]$f; $r.Btn.Visibility = $(if ($f) { 'Visible' } else { 'Collapsed' })
        $r.Btn.Tag = $(if ($f) { $f.FullName } else { $null })
        $r.Last.Text = Format-LastChip $(if ($f) { $f.LastWriteTime } else { $null }) '' 'aucun rapport'
        $r.Last.ToolTip = $(if ($f) { 'Dernier rapport : {0:dd/MM/yyyy HH:mm}' -f $f.LastWriteTime } else { $null })
    }
}
Update-ReportStatus

function Update-LogStatistic {
    $all = @(Get-LogFile 0); $old = @(Get-LogFile 30)
    $sa = [double]0; foreach ($f in $all) { $sa += $f.Length }
    $so = [double]0; foreach ($f in $old) { $so += $f.Length }
    $Ui.LogStats.Text = $(if (-not $all.Count) { 'Journaux et rapports : aucun fichier' }
        else { 'Journaux et rapports : {0} {1}, {2}  ·  {3}' -f $all.Count, (Get-Plural $all.Count 'fichier' 'fichiers'), (Format-SizeUi $sa), $(if ($old.Count) { 'dont {0} de plus de 30 jours ({1})' -f $old.Count, (Format-SizeUi $so) } else { 'aucun de plus de 30 jours' }) })
    $Ui.LogPurgeOld.IsEnabled = $old.Count -gt 0
    $Ui.LogPurgeAll.IsEnabled = $all.Count -gt 0
    $Ui.LogPurgeOld.ToolTip = $(if ($old.Count) { 'Supprimer les journaux et rapports de plus de 30 jours ({0})' -f (Format-SizeUi $so) } else { 'Aucun journal ni rapport de plus de 30 jours' })
    $Ui.LogPurgeAll.ToolTip = $(if ($all.Count) { 'Supprimer tous les journaux et rapports ({0})' -f (Format-SizeUi $sa) } else { 'Aucun journal ni rapport' })
    @{ All = $all.Count; Old = $old.Count; OldSize = $so }
}
function Remove-LogFile([int]$Days) {
    $files = @(Get-LogFile $Days)
    if ($files.Count -eq 0) { return }
    $size = [double]0; foreach ($f in $files) { $size += $f.Length }
    $one = $files.Count -lt 2
    $what = if ($Days -gt 0) { "de plus de $Days jours" } elseif ($one) { 'existant' } else { 'existants (tous types, rapports SMART et batterie compris)' }
    if (-not (Confirm-Action ("{0} {1} ({2}) ?`n`nSuppression définitive. Les fichiers internes de l'application sont conservés." -f $(if ($one) { 'Supprimer le seul journal ou rapport' } else { "Supprimer les $($files.Count) journaux et rapports" }), $what, (Format-SizeUi $size)))) {
        return
    }
    # taille comptée sur les fichiers réellement supprimés ; échecs (fichier ouvert, droits) signalés avec le premier motif
    $n = 0; $size = [double]0; $ko = 0; $why = ''
    foreach ($f in $files) {
        $len = $f.Length
        try { $f.Delete(); $n++; $size += $len } catch { $ko++; if (-not $why) { $why = $_.Exception.Message } }
    }
    Write-UiLog ('{0} {1} ({2}).' -f $n, (Get-Plural $n 'fichier supprimé' 'fichiers supprimés'), (Format-SizeUi $size)) 'OK'
    if ($ko) { Write-UiLog ('{0} {1} : {2}' -f $ko, (Get-Plural $ko 'fichier non supprimé' 'fichiers non supprimés'), $why) 'WARN' }
    Add-SessionEvent 'Journaux' $(if ($Days -gt 0) { "Journaux de plus de $Days jours" } else { 'Tous les journaux' }) ('{0} {1} ({2}){3}' -f $n, (Get-Plural $n 'fichier supprimé' 'fichiers supprimés'), (Format-SizeUi $size), $(if ($ko) { ", $ko en échec" } else { '' })) $(if ($ko) { 'warn' } else { 'ok' })
    [void](Update-LogStatistic); Update-ReportStatus
}
$LogStart = Update-LogStatistic
if ($LogStart.Old -gt 0) {
    Write-UiLog ('{0} {1} de plus de 30 jours ({2}) : suppression proposée dans l''onglet Journal (Supprimer les journaux de plus de 30 jours).' -f $LogStart.Old, (Get-Plural $LogStart.Old 'journal' 'journaux'), (Format-SizeUi $LogStart.OldSize)) 'APP'
}
$Ui.LogPurgeOld.Add_Click({ Remove-LogFile 30 })
$Ui.LogPurgeAll.Add_Click({ Remove-LogFile 0 })
# un seul bouton « Supprimer des journaux... » : menu des 2 suppressions (état et détail repris des boutons d'origine)
$Ui.LogPurgeMenu.Add_Click({
    $m = [Windows.Controls.ContextMenu]::new()
    foreach ($b in $Ui.LogPurgeOld, $Ui.LogPurgeAll) {
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $b.Content; $mi.IsEnabled = $b.IsEnabled; $mi.ToolTip = $b.ToolTip; $mi.Tag = $b
        $mi.Add_Click({ param($s, $e) $s.Tag.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)) })
        [void]$m.Items.Add($mi)
    }
    $m.PlacementTarget = $Ui.LogPurgeMenu; $m.Placement = 'Bottom'; $m.IsOpen = $true
})

# ---------- Suivi d'une réparation (DISM, SFC, CHKDSK) : fenêtre à part, ouverte par un clic sur l'avancement du pied de page
# (avant : renvoi au Journal, illisible pendant une opération). La fermer n'arrête rien. Lignes de l'outil : $RunTail, rempli
# par Receive-LogQueue
$RepWin = @{ Win = $null }
function Test-RepairRun { [bool]($Sync.Running -and (@($Sync.Selected | Where-Object { "$_" -match '^(Dism|Sfc|Chk)' }).Count -or "$($Sync.ChildName)" -in 'DISM', 'SFC')) }
# étapes de l'exécution : terminées (avec leur verdict), en cours, en attente
function Get-RepairStep([string[]]$Ids, [int]$Idx, $Results, $Labels, [bool]$Running) {
    $k = 0
    foreach ($id in $Ids) {
        $k++; $r = @($Results | Where-Object { $_ -and "$($_.Id)" -eq $id })[-1]
        $s = $(if ($r) { if ($r.Cancel) { 'stop' } elseif ($r.Err) { 'fail' } elseif ($r.Warn) { 'warn' } else { 'ok' } } elseif ($Running -and $k -eq $Idx) { 'run' } elseif ($Running) { 'wait' } else { 'stop' })
        $t = switch ($s) { 'ok' { 'terminé' } 'warn' { 'à vérifier' } 'fail' { 'en échec' } 'stop' { 'interrompu' } 'run' { 'en cours' } default { 'en attente' } }
        if ($r -and "$($r.Verdict)" -and $s -ne 'stop') { $t = "$($r.Verdict)" }
        @{ Id = $id; Label = $(if ("$($Labels[$id])") { "$($Labels[$id])" } else { $id }); State = $s; Text = $t }
    }
}
function Show-RepairWindow {
    if ($RepWin.Win) { [void]$RepWin.Win.Activate(); return }
    $x = [xml]@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Réparation de Windows" Width="680" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        ShowInTaskbar="False" Background="{DynamicResource PanelBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True">
  <DockPanel>
    <Border DockPanel.Dock="Bottom" Background="{DynamicResource SideBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,1,0,0" Padding="24,14,24,14">
      <DockPanel LastChildFill="True">
        <StackPanel x:Name="Btns" DockPanel.Dock="Right" Orientation="Horizontal"/>
        <TextBlock x:Name="Note" Text="Fermer cette fenêtre n'arrête rien." Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextWrapping="Wrap"/>
      </DockPanel>
    </Border>
    <StackPanel Margin="24,20,24,20">
      <DockPanel>
        <TextBlock x:Name="Pct" DockPanel.Dock="Right" FontSize="28" FontWeight="SemiBold" VerticalAlignment="Center" Margin="16,0,0,0"/>
        <StackPanel VerticalAlignment="Center">
          <TextBlock x:Name="Head" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
          <TextBlock x:Name="Sub" Foreground="{DynamicResource MutedBrush}" Margin="0,3,0,0" TextWrapping="Wrap"/>
        </StackPanel>
      </DockPanel>
      <ProgressBar x:Name="Bar" Height="8" Margin="0,14,0,0" Minimum="0" Maximum="100" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource LineBrush}" BorderThickness="0"/>
      <StackPanel x:Name="Steps" Margin="0,18,0,0"/>
      <Button x:Name="More" Style="{DynamicResource ActionBtn}" HorizontalAlignment="Left" Margin="0,10,0,0"/>
      <TextBox x:Name="Out" Height="230" Margin="0,10,0,0" Visibility="Collapsed" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12" Padding="10,8,10,8"
               Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" BorderBrush="{DynamicResource LineBrush}"/>
    </StackPanel>
  </DockPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $w.Resources.MergedDictionaries.Add($Window.Resources); $w.Owner = $Window
    if ($AppIcon) { $w.Icon = $AppIcon }; Add-WindowAnim $w; Set-DialogLook $w 680 0
    foreach ($n in 'Btns', 'Note', 'Pct', 'Head', 'Sub', 'Bar', 'Steps', 'More', 'Out') { $RepWin[$n] = $w.FindName($n) }
    Register-IdleBar $RepWin.Bar
    # détails affichés ou réduits : la fenêtre suit (hauteur au contenu) ; choix gardé pour la fois suivante
    $RepWin.Open = "$(Get-RegValue $TrayKey 'DetailsReparation')" -eq '1'; Set-RepairDetail
    $RepWin.More.Add_Click({
        # agrandie ou réduite autour de son centre, toujours entière à l'écran
        # (décalée faute de place une fois agrandie : revient à son centre d'avant en la réduisant, sauf déplacée à la main)
        $w = $RepWin.Win; if ($null -eq $RepWin.Mid -or [math]::Abs($w.Top - $RepWin.Put) -gt 2) { $RepWin.Mid = $w.Top + $w.ActualHeight / 2 }
        $RepWin.Open = -not $RepWin.Open; Set-RepairDetail; $w.UpdateLayout()
        $w.Top = $RepWin.Mid - $w.ActualHeight / 2; Set-RepairInScreen
        try { Set-RegValue $TrayKey 'DetailsReparation' ([int]$RepWin.Open) } catch { Write-Ignored 'Détails de la réparation' $_ } })
    $RepWin.Stop = New-Button 'Interrompre' 'WarnBtn'; $RepWin.Stop.MinWidth = 96; $RepWin.Stop.Add_Click($AbortClick); [void]$RepWin.Btns.Children.Add($RepWin.Stop)
    $cl = New-Button 'Fermer' 'PrimaryBtn'; $cl.MinWidth = 96; $cl.Margin = New-Thickness 8 0 0 0; $cl.IsCancel = $true; $cl.Add_Click({ if ($RepWin.Win) { $RepWin.Win.Close() } }); [void]$RepWin.Btns.Children.Add($cl)
    $RepWin.Win = $w; $RepWin.Sig = ''; $RepWin.Count = -1; $RepWin.Start = $Sync.RunStart; $RepWin.Ended = $null
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromMilliseconds(500); $t.Add_Tick({ try { Update-RepairWindow } catch { Write-Ignored 'Suivi de la réparation' $_ } }); $RepWin.Timer = $t
    $w.Add_Closed({ $RepWin.Timer.Stop(); $RepWin.Win = $null })
    $w.Add_ContentRendered({ try { $RepWin.Mid = $RepWin.Win.Top + $RepWin.Win.ActualHeight / 2; Set-RepairInScreen } catch { Write-Ignored 'Position de la fenêtre de réparation' $_ } })
    Update-RepairWindow; $t.Start(); $w.Show()
}
# position et hauteur dans la zone utile de l'écran (barre des tâches exclue), en unités de la fenêtre : { Top ; Left ; Cut }
# (Cut : hauteur en trop, à retirer de la zone de détails)
function Get-WindowFit([double]$Top, [double]$Left, [double]$W, [double]$H, [double]$AT, [double]$AL, [double]$AB, [double]$AR) {
    $cut = [math]::Max([double]0, $H - ($AB - $AT)); $h2 = $H - $cut
    @{ Cut = $cut; Top = [math]::Max($AT, [math]::Min($Top, $AB - $h2)); Left = [math]::Max($AL, [math]::Min($Left, $AR - $W)) }
}
function Set-RepairInScreen {
    $w = $RepWin.Win; if (-not $w) { return }
    $a = Get-ScreenArea $w
    $f = Get-WindowFit $w.Top $w.Left $w.ActualWidth $w.ActualHeight $a.T $a.L $a.B $a.R
    if ($f.Cut -gt 0 -and $RepWin.Open) {
        # marge : zoom de l'interface (la zone de détails rétrécit d'autant plus que la fenêtre est agrandie)
        $RepWin.Out.Height = [math]::Max([double]60, $RepWin.Out.ActualHeight - $f.Cut); $w.UpdateLayout()
        $f = Get-WindowFit $w.Top $w.Left $w.ActualWidth $w.ActualHeight $a.T $a.L $a.B $a.R
    }
    $w.Top = $f.Top; $w.Left = $f.Left; $RepWin.Put = $w.Top
}
function Set-RepairDetail {
    $RepWin.Out.Height = 230
    $RepWin.More.Content = $(if ($RepWin.Open) { 'Réduire les détails' } else { 'Afficher les détails' })
    $RepWin.Out.Visibility = $(if ($RepWin.Open) { 'Visible' } else { 'Collapsed' }); if ($RepWin.Open) { $RepWin.Out.ScrollToEnd() }
}
function Update-RepairWindow {
    if (-not $RepWin.Win) { return }
    $run = $Sync.Running -and $Sync.RunStart -eq $RepWin.Start
    # autre réparation lancée pendant que la fenêtre est ouverte : suivie à son tour ; autre tâche : dernier bilan gardé
    if ($Sync.Running -and -not $run) { if (-not (Test-RepairRun)) { return }; $RepWin.Start = $Sync.RunStart; $RepWin.Ended = $null; $run = $true }
    if (-not $run -and $RepWin.Ended) { return }
    if ($run) { $RepWin.Ids = @($Sync.Selected) } else { $RepWin.Ended = [DateTime]::Now }
    $n = @($RepWin.Ids).Count; $i = [math]::Max(1, [int]$Sync.TaskIdx)
    $steps = @(Get-RepairStep $RepWin.Ids $i $Sync.TaskResults $Sync.Labels $run)
    $pct = [double]$Sync.TaskPct; $el = Format-Elapsed ([DateTime]::Now - $Sync.RunStart)
    if ($run) {
        $RepWin.Head.Text = "$($steps[$i - 1].Label)"
        $RepWin.Sub.Text = $(if ($n -gt 1) { "Étape $i sur $n  ·  " } else { '' }) + "$el écoulées"
        $RepWin.Pct.Text = $(if ($pct -ge 0) { '{0:N0} %' -f [math]::Floor($pct) } else { '' })
        $RepWin.Bar.IsIndeterminate = $pct -lt 0; if ($pct -ge 0) { $RepWin.Bar.Value = $pct }
    } else {
        $bad = @($steps | Where-Object { $_.State -in 'fail', 'warn' }).Count; $cut = @($steps | Where-Object { $_.State -eq 'stop' }).Count
        $RepWin.Head.Text = $(if ($cut) { 'Réparation interrompue' } elseif ($bad) { 'Terminé, un point à vérifier' } else { 'Terminé' })
        $RepWin.Sub.Text = "Durée : $el"; $RepWin.Pct.Text = ''; $RepWin.Bar.IsIndeterminate = $false; $RepWin.Bar.Value = $(if ($cut) { 0 } else { 100 }); $RepWin.Note.Visibility = 'Collapsed'
    }
    $RepWin.Stop.Visibility = $(if ($run) { 'Visible' } else { 'Collapsed' }); $RepWin.Stop.IsEnabled = $Ui.StopBtn.IsEnabled
    $sig = @($steps | ForEach-Object { '{0}:{1}:{2}' -f $_.Id, $_.State, $_.Text }) -join '|'
    if ($sig -ne $RepWin.Sig) {
        $RepWin.Sig = $sig; $RepWin.Steps.Children.Clear()
        foreach ($s in $steps) {
            $look = @{ ok = @(0xE73E, 'OkFgBrush'); warn = @(0xE7BA, 'WarnFgBrush'); fail = @(0xEA39, 'ErrFgBrush'); stop = @(0xE711, 'MutedBrush'); run = @(0xE895, 'AccentBrush'); wait = @(0xE823, 'MutedBrush') }[$s.State]
            $d = [Windows.Controls.DockPanel]::new(); $d.Margin = New-Thickness 0 0 0 8
            $g = New-Text ([string][char]$look[0]); $g.FontFamily = $FontIconUi; $g.FontSize = 14; $g.Width = 26; $g.VerticalAlignment = 'Center'; $g.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $look[1])
            $v = New-Text $s.Text; $v.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $look[1]); $v.Margin = New-Thickness 16 0 0 0; [Windows.Controls.DockPanel]::SetDock($v, 'Right')
            $l = New-Text $s.Label; $l.TextWrapping = 'Wrap'; if ($s.State -eq 'run') { $l.FontWeight = [Windows.FontWeights]::SemiBold }
            foreach ($e in $g, $v, $l) { [void]$d.Children.Add($e) }; [void]$RepWin.Steps.Children.Add($d)
        }
    }
    if ($RunTail.Count -ne $RepWin.Count) {
        $RepWin.Count = $RunTail.Count
        $RepWin.Out.Text = (@($RunTail | ForEach-Object { $p = Get-LogLinePart $_; if ($p) { $p.Msg } else { "$_" } } | Where-Object { "$_".Trim() }) -join "`r`n"); $RepWin.Out.ScrollToEnd()
    }
}
