# Fenêtre principale sans cadre Windows (WindowChrome) : agrandie, Windows la place au-delà de la zone de travail de
# l'épaisseur du cadre de redimensionnement ; le contenu est rentré d'autant pour occuper exactement l'écran. Débord lu par
# Win32 (GetWindowRect / GetMonitorInfo) : l'ancien calcul (PointToScreen + Screen.WorkingArea) mélangeait deux référentiels
# DPI et laissait quelques pixels vides en haut. Calcul WPF + Forms gardé en secours.
function Get-MaxOverhang($W = $Window) {
    try {
        $h = [Windows.Interop.WindowInteropHelper]::new($W).Handle
        $o = [_OlivM.WinPlace]::Overhang($h)
        if ($o) {
            $m = [System.Windows.PresentationSource]::FromVisual($W).CompositionTarget.TransformToDevice
            return New-Thickness ($o[0] / $m.M11) ($o[1] / $m.M22) ($o[2] / $m.M11) ($o[3] / $m.M22)
        }
    } catch { Write-Ignored 'Fenêtre agrandie (débord)' $_ }
    try {
        if (-not $Sync.FormsLoaded) { Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $Sync.FormsLoaded = $true }
        $m  = [System.Windows.PresentationSource]::FromVisual($W).CompositionTarget.TransformToDevice
        $p  = $W.PointToScreen([System.Windows.Point]::new(0, 0))
        $pw = $W.ActualWidth * $m.M11; $ph = $W.ActualHeight * $m.M22
        $wa = [System.Windows.Forms.Screen]::FromPoint([System.Drawing.Point]::new([int]($p.X + $pw / 2), [int]($p.Y + $ph / 2))).WorkingArea
        return New-Thickness ([math]::Max([double]0, $wa.Left - $p.X) / $m.M11) ([math]::Max([double]0, $wa.Top - $p.Y) / $m.M22) ([math]::Max([double]0, ($p.X + $pw) - $wa.Right) / $m.M11) ([math]::Max([double]0, ($p.Y + $ph) - $wa.Bottom) / $m.M22)
    } catch {
        $b = [System.Windows.SystemParameters]::WindowResizeBorderThickness
        return New-Thickness ($b.Left + 4) ($b.Top + 4) ($b.Right + 4) ($b.Bottom + 4)
    }
}
# agrandissement calé sur la zone de travail (voir WinPlace.MaxHook) ; délégué gardé en variable (pas libéré par le GC)
$script:MaxHook = [Delegate]::CreateDelegate([Windows.Interop.HwndSourceHook], [_OlivM.WinPlace].GetMethod('MaxHook'))
$Window.Add_SourceInitialized({
    try { [Windows.Interop.HwndSource]::FromHwnd([Windows.Interop.WindowInteropHelper]::new($Window).Handle).AddHook($script:MaxHook) } catch { Write-Ignored 'Agrandissement de la fenêtre' $_ }
    # coins arrondis comme les fenêtres de Windows 11 (sans effet sur Windows 10)
    try { [void][_OlivM.WinPlace]::RoundCorners([Windows.Interop.WindowInteropHelper]::new($Window).Handle) } catch { Write-Ignored 'Coins arrondis de la fenêtre' $_ }
    # épinglage à la barre des tâches : l'épingle ouvre la copie fixe ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe (mise à
    # jour à chaque lancement), jamais l'exe téléchargé qui change de nom ou disparaît à la mise à jour
    try { if (Sync-StableExe) { [void][_OlivM.Shell]::SetRelaunch([Windows.Interop.WindowInteropHelper]::new($Window).Handle, 'Oliv.Maintenance', ('"{0}"' -f $StableExe), 'Oliv_Maintenance', "$StableExe,0") } } catch { Write-Ignored 'Épinglage à la barre des tâches' $_ }
})
function Update-MaxState {
    if ($Window.WindowState -eq 'Maximized') {
        $Ui.RootBorder.Margin = Get-MaxOverhang
        $Ui.RootBorder.BorderThickness = New-Thickness 0 0 0 0
        $Ui.MaxBtn.Content = [string][char]0xE923; $Ui.MaxBtn.ToolTip = 'Restaurer'
    } else {
        $Ui.RootBorder.Margin = New-Thickness 0 0 0 0
        $Ui.RootBorder.BorderThickness = New-Thickness 1 1 1 1
        $Ui.MaxBtn.Content = [string][char]0xE922; $Ui.MaxBtn.ToolTip = 'Agrandir'
    }
}
$Window.Add_StateChanged({
    Update-MaxState
    if ($Window.WindowState -ne 'Minimized') { $Tray.LastState = "$($Window.WindowState)" }
    # réduire = zone de notification (réglage de l'utilisateur) : fenêtre masquée après la réduction
    elseif ($Tray.Min) { [void]$Window.Dispatcher.BeginInvoke([Action]{ if ($Window.WindowState -eq 'Minimized' -and $Tray.Min) { Hide-MainWindow } }) }
    # fenêtre réduite (au plus 1 fois par minute) : mémoire libérée pendant que personne ne regarde l'application
    if ($Window.WindowState -eq 'Minimized' -and -not $Sync.Running -and (-not $script:LastTrim -or ([DateTime]::Now - $script:LastTrim).TotalSeconds -ge 60)) {
        $script:LastTrim = [DateTime]::Now
        [void]$Window.Dispatcher.BeginInvoke([Action]{
            try { Invoke-MemoryTrim } catch { Write-Ignored 'Libération de la mémoire' $_ }
        }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
    }
})

$Resp = @{ Mode = ''; Cols = ''; Short = $false }
$NavInfo = [ordered]@{
    Info  = @('Accueil', 'Accueil', 0xE80F)
    Maint = @('Maintenance', 'Maint.', 0xE90F)
    Perf  = @('Système', 'Système', 0xE770)
    Secu  = @('Sécurité', 'Sécurité', 0xE72E)
    Perso = @('Personnalisation', 'Perso.', 0xE771)
    Hw    = @('Périphériques', 'Périph.', 0xE772)
    Apps  = @('Applications', 'Apps', 0xE71D)
    Svc   = @('Services et tâches', 'Services', 0xE912)
    Net   = @('Réseau', 'Réseau', 0xE968)
    Log   = @('Journal', 'Journal', 0xE81C)
}
$FontIcon = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets')
function Set-TwoCol($Grid, $L, $R, [int]$Base, [bool]$Narrow, [bool]$Star) {
    if (-not $Grid -or -not $L -or -not $R) { return }
    if ($Narrow) {
        $Grid.ColumnDefinitions[1].Width = [Windows.GridLength]::new(0)
        $Grid.ColumnDefinitions[2].Width = [Windows.GridLength]::new(0)
        if ($Star) {
            $Grid.RowDefinitions.Clear()
            # 2.0 : colonne de gauche (Nettoyage, action principale de la page) plus haute : 3/5 de la hauteur, avant 1/2
            foreach ($i in 1..2) {
                $rd = [Windows.Controls.RowDefinition]::new()
                $rd.Height = [Windows.GridLength]::new($(if ($i -eq 1) { 3 } else { 2 }), [Windows.GridUnitType]::Star)
                [void]$Grid.RowDefinitions.Add($rd)
            }
        } else {
            while ($Grid.RowDefinitions.Count -lt $Base + 2) {
                $rd = [Windows.Controls.RowDefinition]::new()
                $rd.Height = [Windows.GridLength]::Auto
                [void]$Grid.RowDefinitions.Add($rd)
            }
        }
        [Windows.Controls.Grid]::SetColumnSpan($L, 3)
        [Windows.Controls.Grid]::SetColumn($R, 0); [Windows.Controls.Grid]::SetColumnSpan($R, 3); [Windows.Controls.Grid]::SetRow($R, $Base + 1)
        $R.Margin = New-Thickness 0 12 0 0
    } else {
        $Grid.ColumnDefinitions[1].Width = [Windows.GridLength]::new(12)
        $Grid.ColumnDefinitions[2].Width = [Windows.GridLength]::new(1, [Windows.GridUnitType]::Star)
        if ($Star) { $Grid.RowDefinitions.Clear() }
        [Windows.Controls.Grid]::SetColumnSpan($L, 1)
        [Windows.Controls.Grid]::SetColumn($R, 2); [Windows.Controls.Grid]::SetColumnSpan($R, 1); [Windows.Controls.Grid]::SetRow($R, $Base)
        $R.Margin = New-Thickness 0 0 0 0
    }
}
# Pastille sur l'onglet : nombre de modifications sélectionnées mais pas encore appliquées dans cette page
$TabBadges = @{}
function New-TabContent([int]$Glyph, [string]$Text, [string]$Page) {
    # entrée de la barre latérale (2.0) : icône de 16 px, libellé, pastille collée à droite (avant : onglet horizontal)
    $sp = [Windows.Controls.DockPanel]::new(); $sp.LastChildFill = $true
    $g = [Windows.Controls.TextBlock]::new(); $g.Text = [string][char]$Glyph; $g.FontFamily = $FontIcon; $g.FontSize = 16; $g.VerticalAlignment = 'Center'
    [Windows.Controls.DockPanel]::SetDock($g, 'Left'); [void]$sp.Children.Add($g)
    if ($Page) {
        $bd = [Windows.Controls.Border]::new()
        $bd.CornerRadius = [Windows.CornerRadius]::new(9)
        $bd.MinWidth = 18
        $bd.Height = 18
        $bd.Padding = New-Thickness 5 0 5 0
        $bd.Margin = New-Thickness $(if ($Text) { 8 } else { 2 }) 0 0 0; $bd.VerticalAlignment = 'Center'; $bd.Visibility = 'Collapsed'
        $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentBrush')
        $bt = [Windows.Controls.TextBlock]::new()
        $bt.FontSize = 11
        $bt.FontWeight = [Windows.FontWeights]::SemiBold
        $bt.HorizontalAlignment = 'Center'
        $bt.VerticalAlignment = 'Center'
        $bt.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OnAccentBrush')
        $bd.Child = $bt; [Windows.Controls.DockPanel]::SetDock($bd, 'Right'); [void]$sp.Children.Add($bd); $TabBadges[$Page] = $bd
    }
    if ($Text) {
        $g.Margin = New-Thickness 0 0 12 0
        $t = [Windows.Controls.TextBlock]::new()
        $t.Text = $Text
        $t.VerticalAlignment = 'Center'
        $t.TextTrimming = 'CharacterEllipsis'
        [void]$sp.Children.Add($t)
    }
    $sp
}
# nombre de modifications en attente par page (réglages, applications au démarrage, nettoyage, applications à désinstaller)
function Get-PendingByPage {
    $st = @(Get-StagedRow)
    $perfTw = @($st | Where-Object { $_.Tweak -and $_.Tweak.Page -eq 'Perf' }).Count
    $perfSu = @($st | Where-Object { $_.Entry }).Count
    $persoTw = @($st | Where-Object { $_.Tweak -and $_.Tweak.Page -eq 'Perso' }).Count
    $secuTw = @($st | Where-Object { $_.Tweak -and $_.Tweak.Page -eq 'Secu' }).Count
    $cl = $(if ($CleanUI -and $CleanUI.Count) { @(Get-CleanSelection).Count } else { 0 })
    @{ Perf = @{ N = $perfTw + $perfSu; D = @($(if ($perfTw) { '{0} {1}' -f $perfTw, (Get-Plural $perfTw 'réglage' 'réglages') }), $(if ($perfSu) { '{0} {1} au démarrage' -f $perfSu, (Get-Plural $perfSu 'application' 'applications') })) }
       Perso = @{ N = $persoTw; D = @($(if ($persoTw) { '{0} {1}' -f $persoTw, (Get-Plural $persoTw 'réglage' 'réglages') })) }
       Secu = @{ N = $secuTw; D = @($(if ($secuTw) { '{0} {1}' -f $secuTw, (Get-Plural $secuTw 'réglage' 'réglages') })) }
       Maint = @{ N = $cl; D = @($(if ($cl) { '{0} {1} de nettoyage' -f $cl, (Get-Plural $cl 'élément' 'éléments') })) } }
}
function Update-TabBadge {
    $pp = Get-PendingByPage
    $names = @{ Perf = 'Système'; Secu = 'Sécurité'; Perso = 'Personnalisation'; Maint = 'Maintenance' }
    $tip = @()
    foreach ($k in 'Maint', 'Perf', 'Secu', 'Perso') {
        $n = [int]$pp[$k].N; $bd = $TabBadges[$k]
        $d = @($pp[$k].D | Where-Object { $_ }) -join ', '
        if ($n) { $tip += '{0} : {1}' -f $names[$k], $d }
        if ($bd) {
            $bd.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
            $bd.Child.Text = "$n"
            $bd.ToolTip = $(if ($n) { "En attente d'application : $d" } else { $null })
        }
    }
    # bouton du bas : détail de ce qui sera appliqué, page par page
    $Ui.RunBtn.ToolTip = Format-RunTip $tip ([int]$Sync.SelCount) ([bool]$Sync.Running)
}
# info-bulle du bouton « Appliquer la sélection » : raccourci toujours rappelé, puis ce qui sera fait
function Format-RunTip([string[]]$Lines, [int]$Count, [bool]$Running) {
    $l = @('Appliquer la sélection (Ctrl+Entrée)')
    if (-not $Count) { $l += 'Aucun élément sélectionné' }
    elseif ($Running) { $l += 'Une tâche est en cours : nettoyage et désinstallation seront mis en file d''attente' }
    if (@($Lines).Count) { $l += 'En attente d''application :'; $l += $Lines }
    $l -join "`n"
}
# Barre latérale (2.0) : 'full' = icône et libellé (212 px), 'icon' = icônes seules (60 px), libellé en info-bulle
$SideWidth = @{ full = 212; icon = 60 }
function Set-TabFormat([string]$Mode) {
    if ($Mode -ne 'icon') { $Mode = 'full' }
    foreach ($p in $NavInfo.Keys) {
        $b = $Ui["Nav$p"]; $n = $NavInfo[$p]
        # raccourci affiché seulement s'il existe (Ctrl+1 à Ctrl+9 : 86-evenements.ps1)
        $ix = 1 + [array]::IndexOf([string[]]$PageNames, [string]$p)
        $b.ToolTip = $(if ($ix -ge 1 -and $ix -le 9) { '{0}  (Ctrl+{1})' -f $n[0], $ix } else { $n[0] }); $b.Width = [double]::NaN; $b.MinWidth = 0
        if ($Mode -eq 'icon') { $b.Content = New-TabContent $n[2] '' $p; $b.Padding = New-Thickness 4 0 4 0; $b.HorizontalContentAlignment = 'Center' }
        else { $b.Content = New-TabContent $n[2] $n[0] $p; $b.Padding = New-Thickness 14 0 12 0; $b.HorizontalContentAlignment = 'Stretch' }
    }
    $Ui.SideBar.Width = $SideWidth[$Mode]
    $Ui.SideBar.Child.Margin = $(if ($Mode -eq 'icon') { New-Thickness 8 4 8 12 } else { New-Thickness 10 4 10 12 })
    $Ui.AppInfo.Visibility = $(if ($Mode -eq 'icon') { 'Collapsed' } else { 'Visible' })
    $Ui.NavToggle.ToolTip = $(if ($Mode -eq 'icon') { 'Déplier le menu' } else { 'Replier le menu' })
}
# format de la barre latérale : choix mémorisé (bouton menu de la barre de titre), sinon selon la largeur utile (dépliée
# à partir de 1000 px, zoom compris ; hystérésis de 40 px pour ne pas basculer en boucle au bord)
function Get-TabMode([double]$Width = -1, [double]$Zoom = -1, [string]$Fold = $Resp.Fold, [string]$Cur = $Resp.Mode) {
    if ($Fold -in 'full', 'icon') { return $Fold }
    if ($Width -lt 0) { $Width = $Window.ActualWidth }
    if ($Zoom -le 0) { $Zoom = $(if ($UiZoom -gt 0) { $UiZoom } else { 1 }) }
    $w = $Width / $Zoom
    if ($w -le 0) { return 'full' }
    $lim = $(if ($Cur -eq 'icon') { 1040 } else { 1000 })
    $(if ($w -ge $lim) { 'full' } else { 'icon' })
}
# bouton menu : bascule dépliée / icônes, mémorisée (HKCU\Software\Oliv_Maintenance\Affichage, valeur Menu)
function Switch-SideBar {
    $Resp.Fold = $(if ($Resp.Mode -eq 'icon') { 'full' } else { 'icon' })
    try { $k = Open-RegKey $OvRegKey $true $true; try { $k.SetValue('Menu', $Resp.Fold) } finally { $k.Close() } } catch { Write-Ignored 'Format du menu' $_ }
    Update-Responsive
}
# nombre de colonnes selon la largeur utile : largeur de la fenêtre divisée par le zoom de l'interface, moins la barre
# latérale (2.0). Info3 : Accueil sur 3 colonnes ; Cols : Maintenance, Système, Personnalisation, Périphériques sur 2
# colonnes ; Secu : colonnes de Sécurité (1 à 3)
function Get-ResponsiveLayout([double]$Width, [double]$Zoom, [double]$Side = 0) {
    if ($Zoom -le 0) { $Zoom = 1 }
    $w = $Width / $Zoom - $Side
    @{ W = $w; Info3 = $w -ge 960; Cols = $(if ($w -ge 900) { 'two' } else { 'one' }); Secu = $(if ($w -ge 1240) { 3 } elseif ($w -ge 900) { 2 } else { 1 }) }
}
function Update-Responsive {
    $mode = Get-TabMode
    $lay = Get-ResponsiveLayout $Window.ActualWidth $UiZoom $SideWidth[$mode]
    $w = $lay.W
    if ($w -le 0) { return }
    if ($mode -ne $Resp.Mode) {
        # changement de format de la barre latérale (dépliée / icônes) : nouveau contenu en fondu, sans saut brutal
        if ($Resp.Mode) { Start-Transition $Ui.TabStrip -From 0.2 -Ms 220 }
        $Resp.Mode = $mode
        Set-TabFormat $mode
    }
    # zone de contenu étroite : libellés courts des boutons du bas
    $short = $w -lt 760
    if ($short -ne $Resp.Short -or -not $Resp.ShortSet) {
        $Resp.Short = $short; $Resp.ShortSet = $true
        $Ui.RunBtn.MinWidth      = $(if ($Resp.Short) { 110 } else { 200 })
        $Ui.OpenLogDir.Content   = $(if ($Resp.Short) { 'Journaux' } else { 'Dossier des journaux' })
        Update-ApplyButton
    }
    $ic = $lay.Info3
    if ($ic -ne $Resp.InfoThree) { $Resp.InfoThree = $ic; Set-InfoLayout $ic }
    $cols = $lay.Cols
    if ($cols -ne $Resp.Cols) {
        $Resp.Cols = $cols
        $one = $cols -eq 'one'
        Set-TwoCol $Ui.MaintGrid $Ui.MaintLeft $Ui.MaintRight 0 $one $false
        Set-TwoCol $Ui.PerfLeft.Parent $Ui.PerfLeft $Ui.PerfRight 0 $one $false
        Set-TwoCol $Ui.PersoLeft.Parent $Ui.PersoLeft $Ui.PersoRight 0 $one $false
        Set-TwoCol $Ui.HwLeft.Parent $Ui.HwLeft $Ui.HwRight 0 $one $false
    }
    # Sécurité : 3 colonnes sur grand écran (tout visible sans défiler), 2 puis 1 en dessous
    # 3 colonnes sur grand écran (Sécurité | Confidentialité | Publicités), 2 puis 1 en dessous
    $sm = $lay.Secu
    if ($sm -ne $Resp.SecuCols) { $Resp.SecuCols = $sm; Set-SecuLayout $sm }
}
function Set-InfoLayout([bool]$Three) {
    $g = $Ui.InfoGrid
    $g.ColumnDefinitions[1].Width = [Windows.GridLength]::new($(if ($Three) { 12 } else { 0 }))
    $g.ColumnDefinitions[3].Width = [Windows.GridLength]::new($(if ($Three) { 12 } else { 0 }))
    $g.ColumnDefinitions[2].Width = [Windows.GridLength]::new($(if ($Three) { 1 } else { 0 }), [Windows.GridUnitType]::Star)
    $g.ColumnDefinitions[4].Width = [Windows.GridLength]::new($(if ($Three) { 1 } else { 0 }), [Windows.GridUnitType]::Star)
    $i = 0
    foreach ($p in $Ui.InfoLeft, $Ui.InfoMid, $Ui.InfoRight) {
        [Windows.Controls.Grid]::SetColumn($p, $(if ($Three) { 2 * $i } else { 0 }))
        [Windows.Controls.Grid]::SetColumnSpan($p, $(if ($Three) { 1 } else { 5 }))
        [Windows.Controls.Grid]::SetRow($p, $(if ($Three) { 0 } else { $i }))
        $i++
    }
}
$Window.Add_SizeChanged({ Update-Responsive })
# Dépannage (Maintenance) : cartes de 300 px au moins, 4 colonnes au plus (marge négative de 12 de la grille comprise)
function Get-FixColumn([double]$Width) { [int][math]::Max([double]1, [math]::Min([double]4, [math]::Floor($Width / 312))) }
$Ui.FixGrid.Add_SizeChanged({ param($s, $e) $n = Get-FixColumn $e.NewSize.Width; if ($s.Columns -ne $n) { $s.Columns = $n } })
# Barres d'en-tête (titre et boutons, filtres et recherche) : page étroite = partie ancrée à droite ou à gauche passée sur sa
# propre ligne (avant : texte ou filtres coupés à la taille minimale). Min : largeur sous laquelle on passe à 2 lignes
$HeadBar = @{ MaintHead = @{ Min = 760; Dock = 'Bottom'; M = @(0, 10, 0, 0) }; PerfHead = @{ Min = 760; Dock = 'Bottom'; M = @(0, 10, 0, 0) }
              AppsFindBar = @{ Min = 560; Dock = 'Top'; M = @(0, 0, 0, 10) }
              SvcBar = @{ Min = 690; Dock = 'Top'; M = @(0, 0, 0, 10) }; TskBar = @{ Min = 860; Dock = 'Top'; M = @(0, 0, 0, 10) } }
function Set-HeadBar($Bar, [double]$Width) {
    $o = $HeadBar[$Bar.Name]; $x = $Bar.Children[0]; $nar = $Width -lt $o.Min
    if ($null -eq $o.Was) { $o.Was = @{ Dock = [Windows.Controls.DockPanel]::GetDock($x); M = $x.Margin; H = $x.HorizontalAlignment } }
    if ($nar -eq [bool]$o.On) { return }
    $o.On = $nar
    [Windows.Controls.DockPanel]::SetDock($x, $(if ($nar) { $o.Dock } else { $o.Was.Dock }))
    $x.Margin = $(if ($nar) { New-Thickness $o.M[0] $o.M[1] $o.M[2] $o.M[3] } else { $o.Was.M })
    $x.HorizontalAlignment = $(if ($nar) { 'Left' } else { $o.Was.H })
}
foreach ($k in @($HeadBar.Keys)) { $Ui[$k].Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Set-HeadBar $s $e.NewSize.Width } }) }
# Réseau : page étroite = terminal sous les cartes, dans la même colonne qui défile (avant : terminal coupé à droite)
function Set-NetLayout([double]$Width) {
    $nar = $Width -lt 760; if ($nar -eq [bool]$Resp.NetNarrow) { return }
    $Resp.NetNarrow = $nar; $t = $Ui.NetTerm; $cd = $Ui.PageNet.ColumnDefinitions
    [void]$t.Parent.Children.Remove($t)
    $cd[0].MaxWidth = $(if ($nar) { [double]::PositiveInfinity } else { 600 }); $cd[0].MinWidth = $(if ($nar) { 0 } else { 380 })
    $cd[1].Width = [Windows.GridLength]::new($(if ($nar) { 0 } else { 12 })); $cd[2].MinWidth = $(if ($nar) { 0 } else { 360 })
    $cd[2].Width = $(if ($nar) { [Windows.GridLength]::new(0) } else { [Windows.GridLength]::new(1, 'Star') })
    $t.Height = $(if ($nar) { 380 } else { [double]::NaN })
    if ($nar) { [void]$Ui.NetLeft.Children.Add($t) } else { [void]$Ui.PageNet.Children.Add($t) }
}
$Ui.PageNet.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Set-NetLayout $e.NewSize.Width } })
# format de la barre latérale choisi par l'utilisateur (bouton menu), sinon automatique
$Resp.Fold = "$(Get-RegValue $OvRegKey 'Menu')"
$Ui.NavToggle.Add_Click({ Switch-SideBar })
$Window.Add_SizeChanged({ if ($Window.WindowState -eq 'Maximized') { $Ui.RootBorder.Margin = Get-MaxOverhang } })
$Window.Add_LocationChanged({ if ($Window.WindowState -eq 'Maximized') { $Ui.RootBorder.Margin = Get-MaxOverhang } })

