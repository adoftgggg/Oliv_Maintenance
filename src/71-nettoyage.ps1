$CleanUI  = [ordered]@{}
$GroupUI  = [ordered]@{}
$Sync.CleanSizes = [hashtable]::Synchronized(@{})
# éléments absents du poste, signalés par la mesure des tailles (test Present) : lignes retirées de l'affichage
$Sync.CleanAbsent = [hashtable]::Synchronized(@{})

# taille affichée ; jamais « 0 o » : $Zero (« vide » par défaut) pour une taille nulle
function Format-SizeUi([double]$Bytes, [string]$Zero = 'vide') {
    if ($Bytes -le 0) { return $Zero }
    if ($Bytes -ge 1GB) {
        '{0:N2} Go' -f ($Bytes / 1GB)
    } elseif ($Bytes -ge 1MB) {
        '{0:N2} Mo' -f ($Bytes / 1MB)
    } elseif ($Bytes -ge 1KB) {
        '{0:N0} Ko' -f ($Bytes / 1KB)
    } else {
        '{0:N0} o' -f $Bytes
    }
}

function Invoke-CleanGroupToggle([string]$Grp) {
    $g = $GroupUI[$Grp]
    $v = [bool]$g.Check.IsChecked
    foreach ($id in $g.Items) { $CleanUI[$id].Check.IsChecked = $v }
    Update-GroupState $Grp; Update-CleanSummary
}
function Invoke-CleanItemToggle([string]$Id) {
    $c = $CleanUI[$Id]
    Update-GroupState $c.Group; Update-CleanSummary
}
$CleanGroupClick = { param($s, $e) Invoke-CleanGroupToggle ([string]$s.Tag) }
$CleanItemClick  = { param($s, $e) Invoke-CleanItemToggle ([string]$s.Tag) }
$CleanArrowClick = {
    param($s, $e)
    $g = $GroupUI[[string]$s.Tag]
    $open = $g.Panel.Visibility -ne 'Visible'
    Set-Fold $g.Panel $open
    $s.Content = Get-FoldGlyph $open
}
$CleanRowUp = {
    param($s, $e)
    if (Test-InButton $e.OriginalSource) { return }
    $info = $s.Tag
    if (-not $info.Check.IsEnabled) { return }
    $info.Check.IsChecked = -not [bool]$info.Check.IsChecked
    if ($info.Kind -eq 'G') { Invoke-CleanGroupToggle $info.Key } else { Invoke-CleanItemToggle $info.Key }
}

function New-CleanLine([double]$Indent, $Check, [string]$Kind, [string]$Key) {
    $b = [Windows.Controls.Border]::new()
    $b.Style = $Window.FindResource('HoverRow')
    $b.Tag = @{ Check = $Check; Kind = $Kind; Key = $Key }
    $b.Add_MouseLeftButtonUp($CleanRowUp)
    $g = [Windows.Controls.Grid]::new()
    $g.Margin = New-Thickness $Indent 3 8 3
    foreach ($w in 'Auto', 'Auto', '*', 'Auto') {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }
        [void]$g.ColumnDefinitions.Add($cd)
    }
    $b.Child = $g
    @{ Border = $b; Grid = $g }
}

