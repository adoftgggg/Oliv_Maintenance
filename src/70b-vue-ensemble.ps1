# ---------- Accueil, vue d'ensemble : une carte par besoin du poste (mises à jour Windows, constructeur, logiciels,
# nettoyage, performances, état du poste), état en une ligne colorée et l'action qui y répond. Mode Simple (sélecteur de
# l'en-tête) : Accueil = cette vue d'ensemble seule, et le Journal ; mode Expert (2.0) : tous les onglets, vue d'ensemble en
# tête de l'Accueil puis moniteur d'activité et cartes détaillées. Choix enregistré dans HKCU\Software\Oliv_Maintenance\Affichage (valeur Mode, gardé aux mises à jour)
$OvUI = @{ Cards = @{}; Mode = 'Expert' }
$OvRegKey = 'HKCU\Software\Oliv_Maintenance\Affichage'
# nettoyage en un clic : tout ce qui est mesuré, sauf ce qui n'a pas de retour arrière ou sert encore (corbeilles,
# Windows.old, points de restauration, captures de Recall) et le préchargement (Prefetch : démarrages plus lents ensuite)
$OvCleanSkip = @('Recycle', 'WindowsOld', 'RestorePoints', 'RecallData', 'Prefetch')
# onglets du mode Simple
$OvSimplePages = @('Info', 'Log', 'Settings')
# pages sans onglet : Journal, ouvert par l'icône de l'en-tête
$NoTabPages = @('Log')

function Format-OvAge($T) {
    if (-not $T) { return '' }
    try { $d = [DateTime]$T } catch { return '' }
    $m = [int][math]::Floor(([DateTime]::Now - $d).TotalMinutes)
    if ($m -lt 1) { 'à l''instant' } elseif ($m -lt 60) { "il y a $m min" } elseif ($m -lt 1440) { 'il y a {0} h' -f [math]::Floor($m / 60) } else { $j = [math]::Floor($m / 1440); 'il y a {0} {1}' -f $j, (Get-Plural $j 'jour' 'jours') }
}
# éléments du nettoyage en un clic : mesurés, non vides, hors liste écartée
function Get-OvCleanId([string[]]$Ids, $Sizes, [string[]]$Skip) {
    @($Ids | Where-Object { $_ -and $Skip -notcontains $_ -and $Sizes.ContainsKey($_) -and [double]$Sizes[$_] -gt 0 })
}
# calculs coûteux de la vue d'ensemble (réglages à revoir, logiciels à mettre à jour) : refaits au plus toutes les 5 s
# (avant : à chaque seconde sur l'Accueil, plusieurs passes sur toutes les lignes de réglage)
function Get-OvCached([string]$Name, [scriptblock]$Calc) {
    $c = $OvUI.Cache; if (-not $c) { $c = @{}; $OvUI.Cache = $c }
    $e = $c[$Name]; $now = [DateTime]::UtcNow
    if ($e -and ($now - $e.T).TotalSeconds -lt 5) { return , $e.V }
    $v = @(& $Calc); $c[$Name] = @{ T = $now; V = $v }
    , $v
}
# réglages de l'optimisation en un clic : conseillés (pastilles vertes), comme dans les onglets ; les orange dépendent de l'usage
function Get-OvPerfTarget {
    @(Get-RecTarget @('V') | Where-Object { -not $TweakDataLoss.ContainsKey("$($_.Row.Tweak.Id)") })
}

