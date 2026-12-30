# Barre de titre dessinée par l'application (comme la fenêtre principale) : icône, titre, réduire / agrandir / fermer,
# thème clair / sombre ; fenêtre sans cadre Windows (WindowChrome) et agrandissement calé exactement sur la zone de travail
# (WinPlace.MaxHook, découpage WindowChrome retiré) : avec la barre native, la fenêtre agrandie laissait une ligne de
# pixels non couverte en haut de l'écran.
function Add-AppChrome($W) {
    $ch = [Windows.Shell.WindowChrome]::new(); $ch.CaptionHeight = 40; $ch.ResizeBorderThickness = New-Thickness 6 6 6 6
    $ch.GlassFrameThickness = New-Thickness 0 0 0 0; $ch.CornerRadius = [Windows.CornerRadius]::new(0); $ch.UseAeroCaptionButtons = $false
    [Windows.Shell.WindowChrome]::SetWindowChrome($W, $ch)
    $old = $W.Content; $W.Content = $null
    $rb = [Windows.Controls.Border]::new()
    $rb.BorderThickness = New-Thickness 1 1 1 1
    $rb.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $dp = [Windows.Controls.DockPanel]::new(); $dp.LastChildFill = $true; $rb.Child = $dp
    $bar = [Windows.Controls.Grid]::new(); $bar.Height = 40; $bar.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty, 'SideBrush')
    [Windows.Controls.DockPanel]::SetDock($bar, 'Top')
    [void]$bar.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new())
    $c2 = [Windows.Controls.ColumnDefinition]::new()
    $c2.Width = [Windows.GridLength]::Auto
    [void]$bar.ColumnDefinitions.Add($c2)
    $tp = [Windows.Controls.StackPanel]::new(); $tp.Orientation = 'Horizontal'; $tp.VerticalAlignment = 'Center'; $tp.Margin = New-Thickness 12 0 0 0
    if ($AppIcon) {
        $im = [Windows.Controls.Image]::new()
        $im.Source = $AppIcon
        $im.Width = 16
        $im.Height = 16
        $im.Margin = New-Thickness 0 0 10 0
        [void]$tp.Children.Add($im)
    }
    $tt = New-Text "$($W.Title)"; $tt.FontSize = 12; $tt.VerticalAlignment = 'Center'; $tt.TextTrimming = 'CharacterEllipsis'; [void]$tp.Children.Add($tt)
    [void]$bar.Children.Add($tp)
    $bp = [Windows.Controls.StackPanel]::new()
    $bp.Orientation = 'Horizontal'
    $bp.VerticalAlignment = 'Stretch'
    [Windows.Controls.Grid]::SetColumn($bp, 1)
    $mk = { param($G, $Tip, $St)
        $b = [Windows.Controls.Button]::new()
        $b.Content = [string][char]$G
        $b.Style = $Window.FindResource($St)
        $b.ToolTip = $Tip
        $b.Height = 40
        $b.Tag = $W
        [void]$bp.Children.Add($b)
        $b
    }
    $bMin = & $mk 0xE921 'Réduire' 'CaptionBtn'; $bMax = & $mk 0xE922 'Agrandir' 'CaptionBtn'; $bCl = & $mk 0xE8BB 'Fermer' 'CaptionCloseBtn'
    $bMin.Add_Click({ param($s, $e) $s.Tag.WindowState = 'Minimized' })
    $bMax.Add_Click({ param($s, $e) $s.Tag.WindowState = $(if ($s.Tag.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
    $bCl.Add_Click({ param($s, $e) $s.Tag.Close() })
    [void]$bar.Children.Add($bp)
    [void]$dp.Children.Add($bar)
    if ($old) { [void]$dp.Children.Add($old) }
    $W.Content = $rb
    $W.Resources['_olivmChrome'] = @{ Root = $rb; Max = $bMax }
    $W.Add_SourceInitialized({ param($s, $e)
        try { [Windows.Interop.HwndSource]::FromHwnd([Windows.Interop.WindowInteropHelper]::new($s).Handle).AddHook($script:MaxHook) } catch { Write-Ignored 'Agrandissement de la fenêtre' $_ }
        try { [void][_OlivM.WinPlace]::RoundCorners([Windows.Interop.WindowInteropHelper]::new($s).Handle) } catch { Write-Ignored 'Coins arrondis de la fenêtre' $_ }
    })
    $upd = { param($s, $e)
        $c = $s.Resources['_olivmChrome']; if (-not $c) { return }
        if ($s.WindowState -eq 'Maximized') {
            $c.Root.Margin = Get-MaxOverhang $s
            $c.Root.BorderThickness = New-Thickness 0 0 0 0
            $c.Max.Content = [string][char]0xE923
            $c.Max.ToolTip = 'Restaurer'
        }
        else {
            $c.Root.Margin = New-Thickness 0 0 0 0
            $c.Root.BorderThickness = New-Thickness 1 1 1 1
            $c.Max.Content = [string][char]0xE922
            $c.Max.ToolTip = 'Agrandir'
        }
    }
    $W.Add_StateChanged($upd)
    $W.Add_SizeChanged({ param($s, $e)
        if ($s.WindowState -eq 'Maximized') { $c = $s.Resources['_olivmChrome']; if ($c) { $c.Root.Margin = Get-MaxOverhang $s } }
    })
    $W.Add_ContentRendered($upd)
}
function Set-ChildWindow($W, [string]$Name) {
    Add-AppChrome $W
    Add-WindowAnim $W
    $W.Add_PreviewMouseWheel($ZoomWheel); $W.Add_PreviewKeyDown($ZoomKeys); $W.Add_ContentRendered({ param($s, $e) Set-WindowZoom $s })
    if ($Name) {
        $W.Uid = $Name; $W.Add_Closing({ param($s, $e) Save-WindowPlacement "$($s.Uid)" $s })
        if (Restore-WindowPlacement $Name $W) { return }
    }
    try {
        if ($Window.WindowState -eq 'Normal') {
            $W.Left = $Window.Left + [math]::Max([double]0, ($Window.ActualWidth - $W.Width) / 2)
            # hauteur calculée d'après le contenu (SizeToContent, Height = NaN) : position provisoire sur la fenêtre
            # principale, puis centrage une fois la taille connue (avant : Top = NaN, fenêtre placée par Windows, parfois
            # sur un autre écran)
            if ([double]::IsNaN($W.Height)) {
                $W.Top = $Window.Top + 80
                $W.Add_ContentRendered({ param($s, $e)
                    if ($s.Resources.Contains('_olivmCentered') -or $Window.WindowState -ne 'Normal') { return }
                    $s.Resources['_olivmCentered'] = $true
                    $s.Top = $Window.Top + [math]::Max([double]0, ($Window.ActualHeight - $s.ActualHeight) / 2) })
            } else { $W.Top = $Window.Top + [math]::Max([double]0, ($Window.ActualHeight - $W.Height) / 2) }
        } else { $W.WindowStartupLocation = 'CenterScreen' }
    } catch { $W.WindowStartupLocation = 'CenterScreen' }
}
# Zoom général appliqué à une boîte de dialogue (Show-Dialog, Clé USB) : contenu agrandi comme la fenêtre principale,
# largeur fixe et hauteur maximale multipliées d'autant (bornées à l'écran). Avant : boîtes toujours à 100 %.
function Set-DialogZoom($Dlg) {
    if (-not $Dlg -or -not $Dlg.Content) { return }
    $z = $UiZoom; $b = $Dlg.Resources['_olivmBase']; $wa = [Windows.SystemParameters]::WorkArea
    $Dlg.Content.LayoutTransform = $(if ([math]::Abs($z - 1) -lt 0.01) { $null } else { [Windows.Media.ScaleTransform]::new($z, $z) })
    # boîte redimensionnable (Enable-DialogResize) : taille laissée à l'utilisateur
    if ($b -and -not $b.Free) {
        $Dlg.Width = [math]::Min([double]($b.W * $z), [double]($wa.Width - 40))
        if ($b.H) { $Dlg.MaxHeight = [math]::Min([double]($b.H * $z), [double]($wa.Height - 40)) }
    }
}
# Boîte de dialogue : zoom général, Ctrl + molette / Ctrl + / Ctrl - / Ctrl 0 (zoom de toute l'application, boîte comprise)
# et barre de titre de Windows au thème de l'application (sombre ou claire ; avant : toujours claire)
function Set-DialogLook($Dlg, [double]$Width, [double]$MaxHeight) {
    $Dlg.Resources['_olivmBase'] = @{ W = $Width; H = $MaxHeight }
    Set-DialogZoom $Dlg
    $Dlg.Add_PreviewMouseWheel({ param($s, $e) & $ZoomWheel $s $e; if ($e.Handled) { Set-DialogZoom $s } })
    $Dlg.Add_PreviewKeyDown({ param($s, $e) & $ZoomKeys $s $e; if ($e.Handled) { Set-DialogZoom $s } })
    $Dlg.Add_SourceInitialized({ param($s, $e)
        try { [void][_OlivM.WinPlace]::DarkTitle([Windows.Interop.WindowInteropHelper]::new($s).Handle, ($Sync.Theme -eq 'Dark')) } catch { Write-Ignored 'Barre de titre des boîtes de dialogue' $_ }
        # Windows 11 : barre de titre de la couleur de la barre latérale (SideBrush), comme les fenêtres de l'application
        try { $c = $Window.Resources['SideBrush'].Color; [void][_OlivM.WinPlace]::CaptionColor([Windows.Interop.WindowInteropHelper]::new($s).Handle, ([int]$c.R -shl 16) -bor ([int]$c.G -shl 8) -bor [int]$c.B) } catch { Write-Ignored 'Couleur de la barre de titre' $_ }
    })
}
# zone utile de l'écran où se trouve la fenêtre (sans la barre des tâches), dans l'unité de WPF
function Get-ScreenArea($W) {
    Add-Type -AssemblyName System.Windows.Forms
    $a = [Windows.Forms.Screen]::FromHandle([Windows.Interop.WindowInteropHelper]::new($W).Handle).WorkingArea
    $m = [Windows.PresentationSource]::FromVisual($W).CompositionTarget.TransformFromDevice
    $tl = $m.Transform([Windows.Point]::new($a.Left, $a.Top)); $br = $m.Transform([Windows.Point]::new($a.Right, $a.Bottom))
    @{ T = $tl.Y; L = $tl.X; B = $br.Y; R = $br.X }
}
# taille enregistrée « largeur;hauteur;agrandie », ramenée à l'écran ; $null si absente ou illisible
function Get-DialogSize([string]$Saved, [double]$MaxW, [double]$MaxH) {
    if ($Saved -notmatch '^(\d{3,5});(\d{3,5});([01])$') { return $null }
    @{ W = [math]::Min([double]$Matches[1], $MaxW); H = [math]::Min([double]$Matches[2], $MaxH); Max = $Matches[3] -eq '1' }
}
# boîte longue : redimensionnable et agrandissable, entière à l'écran à l'ouverture ; taille choisie gardée sous $Key.
# À appeler avant l'affichage ($OnReady de Show-Dialog). Le contenu ajouté (Extra) prend la place gagnée
function Enable-DialogResize($Dlg, [string]$Key, [double]$MinW = 560) {
    $wa = [Windows.SystemParameters]::WorkArea; $b = $Dlg.Resources['_olivmBase']; $b.Free = $true; $b.Key = "Taille$Key"
    $Dlg.ResizeMode = 'CanResize'; $Dlg.MinWidth = [math]::Min([double]($MinW * $UiZoom), [double]($wa.Width - 40)); $Dlg.MinHeight = [math]::Min([double](420 * $UiZoom), [double]($wa.Height - 40)); $Dlg.MaxHeight = $wa.Height
    [Windows.Controls.DockPanel]::SetDock($Dlg.FindName('Extra'), 'Top')
    $s = Get-DialogSize "$(Get-RegValue $TrayKey $b.Key)" $wa.Width $wa.Height; $b.Size = $s
    if ($s) { $Dlg.SizeToContent = 'Manual'; $Dlg.Width = [math]::Max($s.W, $Dlg.MinWidth); $Dlg.Height = [math]::Max($s.H, $Dlg.MinHeight) }
    # pas de bouton « Réduire » : une boîte réduite bloquerait l'application sans se voir
    $Dlg.Add_SourceInitialized({ param($s, $e) try { [_OlivM.WinPlace]::NoMinimize([Windows.Interop.WindowInteropHelper]::new($s).Handle) } catch { Write-Ignored 'Bouton Réduire de la boîte' $_ } })
    $Dlg.Add_ContentRendered({ param($s, $e)
        $b = $s.Resources['_olivmBase']; $h = $s.ActualHeight; $s.SizeToContent = 'Manual'; $s.Height = $h; $s.MaxHeight = [double]::PositiveInfinity
        $a = Get-ScreenArea $s; $f = Get-WindowFit $s.Top $s.Left $s.ActualWidth $h $a.T $a.L $a.B $a.R; if ($f.Cut -gt 0) { $s.Height = $h - $f.Cut }; $s.Top = $f.Top; $s.Left = $f.Left
        $b.W0 = $s.Width; $b.H0 = $s.Height; if ($b.Size -and $b.Size.Max) { $s.WindowState = 'Maximized' } })
    $Dlg.Add_Closing({ param($s, $e)
        try {
            $b = $s.Resources['_olivmBase']; $mx = $s.WindowState -eq 'Maximized'; $r = $s.RestoreBounds; if ($r.IsEmpty -or -not $b.W0) { return }
            # jamais touchée : hauteur ajustée au contenu à la prochaine ouverture aussi
            if (-not $b.Size -and -not $mx -and [math]::Abs($r.Width - $b.W0) -lt 3 -and [math]::Abs($r.Height - $b.H0) -lt 3) { return }
            Set-RegValue $TrayKey $b.Key ('{0:0};{1:0};{2}' -f $r.Width, $r.Height, [int]$mx) 'String'
        } catch { Write-Ignored 'Taille de la boîte' $_ } })
}
# Boîte de dialogue de l'application (remplace la MessageBox Windows, non thémable et à largeur fixe) :
# icône de type, titre (1er paragraphe du message), texte, liste défilante optionnelle, note, boutons personnalisés.
# Boutons : @{ T = 'texte'; V = 'valeur renvoyée'; S = 'PrimaryBtn|WarnBtn|ActionBtn'; D = défaut (Entrée); C = annulation (Échap) }
function Show-Dialog([string]$Message, [string]$Kind = 'Info', [object[]]$Buttons, [string[]]$List, [string]$Foot, [int]$Width = 0, $Extra, [scriptblock]$OnReady) {
    if ($Kind -eq 'Error') { Set-UiErrShown }
    if (-not $Buttons) { $Buttons = @(@{ T = 'OK'; V = 'OK'; S = 'PrimaryBtn'; D = $true; C = $true }) }
    if (-not $Width) { $Width = $(if ($List) { 760 } else { 600 }) }
    $x = [xml]@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance" Width="$Width" SizeToContent="Height" MaxHeight="780" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        ShowInTaskbar="False" Background="{DynamicResource PanelBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True">
  <DockPanel>
    <Border DockPanel.Dock="Bottom" Background="{DynamicResource SideBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,1,0,0" Padding="24,14,24,14">
      <StackPanel x:Name="Btns" Orientation="Horizontal" HorizontalAlignment="Right"/>
    </Border>
    <Grid Margin="24,22,24,20">
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <TextBlock x:Name="Ico" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" VerticalAlignment="Top" Margin="0,0,16,0"/>
      <DockPanel Grid.Column="1">
        <TextBlock x:Name="Head" DockPanel.Dock="Top" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="Body" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,8,0,0" Foreground="{DynamicResource FgBrush}"/>
        <TextBlock x:Name="Foot" DockPanel.Dock="Bottom" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,12,0,0"/>
        <ContentControl x:Name="Extra" DockPanel.Dock="Bottom" Margin="0,14,0,0" Focusable="False"/>
        <Border x:Name="ListBox" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8" Margin="0,14,0,0">
          <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="460"><StackPanel x:Name="List" Margin="12,8,12,8"/></ScrollViewer>
        </Border>
      </DockPanel>
    </Grid>
  </DockPanel>
</Window>
"@
    $dlg = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $dlg.Resources.MergedDictionaries.Add($Window.Resources)
    # propriétaire : fenêtre active de l'application (analyseur d'espace disque ou fenêtre principale)
    # (moniteur de ressources compris : avant, ses confirmations s'ouvraient sur la fenêtre principale, parfois derrière lui)
    $own = Get-ActiveAppWindow
    if ($own) { $dlg.Owner = $own } else { $dlg.WindowStartupLocation = 'CenterScreen' }
    if ($AppIcon) { $dlg.Icon = $AppIcon }; Add-WindowAnim $dlg
    Set-DialogLook $dlg $Width 780
    $k = @{ Info = @(0xE946, 'AccentBrush'); Question = @(0xE9CE, 'AccentBrush'); Warn = @(0xE7BA, 'WarnFgBrush'); Error = @(0xEA39, 'ErrFgBrush'); Ok = @(0xE930, 'OkFgBrush') }[$Kind]
    if (-not $k) { $k = @(0xE946, 'AccentBrush') }
    $ico = $dlg.FindName('Ico'); $ico.Text = [string][char]$k[0]; $ico.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $k[1])
    $parts = "$Message" -split "`r?`n`r?`n", 2
    $dlg.FindName('Head').Text = $parts[0].Trim()
    $bd = $dlg.FindName('Body'); if ($parts.Count -gt 1 -and $parts[1].Trim()) { $bd.Text = $parts[1].Trim() } else { $bd.Visibility = 'Collapsed' }
    $ft = $dlg.FindName('Foot'); if ($Foot) { $ft.Text = $Foot } else { $ft.Visibility = 'Collapsed' }
    $lst = $dlg.FindName('List')
    if ($List) {
        # liste dans une zone de texte en lecture seule : lignes sélectionnables et copiables (Ctrl+C, clic droit)
        $tb = [Windows.Controls.TextBox]::new(); $tb.IsReadOnly = $true; $tb.TextWrapping = 'Wrap'; $tb.BorderThickness = New-Thickness 0 0 0 0
        $tb.Background = [Windows.Media.Brushes]::Transparent; $tb.FontSize = 13; $tb.Padding = New-Thickness 0 0 0 0
        $tb.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush'); $tb.SetResourceReference([Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, 'FgBrush')
        $tb.Text = (@($List) -join "`r`n"); [void]$lst.Children.Add($tb)
    }
    else { $dlg.FindName('ListBox').Visibility = 'Collapsed' }
    $ex = $dlg.FindName('Extra'); if ($Extra) { $ex.Content = $Extra } else { $ex.Visibility = 'Collapsed' }
    $res = @{ V = $null }
    $cancelV = $null
    $bp = $dlg.FindName('Btns')
    # disposition commune à toutes les confirmations : actions à gauche (grises, rouges si irréversibles),
    # bouton d'annulation (Non / Annuler / Plus tard...) tout à droite, en bleu, et validé par Entrée
    $ordered = @(@($Buttons | Where-Object { -not $_.C }) + @($Buttons | Where-Object { $_.C }))
    $hasCancel = @($Buttons | Where-Object { $_.C }).Count -gt 0
    foreach ($b in $ordered) {
        $st = $(if ($b.C) { 'PrimaryBtn' } elseif ($b.S -eq 'WarnBtn') { 'WarnBtn' } else { 'ActionBtn' })
        $btn = New-Button $b.T $st; $btn.MinWidth = 96; $btn.Margin = New-Thickness 8 0 0 0
        if ($(if ($hasCancel) { $b.C } else { $b.D })) { $btn.IsDefault = $true }
        if ($b.C) { $btn.IsCancel = $true; $cancelV = $b.V }
        if ($b.K) { $btn.Name = $b.K }
        # Go : action faite sans fermer la fenêtre
        $btn.Tag = @{ V = $b.V; R = $res; W = $dlg; Go = $b.Go }
        $btn.Add_Click({ param($s, $e) if ($s.Tag.Go) { & $s.Tag.Go; return }; $s.Tag.R.V = $s.Tag.V; $s.Tag.W.Close() })
        [void]$bp.Children.Add($btn)
    }
    if ($OnReady) { & $OnReady $dlg $bp }
    $dlg.Add_ContentRendered({
        param($s, $e)
        # champ d'une ligne : texte sélectionné (remplacé à la frappe) ; champ multiligne (hosts, PATH) : curseur à la fin, la
        # 1re touche ne remplace plus tout le texte
        if ($s.Tag -is [Windows.Controls.Control]) { [void]$s.Tag.Focus(); if ($s.Tag -is [Windows.Controls.TextBox]) { if ($s.Tag.AcceptsReturn) { $s.Tag.CaretIndex = $s.Tag.Text.Length } else { $s.Tag.SelectAll() } }; return }
        $bt = $s.FindName('Btns'); if ($bt) { foreach ($c in $bt.Children) { if ($c.IsDefault) { [void]$c.Focus() } } }
    })
    [void]$dlg.ShowDialog()
    $(if ($null -ne $res.V) { $res.V } else { $cancelV })
}
# Message seul (aucune réponse attendue). Demandé pendant un passage du minuteur principal (suite d'une tâche de fond :
# historique, licence, services, mise à jour...) : ouvert juste après le passage (Invoke-OutOfTick). Avant : boucle modale
# dans le passage, minuteur arrêté tant que le message restait ouvert (collectes, tâches, chien de garde : faux blocage)
function Show-Info([string]$Message, [string]$Kind = 'Info') {
    if ($Kind -eq 'Error') { Set-UiErrShown }
    if ($script:InMainTick) { Invoke-OutOfTick { param($a) [void](Show-Dialog $a.M $a.K) } @{ M = $Message; K = $Kind }; return }
    [void](Show-Dialog $Message $Kind)
}
# Confirmation avec liste longue (restauration d'instantané ou d'usine) : Non par défaut
function Confirm-List([string]$Head, [string[]]$Lines, [string]$Foot, [string]$YesText = 'Oui', [string]$YesStyle = 'WarnBtn') {
    (Show-Dialog $Head 'Warn' @(@{ T = 'Non'; V = $false; D = $true; C = $true }, @{ T = $YesText; V = $true; S = $YesStyle }) $Lines $Foot) -eq $true
}