function Initialize-CleanTree {
    $Ui.CleanTree.Children.Clear()
    $present = @($CleanItems | ForEach-Object { $_.Group } | Select-Object -Unique)
    foreach ($grp in @(@($CleanGroupOrder | Where-Object { $_ -in $present }) + @($present | Where-Object { $_ -notin $CleanGroupOrder }))) {
        $gcb = New-CheckBox $null $false $CleanGroupClick $grp; $gcb.Margin = New-Thickness 0 0 4 0
        $line = New-CleanLine 0 $gcb 'G' $grp
        $hdr = $line.Grid; $head = $line.Border
        $arrow = [Windows.Controls.Button]::new()
        $arrow.Style = $Window.FindResource('IconBtn'); $arrow.Width = 26; $arrow.Height = 26; $arrow.FontSize = 10; $arrow.Margin = New-Thickness 0 0 2 0
        $arrow.Content = Get-FoldGlyph $true; $arrow.Tag = $grp; $arrow.ToolTip = 'Déplier ou replier la catégorie'; $arrow.Add_Click($CleanArrowClick)
        # intertitre de catégorie : 14 (titres de carte 16, texte courant 13, texte secondaire 12)
        $lbl = New-Text $grp; $lbl.FontSize = 14; $lbl.FontWeight = [Windows.FontWeights]::SemiBold; $lbl.VerticalAlignment = 'Center'
        $sz = New-Text ''; $sz.FontSize = 14; $sz.FontWeight = [Windows.FontWeights]::SemiBold; $sz.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($gcb, 1); [Windows.Controls.Grid]::SetColumn($lbl, 2); [Windows.Controls.Grid]::SetColumn($sz, 3)
        [void]$hdr.Children.Add($arrow); [void]$hdr.Children.Add($gcb); [void]$hdr.Children.Add($lbl); [void]$hdr.Children.Add($sz)
        # séparateur discret avant chaque catégorie, sauf la première
        $sp = $null
        if ($Ui.CleanTree.Children.Count) {
            $sp = [Windows.Controls.Border]::new()
            $sp.Height = 1
            $sp.Margin = New-Thickness 8 6 8 6
            $sp.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
            $sp.Opacity = 0.6
            [void]$Ui.CleanTree.Children.Add($sp)
        }
        [void]$Ui.CleanTree.Children.Add($line.Border)
        $panel = [Windows.Controls.StackPanel]::new()
        [void]$Ui.CleanTree.Children.Add($panel)
        $ids = [System.Collections.ArrayList]::new()
        foreach ($it in (Get-SortedByLabel ($CleanItems | Where-Object { $_.Group -eq $grp }))) {
            $cb = New-CheckBox $null $false $CleanItemClick $it.Id; $cb.Margin = New-Thickness 0 0 4 0
            $line = New-CleanLine 52 $cb 'I' $it.Id
            $row = $line.Grid
            $t = New-LabelWithHelp (New-Text $it.Label) $it.Tip; $t.VerticalAlignment = 'Center'
            $s2 = New-Text '' 'Muted'; $s2.FontSize = 13; $s2.VerticalAlignment = 'Center'; Set-CleanSizePending $s2
            [Windows.Controls.Grid]::SetColumn($cb, 1); [Windows.Controls.Grid]::SetColumn($t, 2); [Windows.Controls.Grid]::SetColumn($s2, 3)
            [void]$row.Children.Add($cb); [void]$row.Children.Add($t); [void]$row.Children.Add($s2)
            [void]$panel.Children.Add($line.Border)
            $CleanUI[$it.Id] = @{ Check = $cb; Size = $s2; Row = $line.Border; Group = $grp; Item = $it; Label = "$grp $($it.Label)" }
            [void]$ids.Add($it.Id)
        }
        $GroupUI[$grp] = @{ Check = $gcb; Size = $sz; Panel = $panel; Arrow = $arrow; Items = $ids; Head = $head; Sep = $sp }
    }
}

function Update-GroupState([string]$Grp) {
    $g = $GroupUI[$Grp]
    $n = @($g.Items | Where-Object { $CleanUI[$_].Check.IsChecked }).Count
    $g.Check.IsChecked = $(if ($n -eq 0) { $false } elseif ($n -eq $g.Items.Count) { $true } else { $null })
}

function Get-CleanSelection { @($CleanUI.Keys | Where-Object { $CleanUI[$_].Check.IsChecked }) }

function Get-CleanSize([string]$Id) {
    if ($Sync.CleanSizes.ContainsKey($Id)) { return [double]$Sync.CleanSizes[$Id] }
    $null
}

