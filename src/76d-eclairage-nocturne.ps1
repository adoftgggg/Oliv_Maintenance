# ---------- Éclairage nocturne : fenêtre de l'application (activation, intensité, planification), comme Paramètres > Écran.
# Réglage enregistré par Windows dans 2 valeurs binaires du CloudStore du compte (état et réglages), format décrit par la
# bibliothèque libre sem-reg (MIT / Apache 2.0, module cloud_store::night_light) : en-tête « CB » avec horodatage Unix
# (toujours supérieur au précédent, sinon Windows annule la modification), puis champs balisés. Écrits réglages d'abord,
# état ensuite (comme Windows). Valeur illisible : rien n'est écrit, la page de Windows est proposée.
$NlBase = 'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\CloudStore\Store\DefaultAccount\Current\default$windows.data.bluelightreduction.'
$NlStateKey = $NlBase + 'bluelightreductionstate\windows.data.bluelightreduction.bluelightreductionstate'
$NlSetKey = $NlBase + 'settings\windows.data.bluelightreduction.settings'
$NlUI = @{}
# lecteur d'octets : position, constante attendue, entier VLQ (7 bits par octet, petit-boutiste)
function New-NlReader([byte[]]$B) { @{ B = $B; I = 0; Empty = $false } }
function Test-NlConst($R, [byte[]]$C) {
    if ($R.I + $C.Length -gt $R.B.Length) { return $false }
    for ($k = 0; $k -lt $C.Length; $k++) { if ($R.B[$R.I + $k] -ne $C[$k]) { return $false } }
    $R.I += $C.Length; $true
}
function Read-NlVlq($R) {
    [uint64]$v = 0; $sh = 0
    while ($R.I -lt $R.B.Length) { $x = $R.B[$R.I]; $R.I++; $v = $v -bor ([uint64]($x -band 0x7F) -shl $sh); if (-not ($x -band 0x80)) { return $v }; $sh += 7 }
    throw 'valeur tronquée'
}
function Add-NlVlq($L, [uint64]$V) { do { $x = [byte]($V -band 0x7F); $V = $V -shr 7; if ($V) { $x = $x -bor 0x80 }; $L.Add($x) } while ($V) }
function Read-NlZero($R) { if ($R.I -lt $R.B.Length -and $R.B[$R.I] -eq 0) { $R.I++ } }
# en-tête : 43 42 01 00 0a 02 01 00 2a 06 <secondes Unix VLQ> 2a 2b 0e <taille du corps VLQ> 43 42 01
function Read-NlPrologue($R) {
    if (-not (Test-NlConst $R ([byte[]](0x43, 0x42, 0x01)))) { throw 'en-tête inattendu' }
    Read-NlZero $R
    if (-not (Test-NlConst $R ([byte[]](0x0a)))) { throw 'en-tête inattendu' }
    [void](Test-NlConst $R ([byte[]](0x02, 0x01))); Read-NlZero $R
    # valeur sans contenu (réglage jamais modifié sur ce compte) : « 2a 2a » sans horodatage, ou « 26 <horodatage> » ; réglages
    # par défaut de Windows (éteint, 4000 K, 21:00 - 07:00), réécrits complets à la 1re modification
    if (Test-NlConst $R ([byte[]](0x2a, 0x2a))) { $R.Empty = $true; return [uint32]0 }
    if (Test-NlConst $R ([byte[]](0x26))) { $s0 = Read-NlVlq $R; $R.Empty = $true; return [uint32]$s0 }
    if (-not (Test-NlConst $R ([byte[]](0x2a, 0x06)))) { throw 'format de l''en-tête inconnu' }
    $sec = Read-NlVlq $R
    if (-not (Test-NlConst $R ([byte[]](0x2a, 0x2b, 0x0e)))) { throw 'en-tête inattendu' }
    [void](Read-NlVlq $R); [void](Test-NlConst $R ([byte[]](0x43, 0x42, 0x01)))
    [uint32]$sec
}
function New-NlValue([uint32]$PrevSec, $Body, [int]$Step = 2) {
    $now = [uint32][DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); $sec = [math]::Max([uint64]$now, [uint64]$PrevSec + $Step)
    $l = [Collections.Generic.List[byte]]::new()
    foreach ($x in 0x43, 0x42, 0x01, 0x00, 0x0a, 0x02, 0x01, 0x00, 0x2a, 0x06) { $l.Add([byte]$x) }
    Add-NlVlq $l $sec
    foreach ($x in 0x2a, 0x2b, 0x0e) { $l.Add([byte]$x) }
    Add-NlVlq $l ([uint64]$Body.Count)
    foreach ($x in 0x43, 0x42, 0x01) { $l.Add([byte]$x) }
    $l.AddRange([byte[]]$Body.ToArray()); [byte[]]$l.ToArray()
}
function Read-NlTime($R) {
    $h = 0; $m = 0
    if (Test-NlConst $R ([byte[]](0x0e))) { $h = [int]$R.B[$R.I]; $R.I++ }
    if (Test-NlConst $R ([byte[]](0x2e))) { $m = [int]$R.B[$R.I]; $R.I++ }
    @($h, $m)
}
function Add-NlTime($L, $T) { if ($T[0]) { $L.Add([byte]0x0e); $L.Add([byte]$T[0]) }; if ($T[1]) { $L.Add([byte]0x2e); $L.Add([byte]$T[1]) } }
function Get-NightLight {
    $sb = Get-RegValue $NlStateKey 'Data'; $tb = Get-RegValue $NlSetKey 'Data'
    if (-not ($sb -is [byte[]]) -or -not ($tb -is [byte[]])) { throw 'réglage jamais créé sur ce compte (ouvrir une fois Paramètres > Écran > Éclairage nocturne)' }
    $r = New-NlReader $sb; $ssec = Read-NlPrologue $r; Read-NlZero $r
    $on = (-not $r.Empty) -and (Test-NlConst $r ([byte[]](0x10, 0x00)))
    $q = New-NlReader $tb; $tsec = Read-NlPrologue $q
    if ($q.Empty) { return @{ On = $on; StateSec = $ssec; SetSec = $tsec; Sched = $false; Explicit = $true; Start = @(21, 0); End = @(7, 0); Temp = 4000; Sunset = @(0, 0); Sunrise = @(0, 0); Preview = $false } }
    Read-NlZero $q
    $sch = Test-NlConst $q ([byte[]](0x02, 0x01))
    $exp = Test-NlConst $q ([byte[]](0xc2, 0x0a, 0x00))
    $st = @(21, 0); $en = @(7, 0)
    if (Test-NlConst $q ([byte[]](0xca, 0x14))) { $st = Read-NlTime $q }; Read-NlZero $q
    if (Test-NlConst $q ([byte[]](0xca, 0x1e))) { $en = Read-NlTime $q }; Read-NlZero $q
    $temp = 4000
    if (Test-NlConst $q ([byte[]](0xcf, 0x28))) { $z = Read-NlVlq $q; $temp = [int]$(if ($z -band 1) { -bnot ($z -shr 1) } else { $z -shr 1 }) }
    $ss = @(0, 0); $sr = @(0, 0)
    if (Test-NlConst $q ([byte[]](0xca, 0x32))) { $ss = Read-NlTime $q }; Read-NlZero $q
    if (Test-NlConst $q ([byte[]](0xca, 0x3c))) { $sr = Read-NlTime $q }; Read-NlZero $q
    $pv = Test-NlConst $q ([byte[]](0xc2, 0x46, 0x01))
    @{ On = $on; StateSec = $ssec; SetSec = $tsec; Sched = $sch; Explicit = $exp; Start = $st; End = $en; Temp = $temp; Sunset = $ss; Sunrise = $sr; Preview = $pv }
}
function Save-NightLight($N, [bool]$Settings, [bool]$State, [int]$Step = 2) {
    if ($Settings) {
        $b = [Collections.Generic.List[byte]]::new(); $b.Add(0)
        if ($N.Sched) { $b.Add(0x02); $b.Add(0x01) }
        if ($N.Explicit) { $b.Add(0xc2); $b.Add(0x0a); $b.Add(0x00) }
        $b.Add(0xca); $b.Add(0x14); Add-NlTime $b $N.Start; $b.Add(0)
        $b.Add(0xca); $b.Add(0x1e); Add-NlTime $b $N.End; $b.Add(0)
        $b.Add(0xcf); $b.Add(0x28); Add-NlVlq $b ([uint64]([int64]$N.Temp -shl 1))
        $b.Add(0xca); $b.Add(0x32); Add-NlTime $b $N.Sunset; $b.Add(0)
        $b.Add(0xca); $b.Add(0x3c); Add-NlTime $b $N.Sunrise; $b.Add(0)
        if ($N.Preview) { $b.Add(0xc2); $b.Add(0x46); $b.Add(0x01) }
        foreach ($i in 1..4) { $b.Add(0) }
        Set-RegValue $NlSetKey 'Data' (New-NlValue $N.SetSec $b $Step) 'Binary'
    }
    if ($State) {
        $b = [Collections.Generic.List[byte]]::new(); $b.Add(0)
        if ($N.On) { $b.Add(0x10); $b.Add(0x00) }
        $b.Add(0xd0); $b.Add(0x0a); $b.Add(0x02)
        $b.Add(0xc6); $b.Add(0x14); Add-NlVlq $b ([uint64][DateTime]::UtcNow.ToFileTimeUtc())
        foreach ($i in 1..4) { $b.Add(0) }
        Set-RegValue $NlStateKey 'Data' (New-NlValue $N.StateSec $b) 'Binary'
    }
}
# intensité 0 à 100 % <-> température 6500 K (rien) à 1200 K (le plus chaud), comme le curseur de Windows
function ConvertTo-NlPct([int]$K) { [int][math]::Round(100 * (6500 - $K) / 5300) }
function ConvertTo-NlKelvin([int]$P) { [int][math]::Round(6500 - 5300 * $P / 100) }
function Show-NightLightWindow {
    if (-not (Test-SameUser 'Éclairage nocturne' 'Paramètres > Système > Écran > Éclairage nocturne')) { return }
    $n = $null; try { $n = Get-NightLight } catch {
        Write-UiLog "Éclairage nocturne illisible : $($_.Exception.Message)" 'WARN'
        Show-Info "Réglage de l'éclairage nocturne illisible ($($_.Exception.Message)) : réglage dans Paramètres de Windows." 'Warn'
        try { Start-Process 'ms-settings:nightlight' } catch { Write-Ignored 'Éclairage nocturne' $_ }; return }
    if ($NlUI.Win -and $NlUI.Win.IsVisible) { $NlUI.Win.Activate(); return }
    $w = [Windows.Window]::new(); $w.Title = 'Oliv_Maintenance - Éclairage nocturne'; $w.Width = 520; $w.SizeToContent = 'Height'; $w.ResizeMode = 'NoResize'
    $w.Resources.MergedDictionaries.Add($Window.Resources); $w.SetResourceReference([Windows.Window]::BackgroundProperty, 'BgBrush'); $w.SetResourceReference([Windows.Window]::ForegroundProperty, 'FgBrush')
    $w.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI'); $w.FontSize = 13
    if ($AppIcon) { $w.Icon = $AppIcon }
    # contenu posé avant la barre de titre de l'application (Set-ChildWindow l'enveloppe ; avant : contenu posé après, barre
    # de titre et bouton de fermeture remplacés)
    # 2.0 b21 : en-tête comme les pages (titre, rôle) ; réglages en dessous, reconstruits par Update-NightLightWindow
    $root = [Windows.Controls.StackPanel]::new(); $root.Margin = New-Thickness 18 14 18 18; $w.Content = $root
    [void]$root.Children.Add((New-WinHeader 'Éclairage nocturne' 'Couleurs plus chaudes le soir pour moins fatiguer les yeux : intensité et horaires.'))
    $sp = [Windows.Controls.StackPanel]::new(); [void]$root.Children.Add($sp)
    Set-ChildWindow $w ''
    $NlUI.Win = $w; $NlUI.N = $n; $NlUI.Body = $sp
    Update-NightLightWindow
    $w.Show()
}
function Update-NightLightWindow {
    $sp = $NlUI.Body; $n = $NlUI.N; $sp.Children.Clear()
    $row = { param($Txt, $Ctl, [string]$Tip)
        $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(6); $b.Padding = New-Thickness 14 10 14 10; $b.Margin = New-Thickness 0 0 0 4; $b.BorderThickness = New-Thickness 1 1 1 1
        $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
        $g = [Windows.Controls.Grid]::new(); foreach ($x in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($x -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
        $t = New-Text $Txt; $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'Wrap'; $t.ToolTip = $Tip; [void]$g.Children.Add($t)
        [Windows.Controls.Grid]::SetColumn($Ctl, 1); [void]$g.Children.Add($Ctl); $b.Child = $g; [void]$sp.Children.Add($b); $t }
    # 2.0 b22 : titre et rôle dans l'en-tête de la fenêtre (New-WinHeader) : plus de 2e titre ici
    $tg = New-Toggle ([bool]($n.On))
    $tg.Add_Click({ param($s, $e) $NlUI.N.On = [bool]$s.IsChecked; Save-NightLightSafe $false $true })
    [void](& $row $(if ($n.On) { 'Activé maintenant' } else { 'Désactivé maintenant' }) $tg '')
    $sl = [Windows.Controls.Slider]::new(); $sl.Minimum = 0; $sl.Maximum = 100; $sl.Width = 200; $sl.Value = ConvertTo-NlPct $n.Temp; $sl.IsMoveToPointEnabled = $true; $sl.VerticalAlignment = 'Center'
    # 2.0 b22 : pourcentage suivi en direct ; aperçu à l'écran pendant le réglage (champ « aperçu » des réglages, comme le
    # curseur de Windows : teinte montrée même éclairage désactivé), au plus une écriture par seconde (horodatage de
    # Windows à la seconde, toujours croissant) ; réglage définitif au relâchement (avant : au relâchement seulement, sans
    # aperçu ni pourcentage à jour)
    $lb = & $row ('Intensité  ({0} %)' -f (ConvertTo-NlPct $n.Temp)) $sl 'Plus à droite = plus chaud (orangé).'
    $sl.Tag = $lb
    if (-not $NlUI.PvTimer) { $NlUI.PvTimer = [Windows.Threading.DispatcherTimer]::new(); $NlUI.PvTimer.Interval = [TimeSpan]::FromMilliseconds(150); $NlUI.PvTimer.Add_Tick({ Invoke-NlPreviewTick }) }
    $sl.Add_ValueChanged({ param($s, $e) $s.Tag.Text = 'Intensité  ({0} %)' -f [int]$s.Value; $NlUI.PvVal = [int]$s.Value; if ($s.IsMouseCaptureWithin -or $s.IsKeyboardFocusWithin) { $NlUI.PvTimer.Stop(); $NlUI.PvTimer.Start() } })
    $sl.Add_PreviewMouseLeftButtonUp({ param($s, $e) Complete-NlPreview ([int]$s.Value) })
    $sl.Add_KeyUp({ param($s, $e) Complete-NlPreview ([int]$s.Value) })
    $ps = New-Toggle ([bool]($n.Sched))
    $ps.Add_Click({ param($s, $e) $NlUI.N.Sched = [bool]$s.IsChecked; if ($NlUI.N.Sched -and -not $NlUI.N.Explicit -and $NlUI.N.Sunset[0] -eq 0 -and $NlUI.N.Sunrise[0] -eq 0) { $NlUI.N.Explicit = $true }; Save-NightLightSafe $true $false; Update-NightLightWindow })
    [void](& $row 'Planifier l''éclairage nocturne' $ps '')
    if ($n.Sched) {
        $mp = [Windows.Controls.StackPanel]::new(); $mp.Orientation = 'Horizontal'
        foreach ($o in @(@($false, 'Coucher au lever du soleil'), @($true, 'Heures choisies'))) {
            $b = New-Button $o[1] $(if ([bool]$o[0] -eq [bool]$n.Explicit) { 'PrimaryBtn' } else { 'ActionBtn' }); $b.Height = 28; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 6 0 0 0; $b.Tag = $o[0]
            if (-not $o[0]) { $b.ToolTip = 'Selon la position du PC (localisation de Windows activée)' }
            $b.Add_Click({ param($s, $e) $NlUI.N.Explicit = [bool]$s.Tag; Save-NightLightSafe $true $false; Update-NightLightWindow }); [void]$mp.Children.Add($b)
        }
        [void](& $row 'Mode' $mp '')
        if ($n.Explicit) {
            $hrs = @(0..23 | ForEach-Object { $h = $_; 0, 15, 30, 45 | ForEach-Object { @{ L = '{0:00}:{1:00}' -f $h, $_; V = '{0}:{1}' -f $h, $_ } } })
            foreach ($k in @(@('Start', 'Allumer à'), @('End', 'Éteindre à'))) {
                $cur = '{0}:{1}' -f $n[$k[0]][0], $n[$k[0]][1]
                if (-not ($hrs | Where-Object { $_.V -eq $cur })) { $hrs += @{ L = '{0:00}:{1:00}' -f $n[$k[0]][0], $n[$k[0]][1]; V = $cur } }
                $pb = New-PickBox $hrs $cur { param($V, $K) $p = "$V" -split ':'; $NlUI.N[$K] = @([int]$p[0], [int]$p[1]); Save-NightLightSafe $true $false; Update-NightLightWindow } $k[0] 120
                [void](& $row $k[1] $pb '')
            }
        } elseif (-not ($n.Sunset[0] -or $n.Sunrise[0])) {
            $x = New-Text 'Heures du soleil inconnues : activer la localisation de Windows (Paramètres > Confidentialité > Localisation).' 'Muted'; $x.TextWrapping = 'Wrap'; $x.Margin = New-Thickness 4 4 4 0; [void]$sp.Children.Add($x)
        } else {
            $x = New-Text ('Coucher du soleil {0:00}:{1:00}, lever {2:00}:{3:00}.' -f $n.Sunset[0], $n.Sunset[1], $n.Sunrise[0], $n.Sunrise[1]) 'Muted'; $x.Margin = New-Thickness 4 4 4 0; [void]$sp.Children.Add($x)
        }
    }
}
# aperçu : intensité écrite avec le champ « aperçu » (au plus 1 fois par seconde), sans relecture ni journal
function Invoke-NlPreviewTick {
    $NlUI.PvTimer.Stop(); if ($null -eq $NlUI.PvVal -or -not $NlUI.N) { return }
    if ($NlUI.PvAt -and ([DateTime]::UtcNow - $NlUI.PvAt).TotalMilliseconds -lt 1000) { $NlUI.PvTimer.Start(); return }
    try {
        $NlUI.N.Temp = ConvertTo-NlKelvin $NlUI.PvVal; $NlUI.N.Preview = $true
        Save-NightLight $NlUI.N $true $false 1; $NlUI.N.SetSec = (Get-NightLight).SetSec; $NlUI.PvAt = [DateTime]::UtcNow
    } catch { Write-Ignored 'Éclairage nocturne (aperçu)' $_ }
}
function Complete-NlPreview([int]$Pct) {
    if ($NlUI.PvTimer) { $NlUI.PvTimer.Stop() }; $NlUI.PvVal = $null
    $NlUI.N.Temp = ConvertTo-NlKelvin $Pct; $NlUI.N.Preview = $false
    Save-NightLightSafe $true $false
}
function Save-NightLightSafe([bool]$Settings, [bool]$State) {
    try {
        Save-NightLight $NlUI.N $Settings $State
        # relu : horodatages à jour pour l'écriture suivante, et contrôle que Windows a gardé le réglage ; attente de
        # 300 ms sans figer l'interface, fenêtre désactivée pendant ce temps (pas de 2e écriture en même temps)
        $w = $NlUI.Win; if ($w) { $w.IsEnabled = $false }
        try { Wait-UiDelay 300 } finally { if ($w) { $w.IsEnabled = $true } }
        $chk = Get-NightLight; $NlUI.N.StateSec = $chk.StateSec; $NlUI.N.SetSec = $chk.SetSec
        Write-UiLog ('Éclairage nocturne : {0}, intensité {1} %, planification {2}.' -f $(if ($NlUI.N.On) { 'activé' } else { 'désactivé' }), (ConvertTo-NlPct $NlUI.N.Temp), $(if ($NlUI.N.Sched) { 'active' } else { 'inactive' })) 'OK'
    } catch { Write-UiLog "Éclairage nocturne : $($_.Exception.Message)" 'ERROR'; Show-Info "Modification impossible : $($_.Exception.Message)" 'Error' }
    if ($NlUI.Win) { Update-NightLightWindow }
}
