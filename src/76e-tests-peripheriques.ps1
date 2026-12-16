# ---------- Onglet Périphériques, carte Tests : manettes, micro, webcam, clavier (fenêtres de l'application)
$TestUI = @{}
function New-TestCard {
    $c = New-Card 'Tests' '' ([string][char]0xE9D5)
    $wp = [Windows.Controls.WrapPanel]::new(); $wp.Margin = New-Thickness 38 0 10 10; [void]$c.Body.Children.Add($wp)
    foreach ($t in @(@('Manettes', 0xE7FC, { Show-PadTest }, 'Boutons, sticks et gâchettes en direct (manettes Xbox et autres)'),
                     @('Micro', 0xE720, { Show-MicTest }, 'Niveau du micro en direct'),
                     @('Webcam', 0xE714, { Show-CamTest }, 'Caméras détectées, autorisation, applications qui l''ont utilisée, aperçu'),
                     @('Clavier', 0xE765, { Show-KeyTest }, 'Touches appuyées sur un clavier AZERTY affiché'))) {
        $b = New-Button ''; $b.Height = 34; $b.Padding = New-Thickness 12 0 14 0; $b.Margin = New-Thickness 0 0 8 6; $b.ToolTip = $t[3]
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
        $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char]$t[1]; $ic.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ic.Margin = New-Thickness 0 1 8 0; $ic.VerticalAlignment = 'Center'
        $tx = [Windows.Controls.TextBlock]::new(); $tx.Text = $t[0]; $tx.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tx); $b.Content = $sp; $b.Tag = $t[2]
        $b.Add_Click({ param($s, $e) try { & $s.Tag } catch { Write-UiLog "Test : $($_.Exception.Message)" 'ERROR'; Show-Info "Test impossible : $($_.Exception.Message)" 'Error' } })
        [void]$wp.Children.Add($b)
    }
    # colonne de gauche, sous la carte Écrans
    $c.Card.Margin = New-Thickness 0 14 0 0; [void]$Ui.HwLeft.Children.Add($c.Card)
}
# périphérique absent : même message pour tous les tests (manette, micro, webcam), fenêtre de test non ouverte
function Show-NoDevice([string]$Text) { Write-UiLog ($Text -replace '\.$', '') 'INFO'; Show-Info $Text 'Info' }
# fenêtre de test : titre, corps, fermeture qui arrête le minuteur et appelle OnClose
function New-TestWindow([string]$Title, [int]$Width, [scriptblock]$OnClose) {
    $w = [Windows.Window]::new(); $w.Title = "Oliv_Maintenance - $Title"; $w.Width = $Width; $w.SizeToContent = 'Height'; $w.ResizeMode = 'NoResize'
    $w.Resources.MergedDictionaries.Add($Window.Resources); $w.SetResourceReference([Windows.Window]::BackgroundProperty, 'BgBrush'); $w.SetResourceReference([Windows.Window]::ForegroundProperty, 'FgBrush')
    $w.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI'); $w.FontSize = 13; if ($AppIcon) { $w.Icon = $AppIcon }
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Margin = New-Thickness 18 14 18 18; $w.Content = $sp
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
# les 40 ms ; boutons allumés quand appuyés, axes en barres (centre = 50 %)
$PadXNames = @(@(0x1000, 'A'), @(0x2000, 'B'), @(0x4000, 'X'), @(0x8000, 'Y'), @(0x0100, 'LB'), @(0x0200, 'RB'), @(0x0020, 'View'), @(0x0010, 'Menu'), @(0x0040, 'Stick G'), @(0x0080, 'Stick D'), @(0x0001, 'Haut'), @(0x0002, 'Bas'), @(0x0004, 'Gauche'), @(0x0008, 'Droite'))
function Show-PadTest {
    if ($TestUI.Pad -and $TestUI.Pad.W.IsVisible) { $TestUI.Pad.W.Activate(); return }
    $n = 0; try { $n = @([_OlivM.Pads]::Read()).Count } catch { $n = 0 }
    if (-not $n) { Show-NoDevice 'Aucune manette branchée sur ce poste.'; return }
    $t = New-TestWindow 'Test des manettes' 620 $null; $TestUI.Pad = $t; $TestUI.PadSig = $null
    $t.Timer.Interval = [TimeSpan]::FromMilliseconds(40)
    $t.Timer.Add_Tick({ Update-PadTest })
    Update-PadTest; $t.Timer.Start(); $t.W.Show()
}
function Update-PadTest {
    $t = $TestUI.Pad; $b = $t.Body
    $pads = @(); try { $pads = @([_OlivM.Pads]::Read() | ForEach-Object { $p = "$_" -split '\|'; @{ Src = $p[0]; I = $p[1]; N = $p[2]; Btn = [long]$p[3]; Ax = @($p[4] -split ',' | ForEach-Object { [int]$_ }); Nb = $(if ($p.Count -gt 5) { [int]$p[5] } else { 0 }) } }) } catch { $pads = @() }
    $sig = (@($pads | ForEach-Object { "$($_.Src)$($_.I)" }) -join ',')
    if ($sig -ne $TestUI.PadSig) {
        $TestUI.PadSig = $sig; $b.Children.Clear(); $TestUI.PadW = @{}
        if (-not $pads.Count) { $x = New-TT 'Manette débranchée : la rebrancher (ou la rallumer en Bluetooth), elle réapparaît ici automatiquement.' 'Muted'; $x.TextWrapping = 'Wrap'; [void]$b.Children.Add($x); return }
        foreach ($p in $pads) {
            $h = New-TT $p.N; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 6 0 6; [void]$b.Children.Add($h)
            $wp = [Windows.Controls.WrapPanel]::new(); [void]$b.Children.Add($wp); $bl = @()
            $names = $(if ($p.Src -eq 'X') { $PadXNames } else { @(1..[math]::Max([int]1, [math]::Min([int]32, $p.Nb)) | ForEach-Object { ,@(([long]1 -shl ($_ - 1)), "$_") }) })
            foreach ($nm in $names) {
                $bd = [Windows.Controls.Border]::new(); $bd.MinWidth = 44; $bd.Height = 30; $bd.Margin = New-Thickness 0 0 6 6; $bd.CornerRadius = [Windows.CornerRadius]::new(15); $bd.Padding = New-Thickness 10 0 10 0; $bd.BorderThickness = New-Thickness 1 1 1 1
                $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush')
                $tx = New-TT $nm[1]; $tx.HorizontalAlignment = 'Center'; $tx.VerticalAlignment = 'Center'; $bd.Child = $tx; [void]$wp.Children.Add($bd); $bl += @{ M = [long]$nm[0]; B = $bd; T = $tx; Seen = $false }
            }
            $axN = $(if ($p.Src -eq 'X') { @('Stick G horizontal', 'Stick G vertical', 'Stick D horizontal', 'Stick D vertical', 'Gâchette G', 'Gâchette D') } else { @('X', 'Y', 'Z', 'R', 'U', 'V') })
            $al = @()
            for ($i = 0; $i -lt $p.Ax.Count; $i++) {
                $g = [Windows.Controls.DockPanel]::new(); $g.Margin = New-Thickness 0 2 0 2
                $l = New-TT $axN[$i] 'Muted'; $l.Width = 150; [void]$g.Children.Add($l)
                $v = New-TT ''; $v.Width = 46; $v.TextAlignment = 'Right'; [Windows.Controls.DockPanel]::SetDock($v, 'Right'); $g.Children.Insert(0, $v)
                $bar = New-TestBar 360 8; $bar.VerticalAlignment = 'Center'; [void]$g.Children.Add($bar); [void]$b.Children.Add($g); $al += @{ Bar = $bar; V = $v }
            }
            $TestUI.PadW["$($p.Src)$($p.I)"] = @{ Btn = $bl; Ax = $al }
        }
        $n = New-TT 'Bouton encadré en vert : déjà testé. Sticks au repos : barres vers 50 %.' 'Muted'; $n.Margin = New-Thickness 0 10 0 0; [void]$b.Children.Add($n)
    }
    foreach ($p in $pads) {
        $w = $TestUI.PadW["$($p.Src)$($p.I)"]; if (-not $w) { continue }
        foreach ($x in $w.Btn) {
            $on = ($p.Btn -band $x.M) -ne 0; if ($on) { $x.Seen = $true }
            $x.B.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($on) { 'AccentBrush' } else { 'PanelBrush' }))
            $x.T.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($on) { 'OnAccentBrush' } else { 'FgBrush' }))
            $x.B.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($x.Seen) { 'OkFgBrush' } else { 'LineBrush' }))
        }
        for ($i = 0; $i -lt [math]::Min($w.Ax.Count, $p.Ax.Count); $i++) { $w.Ax[$i].Bar.Child.Width = [math]::Max([double]0, [math]::Min([double]360, 3.6 * $p.Ax[$i])); $w.Ax[$i].V.Text = "$($p.Ax[$i]) %" }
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