# lignes des éléments absents (protection système désactivée, pas de Windows.old...) retirées ; catégorie vide masquée
function Remove-AbsentCleanItem {
    foreach ($id in @($Sync.CleanAbsent.Keys)) {
        $c = $CleanUI[$id]; if (-not $c) { continue }
        # « ... » qui pulsait encore : arrêté (avant : animation sans fin sur une ligne masquée, environ 60 à 100 ms de
        # processeur par seconde sur le fil d'interface, même fenêtre réduite ; mesuré dans la Sandbox, revue 1.20.16)
        Stop-CleanSizePending $c.Size
        $c.Check.IsChecked = $false; $c.Row.Visibility = 'Collapsed'
        $g = $GroupUI[$c.Group]; [void]$g.Items.Remove($id); $CleanUI.Remove($id)
        if (-not $g.Items.Count) { foreach ($e in $g.Head, $g.Panel, $g.Sep) { if ($e) { $e.Visibility = 'Collapsed' } } }
        else { Update-GroupState $c.Group }
    }
}
# navigateurs détectés par la mesure en arrière-plan : lignes ajoutées (arbre reconstruit, sélection conservée), une seule
# fois par liste différente
function Sync-CleanBrowser {
    $br = @($Sync.CleanBrowsers); if (-not $Sync.CleanBrowsers) { return }
    $sig = (@($br | ForEach-Object { $_.Id }) -join '|')
    if ($sig -eq $script:CleanBrSig) { return }
    $script:CleanBrSig = $sig
    $keep = @(Get-CleanSelection)
    # lignes remplacées : leur « ... » arrêté (sinon horloge d'animation gardée par une ligne retirée de l'arbre)
    foreach ($c in @($CleanUI.Values)) { Stop-CleanSizePending $c.Size }
    $script:CleanItems = @($CleanItems | Where-Object { $_.Group -ne 'Cache des navigateurs' }) + @($br | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Group = $_.Group; Label = $_.Label; Tip = $_.Tip; Paths = $_.Paths; Targets = { } } })
    $CleanUI.Clear(); $GroupUI.Clear()
    Initialize-CleanTree
    foreach ($id in $keep) { if ($CleanUI[$id]) { $CleanUI[$id].Check.IsChecked = $true } }
    foreach ($g in @($GroupUI.Keys)) { Update-GroupState $g }
    $busy = [bool]$Sync.Running; foreach ($c in $CleanUI.Values) { $c.Check.IsEnabled = -not $busy }
    $SearchUI.Dirty = $true
}
# taille en cours de calcul : « ... » qui pulse doucement, puis valeur affichée en fondu
function Set-CleanSizePending($Tb) {
    $Tb.Text = '...'; $Tb.Tag = 'pending'
    $a = [Windows.Media.Animation.DoubleAnimation]::new(1, 0.25, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(700)))
    # 10 minutes au plus (calcul bloqué, ligne oubliée) : ensuite « ... » fixe, opacité normale
    $a.AutoReverse = $true; $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::new([TimeSpan]::FromMinutes(10)); $a.FillBehavior = 'Stop'
    $Tb.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
}
function Stop-CleanSizePending($Tb) {
    if (-not $Tb) { return }
    $Tb.BeginAnimation([Windows.UIElement]::OpacityProperty, $null); $Tb.Opacity = 1
    if ($Tb.Tag -eq 'pending') { $Tb.Tag = $null }
}
function Set-CleanSizeValue($Tb, [string]$Text) {
    if ($Tb.Text -eq $Text -and $Tb.Tag -ne 'pending') { return }
    $was = $Tb.Tag -eq 'pending'; $Tb.Tag = $null; $Tb.Text = $Text
    $Tb.BeginAnimation([Windows.UIElement]::OpacityProperty, $null)
    if ($was) { $Tb.BeginAnimation([Windows.UIElement]::OpacityProperty, [Windows.Media.Animation.DoubleAnimation]::new(0, 1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(200)))) }
    else { $Tb.Opacity = 1 }
}
function Update-CleanSize {
    if ($Sync.CleanBrowsers) { Sync-CleanBrowser }
    if ($Sync.CleanAbsent.Count) { Remove-AbsentCleanItem }
    foreach ($id in @($CleanUI.Keys)) {
        $c = $CleanUI[$id]
        if ($Sync.CleanSizes.ContainsKey($id)) { Set-CleanSizeValue $c.Size $(if ($Sync.CleanSizes[$id] -gt 0) { Format-SizeUi $Sync.CleanSizes[$id] } else { 'vide' }) }
        elseif ($Sync.CleanScanDone) { Set-CleanSizeValue $c.Size 'taille inconnue' }
    }
    foreach ($grp in @($GroupUI.Keys)) {
        $known = @($GroupUI[$grp].Items | Where-Object { $Sync.CleanSizes.ContainsKey($_) })
        $sum = [double]0; foreach ($id in $known) { $sum += $Sync.CleanSizes[$id] }
        $GroupUI[$grp].Size.Text = $(if (-not $known.Count) { '' } elseif ($sum -gt 0) { Format-SizeUi $sum } else { 'vide' })
    }
    try {
        $d = [IO.DriveInfo]::new($env:SystemDrive.TrimEnd(':'))
        # espace à nettoyer : somme de tous les éléments mesurés (si tout est coché)
        $all = [double]0; foreach ($id in @($CleanUI.Keys)) { if ($Sync.CleanSizes.ContainsKey($id)) { $all += $Sync.CleanSizes[$id] } }
        $rc = $(if ($all -gt 0) { '{0} à nettoyer{1}' -f (Format-SizeUi $all), $(if ($Sync.CleanScanDone) { '' } else { ' (calcul en cours)' }) } elseif ($Sync.CleanScanDone) { 'rien à nettoyer' } else { 'calcul de l''espace à nettoyer en cours' })
        $Ui.CleanFree.Text = '{0} d''espace libre sur {1}  ·  {2}' -f (Format-SizeUi $d.AvailableFreeSpace 'Aucun espace libre'), $env:SystemDrive, $rc
    } catch {}
    $Ui.CleanScanText.Text = $(if (-not $Sync.CleanScanDone) { 'Calcul des tailles...' } else { '' })
    Update-CleanSummary
}