# Sécurité : 3 colonnes (Sécurité + Réseau | Confidentialité | Publicités), 2 colonnes (Publicités sous les 2 premières,
# pleine largeur) ou 1 colonne (empilées)
function Set-SecuLayout([int]$Cols) {
    # 2 colonnes au plus, comme les autres onglets de réglages (avant : 3 sur grand écran) : Confidentialité puis
    # Publicités et suggestions à gauche, Sécurité (réglages plus techniques) à droite ; 1 colonne : même ordre
    if ($Cols -gt 2) { $Cols = 2 }
    $g = $Ui.SecuGrid
    $wd = $(if ($Cols -eq 2) { @(1, 12, 1, 0, 0) } else { @(1, 0, 0, 0, 0) })
    for ($i = 0; $i -lt 5; $i++) { $g.ColumnDefinitions[$i].Width = $(if ($i % 2) { [Windows.GridLength]::new($wd[$i]) } elseif ($wd[$i]) { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::new(0) }) }
    # [ligne, colonne, lignes couvertes] pour Confidentialité, Publicités, Sécurité
    $pos = $(if ($Cols -eq 2) { @(@(0, 0, 1), @(1, 0, 1), @(0, 2, 2)) } else { @(@(0, 0, 1), @(1, 0, 1), @(2, 0, 1)) })
    $i = 0
    foreach ($p in $Ui.SecuMid, $Ui.SecuRight, $Ui.SecuLeft) {
        [Windows.Controls.Grid]::SetRow($p, $pos[$i][0]); [Windows.Controls.Grid]::SetColumn($p, $pos[$i][1])
        [Windows.Controls.Grid]::SetColumnSpan($p, 1); [Windows.Controls.Grid]::SetRowSpan($p, $pos[$i][2])
        $i++
    }
}
