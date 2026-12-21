# ---------- Onglet Périphériques, carte Tests : manettes, micro, webcam, clavier (fenêtres de l'application)
$TestUI = @{}
function New-TestCard {
    $c = New-Card 'Tester un périphérique' 'Vérifier qu''un appareil marche, avant d''appeler le support' ([string][char]0xE9D5)
    # 2.0 b12 : une tuile par test (icône au-dessus du nom), 4 par ligne, 2 dans une colonne étroite
    $wp = [Windows.Controls.Primitives.UniformGrid]::new(); $wp.Columns = 4; $wp.Margin = New-Thickness 18 0 10 12; [void]$c.Body.Children.Add($wp)
    $wp.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 360) { 2 } else { 4 }); if ($s.Columns -ne $n) { $s.Columns = $n } })
    foreach ($t in @(@('Manettes', 0xE7FC, { Show-PadTest }, 'Schéma de la manette branchée (Xbox, PlayStation, Switch Pro ou autre) : boutons, sticks et gâchettes en direct, à leur place'),
                     @('Micro', 0xE720, { Show-MicTest }, 'Niveau du micro en direct'),
                     @('Webcam', 0xE714, { Show-CamTest }, 'Caméras détectées, autorisation, applications qui l''ont utilisée, aperçu'),
                     @('Clavier', 0xE765, { Show-KeyTest }, 'Touches appuyées sur un clavier AZERTY affiché'))) {
        $b = New-Button ''; $b.Height = 76; $b.Padding = New-Thickness 8 0 8 0; $b.Margin = New-Thickness 0 0 8 8; $b.ToolTip = $t[3]; $b.HorizontalAlignment = 'Stretch'
        $sp = [Windows.Controls.StackPanel]::new()
        $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char]$t[1]; $ic.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ic.FontSize = 22; $ic.Margin = New-Thickness 0 0 0 6; $ic.HorizontalAlignment = 'Center'
        $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'HeadBrush')
        $tx = [Windows.Controls.TextBlock]::new(); $tx.Text = $t[0]; $tx.HorizontalAlignment = 'Center'
        [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tx); $b.Content = $sp; $b.Tag = $t[2]
        $b.Add_Click({ param($s, $e) try { & $s.Tag } catch { Write-UiLog "Test : $($_.Exception.Message)" 'ERROR'; Show-Info "Test impossible : $($_.Exception.Message)" 'Error' } })
        [void]$wp.Children.Add($b)
    }
    # colonne de droite, sous Souris et Clavier
    [void]$Ui.HwRight.Children.Add($c.Card)
}
# périphérique absent : même message pour tous les tests (manette, micro, webcam), fenêtre de test non ouverte
function Show-NoDevice([string]$Text) { Write-UiLog ($Text -replace '\.$', '') 'INFO'; Show-Info $Text 'Info' }
# fenêtre de test : titre, corps, fermeture qui arrête le minuteur et appelle OnClose
$TestDesc = @{
    'Test des manettes' = 'Chaque bouton, gâchette et stick s''allume à sa place quand on l''actionne, encadré en vert une fois testé.'
    'Test du micro'     = 'Niveau du son capté en direct : parler ou taper près du micro.'
    'Test de la webcam' = 'Image de la caméra en direct, sans rien enregistrer.'
    'Test du clavier'   = 'Chaque touche appuyée s''allume, puis reste en vert une fois testée.'
}
function New-TestWindow([string]$Title, [int]$Width, [scriptblock]$OnClose) {
    $w = [Windows.Window]::new(); $w.Title = "Oliv_Maintenance - $Title"; $w.Width = $Width; $w.SizeToContent = 'Height'; $w.ResizeMode = 'NoResize'
    $w.Resources.MergedDictionaries.Add($Window.Resources); $w.SetResourceReference([Windows.Window]::BackgroundProperty, 'BgBrush'); $w.SetResourceReference([Windows.Window]::ForegroundProperty, 'FgBrush')
    $w.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI'); $w.FontSize = 13; if ($AppIcon) { $w.Icon = $AppIcon }
    # 2.0 b21 : en-tête comme les pages (titre, rôle) au-dessus du contenu du test
    $root = [Windows.Controls.StackPanel]::new(); $root.Margin = New-Thickness 18 14 18 18; $w.Content = $root
    [void]$root.Children.Add((New-WinHeader $Title $TestDesc[$Title]))
    $sp = [Windows.Controls.StackPanel]::new(); [void]$root.Children.Add($sp)
    Set-ChildWindow $w ''
    $tm = [Windows.Threading.DispatcherTimer]::new(); $w.Tag = @{ Timer = $tm; OnClose = $OnClose }
    $w.Add_Closed({ param($s) $s.Tag.Timer.Stop(); if ($s.Tag.OnClose) { try { & $s.Tag.OnClose } catch { Write-Ignored 'Test' $_ } } })
    @{ W = $w; Body = $sp; Timer = $tm }
}
function New-TestBar([double]$W, [double]$H) {
    $bg = [Windows.Controls.Border]::new(); $bg.Width = $W; $bg.Height = $H; $bg.CornerRadius = [Windows.CornerRadius]::new($H / 2); $bg.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
    $f = [Windows.Controls.Border]::new(); $f.CornerRadius = $bg.CornerRadius; $f.HorizontalAlignment = 'Left'; $f.Width = 0; $f.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentBrush'); $bg.Child = $f
    $bg
}

