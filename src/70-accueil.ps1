$InfoUI = @{}

$KCores = 'c' + [char]0x0153 + 'urs'
$SmbJunk = '^(?i)(to be filled.*|default string|system (product name|version|family|manufacturer|serial number)|not (specified|applicable|available)|none|n/?a|oem|o\.e\.m\.?|unknown|invalid|empty|x+|0+|[\s.\-_0]*)$'
# Icône « Copier » en haut à droite d'une carte, affichée au survol : copie le contenu de la carte seule
$CardCopyClick = {
    param($s, $e)
    $sb = [System.Text.StringBuilder]::new()
    Add-InfoLine $s.Tag $sb
    # copie commune (5 essais si le presse-papiers est occupé, échec signalé), retour « Copié » sur l'icône
    [void](Invoke-CopyButton $s $sb.ToString().Trim() 'Copié')
}
function Add-InfoCard($C, $Column) {
    Add-CardCopy $C; $C.Body.Children[0].Margin = New-Thickness 16 14 16 8
    $sp = [Windows.Controls.Border]::new(); $sp.Height = 12; [void]$C.Body.Children.Add($sp)
    $C.Card.Margin = New-Thickness 0 0 0 14; [void]$Column.Children.Add($C.Card)
}
# section de la carte Mises à jour (2.0) : trait de séparation (sauf la 1re), titre, date de la dernière recherche à droite
# $Right : boutons d'en-tête de la section (2.0 b17 : Rechercher de nouveau, Suspendre), à droite de l'ancienneté
function Add-UpdSection($Body, [string]$Title, [bool]$Sep, $Right = $null) {
    if ($Sep) { $ln = [Windows.Controls.Border]::new(); $ln.Height = 1; $ln.Margin = New-Thickness 42 14 16 12; $ln.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush'); [void]$Body.Children.Add($ln) }
    $d = [Windows.Controls.DockPanel]::new(); $d.Margin = New-Thickness 42 0 16 4
    $age = New-Text '' 'Muted'; $age.TextWrapping = 'NoWrap'; $age.TextTrimming = 'CharacterEllipsis'; $age.VerticalAlignment = 'Center'; $age.Margin = New-Thickness 12 0 0 0
    $ti = New-Text $Title; $ti.FontSize = 14; $ti.FontWeight = [Windows.FontWeights]::SemiBold; $ti.TextWrapping = 'NoWrap'; $ti.VerticalAlignment = 'Center'
    [Windows.Controls.DockPanel]::SetDock($ti, 'Left'); [void]$d.Children.Add($ti)
    if ($Right) { [Windows.Controls.DockPanel]::SetDock($Right, 'Right'); $Right.Margin = New-Thickness 10 0 0 0; [void]$d.Children.Add($Right) }
    [void]$d.Children.Add($age)
    $age.TextAlignment = 'Right'; [void]$Body.Children.Add($d)
    $age
}
# Petit texte gris dans l'en-tête de carte, à gauche des icônes (ancienneté d'une donnée)
function Add-CardLabel($C) {
    $hdr = $C.Body.Children[0]
    $t = New-Text '' 'Muted'; $t.FontSize = 11; $t.VerticalAlignment = 'Top'; $t.Margin = New-Thickness 8 4 4 0
    [Windows.Controls.Grid]::SetColumn($t, (Add-AutoColumn $hdr)); [void]$hdr.Children.Add($t)
    $t
}
function Add-CardCopy($C) { [void](Add-CardIcon $C 0xE8C8 'Copier' $CardCopyClick -Hover) }
# ---------- Moniteur d'activité (Accueil) : processeur (GetSystemTimes), mémoire (GlobalMemoryStatusEx), réseau
# (octets des cartes physiques actives). Relevé chaque seconde, uniquement quand l'Accueil est affiché : aucune charge sinon.
$Act = @{ N = 60; Tiles = @{}; Prev = $null }
function Format-Rate([double]$B) {
    if ($B -lt 1KB) {
        '{0:N0} o/s' -f $B
    } elseif ($B -lt 1MB) {
        '{0:N1} Ko/s' -f ($B / 1KB)
    } elseif ($B -lt 1GB) {
        '{0:N1} Mo/s' -f ($B / 1MB)
    } else {
        '{0:N2} Go/s' -f ($B / 1GB)
    }
}
# 2.0 : 4 cartes (processeur, mémoire, réseau, disque) : libellé et détail sur la 1re ligne, grande valeur, courbe des
# 60 dernières secondes dessous, à la couleur de la mesure ; 4 colonnes, 2 sur une page étroite, 1 très étroite
function New-ActTile([string]$Key, [string]$Label, [string]$Color, [bool]$Two) {
    if (-not $Act.Band) {
        $ug = [Windows.Controls.Primitives.UniformGrid]::new(); $ug.Columns = 4; $ug.Margin = New-Thickness -6 0 -6 0
        $ug.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 440) { 1 } elseif ($e.NewSize.Width -lt 860) { 2 } else { 4 }); if ($s.Columns -ne $n) { $s.Columns = $n } })
        [void]$Ui.ActGrid.Children.Add($ug); $Act.Band = $ug
    }
    $bd = [Windows.Controls.Border]::new(); $bd.Style = $Window.FindResource('Panel'); $bd.Padding = New-Thickness 16 12 16 10; $bd.Margin = New-Thickness 6 0 6 12
    $sp = [Windows.Controls.StackPanel]::new(); $bd.Child = $sp
    # libellé ajouté en premier : titre de la section pour la recherche ; détail à droite
    $top = [Windows.Controls.DockPanel]::new(); [void]$sp.Children.Add($top)
    $lab = New-Text $Label 'Muted'; $lab.TextWrapping = 'NoWrap'
    $det = New-Text '' 'Muted'; $det.TextWrapping = 'NoWrap'; $det.TextTrimming = 'CharacterEllipsis'; $det.TextAlignment = 'Right'; $det.Margin = New-Thickness 10 0 0 0
    [Windows.Controls.DockPanel]::SetDock($lab, 'Left'); [void]$top.Children.Add($lab); [void]$top.Children.Add($det)
    $val = New-Text '...'; $val.FontSize = 26; $val.FontWeight = [Windows.FontWeights]::SemiBold; $val.TextWrapping = 'NoWrap'; $val.Margin = New-Thickness 0 2 0 0
    [void]$sp.Children.Add($val)
    $cv = [Windows.Controls.Canvas]::new(); $cv.ClipToBounds = $true; $cv.Height = 36; $cv.Margin = New-Thickness 0 6 0 0; [void]$sp.Children.Add($cv)
    $fill = [Windows.Shapes.Polygon]::new(); $fill.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $Color); $fill.Opacity = 0.16
    $line = [Windows.Shapes.Polyline]::new(); $line.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, $Color)
    $line.StrokeThickness = 1.6; $line.StrokeLineJoin = 'Round'
    [void]$cv.Children.Add($fill); [void]$cv.Children.Add($line)
    $line2 = $null
    if ($Two) {
        $line2 = [Windows.Shapes.Polyline]::new(); $line2.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, 'WarnFgBrush')
        $line2.StrokeThickness = 1.3; $line2.StrokeLineJoin = 'Round'; [void]$cv.Children.Add($line2)
    }
    [void]$Act.Band.Children.Add($bd)
    $t = @{ Value = $val; Detail = $det; Canvas = $cv; Fill = $fill; Line = $line; Line2 = $line2; H1 = [Collections.Generic.List[double]]::new(); H2 = [Collections.Generic.List[double]]::new(); Max = 100.0; Border = $bd }
    $cv.Tag = $t; $cv.Add_SizeChanged({ param($s, $e) Update-ActGraph $s.Tag })
    $Act.Tiles[$Key] = $t
}
# activité des disques (% du temps occupé, comme le Gestionnaire des tâches) : disque le plus occupé entre 2 relevés de
# [_OlivM.Perf]::Disk() (octets lus, écrits, puis par disque : numéro, temps d'inactivité, horodatage)
function Get-DiskBusy($Prev, $Cur) {
    $old = @{}; for ($i = 2; $i + 2 -lt @($Prev).Count; $i += 3) { $old[[long]$Prev[$i]] = @([double]$Prev[$i + 1], [double]$Prev[$i + 2]) }
    $mx = [double]0
    for ($i = 2; $i + 2 -lt @($Cur).Count; $i += 3) {
        $o = $old[[long]$Cur[$i]]; if (-not $o) { continue }
        $dq = [double]$Cur[$i + 2] - $o[1]; if ($dq -le 0) { continue }
        $bz = 100 * (1 - ([double]$Cur[$i + 1] - $o[0]) / $dq)
        $mx = [math]::Max($mx, [math]::Min([double]100, [math]::Max([double]0, $bz)))
    }
    $mx
}function Update-ActGraph($T) {
    $w = $T.Canvas.ActualWidth; $h = $T.Canvas.ActualHeight; if ($w -le 0 -or $h -le 0) { return }
    $n = $Act.N; $step = $w / ($n - 1); $mx = [math]::Max($T.Max, 1)
    $mk = {
        param($Hist, [bool]$Close)
        $pc = [Windows.Media.PointCollection]::new()
        $c = $Hist.Count; $x0 = ($n - $c) * $step
        for ($i = 0; $i -lt $c; $i++) { [void]$pc.Add([Windows.Point]::new($x0 + $i * $step, $h - 1 - [math]::Min([double]1, $Hist[$i] / $mx) * ($h - 2))) }
        if ($Close -and $c) { [void]$pc.Add([Windows.Point]::new($w, $h)); [void]$pc.Add([Windows.Point]::new($x0, $h)) }
        , $pc
    }
    $T.Line.Points = & $mk $T.H1 $false; $T.Fill.Points = & $mk $T.H1 $true
    if ($T.Line2) { $T.Line2.Points = & $mk $T.H2 $false }
}
function Push-ActValue($T, [double]$V, [double]$V2) {
    $T.H1.Add($V); if ($T.H1.Count -gt $Act.N) { $T.H1.RemoveAt(0) }
    if ($T.Line2) { $T.H2.Add($V2); if ($T.H2.Count -gt $Act.N) { $T.H2.RemoveAt(0) } }
}
function Get-NetByteCount {
    # cartes matérielles comptées par Windows (comme le moniteur de ressources) ; liste filtrée par nom en repli
    $p = $null; try { $p = [_OlivM.NetIf]::Physical() } catch { $p = $null }
    if ($p) { return @($p[0], $p[1]) }
    $rx = [double]0; $tx = [double]0
    # cartes retenues relues toutes les 5 s seulement (énumération et filtre de chaque carte : avant, à chaque seconde)
    if (-not $Act.Nics -or ([DateTime]::UtcNow - $Act.NicsAt).TotalSeconds -ge 5) {
        $Act.Nics = @(foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            # cartes physiques actives : VPN, Hyper-V, VMware... écartés (le même trafic passerait 2 fois)
            if ("$($n.OperationalStatus)" -ne 'Up' -or "$($n.NetworkInterfaceType)" -in 'Loopback', 'Tunnel') { continue }
            if ("$($n.Description) $($n.Name)" -match '(?i)hyper-v|vethernet|virtual|vmware|virtualbox|tap-|wintun|wireguard|tailscale|zerotier|loopback|bluetooth|teredo|isatap|6to4|wan miniport') { continue }
            $n
        })
        $Act.NicsAt = [DateTime]::UtcNow
    }
    foreach ($n in $Act.Nics) {
        try { $st = $n.GetIPStatistics() } catch { try { $st = $n.GetIPv4Statistics() } catch { continue } }
        $rx += [double]$st.BytesReceived; $tx += [double]$st.BytesSent
    }
    @($rx, $tx)
}
function Update-Activity {
    if (-not $Act.Tiles.Count) { return }
    $now = [DateTime]::UtcNow
    $tm = $null; try { $tm = [_OlivM.Perf]::Times() } catch { Write-Ignored 'Mesure du processeur' $_ }
    $net = Get-NetByteCount
    $dsk = $null; if ($Act.Tiles.Disk) { try { $dsk = [_OlivM.Perf]::Disk() } catch { Write-Ignored 'Mesure des disques' $_ } }
    $p = $Act.Prev; $Act.Prev = @{ T = $now; Times = $tm; Net = $net; Disk = $dsk }
    if (-not $p) { return }
    $dt = ($now - $p.T).TotalSeconds; if ($dt -le 0.2) { return }
    # processeur : 1 - inactif / (noyau + utilisateur) ; GetSystemTimes compte l'inactif dans le temps noyau
    if ($tm -and $p.Times) {
        $di = $tm[0] - $p.Times[0]; $dk = $tm[1] - $p.Times[1]; $du = $tm[2] - $p.Times[2]; $tot = $dk + $du
        $cpu = $(if ($tot -gt 0) { [math]::Max([double]0, [math]::Min([double]100, 100 * ($tot - $di) / $tot)) } else { 0 })
        $t = $Act.Tiles.Cpu; Push-ActValue $t $cpu 0
        $t.Value.Text = '{0:N0} %' -f $cpu
        $t.Detail.Text = 'max 1 min : {0:N0} %' -f [Linq.Enumerable]::Max($t.H1)
        Update-ActGraph $t
    }
    $m = $null; try { $m = [_OlivM.Perf]::Mem() } catch { Write-Ignored 'Mesure de la mémoire' $_ }
    if ($m) {
        $total = [double]$m[0]; $used = $total - [double]$m[1]; $pct = $(if ($total) { 100 * $used / $total } else { 0 })
        $t = $Act.Tiles.Mem; Push-ActValue $t $pct 0
        # 2.0 : mémoire utilisée en Go (grande valeur), total et pourcentage en détail
        $t.Value.Text = '{0:N1} Go' -f ($used / 1GB)
        $t.Detail.Text = 'sur {0:N1} Go  ·  {1:N0} %' -f ($total / 1GB), $pct
        Update-ActGraph $t
    }
    # réseau : compteurs remis à zéro (carte reconnectée) = débit ignoré pour ce relevé
    $down = [math]::Max([double]0, ($net[0] - $p.Net[0]) / $dt); $up = [math]::Max([double]0, ($net[1] - $p.Net[1]) / $dt)
    $t = $Act.Tiles.Net; Push-ActValue $t $down $up
    # maximum par Linq (Measure-Object : pipeline sur 60 valeurs, deux fois par seconde)
    $t.Max = [math]::Max([double]64KB, [math]::Max([Linq.Enumerable]::Max($t.H1), [Linq.Enumerable]::Max($t.H2)) * 1.15)
    $t.Value.Text = Format-Rate ($down + $up)
    $t.Detail.Text = '{0} {1}   {2} {3}' -f [char]0x2191, (Format-Rate $up), [char]0x2193, (Format-Rate $down)
    $t.Value.ToolTip = "Réception : $(Format-Rate $down)`nEnvoi : $(Format-Rate $up)"
    Update-ActGraph $t
    # disques ($dsk : $dk est le temps noyau du processeur, plus haut) : activité du disque le plus occupé (grande valeur), débit total lu et écrit en détail
    $t = $Act.Tiles.Disk
    if ($t -and @($dsk).Count -ge 5 -and @($p.Disk).Count -ge 5) {
        $busy = Get-DiskBusy $p.Disk $dsk
        $rd = [math]::Max([double]0, ([double]$dsk[0] - [double]$p.Disk[0]) / $dt); $wr = [math]::Max([double]0, ([double]$dsk[1] - [double]$p.Disk[1]) / $dt)
        Push-ActValue $t $busy 0
        $t.Value.Text = '{0:N0} %' -f $busy
        $t.Detail.Text = Format-Rate ($rd + $wr)
        $t.Border.ToolTip = "Activité du disque le plus occupé`nLecture : $(Format-Rate $rd)`nÉcriture : $(Format-Rate $wr)`nClic : détail par processus (moniteur de ressources)"
        Update-ActGraph $t
    } elseif ($t -and -not @($dsk).Count) { $t.Value.Text = 'indisponible'; $t.Detail.Text = '' }
}
function Initialize-Activity {
    $Ui.ActGrid.Children.Clear(); $Act.Tiles = @{}; $Act.Prev = $null; $Act.Band = $null
    New-ActTile 'Cpu' 'Processeur' 'AccentBrush' $false
    New-ActTile 'Mem' 'Mémoire' 'MemChartBrush' $false
    # 2.0 b22 : même ordre que le moniteur de ressources (Processeur, Mémoire, Disque, Réseau)
    New-ActTile 'Disk' 'Disque' 'DiskChartBrush' $false
    New-ActTile 'Net' 'Réseau' 'OkFgBrush' $true
    # clic sur une carte : moniteur de ressources sur l'onglet correspondant (appui et relâchement sur
    # la même zone)
    foreach ($k in 'Cpu', 'Mem', 'Disk', 'Net') {
        $b = $Act.Tiles[$k].Border; $b.Cursor = [Windows.Input.Cursors]::Hand; $b.Tag = $k
        $b.ToolTip = 'Clic : détail par processus (moniteur de ressources)'
        $b.Add_MouseLeftButtonDown({ param($s, $e) $Act.Press = $s })
        $b.Add_MouseLeftButtonUp({
            param($s, $e)
            if (-not [object]::ReferenceEquals($Act.Press, $s)) { return }
            $Act.Press = $null
            try { Show-ResourceMonitor "$($s.Tag)" } catch { Write-UiLog "Moniteur de ressources : $($_.Exception.Message)" 'ERROR' }
        })
        Enable-KeyClick $b { param($s) try { Show-ResourceMonitor "$($s.Tag)" } catch { Write-UiLog "Moniteur de ressources : $($_.Exception.Message)" 'ERROR' } }
    }
    $Act.Tiles.Net.Border.ToolTip = "Courbe : réception (vert), envoi (orange) ; cartes physiques uniquement`nClic : détail par processus (moniteur de ressources)"
    Update-Activity
    if (-not $Act.Timer) {
        $Act.Timer = [Windows.Threading.DispatcherTimer]::new(); $Act.Timer.Interval = [TimeSpan]::FromSeconds(1)
        $Act.Timer.Add_Tick({
            if (-not (Test-AnimBusy) -and $Ui.PageInfo.Visibility -eq 'Visible' -and $Window.WindowState -ne 'Minimized' -and $Window.IsVisible) {
                try { Update-Activity } catch { Write-Ignored 'Moniteur d''activité' $_ }
            }
        })
        $Act.Timer.Start()
    }
}
# ---------- 2.0 : fiche Ce PC et tuiles Matériel
# icônes dessinées du processeur et de la mémoire (mêmes que le moniteur d'activité)
$IconPathCpu = 'M6,6 H14 V14 H6 Z M8.5,8.5 H11.5 V11.5 H8.5 Z M8,3 V6 M10,3 V6 M12,3 V6 M8,14 V17 M10,14 V17 M12,14 V17 M3,8 H6 M3,10 H6 M3,12 H6 M14,8 H17 M14,10 H17 M14,12 H17'
$IconPathMem = 'M1,4 H19 V11 H1 Z M4,11 V14 M7,11 V14 M10,11 V14 M13,11 V14 M16,11 V14 M3.5,6.5 H6.5 V8.5 H3.5 Z M8.5,6.5 H11.5 V8.5 H8.5 Z M13.5,6.5 H16.5 V8.5 H13.5 Z'
# lignes de données masquées d'une carte : gardées pour la copie de la carte (Add-InfoLine) et le rapport
function New-KvDataPanel { $p = [Windows.Controls.StackPanel]::new(); $p.Visibility = 'Collapsed'; $p.Tag = 'kvdata'; $p }
# icône d'une tuile : glyphe (nombre) ou tracé (texte)
function New-TileIcon($Icon, [double]$Size) {
    if ($Icon -is [string]) {
        $pa = [Windows.Shapes.Path]::new(); $pa.Data = [Windows.Media.Geometry]::Parse($Icon); $pa.StrokeThickness = 1.4; $pa.Width = 20; $pa.Height = 18; $pa.Stretch = 'Uniform'
        $pa.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, 'AccentBrush'); return $pa
    }
    $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char][int]$Icon; $ic.FontFamily = $FontIconUi; $ic.FontSize = $Size
    $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); $ic
}
# tuile d'un composant : suit la ligne masquée $Field (texte, couleur, libellé, visibilité, infobulle) par liaisons
function New-SpecTile($Field, $Icon) {
    $row = $Field.Parent.Parent; $key = $Field.Parent.Children[0]
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(8); $b.Padding = New-Thickness 12 10 12 10; $b.Margin = New-Thickness 4 4 4 4
    $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush')
    $g = [Windows.Controls.Grid]::new(); $b.Child = $g
    foreach ($w in 'Auto', '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $ic = New-TileIcon $Icon 18; $ic.Margin = New-Thickness 0 2 12 0; $ic.VerticalAlignment = 'Top'; [void]$g.Children.Add($ic)
    $st = [Windows.Controls.StackPanel]::new(); [Windows.Controls.Grid]::SetColumn($st, 1); [void]$g.Children.Add($st)
    $lab = New-Text '' 'Muted'; $lab.TextWrapping = 'NoWrap'; $lab.TextTrimming = 'CharacterEllipsis'; [void]$st.Children.Add($lab)
    # 2.0.2 : valeur sélectionnable et copiable (Ctrl+C, clic droit > Copier) comme les lignes des autres cartes
    $val = New-SelText '' 'FgBrush'; $val.FontWeight = [Windows.FontWeights]::SemiBold; $val.Margin = New-Thickness 0 2 0 0; $val.MaxHeight = 40; $val.TextWrapping = 'Wrap'; [void]$st.Children.Add($val)
    $bind = { param($El, $Prop, $Src, [string]$Path) $x = [Windows.Data.Binding]::new($Path); $x.Source = $Src; $x.Mode = 'OneWay'; [void]$El.SetBinding($Prop, $x) }
    & $bind $lab ([Windows.Controls.TextBlock]::TextProperty) $key 'Text'
    & $bind $val ([Windows.Controls.TextBox]::TextProperty) $Field 'Text'
    & $bind $val ([Windows.Controls.Control]::ForegroundProperty) $Field 'Foreground'
    & $bind $b ([Windows.UIElement]::VisibilityProperty) $row 'Visibility'
    # info-bulle : valeur complète et précision de la ligne (nom entier du processeur, source du n° de série, pilote...),
    # sur le texte comme autour (avant : le texte seul, qui cachait la précision posée sur la ligne masquée)
    & $bind $b ([Windows.FrameworkElement]::ToolTipProperty) $val 'ToolTip'
    $Field.Resources['_tile'] = $val; $upd = [EventHandler]{ param($s, $e) $fd = $(if ($s -is [Windows.Controls.TextBox]) { $s } else { $s.Children[1] }); $fd.Resources['_tile'].ToolTip = Get-SpecTip "$($fd.Text)" $fd.ToolTip $fd.Parent.ToolTip }
    $tp = [Windows.FrameworkElement]::ToolTipProperty
    [ComponentModel.DependencyPropertyDescriptor]::FromProperty($tp, [Windows.Controls.TextBox]).AddValueChanged($Field, $upd)
    [ComponentModel.DependencyPropertyDescriptor]::FromProperty($tp, [Windows.Controls.Grid]).AddValueChanged($Field.Parent, $upd)
    [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.TextBox]::TextProperty, [Windows.Controls.TextBox]).AddValueChanged($Field, $upd)
    @{ Root = $b; Grid = $g; Value = $val; Body = $st; Label = $lab }
}
function Get-SpecTip([string]$Text, $Tip, $Full) {
    $t = @(@($Text, "$Full", "$Tip") | Where-Object { $_.Trim() } | Select-Object -Unique) -join "`n"
    $(if ($t) { $t } else { $null })
}
# 2.0.1 : tuiles Matériel en grille (2 colonnes, 1 si la carte est étroite), tuiles masquées sautées ; tuile Mémoire
# dépliée = étendue sur toute la largeur, détail de la mémoire dedans (avant : UniformGrid, détail sous les tuiles)
function Update-SpecLayout {
    $g = $InfoUI.SpecGrid; if (-not $g) { return }
    $n = $(if ($g.ActualWidth -gt 0 -and $g.ActualWidth -lt 360) { 1 } else { 2 })
    $r = 0; $c = 0
    foreach ($t in @($InfoUI.SpecTiles)) {
        if ("$($t.Visibility)" -eq 'Collapsed') { continue }
        $wide = $n -gt 1 -and $t -eq $InfoUI.RamRow -and [bool]$InfoUI.RamOpen
        if ($wide -and $c -gt 0) { $r++; $c = 0 }
        [Windows.Controls.Grid]::SetRow($t, $r); [Windows.Controls.Grid]::SetColumn($t, $c); [Windows.Controls.Grid]::SetColumnSpan($t, $(if ($wide) { $n } else { 1 }))
        if ($wide) { $c = $n } else { $c++ }
        if ($c -ge $n) { $r++; $c = 0 }
    }
    $rows = [int][math]::Max([double]1, $r + [int]($c -gt 0))
    while ($g.RowDefinitions.Count -lt $rows) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    while ($g.RowDefinitions.Count -gt $rows) { $g.RowDefinitions.RemoveAt($g.RowDefinitions.Count - 1) }
    $g.ColumnDefinitions[1].Width = $(if ($n -gt 1) { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::new(0) })
}
# fiche d'identité du poste, en tête de l'Accueil (2.0) : icône, nom du poste en grand, modèle et Windows, pastilles d'état
# (allumé depuis, redémarrage, domaine, compte, date d'installation, dossier des journaux)
function New-PcHero {
    $root = [Windows.Controls.StackPanel]::new()
    $g = [Windows.Controls.Grid]::new(); [void]$root.Children.Add($g)
    foreach ($w in 'Auto', '*') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $ci = [Windows.Controls.Border]::new(); $ci.Width = 64; $ci.Height = 64; $ci.CornerRadius = [Windows.CornerRadius]::new(16); $ci.Margin = New-Thickness 0 0 18 0
    $ci.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentSoftBrush')
    $gl = New-TileIcon 0xE7F8 30; $gl.HorizontalAlignment = 'Center'; $gl.VerticalAlignment = 'Center'; $ci.Child = $gl; [void]$g.Children.Add($ci)
    $st = [Windows.Controls.StackPanel]::new(); $st.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($st, 1); [void]$g.Children.Add($st)
    $nm = New-Text $env:COMPUTERNAME; $nm.FontSize = 26; $nm.FontWeight = [Windows.FontWeights]::SemiBold; $nm.TextWrapping = 'NoWrap'; $nm.TextTrimming = 'CharacterEllipsis'; [void]$st.Children.Add($nm)
    $wn = New-Text '' 'Muted'; $wn.Margin = New-Thickness 0 3 0 0; [void]$st.Children.Add($wn)
    $wp = [Windows.Controls.WrapPanel]::new(); $wp.Margin = New-Thickness 0 16 0 0; [void]$root.Children.Add($wp)
    $h = @{ Root = $root; Win = $wn }
    foreach ($ch in @(@('Up', 0xE823), @('Reboot', 0xE777), @('Dom', 0xE968), @('User', 0xE77B), @('Inst', 0xE787), @('Logs', 0xE8B7))) { $h[$ch[0]] = New-HeroChip $ch[1]; [void]$wp.Children.Add($h[$ch[0]].B) }
    # pastille Journaux : ouvre le dossier des journaux (avant : ligne soulignée de la carte Ce PC)
    $lb = $h.Logs.B; $lb.Cursor = [Windows.Input.Cursors]::Hand
    $lb.Add_MouseEnter({ param($s, $e) $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BtnHoverBrush') })
    $lb.Add_MouseLeave({ param($s, $e) $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush') })
    $lb.Add_MouseLeftButtonUp({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $LogDir); Show-Toast 'Dossier des journaux ouvert' })
    Enable-KeyClick $lb { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $LogDir); Show-Toast 'Dossier des journaux ouvert' }
    Set-HeroChip $h.Logs 'Journaux' '' ('Ouvrir le dossier des journaux' + [Environment]::NewLine + $LogDir)
    $h
}
function New-HeroChip([int]$Glyph) {
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(14); $b.Padding = New-Thickness 11 5 13 6; $b.Margin = New-Thickness 0 0 8 8; $b.Visibility = 'Collapsed'
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $b.Child = $sp
    $i = [Windows.Controls.TextBlock]::new(); $i.Text = [string][char]$Glyph; $i.FontFamily = $FontIconUi; $i.FontSize = 12; $i.Margin = New-Thickness 0 1 7 0; $i.VerticalAlignment = 'Center'; [void]$sp.Children.Add($i)
    $tx = [Windows.Controls.TextBlock]::new(); $tx.VerticalAlignment = 'Center'; [void]$sp.Children.Add($tx)
    @{ B = $b; I = $i; T = $tx }
}
# pastille : texte vide = masquée ; niveau ok / warn / neutre
function Set-HeroChip($C, [string]$Text, [string]$Lvl, $Tip) {
    if (-not $Text) { $C.B.Visibility = 'Collapsed'; return }
    $C.T.Text = $Text; $C.B.ToolTip = $Tip; $C.B.Visibility = 'Visible'
    $bg = $(switch ($Lvl) { 'ok' { 'OkBgBrush' } 'warn' { 'WarnBgBrush' } default { 'BgBrush' } }); $fg = $(switch ($Lvl) { 'ok' { 'OkFgBrush' } 'warn' { 'WarnFgBrush' } default { 'FgBrush' } })
    $C.B.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $bg)
    foreach ($x in $C.I, $C.T) { $x.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $fg) }
}
# texte de la pastille d'un redémarrage programmé, d'après la ligne « Redémarrage en attente » (Update-InfoFast) ; vide
# si aucun n'est programmé
function Get-RebootChipText([string]$Row) {
    if ($Row -match 'programmé (à \d{2}:\d{2}|le \d{2}/\d{2} à \d{2}:\d{2})( par Windows Update)?') { return 'Redémarrage programmé {0}{1}' -f $Matches[1], $Matches[2] }
    ''
}
function Update-PcHero {
    $h = $InfoUI.PcHero; $f = $InfoUI.F; if (-not $h -or -not $f) { return }
    # sous le nom : modèle et Windows
    $w = (@("$($f['Modèle'].Text)".Trim(), "$($f['Windows'].Text)".Trim()) | Where-Object { $_ }) -join '  ·  '
    if ($h.Win.Text -ne $w) { $h.Win.Text = $w }; $h.Win.ToolTip = $f['Windows'].ToolTip
    # allumé depuis : jours et heures seulement (minutes et secondes dans l'infobulle) ; orange à 14 jours
    $up = "$($f['Allumé depuis'].Text)"; $upShort = $(if ($up) { Format-UpShort ([TimeSpan]::FromMilliseconds([_OlivM.Duree]::Allume())) } else { '' })
    $long = [_OlivM.Duree]::Allume() -ge 14 * 86400000L
    $tip = (@($(if ($f['Dernier démarrage'].Text) { 'Démarré le ' + $f['Dernier démarrage'].Text }), $(if ($up) { 'Allumé depuis ' + $up }), $(if ($long) { 'Un redémarrage régulier applique les mises à jour et libère la mémoire.' })) | Where-Object { $_ }) -join "`n"
    Set-HeroChip $h.Up $(if ($upShort) { 'Allumé depuis ' + $upShort } else { '' }) $(if ($long) { 'warn' } else { '' }) $tip
    $rb = "$($f['Redémarrage en attente'].Text)"
    # 2.0 b33 : redémarrage programmé = pastille « Redémarrage programmé à 14:30 » (avant : « Redémarrage en attente » sans
    # mention de l'heure prévue)
    $plan = Get-RebootChipText $rb
    if ($plan) { Set-HeroChip $h.Reboot $plan $(if ($rb -like 'Oui*') { 'warn' } else { '' }) $rb }
    elseif ($rb -like 'Oui*') { Set-HeroChip $h.Reboot 'Redémarrage en attente' 'warn' $rb }
    elseif ($rb) { Set-HeroChip $h.Reboot 'Aucun redémarrage en attente' 'ok' $null }
    else { Set-HeroChip $h.Reboot '' '' $null }
    $dm = "$($f['Domaine'].Text)".Trim()
    Set-HeroChip $h.Dom $(if (-not $dm) { '' } elseif ($dm -match '^(.+?)\s*\(groupe de travail\)$') { 'Groupe de travail ' + $Matches[1] } else { 'Domaine ' + $dm }) '' $null
    Set-HeroChip $h.User $(if ($UserName) { 'Compte ' + $UserName } else { '' }) '' $f['Compte'].ToolTip
    $ins = "$($f['Installé le'].Text)".Trim()
    Set-HeroChip $h.Inst $(if ($ins) { 'Windows installé le ' + $ins } else { '' }) '' $f['Installé le'].ToolTip
}# en-tête de l'Accueil (2.0) : fiche du poste à gauche, verdict à droite (Initialize-Overview) ; empilés sur une page étroite
function Initialize-HeroGrid {
    $g = $Ui.HeroGrid; $g.Children.Clear(); $g.ColumnDefinitions.Clear(); $g.RowDefinitions.Clear(); $InfoUI.HeroStack = $null
    foreach ($w in 1.4, 14, 1) {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        $cd.Width = $(if ($w -eq 14) { [Windows.GridLength]::new(14) } else { [Windows.GridLength]::new($w, 'Star') }); [void]$g.ColumnDefinitions.Add($cd)
    }
    foreach ($n in 1, 2) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    $g.Add_SizeChanged({ param($s, $e) Set-HeroLayout ($e.NewSize.Width -lt 760) })
}
function Set-HeroLayout([bool]$Stack) {
    $g = $Ui.HeroGrid; if ($InfoUI.HeroStack -eq $Stack -or $g.Children.Count -lt 2) { return }
    $InfoUI.HeroStack = $Stack
    $g.ColumnDefinitions[1].Width = [Windows.GridLength]::new($(if ($Stack) { 0 } else { 14 }))
    $g.ColumnDefinitions[2].Width = [Windows.GridLength]::new($(if ($Stack) { 0 } else { 1 }), 'Star')
    $v = $g.Children[1]
    [Windows.Controls.Grid]::SetColumn($v, $(if ($Stack) { 0 } else { 2 })); [Windows.Controls.Grid]::SetRow($v, $(if ($Stack) { 1 } else { 0 }))
    [Windows.Controls.Grid]::SetColumnSpan($v, $(if ($Stack) { 3 } else { 1 })); $v.Margin = New-Thickness 0 $(if ($Stack) { 12 } else { 0 }) 0 0
}function Initialize-InfoPage {
    $Ui.InfoLeft.Children.Clear(); $Ui.InfoMid.Children.Clear(); $Ui.InfoRight.Children.Clear()
    try { Initialize-Activity } catch { Write-FileLog "Moniteur d'activité : $($_.Exception.Message)" 'WARN' }
    foreach ($col in $Ui.InfoLeft, $Ui.InfoMid, $Ui.InfoRight, $Ui.SettingsPanel) { [Windows.Controls.Grid]::SetIsSharedSizeScope($col, $true) }
    $f = @{}
    # Système : Windows, démarrage et session regroupés (une seule carte au lieu de Système + Session). Champs de données
    # masqués (Édition, Version, Dernier démarrage, Allumé depuis, Domaine) gardés pour le rapport d'intervention et
    # recomposés en lignes lisibles par Update-InfoMerged.
    # 2.0 : Ce PC en fiche d'identité : nom du poste en grand, Windows dessous, pastilles d'état (allumé depuis,
    # redémarrage, domaine), puis les lignes utiles (Installé le, Compte, Journaux). Lignes d'origine Poste, Windows,
    # Démarré le, Redémarrage en attente gardées masquées (rapport, copie) et mises à jour comme avant : la fiche les suit
    # 2.0 (maquette) : fiche en tête de l'Accueil, à gauche du verdict (Initialize-Overview) ; la fiche remplace le titre
    # de la carte (titre et icône masqués, gardés pour la recherche) ; icône Copier au survol comme les autres cartes.
    # Lignes d'origine en données masquées (rapport, copie), mises à jour comme avant : la fiche les suit
    Initialize-HeroGrid
    $c = New-Card 'Ce PC' '' ([string][char]0xE770)
    $c.Title.Visibility = 'Collapsed'; $c.Body.Children[0].Children[0].Visibility = 'Collapsed'
    $InfoUI.PcHero = New-PcHero; [void]$c.Title.Parent.Children.Add($InfoUI.PcHero.Root)
    $hid = New-KvDataPanel; [void]$c.Body.Children.Add($hid)
    foreach ($k in 'Poste', 'Windows', 'Démarré le', 'Redémarrage en attente', 'Installé le', 'Compte') { $f[$k] = Add-KV $hid $k '' }
    foreach ($k in 'Édition', 'Version', 'Dernier démarrage', 'Allumé depuis', 'Domaine') { $f[$k] = Add-KV $c.Body $k ''; $f[$k].Parent.Parent.Visibility = 'Collapsed'; $f[$k].Tag = 'data' }
    foreach ($k in 'Windows', 'Allumé depuis', 'Redémarrage en attente', 'Domaine', 'Dernier démarrage', 'Installé le') { $f[$k].Add_TextChanged({ try { Update-PcHero } catch { Write-Ignored 'Fiche Ce PC' $_ } }) }
    $f['Poste'].Text = $env:COMPUTERNAME
    $f['Compte'].Text = $(if ("$env:USERNAME" -ieq ("$UserName" -replace '^.*\\', '')) { $UserName } else { '{0}  (élévation : {1}\{2})' -f $UserName, $env:USERDOMAIN, $env:USERNAME })
    $f['Compte'].ToolTip = "Réglages utilisateur appliqués à ce compte`nSID : $UserSid`nCompte d'élévation (UAC) : $env:USERDOMAIN\$env:USERNAME"
    [void](Add-KV $hid 'Journaux' $LogDir)
    Add-CardCopy $c; $c.Body.Children[0].Margin = New-Thickness 22 20 14 12; $c.Card.Margin = New-Thickness 0 0 0 0
    [void]$Ui.HeroGrid.Children.Add($c.Card)

    # 2.0 : Matériel en tuiles (icône, composant, valeur) : modèle, processeur, mémoire, carte graphique, batterie, et depuis
    # la 2.0.1 N° de série et BIOS (avant : lignes sous les tuiles). Lignes d'origine gardées masquées (rapport, copie, mises à jour) :
    # chaque tuile en suit le texte, la couleur et la visibilité. Fabricant : donnée masquée (ligne Modèle composée)
    $c = New-Card 'Matériel' '' ([string][char]0xE7F4)
    $hid = New-KvDataPanel; [void]$c.Body.Children.Add($hid)
    $tg = [Windows.Controls.Grid]::new(); $tg.Margin = New-Thickness 34 0 6 8; [void]$c.Body.Children.Add($tg)
    foreach ($i in 0, 1) { [void]$tg.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new()) }
    $InfoUI.SpecGrid = $tg; $InfoUI.SpecTiles = [Collections.Generic.List[object]]::new(); $InfoUI.RamOpen = $false
    $tg.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Update-SpecLayout } })
    foreach ($k in 'Modèle', 'Processeur', 'Mémoire', 'Carte graphique', 'Batterie', 'N° de série', 'BIOS / UEFI') { $f[$k] = Add-KV $hid $k '' }
    $f['Fabricant'] = Add-KV $c.Body 'Fabricant' ''
    $f['Fabricant'].Parent.Parent.Visibility = 'Collapsed'; $f['Fabricant'].Tag = 'data'
    $f['Carte graphique'].Parent.Parent.Visibility = 'Collapsed'
    $f['Batterie'].Parent.Parent.Visibility = 'Collapsed'
    $f['Modèle'].Add_TextChanged({ try { Update-PcHero } catch { Write-Ignored 'Fiche Ce PC' $_ } })
    $tiles = @{}
    # tuile masquée ou réaffichée (carte graphique, batterie) : grille recomposée
    $visDesc = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.UIElement]::VisibilityProperty, [Windows.Controls.Border])
    foreach ($ti in @(@('Modèle', 0xE7F8), @('Processeur', $IconPathCpu), @('Mémoire', $IconPathMem), @('Carte graphique', 0xE7F4), @('Batterie', 0xE83F), @('N° de série', 0xE8EC), @('BIOS / UEFI', 0xE950))) {
        $tiles[$ti[0]] = New-SpecTile $f[$ti[0]] $ti[1]; [void]$tg.Children.Add($tiles[$ti[0]].Root); $InfoUI.SpecTiles.Add($tiles[$ti[0]].Root)
        [Windows.Automation.AutomationProperties]::SetAutomationId($tiles[$ti[0]].Label, 'SpecTile' + $InfoUI.SpecTiles.Count)
        $visDesc.AddValueChanged($tiles[$ti[0]].Root, [EventHandler]{ try { Update-SpecLayout } catch { Write-Ignored 'Tuiles Matériel' $_ } })
    }
    Update-SpecLayout
    # détail de la mémoire dans la tuile Mémoire (SMBIOS via Win32_PhysicalMemory, lu en arrière-plan) : type, emplacement,
    # fabricant, référence, capacité, vitesse configurée / nominale ; emplacements libres (Win32_PhysicalMemoryArray)
    $InfoUI.RamPanel = [Windows.Controls.StackPanel]::new(); [void]$tiles['Mémoire'].Body.Children.Add($InfoUI.RamPanel)
    # détail replié : clic sur la tuile Mémoire pour l'étendre (toute la largeur, détail affiché) ou la réduire (main,
    # chevron et infobulle posés seulement quand le détail est lu et non vide : Set-RamFold) ; clic dans le détail (sélection
    # du texte) sans effet
    $InfoUI.RamPanel.Visibility = 'Collapsed'; $mr = $tiles['Mémoire'].Root; $InfoUI.RamRow = $mr
    $InfoUI.RamChev = New-FoldChevron $false; $InfoUI.RamChev.VerticalAlignment = 'Center'; $InfoUI.RamChev.Margin = New-Thickness 8 0 0 0
    $InfoUI.RamChev.Visibility = 'Hidden'; [Windows.Controls.Grid]::SetColumn($InfoUI.RamChev, 2); [void]$tiles['Mémoire'].Grid.Children.Add($InfoUI.RamChev)
    # clic reçu même sur la valeur (zone de texte sélectionnable, qui garde le clic pour elle) ; texte sélectionné à la
    # souris (copie) : tuile inchangée
    $mr.AddHandler([Windows.UIElement]::MouseLeftButtonUpEvent, [Windows.Input.MouseButtonEventHandler]{ param($s, $e)
        if (-not $InfoUI.RamFoldOn) { return }
        try {
            $x = $e.OriginalSource
            while ($x -and $x -ne $s) {
                if ($x -eq $InfoUI.RamPanel) { return }
                if ($x -is [Windows.Controls.TextBox] -and $x.SelectionLength -gt 0) { return }
                $x = $(if ($x -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($x) } else { [Windows.LogicalTreeHelper]::GetParent($x) })
            }
        } catch { $null = $_ }
        Switch-RamDetail }, $true)
    Enable-KeyClick $mr { Switch-RamDetail }; $mr.Focusable = $false
    # détail des barrettes déjà lu (passe initiale terminée avant la construction de la page) : affiché tout de suite
    if ($Sync.RamMods) { try { Show-RamModule } catch { Write-Ignored 'Détail de la mémoire' $_ } }
    # températures (processeur, carte graphique) : relevé demandé toutes les 2 s au fil des capteurs quand l'Accueil est
    # affiché (même relevé que le moniteur d'activité), relevé arrivé affiché au contrôle suivant (1 s ; capteurs relus à la seconde) ; ligne masquée si
    # le matériel n'en fournit aucune. Premier relevé au premier passage du minuteur, donc après l'affichage de la fenêtre
    # (avant : lancé pendant la préparation)
    $InfoUI.TempTimer = [Windows.Threading.DispatcherTimer]::new(); $InfoUI.TempTimer.Interval = [TimeSpan]::FromSeconds(1)
    $InfoUI.TempTimer.Add_Tick({
            Invoke-TickStep 'températures (affichage)' { Show-TempReading }
            $InfoUI.TempN = 1 + [int]$InfoUI.TempN
            # test de charge en cours (ou bilan pas encore affiché) : relevé maintenu quel que soit l'onglet ou l'état de la
            # fenêtre (avant : compte à rebours arrêté et bilan reporté au retour sur l'Accueil)
            if ($InfoUI.TempN % 2 -eq 1 -and (($Sync.CurPage -eq 'Info' -and $Window.WindowState -ne 'Minimized' -and $Window.IsVisible) -or $InfoUI.StressWas)) { Invoke-TickStep 'températures (demande)' { Request-TempReading } }
        })
    $InfoUI.TempN = 0; $InfoUI.TempTimer.Start()
    Add-InfoCard $c $Ui.InfoLeft

    # Températures (façon Core Temp) : processeur (Tctl + CCD), cartes graphiques, disques ; actuel, min et max de la
    # session, jauge colorée ; carte masquée tant que rien n'est relevé (sauf Ryzen sans pilote : pastille d'installation)
    $c = New-Card 'Températures' '' ([string][char]0xE9CA)
    $InfoUI.TempPanel = [Windows.Controls.StackPanel]::new(); $InfoUI.TempPanel.Margin = New-Thickness 38 0 10 0
    [void]$c.Body.Children.Add($InfoUI.TempPanel)
    $InfoUI.TempMin = @{}; $InfoUI.TempMax = @{}; $InfoUI.TempSig = ''
    [void](Add-CardIcon $c 0xE945 'Test de charge du processeur (5 min) : refroidissement sous charge maximale' { Start-CpuStress })
    [void](Add-CardIcon $c 0xE777 'Remettre à zéro les minimums et maximums' { $InfoUI.TempMin = @{}; $InfoUI.TempMax = @{}; $InfoUI.TempHist = @{}; $InfoUI.TempSig = ''; if ($Sync.MonTemp) { Update-TempCard $Sync.MonTemp }; Show-Toast 'Minimums et maximums remis à zéro' })
    # affiché tout de suite : « Lecture des capteurs... » jusqu'au 1er relevé (remplacé par les lignes)
    $tw = New-Text 'Lecture des capteurs...' 'Muted'; $tw.Margin = New-Thickness 8 2 8 2; [void]$InfoUI.TempPanel.Children.Add($tw)
    Add-InfoCard $c $Ui.InfoLeft


    $c = New-Card 'Sécurité et stabilité' '' ([string][char]0xE9D9)
    $InfoUI.DiagPanel = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.DiagPanel)
    [void](Add-TileKV $InfoUI.DiagPanel 'État' 'analyse en cours...' '' 0xE895 -Inline)
    $InfoUI.DiagAge = Add-CardLabel $c
    $InfoUI.DiagCard = $c.Card
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { Start-DiagCollector; $Sync.DiskRequest = $true; Write-FileLog 'Diagnostic rapide relancé.' 'APP' })
    Add-InfoCard $c $Ui.InfoMid

    $c = New-Card 'Connexion' '' ([string][char]0xE968)
    $InfoUI.NetPanel = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.NetPanel)
    # ports ouverts sur le réseau (75-installation-reseau.ps1), lus une fois l'interface affichée
    New-NetPortSection $c.Body
    Add-InfoCard $c $Ui.InfoMid

    $c = New-Card 'Imprimantes' '' ([string][char]0xE749)
    $InfoUI.PrnPanel = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.PrnPanel)
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { param($s, $e) Request-CardRefresh $s 'InfoPrn' 'Imprimantes relues' })
    $bar = [Windows.Controls.WrapPanel]::new(); $bar.Margin = New-Thickness 46 6 16 14
    $InfoUI.PrnAddBtn = New-Button 'Ajouter une imprimante'; $InfoUI.PrnAddBtn.ToolTip = 'Assistant de Windows : imprimantes du réseau, partagées, par adresse IP ou branchées en USB'
    $InfoUI.PrnAddBtn.Add_Click({ Start-PrinterAdd }); [void]$bar.Children.Add($InfoUI.PrnAddBtn); [void]$c.Body.Children.Add($bar)
    Add-InfoCard $c $Ui.InfoMid
    Update-Printer

    # 2.0 (maquette) : une seule carte « Mises à jour » (avant : bandeau Toutes les mises à jour, cartes Windows et
    # constructeur) : sections Windows Update et constructeur (titre, dernière recherche, résultat, boutons).
    # 2.0 b36 : plus de pied « Tout rechercher / Tout installer » (le verdict de l'Accueil fait déjà « Tout vérifier » et
    # « Tout corriger », et « Tout installer » suivait « Installer tout » de la section, avec un autre effet), plus de
    # section Logiciels (recopie de la tuile Logiciels de la vue d'ensemble, juste au-dessus)
    $c = New-Card 'Mises à jour' '' ([string][char]0xE895)
    # 2.0 b17 : Suspendre et une nouvelle recherche dans l'en-tête de la section (avant : 4 boutons en bloc sous la liste :
    # Programmer un redémarrage, Installer tout, Rechercher, Suspendre) ; sous la liste : seulement l'action utile du moment
    $wr = [Windows.Controls.StackPanel]::new(); $wr.Orientation = 'Horizontal'; $wr.VerticalAlignment = 'Center'
    $InfoUI.WuRefreshBtn = [Windows.Controls.Button]::new(); $InfoUI.WuRefreshBtn.Style = $Window.FindResource('IconBtn'); $InfoUI.WuRefreshBtn.Content = [string][char]0xE72C; $InfoUI.WuRefreshBtn.Width = 32
    $InfoUI.WuRefreshBtn.ToolTip = 'Rechercher de nouveau les mises à jour Windows'; $InfoUI.WuRefreshBtn.Add_Click({ Start-WuOnlineSearch })
    $InfoUI.WuPauseBtn = New-Button 'Suspendre'; $InfoUI.WuPauseBtn.Margin = New-Thickness 4 0 0 0; $InfoUI.WuPauseBtn.Padding = New-Thickness 12 0 12 0; $InfoUI.WuPauseBtn.Add_Click({ Switch-WuPause; Show-WuPending; Request-OvUpdate })
    [void]$wr.Children.Add($InfoUI.WuRefreshBtn); [void]$wr.Children.Add($InfoUI.WuPauseBtn)
    $InfoUI.WuAge = Add-UpdSection $c.Body 'Windows Update' $false $wr
    $InfoUI.WuPanel = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.WuPanel)
    $bar = [Windows.Controls.WrapPanel]::new(); $bar.Margin = New-Thickness 46 6 16 0
    $InfoUI.WuBtn = New-Button 'Installer tout' 'PrimaryBtn'; $InfoUI.WuBtn.IsEnabled = $false
    $InfoUI.WuBtn.Add_Click({
        $p = Get-WuInstallPlan
        if ($p -and (Confirm-List $p.Head $p.Lines $p.Foot 'Installer' 'ActionBtn')) { [void](Request-Run $p.Item) }
    })
    $InfoUI.WuSearchBtn = New-Button 'Rechercher' 'PrimaryBtn'
    $InfoUI.WuSearchBtn.Add_Click({ Start-WuOnlineSearch })
    $InfoUI.WuRebootBtn = New-Button 'Programmer un redémarrage' 'ActionBtn'; $InfoUI.WuRebootBtn.Visibility = 'Collapsed'
    $InfoUI.WuRebootBtn.Add_Click({ Request-Reboot; Show-WuPending })
    # annulation d'un redémarrage programmé : bandeau du haut seulement (Show-RebootCountdown)
    [void]$bar.Children.Add($InfoUI.WuRebootBtn)
    [void]$bar.Children.Add($InfoUI.WuBtn)
    [void]$bar.Children.Add($InfoUI.WuSearchBtn)
    Update-WuPauseButton
    [void]$c.Body.Children.Add($bar)
    Show-WuPending

    Add-GpuSection $c.Body
    $InfoUI.OemAge = Add-UpdSection $c.Body 'Constructeur (pilotes, BIOS, firmware)' $true
    $InfoUI.OemPanel = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.OemPanel)
    $bar = [Windows.Controls.WrapPanel]::new(); $bar.Margin = New-Thickness 46 6 16 0
    $InfoUI.OemBtn = New-Button 'Rechercher' 'PrimaryBtn'
    $InfoUI.OemBtn.Add_Click({ Start-OemScan })
    $InfoUI.OemInstBtn = New-Button 'Installer tout' 'PrimaryBtn'; $InfoUI.OemInstBtn.IsEnabled = $false
    $InfoUI.OemInstBtn.Add_Click({
        $p = Get-OemInstallPlan
        if ($p -and (Confirm-List $p.Head $p.Lines $p.Foot 'Installer' 'ActionBtn')) { [void](Request-Run $p.Item) }
    })
    [void]$bar.Children.Add($InfoUI.OemInstBtn)
    $InfoUI.OemToolBtn = New-Button 'Installer l''outil' 'PrimaryBtn'; $InfoUI.OemToolBtn.Visibility = 'Collapsed'
    $InfoUI.OemToolBtn.Add_Click({ Start-OemToolInstall })
    [void]$bar.Children.Add($InfoUI.OemToolBtn)
    [void]$bar.Children.Add($InfoUI.OemBtn); [void]$c.Body.Children.Add($bar)
    Add-InfoCard $c $Ui.InfoRight
    try {
        if (Test-Path -LiteralPath $OemFile) { $Sync.OemResult = Get-Content -LiteralPath $OemFile -Raw -Encoding UTF8 | ConvertFrom-Json; $Sync.OemResult.Items = @($Sync.OemResult.Items | Where-Object { $_ -and "$($_.Id)" -notlike 'gpu:*' }) }
    } catch {
        Write-Ignored 'Lecture de la dernière recherche constructeur' $_
    }
    Show-OemResult; Show-GpuResult

    $c = New-Card 'Stockage' '' ([string][char]0xEDA2)
    $InfoUI.VolPanel  = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($InfoUI.VolPanel)
    [void](Add-CardIcon $c 0xE72C 'Actualiser la santé des disques' { param($s, $e) Request-CardRefresh $s 'InfoDisk' 'Santé des disques relue' })
    Add-InfoCard $c $Ui.InfoRight

    # vue d'ensemble en haut de l'Accueil et mode Simple / Expert (70b-vue-ensemble.ps1)
    try { Initialize-Overview; Initialize-AppMode } catch { Write-FileLog "Vue d'ensemble : $($_.Exception.Message)" 'WARN' }

    $InfoUI.F = $f; try { Update-PcHero } catch { Write-Ignored 'Fiche Ce PC' $_ }; $InfoUI.Vols = @{}; $InfoUI.VolSig = ''; $InfoUI.NetSig = ''; $InfoUI.UpBrush = $null
    Set-InfoStatic
    # lecture rapide (redémarrage en attente, réseau) après l'affichage de la fenêtre, plus pendant sa préparation : faite
    # par Show-PageContent si l'Accueil est l'onglet de démarrage (avant : faite 2 fois), sinon ici au premier repos
    [void]$Window.Dispatcher.BeginInvoke([Action]{ if ($Sync.ShownPage -ne 'Info') { try { Update-InfoFast -Force } catch { Write-Ignored 'Accueil' $_ } } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}

# installation des mises à jour (Windows, constructeur) : question, liste, précisions et demande à lancer ; servies par le
# bouton de la carte et par « Tout corriger » (70b)
function Get-InstallHead([int]$N, [int]$Total) {
    $msg = $(if ($N -eq 1) { 'Installer cette mise à jour ?' } else { "Installer ces $N mises à jour ?" })
    if ($N -lt $Total) {
        $msg += "`n`n{0} {1} disponible{2}." -f ($Total - $N), (Get-Plural ($Total - $N) 'autre mise à jour reste' 'autres mises à jour restent'), $(if ($Total - $N -gt 1) { 's' } else { '' })
    }
    $msg
}
function Get-WuInstallPlan {
    $sel = @(Get-WuSelection); if (-not $sel.Count) { return }
    @{ Head = (Get-InstallHead $sel.Count @($Sync.WuPending.Items).Count); Lines = @($sel | ForEach-Object { $_.Title }); Foot = 'Un redémarrage du poste peut être nécessaire à la fin.'
       Item = @{ Kind = 'Worker'; Ids = @('WuInstall'); WuSel = @($sel | Where-Object { $_.Id } | ForEach-Object { $_.Id }); Label = 'Mises à jour Windows' } }
}
function Get-OemInstallPlan {
    $ids = @(Get-OemInstallId); if (-not $ids.Count) { return }
    $its = @($Sync.OemResult.Items | Where-Object { $ids -contains $_.Id })
    $names = @($its | ForEach-Object { '{0}{1}{2}' -f $_.Title, $(if ($_.Version) { "  ·  version $($_.Version)" } else { '' }), $(if ($_.Unattended) { '' } else { '  (interactive)' }) })
    @{ Head = (Get-InstallHead $ids.Count @($Sync.OemResult.Items | Where-Object { $_ -and $_.Id }).Count); Lines = $names; Bios = [bool]@($its | Where-Object { Test-OemFirmware $_ }).Count
       Foot = 'Un redémarrage du poste peut être nécessaire à la fin. BIOS et firmware : sur un portable, brancher le secteur avant l''installation.'
       Item = @{ Kind = 'Oem'; Ids = @($ids); Label = 'Mises à jour constructeur' } }
}
function Set-InfoStatic {
    $f = $InfoUI.F
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $name = "$($cv.ProductName)"; if ([int]$cv.CurrentBuild -ge 22000) { $name = $name -replace '^Windows 10', 'Windows 11' }
    # architecture accolée à l'édition ; ARM64 distingué (Is64BitOperatingSystem ne fait pas la différence)
    $InfoUI.Arch = $(if ("$env:PROCESSOR_ARCHITECTURE$env:PROCESSOR_ARCHITEW6432" -match 'ARM64') { 'ARM 64 bits' } elseif ([Environment]::Is64BitOperatingSystem) { '64 bits' } else { '32 bits' })
    $f['Édition'].Text = $name + '  ' + [char]0x00B7 + '  ' + $InfoUI.Arch
    $f['Version'].Text = '{0}  (build {1}.{2})' -f $(if ($cv.DisplayVersion) { $cv.DisplayVersion } else { $cv.ReleaseId }), $cv.CurrentBuild, $cv.UBR
    if ($cv.InstallDate) { $f['Installé le'].Text = '{0:dd/MM/yyyy}' -f [DateTimeOffset]::FromUnixTimeSeconds([long]$cv.InstallDate).LocalDateTime }
    $f['Dernier démarrage'].Text = '{0:dd/MM/yyyy HH:mm}' -f (Get-BootTime)
    $bios = Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\BIOS' -ErrorAction SilentlyContinue
    # PC assemblé (« System manufacturer », « System Product Name », « To be filled by O.E.M. »...) : fabricant et modèle de
    # la carte mère (mêmes données SMBIOS, clé BIOS du registre), signalés comme tels ; rien de lisible : indiqué
    $man = "$($bios.SystemManufacturer)".Trim(); $mod = "$($bios.SystemProductName)".Trim()
    $bbMan = "$($bios.BaseBoardManufacturer)".Trim(); $bbMod = "$($bios.BaseBoardProduct)".Trim()
    $f['Fabricant'].Text = $(
        if ($man -and $man -notmatch $SmbJunk) { $man }
        elseif ($bbMan -and $bbMan -notmatch $SmbJunk) { "$bbMan  (carte mère, PC assemblé)" }
        else { 'non renseigné par le fabricant' }
    )
    $InfoUI.ModelRaw = $(
        if ($mod -and $mod -notmatch $SmbJunk) { $mod + $(if ($bios.SystemVersion -and $bios.SystemVersion -ne $bios.SystemProductName -and "$($bios.SystemVersion)".Trim() -notmatch $SmbJunk) { "  ($($bios.SystemVersion))" } else { '' }) }
        elseif ($bbMod -and $bbMod -notmatch $SmbJunk) { "$bbMod  (carte mère)" }
        else { 'non renseigné par le fabricant' }
    )
    $bd = ''
    try { $bd = '  ({0:dd/MM/yyyy})' -f [DateTime]::ParseExact("$($bios.BIOSReleaseDate)", 'MM/dd/yyyy', [Globalization.CultureInfo]::InvariantCulture) } catch {}
    $f['BIOS / UEFI'].Text = "$($bios.BIOSVersion)$bd"
    $InfoUI.CpuName = "$((Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue).ProcessorNameString)".Trim() -replace '\s{2,}', ' '
    # nom court : mentions redondantes avec le nombre de cœurs affiché après (« 8-Core Processor », « with Radeon Graphics »,
    # « CPU @ 3.60GHz », (R), (TM)) retirées ; nom complet au survol
    $InfoUI.CpuFull = $InfoUI.CpuName
    $InfoUI.CpuName = ($InfoUI.CpuName -replace '\((R|TM|tm|r)\)', '' -replace '(?i)\s+\d+-Core Processor\b', '' -replace '(?i)\s+(Processor|CPU)\b', '' -replace '(?i)\s+(with|w/) Radeon.*$', '' -replace '\s+@\s+[\d.]+\s*GHz', '' -replace '\s{2,}', ' ').Trim()
    if (-not $InfoUI.CpuName) { $InfoUI.CpuName = $InfoUI.CpuFull }
    $f['Processeur'].Text = $InfoUI.CpuName; $f['Processeur'].Parent.ToolTip = $InfoUI.CpuFull
    # installée (barrettes, lecture différée) puis utilisable par Windows (moins la mémoire réservée : vidéo intégrée, firmware)
    $InfoUI.RamUse = ''
    # GlobalMemoryStatusEx (code natif, même valeur que Microsoft.VisualBasic ComputerInfo, sans charger cet assembly au
    # démarrage)
    try {
        $m = [_OlivM.Perf]::Mem()
        if ($m) { $InfoUI.RamUse = '{0:N1} Go utilisables' -f ([double]$m[0] / 1GB) }
    } catch {
        Write-Ignored 'Lecture de la mémoire installée' $_
    }
    $f['Mémoire'].Text = '...' + $(if ($InfoUI.RamUse) { '  ' + [char]0x00B7 + '  ' + $InfoUI.RamUse } else { '' })
    $dom = "$((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -ErrorAction SilentlyContinue).Domain)"
    if ($dom) { $f['Domaine'].Text = $dom }
    Update-Uptime; Update-InfoMerged
}

function Get-NetFast {
    foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ("$($ni.OperationalStatus)" -ne 'Up' -or "$($ni.NetworkInterfaceType)" -in 'Loopback', 'Tunnel') { continue }
        $p = $ni.GetIPProperties()
        $v4 = @($p.UnicastAddresses | Where-Object { "$($_.Address.AddressFamily)" -eq 'InterNetwork' -and -not "$($_.Address)".StartsWith('169.254.') })
        if (-not $v4) { continue }
        $pl = try { $v4[0].PrefixLength } catch { $null }
        if (-not $pl) {
            $pl = 0
            foreach ($byte in $v4[0].IPv4Mask.GetAddressBytes()) { $x = [int]$byte; while ($x) { $pl += $x -band 1; $x = $x -shr 1 } }
        }
        $gw  = @($p.GatewayAddresses | Where-Object { "$($_.Address.AddressFamily)" -eq 'InterNetwork' } | ForEach-Object { "$($_.Address)" })
        $dns = @($p.DnsAddresses | Where-Object { "$($_.AddressFamily)" -eq 'InterNetwork' } | ForEach-Object { "$_" })
        $wifi = "$($ni.NetworkInterfaceType)" -eq 'Wireless80211'
        $ssid = $null
        if ($wifi -and $Sync.Ssid) { $ssid = $Sync.Ssid[$ni.Id.Trim('{}').ToLower()] }
        @{ Alias = $ni.Name; Ip = '{0}/{1}' -f $v4[0].Address, $pl; Gw = $(if ($gw) { $gw[0] } else { '-' }); Dns = ($dns -join ' / '); Wifi = $wifi; Ssid = $ssid }
    }
}
# Accueil, rafraîchi chaque seconde quand il est affiché : seuls les éléments qui ont changé sont réécrits (signatures),
# cartes réseau relues toutes les 5 s (et à chaque affichage de la page ou F5 : -Force)
function Update-InfoFast([switch]$Force) {
    $f = $InfoUI.F
    if ($Force) { $InfoUI.RebootSig = $null; $InfoUI.VolFastSig = $null }
    # lecture protégée : une erreur ne doit pas laisser la ligne vide (elle restait sans valeur)
    $rs = try { Get-RebootState -Force:$Force } catch { if (-not $InfoUI.RebootErr) { $InfoUI.RebootErr = $true; Write-FileLog "Redémarrage en attente : lecture impossible - $($_.Exception.Message)" 'WARN' }; @{ Why = @(); WuAt = $null } }
    $pending = [bool]@($rs.Why).Count
    # programmé : par l'outil (shutdown /r /t) ou par Windows Update (Paramètres > Planifier le redémarrage)
    $at = $(if ($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now) { $Sync.RebootAt } elseif ($rs.WuAt) { $rs.WuAt } else { $null })
    $plan = [bool]$at
    $rsig = '{0}|{1:yyyyMMddHHmm}|{2:yyyyMMdd}' -f (@($rs.Why) -join ';'), $at, [DateTime]::Today
    if ($rsig -ne $InfoUI.RebootSig) {
        $InfoUI.RebootSig = $rsig
        $when = $(if ($plan -and $at.Date -eq [DateTime]::Today) { 'à {0:HH:mm}' -f $at } elseif ($plan) { 'le {0:dd/MM} à {0:HH:mm}' -f $at } else { '' })
        $who = $(if ($plan -and -not ($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now)) { ' par Windows Update' } else { '' })
        $row = $f['Redémarrage en attente']
        $row.Text = $(
            if ($pending -and $plan) { "Oui, programmé {0}{1}`n- {2}" -f $when, $who, (@($rs.Why) -join "`n- ") }
            elseif ($pending) { "Oui :`n- " + (@($rs.Why) -join "`n- ") }
            elseif ($plan) { 'Non, mais redémarrage programmé {0}{1}' -f $when, $who }
            else { 'Non' }
        )
        $row.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $(if ($pending) { 'WarnFgBrush' } else { 'OkFgBrush' }))
        $row.FontWeight = $(if ($pending) { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal })
    }

    $vsig = $(if ($null -ne $Sync.Vols) { (@($Sync.Vols) | ForEach-Object { '{0}|{1}|{2}|{3}' -f $_.Name, $_.Label, $_.Free, $_.Total }) -join ',' } else { $null })
    if ($null -ne $Sync.Vols -and $vsig -ne $InfoUI.VolFastSig) {
        $InfoUI.VolFastSig = $vsig
        $vols = @($Sync.Vols)
        Update-StorageLayout
        $fmt = { param($b) if ($b -ge 1GB) { '{0:N1} Go' -f ($b / 1GB) } else { Format-SizeUi $b } }
        foreach ($v in $vols) {
            $m = $InfoUI.Vols[$v.Name]
            $ltr = $v.Name.TrimEnd('\')
            if (-not $m) { continue }
            $m.Label.Text = '{0}  {1}  ({2}){3}' -f $ltr, $v.Label, $v.Fs, $(if ($v.Rem) { '  ·  amovible' } else { '' })
            $used = if ($v.Total) { 100 * ($v.Total - $v.Free) / $v.Total } else { 0 }
            $fr = & $fmt $v.Free
            Set-Meter $m $used $(if ($v.Free -le 0) { 'Plein : {0}' -f (& $fmt $v.Total) } else { '{0} {1} sur {2}' -f $fr, (Get-PluralOf $fr 'libre' 'libres'), (& $fmt $v.Total) })
        }
    }

    $InfoUI.NetTick = 1 + [int]$InfoUI.NetTick
    if (-not $Force -and $InfoUI.NetSig -and $InfoUI.NetTick % 5) { return }
    $nets = @(Get-NetFast)
    $raw = ($nets | ForEach-Object { "$($_.Alias)|$($_.Ip)|$($_.Gw)" }) -join ','
    if ($raw -ne $InfoUI.NetRaw) { $InfoUI.NetRaw = $raw; if (@($nets | Where-Object { $_.Wifi }).Count) { Start-SsidJob } }
    $sig = ($nets | ForEach-Object { "$($_.Alias)|$($_.Ip)|$($_.Gw)|$($_.Dns)|$($_.Ssid)" }) -join ','
    $sig += "|$($null -ne $Sync.Ssid)"
    if ($sig -ne $InfoUI.NetSig) {
        $InfoUI.NetPanel.Children.Clear()
        # 2.0 : une ligne par carte réseau (Wi-Fi ou filaire) : nom de la carte et du réseau Wi-Fi en gras, adresse,
        # passerelle et DNS dessous (avant : 4 lignes de tableau par carte)
        if ($nets.Count -eq 0) { [void](Add-TileKV $InfoUI.NetPanel 'État' 'Aucune carte connectée' 'WarnFgBrush') }
        foreach ($n in $nets) {
            $w = $(if (-not $n.Wifi) { '' } elseif ($null -eq $Sync.Ssid) { 'Wi-Fi : recherche...' } elseif ($n.Ssid) { 'Wi-Fi ' + $n.Ssid } else { 'Wi-Fi' })
            $sub = (@($n.Ip, $(if ($n.Gw) { 'passerelle ' + $n.Gw }), $(if ($n.Dns) { 'DNS ' + $n.Dns })) | Where-Object { $_ }) -join '  ·  '
            [void](Add-TileKV $InfoUI.NetPanel ((@($n.Alias, $w) | Where-Object { $_ }) -join '  ·  ') $sub '' $(if ($n.Wifi) { 0xE701 } else { 0xE839 }) -Title)
        }
        $InfoUI.NetSig = $sig
    }
}