function Update-CleanSummary {
    $sel = Get-CleanSelection
    $sum = [double]0; foreach ($id in $sel) { $v = Get-CleanSize $id; if ($null -ne $v) { $sum += $v } }
    $Ui.CleanSel.Text = $(if ($sel.Count) { '{0} {1}  ·  {2}' -f $sel.Count, (Get-Plural $sel.Count 'élément sélectionné' 'éléments sélectionnés'), (Format-SizeUi $sum 'rien à libérer') } else { 'Aucun élément sélectionné' })
    Update-ApplyButton
}

function Start-CleanScan {
    Close-BgJob
    if ($BgJobs.ContainsKey('Clean')) { return }
    $Sync.CleanSizes.Clear(); $Sync.CleanScanAt = [DateTime]::Now
    $Sync.CleanScanDone = $false; $Sync.CleanScanStop = $false
    foreach ($id in @($CleanUI.Keys)) { Set-CleanSizePending $CleanUI[$id].Size }
    # tailles de groupe, espace à nettoyer et sélection : plus d'anciennes valeurs pendant le nouveau calcul
    Update-CleanSize
    Start-BgJob 'Clean' ($CleanLib + "`n" + $CleanScanScript)
}

Initialize-CleanTree

# Nettoyage en cours puis bilan, sous la liste : titre (élément en cours), pourcentage réel et barre, puis une ligne par
# élément sélectionné (en attente, en cours, espace libéré, déjà vide, éléments conservés, échec). Bilan gardé après la fin
# (nouvelle mesure des tailles comprise) jusqu'au prochain nettoyage ou au bouton de fermeture ; détail d'un échec en
# info-bulle de son état. Lignes créées une fois par
# nettoyage, textes mis à jour seulement quand l'état change
$CleanRunUI = @{ Run = $null; Rows = @{}; Sig = '' }
# « 1,20 Go libéré », « 2,5 Go libérés » (accord de Get-PluralOf)
function Format-CleanFreed([double]$Bytes) { $z = Format-SizeUi $Bytes; '{0} {1}' -f $z, (Get-PluralOf $z 'libéré' 'libérés') }
function Get-CleanRunState($E) {
    $f = [double]$E.Freed
    switch ("$($E.State)") {
        'wait' { @{ T = 'en attente'; B = 'MutedBrush' } }
        'run'  { @{ T = $(if ($f -gt 0) { 'en cours  ·  ' + (Format-CleanFreed $f) } else { 'en cours...' }); B = 'AccentBrush' } }
        'ok'   { @{ T = $(if ($f -gt 0) { $(if ($E.Approx) { 'environ ' } else { '' }) + (Format-CleanFreed $f) } elseif ($E.Approx) { 'fait' } else { 'déjà vide' }); B = $(if ($f -gt 0) { 'OkFgBrush' } else { 'MutedBrush' }) } }
        'warn' { @{ T = '{0}, {1} {2} (fichiers ouverts)' -f $(if ($f -gt 0) { Format-CleanFreed $f } else { 'rien de libéré' }), $E.Left, (Get-Plural ([int]$E.Left) 'élément conservé' 'éléments conservés'); B = 'WarnFgBrush' } }
        'fail' { @{ T = 'échec'; B = 'ErrFgBrush' } }
        'stop' { @{ T = $(if ($f -gt 0) { 'interrompu  ·  ' + (Format-CleanFreed $f) } else { 'interrompu' }); B = 'WarnFgBrush' } }
        default { @{ T = 'non traité (tâche interrompue)'; B = 'MutedBrush' } }
    }
}
function Update-CleanRun {
    $r = $Sync.CleanRun
    if (-not $r) { if ($Ui.CleanRunBox.Visibility -ne 'Collapsed') { $Ui.CleanRunBox.Visibility = 'Collapsed' }; return }
    $order = @($r.Order)
    if (-not [object]::ReferenceEquals($r, $CleanRunUI.Run)) {
        # nouveau nettoyage : lignes recréées
        $CleanRunUI.Run = $r; $CleanRunUI.Rows = @{}; $CleanRunUI.Sig = ''
        $Ui.CleanRunList.Children.Clear()
        foreach ($id in $order) {
            $e = $r.Items[$id]
            $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 0 2 0 2
            foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }; [void]$g.ColumnDefinitions.Add($cd) }
            $l = New-Text "$($e.Label)"; $l.FontSize = 13; $l.Margin = New-Thickness 0 0 12 0
            $s = New-Text ''; $s.FontSize = 13; $s.HorizontalAlignment = 'Right'; $s.TextAlignment = 'Right'
            [Windows.Controls.Grid]::SetColumn($s, 1)
            [void]$g.Children.Add($l); [void]$g.Children.Add($s); [void]$Ui.CleanRunList.Children.Add($g)
            $CleanRunUI.Rows[$id] = @{ Label = $l; State = $s; Key = '' }
        }
    }
    $Ui.CleanRunBox.Visibility = 'Visible'
    $pct = [math]::Min([double]100, [math]::Max([double]0, [double]$r.Pct))
    $n = $order.Count
    $nDone = @($order | Where-Object { $r.Items[$_].State -notin 'wait', 'run' }).Count
    $sig = '{0:N1}|{1}|{2}|{3}|{4}' -f $pct, $r.Cur, $nDone, $r.Done, [double]$r.Freed
    $el = $(if ($r.End) { [DateTime]$r.End } else { [DateTime]::Now }) - [DateTime]$r.Start
    if ($sig -ne $CleanRunUI.Sig) {
        $CleanRunUI.Sig = $sig
        foreach ($id in $order) {
            $e = $r.Items[$id]; $row = $CleanRunUI.Rows[$id]; if (-not $row) { continue }
            $st = Get-CleanRunState $e; $key = '{0}|{1}' -f $st.T, $st.B
            if ($row.Key -eq $key) { continue }
            $row.Key = $key; $row.State.Text = $st.T
            $row.State.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $st.B)
            $row.Label.FontWeight = $(if ($e.State -eq 'run') { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal })
            $row.State.ToolTip = $(if ($e.Msg) { "$($e.Msg)" } else { $null })
        }
        $nFail = @($order | Where-Object { $r.Items[$_].State -eq 'fail' }).Count
        $stop = @($order | Where-Object { $r.Items[$_].State -in 'stop', 'skip' }).Count
        $fr = [double]$r.Freed
        if ($r.Done) {
            $Ui.CleanRunTitle.Text = $(if ($stop) { 'Nettoyage interrompu' } elseif ($nFail) { 'Nettoyage terminé avec des erreurs' } else { 'Nettoyage terminé' }) + $(if ($fr -gt 0) { '  ·  ' + (Format-CleanFreed $fr) } else { '  ·  rien à libérer' })
            $Ui.CleanRunTitle.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($nFail -or $stop) { 'WarnFgBrush' } else { 'OkFgBrush' }))
            $Ui.CleanRunPct.Text = ''
            $Ui.CleanRunClose.Visibility = 'Visible'
            $Ui.CleanRunBar.Value = $pct
        } else {
            $cur = $(if ($r.Cur -and $r.Items[$r.Cur]) { $r.Items[$r.Cur].Label } else { '' })
            $Ui.CleanRunTitle.Text = $(if ($cur) { "Nettoyage en cours : $cur" } else { 'Nettoyage en cours' })
            $Ui.CleanRunTitle.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FgBrush')
            $Ui.CleanRunPct.Text = '{0:N0} %' -f [math]::Floor($pct)
            $Ui.CleanRunClose.Visibility = 'Collapsed'
            $Ui.CleanRunBar.Value = $pct
        }
    }
    $Ui.CleanRunInfo.Text = $(if ($r.Done) {
            '{0} / {1} {2}{3}  ·  durée {4}' -f $nDone, $n, (Get-Plural $n 'élément traité' 'éléments traités'), $(if (@($order | Where-Object { $r.Items[$_].State -eq 'fail' }).Count) { '  ·  détail des échecs en info-bulle' } else { '' }), (Format-Elapsed $el)
        } else {
            'Élément {0} / {1}  ·  {2}  ·  écoulé {3}' -f [math]::Min($n, $nDone + 1), $n, $(if ([double]$r.Freed -gt 0) { Format-CleanFreed ([double]$r.Freed) } else { 'rien de libéré pour l''instant' }), (Format-Elapsed $el)
        })
}
$Ui.CleanRunClose.Add_Click({ $Sync.CleanRun = $null; $CleanRunUI.Run = $null; Update-CleanRun })

function Update-RestoreLast {
    $r = $Sync.RestoreLast
    if (-not $r -or $r -eq $Sync.RestoreShown) { return }
    $Sync.RestoreShown = $r
    $Ui.RestoreLast.Text = $(if ($r.Time) { "dernier point`n{0:dd/MM/yyyy HH:mm}" -f $r.Time } elseif ($r.Error) { 'état indisponible' } else { 'aucun point' })
    $Ui.RestoreLast.ToolTip = $(if ($r.Desc) { $r.Desc } else { $null })
    # « Restaurer... » seulement s'il existe au moins un point
    $Ui.RestoreBack.Visibility = $(if ($r.Time) { 'Visible' } else { 'Collapsed' })
}
function Format-LastStamp([string]$Label, $Time, [string]$Suffix = '') {
    if ($null -eq $Time) { if ($Label -like '*rapport*') { 'aucun rapport' } else { 'jamais exécuté' } }
    else { "$Label`n{0:dd/MM/yyyy HH:mm}{1}" -f $Time, $(if ($Suffix) { " ($Suffix)" } else { '' }) }
}