# ---------- cartes
# 2.0 (maquette) : « Entretien du poste », une carte par besoin (pastille de l'icône colorée selon l'état, titre, état en
# une ligne colorée, action à droite ; précision au survol). Clic sur la carte : détail dans l'onglet de la fonction. Verdict
# du poste (anneau, Tout vérifier, Tout corriger) en tête de l'Accueil, à droite de la fiche du poste.
function New-OvCard([string]$Key, [string]$Title, [int]$Glyph, [string]$Page) {
    $bd = [Windows.Controls.Border]::new(); $bd.Style = $Window.FindResource('Panel'); $bd.Padding = New-Thickness 16 14 14 14; $bd.Margin = New-Thickness 6 0 6 12
    $bd.Cursor = [Windows.Input.Cursors]::Hand; $bd.Tag = $Page
    $bd.Add_MouseEnter({ param($s, $e) $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') })
    $bd.Add_MouseLeave({ param($s, $e) $s.ClearValue([Windows.Controls.Border]::BackgroundProperty) })
    $bd.Add_MouseLeftButtonUp({ param($s, $e) if (-not ($e.OriginalSource -is [Windows.DependencyObject] -and (Test-OvInButton $e.OriginalSource))) { Show-OvDetail "$($s.Tag)" } })
    Enable-KeyClick $bd { param($s) Show-OvDetail "$($s.Tag)" }
    $g = [Windows.Controls.Grid]::new(); $bd.Child = $g
    foreach ($w in 'Auto', '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $ib = [Windows.Controls.Border]::new(); $ib.Width = 42; $ib.Height = 42; $ib.CornerRadius = [Windows.CornerRadius]::new(21); $ib.Margin = New-Thickness 0 0 14 0; $ib.VerticalAlignment = 'Center'
    $ib.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BtnBrush')
    $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char]$Glyph; $ic.FontFamily = $FontIconUi; $ic.FontSize = 18; $ic.HorizontalAlignment = 'Center'; $ic.VerticalAlignment = 'Center'
    $ib.Child = $ic; [void]$g.Children.Add($ib)
    $st = [Windows.Controls.StackPanel]::new(); $st.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($st, 1); [void]$g.Children.Add($st)
    $ti = New-Text $Title 'Muted'; $ti.TextTrimming = 'CharacterEllipsis'; $ti.TextWrapping = 'NoWrap'; [void]$st.Children.Add($ti)
    $main = New-Text ''; $main.FontSize = 15; $main.FontWeight = [Windows.FontWeights]::SemiBold; $main.TextTrimming = 'CharacterEllipsis'; $main.TextWrapping = 'Wrap'; $main.MaxHeight = 42; $main.Margin = New-Thickness 0 2 0 0
    [void]$st.Children.Add($main)
    $btn = New-Button '' 'ActionBtn'; $btn.MinWidth = 0; $btn.Padding = New-Thickness 12 0 12 0; $btn.Margin = New-Thickness 10 0 0 0; $btn.VerticalAlignment = 'Center'; $btn.Tag = $Key; [Windows.Automation.AutomationProperties]::SetHelpText($btn, $Title)
    $btn.Add_Click({ param($s, $e) Invoke-OvAction "$($s.Tag)" }); [Windows.Controls.Grid]::SetColumn($btn, 2); [void]$g.Children.Add($btn)
    $OvUI.Cards[$Key] = @{ Card = $bd; Circle = $ib; Dot = $ic; Main = $main; Title = $ti; Btn = $btn; Sig = '' }
    $bd
}# clic dans le bouton d'une tuile : action seule, pas d'ouverture du détail
function Test-OvInButton([Windows.DependencyObject]$El) {
    $n = 0; while ($El -and $n -lt 12) { if ($El -is [Windows.Controls.Button]) { return $true }; $El = [Windows.Media.VisualTreeHelper]::GetParent($El); $n++ }
    $false
}
# glyphe et couleurs d'un niveau d'état (tuiles et en-tête) : glyphe, texte, fond de pastille
$OvLevel = @{
    ok = @(0xE73E, 'OkFgBrush', 'OkBgBrush'); warn = @(0xE7BA, 'WarnFgBrush', 'WarnBgBrush'); err = @(0xEA39, 'ErrFgBrush', 'ErrBgBrush')
    busy = @(0xE895, 'AccentBrush', 'AccentSoftBrush'); idle = @(0xE9CE, 'MutedBrush', 'BtnBrush')
}
# anneau du verdict : arc depuis le haut, sens horaire, part Frac du cercle de centre (C, C) et de rayon R (tracé SVG)
function Get-RingPath([double]$Frac, [double]$C, [double]$R) {
    $f = [math]::Max([double]0, [math]::Min([double]1, $Frac)); $ic = [Globalization.CultureInfo]::InvariantCulture
    if ($f -le 0) { return '' }
    # cercle complet : 2 demi-arcs (un arc seul de même départ et arrivée ne trace rien)
    if ($f -ge 0.9999) { return [string]::Format($ic, 'M {0:0.##},{1:0.##} A {2:0.##},{2:0.##} 0 1 1 {0:0.##},{3:0.##} A {2:0.##},{2:0.##} 0 1 1 {0:0.##},{1:0.##}', $C, $C - $R, $R, $C + $R) }
    $an = 2 * [math]::PI * $f
    [string]::Format($ic, 'M {0:0.##},{1:0.##} A {2:0.##},{2:0.##} 0 {3} 1 {4:0.##},{5:0.##}', $C, $C - $R, $R, $(if ($f -gt 0.5) { 1 } else { 0 }), ($C + $R * [math]::Sin($an)), ($C - $R * [math]::Cos($an)))
}
# place de N tuiles sur Cols colonnes : « ligne/colonne/largeur » en sixièmes ; la dernière ligne remplit toute la largeur
# (avant : une tuile seule en bas à gauche quand le pilote graphique est affiché)
function Get-OvPlace([int]$N, [int]$Cols) {
    for ($i = 0; $i -lt $N; $i++) {
        $r = [int][math]::Floor($i / $Cols); $in = [int][math]::Min([double]$Cols, [double]($N - $r * $Cols)); $w = [int](6 / $in)
        '{0}/{1}/{2}' -f $r, (($i - $r * $Cols) * $w), $w
    }
}
function Set-OvGrid {
    $l = @($OvUI.Grid.Children | Where-Object { $_.Visibility -eq 'Visible' }); $p = @(Get-OvPlace $l.Count $OvUI.Cols)
    for ($i = 0; $i -lt $l.Count; $i++) { $v = $p[$i] -split '/'; [Windows.Controls.Grid]::SetRow($l[$i], [int]$v[0]); [Windows.Controls.Grid]::SetColumn($l[$i], [int]$v[1]); [Windows.Controls.Grid]::SetColumnSpan($l[$i], [int]$v[2]) }
}
function Initialize-Overview {
    if ($OvUI.Root) { return }
    # verdict du poste (en tête, à droite de la fiche) : anneau des besoins en ordre, verdict en une phrase, Tout vérifier,
    # Tout corriger
    $vc = [Windows.Controls.Border]::new(); $vc.Style = $Window.FindResource('Panel'); $vc.Padding = New-Thickness 22 18 22 18
    $vg = [Windows.Controls.Grid]::new(); $vc.Child = $vg
    foreach ($w in 'Auto', '*') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$vg.ColumnDefinitions.Add($cd) }
    $rg = [Windows.Controls.Grid]::new(); $rg.Width = 96; $rg.Height = 96; $rg.Margin = New-Thickness 0 0 22 0; $rg.VerticalAlignment = 'Center'; [void]$vg.Children.Add($rg)
    $re = [Windows.Shapes.Ellipse]::new(); $re.StrokeThickness = 9; $re.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, 'LineBrush'); [void]$rg.Children.Add($re)
    $ra = [Windows.Shapes.Path]::new(); $ra.StrokeThickness = 9; $ra.StrokeStartLineCap = 'Round'; $ra.StrokeEndLineCap = 'Round'; [void]$rg.Children.Add($ra)
    $rt = New-Text ''; $rt.FontSize = 20; $rt.FontWeight = [Windows.FontWeights]::SemiBold; $rt.HorizontalAlignment = 'Center'; $rt.VerticalAlignment = 'Center'; [void]$rg.Children.Add($rt)
    $hs = [Windows.Controls.StackPanel]::new(); $hs.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($hs, 1); [void]$vg.Children.Add($hs)
    $ht = New-Text 'Vue d''ensemble'; $ht.FontSize = 19; $ht.FontWeight = [Windows.FontWeights]::SemiBold; [void]$hs.Children.Add($ht)
    $OvUI.Head = New-Text '' 'Muted'; $OvUI.Head.Margin = New-Thickness 0 4 0 0; [void]$hs.Children.Add($OvUI.Head)
    $bw = [Windows.Controls.WrapPanel]::new(); $bw.Margin = New-Thickness 0 12 0 0; [void]$hs.Children.Add($bw)
    $all = New-Button 'Tout vérifier' 'PrimaryBtn'; $all.Margin = New-Thickness 0 0 8 4
    $all.ToolTip = 'Recherche les mises à jour (Windows, constructeur, logiciels), mesure l''espace à nettoyer et vérifie l''état du poste'
    $all.Add_Click({ Invoke-OvCheckAll }); [void]$bw.Children.Add($all); $OvUI.All = $all
    $fix = New-Button 'Tout corriger' 'ActionBtn'; $fix.Margin = New-Thickness 0 0 8 4; $fix.IsEnabled = $false
    $fix.ToolTip = 'Une seule fenêtre : cocher les actions à lancer (nettoyage, optimisation, mises à jour)'
    $fix.Add_Click({ Invoke-OvFixAll }); [void]$bw.Children.Add($fix); $OvUI.Fix = $fix
    $OvUI.Hero = @{ Arc = $ra; Text = $rt; Title = $ht }
    [void]$Ui.HeroGrid.Children.Add($vc); $OvUI.Verdict = $vc
    $hw = $Ui.HeroGrid.ActualWidth; Set-HeroLayout ($hw -gt 0 -and $hw -lt 760)
    # entretien du poste : une carte par besoin, sous le moniteur d'activité (processeur, mémoire, réseau, disque)
    $root = [Windows.Controls.StackPanel]::new(); $root.Tag = 'nocard'; $OvUI.Root = $root
    $st = New-Text 'Entretien du poste'; $st.FontSize = 15; $st.FontWeight = [Windows.FontWeights]::SemiBold; $st.Margin = New-Thickness 2 4 0 10; [void]$root.Children.Add($st)
    $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness -6 0 -6 6; $OvUI.Grid = $g; [void]$root.Children.Add($g)
    for ($i = 0; $i -lt 6; $i++) { [void]$g.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new()); [void]$g.RowDefinitions.Add([Windows.Controls.RowDefinition]::new()); $g.RowDefinitions[$i].Height = [Windows.GridLength]::Auto }; [void]$g.RowDefinitions.Add([Windows.Controls.RowDefinition]::new())
    foreach ($c in @(@('Wu', 'Mises à jour Windows', 0xE895, 'Info'), @('Oem', 'Pilotes et BIOS', 0xE896, 'Info'), @('Gpu', 'Pilote graphique', 0xE7F4, 'Info'), @('Soft', 'Logiciels', 0xE71D, 'Apps'),
                     @('Clean', 'Fichiers inutiles', 0xE74D, 'Maint'), @('Perf', 'Performances', 0xE945, 'Perf'), @('State', 'État du poste', 0xE9D9, 'State'))) {
        [void]$g.Children.Add((New-OvCard $c[0] $c[1] $c[2] $c[3]))
    }
    # affichée seulement avec une carte NVIDIA ou AMD (Update-Overview)
    $OvUI.Cards['Gpu'].Card.Visibility = 'Collapsed'
    # 3 colonnes, 2 sur une page étroite, 1 très étroite
    $OvUI.Cols = 3; Set-OvGrid
    $g.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 600) { 1 } elseif ($e.NewSize.Width -lt 920) { 2 } else { 3 }); if ($OvUI.Cols -ne $n) { $OvUI.Cols = $n; Set-OvGrid } })
    $sp = $Ui.ActGrid.Parent; $sp.Children.Insert($sp.Children.IndexOf($Ui.ActGrid) + 1, $root)
}# Windows Update : point à signaler hors mises à jour disponibles. Diag : éléments du diagnostic (historique Windows Update) ;
# Pause : fin de la suspension (null = pas suspendu). Rien = $null
function Get-OvWuIssue($Diag, $Pause) {
    $f = @($Diag | Where-Object { $_ -and "$($_.K)" -eq 'Dernière mise à jour en échec' -and "$($_.B)" -eq 'ErrFgBrush' })[0]
    if ($f) { return @{ Lvl = 'err'; Main = 'Mise à jour en échec'; Sub = "$($f.V)" } }
    if ($Pause) { return @{ Lvl = 'warn'; Main = 'Mises à jour suspendues'; Sub = 'Jusqu''au {0:dd/MM/yyyy}' -f ([DateTime]$Pause) } }
    $o = @($Diag | Where-Object { $_ -and "$($_.K)" -eq 'Dernière mise à jour installée' -and "$($_.B)" -eq 'WarnFgBrush' })[0]
    if ($o) { return @{ Lvl = 'warn'; Main = 'Aucune mise à jour récente'; Sub = 'Dernière installée : ' + "$($o.V)" } }
    $null
}
# points à vérifier d'une liste d'éléments : niveau le plus grave, libellés, et alertes graves ignorées (Kept), encore dites
function Get-OvPoint($Items) {
    $r = @{ Lvl = 'ok'; Bad = @(); Kept = @() }
    foreach ($it in @($Items)) {
        if (-not $it) { continue }
        if ($it.OB) { if ($it.Strong) { $r.Kept += "$($it.K)" }; continue }
        if ("$($it.B)" -eq 'ErrFgBrush') { $r.Lvl = 'err' } elseif ("$($it.B)" -eq 'WarnFgBrush') { if ($r.Lvl -ne 'err') { $r.Lvl = 'warn' } } else { continue }
        $r.Bad += "$($it.K)"
    }
    $r.Bad = @($r.Bad | Select-Object -Unique); $r.Kept = @($r.Kept | Select-Object -Unique)
    $r
}
# état d'une carte : Lvl (ok, warn, err, busy, idle), texte principal, détail, bouton (texte, actif)
function Get-OvState([string]$Key) {
    switch ($Key) {
        'Wu' {
            $w = $Sync.WuPending
            if (Test-WuInstallBusy) { return @{ Lvl = 'busy'; Main = 'Installation en cours'; Sub = 'Avancement en bas de la fenêtre'; Btn = 'Installer'; On = $false } }
            if ($Sync.WuSearching) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = 'Windows Update interroge les serveurs de Microsoft'; Btn = 'Rechercher'; On = $false } }
            if (-not $w) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = ''; Btn = 'Rechercher'; On = $true } }
            if ($w.Error) { return @{ Lvl = 'err'; Main = 'Lecture impossible'; Sub = (Format-ErrorText "$($w.Error)"); Btn = 'Rechercher'; On = $true } }
            $n = @($w.Items | Where-Object { $_ }).Count; $rb = @($w.Reboot | Where-Object { $_ }).Count
            $age = Format-OvAge $(if ($w.OwnScan) { $w.OwnScan } else { $w.LastScan })
            if ($n) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles'); Sub = (@($w.Items | Select-Object -First 2 | ForEach-Object { Get-WuShortTitle $_ }) -join ' ; ') + $(if ($n -gt 2) { ' ...' } else { '' }); Btn = 'Installer'; On = [bool]$InfoUI.WuBtn.IsEnabled } }
            # 2.0 b36 : échec récent (ligne rouge de la section Windows Update), dernière installation ancienne, mises à jour
            # suspendues : tuile en orange ou rouge (avant : « À jour » en vert et verdict « Tout est en ordre »)
            # suspension ignorée (menu de la carte Mises à jour) : non signalée
            $wp = Get-OvCached 'WuPause' { $wz = Get-WuPauseItem; if ($wz -and -not $wz.OB) { $wz.End } }
            $wf = Get-OvWuIssue @($Sync.Diag.Items) $(if (@($wp).Count) { @($wp)[0] } else { $null })
            if ($wf) { return @{ Lvl = $wf.Lvl; Main = $wf.Main; Sub = $wf.Sub; Btn = 'Rechercher'; On = $true } }
            # 2.0 b13 : redémarrage déjà signalé une seule fois, par la puce de la fiche en haut de l'Accueil (avant : aussi ici et dans « État »)
            if ($rb) { return @{ Lvl = 'ok'; Main = 'À jour'; Sub = '{0} {1} au redémarrage (voir en haut)' -f $rb, $(if ($rb -gt 1) { 'mises à jour finalisées' } else { 'mise à jour finalisée' }); Btn = 'Rechercher'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = $(if ($age) { "Vérifié $age" } else { '' }); Btn = 'Rechercher'; On = $true }
        }
        'Gpu' { return (Get-GpuOvState (Get-GpuCardState) (Test-GpuBusy) $BgJobs.ContainsKey('Gpu') (Format-OvAge $Sync.GpuResult.Time)) }
        'Oem' {
            $r = $Sync.OemResult
            if ((Test-OemInstallBusy) -and -not (Test-GpuBusy)) { return @{ Lvl = 'busy'; Main = 'Installation en cours'; Sub = 'Pilotes, BIOS, firmware : ne pas éteindre le poste'; Btn = 'Installer'; On = $false } }
            if ($Sync.OemRunning) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = "$($Sync.OemStep)"; Btn = 'Rechercher'; On = $false } }
            if (-not $r) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = 'Pilotes, BIOS et firmware du fabricant'; Btn = 'Rechercher'; On = $true } }
            $n = @($r.Items | Where-Object { $_ -and $_.Id }).Count; $age = Format-OvAge $r.Time
            $vend = "$(if ($r.Vendor) { $r.Vendor } else { 'Constructeur' })"
            # 2.0 b36 : paquets lus par l'outil du constructeur mais non installables d'ici (Dell Command Update, HP Image
            # Assistant : sans Id) : signalés aussi (avant : « À jour » en vert, alors que la carte en annonçait)
            $nx = @($r.Items | Where-Object { $_ -and -not $_.Id }).Count
            if (-not $n -and $nx) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $nx, (Get-Plural $nx 'mise à jour disponible' 'mises à jour disponibles'); Sub = 'À installer avec {0}' -f $(if ($r.Tool) { $r.Tool } else { 'l''outil du constructeur' }); Btn = 'Rechercher'; On = $true } }
            if ($n) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles'); Sub = '{0}{1}' -f $vend, $(if ($r.Tool) { " · $($r.Tool)" } else { '' }); Btn = 'Installer'; On = [bool]$InfoUI.OemInstBtn.IsEnabled } }
            if ($r.Error -and -not $r.WuDone) { return @{ Lvl = 'err'; Main = 'Recherche impossible'; Sub = (Format-ErrorText "$($r.Error)"); Btn = 'Rechercher'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = '{0}{1}' -f $vend, $(if ($age) { " · vérifié $age" } else { '' }); Btn = 'Rechercher'; On = $true }
        }
        'Soft' {
            $r = $Sync.WgResult
            if (Test-SoftUpgrading) { return @{ Lvl = 'busy'; Main = 'Mise à jour en cours'; Sub = 'Un logiciel après l''autre'; Btn = 'Mettre à jour'; On = $false } }
            if (Test-SoftUpdBusy) { return @{ Lvl = 'busy'; Main = 'En file d''attente'; Sub = 'À la fin de ce qui est en cours'; Btn = 'Mettre à jour'; On = $false } }
            if ($Sync.WgRunning -and (-not $Sync.WgListOnly -or $SoftUI.SearchAfter)) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = 'winget et Microsoft Store'; Btn = 'Rechercher'; On = $false } }
            if (-not $r) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = 'Logiciels installés (winget, Microsoft Store)'; Btn = 'Rechercher'; On = -not $Sync.WgRunning } }
            if ($r.Error) { return @{ Lvl = 'err'; Main = 'Recherche impossible'; Sub = (Format-ErrorText "$($r.Error)"); Btn = 'Rechercher'; On = $true } }
            $up = Get-OvCached 'Soft' { foreach ($u in @(Get-SoftUpdate)) { if (-not $SoftExcl[(Get-SoftKey $u)]) { $u } } }; $age = Format-OvAge (Get-SoftSearchStamp $r)
            if ($up.Count) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $up.Count, (Get-Plural $up.Count 'logiciel à mettre à jour' 'logiciels à mettre à jour'); Sub = (@($up | Select-Object -First 3 | ForEach-Object { Get-SoftShortName $_.Name }) -join ', ') + $(if ($up.Count -gt 3) { ' ...' } else { '' }); Btn = 'Mettre à jour'; On = -not $Sync.WgRunning } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = '{0} {1}{2}' -f @($r.Apps).Count, (Get-Plural @($r.Apps).Count 'logiciel' 'logiciels'), $(if ($age) { " · vérifié $age" } else { '' }); Btn = 'Rechercher'; On = $true }
        }
        'Clean' {
            if ($Sync.Running -and @($Sync.Selected) -contains 'Clean') { return @{ Lvl = 'busy'; Main = 'Nettoyage en cours'; Sub = 'Bilan affiché à la fin'; Btn = 'Nettoyer'; On = $false } }
            if (-not $Sync.CleanScanAt) { return @{ Lvl = 'idle'; Main = 'Pas encore mesuré'; Sub = 'Fichiers temporaires, caches, journaux...'; Btn = 'Mesurer'; On = $true } }
            $ids = @(Get-OvCleanId @($CleanUI.Keys) $Sync.CleanSizes $OvCleanSkip); $sum = [double]0; foreach ($id in $ids) { $sum += [double]$Sync.CleanSizes[$id] }
            if (-not $Sync.CleanScanDone) { return @{ Lvl = 'busy'; Main = 'Mesure en cours'; Sub = $(if ($sum -gt 0) { '{0} trouvés pour l''instant' -f (Format-SizeUi $sum) } else { '' }); Btn = 'Nettoyer'; On = $false } }
            if ($sum -lt 1MB) { return @{ Lvl = 'ok'; Main = 'Rien à nettoyer'; Sub = 'Mesuré ' + (Format-OvAge $Sync.CleanScanAt); Btn = 'Mesurer'; On = $true } }
            return @{ Lvl = $(if ($sum -ge 500MB) { 'warn' } else { 'ok' }); Main = '{0} à libérer' -f (Format-SizeUi $sum); Sub = '{0} {1} · corbeilles et Windows.old non touchés' -f $ids.Count, (Get-Plural $ids.Count 'élément' 'éléments'); Btn = 'Nettoyer'; On = $true }
        }
        'Perf' {
            if ($Sync.Running -and @($Sync.Selected) -contains 'Optimize') { return @{ Lvl = 'busy'; Main = 'Optimisation en cours'; Sub = 'Optimisation du disque système'; Btn = 'Optimiser'; On = $false } }
            $last = "$($Ui.OptimizeLast.Text)".Trim()
            $sub = 'Réglages de Windows conseillés et optimisation du disque' + $(if ($last) { " · disque : $last" } else { '' })
            if (-not @($TweakRows).Count) { return @{ Lvl = 'idle'; Main = 'Réglages et disque'; Sub = $sub; Btn = 'Optimiser'; On = $true } }
            $tg = Get-OvCached 'Perf' { Get-OvPerfTarget }; $n = $tg.Count
            # 2.0 b13 : répartition par onglet (avant : « 29 réglages à optimiser » sous Performances, alors que l'onglet Système
            # en annonçait 2 : la plupart sont dans Sécurité et Personnalisation)
            if ($n) {
                # répartition gardée 5 s comme la liste (Group-Object et Sort-Object chaque seconde avant)
                $by = @(Get-OvCached 'PerfBy' { $tg | Group-Object { "$($_.Row.Tweak.Page)" } | Sort-Object Count -Descending | ForEach-Object { '{0} {1}' -f $CardPages[$_.Name], $_.Count } })
                return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'réglage à revoir' 'réglages à revoir'); Sub = ($by -join ' · '); Btn = 'Optimiser'; On = $true }
            }
            return @{ Lvl = 'ok'; Main = 'Réglages optimisés'; Sub = $sub; Btn = 'Optimiser le disque'; On = $true }
        }
        'State' {
            # points du diagnostic rapide en rouge ou orange (antivirus, BitLocker, écrans bleus...), santé des disques et volumes
            # presque pleins (Get-PcPoint, relu toutes les 5 s)
            $pts = Get-OvCached 'Points' { Get-PcPoint }
            $p = Get-OvPoint (@($Sync.Diag.Items | Where-Object { $_ -and "$($_.K)" -notlike 'Dernière mise à jour*' }) + $pts)
            if (-not $Sync.Diag) { return @{ Lvl = 'busy'; Main = 'Analyse en cours'; Sub = ($p.Bad -join ', '); Btn = 'Actualiser'; On = $false } }
            $kept = @($p.Kept | ForEach-Object { "$_ (alerte ignorée)" })
            if ($p.Bad.Count) { return @{ Lvl = $p.Lvl; Main = '{0} {1}' -f $p.Bad.Count, (Get-Plural $p.Bad.Count 'point à vérifier' 'points à vérifier'); Sub = ((@($p.Bad) + $kept) -join ', '); Btn = 'Voir'; On = $true; Kept = $kept.Count } }
            # disque défaillant ou protection coupée : jamais effacé de la tuile, même ignoré (hors du verdict)
            if ($kept.Count) { return @{ Lvl = 'idle'; Main = '{0} {1}' -f $kept.Count, (Get-Plural $kept.Count 'alerte grave ignorée' 'alertes graves ignorées'); Sub = ($p.Kept -join ', '); Btn = 'Voir'; On = $true; Kept = $kept.Count } }
            $dk = Test-DiskHealthKnown $Sync.InfoSlow.Disks
            return @{ Lvl = 'ok'; Main = 'Rien à signaler'; Sub = $(if ($dk) { 'Protection, disques et stabilité vérifiés ' } else { 'Santé des disques non connue ; protection et stabilité vérifiées ' }) + (Format-OvAge $Sync.Diag.Stamp); Btn = 'Actualiser'; On = $true }
        }
    }
}
# rafraîchissement (minuteur, Accueil affiché) : textes et couleurs changés seulement si l'état a changé
function Update-Overview {
    if (-not $OvUI.Root -or $OvUI.Root.Visibility -ne 'Visible') { return }

    # mesure du nettoyage lancée à la 1re ouverture de l'Accueil (comme l'onglet Maintenance)
    if (-not $Sync.CleanScanAt -and $Sync.Started) { try { Start-CleanScan } catch { Write-Ignored 'Vue d''ensemble (calcul du nettoyage)' $_ } }
    # santé d'un disque ou espace libre changé depuis l'affichage de la carte Sécurité et stabilité : carte redessinée
    if ($Sync.Diag -and $InfoUI.DiagPanel) { try { $pp = Get-OvCached 'Points' { Get-PcPoint }; if ((Get-PointSig $pp) -ne "$($InfoUI.PtSig)") { Show-DiagResult $Sync.Diag } } catch { Write-Ignored 'Points de l''état du poste' $_ } }
    $nHide = 0; $nWarn = 0; $nBusy = 0; $nErr = 0; $nOk = 0; $nFix = 0; $nPend = 0; $nKept = 0
    foreach ($k in @($OvUI.Cards.Keys)) {
        $c = $OvUI.Cards[$k]; $s = $null
        try { $s = Get-OvState $k } catch { Write-Ignored "Vue d'ensemble ($k)" $_; continue }
        if ($k -eq 'Gpu') { $vz = $(if ($s) { 'Visible' } else { 'Collapsed' }); if ("$($c.Card.Visibility)" -ne $vz) { $c.Card.Visibility = $vz; Set-OvGrid }; if (-not $s) { $nHide++ } }
        if (-not $s) { continue }
        if ($s.Lvl -in 'warn', 'err') { $nWarn++; if ($s.Lvl -eq 'err') { $nErr++ } } elseif ($s.Lvl -eq 'busy') { $nBusy++ } elseif ($s.Lvl -eq 'ok') { $nOk++ }
        if (Test-OvPending $k $s) { $nPend++ }; $nKept += [int]$s.Kept
        if (Test-OvFixable $k $s) { $nFix++ }
        $sig = '{0}|{1}|{2}|{3}|{4}' -f $s.Lvl, $s.Main, $s.Sub, $s.Btn, $s.On
        if ($sig -eq $c.Sig) { continue }
        $c.Sig = $sig
        $lv = $OvLevel["$($s.Lvl)"]; if (-not $lv) { $lv = $OvLevel.idle }; $br = $lv[1]
        # pastille de l'icône aux couleurs de l'état, état en une ligne colorée, précision au survol de la tuile
        $c.Dot.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $br); $c.Circle.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $lv[2])
        $c.Main.Text = $s.Main; $c.Main.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($s.Lvl -eq 'idle') { 'FgBrush' } else { $br }))
        $c.Card.ToolTip = $(if ($s.Sub) { '{0}{1}{2}' -f $s.Main, [Environment]::NewLine, $s.Sub } else { $null })
        $c.Btn.Content = $s.Btn; $c.Btn.IsEnabled = [bool]$s.On
        # action mise en avant seulement quand il y a quelque chose à faire
        $c.Btn.Style = $Window.FindResource($(if ($s.Lvl -in 'warn', 'err') { 'PrimaryBtn' } else { 'ActionBtn' })); $c.Btn.MinWidth = 0
    }
    # bandeau : verdict du poste (le plus grave des besoins), en une phrase
    # 2.0 b22 : tant qu'une vérification tourne ou est prévue au lancement, verdict « Vérification en cours » (avant : « Quelques
    # points à traiter » et un compte partiel dès le 1er résultat, chiffres qui changeaient ensuite)
    $hl = Get-OvVerdict $nErr $nWarn $nBusy $nPend
    # en-tête réécrit seulement si le bilan a changé (avant : anneau reconstruit chaque seconde)
    $n = $OvUI.Cards.Count - $nHide
    $hsig = '{0}|{1}|{2}|{3}|{4}|{5}|{6}|{7}|{8}' -f $hl, $nErr, $nWarn, $nBusy, $nPend, $nOk, $nFix, $nKept, $n
    if ($hsig -eq $OvUI.HeadSig) { return }
    $OvUI.HeadSig = $hsig
    $OvUI.Hero.Title.Text = $(switch ($hl) { 'err' { 'Ce poste a besoin d''attention' } 'warn' { 'Quelques points à traiter' } 'busy' { 'Vérification en cours...' } default { 'Tout est en ordre' } })
    $OvUI.Head.Text = $(if ($nPend) { '{0} sur {1} vérifications terminées' -f ($n - $nPend), $n } elseif ($nWarn) { '{0} {1} une action (Entretien du poste, plus bas)' -f $nWarn, (Get-Plural $nWarn 'point demande' 'points demandent') } elseif ($nBusy) { 'Les cartes se complètent au fil des résultats' } elseif ($nKept) { 'Une alerte grave reste ignorée (État du poste, plus bas)' } else { 'Mises à jour, espace disque, performances et protection vérifiés' })
    # anneau : part des besoins en ordre, à la couleur du verdict
    $lv = $OvLevel[$hl]
    # pendant la vérification : anneau = avancement des vérifications, pas de chiffre (« ... »)
    $done = $(if ($nPend) { $n - $nPend } else { $nOk })
    $OvUI.Hero.Text.Text = $(if ($nPend) { [string][char]0x2026 } else { '{0}/{1}' -f $nOk, $n })
    $OvUI.Hero.Arc.Data = [Windows.Media.Geometry]::Parse($(if ($done -gt 0) { Get-RingPath ($done / [math]::Max([double]1, $n)) 48 43.5 } else { 'M 0,0' }))
    $OvUI.Hero.Arc.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, $lv[1])
    $OvUI.Hero.Arc.Visibility = $(if ($done -gt 0) { 'Visible' } else { 'Collapsed' })
    $OvUI.Verdict.ToolTip = '{0} {1} sur {2}' -f $nOk, (Get-Plural $nOk 'besoin en ordre' 'besoins en ordre'), $n
    $OvUI.Fix.IsEnabled = $nFix -gt 0
}
# besoin que « Tout corriger » traite : à traiter (orange), action disponible, et qui corrige (pas une recherche ni une mesure)
# vérification encore attendue : recherche ou mesure en cours, ou recherche automatique pas encore faite (mesure du
# nettoyage, logiciels recherchés à l'ouverture) ; une installation en cours n'en est pas une
function Test-OvPending([string]$Key, $S) {
    if (-not $S) { return $false }
    if ($S.Lvl -eq 'busy') { return [bool]("$($S.Main)" -match '^(Recherche|Mesure)') }
    if ($S.Lvl -ne 'idle') { return $false }
    [bool]($Key -in 'Clean', 'Soft')
}
function Get-OvVerdict([int]$Err, [int]$Warn, [int]$Busy, [int]$Pend) {
    $(if ($Pend) { 'busy' } elseif ($Err) { 'err' } elseif ($Warn) { 'warn' } elseif ($Busy) { 'busy' } else { 'ok' })
}
function Test-OvFixable([string]$Key, $S) {
    [bool]($S -and $Key -ne 'State' -and $S.Lvl -eq 'warn' -and $S.On -and $S.Btn -notin 'Rechercher', 'Mesurer', 'Actualiser')
}
# « Tout corriger » : une seule fenêtre, une case par action avec ce qu'elle fait, ses précautions et son détail, puis tout
# s'enchaîne sans autre question (avant : une confirmation par action). Dans l'ordre : nettoyage, optimisation, logiciels,
# mises à jour Windows et constructeur (file d'attente). Décochée d'avance : action qui ferme un programme ouvert ou qui
# écrit un BIOS / firmware.
# T : titre, D : ce que fait l'action, W : précaution (orange), L : détail, On : cochée d'avance, Do / A : lancement
function Get-OvFixPlan([string]$Key) {
    switch ($Key) {
        'Clean' { $p = Get-OvCleanPlan; if ($p) { @{ T = 'Nettoyer les fichiers inutiles ({0})' -f (Format-SizeUi $p.Size); D = $p.Foot; W = ''; L = $p.Lines; On = $true; Do = { param($a) Start-OvClean $a }; A = $p.Ids } } }
        'Perf' {
            $p = Get-OvOptimizePlan
            if ($p) {
                $nr = @($p.Target | Where-Object { "$($_.Row.Tweak.Effect)" -eq 'R' }).Count
                @{ T = $(if ($p.Target.Count) { 'Appliquer {0} {1} et optimiser le disque' -f $p.Target.Count, (Get-Plural $p.Target.Count 'réglage conseillé' 'réglages conseillés') } else { 'Optimiser le disque système' })
                   D = $p.Foot + $(if ($nr) { ' {0} {1} après un redémarrage.' -f $nr, (Get-Plural $nr 'réglage prend effet' 'réglages prennent effet') } else { '' }); W = ''; L = $p.Lines; On = $true; Do = { param($a) Start-OvOptimize $a }; A = $p.Target }
            }
        }
        'Soft' { $p = Get-SoftUpgradePlan @(Get-OvSoftTarget); if ($p) { @{ T = 'Mettre à jour les logiciels ({0})' -f $p.Sel.Count; D = $p.Foot; W = $p.Warn; L = $p.Lines; On = -not $p.Warn; Do = { param($a) Start-SoftUpgrade $a }; A = $p.Sel } } }
        'Wu' { $p = Get-WuInstallPlan; if ($p) { @{ T = 'Installer les mises à jour Windows ({0})' -f $p.Lines.Count; D = $p.Foot; W = ''; L = $p.Lines; On = $true; Do = { param($a) [void](Request-Run $a) }; A = $p.Item } } }
        'Gpu' { Get-GpuFixPlan }
        'Oem' {
            $p = Get-OemInstallPlan
            if ($p) { @{ T = 'Installer les mises à jour du constructeur ({0})' -f $p.Lines.Count; D = 'Un redémarrage du poste peut être nécessaire à la fin.'; W = $(if ($p.Bios) { 'Contient un BIOS ou un firmware : ne pas éteindre le poste pendant l''installation ; sur un portable, brancher le secteur avant.' } else { '' }); L = $p.Lines; On = -not $p.Bios; Do = { param($a) [void](Request-Run $a) }; A = $p.Item } }
        }
    }
}
# une action de la fenêtre : case (titre), explication, précaution, détail à déplier
function New-OvFixRow($Plan) {
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Margin = New-Thickness 0 0 8 14
    $t = New-Text $Plan.T; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.TextWrapping = 'Wrap'
    $Plan.Check = New-CheckBox $t ([bool]$Plan.On); [Windows.Automation.AutomationProperties]::SetName($Plan.Check, $Plan.T); [void]$sp.Children.Add($Plan.Check)
    [void](New-NoteText $Plan.D 'Muted' (New-Thickness 28 2 0 0) $sp)
    if ($Plan.W) { [void](New-NoteText $Plan.W 'Warn' (New-Thickness 28 4 0 0) $sp) }
    $h = New-Text ('Détail ({0})' -f @($Plan.L).Count) 'Muted'
    $f = New-FoldHeader $h (New-NoteText (@($Plan.L) -join "`n") 'Muted' (New-Thickness 24 2 0 0)) $false; $f.Margin = New-Thickness 24 2 0 0; [void]$sp.Children.Add($f)
    $sp
}
function Invoke-OvFixAll {
    # réglages pas encore lus : la ligne Performances manquait dans la fenêtre
    if (-not (Test-OvTweakReady)) { return }
    $OvUI.Cache = $null
    $keys = @(foreach ($k in 'Clean', 'Perf', 'Soft', 'Gpu', 'Wu', 'Oem') { $s = $null; try { $s = Get-OvState $k } catch { Write-Ignored "Tout corriger ($k)" $_ }; if (Test-OvFixable $k $s) { $k } })
    if (-not $keys.Count) { Show-Toast 'Rien à corriger pour l''instant'; return }
    $plans = @(foreach ($k in $keys) { try { Get-OvFixPlan $k } catch { Write-UiLog "Tout corriger : $($_.Exception.Message)" 'ERROR' } })
    if (-not $plans.Count) { return }
    $box = [Windows.Controls.StackPanel]::new(); foreach ($p in $plans) { [void]$box.Children.Add((New-OvFixRow $p)) }
    $sv = [Windows.Controls.ScrollViewer]::new(); $sv.VerticalScrollBarVisibility = 'Auto'; $sv.MaxHeight = 460; $sv.Focusable = $false; $sv.Content = $box
    $r = Show-Dialog "Que faut-il corriger ?`n`nLes actions cochées s'enchaînent ensuite sans autre question." 'Question' @(@{ T = 'Annuler'; V = $false; C = $true }, @{ T = 'Lancer'; V = $true; S = 'ActionBtn' }) $null $null 700 $sv
    if ($r -ne $true) { return }
    $go = @($plans | Where-Object { $_.Check.IsChecked })
    if (-not $go.Count) { Show-Toast 'Aucune action cochée : rien n''est lancé' $false; return }
    Write-UiLog ('Tout corriger : {0} {1}.' -f $go.Count, (Get-Plural $go.Count 'action lancée' 'actions lancées')) 'APP'
    foreach ($p in $go) { try { & $p.Do $p.A } catch { Write-UiLog "Tout corriger : $($_.Exception.Message)" 'ERROR' } }
    Request-OvUpdate
}
function Get-OvSoftTarget { @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] }) }
function Request-OvUpdate { foreach ($c in $OvUI.Cards.Values) { $c.Sig = '' }; $OvUI.Cache = $null; $OvUI.HeadSig = ''; try { Update-Overview } catch { Write-Ignored 'Vue d''ensemble' $_ } }
# bouton d'une carte : la même action que dans l'onglet de la fonction (mêmes confirmations, même file d'attente)
function Invoke-OvAction([string]$Key) {
    $OvUI.Cache = $null
    $s = Get-OvState $Key; $click = [Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)
    switch ($Key) {
        'Wu' { if ($s.Btn -eq 'Installer') { $InfoUI.WuBtn.RaiseEvent($click) } else { [void](Start-WuOnlineSearch) } }
        'Gpu' { if ($s.Btn -in 'Installer', 'Personnaliser') { $l = @(Get-GpuCardState | Where-Object { $_.Item }); $c = @(@($l | Where-Object { (Get-GpuLevel $_ $GpuPref["$($_.Vendor)"]) -eq 'new' }) + $l)[0]; if ($c) { Show-GpuInstall "$($c.Vendor)" } } else { Start-GpuScan } }
        'Oem' { if ($s.Btn -eq 'Installer') { $InfoUI.OemInstBtn.RaiseEvent($click) } else { Start-OemScan } }
        'Soft' { if ($s.Btn -eq 'Mettre à jour') { Invoke-SoftUpgrade @(Get-OvSoftTarget) } else { Start-SoftSearch } }
        'Clean' { if ($s.Btn -eq 'Nettoyer') { Invoke-OvClean } else { Start-CleanScan } }
        'Perf' { Invoke-OvOptimize }
        'State' { if ($s.Btn -eq 'Voir') { Show-OvDetail 'State' } else { Start-DiagCollector; $Sync.DiskRequest = $true; Show-Toast 'État du poste : nouvelle analyse lancée' } }
    }
    Request-OvUpdate
}
# « Tout vérifier » : Windows Update et constructeur (recherche commune), logiciels, mesure du nettoyage, état du poste
function Invoke-OvCheckAll {
    try { Start-AllUpdateSearch } catch { Write-Ignored 'Tout vérifier (mises à jour)' $_ }
    try { if (-not $Sync.WgRunning) { Start-SoftSearch } } catch { Write-Ignored 'Tout vérifier (logiciels)' $_ }
    try { if ($Sync.CleanScanDone -or -not $Sync.CleanScanAt) { Start-CleanScan } } catch { Write-Ignored 'Tout vérifier (nettoyage)' $_ }
    try { Start-DiagCollector; $Sync.DiskRequest = $true } catch { Write-Ignored 'Tout vérifier (état du poste)' $_ }
    Write-UiLog 'Vue d''ensemble : vérification complète lancée (mises à jour Windows, constructeur, logiciels, nettoyage, état du poste).' 'APP'
    Show-Toast 'Vérification lancée : les cartes se mettent à jour au fil des résultats'
    Request-OvUpdate
}
function Get-OvCleanPlan {
    $ids = @(Get-OvCleanId @($CleanUI.Keys) $Sync.CleanSizes $OvCleanSkip)
    if (-not $ids.Count) { Show-Toast 'Rien à nettoyer'; return }
    $sum = [double]0; foreach ($id in $ids) { $sum += [double]$Sync.CleanSizes[$id] }
    $lines = @($ids | Sort-Object { -[double]$Sync.CleanSizes[$_] } | ForEach-Object { '{0} / {1}  ·  {2}' -f $CleanUI[$_].Group, $CleanUI[$_].Item.Label, (Format-SizeUi $Sync.CleanSizes[$_]) })
    $foot = 'Corbeilles, Windows.old, points de restauration, captures de Recall et préchargement ne sont pas touchés (à choisir dans l''onglet Maintenance). Les navigateurs ouverts gardent leur cache en cours d''utilisation.'
    @{ Ids = $ids; Size = $sum; Lines = $lines; Foot = $foot }
}
function Invoke-OvClean {
    $p = Get-OvCleanPlan
    if ($p -and (Confirm-List ('Libérer environ {0} ?' -f (Format-SizeUi $p.Size)) $p.Lines $p.Foot 'Nettoyer' 'ActionBtn')) { Start-OvClean $p.Ids }
}
function Start-OvClean([string[]]$Ids) { [void](Request-Run @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = @($Ids) }; Label = 'Nettoyage' }) }
# optimisation en un clic : réglages conseillés (appliqués tout de suite, instantané des réglages d'avant enregistré, comme
# « Appliquer la sélection ») puis optimisation du disque système (TRIM ou défragmentation) dans la file d'attente
# réglages lus et pages construites (faux, avec un message, si la lecture est encore en cours)
function Test-OvTweakReady {
    if ($Lazy.Done) { return $true }
    if ($Lazy.Steps -and (Test-LazyWait)) { Show-Toast 'Lecture des réglages de Windows en cours : réessayer dans quelques secondes' $false; return $false }
    $Window.Cursor = [Windows.Input.Cursors]::Wait
    try { $null = New-DeferredPage } finally { $Window.Cursor = $null }
    $true
}
function Get-OvOptimizePlan {
    if (-not (Test-OvTweakReady)) { return }
    $tg = @(Get-OvPerfTarget)
    $lines = @($tg | ForEach-Object { '{0} : {1}' -f $_.Row.Tweak.Label, (Format-TweakValue $_.Row.Tweak $_.V) }) + @('Optimisation du disque système (TRIM sur SSD, défragmentation sur disque dur)')
    $head = $(if ($tg.Count) { 'Appliquer {0} {1} et optimiser le disque ?' -f $tg.Count, (Get-Plural $tg.Count 'réglage conseillé' 'réglages conseillés') } else { 'Réglages déjà optimisés. Optimiser le disque système ?' })
    $foot = 'Réglages conseillés : pastilles vertes de tous les onglets. Les réglages d''avant sont enregistrés (Paramètres > Restauration des réglages) pour revenir en arrière.'
    @{ Target = $tg; Head = $head; Lines = $lines; Foot = $foot }
}
function Invoke-OvOptimize {
    $p = Get-OvOptimizePlan
    if ($p -and (Confirm-List $p.Head $p.Lines $p.Foot 'Optimiser' 'ActionBtn')) { Start-OvOptimize $p.Target }
}
function Start-OvOptimize($Target) {
    $tg = @($Target | Where-Object { $_ })
    if ($tg.Count) {
        Save-TweakSnapshot 'Avant optimisation' @($tg | ForEach-Object { '{0} : {1} > {2}' -f $_.Row.Tweak.Label, (Format-TweakValue $_.Row.Tweak $_.Row.Current), (Format-TweakValue $_.Row.Tweak $_.V) })
        $df = @($tg | ForEach-Object { @{ R = $_.Row; V = $_.V } })
        Invoke-TweakBatch $df
        Update-ApplyButton
        # bilan exact : réglages refusés nommés (avant : tous dits appliqués)
        $null = Write-TweakBatchResult $df 'Optimisation'
    }
    Request-Task 'Optimize'
}
# détail d'une carte : onglet de la fonction ; 'State' = points à vérifier (carte Sécurité et stabilité). Le mode Simple est
# gardé, une carte masquée par l'utilisateur aussi : cartes détaillées de l'Accueil montrées pour cette fois, remasquées au prochain changement d'onglet (Show-PageCore)
function Show-OvDetail([string]$Page) {
    if ($Page -in 'Info', 'State') {
        if ($Sync.CurPage -ne 'Info') { Show-Page 'Info' }
        $Ui.InfoGrid.Visibility = 'Visible'
        $el = $(if ($Page -eq 'State' -and $InfoUI.DiagCard) { Set-CardShown @{ El = $InfoUI.DiagCard } $true; $InfoUI.DiagCard.Visibility = 'Visible'; $InfoUI.DiagCard } else { $Ui.InfoGrid })
        $OvUI.Goto = $el
        # après la mise en page : les cartes viennent d'être rendues visibles
        [void]$Window.Dispatcher.BeginInvoke([Action]{ try { $x = $OvUI.Goto; $x.BringIntoView(); Set-SearchFlash $x } catch { Write-Ignored 'Vue d''ensemble (détail)' $_ } }, [Windows.Threading.DispatcherPriority]::Loaded)
        return
    }
    Show-Page $Page
    if ($Page -eq 'Apps') { Set-AppsMode 'Upd' }
}

