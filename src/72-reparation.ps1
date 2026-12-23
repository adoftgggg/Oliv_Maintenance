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