# ---------- manettes : XInput (Xbox et compatibles, 4 au plus) et joystick Windows (winmm, autres manettes), relues toutes
# les 40 ms. Schéma de la manette reconnue (Xbox, PlayStation, Switch Pro, sinon manette générique) : chaque bouton, gâchette,
# stick et flèche s'allume à sa place réelle quand on l'actionne, encadré vert une fois testé ; sticks : point qui suit le
# mouvement. Reconnaissance : XInput = Xbox ; sinon fabricant USB (Sony 054C, Nintendo 057E) lu par joyGetDevCaps
function Get-PadBit([int]$N) { [long]1 -shl ($N - 1) }
# croix directionnelle des manettes winmm (POV, centièmes de degré, au repos hors 0-35999) : bits 41 à 44 (haut, droite, bas,
# gauche), diagonales comprises (2 flèches)
function Get-PadPovBit([int]$Pov) {
    if ($Pov -lt 0 -or $Pov -gt 35999) { return [long]0 }
    $m = [long]0
    if ($Pov -le 6750 -or $Pov -ge 29250) { $m = $m -bor ([long]1 -shl 40) }
    if ($Pov -ge 2250 -and $Pov -le 15750) { $m = $m -bor ([long]1 -shl 41) }
    if ($Pov -ge 11250 -and $Pov -le 24750) { $m = $m -bor ([long]1 -shl 42) }
    if ($Pov -ge 20250 -and $Pov -le 33750) { $m = $m -bor ([long]1 -shl 43) }
    $m
}
# modèle de manette : xbox (XInput), ps (Sony), switch (Nintendo Switch Pro), generic (autres, boutons numérotés)
function Get-PadKind([string]$Src, [int]$Vid, [int]$Prod) {
    if ($Src -eq 'X') { return 'xbox' }
    if ($Vid -eq 0x054C -and $Prod -ne 0x0268) { return 'ps' }
    if ($Vid -eq 0x057E -and $Prod -eq 0x2009) { return 'switch' }
    'generic'
}
function Get-PadTitle($P) {
    switch ($P.Kind) {
        'xbox' { return 'Manette Xbox (ou compatible XInput) n° {0}' -f ([int]$P.I + 1) }
        'ps' { return $(switch ($P.Prod) { 0x0CE6 { 'Sony DualSense (PS5)' } 0x0DF2 { 'Sony DualSense Edge (PS5)' } default { 'Sony DualShock 4 (PS4)' } }) }
        'switch' { return 'Nintendo Switch Pro' }
    }
    "$($P.N)"
}
# éléments du schéma (toile 520 x 300) : T = c (bouton rond), r (bouton rectangulaire), g (gâchette, analogique si Ax),
# s (stick : axes AxX / AxY, clic M) ; X, Y = centre ; M = bit du bouton ; N = n° de bouton winmm (manette générique)
function Get-PadLayout([string]$Kind, [int]$Prod) {
    $up = [long]1 -shl 40; $ri = [long]1 -shl 41; $dn = [long]1 -shl 42; $le = [long]1 -shl 43
    switch ($Kind) {
        'xbox' {
            return @(
                @{ T = 'g'; X = 140; Y = 18; W = 96; H = 24; L = 'LT'; Ax = 4; M = [long]0 }, @{ T = 'g'; X = 380; Y = 18; W = 96; H = 24; L = 'RT'; Ax = 5; M = [long]0 }
                @{ T = 'r'; X = 140; Y = 46; W = 96; H = 20; L = 'LB'; M = [long]0x100 }, @{ T = 'r'; X = 380; Y = 46; W = 96; H = 20; L = 'RB'; M = [long]0x200 }
                @{ T = 's'; X = 150; Y = 128; W = 64; L = 'L'; AxX = 0; AxY = 1; M = [long]0x40 }, @{ T = 's'; X = 322; Y = 206; W = 64; L = 'R'; AxX = 2; AxY = 3; M = [long]0x80 }
                @{ T = 'r'; X = 200; Y = 180; W = 24; H = 26; L = ''; M = [long]0x1 }, @{ T = 'r'; X = 200; Y = 232; W = 24; H = 26; L = ''; M = [long]0x2 }
                @{ T = 'r'; X = 174; Y = 206; W = 26; H = 24; L = ''; M = [long]0x4 }, @{ T = 'r'; X = 226; Y = 206; W = 26; H = 24; L = ''; M = [long]0x8 }
                @{ T = 'c'; X = 372; Y = 100; W = 30; L = 'Y'; M = [long]0x8000 }, @{ T = 'c'; X = 372; Y = 156; W = 30; L = 'A'; M = [long]0x1000 }
                @{ T = 'c'; X = 344; Y = 128; W = 30; L = 'X'; M = [long]0x4000 }, @{ T = 'c'; X = 400; Y = 128; W = 30; L = 'B'; M = [long]0x2000 }
                @{ T = 'r'; X = 232; Y = 128; W = 38; H = 18; L = 'View'; M = [long]0x20 }, @{ T = 'r'; X = 288; Y = 128; W = 38; H = 18; L = 'Menu'; M = [long]0x10 })
        }
        'switch' {
            return @(
                @{ T = 'g'; X = 140; Y = 18; W = 96; H = 24; L = 'ZL'; Ax = -1; M = (Get-PadBit 7) }, @{ T = 'g'; X = 380; Y = 18; W = 96; H = 24; L = 'ZR'; Ax = -1; M = (Get-PadBit 8) }
                @{ T = 'r'; X = 140; Y = 46; W = 96; H = 20; L = 'L'; M = (Get-PadBit 5) }, @{ T = 'r'; X = 380; Y = 46; W = 96; H = 20; L = 'R'; M = (Get-PadBit 6) }
                @{ T = 's'; X = 150; Y = 128; W = 64; L = 'L'; AxX = 0; AxY = 1; M = (Get-PadBit 11) }, @{ T = 's'; X = 322; Y = 206; W = 64; L = 'R'; AxX = 2; AxY = 3; M = (Get-PadBit 12) }
                @{ T = 'r'; X = 200; Y = 180; W = 24; H = 26; L = ''; M = $up }, @{ T = 'r'; X = 200; Y = 232; W = 24; H = 26; L = ''; M = $dn }
                @{ T = 'r'; X = 174; Y = 206; W = 26; H = 24; L = ''; M = $le }, @{ T = 'r'; X = 226; Y = 206; W = 26; H = 24; L = ''; M = $ri }
                @{ T = 'c'; X = 372; Y = 100; W = 30; L = 'X'; M = (Get-PadBit 4) }, @{ T = 'c'; X = 372; Y = 156; W = 30; L = 'B'; M = (Get-PadBit 1) }
                @{ T = 'c'; X = 344; Y = 128; W = 30; L = 'Y'; M = (Get-PadBit 3) }, @{ T = 'c'; X = 400; Y = 128; W = 30; L = 'A'; M = (Get-PadBit 2) }
                @{ T = 'c'; X = 232; Y = 100; W = 22; L = '-'; M = (Get-PadBit 9) }, @{ T = 'c'; X = 288; Y = 100; W = 22; L = '+'; M = (Get-PadBit 10) }
                @{ T = 'r'; X = 228; Y = 142; W = 36; H = 24; L = 'Cap.'; M = (Get-PadBit 14) }, @{ T = 'c'; X = 292; Y = 142; W = 38; L = 'Home'; M = (Get-PadBit 13) })
        }
    }
    # PlayStation, et manette générique sur le même gabarit (boutons numérotés comme dans Windows, n° 1 à 12)
    $ps = $Kind -eq 'ps'
    $lb = { param($PsText, [int]$N) $(if ($ps) { $PsText } else { "$N" }) }
    @(
        @{ T = 'g'; X = 140; Y = 18; W = 96; H = 24; L = (& $lb 'L2' 7); Ax = $(if ($ps) { 4 } else { -1 }); M = (Get-PadBit 7); N = 7 }, @{ T = 'g'; X = 380; Y = 18; W = 96; H = 24; L = (& $lb 'R2' 8); Ax = $(if ($ps) { 5 } else { -1 }); M = (Get-PadBit 8); N = 8 }
        @{ T = 'r'; X = 140; Y = 46; W = 96; H = 20; L = (& $lb 'L1' 5); M = (Get-PadBit 5); N = 5 }, @{ T = 'r'; X = 380; Y = 46; W = 96; H = 20; L = (& $lb 'R1' 6); M = (Get-PadBit 6); N = 6 }
        @{ T = 'r'; X = 148; Y = 102; W = 24; H = 26; L = ''; M = $up }, @{ T = 'r'; X = 148; Y = 154; W = 24; H = 26; L = ''; M = $dn }
        @{ T = 'r'; X = 122; Y = 128; W = 26; H = 24; L = ''; M = $le }, @{ T = 'r'; X = 174; Y = 128; W = 26; H = 24; L = ''; M = $ri }
        @{ T = 'c'; X = 372; Y = 100; W = 30; L = (& $lb ([string][char]0x25B3) 4); M = (Get-PadBit 4); N = 4 }, @{ T = 'c'; X = 372; Y = 156; W = 30; L = (& $lb ([string][char]0x2715) 2); M = (Get-PadBit 2); N = 2 }
        @{ T = 'c'; X = 344; Y = 128; W = 30; L = (& $lb ([string][char]0x25A1) 1); M = (Get-PadBit 1); N = 1 }, @{ T = 'c'; X = 400; Y = 128; W = 30; L = (& $lb ([string][char]0x25CB) 3); M = (Get-PadBit 3); N = 3 }
        @{ T = 's'; X = 205; Y = 206; W = 64; L = (& $lb 'L3' 11); AxX = 0; AxY = 1; M = (Get-PadBit 11); N = 11 }, @{ T = 's'; X = 315; Y = 206; W = 64; L = (& $lb 'R3' 12); AxX = 2; AxY = 3; M = (Get-PadBit 12); N = 12 }
        @{ T = 'r'; X = 188; Y = 86; W = 46; H = 16; L = (& $lb $(if ($Prod -in 0x0CE6, 0x0DF2) { 'Create' } else { 'Share' }) 9); M = (Get-PadBit 9); N = 9 }, @{ T = 'r'; X = 332; Y = 86; W = 46; H = 16; L = (& $lb 'Options' 10); M = (Get-PadBit 10); N = 10 }
    ) + $(if ($ps) { @(@{ T = 'r'; X = 260; Y = 104; W = 80; H = 48; L = 'Pavé tactile'; M = (Get-PadBit 14) }, @{ T = 'c'; X = 260; Y = 162; W = 26; L = 'PS'; M = (Get-PadBit 13) }) } else { @() })
}
# silhouette commune (corps et poignées) et élément du schéma dessiné sur la toile
$PadBodyPath = 'M 150,62 L 370,62 C 430,62 462,92 476,150 C 492,214 500,262 470,284 C 444,302 414,282 396,256 C 384,262 368,262 350,262 L 170,262 C 152,262 136,262 124,256 C 106,282 76,302 50,284 C 20,262 28,214 44,150 C 58,92 90,62 150,62 Z'
function New-PadElement($E, $Cv) {
    $x = @{ E = $E; Seen = $false; AxOk = $false }
    $w = [double]$E.W; $h = $(if ($E.H) { [double]$E.H } else { $w })
    $bd = [Windows.Controls.Border]::new(); $bd.Width = $w; $bd.Height = $h; $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.CornerRadius = [Windows.CornerRadius]::new($(if ($E.T -in 'c', 's') { $w / 2 } else { 6 }))
    $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush')
    [Windows.Controls.Canvas]::SetLeft($bd, $E.X - $w / 2); [Windows.Controls.Canvas]::SetTop($bd, $E.Y - $h / 2); [void]$Cv.Children.Add($bd); $x.B = $bd
    $tx = [Windows.Controls.TextBlock]::new(); $tx.Text = "$($E.L)"; $tx.HorizontalAlignment = 'Center'; $tx.VerticalAlignment = 'Center'; $tx.FontSize = $(if ("$($E.L)".Length -gt 3) { 10 } else { 12 })
    $tx.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FgBrush'); $x.T = $tx
    if ($E.T -eq 'g') {
        # gâchette : remplissage de gauche à droite selon l'enfoncement
        $g = [Windows.Controls.Grid]::new(); $g.ClipToBounds = $true
        $f = [Windows.Controls.Border]::new(); $f.HorizontalAlignment = 'Left'; $f.Width = 0; $f.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentBrush'); $f.Opacity = 0.55
        [void]$g.Children.Add($f); [void]$g.Children.Add($tx); $bd.Child = $g; $x.F = $f
    } elseif ($E.T -eq 's') {
        # stick : point mobile (26 px) qui suit les axes, allumé au clic du stick
        $k = [Windows.Controls.Border]::new(); $k.Width = 26; $k.Height = 26; $k.CornerRadius = [Windows.CornerRadius]::new(13); $k.BorderThickness = New-Thickness 1 1 1 1
        $k.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'MutedBrush'); $k.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush')
        $tx.FontSize = 10; $k.Child = $tx; [void]$Cv.Children.Add($k); $x.K = $k
        [Windows.Controls.Canvas]::SetLeft($k, $E.X - 13); [Windows.Controls.Canvas]::SetTop($k, $E.Y - 13)
    } else { $bd.Child = $tx }
    $x
}
function Show-PadTest {
    if ($TestUI.Pad -and $TestUI.Pad.W.IsVisible) { $TestUI.Pad.W.Activate(); return }
    $n = 0; try { $n = @([_OlivM.Pads]::Read()).Count } catch { $n = 0 }
    if (-not $n) { Show-NoDevice 'Aucune manette branchée sur ce poste.'; return }
    $t = New-TestWindow 'Test des manettes' 620 $null; $TestUI.Pad = $t; $TestUI.PadSig = $null
    $t.Timer.Interval = [TimeSpan]::FromMilliseconds(40)
    $t.Timer.Add_Tick({ Update-PadTest })
    Update-PadTest; $t.Timer.Start(); $t.W.Show()
}
# ligne lue par [_OlivM.Pads]::Read() : « source|n°|nom|boutons|axes|nb boutons|fabricant|produit|POV »
function ConvertFrom-PadLine([string]$Line) {
    $p = $Line -split '\|'
    $x = @{ Src = $p[0]; I = $p[1]; N = $p[2]; Btn = [long]$p[3]; Ax = @($p[4] -split ',' | ForEach-Object { [int]$_ }); Nb = 0; Vid = 0; Prod = 0 }
    if ($p.Count -gt 5) { $x.Nb = [int]$p[5] }
    if ($p.Count -gt 8) { $x.Vid = [int]$p[6]; $x.Prod = [int]$p[7]; $x.Btn = $x.Btn -bor (Get-PadPovBit ([int]$p[8])) }
    $x.Kind = Get-PadKind $x.Src $x.Vid $x.Prod
    $x
}
function Update-PadTest {
    $t = $TestUI.Pad; $b = $t.Body
    $pads = @(); try { $pads = @([_OlivM.Pads]::Read() | ForEach-Object { ConvertFrom-PadLine "$_" }) } catch { $pads = @() }
    $sig = (@($pads | ForEach-Object { "$($_.Src)$($_.I)$($_.Kind)" }) -join ',')
    if ($sig -ne $TestUI.PadSig) {
        $TestUI.PadSig = $sig; $b.Children.Clear(); $TestUI.PadW = @{}
        if (-not $pads.Count) { $x = New-TT 'Manette débranchée : la rebrancher (ou la rallumer en Bluetooth), elle réapparaît ici automatiquement.' 'Muted'; $x.TextWrapping = 'Wrap'; [void]$b.Children.Add($x); return }
        foreach ($p in $pads) {
            $h = New-TT (Get-PadTitle $p); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 6 0 4; [void]$b.Children.Add($h)
            $cv = [Windows.Controls.Canvas]::new(); $cv.Width = 520; $cv.Height = 300; $cv.HorizontalAlignment = 'Center'
            $body = [Windows.Shapes.Path]::new(); $body.Data = [Windows.Media.Geometry]::Parse($PadBodyPath); $body.StrokeThickness = 1.5
            $body.SetResourceReference([Windows.Shapes.Shape]::FillProperty, 'PanelBrush'); $body.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, 'LineBrush'); [void]$cv.Children.Add($body)
            $els = @()
            foreach ($e in (Get-PadLayout $p.Kind $p.Prod)) {
                # manette générique : boutons au-delà de ceux qu'elle déclare non dessinés
                if ($p.Kind -eq 'generic' -and $e.N -and $p.Nb -and $e.N -gt $p.Nb) { continue }
                $els += New-PadElement $e $cv
            }
            [void]$b.Children.Add($cv)
            # manette générique : boutons 13 et suivants (pas de place connue sur le schéma) en pastilles numérotées
            $wp = [Windows.Controls.WrapPanel]::new(); $wp.HorizontalAlignment = 'Center'; $chips = @()
            if ($p.Kind -eq 'generic') {
                for ($i = 13; $i -le [math]::Min([double]32, [double]$p.Nb); $i++) {
                    $bd = [Windows.Controls.Border]::new(); $bd.MinWidth = 36; $bd.Height = 28; $bd.Margin = New-Thickness 0 0 6 6; $bd.CornerRadius = [Windows.CornerRadius]::new(14); $bd.BorderThickness = New-Thickness 1 1 1 1
                    $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush')
                    $tx = New-TT "$i"; $tx.HorizontalAlignment = 'Center'; $tx.VerticalAlignment = 'Center'; $bd.Child = $tx; [void]$wp.Children.Add($bd)
                    $chips += @{ E = @{ T = 'r'; M = (Get-PadBit $i) }; B = $bd; T = $tx; Seen = $false }
                }
            }
            if ($chips.Count) { [void]$b.Children.Add($wp) }
            $info = New-TT '' 'Muted'; $info.HorizontalAlignment = 'Center'; $info.Margin = New-Thickness 0 4 0 10; [void]$b.Children.Add($info)
            $TestUI.PadW["$($p.Src)$($p.I)"] = @{ Els = @($els + $chips); Info = $info }
        }
        $n = New-TT 'Commande allumée : appuyée maintenant. Encadrée en vert : déjà testée. Sticks : le point suit le mouvement, clic du stick compris.' 'Muted'; $n.TextWrapping = 'Wrap'; $n.Margin = New-Thickness 0 4 0 0; [void]$b.Children.Add($n)
    }
    foreach ($p in $pads) {
        $w = $TestUI.PadW["$($p.Src)$($p.I)"]; if (-not $w) { continue }
        $seen = 0
        foreach ($x in $w.Els) {
            $e = $x.E; $on = $e.M -and ($p.Btn -band $e.M) -ne 0
            if ($e.T -eq 'g') {
                # gâchette analogique : valeur prise en compte une fois vue au repos (axe winmm absent sinon lu à 50 %) ; XInput : toujours
                $v = $(if ($on) { 100 } else { 0 })
                if ($e.Ax -ge 0 -and $e.Ax -lt $p.Ax.Count) { $a = $p.Ax[$e.Ax]; if ($a -le 5 -or $p.Src -eq 'X') { $x.AxOk = $true }; if ($x.AxOk) { $v = [math]::Max([double]$v, [double]$a) } }
                if ($x.LastV -ne $v) { $x.F.Width = [double]$e.W * $v / 100; $x.LastV = $v }
                if ($v -ge 80) { $x.Seen = $true }
                # apparence retouchée seulement quand l'état change (avant : 3 à 4 pinceaux et une épaisseur par commande,
                # 25 fois par seconde, même sans aucune touche appuyée)
                if ($x.LastSeen -ne [bool]$x.Seen) {
                    $x.LastSeen = [bool]$x.Seen
                    $x.B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($x.Seen) { 'OkFgBrush' } else { 'LineBrush' }))
                    $x.B.BorderThickness = $(if ($x.Seen) { New-Thickness 2 2 2 2 } else { New-Thickness 1 1 1 1 })
                }
            } else {
                if ($on) { $x.Seen = $true }
                if ($x.LastOn -ne $on) {
                    $x.LastOn = $on
                    $tgt = $(if ($e.T -eq 's') { $x.K } else { $x.B })
                    $tgt.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($on) { 'AccentBrush' } elseif ($e.T -eq 's') { 'PanelBrush' } else { 'BgBrush' }))
                    $x.T.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($on) { 'OnAccentBrush' } else { 'FgBrush' }))
                }
                if ($x.LastSeen -ne [bool]$x.Seen) {
                    $x.LastSeen = [bool]$x.Seen
                    $x.B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($x.Seen) { 'OkFgBrush' } else { 'LineBrush' }))
                    $x.B.BorderThickness = $(if ($x.Seen) { New-Thickness 2 2 2 2 } else { New-Thickness 1 1 1 1 })
                }
                if ($e.T -eq 's' -and $e.AxX -lt $p.Ax.Count -and $e.AxY -lt $p.Ax.Count) {
                    $r = [double]$e.W / 2 - 13
                    [Windows.Controls.Canvas]::SetLeft($x.K, $e.X - 13 + $r * ($p.Ax[$e.AxX] - 50) / 50)
                    [Windows.Controls.Canvas]::SetTop($x.K, $e.Y - 13 + $r * ($p.Ax[$e.AxY] - 50) / 50)
                }
            }
            if ($x.Seen) { $seen++ }
        }
        $tot = $w.Els.Count
        if ($w.LastSeen -eq $seen) { continue }
        $w.LastSeen = $seen
        if ($seen -ge $tot) { $w.Info.Text = 'Manette entièrement testée : toutes les commandes répondent.'; $w.Info.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OkFgBrush') }
        else { $w.Info.Text = '{0} / {1} commandes testées' -f $seen, $tot; $w.Info.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush') }
    }
}
# ---------- micro : flux de capture ouvert le temps du test, crête relue toutes les 50 ms (barre + maximum tenu 1 s)
function Show-MicTest {
    if ($TestUI.Mic -and $TestUI.Mic.W.IsVisible) { $TestUI.Mic.W.Activate(); return }
    $mics = @(); try { $mics = @([_OlivM.Son]::List() | ForEach-Object { $p = $_ -split '\|'; if ($p[0] -eq '1') { @{ L = $p[2] + $(if ($p[3] -eq '1') { '  (par défaut)' } else { '' }); V = $p[1]; Def = $p[3] -eq '1' } } }) } catch { $mics = @() }
    if (-not $mics.Count) { Show-NoDevice 'Aucun micro branché sur ce poste.'; return }
    $t = New-TestWindow 'Test du micro' 560 { [_OlivM.Son]::MicStop() }; $TestUI.Mic = $t
    $cur = @($mics | Where-Object { $_.Def })[0]; if (-not $cur) { $cur = $mics[0] }
    $pick = New-PickBox $mics $cur.V { param($V) Start-MicMeter $V } $null 420; [void]$t.Body.Children.Add($pick)
    $h = New-TT 'Parler ou taper près du micro :' 'Muted'; $h.Margin = New-Thickness 0 14 0 6; [void]$t.Body.Children.Add($h)
    $bar = New-TestBar 520 16; [void]$t.Body.Children.Add($bar); $TestUI.MicBar = $bar
    $TestUI.MicTxt = New-TT ''; $TestUI.MicTxt.Margin = New-Thickness 0 8 0 0; [void]$t.Body.Children.Add($TestUI.MicTxt)
    $TestUI.MicHold = 0; $TestUI.MicHoldAt = [DateTime]::MinValue; $TestUI.MicMaxSeen = 0
    $t.Timer.Interval = [TimeSpan]::FromMilliseconds(50)
    $t.Timer.Add_Tick({
        $v = [_OlivM.Son]::MicPeak(); $tx = $TestUI.MicTxt
        if ($v -lt 0) { $tx.Text = 'Pas de mesure (micro coupé, désactivé ou refusé par la confidentialité de Windows).'; $tx.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush'); return }
        $f = $TestUI.MicBar.Child; $f.Width = 5.2 * $v
        $f.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($v -ge 90) { 'ErrFgBrush' } elseif ($v -ge 60) { 'WarnFgBrush' } else { 'OkFgBrush' }))
        if ($v -ge $TestUI.MicHold -or ([DateTime]::Now - $TestUI.MicHoldAt).TotalSeconds -gt 1) { $TestUI.MicHold = $v; $TestUI.MicHoldAt = [DateTime]::Now }
        if ($v -gt $TestUI.MicMaxSeen) { $TestUI.MicMaxSeen = $v }
        $tx.Text = 'Niveau {0} %   ·   crête {1} %   ·   maximum {2} %' -f $v, $TestUI.MicHold, $TestUI.MicMaxSeen
        $tx.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($TestUI.MicMaxSeen -ge 5) { 'OkFgBrush' } else { 'MutedBrush' }))
    })
    Start-MicMeter $cur.V; $t.Timer.Start(); $t.W.Show()
}
function Start-MicMeter([string]$Id) {
    $TestUI.MicMaxSeen = 0
    # échec natif (exception COM) : même message que le refus, plus d'erreur remontée au gestionnaire global
    $rc = -1; try { $rc = [_OlivM.Son]::MicStart($Id) } catch { Write-Ignored 'Test du micro' $_ }
    if ($rc -ne 0) { Write-UiLog ('Test du micro : ouverture refusée (0x{0:X8}).' -f $rc) 'WARN'; if ($TestUI.MicTxt) { $TestUI.MicTxt.Text = ('Micro inaccessible (code 0x{0:X8}) : autorisation Micro coupée dans Confidentialité, ou utilisé en mode exclusif par une autre application.' -f $rc) } }
}