# ---------- mode Simple / Expert
function Get-AppMode { $v = "$(Get-RegValue $OvRegKey 'Mode')"; $(if ($v -eq 'Simple') { 'Simple' } else { 'Expert' }) }
function Set-AppMode([string]$Mode, [switch]$Quiet) {
    $OvUI.Mode = $(if ($Mode -eq 'Simple') { 'Simple' } else { 'Expert' }); $simple = $OvUI.Mode -eq 'Simple'
    foreach ($p in $PageNames) { $Ui["Nav$p"].Visibility = $(if (Test-NavShown $p $OvUI.Mode) { 'Visible' } else { 'Collapsed' }) }
    # Accueil en mode Simple : vue d'ensemble seulement (moniteur d'activité et cartes détaillées masqués)
    # 2.0 : moniteur d'activité (processeur, mémoire, réseau) en haut de l'Accueil dans les deux modes ; cartes détaillées en Expert
    $Ui.ActGrid.Visibility = 'Visible'; $Ui.InfoGrid.Visibility = $(if ($simple) { 'Collapsed' } else { 'Visible' })
    # 2.0 : vue d'ensemble en tête de l'Accueil dans les deux modes (avant : mode Simple seulement)
    if ($OvUI.Root) { $OvUI.Root.Visibility = 'Visible' }
    foreach ($k in 'Simple', 'Expert') {
        $on = $OvUI.Mode -eq $k; $Ui["Mode$k"].IsChecked = $on
        $Ui["Mode$k"].SetResourceReference([Windows.Controls.Control]::BackgroundProperty, $(if ($on) { 'AccentBrush' } else { 'BgBrush' }))
        $Ui["Mode$($k)Text"].SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($on) { 'OnAccentBrush' } else { 'MutedBrush' }))
        $Ui["Mode$($k)Text"].FontWeight = $(if ($on) { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal })
    }
    if (-not $Quiet) {
        try { $k = Open-RegKey $OvRegKey $true $true; try { $k.SetValue('Mode', $OvUI.Mode) } finally { $k.Close() } } catch { Write-FileLog "Mode d'affichage : $($_.Exception.Message)" 'WARN' }
        Write-UiLog $(if ($simple) { 'Mode Simple : vue d''ensemble et actions essentielles.' } else { 'Mode Expert : tous les onglets.' }) 'APP'
        Show-Toast $(if ($simple) { 'Mode Simple : l''essentiel sur l''Accueil' } else { 'Mode Expert : tous les onglets (sauf ceux masqués dans les Paramètres)' })
        # 2.0 b15 : Accueil ramené en haut (le contenu change de hauteur : on restait au milieu de cartes masquées ou nouvelles)
        if ($Ui.InfoScroll) { $Ui.InfoScroll.ScrollToTop() }
    }
    # onglet affiché masqué par le mode Simple : retour à l'Accueil ; trait sous l'onglet replacé (onglets décalés)
    if ($simple -and $Sync.CurPage -and $Sync.CurPage -notin $OvSimplePages) { Show-Page 'Info' }
    elseif ($Sync.CurPage -and $Sync.CurPage -ne 'Settings') { [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Move-TabIndicator "$($Sync.CurPage)" $false } catch { Write-Ignored 'Mode d''affichage' $_ } }, [Windows.Threading.DispatcherPriority]::Loaded) }
    # bandeau des mises à jour de logiciels : masqué en Simple, réaffiché en Expert
    if ($UpdBanner) { try { Update-SoftUpdBanner } catch { Write-Ignored 'Bandeau des mises à jour des logiciels' $_ } }
    Request-OvUpdate
}
# onglet du mode Simple ; un autre onglet demandé par un lien, la recherche ou une notification s'ouvre sans changer de mode
function Test-PageAllowed([string]$Name, [string]$Mode) { $Mode -ne 'Simple' -or $Name -in $OvSimplePages }
# onglet affiché : page avec onglet, permise par le mode, non masquée dans les Paramètres (avant : le mode Expert
# réaffichait les onglets masqués, et les Paramètres réaffichaient en mode Simple les onglets du mode Expert)
function Test-NavShown([string]$Page, [string]$Mode) {
    [bool]($Page -notin $NoTabPages -and -not ($HiddenTabs -and $HiddenTabs.Contains($Page)) -and (Test-PageAllowed $Page $Mode))
}
function Initialize-AppMode {
    $Ui.ModeSimple.Add_Click({ if ($OvUI.Mode -ne 'Simple') { Set-AppMode 'Simple' } })
    $Ui.ModeExpert.Add_Click({ if ($OvUI.Mode -ne 'Expert') { Set-AppMode 'Expert' } })
    Set-AppMode (Get-AppMode) -Quiet
    # aucun mode encore choisi (1er démarrage, ou 1er démarrage d'une version qui le propose) : question posée une fois la
    # fenêtre affichée (minuteur, Watch-AppModeChoice)
    $OvUI.AskMode = -not (Test-AppModeChosen "$(Get-RegValue $OvRegKey 'Mode')")
}
function Test-AppModeChosen([string]$Value) { $Value -in 'Simple', 'Expert' }
# question du 1er démarrage : mode Simple ou Expert, et comment en changer ; fenêtre fermée sans choix : mode Expert gardé
# pour cette fois, question reposée au démarrage suivant
function Request-AppModeChoice {
    $msg = "Quel affichage préférez-vous ?`n`nSimple : une vue d'ensemble du poste et les actions essentielles en un clic (mises à jour de Windows, du constructeur et des logiciels, nettoyage des fichiers inutiles, optimisation des performances).`n`nExpert : tous les onglets et tous les réglages, pour aller dans le détail."
    $foot = 'Pour changer plus tard : sélecteur « Simple | Expert » en haut à droite de la fenêtre, avant les icônes du Journal, de la recherche et des Paramètres. Le passage est immédiat, rien n''est perdu.'
    $r = Show-Dialog $msg 'Question' @(@{ T = 'Mode Expert'; V = 'Expert' }, @{ T = 'Mode Simple'; V = 'Simple'; S = 'PrimaryBtn'; D = $true }) $null $foot 620
    if ("$r" -in 'Simple', 'Expert') { Set-AppMode "$r" }
}
function Watch-AppModeChoice {
    if (-not $OvUI.AskMode -or -not $Sync.Started -or -not $Window.IsVisible -or $Window.WindowState -eq 'Minimized') { return }
    $OvUI.AskMode = $false
    # question ouverte après le passage du minuteur (sinon minuteur arrêté tant qu'elle reste ouverte)
    Invoke-OutOfTick { Request-AppModeChoice }
}
