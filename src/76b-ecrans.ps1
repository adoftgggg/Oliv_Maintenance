# ---------- Écrans (onglet Périphériques), comme Paramètres > Système > Écran : disposition des écrans à la souris (glisser un
# écran, collé au bord de l'écran le plus proche), écran principal, résolution et fréquence de l'écran sélectionné.
# Appliqué d'un coup (code natif _OlivM.Ecrans : ChangeDisplaySettingsEx, enregistré pour le compte), puis 15 s pour
# confirmer : sans réponse (écran noir, mode refusé), l'ancienne disposition revient seule.
$ScreenUI = @{}
function New-ScreenCard {
    $c = New-Card 'Écrans' '' ([string][char]0xE7F4)
    $ScreenUI.Body = [Windows.Controls.StackPanel]::new(); $ScreenUI.Body.Margin = New-Thickness 38 0 10 10
    [void]$c.Body.Children.Add($ScreenUI.Body)
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { Update-ScreenCard })
    [void]$Ui.HwLeft.Children.Add($c.Card)
    Update-ScreenCard
}
function Get-ScreenName([string]$Mid, [string]$Fallback) {
    try {
        if (-not $ScreenUI.Wmi) { $ScreenUI.Wmi = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop) }
        $k = ($Mid -replace '^\\\\\?\\', '' -replace '#\{.*$', '') -replace '#', '\'
        foreach ($m in $ScreenUI.Wmi) {
            if ($k -and "$($m.InstanceName)" -like "$k*") {
                $n = (-join @($m.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })).Trim()
                if ($n) { return $n }
            }
        }
    } catch { Write-Ignored 'Nom des écrans' $_ }
    $(if ($Fallback) { $Fallback } else { 'Écran' })
}
# lecture des écrans actifs : état d'origine (Orig) et état modifié à l'écran (Cur), numérotés de gauche à droite
function Read-ScreenState {
    $ScreenUI.Wmi = $null
    $l = @()
    foreach ($ln in @([_OlivM.Ecrans]::List())) {
        $p = $ln -split '\|'
        $l += @{ Dev = $p[0]; Gpu = $p[1]; Name = (Get-ScreenName $p[2] $p[3]); W = [int]$p[4]; H = [int]$p[5]; Hz = [int]$p[6]; Scale = [int]$p[8]; Primary = $p[9] -eq '1'; X = [int]$p[10]; Y = [int]$p[11]; O = $(if ($p.Count -gt 12) { [int]$p[12] } else { 0 }) }
    }
    $i = 0; foreach ($s in @($l | Sort-Object { $_.X }, { $_.Y })) { $i++; $s.Num = $i }
    $ScreenUI.Orig = @($l | ForEach-Object { $_.Clone() })
    $ScreenUI.Cur = @($l)
    if (-not $ScreenUI.SelDev -or -not @($l | Where-Object { $_.Dev -eq $ScreenUI.SelDev }).Count) { $ScreenUI.SelDev = @($l | Where-Object { $_.Primary } | ForEach-Object { $_.Dev })[0] }
}
function Update-ScreenCard {
    $b = $ScreenUI.Body; if (-not $b) { return }
    $b.Children.Clear()
    $ScreenUI.Info = @{}; if (-not $ScreenUI.Bright) { $ScreenUI.Bright = @{} }
    try { Read-ScreenState } catch { $t = New-Text "Écrans illisibles : $($_.Exception.Message)" 'Muted'; [void]$b.Children.Add($t); return }
    if (-not @($ScreenUI.Cur).Count) { $t = New-Text 'Aucun écran actif trouvé.' 'Muted'; [void]$b.Children.Add($t); return }
    # plusieurs écrans branchés : étendre le bureau ou dupliquer (même image partout), appliqué tout de suite avec
    # confirmation 15 s ; dupliqué = un seul écran vu par Windows, détecté par le nombre d'écrans actifs (WmiMonitorBasicDisplayParams)
    $act = 0; try { $act = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams -ErrorAction Stop | Where-Object { $_.Active }).Count } catch { $act = 0 }
    if ($act -gt 1 -or @($ScreenUI.Cur).Count -gt 1) {
        $clone = @($ScreenUI.Cur).Count -eq 1 -and $act -gt 1
        $tp = [Windows.Controls.StackPanel]::new(); $tp.Orientation = 'Horizontal'; $tp.Margin = New-Thickness 0 0 0 8
        $tl = New-Text 'Plusieurs écrans' 'Muted'; $tl.VerticalAlignment = 'Center'; $tl.Margin = New-Thickness 0 0 12 0; [void]$tp.Children.Add($tl)
        foreach ($o in @(@($false, 'Étendre'), @($true, 'Dupliquer'))) {
            $tb = New-Button $o[1]; $tb.Height = 30; $tb.Padding = New-Thickness 14 0 14 0; $tb.Margin = New-Thickness 0 0 6 0; $tb.Tag = $o[0]
            if ($o[0] -eq $clone) { $tb.Style = $Window.FindResource('PrimaryBtn') }
            $tb.Add_Click({ param($b, $e) Set-ScreenTopology ([bool]$b.Tag) })
            [void]$tp.Children.Add($tb)
        }
        [void]$b.Children.Add($tp)
    }
    # zone de disposition
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.Height = 220; $bd.Margin = New-Thickness 0 2 0 8; $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $cv = [Windows.Controls.Canvas]::new(); $cv.ClipToBounds = $true; $bd.Child = $cv; $ScreenUI.Canvas = $cv
    $cv.Add_SizeChanged({ Show-ScreenLayout })
    [void]$b.Children.Add($bd)
    $hint = New-Text 'Glisser un écran pour changer sa place, cliquer dessus pour le régler, clic droit pour dupliquer ou déconnecter.' 'Muted'; $hint.FontSize = 12; $hint.Margin = New-Thickness 2 0 0 8
    [void]$b.Children.Add($hint)
    # réglages de l'écran sélectionné
    $ScreenUI.Detail = [Windows.Controls.StackPanel]::new(); [void]$b.Children.Add($ScreenUI.Detail)
    $bar = [Windows.Controls.StackPanel]::new(); $bar.Orientation = 'Horizontal'; $bar.Margin = New-Thickness 0 10 0 0
    $ScreenUI.Apply = New-Button 'Appliquer'; $ScreenUI.Apply.Style = $Window.FindResource('PrimaryBtn'); $ScreenUI.Apply.Height = 30; $ScreenUI.Apply.Padding = New-Thickness 14 0 14 0
    $ScreenUI.Apply.Add_Click({ Invoke-ScreenApply }); [void]$bar.Children.Add($ScreenUI.Apply)
    $idb = New-Button 'Identifier'; $idb.Height = 30; $idb.Padding = New-Thickness 12 0 12 0; $idb.Margin = New-Thickness 0 0 6 0
    $idb.ToolTip = 'Affiche le numéro de chaque écran en grand sur l''écran lui-même, 3 secondes.'
    $idb.Add_Click({ Show-ScreenIdentify }); $ScreenUI.Apply.Margin = New-Thickness 0 0 0 0; [void]$bar.Children.Insert(0, $idb)
    $ScreenUI.Undo = New-Button 'Annuler les changements'; $ScreenUI.Undo.Height = 30; $ScreenUI.Undo.Padding = New-Thickness 12 0 12 0; $ScreenUI.Undo.Margin = New-Thickness 6 0 0 0
    $ScreenUI.Undo.Add_Click({ Update-ScreenCard }); [void]$bar.Children.Add($ScreenUI.Undo)
    [void]$b.Children.Add($bar)
    # éclairage nocturne : fenêtre de l'application (76d-eclairage-nocturne.ps1)
    $nl = [Windows.Controls.StackPanel]::new(); $nl.Orientation = 'Horizontal'; $nl.Margin = New-Thickness 0 12 0 0
    $nt = New-Text 'Éclairage nocturne (activation, intensité, horaires)' 'Muted'; $nt.VerticalAlignment = 'Center'; $nt.Margin = New-Thickness 0 0 12 0; [void]$nl.Children.Add($nt)
    $nb = New-Button 'Régler'; $nb.Height = 30; $nb.Padding = New-Thickness 12 0 12 0; $nb.ToolTip = 'Activation, intensité et horaires de l''éclairage nocturne'
    $nb.Add_Click({ Show-NightLightWindow }); [void]$nl.Children.Add($nb)
    [void]$b.Children.Add($nl)
    Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty
    Start-ScreenBrightRead
}
# rectangles à l'échelle de l'ensemble des écrans, centrés dans la zone
function Show-ScreenLayout {
    $cv = $ScreenUI.Canvas; if (-not $cv -or $cv.ActualWidth -le 0) { return }
    $cv.Children.Clear(); $ScreenUI.Rects = @{}
    $l = @($ScreenUI.Cur)
    $minX = ($l | ForEach-Object { $_.X } | Measure-Object -Minimum).Minimum; $minY = ($l | ForEach-Object { $_.Y } | Measure-Object -Minimum).Minimum
    $maxX = ($l | ForEach-Object { $_.X + $_.W } | Measure-Object -Maximum).Maximum; $maxY = ($l | ForEach-Object { $_.Y + $_.H } | Measure-Object -Maximum).Maximum
    $k = [math]::Min(($cv.ActualWidth - 40) / [math]::Max([double]1, $maxX - $minX), ($cv.ActualHeight - 30) / [math]::Max([double]1, $maxY - $minY))
    $ScreenUI.K = $k
    $ScreenUI.OX = ($cv.ActualWidth - ($maxX - $minX) * $k) / 2 - $minX * $k
    $ScreenUI.OY = ($cv.ActualHeight - ($maxY - $minY) * $k) / 2 - $minY * $k
    foreach ($s in $l) {
        $r = [Windows.Controls.Border]::new(); $r.Width = [math]::Max([double]20, $s.W * $k - 4); $r.Height = [math]::Max([double]16, $s.H * $k - 4)
        $r.CornerRadius = [Windows.CornerRadius]::new(4); $r.BorderThickness = New-Thickness 2 2 2 2; $r.Cursor = [Windows.Input.Cursors]::SizeAll
        $sel = $s.Dev -eq $ScreenUI.SelDev
        $r.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($sel) { 'AccentBrush' } else { 'PanelBrush' }))
        $r.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($sel) { 'AccentBrush' } else { 'LineBrush' }))
        $sp = [Windows.Controls.StackPanel]::new(); $sp.HorizontalAlignment = 'Center'; $sp.VerticalAlignment = 'Center'
        $n = New-Text "$($s.Num)"; $n.FontSize = [math]::Max([double]14, [math]::Min([double]30, $r.Height / 3)); $n.FontWeight = [Windows.FontWeights]::SemiBold; $n.HorizontalAlignment = 'Center'
        if ($sel) { $n.Foreground = [Windows.Media.Brushes]::White }
        [void]$sp.Children.Add($n)
        if ($s.Primary) { $pt = New-Text 'principal' $(if ($sel) { '' } else { 'Muted' }); $pt.FontSize = 11; $pt.HorizontalAlignment = 'Center'; if ($sel) { $pt.Foreground = [Windows.Media.Brushes]::White }; [void]$sp.Children.Add($pt) }
        $r.Child = $sp
        $r.ToolTip = '{0}  ·  {1} x {2}  ·  {3} Hz' -f $s.Name, $s.W, $s.H, $s.Hz
        [Windows.Controls.Canvas]::SetLeft($r, $ScreenUI.OX + $s.X * $k + 2); [Windows.Controls.Canvas]::SetTop($r, $ScreenUI.OY + $s.Y * $k + 2)
        $r.Tag = $s
        $r.Add_MouseLeftButtonDown({ param($o, $e)
            $ScreenUI.Drag = @{ El = $o; S = $o.Tag; P0 = $e.GetPosition($ScreenUI.Canvas); L0 = [Windows.Controls.Canvas]::GetLeft($o); T0 = [Windows.Controls.Canvas]::GetTop($o); Moved = $false; Slot = @($o.Tag.X, $o.Tag.Y) }
            [Windows.Controls.Panel]::SetZIndex($o, 10); [void]$o.CaptureMouse(); $e.Handled = $true })
        # déplacement en direct : l'écran suit la souris ; passé au-dessus d'un autre écran, celui-ci prend sa place
        # (échange, animé) et les écrans d'une même rangée se resserrent, comme dans Windows
        $r.Add_MouseMove({ param($o, $e)
            $d = $ScreenUI.Drag; if (-not $d -or $d.El -ne $o) { return }
            $p = $e.GetPosition($ScreenUI.Canvas); $dx = $p.X - $d.P0.X; $dy = $p.Y - $d.P0.Y
            if ([math]::Abs($dx) + [math]::Abs($dy) -gt 3) { $d.Moved = $true }
            [Windows.Controls.Canvas]::SetLeft($o, $d.L0 + $dx); [Windows.Controls.Canvas]::SetTop($o, $d.T0 + $dy)
            $k = $ScreenUI.K; $S = $d.S
            $cx = ([Windows.Controls.Canvas]::GetLeft($o) - 2 - $ScreenUI.OX) / $k + $S.W / 2; $cy = ([Windows.Controls.Canvas]::GetTop($o) - 2 - $ScreenUI.OY) / $k + $S.H / 2
            foreach ($x in @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev })) {
                if ($cx -ge $x.X -and $cx -lt $x.X + $x.W -and $cy -ge $x.Y -and $cy -lt $x.Y + $x.H) {
                    # échange des places en largeur seulement : chaque écran garde sa hauteur (décalage vertical voulu)
                    $old = $x.X; $x.X = $d.Slot[0]; $d.Slot = @($old, $S.Y); $d.Swapped = $true
                    $S.X = $d.Slot[0]; Compress-ScreenRow; $d.Slot = @($S.X, $S.Y)
                    Move-ScreenRects $S.Dev
                    break
                }
            } })
        $r.Add_MouseLeftButtonUp({ param($o, $e)
            $d = $ScreenUI.Drag; $ScreenUI.Drag = $null; $o.ReleaseMouseCapture(); if (-not $d) { return }
            if ($d.Moved -and @($ScreenUI.Cur).Count -gt 1) {
                $k = $ScreenUI.K
                $x = [int][math]::Round(([Windows.Controls.Canvas]::GetLeft($o) - 2 - $ScreenUI.OX) / $k); $y = [int][math]::Round(([Windows.Controls.Canvas]::GetTop($o) - 2 - $ScreenUI.OY) / $k)
                # placement libre, au pixel près, comme dans Windows : l'écran reste où il est lâché s'il touche un autre écran
                # sans le chevaucher ; sinon il est collé à la position valide la plus proche (décalage le long du bord
                # gardé). Après un échange : place libérée en largeur, hauteur du lâcher gardée
                $d.S.Y = $y
                $d.S.X = $(if ($d.Swapped -and [math]::Abs($x - $d.Slot[0]) -lt $d.S.W / 2) { $d.Slot[0] } else { $x })
                if ((Test-ScreenOverlap $d.S $d.S.X $d.S.Y) -or -not (Test-ScreenTouch $d.S)) { Set-ScreenSnap $d.S }
                Resolve-ScreenOverlap
            }
            $ScreenUI.SelDev = $d.S.Dev
            Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty })
        # clic droit : dupliquer avec un autre écran, étendre, déconnecter (comme Paramètres > Écran)
        $r.Add_MouseRightButtonUp({ param($o, $e) $ScreenUI.SelDev = $o.Tag.Dev; Show-ScreenLayout; Show-ScreenDetail; Show-ScreenMenu $o.Tag; $e.Handled = $true })
        $ScreenUI.Rects[$s.Dev] = $r
        [void]$cv.Children.Add($r)
    }
}
# écran déposé : placé à la position valide la plus proche de l'endroit du dépôt. Positions candidates : collé à gauche, à
# droite, au-dessus ou en dessous de chaque autre écran, décalage le long du bord gardé (aligné s'il est à moins de 1 %
# de la taille de l'écran), écarté si elle chevauche un autre écran. Comme Windows : jamais un écran sur un autre, jamais
# un écran détaché des autres
# écrans tous sur une même rangée (chacun partage une bande verticale avec les autres) : remis côte à côte dans l'ordre
# de gauche à droite, sans trou ni chevauchement, à partir du plus à gauche
function Compress-ScreenRow {
    $l = @($ScreenUI.Cur | Sort-Object { $_.X })
    if ($l.Count -lt 2) { return }
    foreach ($a in $l) { foreach ($b in $l) { if ($a.Y -ge $b.Y + $b.H -or $b.Y -ge $a.Y + $a.H) { return } } }
    $x = $l[0].X; foreach ($a in $l) { $a.X = $x; $x += $a.W }
}
# rectangles des autres écrans glissés vers leur nouvelle place (150 ms), sans redessiner la zone
function Move-ScreenRects([string]$Skip) {
    $k = $ScreenUI.K
    foreach ($s in @($ScreenUI.Cur)) {
        if ($s.Dev -eq $Skip) { continue }
        $r = $ScreenUI.Rects[$s.Dev]; if (-not $r) { continue }
        foreach ($pp in @(@([Windows.Controls.Canvas]::LeftProperty, ($ScreenUI.OX + $s.X * $k + 2)), @([Windows.Controls.Canvas]::TopProperty, ($ScreenUI.OY + $s.Y * $k + 2)))) {
            $an = [Windows.Media.Animation.DoubleAnimation]::new([double]$pp[1], [Windows.Duration]::new([TimeSpan]::FromMilliseconds(150)))
            $an.EasingFunction = $Anim.EaseOut; $r.BeginAnimation($pp[0], $an)
        }
    }
}
function Test-ScreenOverlap($S, [int]$X, [int]$Y) {
    foreach ($o in @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev })) {
        if ($X -lt $o.X + $o.W -and $X + $S.W -gt $o.X -and $Y -lt $o.Y + $o.H -and $Y + $S.H -gt $o.Y) { return $true }
    }
    $false
}
# écran collé à au moins un autre (bord commun d'au moins 1 pixel)
function Test-ScreenTouch($S) {
    foreach ($o in @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev })) {
        $vy = $S.Y -lt $o.Y + $o.H -and $S.Y + $S.H -gt $o.Y; $vx = $S.X -lt $o.X + $o.W -and $S.X + $S.W -gt $o.X
        if ($vy -and ($S.X -eq $o.X + $o.W -or $S.X + $S.W -eq $o.X)) { return $true }
        if ($vx -and ($S.Y -eq $o.Y + $o.H -or $S.Y + $S.H -eq $o.Y)) { return $true }
    }
    $false
}
function Set-ScreenSnap($S) {
    $others = @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev }); if (-not $others.Count) { return }
    $x0 = $S.X; $y0 = $S.Y; $best = $null; $bd = [double]::MaxValue
    foreach ($o in $others) {
        # décalage le long du bord : borné pour garder au moins 1 pixel de bord commun, aligné si proche
        $yy = [int][math]::Max($o.Y - $S.H + 1, [math]::Min($o.Y + $o.H - 1, $y0)); if ([math]::Abs($yy - $o.Y) -lt $S.H * 0.01) { $yy = $o.Y }
        $xx = [int][math]::Max($o.X - $S.W + 1, [math]::Min($o.X + $o.W - 1, $x0)); if ([math]::Abs($xx - $o.X) -lt $S.W * 0.01) { $xx = $o.X }
        $cands = @(@(($o.X + $o.W), $yy), @(($o.X - $S.W), $yy), @($xx, ($o.Y + $o.H)), @($xx, ($o.Y - $S.H)),
                   @(($o.X + $o.W), $o.Y), @(($o.X - $S.W), $o.Y), @($o.X, ($o.Y + $o.H)), @($o.X, ($o.Y - $S.H)))
        foreach ($c in $cands) {
            if (Test-ScreenOverlap $S $c[0] $c[1]) { continue }
            $d = [math]::Pow($c[0] - $x0, 2) + [math]::Pow($c[1] - $y0, 2)
            if ($d -lt $bd) { $bd = $d; $best = $c }
        }
    }
    if ($best) { $S.X = [int]$best[0]; $S.Y = [int]$best[1] }
}
# après un changement de taille (résolution) : chaque écran qui en chevauche un autre est replacé
function Resolve-ScreenOverlap {
    foreach ($s in @($ScreenUI.Cur | Sort-Object { -not $_.Primary })) { if (Test-ScreenOverlap $s $s.X $s.Y) { Set-ScreenSnap $s } }
}
# liste déroulante au style des menus de l'application (comme Show-ChoiceMenu des réglages) : bouton arrondi avec le choix
# en cours et une flèche ; menu flottant arrondi avec ombre, coche bleue sur le choix en cours, lignes surlignées au
# survol, défilement au-delà de 12 lignes. $Items : @{ L = libellé ; V = valeur }. $OnPick : param($Value, $Tag)
function New-PickBox($Items, $Cur, [scriptblock]$OnPick, $Tag, [double]$Width = 240) {
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('ActionBtn'); $b.Width = $Width; $b.Height = 30; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Thickness 0 3 0 3
    $b.HorizontalContentAlignment = 'Stretch'; $b.Padding = New-Thickness 12 0 10 0
    $dp = [Windows.Controls.DockPanel]::new()
    $ar = New-Text ([string][char]0xE70D); $ar.FontFamily = [Windows.Media.FontFamily]::new('Segoe MDL2 Assets'); $ar.FontSize = 10; $ar.VerticalAlignment = 'Center'; $ar.Margin = New-Thickness 8 0 0 0
    [Windows.Controls.DockPanel]::SetDock($ar, 'Right'); [void]$dp.Children.Add($ar)
    $cl = @($Items | Where-Object { "$($_.V)" -eq "$Cur" })[0]
    $t = New-Text $(if ($cl) { $cl.L } else { '' }); $t.VerticalAlignment = 'Center'; $t.TextTrimming = 'CharacterEllipsis'; [void]$dp.Children.Add($t)
    $b.Content = $dp
    $b.Tag = @{ Items = @($Items); Cur = $Cur; Pick = $OnPick; Tag = $Tag }
    $b.Add_Click({ param($s, $e) Show-PickMenu $s })
    $b
}
function Show-PickMenu($Btn) {
    $d = $Btn.Tag
    $pop = [Windows.Controls.Primitives.Popup]::new(); $pop.StaysOpen = $false; $pop.AllowsTransparency = $true; $pop.PopupAnimation = 'Fade'
    $pop.PlacementTarget = $Btn; $pop.Placement = 'Bottom'; $pop.VerticalOffset = 4
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.BorderThickness = New-Thickness 1 1 1 1; $bd.Padding = New-Thickness 4 4 4 4; $bd.Margin = New-Thickness 0 0 12 12
    $bd.SetResourceReference([Windows.FrameworkElement]::LayoutTransformProperty, 'UiMenuZoom')
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $sh = [Windows.Media.Effects.DropShadowEffect]::new(); $sh.BlurRadius = 16; $sh.ShadowDepth = 3; $sh.Opacity = 0.25; $bd.Effect = $sh
    $bd.MinWidth = $Btn.ActualWidth
    $bd.SetValue([Windows.Documents.TextElement]::FontFamilyProperty, [Windows.Media.FontFamily]::new('Segoe UI')); $bd.SetValue([Windows.Documents.TextElement]::FontSizeProperty, [double]13)
    $sv = [Windows.Controls.ScrollViewer]::new(); $sv.VerticalScrollBarVisibility = 'Auto'; $sv.MaxHeight = 12 * 32
    $list = [Windows.Controls.StackPanel]::new(); $sv.Content = $list; $bd.Child = $sv
    $sel = $null
    foreach ($o in $d.Items) {
        $on = "$($o.V)" -eq "$($d.Cur)"
        $it = [Windows.Controls.Border]::new(); $it.CornerRadius = [Windows.CornerRadius]::new(5); $it.Padding = New-Thickness 8 6 14 6; $it.Cursor = [Windows.Input.Cursors]::Hand
        $it.Background = [Windows.Media.Brushes]::Transparent; $it.Tag = @{ V = $o.V; Pop = $pop; Btn = $Btn }
        $g = [Windows.Controls.StackPanel]::new(); $g.Orientation = 'Horizontal'
        $ck = New-Text $(if ($on) { [string][char]0xE73E } else { '' }); $ck.FontFamily = [Windows.Media.FontFamily]::new('Segoe MDL2 Assets'); $ck.FontSize = 12; $ck.Width = 22; $ck.VerticalAlignment = 'Center'
        $ck.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
        $tx = New-Text "$($o.L)"; $tx.VerticalAlignment = 'Center'; if ($on) { $tx.FontWeight = [Windows.FontWeights]::SemiBold }
        [void]$g.Children.Add($ck); [void]$g.Children.Add($tx); $it.Child = $g
        $it.Add_MouseEnter({ param($s, $e) $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') })
        $it.Add_MouseLeave({ param($s, $e) $s.Background = [Windows.Media.Brushes]::Transparent })
        $it.Add_MouseLeftButtonUp({ param($s, $e) $t = $s.Tag; $t.Pop.IsOpen = $false; $bt = $t.Btn.Tag; if ("$($t.V)" -ne "$($bt.Cur)") { & $bt.Pick $t.V $bt.Tag } })
        [void]$list.Children.Add($it); if ($on) { $sel = $it }
    }
    $pop.Child = $bd; $pop.IsOpen = $true
    if ($sel) { $sel.BringIntoView() }
}
function Show-ScreenDetail {
    $d = $ScreenUI.Detail; if (-not $d) { return }
    $d.Children.Clear()
    $s = @($ScreenUI.Cur | Where-Object { $_.Dev -eq $ScreenUI.SelDev })[0]; if (-not $s) { return }
    $t = New-Text ('Écran {0}  ·  {1}' -f $s.Num, $s.Name); $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.Margin = New-Thickness 0 0 0 6
    $t.ToolTip = "$($s.Dev)  ·  carte graphique : $($s.Gpu)  ·  échelle $($s.Scale) % (réglage dans Paramètres > Système > Écran)"
    [void]$d.Children.Add($t)
    # infos de l'écran gardées en mémoire (modes, échelles, HDR) : lues une fois, sélection d'un écran instantanée
    $inf = Get-ScreenInfo $s; $modes = @($inf.Modes)
    $ScreenUI.Modes = $modes
    $g = [Windows.Controls.Grid]::new()
    foreach ($w in 'Auto', '*') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    foreach ($i in 0..6) { [void]$g.RowDefinitions.Add([Windows.Controls.RowDefinition]::new()) }
    $lab = { param($Txt, $Row) $x = New-Text $Txt 'Muted'; $x.VerticalAlignment = 'Center'; $x.Margin = New-Thickness 0 3 14 3; [Windows.Controls.Grid]::SetRow($x, $Row); [void]$g.Children.Add($x) }
    & $lab 'Résolution' 0; & $lab 'Fréquence' 1; & $lab 'Écran principal' 2; & $lab 'Orientation' 3; & $lab 'Mise à l''échelle' 4
    # orientation : largeur et hauteur permutées au passage paysage / portrait
    $or = New-PickBox @(@{ L = 'Paysage'; V = 0 }, @{ L = 'Portrait'; V = 1 }, @{ L = 'Paysage (retourné)'; V = 2 }, @{ L = 'Portrait (retourné)'; V = 3 }) ([int]$s.O) { param($V, $s)
        $n = [int]$V; if (($n % 2) -ne ([int]$s.O % 2)) { $w = $s.W; $s.W = $s.H; $s.H = $w }
        $s.O = $n; Set-ScreenSnap $s; Resolve-ScreenOverlap; Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty } $s
    [Windows.Controls.Grid]::SetRow($or, 3); [Windows.Controls.Grid]::SetColumn($or, 1); [void]$g.Children.Add($or)
    # mise à l'échelle : appliquée tout de suite (comme Paramètres > Écran), hors du bouton Appliquer
    $si = $inf.Si
    if ($si) {
        $sp3 = $si -split '\|'
        $sc = New-PickBox @(@($sp3[2] -split ',') | ForEach-Object { @{ L = '{0} %{1}' -f $_, $(if ($_ -eq $sp3[1]) { '  (recommandée)' } else { '' }); V = [int]$_ } }) ([int]$sp3[0]) { param($V, $s)
            $v = [int]$V; $rc = -1; try { $rc = [_OlivM.Ecrans]::SetScale($s.Dev, $v) } catch { Write-Ignored 'Mise à l''échelle' $_ }
            if ($ScreenUI.Info.ContainsKey($s.Dev)) { $ScreenUI.Info.Remove($s.Dev) }
            if ($rc -eq 0) { Write-UiLog ('Écran {0} : mise à l''échelle {1} %.' -f $s.Num, $v) 'OK'; Add-SessionEvent 'Réglages' 'Mise à l''échelle' ('écran {0} : {1} %' -f $s.Num, $v) 'ok' }
            else { Write-UiLog ('Écran {0} : mise à l''échelle {1} % refusée par Windows (code {2}).' -f $s.Num, $v, $rc) 'ERROR'; Show-Info "Mise à l'échelle refusée par Windows (code $rc) : à régler dans Paramètres > Système > Écran." 'Error' }
            Show-ScreenDetail } $s
    } else { $sc = New-PickBox @(@{ L = "$($s.Scale) % (illisible)"; V = 0 }) 0 { param($V, $s) } $s; $sc.IsEnabled = $false }
    [Windows.Controls.Grid]::SetRow($sc, 4); [Windows.Controls.Grid]::SetColumn($sc, 1); [void]$g.Children.Add($sc)
    # HDR : interrupteur si l'écran le prend en charge (appliqué tout de suite)
    $hi = $inf.Hi
    if ($hi -and $hi.StartsWith('1')) {
        & $lab 'HDR' 5
        $ht = [Windows.Controls.CheckBox]::new(); $ht.Style = $Window.FindResource('Toggle'); $ht.IsChecked = $hi.EndsWith('|1'); $ht.HorizontalAlignment = 'Left'; $ht.Margin = New-Thickness 0 3 0 3; $ht.Tag = $s
        $ht.ToolTip = 'Couleurs et luminosité étendues (jeux, vidéos HDR). Peut ternir le Bureau sur un écran peu lumineux.'
        $ht.Add_Click({ param($o, $e) $rc = -1; try { $rc = [_OlivM.Ecrans]::SetHdr($o.Tag.Dev, [bool]$o.IsChecked) } catch { Write-Ignored 'HDR' $_ }
            if ($rc -eq 0) { Write-UiLog ('Écran {0} : HDR {1}.' -f $o.Tag.Num, $(if ($o.IsChecked) { 'activé' } else { 'désactivé' })) 'OK' } else { Write-UiLog "Écran $($o.Tag.Num) : HDR refusé (code $rc)." 'ERROR'; Show-Info "Windows a refusé de changer le HDR (code $rc)." 'Error' }
            Show-ScreenDetail })
        [Windows.Controls.Grid]::SetRow($ht, 5); [Windows.Controls.Grid]::SetColumn($ht, 1); [void]$g.Children.Add($ht)
    }
    # luminosité : écran externe par DDC/CI, écran intégré (portable) par WMI ; ligne absente si l'écran ne la donne pas
    # luminosité lue en arrière-plan pour tous les écrans (DDC/CI : jusqu'à 1 s par écran), ligne ajoutée à l'arrivée
    $bx = $ScreenUI.Bright[$s.Dev]; $br = $(if ($bx) { $bx.V } else { $null }); $int = [bool]($bx -and $bx.Int)
    if ($null -ne $br) {
        & $lab 'Luminosité' 6
        $sl = [Windows.Controls.Slider]::new(); $sl.Minimum = 0; $sl.Maximum = 100; $sl.Value = $br; $sl.Width = 240; $sl.HorizontalAlignment = 'Left'; $sl.Margin = New-Thickness 0 5 0 5
        $sl.IsSnapToTickEnabled = $true; $sl.TickFrequency = 5; $sl.IsMoveToPointEnabled = $true; $sl.Tag = @{ S = $s; Int = $int }
        $sl.ToolTip = $(if ($int) { 'Luminosité de l''écran intégré.' } else { 'Luminosité réglée dans l''écran par son câble (DDC/CI) : à activer dans le menu de l''écran si rien ne change.' })
        # appliquée au relâchement (DDC/CI lent : une commande par cran figeait la fenêtre)
        $sl.Add_PreviewMouseLeftButtonUp({ param($o, $e) Set-ScreenBrightness $o.Tag ([int]$o.Value) })
        $sl.Add_KeyUp({ param($o, $e) Set-ScreenBrightness $o.Tag ([int]$o.Value) })
        [Windows.Controls.Grid]::SetRow($sl, 6); [Windows.Controls.Grid]::SetColumn($sl, 1); [void]$g.Children.Add($sl)
    }
    $max = @($modes | Sort-Object { $_.W * $_.H } -Descending)[0]
    # dimensions en paysage de l'écran (largeur et hauteur permutées en portrait) pour les comparer aux modes de l'écran
    $odd = [int]$s.O % 2 -eq 1; $lw = $(if ($odd) { $s.H } else { $s.W }); $lh = $(if ($odd) { $s.W } else { $s.H })
    $ri = @(foreach ($m in @($modes | Sort-Object { $_.W * $_.H }, { $_.W } -Descending | Group-Object { "$($_.W) x $($_.H)" } | ForEach-Object { $_.Group[0] })) {
        @{ L = '{0} x {1}{2}' -f $m.W, $m.H, $(if ($max -and $m.W -eq $max.W -and $m.H -eq $max.H) { '  (recommandée)' } else { '' }); V = "$($m.W)x$($m.H)" } })
    $res = New-PickBox $ri "$($lw)x$($lh)" { param($V, $s)
        $wh = "$V" -split 'x'; $mw = [int]$wh[0]; $mh = [int]$wh[1]
        if ([int]$s.O % 2 -eq 1) { $s.W = $mh; $s.H = $mw } else { $s.W = $mw; $s.H = $mh }
        # fréquence gardée si l'écran l'accepte à cette résolution, sinon la plus haute
        $hz = @($ScreenUI.Modes | Where-Object { $_.W -eq $mw -and $_.H -eq $mh } | ForEach-Object { $_.Hz })
        if ($hz -notcontains $s.Hz) { $s.Hz = ($hz | Measure-Object -Maximum).Maximum }
        Set-ScreenSnap $s; Resolve-ScreenOverlap; Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty } $s
    [Windows.Controls.Grid]::SetColumn($res, 1); [void]$g.Children.Add($res)
    $hzs = @($modes | Where-Object { $_.W -eq $lw -and $_.H -eq $lh } | ForEach-Object { $_.Hz } | Sort-Object -Unique -Descending)
    $fq = New-PickBox @($hzs | ForEach-Object { @{ L = '{0} Hz{1}' -f $_, $(if ($_ -eq $hzs[0]) { '  (maximum)' } else { '' }); V = $_ } }) $s.Hz { param($V, $s) $s.Hz = [int]$V; Show-ScreenDetail; Update-ScreenDirty } $s
    [Windows.Controls.Grid]::SetRow($fq, 1); [Windows.Controls.Grid]::SetColumn($fq, 1); [void]$g.Children.Add($fq)
    $pc = [Windows.Controls.CheckBox]::new(); $pc.Style = $Window.FindResource('Toggle'); $pc.IsChecked = $s.Primary; $pc.IsEnabled = -not $s.Primary; $pc.HorizontalAlignment = 'Left'; $pc.Margin = New-Thickness 0 3 0 3; $pc.Tag = $s
    $pc.ToolTip = 'Barre des tâches, icônes du Bureau et nouvelles fenêtres sur cet écran.'
    $pc.Add_Click({ param($o, $e) foreach ($x in $ScreenUI.Cur) { $x.Primary = $x.Dev -eq $o.Tag.Dev }; Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty })
    [Windows.Controls.Grid]::SetRow($pc, 2); [Windows.Controls.Grid]::SetColumn($pc, 1); [void]$g.Children.Add($pc)
    [void]$d.Children.Add($g)
}
function Get-ScreenSpec($L) { @($L | ForEach-Object { '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}' -f $_.Dev, $_.W, $_.H, $_.Hz, $_.X, $_.Y, $(if ($_.Primary) { 1 } else { 0 }), [int]$_.O }) }
function Update-ScreenDirty {
    $dirty = ((Get-ScreenSpec $ScreenUI.Cur) -join ';') -ne ((Get-ScreenSpec $ScreenUI.Orig) -join ';')
    if ($ScreenUI.Apply) { $ScreenUI.Apply.IsEnabled = $dirty; $ScreenUI.Undo.IsEnabled = $dirty }
}
function Invoke-ScreenApply {
    $new = Get-ScreenSpec $ScreenUI.Cur; $old = Get-ScreenSpec $ScreenUI.Orig
    $rc = -1; try { $rc = [_OlivM.Ecrans]::Apply($new) } catch { Write-Ignored 'Écrans' $_ }
    if ($rc -ne 0 -and $rc -ne 1) {
        try { [void][_OlivM.Ecrans]::Apply($old) } catch { Write-Ignored 'Écrans' $_ }
        Write-UiLog "Écrans : disposition refusée par Windows (code $rc), ancienne disposition remise." 'ERROR'
        Show-Info "Windows a refusé ces réglages (code $rc) : ancienne disposition remise.`n`nMode non accepté par l'écran, câble ou adaptateur limité, ou pilote graphique." 'Error'
        Update-ScreenCard; return
    }
    if (Confirm-ScreenKeep) {
        Write-UiLog ('Écrans : disposition appliquée ({0}).' -f (($new | ForEach-Object { $p = $_ -split '\|'; '{0} {1}x{2} {3} Hz{4}' -f $p[0], $p[1], $p[2], $p[3], $(if ($p[6] -eq '1') { ' principal' } else { '' }) }) -join ' ; ')) 'OK'
        Add-SessionEvent 'Réglages' 'Écrans' 'disposition, résolution ou fréquence modifiée' 'ok'
        if ($rc -eq 1) { Show-Info 'Windows demande un redémarrage pour appliquer complètement ces réglages.' 'Warn' }
    } else {
        try { [void][_OlivM.Ecrans]::Apply($old) } catch { Write-Ignored 'Écrans' $_ }
        Write-UiLog 'Écrans : changements non confirmés, ancienne disposition remise.' 'WARN'
    }
    Update-ScreenCard
}
# « Conserver ces paramètres ? » 15 s, comme Windows : sans clic sur Conserver, retour à l'ancienne disposition
function Confirm-ScreenKeep {
    $w = [Windows.Window]::new(); $w.WindowStyle = 'None'; $w.ResizeMode = 'NoResize'; $w.SizeToContent = 'WidthAndHeight'; $w.Topmost = $true
    $w.WindowStartupLocation = 'CenterScreen'; $w.Resources.MergedDictionaries.Add($Window.Resources)
    $w.SetResourceReference([Windows.Window]::BackgroundProperty, 'PanelBrush'); $w.SetResourceReference([Windows.Window]::ForegroundProperty, 'FgBrush')
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Margin = New-Thickness 24 20 24 18; $w.Content = $sp
    $h = New-Text 'Conserver ces paramètres d''affichage ?'; $h.FontSize = 16; $h.FontWeight = [Windows.FontWeights]::SemiBold; [void]$sp.Children.Add($h)
    $t = New-Text '' 'Muted'; $t.Margin = New-Thickness 0 8 0 14; [void]$sp.Children.Add($t)
    $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; [void]$sp.Children.Add($bp)
    $k = New-Button 'Conserver'; $k.Style = $Window.FindResource('PrimaryBtn'); $k.Height = 30; $k.Padding = New-Thickness 14 0 14 0; $k.Add_Click({ param($o, $e) [Windows.Window]::GetWindow($o).DialogResult = $true })
    $r = New-Button 'Rétablir'; $r.Height = 30; $r.Padding = New-Thickness 14 0 14 0; $r.Margin = New-Thickness 8 0 0 0; $r.Add_Click({ param($o, $e) [Windows.Window]::GetWindow($o).DialogResult = $false })
    [void]$bp.Children.Add($k); [void]$bp.Children.Add($r)
    $st = @{ N = 15; T = $t; W = $w }
    $t.Text = "Retour aux anciens paramètres dans $($st.N) s."
    $tm = [Windows.Threading.DispatcherTimer]::new(); $tm.Interval = [TimeSpan]::FromSeconds(1); $tm.Tag = $st
    $tm.Add_Tick({ param($o, $e) $x = $o.Tag; $x.N--; $x.T.Text = "Retour aux anciens paramètres dans $($x.N) s."; if ($x.N -le 0) { $o.Stop(); try { $x.W.DialogResult = $false } catch { $x.W.Close() } } })
    $tm.Start()
    $ok = $false; try { $ok = [bool]$w.ShowDialog() } finally { $tm.Stop() }
    $ok
}

# numéro de chaque écran affiché en grand dans son coin haut gauche (comme « Identifier » de Windows), 3 s ; écran
# sélectionné dans la carte en bleu
function Show-ScreenIdentify {
    foreach ($w in @($ScreenUI.IdWins)) { try { $w.Close() } catch { $null = $_ } }
    $ScreenUI.IdWins = @()
    foreach ($s in @($ScreenUI.Orig)) {
        $w = [Windows.Window]::new(); $w.WindowStyle = 'None'; $w.ResizeMode = 'NoResize'; $w.ShowInTaskbar = $false; $w.Topmost = $true; $w.ShowActivated = $false
        $w.Width = 180; $w.Height = 180; $w.Left = -10000; $w.Top = -10000; $w.AllowsTransparency = $false
        $sel = $s.Dev -eq $ScreenUI.SelDev
        $w.Background = $(if ($sel) { New-Brush '#2563EB' } else { New-Brush '#202124' })
        $g = [Windows.Controls.Grid]::new(); $w.Content = $g
        $t = [Windows.Controls.TextBlock]::new(); $t.Text = "$($s.Num)"; $t.FontSize = 110; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.Foreground = [Windows.Media.Brushes]::White
        $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'; [void]$g.Children.Add($t)
        $w.Show()
        try { [_OlivM.Ecrans]::Place(([Windows.Interop.WindowInteropHelper]::new($w)).Handle, $s.X + 40, $s.Y + 40) } catch { Write-Ignored 'Identifier les écrans' $_ }
        $ScreenUI.IdWins += $w
    }
    $tm = [Windows.Threading.DispatcherTimer]::new(); $tm.Interval = [TimeSpan]::FromSeconds(3)
    $tm.Add_Tick({ param($o, $e) $o.Stop(); foreach ($w in @($ScreenUI.IdWins)) { try { $w.Close() } catch { $null = $_ } }; $ScreenUI.IdWins = @() })
    $tm.Start()
}

function Set-ScreenTopology([bool]$Clone) {
    $rc = -1; try { $rc = [_OlivM.Ecrans]::Topology($Clone) } catch { Write-Ignored 'Écrans' $_ }
    $w = $(if ($Clone) { 'dupliqués' } else { 'étendus' })
    if ($rc -ne 0) { Write-UiLog "Écrans $w : refusé par Windows (code $rc)." 'ERROR'; Show-Info "Windows a refusé ce mode (code $rc)." 'Error'; Update-ScreenCard; return }
    if (Confirm-ScreenKeep) { Write-UiLog "Écrans $w." 'OK'; Add-SessionEvent 'Réglages' 'Écrans' $w 'ok' }
    else { try { [void][_OlivM.Ecrans]::Topology(-not $Clone) } catch { Write-Ignored 'Écrans' $_ }; Write-UiLog 'Écrans : mode non confirmé, retour au précédent.' 'WARN' }
    Update-ScreenCard
}

function Show-ScreenMenu($S) {
    $cm = [Windows.Controls.ContextMenu]::new()
    $add = { param($Txt, $Act, [bool]$On = $true) $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $Txt; $mi.IsEnabled = $On; $mi.Tag = $Act; $mi.Add_Click({ param($m, $e) Invoke-ScreenAction $m.Tag }); [void]$cm.Items.Add($mi) }
    foreach ($o in @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev } | Sort-Object { $_.Num })) {
        $a = @($S, $o | Sort-Object { $_.Num })
        & $add ('Dupliquer le Bureau sur {0} et {1}' -f $a[0].Num, $a[1].Num) @{ K = 'Clone'; A = $S; B = $o }
    }
    # écran dupliqué ou déconnecté sur le poste (écrans branchés plus nombreux que ceux du bureau) : retour en étendu
    $act = 0; try { $act = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams -ErrorAction Stop).Count } catch { $act = 0 }
    & $add 'Étendre le Bureau à cet affichage' @{ K = 'Extend' } ($act -gt @($ScreenUI.Cur).Count)
    & $add 'Déconnecter cet affichage' @{ K = 'Detach'; A = $S } (@($ScreenUI.Cur).Count -gt 1 -and -not $S.Primary)
    if ($S.Primary -and @($ScreenUI.Cur).Count -gt 1) { $cm.Items[$cm.Items.Count - 1].ToolTip = 'Écran principal : en choisir un autre comme principal avant de le déconnecter.' }
    $cm.IsOpen = $true
}
# action appliquée tout de suite, confirmation 15 s ; sans confirmation : bureau étendu remis puis ancienne disposition
function Invoke-ScreenAction($A) {
    $old = Get-ScreenSpec $ScreenUI.Orig
    $rc = -1; $what = ''
    try {
        switch ($A.K) {
            'Clone'  { $what = 'écrans {0} et {1} dupliqués' -f $A.A.Num, $A.B.Num; $rc = [_OlivM.Ecrans]::CloneWith($A.A.Dev, $A.B.Dev) }
            'Extend' { $what = 'bureau étendu à tous les écrans'; $rc = [_OlivM.Ecrans]::Topology($false) }
            'Detach' { $what = 'écran {0} déconnecté' -f $A.A.Num; $rc = [_OlivM.Ecrans]::Detach($A.A.Dev) }
        }
    } catch { Write-Ignored 'Écrans' $_ }
    if ($rc -ne 0) {
        $why = $(switch ($rc) { -201 { 'les deux écrans sont branchés sur des cartes graphiques différentes (Windows ne duplique qu''entre écrans d''une même carte)' } -200 { 'écran introuvable' } default { "code $rc" } })
        Write-UiLog "Écrans : $what refusé par Windows ($why)." 'ERROR'; Show-Info "Windows a refusé : $why." 'Error'; Update-ScreenCard; return
    }
    if (Confirm-ScreenKeep) { Write-UiLog "Écrans : $what." 'OK'; Add-SessionEvent 'Réglages' 'Écrans' $what 'ok' }
    else {
        try { [void][_OlivM.Ecrans]::Topology($false); Start-Sleep -Milliseconds 800; [void][_OlivM.Ecrans]::Apply($old) } catch { Write-Ignored 'Écrans' $_ }
        Write-UiLog "Écrans : $what non confirmé, ancienne disposition remise." 'WARN'
    }
    Update-ScreenCard
}