# ---------- webcam : caméras présentes (PnP Camera / Image), état, autorisation Windows (ConsentStore webcam), applications
# qui l'ont utilisée (dernière utilisation), aperçu dans l'application Caméra de Windows
# caméras branchées : classe Camera, ou classe Image avec le pilote vidéo USB (usbvideo : webcams déclarées en « Image » sur
# les anciens pilotes). Avant : toute la classe Image, qui contient aussi les scanners et les imprimantes multifonctions
# (imprimante affichée comme webcam)
function Get-CamDevice {
    @(Get-PnpDevice -PresentOnly -Class Camera, Image -ErrorAction SilentlyContinue | Where-Object { $_.Class -eq 'Camera' -or "$($_.Service)" -match '^(usbvideo|uvc)' })
}
function Show-CamTest {
    if ($TestUI.Cam -and $TestUI.Cam.W.IsVisible) { $TestUI.Cam.W.Activate(); return }
    # aperçu : caméra au choix (Media Foundation, dans un processus séparé : native\CameraApercu.cs), image affichée dans la
    # zone noire ; IR (Windows Hello) proposée aussi
    $names = @(); try { $names = @([_OlivM.Cam]::List()) } catch { $names = @() }
    # classes filtrées à la source (avant : tous les périphériques lus puis filtrés, ~1,9 s)
    $cams = @(); try { $cams = @(Get-CamDevice) } catch { $cams = @() }
    # aucune caméra (ni source vidéo, ni caméra désactivée ou en erreur) : rien à tester, fenêtre non ouverte
    if (-not $names.Count -and -not $cams.Count) {
        Show-NoDevice 'Aucune webcam branchée sur ce poste.'; return
    }
    $t = New-TestWindow 'Test de la webcam' 680 { [_OlivM.CamProxy]::Stop(0) }; $TestUI.Cam = $t; $b = $t.Body
    if ($names.Count) {
        $items = @(for ($i = 0; $i -lt $names.Count; $i++) { @{ L = $names[$i]; V = $i } })
        $def = @($items | Where-Object { $_.L -notmatch '\bIR\b' })[0]; if (-not $def) { $def = $items[0] }
        $pk = New-PickBox $items $def.V { param($V) Start-CamPreview ([int]$V) } $null 420; [void]$b.Children.Add($pk)
        $area = [Windows.Controls.Border]::new(); $area.Width = 640; $area.Height = 360; $area.Margin = New-Thickness 0 10 0 6; $area.HorizontalAlignment = 'Left'
        $area.Background = [Windows.Media.Brushes]::Black; $area.CornerRadius = [Windows.CornerRadius]::new(6); $area.ClipToBounds = $true
        $gr = [Windows.Controls.Grid]::new(); $area.Child = $gr
        $TestUI.CamImg = [Windows.Controls.Image]::new(); $TestUI.CamImg.Stretch = 'Uniform'; [void]$gr.Children.Add($TestUI.CamImg)
        $TestUI.CamMsg = New-TT 'Démarrage de la caméra...' 'Muted'; $TestUI.CamMsg.Foreground = [Windows.Media.Brushes]::Gainsboro; $TestUI.CamMsg.HorizontalAlignment = 'Center'; $TestUI.CamMsg.VerticalAlignment = 'Center'; $TestUI.CamMsg.Margin = New-Thickness 20 0 20 0; [void]$gr.Children.Add($TestUI.CamMsg)
        [void]$b.Children.Add($area)
        $t.Timer.Interval = [TimeSpan]::FromMilliseconds(33); $t.Timer.Add_Tick({ Update-CamFrame }); $t.Timer.Start()
        Start-CamPreview ([int]$def.V)
    }
    $h = New-TT 'Caméras'; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 0 0 4; [void]$b.Children.Add($h)
    if (-not $cams.Count) { [void]$b.Children.Add((New-TT 'Aucune caméra détectée (débranchée, désactivée dans le BIOS ou interrupteur physique).' 'Warn')) }
    foreach ($c in $cams) { $x = New-TT ('{0}  ·  {1}' -f $c.FriendlyName, $(if ($c.Status -eq 'OK') { 'fonctionne' } elseif ($c.Status -eq 'Error') { 'désactivée ou en erreur' } else { "$($c.Status)" })) $(if ($c.Status -eq 'OK') { '' } else { 'Warn' }); [void]$b.Children.Add($x) }
    $cs = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam'
    $allow = "$((Get-ItemProperty -LiteralPath $cs -Name Value -ErrorAction SilentlyContinue).Value)"
    $allowM = "$((Get-ItemProperty -LiteralPath ($cs -replace '^HKCU', 'HKLM') -Name Value -ErrorAction SilentlyContinue).Value)"
    $h = New-TT 'Autorisation Windows'; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 12 0 4; [void]$b.Children.Add($h)
    $ok = $allow -ne 'Deny' -and $allowM -ne 'Deny'
    [void]$b.Children.Add((New-TT $(if ($ok) { 'Accès à la caméra autorisé pour les applications.' } else { 'Accès à la caméra refusé dans Confidentialité : aucune application ne peut l''utiliser.' }) $(if ($ok) { '' } else { 'Warn' })))
    # dernières utilisations : LastUsedTimeStart / Stop (FILETIME) par application (paquets et programmes classiques)
    $use = @()
    foreach ($k in @(Get-ChildItem -LiteralPath $cs -ErrorAction SilentlyContinue) + @(Get-ChildItem -LiteralPath "$cs\NonPackaged" -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue; if (-not $p -or -not $p.LastUsedTimeStart) { continue }
        $n = Split-Path -Leaf $k.PSChildName; $n = ($n -replace '#', '\'); $n = $(if ($n -match '\\([^\\]+)\.exe$') { $Matches[1] } else { ($n -split '_')[0] })
        $use += @{ N = $n; At = [DateTime]::FromFileTime([long]$p.LastUsedTimeStart); Live = [long]$p.LastUsedTimeStop -eq 0 }
    }
    $h = New-TT 'Dernières utilisations'; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 12 0 4; [void]$b.Children.Add($h)
    if (-not $use.Count) { [void]$b.Children.Add((New-TT 'Aucune utilisation enregistrée.' 'Muted')) }
    foreach ($u in @($use | Sort-Object At -Descending | Select-Object -First 6)) { [void]$b.Children.Add((New-TT ('{0}  ·  {1:dd/MM/yyyy HH:mm}{2}' -f $u.N, $u.At, $(if ($u.Live) { '  ·  en cours' } else { '' })) $(if ($u.Live) { 'Warn' } else { 'Muted' }))) }
    $bt = New-Button 'Ouvrir l''application Caméra' 'ActionBtn'; $bt.Margin = New-Thickness 0 14 0 0; $bt.HorizontalAlignment = 'Left'; $bt.Height = 32; $bt.Padding = New-Thickness 14 0 14 0
    $bt.Add_Click({ try { Start-Process 'microsoft.windows.camera:' } catch { Show-Info 'Application Caméra absente : la réinstaller depuis le Microsoft Store.' 'Warn' } })
    [void]$b.Children.Add($bt)
    $t.W.Show()
}

# ---------- clavier : AZERTY affiché, touche allumée tant qu'elle est appuyée, encadrée en vert une fois testée (codes de
# touche virtuels Windows : indépendants de la disposition, libellés AZERTY français)
$KeyRows = @(
    @(@('Échap', 0x1B, 1), @('', 0, 0.5), @('F1', 0x70, 1), @('F2', 0x71, 1), @('F3', 0x72, 1), @('F4', 0x73, 1), @('', 0, 0.5), @('F5', 0x74, 1), @('F6', 0x75, 1), @('F7', 0x76, 1), @('F8', 0x77, 1), @('', 0, 0.5), @('F9', 0x78, 1), @('F10', 0x79, 1), @('F11', 0x7A, 1), @('F12', 0x7B, 1)),
    @(@('²', 0xDE, 1), @('1', 0x31, 1), @('2', 0x32, 1), @('3', 0x33, 1), @('4', 0x34, 1), @('5', 0x35, 1), @('6', 0x36, 1), @('7', 0x37, 1), @('8', 0x38, 1), @('9', 0x39, 1), @('0', 0x30, 1), @(')', 0xDB, 1), @('=', 0xBB, 1), @('Retour', 0x08, 2)),
    @(@('Tab', 0x09, 1.5), @('A', 0x41, 1), @('Z', 0x5A, 1), @('E', 0x45, 1), @('R', 0x52, 1), @('T', 0x54, 1), @('Y', 0x59, 1), @('U', 0x55, 1), @('I', 0x49, 1), @('O', 0x4F, 1), @('P', 0x50, 1), @('^', 0xDD, 1), @('$', 0xBA, 1), @('Entrée', 0x0D, 1.5)),
    @(@('Verr. maj', 0x14, 1.75), @('Q', 0x51, 1), @('S', 0x53, 1), @('D', 0x44, 1), @('F', 0x46, 1), @('G', 0x47, 1), @('H', 0x48, 1), @('J', 0x4A, 1), @('K', 0x4B, 1), @('L', 0x4C, 1), @('M', 0x4D, 1), @('ù', 0xC0, 1), @('*', 0xDC, 1)),
    @(@('Maj', 0xA0, 1.25), @('<', 0xE2, 1), @('W', 0x57, 1), @('X', 0x58, 1), @('C', 0x43, 1), @('V', 0x56, 1), @('B', 0x42, 1), @('N', 0x4E, 1), @(',', 0xBC, 1), @(';', 0xBE, 1), @(':', 0xBF, 1), @('!', 0xDF, 1), @('Maj', 0xA1, 2.75)),
    @(@('Ctrl', 0xA2, 1.5), @('Win', 0x5B, 1.25), @('Alt', 0xA4, 1.25), @('Espace', 0x20, 6), @('Alt Gr', 0xA5, 1.25), @('Menu', 0x5D, 1.25), @('Ctrl', 0xA3, 1.5)))
$KeyNav = @(
    @(@('Inser', 0x2D, 1), @('Orig', 0x24, 1), @('Pg préc', 0x21, 1)), @(@('Suppr', 0x2E, 1), @('Fin', 0x23, 1), @('Pg suiv', 0x22, 1)), @(), @(@('', 0, 1), @('Haut', 0x26, 1)), @(@('Gauche', 0x25, 1), @('Bas', 0x28, 1), @('Droite', 0x27, 1)))
$KeyPad = @(
    @(@('Verr num', 0x90, 1), @('/', 0x6F, 1), @('*', 0x6A, 1), @('-', 0x6D, 1)), @(@('7', 0x67, 1), @('8', 0x68, 1), @('9', 0x69, 1), @('+', 0x6B, 1)),
    @(@('4', 0x64, 1), @('5', 0x65, 1), @('6', 0x66, 1)), @(@('1', 0x61, 1), @('2', 0x62, 1), @('3', 0x63, 1)), @(@('0', 0x60, 2), @('.', 0x6E, 1)))
# touches absentes de beaucoup de claviers (portables, compacts) : pavé numérique, Inser, Menu ; comptées seulement une fois
# appuyées. Windows ne dit pas quelles touches existent sur le clavier (un pilote annonce toujours un clavier standard) :
# clic droit sur une touche absente, retirée du compte (avant : 100 touches attendues, test jamais terminé sans pavé
# numérique ni touche Menu)
$KeyOptional = @(0x2D, 0x5D) + @($KeyPad | ForEach-Object { $_ } | ForEach-Object { [int]$_[1] } | Where-Object { $_ })
# touches du schéma à tester : facultatives seulement si appuyées, absentes (clic droit) jamais
function Get-KeyTestCount($Keys, $Seen, $Absent, $Optional) {
    $tot = 0; $ok = 0
    foreach ($vk in @($Keys)) {
        if ($Absent.ContainsKey([int]$vk)) { continue }
        $s = $Seen.ContainsKey([int]$vk)
        if (-not $s -and @($Optional) -contains [int]$vk) { continue }
        $tot++; if ($s) { $ok++ }
    }
    @{ Ok = $ok; Tot = $tot }
}
function Update-KeyTestInfo([string]$Extra) {
    $c = Get-KeyTestCount @($TestUI.Keys.Keys) $TestUI.KeySeen $TestUI.KeyAbsent $KeyOptional
    $done = $c.Tot -gt 0 -and $c.Ok -eq $c.Tot
    $TestUI.KeyInfo.Text = $(if ($done) { 'Clavier entièrement testé : {0} touches sur {0}.' -f $c.Tot } else { 'Touches testées : {0} sur {1}' -f $c.Ok, $c.Tot }) + $Extra
    $TestUI.KeyInfo.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($done) { 'OkFgBrush' } else { 'MutedBrush' }))
}
function Switch-KeyAbsent([int]$Vk) {
    $on = -not $TestUI.KeyAbsent.ContainsKey($Vk)
    if ($on) { $TestUI.KeyAbsent[$Vk] = 1 } else { [void]$TestUI.KeyAbsent.Remove($Vk) }
    foreach ($x in @($TestUI.Keys[$Vk])) { if ($x) { $x.B.Opacity = $(if ($on) { 0.3 } else { 1 }); $x.B.ToolTip = $(if ($on) { 'Absente de ce clavier (clic droit : la remettre dans le compte)' } else { $null }) } }
    Update-KeyTestInfo ''
}
function Show-KeyTest {
    if ($TestUI.Key -and $TestUI.Key.W.IsVisible) { $TestUI.Key.W.Activate(); return }
    $t = New-TestWindow 'Test du clavier' 1180 $null; $TestUI.Key = $t; $TestUI.Keys = @{}; $TestUI.KeyAbsent = @{}
    $u = 44.0
    $mk = { param($Rows, $Dst)
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Margin = New-Thickness 0 0 18 0
        foreach ($r in $Rows) {
            $rw = [Windows.Controls.StackPanel]::new(); $rw.Orientation = 'Horizontal'; $rw.Height = $u + 4
            foreach ($k in $r) {
                $bd = [Windows.Controls.Border]::new(); $bd.Width = $u * $k[2] - 4; $bd.Height = $u - 4; $bd.Margin = New-Thickness 0 0 4 4
                if ($k[1]) {
                    $bd.CornerRadius = [Windows.CornerRadius]::new(6); $bd.BorderThickness = New-Thickness 1.5 1.5 1.5 1.5
                    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
                    $tx = [Windows.Controls.TextBlock]::new(); $tx.Text = $k[0]; $tx.FontSize = $(if ($k[0].Length -gt 3) { 11 } else { 13 }); $tx.HorizontalAlignment = 'Center'; $tx.VerticalAlignment = 'Center'; $bd.Child = $tx
                    $bd.Tag = [int]$k[1]; $bd.Add_MouseRightButtonUp({ param($s, $e) Switch-KeyAbsent ([int]$s.Tag); $e.Handled = $true })
                    if (-not $TestUI.Keys.ContainsKey([int]$k[1])) { $TestUI.Keys[[int]$k[1]] = [Collections.ArrayList]::new() }
                    [void]$TestUI.Keys[[int]$k[1]].Add(@{ B = $bd; T = $tx })
                }
                [void]$rw.Children.Add($bd)
            }
            [void]$sp.Children.Add($rw)
        }
        [void]$Dst.Children.Add($sp) }
    $all = [Windows.Controls.StackPanel]::new(); $all.Orientation = 'Horizontal'
    & $mk $KeyRows $all
    $nv = [Windows.Controls.StackPanel]::new(); $sp0 = [Windows.Controls.Border]::new(); $sp0.Height = $u + 4; [void]$nv.Children.Add($sp0); & $mk $KeyNav $nv; [void]$all.Children.Add($nv)
    $np = [Windows.Controls.StackPanel]::new(); $sp1 = [Windows.Controls.Border]::new(); $sp1.Height = $u + 4; [void]$np.Children.Add($sp1); & $mk $KeyPad $np; [void]$all.Children.Add($np)
    [void]$t.Body.Children.Add($all)
    $hint = New-TT 'Appuyer sur les touches : touche allumée tant qu''elle est enfoncée, encadrée en vert une fois testée. Pavé numérique, Inser et Menu comptés seulement s''ils sont appuyés ; clic droit sur une touche absente de ce clavier pour la retirer du compte.' 'Muted'; $hint.Margin = New-Thickness 0 8 0 0; [void]$t.Body.Children.Add($hint)
    $TestUI.KeyInfo = New-TT '' 'Muted'; $TestUI.KeyInfo.FontWeight = [Windows.FontWeights]::SemiBold; $TestUI.KeyInfo.Margin = New-Thickness 0 6 0 0; [void]$t.Body.Children.Add($TestUI.KeyInfo)
    $TestUI.KeySeen = @{}; Update-KeyTestInfo ''
    $t.W.Add_PreviewKeyDown({ param($s, $e) Set-KeyTestState $e $true })
    $t.W.Add_PreviewKeyUp({ param($s, $e) Set-KeyTestState $e $false })
    $t.W.Show()
}
function Set-KeyTestState($E, [bool]$Down) {
    $k = $(if ($E.Key -eq 'System') { $E.SystemKey } elseif ($E.Key -eq 'ImeProcessed') { $E.ImeProcessedKey } else { $E.Key })
    $vk = [Windows.Input.KeyInterop]::VirtualKeyFromKey($k)
    if ($k -eq 'RightAlt') { $vk = 0xA5 }
    $E.Handled = $true
    # Alt Gr = Ctrl gauche + Alt droite envoyés par Windows au même instant : Ctrl gauche n'est pas compté comme testé
    # (état d'avant remis, et son relâchement simulé ignoré)
    if ($k -eq 'LeftCtrl' -and $Down) { $TestUI.CtrlAt = $E.Timestamp; $TestUI.CtrlSeenBefore = $TestUI.KeySeen.ContainsKey(0xA2) }
    if ($k -eq 'RightAlt' -and $Down -and $null -ne $TestUI.CtrlAt -and $TestUI.CtrlAt -eq $E.Timestamp) {
        $TestUI.FakeCtrl = $true; $TestUI.CtrlAt = $null
        if (-not $TestUI.CtrlSeenBefore) { [void]$TestUI.KeySeen.Remove(0xA2) }
        Set-KeyLook 0xA2 $false ([bool]$TestUI.CtrlSeenBefore)
    }
    if ($k -eq 'LeftCtrl' -and -not $Down -and $TestUI.FakeCtrl) { $TestUI.FakeCtrl = $false; Set-KeyLook 0xA2 $false ([bool]$TestUI.CtrlSeenBefore); return }
    $l = $TestUI.Keys[[int]$vk]
    if ($Down -and -not $TestUI.KeySeen.ContainsKey([int]$vk)) { $TestUI.KeySeen[[int]$vk] = 1 }
    if ($l) {
        foreach ($x in $l) {
            $x.B.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($Down) { 'AccentBrush' } else { 'PanelBrush' }))
            $x.T.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Down) { 'OnAccentBrush' } else { 'FgBrush' }))
            $x.B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'OkFgBrush')
        }
    }
    Update-KeyTestInfo $(if ($Down -and -not $l) { "   ·   dernière touche hors schéma : $k" } else { '' })
}
# aspect d'une touche du schéma : enfoncée (accent) ou non ; contour vert si déjà testée
function Set-KeyLook([int]$Vk, [bool]$Down, [bool]$Seen) {
    foreach ($x in @($TestUI.Keys[$Vk])) {
        if (-not $x) { continue }
        $x.B.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($Down) { 'AccentBrush' } else { 'PanelBrush' }))
        $x.T.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Down) { 'OnAccentBrush' } else { 'FgBrush' }))
        $x.B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($Seen) { 'OkFgBrush' } else { 'LineBrush' }))
    }
}
# texte : style Muted, ou Warn (couleur d'avertissement)
function New-TT([string]$Text, [string]$Kind) {
    if ($Kind -eq 'Warn') { $t = New-Text $Text; $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush'); return $t }
    New-Text $Text $Kind
}

# image : la caméra est lue dans un processus d'aperçu séparé (C-05 : une violation d'accès dans le pilote n'arrête plus que
# ce processus) ; dernière image recopiée de la mémoire partagée dans un WriteableBitmap, ~30 fois par seconde
function Start-CamPreview([int]$Idx) {
    $TestUI.CamSeq = 0; $TestUI.CamBmp = $null; $TestUI.CamImg.Source = $null; $TestUI.CamMsg.Text = 'Démarrage de la caméra...'; $TestUI.CamAt = [DateTime]::Now; $TestUI.CamEnd = $false
    $err = [_OlivM.CamProxy]::Start($Idx, $NativeDll)
    if ($err) { $TestUI.CamEnd = $true; $TestUI.CamMsg.Text = "Aperçu impossible : $err"; Write-UiLog "Webcam : aperçu impossible ($err)." 'WARN' }
}
function Update-CamFrame {
    if ($TestUI.CamEnd) { return }
    $sq = [int]$TestUI.CamSeq; $w = 0; $h = 0
    $px = [_OlivM.CamProxy]::Frame([ref]$sq, [ref]$w, [ref]$h)
    if ($px) {
        $TestUI.CamSeq = $sq
        if (-not $TestUI.CamBmp -or $TestUI.CamBmp.PixelWidth -ne $w -or $TestUI.CamBmp.PixelHeight -ne $h) { $TestUI.CamBmp = [Windows.Media.Imaging.WriteableBitmap]::new($w, $h, 96, 96, [Windows.Media.PixelFormats]::Bgr32, $null); $TestUI.CamImg.Source = $TestUI.CamBmp }
        $TestUI.CamBmp.WritePixels([Windows.Int32Rect]::new(0, 0, $w, $h), $px, $w * 4, 0)
        if ($TestUI.CamMsg.Text) { $TestUI.CamMsg.Text = '' }
        return
    }
    $d = [_OlivM.CamProxy]::Diag()
    $st = [_OlivM.CamProxy]::State()
    # processus d'aperçu arrêté seul : plantage (pilote de la caméra) ou lancement impossible ; l'application continue
    if ($st -ge 3) {
        $TestUI.CamEnd = $true; $TestUI.CamImg.Source = $null; $code = [_OlivM.CamProxy]::ExitCode()
        if ($st -eq 3) { $TestUI.CamMsg.Text = 'L''aperçu de la caméra s''est arrêté (pilote de la caméra).'; Write-UiLog ('Webcam : l''aperçu s''est arrêté (pilote de la caméra, code 0x{0:X8}) ; application non touchée.' -f $code) 'WARN' }
        else { $TestUI.CamMsg.Text = 'Aperçu impossible : le processus d''aperçu n''a pas pu démarrer.'; Write-UiLog ('Webcam : processus d''aperçu non démarré (code 0x{0:X8}).' -f $code) 'WARN' }
        return
    }
    if ($d -and $d -ne 'démarrage' -and -not $TestUI.CamImg.Source -and $TestUI.CamMsg.Text -notlike 'Aperçu impossible*') { $TestUI.CamMsg.Text = "Aperçu impossible : $d"; Write-UiLog "Webcam : aperçu impossible ($d)." 'WARN' }
}