# Imprimante par défaut de l'utilisateur ciblé. Même compte que celui qui exécute l'application : méthode documentée
# Win32_Printer.SetDefaultPrinter. Autre compte (application lancée avec un compte administrateur) : valeur Device de sa
# ruche (HKU\<SID>\Software\Microsoft\Windows NT\CurrentVersion\Windows, « Nom,winspool,port » repris de la clé
# Devices), puis WM_SETTINGCHANGE « windows » diffusé aux applications ouvertes. Dans les deux cas « Laisser Windows gérer
# mon imprimante par défaut » désactivé pour ce compte (LegacyDefaultPrinterMode = 1), sinon Windows la remplace par la
# dernière imprimante utilisée.
# ajout d'une imprimante : assistant de Windows (réseau, partagée, adresse IP, USB), liste relue à sa fermeture. Application
# ouverte avec un autre compte : une imprimante partagée irait à ce compte, d'où les Paramètres de l'utilisateur de la session
function Start-PrinterAdd {
    if ($InfoUI.PrnAdd -and -not $InfoUI.PrnAdd.HasExited) { Show-Toast 'Assistant d''ajout déjà ouvert' $false; return }
    try {
        if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $UserSid) {
            Start-Process explorer.exe -ArgumentList 'ms-settings:printers' -ErrorAction Stop
            Show-Toast 'Paramètres de Windows ouverts : bouton « Ajouter un appareil », puis Actualiser ici'; return
        }
        $InfoUI.PrnAdd = Start-Process -FilePath "$env:windir\System32\rundll32.exe" -ArgumentList 'printui.dll,PrintUIEntry /il' -PassThru -ErrorAction Stop
    } catch { Write-UiLog "Ajout d'une imprimante : $($_.Exception.Message)" 'ERROR'; Show-Info "Assistant d'ajout impossible à ouvrir.`n`n$($_.Exception.Message)" 'Error'; return }
    $InfoUI.PrnAddBtn.IsEnabled = $false; Show-Toast 'Assistant de Windows ouvert'
    if (-not $InfoUI.PrnAddTimer) {
        $InfoUI.PrnAddTimer = [Windows.Threading.DispatcherTimer]::new(); $InfoUI.PrnAddTimer.Interval = [TimeSpan]::FromSeconds(1)
        $InfoUI.PrnAddTimer.Add_Tick({ if ($InfoUI.PrnAdd.HasExited) { $InfoUI.PrnAddTimer.Stop(); $InfoUI.PrnAddBtn.IsEnabled = $true; $Sync.PrnRequest = $true; Update-Printer } })
    }
    $InfoUI.PrnAddTimer.Start()
}
# texte entre apostrophes d'une requête WQL : barre oblique inverse et apostrophe échappées
function ConvertTo-WqlString([string]$S) { $S.Replace('\', '\\').Replace("'", "\'") }
function Set-DefaultPrinter($P) {
    $names = @("$($P.Name)", "$($P.Source)") | Where-Object { $_ }
    if (-not (Confirm-Action ("Définir « {0} » comme imprimante par défaut de {1} ?`n`n« Laisser Windows gérer mon imprimante par défaut » est désactivé pour ce compte : l'imprimante choisie reste celle par défaut." -f $P.Name, $UserName))) { return }
    try {
        $self = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq $UserSid
        Set-RegValue 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Windows' 'LegacyDefaultPrinterMode' 1
        if ($self) {
            # requête filtrée sur le nom (avant : toutes les imprimantes interrogées, plusieurs secondes de fenêtre figée avec des
            # imprimantes réseau hors ligne)
            $wq = (@($names | ForEach-Object { "Name='{0}'" -f (ConvertTo-WqlString $_) }) -join ' OR ')
            $wp = @(Get-CimInstance Win32_Printer -Filter $wq -ErrorAction Stop) | Select-Object -First 1
            if (-not $wp) { throw 'imprimante introuvable (Win32_Printer)' }
            $rc = (Invoke-CimMethod -InputObject $wp -MethodName SetDefaultPrinter -ErrorAction Stop).ReturnValue
            if ($rc -ne 0) { throw "SetDefaultPrinter : code $rc" }
        } else {
            $dev = $null; $hit = $null
            foreach ($n in $names) { $dev = Get-RegValue 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Devices' $n; if ($dev) { $hit = $n; break } }
            if (-not $dev) { throw "imprimante absente du profil de $UserName (clé Devices)" }
            Set-RegValue 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Windows' 'Device' ('{0},{1}' -f $hit, $dev) 'String'
            try { [void][_OlivM.Shell]::NotifySettingChange('windows') } catch { Write-Ignored 'Imprimante par défaut (notification aux applications)' $_ }
        }
        Write-UiLog ('Imprimante par défaut de {0} : {1}{2}.' -f $UserName, $P.Name, $(if ($self) { '' } else { ' (profil de l''utilisateur ciblé)' })) 'OK'
        Add-SessionEvent 'Imprimantes' 'Imprimante par défaut' $P.Name 'ok'
    } catch {
        Write-UiLog ('Imprimante par défaut : {0} non définie - {1}' -f $P.Name, $_.Exception.Message) 'WARN'
        Show-Info ("Impossible de définir « $($P.Name) » comme imprimante par défaut.`n`n$($_.Exception.Message)") 'Warn'
    }
    Update-Printer
}
# bouton « Par défaut » au bout de la ligne d'une imprimante, visible au survol de la ligne
function Add-PrinterDefaultButton($Value, $P) {
    $g = $Value.Parent; $hb = $g.Parent
    $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = [Windows.GridLength]::Auto; [void]$g.ColumnDefinitions.Add($cd)
    # 2.0 (maquette) : bouton toujours affiché (avant : au survol seulement, place réservée vide le reste du temps)
    $b = New-Button 'Définir par défaut'; $b.Height = 28; $b.FontSize = 12; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 10 -2 0 -2
    $b.VerticalAlignment = 'Center'; $b.Tag = $P
    $b.ToolTip = "Imprimante par défaut de $UserName"
    [Windows.Controls.Grid]::SetColumn($b, 2); [Windows.Controls.Grid]::SetRowSpan($b, 2); [void]$g.Children.Add($b)
    $b.Add_Click({ param($s, $e) Set-DefaultPrinter $s.Tag })
    # Tag de la ligne réservé (« kv » : copie, recherche) : bouton rangé dans ses ressources
    $hb.Resources['PrnBtn'] = $b
}
function Update-Printer {
    if (-not $InfoUI.PrnPanel) { return }
    $list = [Collections.Generic.List[object]]::new()
    $k = Open-RegKey 'HKCU\Printers\Connections'
    if ($k) {
        try {
            foreach ($n in $k.GetSubKeyNames()) {
                $p = $n -split ','
                if ($p.Count -ge 4) { $list.Add(@{ Name = $p[3]; Source = ('\\{0}\{1}' -f $p[2], $p[3]) }) }
            }
        } finally {
            $k.Close()
        }
    }
    $loaded = $Sync.InfoSlow -and $Sync.InfoSlow.PrnStamp
    if ($loaded) { foreach ($x in @($Sync.InfoSlow.Printers)) { $list.Add($x) } }
    $def = "$(Get-RegValue 'HKCU\Software\Microsoft\Windows NT\CurrentVersion\Windows' 'Device')".Split(',')[0]
    $InfoUI.PrnPanel.Children.Clear()
    if ($list.Count -eq 0) {
        Add-StateLine $InfoUI.PrnPanel $(if ($loaded) { 'Aucune imprimante' } else { 'Lecture des imprimantes...' }) 'MutedBrush'
        return
    }
    # imprimante par défaut en premier, puis ordre alphabétique
    $more = [Windows.Controls.StackPanel]::new(); $idx = 0
    foreach ($x in ($list | Sort-Object @{ Expression = { -not (($def -eq $_.Name) -or ($def -eq $_.Source)) } }, @{ Expression = { $_.Name } })) {
        $isDef = ($def -eq $x.Name) -or ($def -eq $x.Source)
        $v = Add-TileKV $(if ($idx -lt $ListMax) { $InfoUI.PrnPanel } else { $more }) $x.Name ($x.Source + $(if ($isDef) { '  ·  par défaut' } else { '' })) '' 0xE749 -Title
        if (-not $isDef) { Add-PrinterDefaultButton $v $x }
        $idx++
    }
    Add-FoldMore $InfoUI.PrnPanel $more $list.Count 'Printers'
}

# Disque physique : état, type et taille en colonnes alignées (le texte complet reste dans la ligne pour la copie)
# Stockage regroupé par disque physique (ordre des numéros de disque) : en-tête du disque (modèle, état, type, taille)
# puis ses volumes ; survol = groupe surligné, textes sélectionnables. Volumes sans disque connu à la fin.
# erreur pendant le dessin : signature effacée, la carte est redessinée au prochain passage (avant : disques absents jusqu'au
# redémarrage de l'application)
function Update-StorageLayout {
    try { Update-StorageLayoutCore } catch { $InfoUI.VolSig = ''; Write-FileLog "Accueil, stockage : $($_.Exception.Message)" 'WARN' }
}
function Update-StorageLayoutCore {
    $vols = @($Sync.Vols); $s = $Sync.InfoSlow
    $disks = @(); $vd = @{}
    if ($s -and $null -ne $s.Disks) {
        $disks = @($s.Disks | Sort-Object { $(if ("$($_.Id)" -match '^\d+$') { [int]$_.Id } else { 999 }) })
        if ($s.VolDisk) { $vd = $s.VolDisk }
    }
    $sig = (@($vols | ForEach-Object { "$($_.Name)|$($_.Total)" }) + @($disks | ForEach-Object { "$($_.Id)|$($_.Name)|$($_.Health)|$($_.Predict)|$($_.Wear)" }) + @($vd.Keys | Sort-Object | ForEach-Object { "$_=$(@($vd[$_]) -join '+')" })) -join ','
    if ($sig -eq $InfoUI.VolSig) { return }
    $InfoUI.VolSig = $sig
    $InfoUI.VolPanel.Children.Clear(); $InfoUI.Vols = @{}
    $sep = '  ' + [char]0x00B7 + '  '
    $byId = @{}; foreach ($d in $disks) { $byId["$($d.Id)"] = $d }
    # une ligne discrète par volume : disque, modèle, type ; état coloré (sain en vert, avertissement en orange, défaillant en rouge)
    $diskLine = {
        param($Parent, $D, [bool]$WithSize)
        $h = $HealthFr["$($D.Health)"]; if (-not $h) { $h = @('santé non communiquée', 'MutedBrush') }
        if ($D.Predict) { $h = $HealthFr['Unhealthy'] }
        $wp = [Windows.Controls.WrapPanel]::new(); $wp.Margin = New-Thickness 0 4 0 0
        $parts = @($(if ("$($D.Id)" -match '^\d+$') { "Disque $($D.Id)" } else { 'Disque' }), "$($D.Name)".Trim(), ("$($D.Media) $($D.Bus)").Trim())
        if ($WithSize) { $parts += ('{0:N0} Go' -f ($D.Size / 1GB)) }
        $t = New-SelText ((@($parts | Where-Object { $_ }) -join $sep) + $sep) 'MutedBrush'; $t.FontSize = 12
        # état coloré comme partout : sain = vert, avertissement = orange, défaillant = rouge
        $st = New-SelText $h[0] $h[1]; $st.FontSize = 12
        if ($h[1] -notin 'OkFgBrush', 'MutedBrush') { $st.FontWeight = [Windows.FontWeights]::SemiBold }
        [void]$wp.Children.Add($t); [void]$wp.Children.Add($st)
        # usure (orange dès 80 %, rouge dès 100 %), lecture seule ; la température des disques n'est pas affichée ici (carte
        # Températures et alerte « Disque chaud ») ; une erreur ici ne fait jamais disparaître la ligne du disque
        try {
        if ($null -ne $D.Wear) {
            $wb = $(if ($D.Wear -ge 100) { 'ErrFgBrush' } elseif ($D.Wear -ge 80) { 'WarnFgBrush' } else { 'MutedBrush' })
            $w = New-SelText ($sep + 'usure ' + $D.Wear + ' %') $wb; $w.FontSize = 12; $w.ToolTip = 'Part de l''endurance prévue par le fabricant déjà consommée (SSD). 100 % : fin de vie théorique, disque à remplacer.'
            [void]$wp.Children.Add($w)
        }
        } catch { Write-Ignored 'Usure et température des disques' $_ }
        [void]$Parent.Children.Add($wp)
    }
    # 2.0 : un volume par tuile (fond propre, coins arrondis), comme les tuiles des autres cartes de l'Accueil
    $hoverWrap = {
        param($Sp)
        [void]$InfoUI.VolPanel.Children.Remove($Sp)
        $hb = [Windows.Controls.Border]::new(); $hb.CornerRadius = [Windows.CornerRadius]::new(8); $hb.Margin = New-Thickness 38 3 10 3
        $hb.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush')
        $Sp.Margin = New-Thickness 12 9 12 10; $hb.Child = $Sp; [void]$InfoUI.VolPanel.Children.Add($hb)
    }
    $used = @{}
    $order = @($vols | Sort-Object {
        $ids = @($vd[$_.Name.TrimEnd('\')])
        if ($ids.Count -and "$($ids[0])" -match '^\d+$') { [int]$ids[0] } else { 999 }
    }, Name)
    foreach ($v in $order) {
        $m = New-Meter $InfoUI.VolPanel ''
        $InfoUI.Vols[$v.Name] = $m
        $ids = @($vd[$v.Name.TrimEnd('\')])
        if ($ids.Count -and $byId.ContainsKey("$($ids[0])")) {
            & $diskLine $m.Bar.Parent $byId["$($ids[0])"] $false
            foreach ($i in $ids) { $used["$i"] = 1 }
        }
        & $hoverWrap $m.Bar.Parent
    }
    # disques sans lecteur (non initialisé, sans partition reconnue) : une seule ligne en fin de carte
    foreach ($d in $disks) {
        if ($used.ContainsKey("$($d.Id)")) { continue }
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Tag = 'meter'; $sp.Margin = New-Thickness 46 4 18 8
        $g = [Windows.Controls.Grid]::new(); $l = New-SelText 'Sans lecteur' 'MutedBrush'; $l.FontSize = 13
        $r = New-SelText '' 'MutedBrush'; [void]$g.Children.Add($l); [void]$g.Children.Add($r); [void]$sp.Children.Add($g)
        & $diskLine $sp $d $true
        [void]$InfoUI.VolPanel.Children.Add($sp); & $hoverWrap $sp
    }
}
function Show-InfoSlow($S) {
    $f = $InfoUI.F
    if ($S.PrnStamp -and $S.PrnStamp -ne $InfoUI.PrnShown) { $InfoUI.PrnShown = $S.PrnStamp; Update-Printer }
    if ($S.Caption) { $f['Édition'].Text = $S.Caption + $(if ($InfoUI.Arch) { '  ' + [char]0x00B7 + '  ' + $InfoUI.Arch } else { '' }) }
    if ($S.Serial)  {
        $f['N° de série'].Text = $S.Serial
        $f['N° de série'].ToolTip = $(if ($S.SerialSrc -and $S.SerialSrc -ne 'aucun') { "Source : $($S.SerialSrc) (SMBIOS)" } else { $null })
        # ligne « Constructeur » des mises à jour constructeur affichée avant la collecte : n° de série ajouté
        if (-not $InfoUI.OemSerialShown -and $InfoUI.OemPanel -and -not $Sync.OemRunning -and -not $Sync.OemInstalling) { Show-OemResult }
    }
    if ($S.Ram)     {
        $f['Mémoire'].Text = ('{0:N0} Go installés' -f ($S.Ram / 1GB)) + $(if ($InfoUI.RamUse) { '  ' + [char]0x00B7 + '  ' + $InfoUI.RamUse } else { '' })
    }
    if ($S.Cores)   {
        $th = [Environment]::ProcessorCount
        $f['Processeur'].Text = '{0}  ·  {1} {2} / {3} {4}' -f $InfoUI.CpuName, $S.Cores, $(if ([int]$S.Cores -gt 1) { $KCores } else { 'c' + [char]0x0153 + 'ur' }), $th, $(if ($th -gt 1) { 'threads' } else { 'thread' })
    }
    if ($S.Domain)  { $f['Domaine'].Text = $S.Domain }
    if ($null -ne $S.Gpu) {
        # cartes dédiées seules ; à défaut (portable, bureautique), la puce intégrée avec la mention « intégrée »
        $all = @($S.Gpu); $show = @($all | Where-Object { -not $_.Integrated }); $integ = $show.Count -eq 0
        if ($integ) { $show = $all }
        $gv = $f['Carte graphique']; $grow = $gv.Parent.Parent
        if ($show.Count) {
            $gv.Text = (@($show | ForEach-Object { $_.Name + $(if ($_.Vram -ge 256MB -and -not $_.Integrated) { '  ' + [char]0x00B7 + '  {0:N0} Go' -f ($_.Vram / 1GB) } else { '' }) + $(if ($_.Integrated) { '  (intégrée)' } else { '' }) }) -join "`n")
            $gv.ToolTip = (@($show | Where-Object { $_.Driver } | ForEach-Object { '{0} : pilote {1}{2}' -f $_.Name, $_.Driver, $(if ($_.DriverDate) { " du $($_.DriverDate)" } else { '' }) }) -join "`n")
            $gv.Parent.Children[0].Text = $(if ($show.Count -gt 1) { 'Cartes graphiques' } else { 'Carte graphique' })
            $grow.Visibility = 'Visible'
        } else { $grow.Visibility = 'Collapsed' }
    }
    if ($S.Battery) {
        $bt = $f['Batterie']; $row = $bt.Parent.Parent
        if ($S.Battery.None) { $row.Visibility = 'Collapsed' }
        elseif ($S.Battery.Unknown) {
            $row.Visibility = 'Visible'
            $bt.Text = 'capacité non communiquée par le poste'
            $bt.ToolTip = $S.Battery.Error
        }
        else {
            $row.Visibility = 'Visible'
            $pct = [math]::Round(100 * $S.Battery.Full / $S.Battery.Design)
            $bt.Text = '{0} % de la capacité d''origine ({1:N1} / {2:N1} Wh){3}' -f $pct, ($S.Battery.Full / 1000), ($S.Battery.Design / 1000), $(if ($S.Battery.Cycles) { '  ·  {0} {1}' -f $S.Battery.Cycles, (Get-Plural $S.Battery.Cycles 'cycle' 'cycles') } else { '' })
            $bt.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $(if ($pct -ge 80) { 'OkFgBrush' } elseif ($pct -ge 60) { 'WarnFgBrush' } else { 'ErrFgBrush' }))
            $bt.FontWeight = [Windows.FontWeights]::SemiBold; $bt.ToolTip = "Source : $($S.Battery.Source)"
        }
    }
    # volumes redessinés seulement (signature effacée), sans relecture forcée du redémarrage en attente ni du réseau (avant :
    # -Force à chaque publication de la collecte, 4 fois au démarrage) ; température des disques hors de la signature de
    # la carte Stockage (jamais affichée : la carte était reconstruite à chaque variation)
    if ($null -ne $S.Disks) { Update-StorageLayout; $InfoUI.VolFastSig = $null; try { Update-InfoFast } catch { Write-Ignored 'Accueil' $_ } }
}

# lignes recomposées de l'Accueil à partir des champs de données masqués (signature : réécriture seulement si changement)
function Update-InfoMerged {
    $f = $InfoUI.F; if (-not $f -or -not $f['Windows']) { return }
    # nom complet : « Windows 11 Professionnel · 64 bits · 26H2 (build 26300.9974) » (avant : « W11 Pro »)
    $ed = Format-OsName "$($f['Édition'].Text)"
    $ver = "$($f['Version'].Text)" -replace '\s{2,}', ' '
    $w = $ed + ' ' + [char]0x00B7 + ' ' + $ver
    if ($f['Windows'].ToolTip -ne "$($f['Édition'].Text) $ver") { $f['Windows'].ToolTip = "$($f['Édition'].Text) $ver" }
    if ($f['Windows'].Text -ne $w) { $f['Windows'].Text = $w }
    $d = "$($f['Dernier démarrage'].Text)" + $(if ($f['Allumé depuis'].Text) { '  ' + [char]0x00B7 + '  allumé depuis ' + $f['Allumé depuis'].Text } else { '' })
    if ($f['Démarré le'].Text -ne $d) { $f['Démarré le'].Text = $d; $f['Démarré le'].Foreground = $f['Allumé depuis'].Foreground }
    $p = 'Poste ' + $env:COMPUTERNAME + $(if ("$($f['Domaine'].Text)".Trim()) { '  ' + [char]0x00B7 + '  Domaine : ' + $f['Domaine'].Text } else { '' })
    if ($f['Poste'].Text -ne $p) { $f['Poste'].Text = $p }
    $fab = Get-BrandShort "$($f['Fabricant'].Text)"; $mo = "$($InfoUI.ModelRaw)"
    if ($mo) { $m = $(if ($fab -and $fab -notmatch '^non renseign' -and $mo -notmatch ('^' + [regex]::Escape($fab))) { "$fab $mo" } else { $mo }); if ($f['Modèle'].Text -ne $m) { $f['Modèle'].Text = $m } }
}
# Nom court du fabricant pour la ligne Modèle : « ASUSTeK COMPUTER INC. » > ASUS, « Micro-Star International Co., Ltd. »
# > MSI, « LENOVO » > Lenovo, « Hewlett-Packard » > HP... Inconnu : formes juridiques et mots génériques retirés
$BrandShort = [ordered]@{
    '(?i)^asus' = 'ASUS'; '(?i)micro-?star|^msi\b' = 'MSI'; '(?i)gigabyte' = 'Gigabyte'; '(?i)asrock' = 'ASRock'
    '(?i)hewlett|^hp\b' = 'HP'; '(?i)^dell' = 'Dell'; '(?i)^lenovo' = 'Lenovo'; '(?i)^acer' = 'Acer'; '(?i)^microsoft' = 'Microsoft'
    '(?i)fujitsu' = 'Fujitsu'; '(?i)dynabook' = 'Dynabook'; '(?i)toshiba' = 'Toshiba'; '(?i)samsung' = 'Samsung'
    '(?i)supermicro|super micro' = 'Supermicro'; '(?i)biostar' = 'Biostar'; '(?i)^intel' = 'Intel'; '(?i)medion' = 'Medion'
    '(?i)panasonic' = 'Panasonic'; '(?i)getac' = 'Getac'; '(?i)huawei' = 'Huawei'; '(?i)^apple' = 'Apple'; '(?i)^nzxt' = 'NZXT'
    '(?i)^xiaomi' = 'Xiaomi'; '(?i)^razer' = 'Razer'; '(?i)^framework' = 'Framework'; '(?i)^vmware' = 'VMware'; '(?i)^innotek|virtualbox' = 'VirtualBox'
}
function Get-BrandShort([string]$Name) {
    $n = $Name.Trim(); if (-not $n -or $n -match '^non renseign') { return $n }
    foreach ($k in $BrandShort.Keys) { if ($n -match $k) { return $BrandShort[$k] } }
    $t = ($n -replace '(?i)[,.]?\s*\b(inc|corp|corporation|co|ltd|limited|gmbh|s\.?a\.?s?|computer|computers|technology|technologies|international|electronics)\b\.?', '').Trim(' ', ',', '.')
    $(if ($t) { $t } else { $n })
}
# pastille « Allumé depuis » : minutes la première heure (avant : « 0 j 00 h »), puis heures, puis jours
function Format-UpShort([TimeSpan]$T) { if ($T.Days) { '{0} j {1:00} h' -f $T.Days, $T.Hours } elseif ($T.Hours) { '{0} h {1:00} min' -f $T.Hours, $T.Minutes } else { '{0} min' -f $T.Minutes } }
function Update-Uptime {
    if (-not $InfoUI.F) { return }
    $up = [TimeSpan]::FromMilliseconds([_OlivM.Duree]::Allume())
    $fld = $InfoUI.F['Allumé depuis']
    # à la minute : la fiche n'affiche que jours et heures, et chaque changement du texte la recompose (Update-PcHero) ;
    # avant : secondes réécrites chaque seconde, fiche et lignes regroupées recomposées 3 600 fois par heure
    $txt = '{0} j {1:00} h {2:00} min' -f $up.Days, $up.Hours, $up.Minutes
    if ($fld.Text -eq $txt) { return }
    $fld.Text = $txt
    # horloge corrigée depuis l'ouverture : date de démarrage recalculée
    $bt = '{0:dd/MM/yyyy HH:mm}' -f (Get-BootTime); if ($InfoUI.F['Dernier démarrage'].Text -ne $bt) { $InfoUI.F['Dernier démarrage'].Text = $bt }
    $br = $(if ($up.Days -ge 14) { 'WarnFgBrush' } else { 'FgBrush' })
    if ($InfoUI.UpBrush -ne $br) { $InfoUI.UpBrush = $br; $fld.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $br) }
    try { Update-InfoMerged } catch { Write-Ignored 'Accueil (lignes regroupées)' $_ }
}

# Copie texte : clé sur 34 colonnes puis « : valeur » ; lignes suivantes d'une valeur multiligne alignées sous la valeur
function Get-ElText($El) {
    if ($null -eq $El) { return '' }
    if ($El -is [Windows.Controls.TextBlock] -or $El -is [Windows.Controls.TextBox]) { return "$($El.Text)" }
    if ($El -is [Windows.Controls.ContentControl]) { if ($El.Content -is [string]) { return [string]$El.Content }; return Get-ElText $El.Content }
    if ($El -is [Windows.Controls.Border]) { return Get-ElText $El.Child }
    if ($El -is [Windows.Controls.Panel]) {
        return ((@($El.Children | Where-Object { "$($_.Visibility)" -ne 'Collapsed' } | ForEach-Object { Get-ElText $_ }) | Where-Object { "$_".Trim() }) -join '  ')
    }
    ''
}
function Add-CopyLine($Sb, [string]$Key, [string]$Val) {
    $lines = @("$Val".Trim() -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $k = $Key.Trim(); $w = [math]::Max(34, $k.Length + 1)
    [void]$Sb.AppendLine(('{0}: {1}' -f $k.PadRight($w), $(if ($lines.Count) { $lines[0] } else { '' })))
    for ($i = 1; $i -lt $lines.Count; $i++) { [void]$Sb.AppendLine((' ' * ($w + 2)) + $lines[$i]) }
}
function Add-InfoLine($El, $Sb) {
    # lignes de données masquées d'une carte (New-KvDataPanel) : copiées quand même, chaque ligne selon sa propre visibilité
    if ($null -eq $El -or ("$($El.Visibility)" -eq 'Collapsed' -and "$($El.Tag)" -ne 'kvdata')) { return }
    if ($El -is [Windows.Controls.Border]) {
        $tag = "$($El.Tag)"
        if ($tag -like 'card:*') {
            [void]$Sb.AppendLine('')
            [void]$Sb.AppendLine('[' + $tag.Substring(5) + ']')
            Add-InfoLine $El.Child $Sb
            return
        }
        if ($tag -eq 'kv') { $g = $El.Child; if ($g -is [Windows.Controls.DockPanel]) { $g = $g.Children[$g.Children.Count - 1] }; Add-CopyLine $Sb (Get-ElText $g.Children[0]) (Get-ElText $g.Children[1]); return }
        if ($El.Child) { Add-InfoLine $El.Child $Sb }
        return
    }
    if ($El -is [Windows.Controls.StackPanel]) {
        if ("$($El.Tag)" -eq 'meter') {
            $g = $El.Children[0]; $val = Get-ElText $g.Children[1]
            $sub = @($El.Children | Where-Object { $_ -is [Windows.Controls.WrapPanel] } | ForEach-Object { (Get-ElText $_) -replace '\s+', ' ' })
            if ($sub.Count) { $val = (@($val) + $sub | Where-Object { "$_".Trim() }) -join "`n" }
            Add-CopyLine $Sb (Get-ElText $g.Children[0]) $val; return
        }
        foreach ($c in $El.Children) { Add-InfoLine $c $Sb }
    }
}


# barrettes mémoire : lues par la passe initiale de l'Accueil ($InfoScript, même requête Win32_PhysicalMemory que le
# total ; avant : tâche RamMods à part, lancée pendant la préparation de la fenêtre), affichées à sa fin
$BgJobDone['Info'] = { $Sync.InfoBaseDone = $true; try { Show-RamModule } catch { Write-Ignored 'Détail de la mémoire' $_ } }
function Switch-RamDetail {
    if (-not $InfoUI.RamFoldOn) { return }
    $op = -not $InfoUI.RamOpen; $InfoUI.RamOpen = $op
    try { Update-SpecLayout } catch { Write-Ignored 'Tuiles Matériel' $_ }
    # dépliage animé comme les autres dépliants (Set-Fold), chevron commun
    Set-Fold $InfoUI.RamPanel $op; Set-FoldChevron $InfoUI.RamChev $op
}
# ligne Mémoire dépliable seulement si le détail existe (machine virtuelle, Win32_PhysicalMemory vide : ni chevron ni main)
function Set-RamFold([bool]$On) {
    $InfoUI.RamFoldOn = $On; $mr = $InfoUI.RamRow; if (-not $mr) { return }
    $mr.Cursor = $(if ($On) { [Windows.Input.Cursors]::Hand } else { $null }); $mr.Focusable = $On
    $mr.ToolTip = $(if ($On) { 'Cliquer pour afficher ou masquer le détail de la mémoire' } else { $null })
    if ($InfoUI.RamChev) { $InfoUI.RamChev.Visibility = $(if ($On) { 'Visible' } else { 'Hidden' }) }
    if (-not $On) { $InfoUI.RamPanel.Visibility = 'Collapsed'; if ($InfoUI.RamOpen) { $InfoUI.RamOpen = $false; Update-SpecLayout; Set-FoldChevron $InfoUI.RamChev $false } }
}
function Show-RamModule {
    $p = $InfoUI.RamPanel; $r = $Sync.RamMods; if (-not $p -or -not $r) { return }; $p.Children.Clear()
    Set-RamFold (@($r.Mods | Where-Object { $_ }).Count -gt 0)
    # lignes de détail dans la tuile Mémoire, sous sa valeur (lignes sans retrait)
    $p.Margin = New-Thickness 0 8 0 0
    $ty = @{ 24 = 'DDR3'; 26 = 'DDR4'; 34 = 'DDR5'; 35 = 'LPDDR5'; 30 = 'LPDDR4'; 29 = 'LPDDR3' }
    $mods = @($r.Mods | Where-Object { $_ })
    $desc = { param($m, [int]$Gb) $parts = @()
        if ($m.Mf -or $m.Pn) { $parts += (@($m.Mf, $m.Pn) | Where-Object { $_ }) -join ' ' }
        $parts += "$Gb Go"; if ($ty.ContainsKey($m.Type)) { $parts += $ty[$m.Type] }
        if ($m.Cfg) { $parts += $(if ($m.Max -and $m.Max -ne $m.Cfg) { "$($m.Cfg) MT/s (nominal $($m.Max))" } else { "$($m.Cfg) MT/s" }) }
        $parts -join '  ·  ' }
    # mémoire soudée (LPDDR) : le SMBIOS déclare une entrée par canal ou par puce, pas des barrettes ; une seule ligne
    if ($mods.Count -and @($mods | Where-Object { $_.Type -in 29, 30, 35 -or $_.Ff -notin 8, 12 }).Count -eq $mods.Count) {
        # tables de hachage : Measure-Object -Property échoue sous Windows PowerShell 5.1 (détail jamais affiché avant)
        $tot = 0; foreach ($m in $mods) { $tot += [int]$m.Gb }
        $v = Add-KV $p 'Type' ('Soudée sur la carte mère (non remplaçable)  ·  ' + (& $desc $mods[0] $tot)); $v.FontSize = 12
        $v.ToolTip = 'Windows la décrit en {0} {1} de {2} Go (canaux ou puces), pas en barrettes.' -f $mods.Count, (Get-Plural $mods.Count 'bloc' 'blocs'), $mods[0].Gb
        foreach ($x in $p.Children) { $x.Margin = New-Thickness 0 }
        return
    }
    foreach ($m in $mods) { $v = Add-KV $p $(if ($m.Slot) { $m.Slot } else { 'Barrette' }) (& $desc $m $m.Gb); $v.FontSize = 12; $v.ToolTip = 'Lu dans le SMBIOS. Timings (CL...) non fournis par Windows.' }
    $free = [math]::Max([int]0, $r.Slots - $mods.Count)
    if ($r.Slots -gt 0) { $v = Add-KV $p 'Emplacements' ('{0} sur {1} {2}  ·  {3} {4}' -f $mods.Count, $r.Slots, (Get-Plural $mods.Count 'utilisé' 'utilisés'), $free, (Get-Plural $free 'libre' 'libres')); $v.FontSize = 12 }
    foreach ($x in $p.Children) { $x.Margin = New-Thickness 0 }
}
