# ---------- Bilan des réglages en tête des onglets Système, Sécurité et Personnalisation (2.0 b11, maquette validée)
# « 6 sur 9 réglages comme conseillé » (pastilles vertes de l'onglet), barre d'avancement, légende des pastilles,
# bouton « Appliquer les recommandations », filtres Tous / À revoir / À appliquer.
$RecSum = @{ Built = @{}; Filter = @{ Perf = 'Tous'; Secu = 'Tous'; Perso = 'Tous' }; Hidden = @{ Perf = @(); Secu = @(); Perso = @() } }
$RecPages = @('Perf', 'Secu', 'Perso')

# « 6 sur 9 » ; 0 réglage lu : rien (bilan masqué tant que les réglages ne sont pas lus)
function Format-RecSummary([int]$Ok, [int]$Total) {
    if ($Total -le 0) { return '' }
    '{0} sur {1}' -f $Ok, $Total
}
# réglages de l'onglet qui ont une valeur conseillée (pastilles vertes ; les orange dépendent de l'usage) ; Off : ceux qui en diffèrent
function Get-RecCount([string]$Page) {
    $all = @(Get-RecTarget @('V') -All | Where-Object { "$($_.Row.Tweak.Page)" -eq $Page })
    $off = @($all | Where-Object { "$($_.V)" -ne "$($_.Row.Current)" })
    @{ Total = $all.Count; Ok = $all.Count - $off.Count; Off = $off }
}
function New-RecSummary([string]$Page) {
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('Panel'); $b.Padding = New-Thickness 18 14 18 14; $b.Tag = 'nocard'
    $g = [Windows.Controls.Grid]::new(); $b.Child = $g
    foreach ($w in '*', 'Auto', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }; [void]$g.ColumnDefinitions.Add($cd) }
    $left = [Windows.Controls.StackPanel]::new(); $left.VerticalAlignment = 'Center'; $left.Margin = New-Thickness 0 0 24 0
    $line = [Windows.Controls.TextBlock]::new(); $line.TextWrapping = 'Wrap'
    $big = [Windows.Documents.Run]::new('...'); $big.FontSize = 22; $big.FontWeight = [Windows.FontWeights]::SemiBold
    $rest = [Windows.Documents.Run]::new('  réglages comme conseillé'); $rest.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush')
    [void]$line.Inlines.Add($big); [void]$line.Inlines.Add($rest); [void]$left.Children.Add($line)
    $bar = [Windows.Controls.Grid]::new(); $bar.Height = 6; $bar.Margin = New-Thickness 0 10 0 0; $bar.HorizontalAlignment = 'Stretch'
    $tr = [Windows.Controls.Border]::new(); $tr.CornerRadius = [Windows.CornerRadius]::new(3); $tr.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
    $fill = [Windows.Controls.Border]::new(); $fill.CornerRadius = [Windows.CornerRadius]::new(3); $fill.HorizontalAlignment = 'Left'; $fill.Width = 0
    $fill.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'OkFgBrush')
    [void]$bar.Children.Add($tr); [void]$bar.Children.Add($fill); [void]$left.Children.Add($bar)
    [void]$g.Children.Add($left)
    # légende des pastilles (avant : dans le pied de page)
    $lg = [Windows.Controls.WrapPanel]::new(); $lg.VerticalAlignment = 'Center'; $lg.Margin = New-Thickness 0 0 24 0
    # 2.0 b32 : légende des niveaux de conseil (mêmes pastilles que les lignes : Set-RecDot)
    foreach ($x in @(@('V', 'Conseillé'), @('O', 'Selon l''usage'), @('R', 'Besoin précis'))) {
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.Margin = New-Thickness 0 2 16 2; $sp.ToolTip = $RecInfo[$x[0]].Tip
        $d = [Windows.Controls.Grid]::new(); $d.Width = 16; $d.Height = 16; $d.Margin = New-Thickness 0 0 6 0; $d.VerticalAlignment = 'Center'; Set-RecDot $d $x[0]
        $l = New-Text $x[1]; $l.FontSize = 12.5; $l.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($d); [void]$sp.Children.Add($l); [void]$lg.Children.Add($sp)
    }
    [Windows.Controls.Grid]::SetColumn($lg, 1); [void]$g.Children.Add($lg)
    $btn = [Windows.Controls.Button]::new(); $btn.Style = $Window.FindResource('PrimaryBtn'); $btn.Content = 'Appliquer les recommandations'; $btn.VerticalAlignment = 'Center'
    $btn.ToolTip = 'Réglages conseillés (pastilles vertes) de cet onglet : ils passent « À appliquer », à valider par « Appliquer la sélection ». Les réglages « selon l''usage » (orange) se choisissent ligne par ligne'
    $btn.Tag = $Page; $btn.Add_Click({ param($s, $e) Select-RecPage $s.Tag })
    [Windows.Controls.Grid]::SetColumn($btn, 2); [void]$g.Children.Add($btn)
    # filtres sous le bilan
    # page étroite : légende sous l'avancement (avant : avancement réduit à une colonne vide de quelques pixels, texte découpé
    # lettre par lettre dans une carte très haute)
    foreach ($h in 1, 1) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    $g.Tag = $lg
    $g.Add_SizeChanged({ param($s, $e)
        if (-not $e.WidthChanged) { return }
        $nar = $e.NewSize.Width -lt 760; $l = $s.Tag; if ($nar -eq ([Windows.Controls.Grid]::GetRow($l) -eq 1)) { return }
        [Windows.Controls.Grid]::SetRow($l, $(if ($nar) { 1 } else { 0 })); [Windows.Controls.Grid]::SetColumn($l, $(if ($nar) { 0 } else { 1 })); [Windows.Controls.Grid]::SetColumnSpan($l, $(if ($nar) { 3 } else { 1 }))
        $l.Margin = $(if ($nar) { New-Thickness 0 10 0 0 } else { New-Thickness 0 0 24 0 })
    })
    $fl = [Windows.Controls.DockPanel]::new(); $fl.Margin = New-Thickness 0 12 0 12
    $box = [Windows.Controls.Border]::new(); $box.Style = $Window.FindResource('SegBox'); $seg = [Windows.Controls.StackPanel]::new(); $seg.Orientation = 'Horizontal'; $box.Child = $seg
    $fb = @{}
    foreach ($f in 'Tous', 'À revoir', 'À appliquer') {
        $x = [Windows.Controls.Button]::new(); $x.Style = $Window.FindResource('SegBtn'); $x.Content = $f; $x.Tag = $(if ($f -eq 'Tous') { 'on' } else { '' })
        $x.DataContext = @{ Page = $Page; Filter = $f }
        $x.Add_Click({ param($s, $e) Set-RecFilter $s.DataContext.Page $s.DataContext.Filter })
        [void]$seg.Children.Add($x); $fb[$f] = $x
    }
    $hint = New-Text 'Survoler « ? » : ce que fait le réglage ; pastille orange : à choisir ligne par ligne, selon l''usage' 'Muted'; $hint.TextWrapping = 'Wrap'; $hint.VerticalAlignment = 'Center'; $hint.Margin = New-Thickness 14 0 0 0
    [void]$fl.Children.Add($box); [void]$fl.Children.Add($hint)
    $host_ = $Ui["${Page}Top"]; [void]$host_.Children.Add($b); [void]$host_.Children.Add($fl)
    $RecSum.Built[$Page] = @{ Card = $b; Big = $big; Fill = $fill; Bar = $bar; Btn = $btn; Filters = $fb; Line = $fl }
    $bar.Add_SizeChanged({ Request-RecSummary })
}
# recalcul du bilan regroupé : plusieurs clics ou redimensionnements rapprochés = un seul recalcul, 120 ms après le dernier
# (avant : bilan complet, pastilles de toutes les lignes et boutons des cartes recalculés à chaque clic et à chaque
# changement de taille de la barre)
function Request-RecSummary {
    if (-not $RecSum.Timer) {
        $RecSum.Timer = [Windows.Threading.DispatcherTimer]::new(); $RecSum.Timer.Interval = [TimeSpan]::FromMilliseconds(120)
        $RecSum.Timer.Add_Tick({ $RecSum.Timer.Stop(); try { Update-RecSummary } catch { Write-Ignored 'Bilan des réglages' $_ } })
    }
    $RecSum.Timer.Stop(); $RecSum.Timer.Start()
}
function Update-RecSummary {
    if (-not @($TweakRows).Count) { return }
    if ($RecSum.Timer) { $RecSum.Timer.Stop() }
    foreach ($r in @($TweakRows)) { try { Update-RowMeta $r } catch { Write-Ignored 'Ligne de réglage' $_ } }
    # réglages conseillés lus une seule fois pour les 3 onglets et les boutons des cartes (avant : une passe complète par
    # onglet, plus une par carte)
    $all = @(Get-RecTarget @('V') -All)
    $byPage = @{}; foreach ($pg in $RecPages) { $byPage[$pg] = @{ Total = 0; Off = [Collections.ArrayList]::new() } }
    foreach ($x in $all) {
        $e = $byPage["$($x.Row.Tweak.Page)"]; if (-not $e) { continue }
        $e.Total++; if ("$($x.V)" -ne "$($x.Row.Current)") { [void]$e.Off.Add($x) }
    }
    $stg = @{}; foreach ($r in @(Get-StagedRow)) { $k = $(if ($r.Entry) { 'Perf' } else { "$($r.Tweak.Page)" }); $stg[$k] = 1 + [int]$stg[$k] }
    foreach ($pg in $RecPages) {
        $u = $RecSum.Built[$pg]
        if (-not $u) { if ($Ui["${pg}Top"]) { New-RecSummary $pg; $u = $RecSum.Built[$pg] } else { continue } }
        $c = @{ Total = $byPage[$pg].Total; Off = @($byPage[$pg].Off) }; $c.Ok = $c.Total - $c.Off.Count
        $vis = $(if ($c.Total) { 'Visible' } else { 'Collapsed' })
        $u.Card.Visibility = $vis; $u.Line.Visibility = $vis
        if (-not $c.Total) { continue }
        $u.Big.Text = Format-RecSummary $c.Ok $c.Total
        $w = $u.Bar.ActualWidth; if ($w -gt 0) { $u.Fill.Width = $w * $c.Ok / $c.Total }
        $u.Btn.IsEnabled = $c.Off.Count -gt 0
        $u.Btn.Content = $(if ($c.Off.Count) { 'Appliquer les recommandations' } else { 'Tout est comme conseillé' })
        $nStaged = [int]$stg[$pg]
        $u.Filters['À revoir'].Content = $(if ($c.Off.Count) { 'À revoir ({0})' -f $c.Off.Count } else { 'À revoir' })
        $u.Filters['À appliquer'].Content = $(if ($nStaged) { 'À appliquer ({0})' -f $nStaged } else { 'À appliquer' })
    }
    # boutons « Conseillé (N) » : lignes qui diffèrent de leur valeur conseillée et pas déjà choisies à cette valeur
    $todo = [Collections.Generic.HashSet[object]]::new()
    foreach ($pg in $RecPages) { foreach ($x in $byPage[$pg].Off) { if ("$($x.Row.Staged)" -ne "$($x.V)") { [void]$todo.Add($x.Row) } } }
    Update-CardRecButton $todo
}
# 2.0 b16 : bouton « Conseillé (N) » en tête de chaque carte de réglages : met à la valeur conseillée (vertes)
# les seules lignes de cette carte qui en diffèrent, sans rien écrire (à valider par « Appliquer la sélection »)
$RecSum.CardBtns = [Collections.ArrayList]::new()
function Add-CardRecButton($C, $Rows) {
    $hdr = $C.Body.Children[0]; if (-not ($hdr -is [Windows.Controls.Grid])) { return }
    $col = Add-AutoColumn $hdr
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('ActionBtn'); $b.Padding = New-Thickness 10 0 10 0; $b.VerticalAlignment = 'Top'; $b.Margin = New-Thickness 10 -4 0 0
    $b.Visibility = 'Collapsed'; $b.DataContext = @($Rows)
    $b.Add_Click({ param($s, $e) Select-RecRow @($s.DataContext) })
    [Windows.Controls.Grid]::SetColumn($b, $col); [void]$hdr.Children.Add($b)
    [void]$RecSum.CardBtns.Add($b)
}
# lignes d'une liste qui diffèrent de leur valeur conseillée (vertes) et pas déjà choisies à cette valeur
function Get-RecRowTarget($Rows) {
    $set = [Collections.Generic.HashSet[object]]::new(); foreach ($r in @($Rows)) { [void]$set.Add($r) }
    foreach ($t in @(Get-RecTarget @('V'))) { if ($set.Contains($t.Row) -and "$($t.Row.Staged)" -ne "$($t.V)") { $t } }
}
function Update-CardRecButton($Todo) {
    foreach ($b in @($RecSum.CardBtns)) {
        $n = 0; foreach ($r in @($b.DataContext)) { if ($Todo.Contains($r)) { $n++ } }
        $b.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
        $b.Content = 'Conseillé ({0})' -f $n
        $b.ToolTip = '{0} {1} de cette carte à mettre à la valeur conseillée (à valider par « Appliquer la sélection »)' -f $n, (Get-Plural $n 'réglage' 'réglages')
    }
}
function Select-RecRow($Rows) {
    $t = @(Get-RecRowTarget $Rows)
    if (-not $t.Count) { Show-Toast 'Rien à changer : cette carte est déjà comme conseillé'; return }
    $script:StageBatch = $true
    try { foreach ($x in $t) { Set-RowDisplay $x.Row $x.V; Set-Staged $x.Row $x.V } } finally { $script:StageBatch = $false; Update-ApplyButton }
    Write-UiLog ('Recommandations d''une carte : {0} {1} en attente, à valider par « Appliquer la sélection ».' -f $t.Count, (Get-Plural $t.Count 'réglage' 'réglages')) 'APP'
    Show-Toast ('{0} {1} : valider par « Appliquer la sélection »' -f $t.Count, (Get-Plural $t.Count 'réglage sélectionné' 'réglages sélectionnés'))
    Update-RecSummary
}
# lignes gardées par un filtre : À revoir = valeur conseillée différente (vertes) ; À appliquer = préparées
function Test-RecRowShown($R, [string]$Filter, $Off) {
    switch ($Filter) {
        'À revoir' { return [bool](@($Off | Where-Object { $_.Row -eq $R }).Count) }
        'À appliquer' { return $null -ne $R.Staged }
        default { return $true }
    }
}
function Set-RecFilter([string]$Page, [string]$Filter) {
    $u = $RecSum.Built[$Page]; if (-not $u) { return }
    $RecSum.Filter[$Page] = $Filter
    foreach ($k in $u.Filters.Keys) { $u.Filters[$k].Tag = $(if ($k -eq $Filter) { 'on' } else { '' }) }
    # éléments masqués par le filtre précédent : réaffichés (seulement eux : une ligne masquée ailleurs le reste)
    foreach ($el in @($RecSum.Hidden[$Page])) { $el.Visibility = 'Visible' }
    $RecSum.Hidden[$Page] = @()
    if ($Filter -eq 'Tous') { return }
    $off = @((Get-RecCount $Page).Off)
    $rows = @(@($TweakRows | Where-Object { "$($_.Tweak.Page)" -eq $Page }) + @($(if ($Page -eq 'Perf') { @($StartupRows) } else { @() })))
    $hid = [Collections.ArrayList]::new(); $keepCards = [Collections.Generic.HashSet[object]]::new()
    foreach ($r in $rows) {
        if (Test-RecRowShown $r $Filter $off) {
            $p = $r.Row; while ($p -and -not ($p -is [Windows.Controls.Border] -and "$($p.Tag)" -like 'card:*')) { $p = [Windows.LogicalTreeHelper]::GetParent($p) }
            if ($p) { [void]$keepCards.Add($p) }
        } elseif ("$($r.Row.Visibility)" -eq 'Visible') { $r.Row.Visibility = 'Collapsed'; [void]$hid.Add($r.Row) }
    }
    # cartes sans ligne retenue (licence, applications préinstallées...) masquées pendant le filtre
    foreach ($c in @(Get-AllPageCard $Page)) { if (-not $keepCards.Contains($c.El) -and "$($c.El.Visibility)" -eq 'Visible') { $c.El.Visibility = 'Collapsed'; [void]$hid.Add($c.El) } }
    $RecSum.Hidden[$Page] = @($hid)
    if (-not $keepCards.Count) { Show-Toast $(if ($Filter -eq 'À appliquer') { 'Aucun réglage à appliquer' } else { 'Rien à revoir : tout est comme conseillé' }) }
}
