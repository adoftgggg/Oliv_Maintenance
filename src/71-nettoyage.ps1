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
    $g.Closed = -not $open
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
    # 2.0 b16 : lignes resserrées (3 px -> 1 px), carte plus courte
    $g.Margin = New-Thickness $Indent 1 8 1
    # flèche, case, libellé, barre de taille (2.0 b10), taille
    foreach ($w in 'Auto', 'Auto', '*', 'Auto', 'Auto') {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }
        [void]$g.ColumnDefinitions.Add($cd)
    }
    $b.Child = $g
    @{ Border = $b; Grid = $g }
}

$CleanBarWidth = 80
function New-CleanBar {
    $tr = [Windows.Controls.Border]::new(); $tr.Width = $CleanBarWidth; $tr.Height = 4; $tr.CornerRadius = [Windows.CornerRadius]::new(2); $tr.Margin = New-Thickness 12 0 12 0; $tr.VerticalAlignment = 'Center'
    $tr.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
    $f = [Windows.Controls.Border]::new(); $f.Width = 0; $f.HorizontalAlignment = 'Left'; $f.CornerRadius = [Windows.CornerRadius]::new(2)
    $f.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentBrush'); $tr.Child = $f
    @{ Track = $tr; Fill = $f }
}
# largeur de la barre d'un élément : part du plus gros élément mesuré, 3 % au moins pour un élément non vide, rien s'il est vide
function Get-CleanBarWidth([double]$Size, [double]$Max, [double]$Full = 80) {
    if ($Size -le 0 -or $Max -le 0) { return [double]0 }
    $Full * [math]::Min([double]1, [math]::Max([double]0.03, $Size / $Max))
}
# barre du disque système : partie occupée (accent) puis espace libérable sans risque (vert), en fractions de la taille du disque
function Set-CleanDiskBar {
    $w = $Ui.CleanDiskBar.ActualWidth; $f = $script:CleanDiskFrac
    if ($w -le 0 -or -not $f) { return }
    $Ui.CleanDiskUsed.Width = [math]::Max([double]0, $w * ($f.Used - $f.Gain))
    $Ui.CleanDiskGain.Width = [math]::Max([double]0, $w * $f.Gain)
}
$Ui.CleanDiskBar.Add_SizeChanged({ Set-CleanDiskBar })
function Initialize-CleanTree {
    $Ui.CleanTree.Children.Clear()
    $present = @($CleanItems | ForEach-Object { $_.Group } | Select-Object -Unique)
    foreach ($grp in @(@($CleanGroupOrder | Where-Object { $_ -in $present }) + @($present | Where-Object { $_ -notin $CleanGroupOrder }))) {
        $gcb = New-CheckBox $null $false $CleanGroupClick $grp; $gcb.Margin = New-Thickness 0 0 4 0
        $line = New-CleanLine 0 $gcb 'G' $grp
        $hdr = $line.Grid; $head = $line.Border
        $arrow = [Windows.Controls.Button]::new()
        $arrow.Style = $Window.FindResource('IconBtn'); $arrow.Width = 26; $arrow.Height = 26; $arrow.FontSize = 10; $arrow.Margin = New-Thickness 0 0 2 0
        # catégories dépliées (2.0 b17 : demandé par l'auteur, la b16 les repliait)
        $arrow.Content = Get-FoldGlyph $true; $arrow.Tag = $grp; $arrow.ToolTip = 'Déplier ou replier la catégorie'; $arrow.Add_Click($CleanArrowClick)
        # intertitre de catégorie : 14 (titres de carte 16, texte courant 13, texte secondaire 12)
        $lbl = New-Text $grp; $lbl.FontSize = 14; $lbl.FontWeight = [Windows.FontWeights]::SemiBold; $lbl.VerticalAlignment = 'Center'
        $sz = New-Text ''; $sz.FontSize = 14; $sz.FontWeight = [Windows.FontWeights]::SemiBold; $sz.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($gcb, 1); [Windows.Controls.Grid]::SetColumn($lbl, 2); [Windows.Controls.Grid]::SetColumn($sz, 4)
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
            $s2 = New-Text '' 'Muted'; $s2.FontSize = 13; $s2.VerticalAlignment = 'Center'; $s2.MinWidth = 72; $s2.TextAlignment = 'Right'; Set-CleanSizePending $s2
            # barre de taille, proportionnelle au plus gros élément (Update-CleanSize)
            $bar = New-CleanBar
            [Windows.Controls.Grid]::SetColumn($cb, 1); [Windows.Controls.Grid]::SetColumn($t, 2); [Windows.Controls.Grid]::SetColumn($bar.Track, 3); [Windows.Controls.Grid]::SetColumn($s2, 4)
            [void]$row.Children.Add($cb); [void]$row.Children.Add($t); [void]$row.Children.Add($bar.Track); [void]$row.Children.Add($s2)
            [void]$panel.Children.Add($line.Border)
            $CleanUI[$it.Id] = @{ Check = $cb; Size = $s2; Bar = $bar.Fill; Row = $line.Border; Group = $grp; Item = $it; Label = "$grp $($it.Label)" }
            [void]$ids.Add($it.Id)
        }
        $GroupUI[$grp] = @{ Check = $gcb; Size = $sz; Panel = $panel; Arrow = $arrow; Items = $ids; Head = $head; Sep = $sp }
    }
    # sous l'arbre : bouton commun « Afficher tout (N) » / « Afficher moins » (New-ShowMoreButton, comme les autres listes
    # raccourcies) pour revoir les emplacements vides masqués (Update-CleanEmpty)
    $lk = New-ShowMoreButton 0 $false; $lk.Visibility = 'Collapsed'
    $lk.Add_Click({ $script:CleanShowEmpty = -not $script:CleanShowEmpty; Update-CleanEmpty })
    [void]$Ui.CleanTree.Children.Add($lk); $script:CleanEmptyLink = $lk
}
# 2.0 b16 : éléments mesurés vides masqués (et décochés : rien à libérer), catégorie masquée si tous ses éléments le sont ;
# lien « N emplacements vides masqués : afficher » pour les revoir
$script:CleanShowEmpty = $false
function Test-CleanEmpty([string]$Id, $Sizes) { $Sizes.ContainsKey($Id) -and [double]$Sizes[$Id] -le 0 }
function Update-CleanEmpty {
    $n = 0
    foreach ($grp in @($GroupUI.Keys)) {
        $g = $GroupUI[$grp]; if (-not $g.Items.Count) { continue }
        $shown = 0
        foreach ($id in @($g.Items)) {
            $c = $CleanUI[$id]; $empty = Test-CleanEmpty $id $Sync.CleanSizes
            if ($empty) { $n++; if ($c.Check.IsChecked -and -not $script:CleanShowEmpty) { $c.Check.IsChecked = $false } }
            $vis = -not $empty -or $script:CleanShowEmpty
            $c.Row.Visibility = $(if ($vis) { 'Visible' } else { 'Collapsed' }); if ($vis) { $shown++ }
        }
        $v = $(if ($shown) { 'Visible' } else { 'Collapsed' })
        $g.Head.Visibility = $v; if ($g.Sep) { $g.Sep.Visibility = $v }
        # catégorie de nouveau affichée : dépliée comme avant, sauf si l'utilisateur l'a repliée (avant : repliée pour de bon
        # après avoir été vide, flèche « dépliée »)
        $pv = $(if ($shown -and -not $g.Closed) { 'Visible' } else { 'Collapsed' }); if ("$($g.Panel.Visibility)" -ne $pv) { $g.Panel.Visibility = $pv }
        Update-GroupState $grp
    }
    $lk = $script:CleanEmptyLink
    if ($lk) {
        $lk.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
        $tot = 0; foreach ($g in $GroupUI.Values) { $tot += @($g.Items).Count }
        if ($lk.DataContext -ne "$tot|$script:CleanShowEmpty") { $lk.DataContext = "$tot|$script:CleanShowEmpty"; Set-ShowMoreContent $lk $tot ([bool]$script:CleanShowEmpty) }
        $lk.ToolTip = '{0} {1}' -f $n, $(if ($script:CleanShowEmpty) { Get-Plural $n 'emplacement vide (rien à libérer) affiché' 'emplacements vides (rien à libérer) affichés' } else { Get-Plural $n 'emplacement vide (rien à libérer) masqué' 'emplacements vides (rien à libérer) masqués' })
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
    $max = [double]0; foreach ($id in @($CleanUI.Keys)) { if ($Sync.CleanSizes.ContainsKey($id)) { $max = [math]::Max($max, [double]$Sync.CleanSizes[$id]) } }
    foreach ($id in @($CleanUI.Keys)) { $c = $CleanUI[$id]; if ($c.Bar) { $c.Bar.Width = Get-CleanBarWidth $(if ($Sync.CleanSizes.ContainsKey($id)) { [double]$Sync.CleanSizes[$id] } else { 0 }) $max $CleanBarWidth } }
    try { Update-CleanEmpty } catch { Write-Ignored 'Nettoyage (emplacements vides)' $_ }
    foreach ($grp in @($GroupUI.Keys)) {
        $known = @($GroupUI[$grp].Items | Where-Object { $Sync.CleanSizes.ContainsKey($_) })
        $sum = [double]0; foreach ($id in $known) { $sum += $Sync.CleanSizes[$id] }
        $GroupUI[$grp].Size.Text = $(if (-not $known.Count) { '' } elseif ($sum -gt 0) { Format-SizeUi $sum } else { 'vide' })
    }
    try {
        $d = [IO.DriveInfo]::new($env:SystemDrive.TrimEnd(':'))
        # espace à nettoyer : somme de tous les éléments mesurés (si tout est coché)
        $all = [double]0; foreach ($id in @($CleanUI.Keys)) { if ($Sync.CleanSizes.ContainsKey($id)) { $all += $Sync.CleanSizes[$id] } }
        # total si tout est coché : en infobulle (avant : sur la ligne, coupée en deux dans une colonne étroite)
        $Ui.CleanFree.ToolTip = $(if ($all -gt 0) { '{0} en cochant tous les éléments{1}' -f (Format-SizeUi $all), $(if ($Sync.CleanScanDone) { '' } else { ' (calcul en cours)' }) } else { $null })
        $Ui.CleanFree.Text = '{0}  {1} libres sur {2}' -f $env:SystemDrive, (Format-SizeUi $d.AvailableFreeSpace 'aucun espace'), (Format-SizeUi $d.TotalSize)
    } catch { $d = $null }
    $Ui.CleanScanText.Text = $(if (-not $Sync.CleanScanDone) { 'Calcul des tailles...' } elseif ($Sync.CleanScanAt) { 'mesuré ' + (Format-OvAge $Sync.CleanScanAt) } else { '' })
    # bouton « Nettoyer » de la carte : taille du nettoyage sûr (éléments de la vue d'ensemble), actif une fois la mesure finie
    $q = [double]0; foreach ($id in @(Get-OvCleanId @($CleanUI.Keys) $Sync.CleanSizes $OvCleanSkip)) { $q += [double]$Sync.CleanSizes[$id] }
    $Ui.CleanQuick.Content = $(if ($q -ge 1MB) { 'Nettoyer {0}' -f (Format-SizeUi $q) } else { 'Nettoyer' })
    $Ui.CleanHeroSize.Text = $(if (-not $Sync.CleanScanDone -and $q -lt 1MB) { '...' } elseif ($q -ge 1MB) { Format-SizeUi $q } else { 'Rien' })
    if ($d -and $d.TotalSize -gt 0) { $script:CleanDiskFrac = @{ Used = ($d.TotalSize - $d.AvailableFreeSpace) / $d.TotalSize; Gain = [math]::Min([double]$q, [double]($d.TotalSize - $d.AvailableFreeSpace)) / $d.TotalSize }; Set-CleanDiskBar }
    $Ui.CleanQuick.IsEnabled = [bool]$Sync.CleanScanDone -and $q -ge 1MB -and -not ($Sync.Running -and @($Sync.Selected) -contains 'Clean')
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
    # mesure encore en cours (lancée au démarrage, nettoyage fait entre-temps) : abandonnée et relancée ; avant, la nouvelle
    # mesure était ignorée et les tailles d'avant le nettoyage restaient affichées. Jeton de génération : l'ancienne mesure
    # ne publie plus rien (Start-BgJob l'arrête sans attendre)
    $Sync.CleanGen = 1 + [int]$Sync.CleanGen
    $Sync.CleanSizes.Clear(); $Sync.CleanScanAt = [DateTime]::Now
    $Sync.CleanScanDone = $false; $Sync.CleanScanStop = $false
    foreach ($id in @($CleanUI.Keys)) { Set-CleanSizePending $CleanUI[$id].Size }
    # tailles de groupe, espace à nettoyer et sélection : plus d'anciennes valeurs pendant le nouveau calcul
    Update-CleanSize
    Start-BgJob 'Clean' ($CleanLib + "`n" + $CleanScanScript)
}

Initialize-CleanTree

# Bilan du nettoyage dans une fenêtre ouverte à la fin (avant : bloc sous la liste, peu lisible) : total libéré, durée, une
# ligne par élément sélectionné (espace libéré, déjà vide, éléments conservés, échec avec sa cause). Pendant le nettoyage,
# avancement réel dans la barre du bas (Update-RunProgress : élément en cours, k / n, pourcentage)
# « 1,20 Go libéré », « 2,5 Go libérés » (accord de Get-PluralOf)
function Format-CleanFreed([double]$Bytes) { $z = Format-SizeUi $Bytes; '{0} {1}' -f $z, (Get-PluralOf $z 'libéré' 'libérés') }
function Get-CleanRunState($E) {
    $f = [double]$E.Freed
    switch ("$($E.State)") {
        'wait' { @{ T = 'en attente'; B = 'MutedBrush' } }
        'run'  { @{ T = $(if ($f -gt 0) { 'en cours  ·  ' + (Format-CleanFreed $f) } else { 'en cours...' }); B = 'AccentBrush' } }
        'ok'   { @{ T = $(if ($f -gt 0) { $(if ($E.Approx) { 'environ ' } else { '' }) + (Format-CleanFreed $f) } elseif ($E.Approx) { 'fait' } else { 'déjà vide' }); B = $(if ($f -gt 0) { 'OkFgBrush' } else { 'MutedBrush' }) } }
        'warn' { @{ T = '{0}, {1} {2} ({3})' -f $(if ($f -gt 0) { Format-CleanFreed $f } else { 'rien de libéré' }), $E.Left, (Get-Plural ([int]$E.Left) 'élément conservé' 'éléments conservés'), $(if ($E.Approx) { 'refusé par Windows' } else { 'fichiers ouverts' }); B = 'WarnFgBrush' } }
        'fail' { @{ T = $(if ($E.Msg) { "échec : $($E.Msg)" } else { 'échec' }); B = 'ErrFgBrush' } }
        'stop' { @{ T = $(if ($f -gt 0) { 'interrompu  ·  ' + (Format-CleanFreed $f) } else { 'interrompu' }); B = 'WarnFgBrush' } }
        default { @{ T = 'non traité (tâche interrompue)'; B = 'MutedBrush' } }
    }
}
function Show-CleanReport($R) {
    if (-not $R) { return }
    $order = @($R.Order); $n = $order.Count; if (-not $n) { return }
    $nFail = @($order | Where-Object { $R.Items[$_].State -eq 'fail' }).Count
    $nStop = @($order | Where-Object { $R.Items[$_].State -in 'stop', 'skip' }).Count
    $fr = [double]$R.Freed
    $el = $(if ($R.End) { [DateTime]$R.End } else { [DateTime]::Now }) - [DateTime]$R.Start
    $head = $(if ($nStop) { 'Nettoyage interrompu' } elseif ($nFail) { 'Nettoyage terminé avec des erreurs' } else { 'Nettoyage terminé' }) + $(if ($fr -gt 0) { '  ·  ' + (Format-CleanFreed $fr) } else { '  ·  rien à libérer' })
    $body = '{0} {1} en {2}{3}.' -f $n, (Get-Plural $n 'élément traité' 'éléments traités'), (Format-Elapsed $el), $(if ($nFail) { '  ·  {0} en échec' -f $nFail } else { '' })
    # tableau : élément à gauche, résultat à droite en couleur (vert libéré, orange conservé, rouge échec)
    $sp = [Windows.Controls.StackPanel]::new()
    foreach ($id in $order) {
        $e = $R.Items[$id]; $st = Get-CleanRunState $e
        $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 0 3 0 3
        foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto; $cd.MaxWidth = 380 }; [void]$g.ColumnDefinitions.Add($cd) }
        $l = New-Text "$($e.Label)"; $l.Margin = New-Thickness 0 0 16 0
        $s = New-Text $st.T; $s.TextAlignment = 'Right'; $s.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $st.B)
        [Windows.Controls.Grid]::SetColumn($s, 1); [void]$g.Children.Add($l); [void]$g.Children.Add($s); [void]$sp.Children.Add($g)
    }
    $sv = [Windows.Controls.ScrollViewer]::new(); $sv.VerticalScrollBarVisibility = 'Auto'; $sv.MaxHeight = 440; $sv.Content = $sp
    $bx = [Windows.Controls.Border]::new(); $bx.BorderThickness = New-Thickness 1 1 1 1; $bx.CornerRadius = [Windows.CornerRadius]::new(6); $bx.Padding = New-Thickness 12 8 12 8; $bx.Child = $sv
    $bx.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bx.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $foot = $(if ($null -ne $Sync.SpaceGain -and [double]$Sync.SpaceGain -gt 0) { 'Espace libre gagné sur {0} (mesuré sur le disque) : {1}.' -f $env:SystemDrive, (Format-SizeUi ([double]$Sync.SpaceGain)) } else { '' })
    [void](Show-Dialog ($head + "`n`n" + $body) $(if ($nFail -or $nStop) { 'Warn' } else { 'Ok' }) $null $null $foot 680 $bx)
}