function Set-ScreenBrightness($T, [int]$V) {
    $ok = $false
    try {
        if ($T.Int) { Invoke-CimMethod -Namespace root\wmi -ClassName WmiMonitorBrightnessMethods -MethodName WmiSetBrightness -Arguments @{ Timeout = [uint32]1; Brightness = [byte]$V } -ErrorAction Stop | Out-Null; $ok = $true }
        else { $ok = [_OlivM.Ecrans]::SetBrightness($T.S.Dev, $V) }
    } catch { Write-Ignored 'Luminosité' $_ }
    if ($ok) { if ($ScreenUI.Bright[$T.S.Dev]) { $ScreenUI.Bright[$T.S.Dev].V = $V }; Write-UiLog ('Écran {0} : luminosité {1} %.' -f $T.S.Num, $V) 'OK' } else { Write-UiLog "Écran $($T.S.Num) : luminosité refusée par l'écran." 'WARN' }
}

function Get-ScreenInfo($S) {
    if (-not $ScreenUI.Info) { $ScreenUI.Info = @{} }
    $i = $ScreenUI.Info[$S.Dev]; if ($i) { return $i }
    $i = @{ Modes = @(); Si = ''; Hi = '' }
    try { $i.Modes = @([_OlivM.Ecrans]::Modes($S.Dev) | ForEach-Object { $p = $_ -split '\|'; @{ W = [int]$p[0]; H = [int]$p[1]; Hz = [int]$p[2] } }) } catch { Write-Ignored 'Modes de l''écran' $_ }
    try { $i.Si = [_OlivM.Ecrans]::ScaleInfo($S.Dev) } catch { Write-Ignored 'Mise à l''échelle' $_ }
    try { $i.Hi = [_OlivM.Ecrans]::HdrInfo($S.Dev) } catch { Write-Ignored 'HDR' $_ }
    $ScreenUI.Info[$S.Dev] = $i; $i
}
$ScrBrightScript = @'
$r = @{}
foreach ($s in @($Sync.ScrBrightReq)) {
    try { $bi = [_OlivM.Ecrans]::Brightness($s.Dev); if ($bi) { $q = $bi -split '\|'; $r[$s.Dev] = @{ V = [int][math]::Round(100 * ([int]$q[1] - [int]$q[0]) / [math]::Max(1, [int]$q[2] - [int]$q[0])); Int = $false } } } catch { $null = $_ }
    if (-not $r.ContainsKey($s.Dev) -and $s.Primary) { try { $w = Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1; if ($w) { $r[$s.Dev] = @{ V = [int]$w.CurrentBrightness; Int = $true } } } catch { $null = $_ } }
}
$Sync.ScrBright = $r
'@
function Start-ScreenBrightRead {
    if ($BgJobs.ContainsKey('ScrBright')) { return }
    $Sync.ScrBrightReq = @($ScreenUI.Cur | ForEach-Object { @{ Dev = $_.Dev; Primary = $_.Primary } })
    Start-BgJob 'ScrBright' $ScrBrightScript
}
$BgJobDone['ScrBright'] = { $ScreenUI.Bright = $(if ($Sync.ScrBright) { $Sync.ScrBright } else { @{} }); if ($ScreenUI.Detail) { Show-ScreenDetail } }
