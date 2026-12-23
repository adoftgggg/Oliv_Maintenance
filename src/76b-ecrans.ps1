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
    $Ui.HwWide.Child = $c.Card
    Update-ScreenCard
}
# nom lu par WMI (WmiMonitorID) gardé pour la session par identifiant d'écran (un nom ne change pas) : requête faite au
# plus une fois par lecture des écrans, et seulement pour un écran encore inconnu (avant : refaite à chaque Actualiser /
# Appliquer, et pour chaque écran quand elle ne renvoyait rien)
function Get-ScreenName([string]$Mid, [string]$Fallback) {
    $fb = $(if ($Fallback) { $Fallback } else { 'Écran' })
    if (-not $ScreenUI.Names) { $ScreenUI.Names = @{} }
    $k = ($Mid -replace '^\\\\\?\\', '' -replace '#\{.*$', '') -replace '#', '\'
    if ($k -and $ScreenUI.Names.ContainsKey($k)) { return $(if ($ScreenUI.Names[$k]) { $ScreenUI.Names[$k] } else { $fb }) }
    try {
        if (-not $ScreenUI.WmiRead) { $ScreenUI.WmiRead = $true; $ScreenUI.Wmi = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop) }
        $n = ''
        foreach ($m in @($ScreenUI.Wmi)) {
            if ($k -and "$($m.InstanceName)" -like "$k*") {
                $n = (-join @($m.UserFriendlyName | Where-Object { $_ } | ForEach-Object { [char]$_ })).Trim()
                if ($n) { break }
            }
        }
        if ($k) { $ScreenUI.Names[$k] = $n }
        if ($n) { return $n }
    } catch { Write-Ignored 'Nom des écrans' $_ }
    $fb
}
# lecture des écrans actifs : état d'origine (Orig) et état modifié à l'écran (Cur), numérotés de gauche à droite
function Read-ScreenState {
    # requête WMI permise de nouveau (pour un écran pas encore nommé seulement, Get-ScreenName)
    $ScreenUI.WmiRead = $false
    $l = @()
    foreach ($ln in @([_OlivM.Ecrans]::List())) {
        $p = $ln -split '\|'
        $l += @{ Dev = $p[0]; Mon = $p[2]; Gpu = $p[1]; Name = (Get-ScreenName $p[2] $p[3]); W = [int]$p[4]; H = [int]$p[5]; Hz = [int]$p[6]; Scale = [int]$p[8]; Primary = $p[9] -eq '1'; X = [int]$p[10]; Y = [int]$p[11]; O = $(if ($p.Count -gt 12) { [int]$p[12] } else { 0 }) }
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
            $tb = New-Button $o[1]; $tb.Padding = New-Thickness 14 0 14 0; $tb.Margin = New-Thickness 0 0 6 0; $tb.Tag = @{ Clone = $o[0]; Cur = $o[0] -eq $clone }
            if ($o[0] -eq $clone) { $tb.Style = $Window.FindResource('PrimaryBtn'); $tb.ToolTip = 'Mode actuel' }
            # mode déjà en place : rien d'appliqué (avant : appliqué, puis « retour » au mode opposé sans confirmation)
            $tb.Add_Click({ param($b, $e) if ($b.Tag.Cur) { Show-Toast ('Écrans : mode « {0} » déjà en place.' -f $b.Content) } else { Set-ScreenTopology ([bool]$b.Tag.Clone) } })
            [void]$tp.Children.Add($tb)
        }
        [void]$b.Children.Add($tp)
    }
    # 2.0 b12 : disposition à gauche, réglages de l'écran choisi à droite (l'un sous l'autre sous 720 px)
    $split = [Windows.Controls.Grid]::new()
    foreach ($w in 1, 24, 1) { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq 24) { [Windows.GridLength]::new(24) } else { [Windows.GridLength]::new(1, 'Star') }); [void]$split.ColumnDefinitions.Add($cd) }
    foreach ($i in 0, 1) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$split.RowDefinitions.Add($rd) }
    $lp = [Windows.Controls.StackPanel]::new(); $rp = [Windows.Controls.StackPanel]::new()
    [void]$split.Children.Add($lp); [void]$split.Children.Add($rp)
    $split.Add_SizeChanged({ param($s, $e) Set-ScreenSplit $s ($e.NewSize.Width -lt 720) })
    Set-ScreenSplit $split $false
    [void]$b.Children.Add($split); $b = $lp
    # zone de disposition
    # 2.0 : un seul écran, rien à disposer : zone basse (130 px au lieu de 220) et consigne sans glisser-déposer
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.Height = $(if (@($ScreenUI.Cur).Count -gt 1) { 220 } else { 170 }); $bd.Margin = New-Thickness 0 2 0 8; $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $cv = [Windows.Controls.Canvas]::new(); $cv.ClipToBounds = $true; $bd.Child = $cv; $ScreenUI.Canvas = $cv
    $cv.Add_SizeChanged({ Show-ScreenLayout })
    [void]$b.Children.Add($bd)
    $hint = New-Text $(if (@($ScreenUI.Cur).Count -gt 1) { 'Glisser un écran pour changer sa place, cliquer dessus pour le régler, clic droit pour dupliquer ou déconnecter.' } else { 'Un seul écran branché : ses réglages sont à côté (en dessous si la fenêtre est étroite).' }) 'Muted'; $hint.Margin = New-Thickness 2 0 0 8
    [void]$b.Children.Add($hint)
    # réglages de l'écran sélectionné (colonne de droite)
    $b = $rp
    $ScreenUI.Detail = [Windows.Controls.StackPanel]::new(); [void]$b.Children.Add($ScreenUI.Detail)
    $bar = [Windows.Controls.StackPanel]::new(); $bar.Orientation = 'Horizontal'; $bar.Margin = New-Thickness 0 10 0 0
    $ScreenUI.Apply = New-Button 'Appliquer'; $ScreenUI.Apply.Style = $Window.FindResource('PrimaryBtn'); $ScreenUI.Apply.Padding = New-Thickness 14 0 14 0
    $ScreenUI.Apply.Add_Click({ Invoke-ScreenApply }); [void]$bar.Children.Add($ScreenUI.Apply)
    $idb = New-Button 'Identifier'; $idb.Padding = New-Thickness 12 0 12 0; $idb.Margin = New-Thickness 0 0 6 0
    $idb.ToolTip = 'Affiche le numéro de chaque écran en grand sur l''écran lui-même, 3 secondes.'
    $idb.Add_Click({ Show-ScreenIdentify }); $ScreenUI.Apply.Margin = New-Thickness 0 0 0 0; [void]$bar.Children.Insert(0, $idb)
    $ScreenUI.Undo = New-Button 'Annuler les changements'; $ScreenUI.Undo.Padding = New-Thickness 12 0 12 0; $ScreenUI.Undo.Margin = New-Thickness 6 0 0 0
    $ScreenUI.Undo.Add_Click({ Update-ScreenCard }); [void]$bar.Children.Add($ScreenUI.Undo)
    [void]$b.Children.Add($bar)
    # éclairage nocturne : fenêtre de l'application (76d-eclairage-nocturne.ps1)
    $nl = [Windows.Controls.StackPanel]::new(); $nl.Orientation = 'Horizontal'; $nl.Margin = New-Thickness 0 12 0 0
    $nt = New-Text 'Éclairage nocturne (activation, intensité, horaires)' 'Muted'; $nt.VerticalAlignment = 'Center'; $nt.Margin = New-Thickness 0 0 12 0; [void]$nl.Children.Add($nt)
    $nb = New-Button 'Régler l''éclairage'; $nb.Padding = New-Thickness 12 0 12 0; $nb.ToolTip = 'Activation, intensité et horaires de l''éclairage nocturne'
    $nb.Add_Click({ Show-NightLightWindow }); [void]$nl.Children.Add($nb)
    [void]$b.Children.Add($nl)
    Show-ScreenLayout; Show-ScreenDetail; Update-ScreenDirty
    Start-ScreenBrightRead
}
# Écrans : 2 colonnes (disposition | réglages) ou l'une sous l'autre
function Set-ScreenSplit($G, [bool]$Stack) {
    if ($G.Tag -eq $Stack) { return }; $G.Tag = $Stack
    $G.ColumnDefinitions[1].Width = [Windows.GridLength]::new($(if ($Stack) { 0 } else { 24 }))
    $G.ColumnDefinitions[2].Width = $(if ($Stack) { [Windows.GridLength]::new(0) } else { [Windows.GridLength]::new(1, 'Star') })
    $r = $G.Children[1]
    [Windows.Controls.Grid]::SetColumn($r, $(if ($Stack) { 0 } else { 2 })); [Windows.Controls.Grid]::SetRow($r, $(if ($Stack) { 1 } else { 0 }))
    $r.Margin = New-Thickness 0 $(if ($Stack) { 8 } else { 0 }) 0 0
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
        if ($sel) { $n.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OnAccentBrush') }
        [void]$sp.Children.Add($n)
        if ($s.Primary) { $pt = New-Text 'principal' $(if ($sel) { '' } else { 'Muted' }); $pt.FontSize = 11; $pt.HorizontalAlignment = 'Center'; if ($sel) { $pt.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OnAccentBrush') }; [void]$sp.Children.Add($pt) }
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
            $k = $ScreenUI.K; $S = $d.S
            # 2.0 b13 : aimant : bord ou milieu aligné sur celui d'un autre écran à moins de 10 px affichés, repère tracé
            $fx = ($d.L0 + $dx - 2 - $ScreenUI.OX) / $k; $fy = ($d.T0 + $dy - 2 - $ScreenUI.OY) / $k
            $m = Get-ScreenMagnet $fx $fy $S.W $S.H @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev }) (10 / $k)
            [Windows.Controls.Canvas]::SetLeft($o, $ScreenUI.OX + $m.X * $k + 2); [Windows.Controls.Canvas]::SetTop($o, $ScreenUI.OY + $m.Y * $k + 2)
            Show-ScreenGuide $m
            $cx = ([Windows.Controls.Canvas]::GetLeft($o) - 2 - $ScreenUI.OX) / $k + $S.W / 2; $cy = ([Windows.Controls.Canvas]::GetTop($o) - 2 - $ScreenUI.OY) / $k + $S.H / 2
            foreach ($x in @($ScreenUI.Cur | Where-Object { $_.Dev -ne $S.Dev })) {
                if ($cx -ge $x.X -and $cx -lt $x.X + $x.W -and $cy -ge $x.Y -and $cy -lt $x.Y + $x.H) {
                    # échange des places en largeur seulement : chaque écran garde sa hauteur (décalage vertical voulu)
                    $old = $x.X; $x.X = $d.Slot[0]; $d.Slot = @($old, $S.Y); $d.Swapped = $true
                    $S.X = $d.Slot[0]; Compress-ScreenRow; $d.Slot = @($S.X, $S.Y)
                    Move-ScreenRect $S.Dev
                    break
                }
            } })
        $r.Add_MouseLeftButtonUp({ param($o, $e)
            $d = $ScreenUI.Drag; $ScreenUI.Drag = $null; $o.ReleaseMouseCapture(); if (-not $d) { return }
            Show-ScreenGuide $null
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
# aimant (2.0 b13) : sur chaque axe, bord gauche / milieu / bord droit de l'écran déplacé comparés aux bords et au milieu
# des autres écrans ; le plus proche à moins de $T (pixels du bureau) l'emporte. Renvoie X, Y et la ligne d'alignement
# (GX, GY : coordonnée du repère, $null si rien n'est aligné sur cet axe).
function Get-ScreenMagnet([double]$X, [double]$Y, [double]$W, [double]$H, $Others, [double]$T) {
    $r = @{ X = $X; Y = $Y; GX = $null; GY = $null }
    foreach ($ax in 'X', 'Y') {
        $p = $(if ($ax -eq 'X') { $X } else { $Y }); $sz = $(if ($ax -eq 'X') { $W } else { $H }); $best = $T + 1
        foreach ($o in @($Others)) {
            $op = [double]$(if ($ax -eq 'X') { $o.X } else { $o.Y }); $os = [double]$(if ($ax -eq 'X') { $o.W } else { $o.H })
            foreach ($tg in @($op, ($op + $os / 2), ($op + $os))) {
                foreach ($off in @(0, ($sz / 2), $sz)) {
                    $dd = [math]::Abs(($p + $off) - $tg)
                    if ($dd -le $T -and $dd -lt $best) { $best = $dd; $r[$ax] = $tg - $off; $r["G$ax"] = $tg }
                }
            }
        }
    }
    $r
}
# repères d'alignement de l'aimant : une ligne verticale et une horizontale sur la zone, masquées sans alignement
function Show-ScreenGuide($M) {
    $cv = $ScreenUI.Canvas; if (-not $cv) { return }
    if (-not $ScreenUI.Guide -or -not $cv.Children.Contains($ScreenUI.Guide.V)) {
        $ScreenUI.Guide = @{}
        foreach ($n in 'V', 'H') {
            $ln = [Windows.Shapes.Rectangle]::new(); $ln.IsHitTestVisible = $false; $ln.Visibility = 'Collapsed'; $ln.SetResourceReference([Windows.Shapes.Shape]::FillProperty, 'HeadBrush')
            if ($n -eq 'V') { $ln.Width = 1.5; $ln.Height = $cv.ActualHeight } else { $ln.Height = 1.5; $ln.Width = $cv.ActualWidth }
            [Windows.Controls.Panel]::SetZIndex($ln, 20); [void]$cv.Children.Add($ln); $ScreenUI.Guide[$n] = $ln
        }
    }
    $g = $ScreenUI.Guide; $k = $ScreenUI.K
    if ($M -and $null -ne $M.GX) { [Windows.Controls.Canvas]::SetLeft($g.V, $ScreenUI.OX + $M.GX * $k); [Windows.Controls.Canvas]::SetTop($g.V, 0); $g.V.Visibility = 'Visible' } else { $g.V.Visibility = 'Collapsed' }
    if ($M -and $null -ne $M.GY) { [Windows.Controls.Canvas]::SetTop($g.H, $ScreenUI.OY + $M.GY * $k); [Windows.Controls.Canvas]::SetLeft($g.H, 0); $g.H.Visibility = 'Visible' } else { $g.H.Visibility = 'Collapsed' }
}
# écrans tous sur une même rangée (chacun partage une bande verticale avec les autres) : remis côte à côte dans l'ordre
# de gauche à droite, sans trou ni chevauchement, à partir du plus à gauche
function Compress-ScreenRow {
    $l = @($ScreenUI.Cur | Sort-Object { $_.X })
    if ($l.Count -lt 2) { return }
    foreach ($a in $l) { foreach ($b in $l) { if ($a.Y -ge $b.Y + $b.H -or $b.Y -ge $a.Y + $a.H) { return } } }
    $x = $l[0].X; foreach ($a in $l) { $a.X = $x; $x += $a.W }
}
# rectangles des autres écrans glissés vers leur nouvelle place (150 ms), sans redessiner la zone
function Move-ScreenRect([string]$Skip) {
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
        $yy = [int][math]::Max($o.Y - $S.H + 1, [math]::Min($o.Y + $o.H - 1, $y0)); if ([math]::Abs($yy - $o.Y) -lt $S.H * 0.05) { $yy = $o.Y } elseif ([math]::Abs(($yy + $S.H) - ($o.Y + $o.H)) -lt $S.H * 0.05) { $yy = $o.Y + $o.H - $S.H }
        $xx = [int][math]::Max($o.X - $S.W + 1, [math]::Min($o.X + $o.W - 1, $x0)); if ([math]::Abs($xx - $o.X) -lt $S.W * 0.05) { $xx = $o.X } elseif ([math]::Abs(($xx + $S.W) - ($o.X + $o.W)) -lt $S.W * 0.05) { $xx = $o.X + $o.W - $S.W }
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
        $ht = New-Toggle ([bool]($hi.EndsWith('|1'))); $ht.HorizontalAlignment = 'Left'; $ht.Margin = New-Thickness 0 3 0 3; $ht.Tag = $s
        $ht.ToolTip = 'Couleurs et luminosité étendues (jeux, vidéos HDR). Peut ternir le Bureau sur un écran peu lumineux.'
        $ht.Add_Click({ param($o, $e) $rc = -1; try { $rc = [_OlivM.Ecrans]::SetHdr($o.Tag.Dev, [bool]$o.IsChecked) } catch { Write-Ignored 'HDR' $_ }
            if ($rc -eq 0) { Write-UiLog ('Écran {0} : HDR {1}.' -f $o.Tag.Num, $(if ($o.IsChecked) { 'activé' } else { 'désactivé' })) 'OK' } else { Write-UiLog "Écran $($o.Tag.Num) : HDR refusé (code $rc)." 'ERROR'; Show-Info "Windows a refusé de changer le HDR (code $rc)." 'Error' }
            # état relu (avant : fiche en cache redessinée, interrupteur revenu à l'ancien état) ; Windows applique le HDR
            # avec un léger retard : nouvelle lecture 800 ms après
            $dev = $o.Tag.Dev
            if ($ScreenUI.Info.ContainsKey($dev)) { $ScreenUI.Info.Remove($dev) }
            Show-ScreenDetail
            $ht2 = [Windows.Threading.DispatcherTimer]::new(); $ht2.Interval = [TimeSpan]::FromMilliseconds(800); $ht2.Tag = $dev
            $ht2.Add_Tick({ param($s, $e) $s.Stop(); try { if ($ScreenUI.Info.ContainsKey($s.Tag)) { $ScreenUI.Info.Remove($s.Tag) }; Show-ScreenDetail } catch { Write-Ignored 'HDR (état relu)' $_ } })
            $ht2.Start() })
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
        # 2.0 b21 : appliquée en suivant le curseur (souris, clavier, clic sur la piste), 300 ms après le dernier mouvement
        # (DDC/CI lent : pas une commande par cran) ; valeur en % à côté, confirmation à l'application (avant : au relâchement
        # seulement, sans retour)
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
        $pc = New-Text ('{0} %' -f [int]$br); $pc.VerticalAlignment = 'Center'; $pc.Margin = New-Thickness 12 0 0 0; $pc.MinWidth = 44
        $tm = [Windows.Threading.DispatcherTimer]::new(); $tm.Interval = [TimeSpan]::FromMilliseconds(300)
        $sl.Tag.Pc = $pc; $sl.Tag.Tm = $tm; $tm.Tag = $sl
        $tm.Add_Tick({ param($s, $e) $s.Stop(); $o = $s.Tag; Set-ScreenBrightness $o.Tag ([int]$o.Value) })
        $sl.Add_ValueChanged({ param($o, $e) $o.Tag.Pc.Text = '{0} %' -f [int]$o.Value; if ($o.IsLoaded) { $o.Tag.Tm.Stop(); $o.Tag.Tm.Start() } })
        [void]$sp.Children.Add($sl); [void]$sp.Children.Add($pc)
        [Windows.Controls.Grid]::SetRow($sp, 6); [Windows.Controls.Grid]::SetColumn($sp, 1); [void]$g.Children.Add($sp)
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
    $pc = New-Toggle ([bool]($s.Primary)); $pc.IsEnabled = -not $s.Primary; $pc.HorizontalAlignment = 'Left'; $pc.Margin = New-Thickness 0 3 0 3; $pc.Tag = $s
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
    $k = New-Button 'Conserver'; $k.Style = $Window.FindResource('PrimaryBtn'); $k.Padding = New-Thickness 14 0 14 0; $k.Add_Click({ param($o, $e) [Windows.Window]::GetWindow($o).DialogResult = $true })
    $r = New-Button 'Rétablir'; $r.Padding = New-Thickness 14 0 14 0; $r.Margin = New-Thickness 8 0 0 0; $r.IsCancel = $true; $r.Add_Click({ param($o, $e) [Windows.Window]::GetWindow($o).DialogResult = $false })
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

# instantané de la configuration des écrans (chemins et modes) pris avant un changement ; $null si illisible
function Get-ScreenSnapshot { $s = $null; try { $s = [_OlivM.Ecrans]::Save() } catch { Write-Ignored 'Écrans : instantané' $_ }; , $s }
# changement non confirmé : configuration d'avant remise telle quelle ; à défaut (instantané illisible ou refusé), $Fallback
function Restore-ScreenSnapshot($Snap, [scriptblock]$Fallback) {
    $rc = -1; if ($null -ne $Snap) { try { $rc = [_OlivM.Ecrans]::Restore($Snap) } catch { Write-Ignored 'Écrans : instantané' $_ } }
    if ($rc -ne 0) { try { & $Fallback } catch { Write-Ignored 'Écrans' $_ } }
}
function Set-ScreenTopology([bool]$Clone) {
    $snap = Get-ScreenSnapshot
    $rc = -1; try { $rc = [_OlivM.Ecrans]::Topology($Clone) } catch { Write-Ignored 'Écrans' $_ }
    $w = $(if ($Clone) { 'dupliqués' } else { 'étendus' })
    if ($rc -ne 0) { Write-UiLog "Écrans $w : refusé par Windows (code $rc)." 'ERROR'; Show-Info "Windows a refusé ce mode (code $rc)." 'Error'; Update-ScreenCard; return }
    if (Confirm-ScreenKeep) { Write-UiLog "Écrans $w." 'OK'; Add-SessionEvent 'Réglages' 'Écrans' $w 'ok' }
    else { Restore-ScreenSnapshot $snap { [void][_OlivM.Ecrans]::Topology(-not $Clone) }; Write-UiLog 'Écrans : mode non confirmé, retour au précédent.' 'WARN' }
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
# action appliquée tout de suite, confirmation 15 s ; sans confirmation : configuration d'avant remise (instantané), à
# défaut bureau étendu puis ancienne disposition
function Invoke-ScreenAction($A) {
    $old = Get-ScreenSpec $ScreenUI.Orig; $snap = Get-ScreenSnapshot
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
        Restore-ScreenSnapshot $snap { [void][_OlivM.Ecrans]::Topology($false); Start-Sleep -Milliseconds 800; [void][_OlivM.Ecrans]::Apply($old) }
        Write-UiLog "Écrans : $what non confirmé, ancienne disposition remise." 'WARN'
    }
    Update-ScreenCard
}

function Set-ScreenBrightness($T, [int]$V) {
    $ok = $false
    try {
        # écran intégré : méthode de l'instance de l'écran (2.0 b21 ; avant : appelée sur la classe, refusée par Windows
        # « Paramètre(s) de méthode non valide » : la luminosité d'un portable ne changeait jamais)
        if ($T.Int) {
            # celui dont la luminosité a été lue (Inst), pas tous ceux que WMI connaît
            $inst = "$($ScreenUI.Bright[$T.S.Dev].Inst)"
            $m = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightnessMethods -ErrorAction Stop | Where-Object { "$($_.InstanceName)" -eq $inst })
            foreach ($x in $m) { Invoke-CimMethod -InputObject $x -MethodName WmiSetBrightness -Arguments @{ Timeout = [uint32]1; Brightness = [byte]$V } -ErrorAction Stop | Out-Null; $ok = $true }
        }
        else { $ok = [_OlivM.Ecrans]::SetBrightness($T.S.Dev, $V) }
    } catch { Write-Ignored 'Luminosité' $_ }
    if ($ok) { if ($ScreenUI.Bright[$T.S.Dev]) { $ScreenUI.Bright[$T.S.Dev].V = $V }; Write-UiLog ('Écran {0} : luminosité {1} %.' -f $T.S.Num, $V) 'OK'; Show-Toast ('Luminosité : {0} %' -f $V) } else { Show-Toast 'Luminosité refusée par l''écran' $false; Write-UiLog "Écran $($T.S.Num) : luminosité refusée par l'écran." 'WARN' }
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
# écran désigné de la même façon par Windows (\\?\DISPLAY#MODELE#instance#{classe}) et par WMI (DISPLAY\MODELE\instance_0)
function Get-MonitorKey([string]$Id) {
    if ($Id -match '^\\\\[?.]\\DISPLAY#([^#]+)#([^#]+)') { return "$($Matches[1])\$($Matches[2])".ToUpperInvariant() }
    if ($Id -match '^DISPLAY\\([^\\]+)\\(.+?)(_\d+)?$') { return "$($Matches[1])\$($Matches[2])".ToUpperInvariant() }
    ''
}
# luminosité WMI de cet écran ; écran non reconnu : acceptée seulement s'il n'y a qu'un écran et qu'une luminosité
function Select-MonitorBrightness($All, [string]$Mon, [int]$Screens) {
    $k = Get-MonitorKey $Mon
    $m = @($All | Where-Object { $k -and (Get-MonitorKey "$($_.InstanceName)") -eq $k })
    if (-not $m.Count -and $Screens -eq 1 -and @($All).Count -eq 1) { $m = @($All) }
    $m[0]
}
$wm = @(); try { $wm = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBrightness -ErrorAction Stop | Where-Object { $_.Active -ne $false }) } catch { $wm = @() }
$r = @{}
foreach ($s in @($Sync.ScrBrightReq)) {
    try { $bi = [_OlivM.Ecrans]::Brightness($s.Dev); if ($bi) { $q = $bi -split '\|'; $r[$s.Dev] = @{ V = [int][math]::Round(100 * ([int]$q[1] - [int]$q[0]) / [math]::Max(1, [int]$q[2] - [int]$q[0])); Int = $false } } } catch { $null = $_ }
    # écran intégré : rattaché par son identifiant (avant : à l'écran principal, donc à l'écran externe d'un portable ancré)
    if (-not $r.ContainsKey($s.Dev)) { $w = Select-MonitorBrightness $wm $s.Mon @($Sync.ScrBrightReq).Count; if ($w) { $r[$s.Dev] = @{ V = [int]$w.CurrentBrightness; Int = $true; Inst = "$($w.InstanceName)" } } }
}
$Sync.ScrBright = $r
'@
function Start-ScreenBrightRead {
    if ($BgJobs.ContainsKey('ScrBright')) { return }
    $Sync.ScrBrightReq = @($ScreenUI.Cur | ForEach-Object { @{ Dev = $_.Dev; Mon = $_.Mon } })
    Start-BgJob 'ScrBright' $ScrBrightScript
}
$BgJobDone['ScrBright'] = { $ScreenUI.Bright = $(if ($Sync.ScrBright) { $Sync.ScrBright } else { @{} }); if ($ScreenUI.Detail) { Show-ScreenDetail } }