function Update-RestoreLast {
    $r = $Sync.RestoreLast
    if (-not $r -or $r -eq $Sync.RestoreShown) { return }
    $Sync.RestoreShown = $r
    # 2.0 b11 : pastille de l'en-tête de Système, une ligne ; orange sans point de restauration, neutre sinon
    $Ui.RestoreLast.Text = $(if ($r.Time) { 'Point de restauration ' + (Format-OvAge $r.Time) } elseif ($r.Error) { 'Points de restauration : état indisponible' } else { 'Aucun point de restauration' })
    $Ui.RestoreLast.ToolTip = $(if ($r.Time) { '{0:dd/MM/yyyy HH:mm}{1}' -f $r.Time, $(if ($r.Desc) { "  ·  $($r.Desc)" } else { '' }) } else { $null })
    $Ui.RestorePill.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($r.Time) { 'BtnBrush' } else { 'WarnBgBrush' }))
    $Ui.RestoreLast.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($r.Time) { 'FgBrush' } else { 'WarnFgBrush' }))
    # « Restaurer... » seulement s'il existe au moins un point
    $Ui.RestoreBack.Visibility = $(if ($r.Time) { 'Visible' } else { 'Collapsed' })
}
function Format-LastStamp([string]$Label, $Time, [string]$Suffix = '') {
    if ($null -eq $Time) { if ($Label -like '*rapport*') { 'aucun rapport' } else { 'jamais exécuté' } }
    else { "$Label`n{0:dd/MM/yyyy HH:mm}{1}" -f $Time, $(if ($Suffix) { " ($Suffix)" } else { '' }) }
}
$Ui.CleanQuick.Add_Click({ try { Invoke-OvClean } catch { Write-UiLog "Nettoyage : $($_.Exception.Message)" 'ERROR' } })
# « Nettoyer la sélection » (pied de la carte) : même traitement que le bouton du bas (liste confirmée avant)
