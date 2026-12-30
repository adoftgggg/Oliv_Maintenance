# ---------- Installation propre de Windows (Maintenance) : clé USB d'installation sans compte Microsoft, sauvegarde de la configuration
# 1. Clé USB d'installation (Show-UsbDialog) avec autounattend.xml à la racine : langue, clavier et fuseau du poste actuel, contrat de
#    licence accepté, écrans du compte Microsoft masqués, compte local créé, exigence réseau levée (BypassNRO), contrôles
#    TPM / démarrage sécurisé / mémoire levés en option (LabConfig). Partitionnement et choix de l'édition restent manuels.
# 2. Configuration : réglages de l'application et applications du catalogue présentes sur ce poste, enregistrés dans un fichier
#    .json ; appliquée sur un autre poste en un clic (réglages modifiés puis applications installées).
function New-InstallCard {
    # 2.0 b10 : bandeau horizontal en bas de la page (icône, titre et description, 3 boutons), boutons repliés dessous si étroit
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('Panel'); $b.Padding = New-Thickness 18 14 18 14; $b.Margin = New-Thickness 0 4 0 0
    $dp = [Windows.Controls.DockPanel]::new(); $b.Child = $dp
    $ic = [Windows.Controls.Border]::new(); $ic.Width = 44; $ic.Height = 44; $ic.CornerRadius = [Windows.CornerRadius]::new(12); $ic.Margin = New-Thickness 0 0 16 0; $ic.VerticalAlignment = 'Center'
    $ic.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentSoftBrush')
    $g = New-Text ([string][char]0xE7F8); $g.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $g.FontSize = 20; $g.HorizontalAlignment = 'Center'; $g.VerticalAlignment = 'Center'
    $g.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'HeadBrush'); $ic.Child = $g
    [Windows.Controls.DockPanel]::SetDock($ic, 'Left'); [void]$dp.Children.Add($ic)
    $wp = [Windows.Controls.WrapPanel]::new(); $wp.VerticalAlignment = 'Center'
    $tx = [Windows.Controls.StackPanel]::new(); $tx.VerticalAlignment = 'Center'; $tx.Margin = New-Thickness 0 0 16 0
    $tt = New-Text 'Installation propre de Windows'; $tt.FontSize = 15; $tt.FontWeight = [Windows.FontWeights]::SemiBold; [void]$tx.Children.Add($tt)
    $d = New-Text 'Clé USB d''installation sans compte Microsoft, et sauvegarde de ta configuration (réglages et applications) pour la remettre sur un autre PC' 'Muted'; $d.TextWrapping = 'Wrap'; $d.Margin = New-Thickness 0 2 0 0
    [void]$tx.Children.Add($d)
    [void]$dp.Children.Add($tx)
    # Windows 10 seulement : passage à Windows 11 sans rien effacer, même sur un PC non compatible
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    if (Test-W11Offer ([Environment]::OSVersion.Version.Build) $(if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }) "$($cv.InstallationType)") {
        $w = New-Button 'Installer Windows 11' 'PrimaryBtn'; $w.Margin = New-Thickness 0 4 8 4; $w.ToolTip = 'Passer ce PC à Windows 11 en gardant fichiers et applications, même s''il n''est pas compatible (TPM, démarrage sécurisé, processeur)'; $w.Add_Click({ Show-W11Dialog }); [void]$wp.Children.Add($w)
    }
    foreach ($x in @(@('Créer une clé USB', { Show-UsbDialog }, 'Télécharge Windows 10 ou 11 chez Microsoft et crée une clé d''installation démarrable, sans compte Microsoft'),
                     @('Sauvegarder ma configuration', { Save-AppConfig }, 'Choisir ce qu''il faut garder : réglages, applications, navigateurs, Wi-Fi, imprimantes, identifiants, dossiers personnels, Oliv_Maintenance'),
                     @('Restaurer', { Restore-AppConfig }, 'Choisir ce qu''il faut remettre d''une sauvegarde : réglages tout de suite, puis fichiers, puis applications'))) {
        $bt = New-Button $x[0]; $bt.Margin = New-Thickness 0 4 8 4; $bt.ToolTip = $x[2]; $bt.Add_Click($x[1]); [void]$wp.Children.Add($bt)
    }
    # boutons à droite du texte quand la place le permet (900 px), sinon dessous ; ordre des enfants : icône, boutons, texte
    $dp.Children.Insert(1, $wp)
    $dp.Add_SizeChanged({ param($s, $e)
        $w = $s.Children[1]; $big = $e.NewSize.Width -ge 900
        [Windows.Controls.DockPanel]::SetDock($w, $(if ($big) { 'Right' } else { 'Bottom' }))
        $w.Margin = $(if ($big) { New-Thickness 0 0 -8 0 } else { New-Thickness 0 8 0 0 })
    })
    [Windows.Controls.DockPanel]::SetDock($wp, 'Bottom'); $wp.Margin = New-Thickness 0 8 0 0
    $Ui.MaintFoot.Children.Add($b) | Out-Null
}

# Clé USB d'installation de Windows (façon Rufus) : ISO téléchargée chez Microsoft ou fichier ISO existant, clé effacée
# puis rendue démarrable (MBR, partition FAT32 active : démarrage UEFI et BIOS), fichiers de l'ISO copiés, install.wim de
# plus de 4 Go découpé en .swm (DISM /Split-Image, format accepté par l'installation de Windows), secteur de démarrage
# BIOS (bootsect /nt60 de l'ISO), fichier de réponses autounattend.xml à la racine (compte local, sans compte Microsoft).
# Lien de téléchargement : script Fido (Pete Batard, auteur de Rufus, GPLv3) téléchargé depuis son dépôt GitHub au
# moment de l'usage et lancé tel quel (-GetUrl) : Microsoft change régulièrement l'accès à ses ISO, Fido suit ces
# changements. Signature Authenticode vérifiée si le script est signé ; signature invalide = refus.
$UsbUI = @{}
function Get-UsbDisk { @(Get-Disk -ErrorAction Stop | Where-Object { "$($_.BusType)" -eq 'USB' -and $_.Size -ge 7GB -and -not $_.IsSystem -and -not $_.IsBoot } | Sort-Object Number) }
# disque USB de plus de 128 Go (revue 1.20.16, X-02) : jamais présélectionné, effacement confirmé deux fois
function Test-UsbLarge([long]$Size) { $Size -gt 128GB }
# ISO choisie sur le disque à effacer
function Test-UsbIsoOnDisk([string]$Iso, [int]$Number) {
    if (-not $Iso) { return $false }
    $l = "$([IO.Path]::GetPathRoot($Iso))".TrimEnd('\').TrimEnd(':')
    if ($l.Length -ne 1) { return $false }
    try { [bool](@(Get-Partition -DiskNumber $Number -ErrorAction Stop | Where-Object { "$($_.DriveLetter)" -eq $l }).Count) } catch { $false }
}
# volumes d'un disque pour la confirmation : « E: « Sauvegarde » 812,4 Go occupés sur 931,5 Go »
function Get-UsbVolumeText([int]$Number) {
    $l = @(try { foreach ($v in @(Get-Partition -DiskNumber $Number -ErrorAction Stop | Get-Volume -ErrorAction SilentlyContinue)) { '{0}  « {1} »  {2:N1} Go occupés sur {3:N1} Go' -f $(if ($v.DriveLetter) { "$($v.DriveLetter):" } else { '(sans lettre)' }), "$($v.FileSystemLabel)", (($v.Size - $v.SizeRemaining) / 1GB), ($v.Size / 1GB) } } catch { Write-Ignored 'Volumes de la clé USB' $_ })
    $(if ($l.Count) { "Contenu actuel :`n" + ($l -join "`n") } else { 'Aucun volume lisible sur ce disque.' })
}
function Show-UsbDialog {
    if ($BgJobs.ContainsKey('Usb')) { if ($UsbUI.Win) { $UsbUI.Win.Activate() }; return }
    $x = [xml]@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clé USB d'installation de Windows" Width="680" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        ShowInTaskbar="False" Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="24,20,24,18">
    <!-- 2.0 b14 : en-tête à pastille, formulaire en 3 étapes numérotées, version en boutons segmentés, avertissement en bandeau -->
    <DockPanel Margin="0,0,0,12">
      <Border DockPanel.Dock="Left" Width="44" Height="44" CornerRadius="12" Background="{DynamicResource AccentSoftBrush}" Margin="0,0,14,0" VerticalAlignment="Top">
        <TextBlock Text="&#xE88E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" Foreground="{DynamicResource HeadBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Border>
      <StackPanel>
        <TextBlock Text="Clé USB d'installation de Windows" FontSize="18" FontWeight="SemiBold"/>
        <TextBlock Foreground="{DynamicResource MutedBrush}" Margin="0,2,0,0" TextWrapping="Wrap"
                   Text="Image officielle de Microsoft, clé démarrable en UEFI et BIOS, installation avec un compte local (sans compte Microsoft)."/>
      </StackPanel>
    </DockPanel>
    <StackPanel x:Name="Form">
      <Border Style="{DynamicResource Panel}" Padding="16,10,16,12" Margin="0,0,0,10">
        <StackPanel>
          <TextBlock FontWeight="SemiBold" Margin="0,0,0,10"><Run Foreground="{DynamicResource HeadBrush}" Text="1"/>  Windows à installer</TextBlock>
          <ComboBox x:Name="Ver" Visibility="Collapsed"/>
          <Border Style="{DynamicResource SegBox}" HorizontalAlignment="Left" Margin="0,0,0,10"><StackPanel x:Name="VerSeg" Orientation="Horizontal"/></Border>
          <RadioButton x:Name="SrcDl" GroupName="src" IsChecked="True" Margin="0,2,0,6" Foreground="{DynamicResource FgBrush}"><TextBlock TextWrapping="Wrap" Text="Télécharger chez Microsoft (dernière version, langue de ce PC, 6 Go environ)"/></RadioButton>
          <DockPanel>
            <Button x:Name="IsoBrowse" DockPanel.Dock="Right" Content="Parcourir..." Style="{DynamicResource ActionBtn}" MinWidth="96" Margin="8,0,0,0"/>
            <RadioButton x:Name="SrcIso" GroupName="src" VerticalAlignment="Center" Foreground="{DynamicResource FgBrush}"><TextBlock x:Name="IsoTxt" TextWrapping="Wrap" MaxWidth="300" Text="Fichier ISO déjà téléchargé"/></RadioButton>
          </DockPanel>
          <CheckBox x:Name="Bypass" Margin="0,10,0,0"><TextBlock TextWrapping="Wrap" MaxWidth="560" Text="Autoriser l'installation sur un PC non compatible Windows 11 (TPM 2.0, démarrage sécurisé, mémoire)"/></CheckBox>
        </StackPanel>
      </Border>
      <Border Style="{DynamicResource Panel}" Padding="16,10,16,12" Margin="0,0,0,10">
        <StackPanel>
          <TextBlock FontWeight="SemiBold" Margin="0,0,0,10"><Run Foreground="{DynamicResource HeadBrush}" Text="2"/>  Clé USB (8 Go ou plus)</TextBlock>
          <DockPanel>
            <Button x:Name="UsbRefresh" DockPanel.Dock="Right" Content="&#xE72C;" Style="{DynamicResource IconBtn}" Width="32" Margin="6,0,0,0" ToolTip="Relire les clés USB"/>
            <ComboBox x:Name="Usb" VerticalContentAlignment="Center"/>
          </DockPanel>
          <Border Background="{DynamicResource WarnBgBrush}" CornerRadius="8" Padding="10,7" Margin="0,10,0,0">
            <DockPanel>
              <TextBlock DockPanel.Dock="Left" Text="&#xE7BA;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" Foreground="{DynamicResource WarnFgBrush}" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBlock x:Name="Warn" TextWrapping="Wrap" Text="Tout le contenu de la clé USB choisie sera effacé."/>
            </DockPanel>
          </Border>
        </StackPanel>
      </Border>
      <Border Style="{DynamicResource Panel}" Padding="16,10,16,12">
        <StackPanel>
          <TextBlock FontWeight="SemiBold" Margin="0,0,0,10"><Run Foreground="{DynamicResource HeadBrush}" Text="3"/>  Après l'installation</TextBlock>
          <!-- compte et mot de passe côte à côte (avant : l'un sous l'autre, fenêtre plus haute que l'écran en 1366 x 768) -->
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Text="Compte local" Foreground="{DynamicResource MutedBrush}" Margin="0,0,0,4"/>
            <TextBox x:Name="User" Grid.Row="1" VerticalAlignment="Top" Padding="6,5" Background="{DynamicResource PanelBrush}" Foreground="{DynamicResource FgBrush}" BorderBrush="{DynamicResource LineBrush}" CaretBrush="{DynamicResource FgBrush}"/>
            <TextBlock Grid.Column="2" Text="Mot de passe (facultatif)" Foreground="{DynamicResource MutedBrush}" Margin="0,0,0,4"/>
            <StackPanel Grid.Row="1" Grid.Column="2">
              <PasswordBox x:Name="Pass" Padding="6,5" Background="{DynamicResource PanelBrush}" Foreground="{DynamicResource FgBrush}" BorderBrush="{DynamicResource LineBrush}" CaretBrush="{DynamicResource FgBrush}"/>
              <TextBlock Text="Écrit en clair sur la clé : à changer ensuite." Foreground="{DynamicResource MutedBrush}" FontSize="12" TextWrapping="Wrap" Margin="0,3,0,0"/>
            </StackPanel>
          </Grid>
          <DockPanel Margin="0,12,0,0">
            <Button x:Name="DeployBtn" DockPanel.Dock="Right" Content="Choisir..." Style="{DynamicResource ActionBtn}" MinWidth="96" Margin="8,0,0,0" VerticalAlignment="Top"/>
        <CheckBox x:Name="DeployOn"><StackPanel><TextBlock TextWrapping="Wrap" MaxWidth="440" Text="Remettre ma configuration (réglages, applications, fichiers...)"/><TextBlock x:Name="DeployTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" TextWrapping="Wrap" MaxWidth="440" Text="Sauvegarde de ce PC copiée sur la clé avec Oliv_Maintenance, restauration proposée à la 1re ouverture de session"/></StackPanel></CheckBox>
          </DockPanel>
        </StackPanel>
      </Border>
      <TextBlock x:Name="Err" Foreground="{DynamicResource ErrFgBrush}" TextWrapping="Wrap" Visibility="Collapsed" Margin="0,10,0,0"/>
    </StackPanel>
    <StackPanel x:Name="Run" Visibility="Collapsed">
      <TextBlock x:Name="Phase" FontSize="14" FontWeight="SemiBold" TextWrapping="Wrap"/>
      <ProgressBar x:Name="Bar" Height="10" Margin="0,10,0,6" Minimum="0" Maximum="100"/>
      <TextBlock x:Name="Detail" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap"/>
    </StackPanel>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="Ok" Content="Créer la clé" Style="{DynamicResource PrimaryBtn}" Margin="0,0,8,0" MinWidth="140" IsDefault="True"/>
      <Button x:Name="Cancel" Content="Annuler" Style="{DynamicResource ActionBtn}" Margin="0" MinWidth="110"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $dlg.Resources.MergedDictionaries.Add($Window.Resources); $dlg.Owner = $Window
    if ($AppIcon) { $dlg.Icon = $AppIcon }
    Set-DialogLook $dlg 680 0
    foreach ($n in 'Form', 'Run', 'Ver', 'SrcDl', 'SrcIso', 'IsoTxt', 'IsoBrowse', 'Usb', 'UsbRefresh', 'User', 'Pass', 'Bypass', 'DeployOn', 'DeployBtn', 'DeployTxt', 'Err', 'Phase', 'Bar', 'Detail', 'Ok', 'Cancel') { $UsbUI[$n] = $dlg.FindName($n) }
    Register-IdleBar $UsbUI.Bar
    $UsbUI.Win = $dlg; $UsbUI.Iso = $null; $UsbUI.Deploy = $null
    $UsbUI.Bypass.Style = $Window.FindResource('TaskCheck'); $UsbUI.DeployOn.Style = $Window.FindResource('TaskCheck')
    # boutons radio au style de l'application (avant : aspect Windows d'origine, blanc en thème sombre)
    $UsbUI.SrcDl.Style = $Window.FindResource('TaskRadio'); $UsbUI.SrcIso.Style = $Window.FindResource('TaskRadio')
    $UsbUI.DeployBtn.Add_Click({ Show-CfgDeployChoice })
    $UsbUI.DeployOn.Add_Click({ if ($UsbUI.DeployOn.IsChecked -and -not $UsbUI.Deploy) { $UsbUI.DeployOn.IsChecked = $false; Show-CfgDeployChoice } })
    foreach ($v in 'Windows 11', 'Windows 10') { [void]$UsbUI.Ver.Items.Add($v) }; $UsbUI.Ver.SelectedIndex = 0
    # choix visible en boutons segmentés, liste masquée gardée comme valeur (lue par Start-UsbCreation)
    $UsbUI.VerBtns = @()
    foreach ($i in 0, 1) {
        $sb = [Windows.Controls.Button]::new(); $sb.Style = $Window.FindResource('SegBtn'); $sb.Content = $UsbUI.Ver.Items[$i]; $sb.DataContext = $i; $sb.Tag = $(if ($i -eq 0) { 'on' } else { '' })
        $sb.Add_Click({ param($s, $e) $UsbUI.Ver.SelectedIndex = [int]$s.DataContext; foreach ($o in $UsbUI.VerBtns) { $o.Tag = $(if ([int]$o.DataContext -eq [int]$s.DataContext) { 'on' } else { '' }) } })
        [void]$dlg.FindName('VerSeg').Children.Add($sb); $UsbUI.VerBtns += $sb
    }
    $UsbUI.Ver.Add_SelectionChanged({ $UsbUI.Bypass.Visibility = $(if ($UsbUI.Ver.SelectedIndex -eq 0) { 'Visible' } else { 'Collapsed' }) })
    $UsbUI.User.Text = ($env:USERNAME -replace '[^\w.-]', '')
    $UsbUI.IsoBrowse.Add_Click({
        $o = [Microsoft.Win32.OpenFileDialog]::new(); $o.Title = 'Image ISO de Windows'; $o.Filter = 'Image disque (*.iso)|*.iso'; $o.InitialDirectory = (Join-Path $UserProfilePath 'Downloads')
        if ($o.ShowDialog($UsbUI.Win)) { $UsbUI.Iso = $o.FileName; $UsbUI.IsoTxt.Text = [IO.Path]::GetFileName($o.FileName); $UsbUI.SrcIso.IsChecked = $true }
    })
    $fill = {
        $UsbUI.Usb.Items.Clear()
        try { foreach ($d in (Get-UsbDisk)) { $it = [Windows.Controls.ComboBoxItem]::new(); $it.Content = '{0}  ·  {1:N1} Go  (disque {2})' -f "$($d.FriendlyName)".Trim(), ($d.Size / 1GB), $d.Number; $it.Tag = [int]$d.Number; $it.DataContext = [long]$d.Size; [void]$UsbUI.Usb.Items.Add($it) } } catch { Write-Ignored 'Clés USB' $_ }
        # présélection seulement d'une clé unique de 128 Go au plus (revue 1.20.16, X-02 : un disque de sauvegarde USB branché
        # avec la clé était présélectionné, effacé sur un clic trop rapide)
        if ($UsbUI.Usb.Items.Count) { $UsbUI.Usb.SelectedIndex = $(if ($UsbUI.Usb.Items.Count -eq 1 -and -not (Test-UsbLarge ([long]$UsbUI.Usb.Items[0].DataContext))) { 0 } else { -1 }) } else { $it = [Windows.Controls.ComboBoxItem]::new(); $it.Content = 'Aucune clé USB de 8 Go ou plus branchée : la brancher puis relire'; $it.IsEnabled = $false; [void]$UsbUI.Usb.Items.Add($it); $UsbUI.Usb.SelectedIndex = 0 }
    }
    $UsbUI.Fill = $fill; & $fill
    $UsbUI.UsbRefresh.Add_Click({ & $UsbUI.Fill })
    $UsbUI.Cancel.Add_Click({
        if ($BgJobs.ContainsKey('Usb')) { $Sync.UsbCancel = $true; $UsbUI.Cancel.IsEnabled = $false; $UsbUI.Detail.Text = 'Arrêt demandé...'; return }
        $UsbUI.Win.Close()
    })
    # fermeture refusée pendant la création : la raison est donnée (avant : croix et Alt+F4 sans aucune réponse)
    $dlg.Add_Closing({ param($s, $e) if ($BgJobs.ContainsKey('Usb')) { $e.Cancel = $true; Show-Toast 'Création de la clé en cours : bouton Interrompre pour l''arrêter' $false } })
    $dlg.Add_Closed({ $UsbUI.Win = $null; if ($UsbUI.Timer) { $UsbUI.Timer.Stop() } })
    $UsbUI.Ok.Add_Click({ Start-UsbCreation })
    [void]$dlg.ShowDialog()
}
function Start-UsbCreation {
    $u = "$($UsbUI.User.Text)".Trim(); $err = $null
    $sel = $UsbUI.Usb.SelectedItem
    if (-not $sel -or $null -eq $sel.Tag) { $err = 'Brancher une clé USB de 8 Go ou plus, puis bouton Relire.' }
    elseif ($UsbUI.SrcIso.IsChecked -and -not $UsbUI.Iso) { $err = 'Choisir le fichier ISO (Parcourir...).' }
    elseif ($u -notmatch '^[\w][\w .-]{0,19}$' -or $u -match '(?i)^(administrateur|administrator|invité|guest|system)$') { $err = 'Nom de compte invalide : 20 caractères au plus, lettres, chiffres, espace, point ou tiret, pas un nom réservé de Windows.' }
    # ISO source sur le disque à effacer : refus (elle serait effacée avant d'être lue)
    if (-not $err -and $UsbUI.SrcIso.IsChecked -and (Test-UsbIsoOnDisk $UsbUI.Iso ([int]$sel.Tag))) { $err = 'Le fichier ISO se trouve sur le disque à effacer : le copier d''abord sur le PC.' }
    if ($err) { $UsbUI.Err.Text = $err; $UsbUI.Err.Visibility = 'Visible'; return }
    # volumes du disque nommés dans la confirmation (lettre, nom, espace occupé) ; disque de plus de 128 Go : 2e confirmation
    $vols = Get-UsbVolumeText ([int]$sel.Tag)
    if ((Test-UsbLarge ([long]$sel.DataContext)) -and (Show-Dialog ("Le disque « {0} » fait plus de 128 Go : c'est rarement une clé USB (disque de sauvegarde, SSD externe ?).`n`n{1}`n`nContinuer quand même ?" -f $sel.Content, $vols) 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Continuer'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
    if ((Show-Dialog ("Effacer entièrement la clé « {0} » et y installer {1} ?`n`n{2}`n`nToutes les données de la clé seront perdues." -f $sel.Content, $UsbUI.Ver.SelectedItem, $vols) 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Effacer et créer'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
    # identité de la clé relevée au clic (le numéro de disque change si une clé est retirée ou un disque USB branché pendant
    # le téléchargement : effacement refusé si le disque n° N n'est plus la même clé)
    $did = try { $g = Get-Disk -Number ([int]$sel.Tag) -ErrorAction Stop; if ("$($g.BusType)" -ne 'USB' -or $g.IsSystem -or $g.IsBoot) { $null } else { @{ U = "$($g.UniqueId)"; S = "$($g.SerialNumber)".Trim(); Z = [long]$g.Size } } } catch { $null }
    if (-not $did) { $UsbUI.Err.Text = 'La clé choisie n''est plus détectée à ce numéro : bouton Relire.'; $UsbUI.Err.Visibility = 'Visible'; return }
    $win11 = $UsbUI.Ver.SelectedIndex -eq 0
    $Sync.UsbCancel = $false
    $Sync.UsbParams = @{ Win = $(if ($win11) { '11' } else { '10' }); Iso = $(if ($UsbUI.SrcIso.IsChecked) { $UsbUI.Iso } else { $null }); Disk = [int]$sel.Tag; DiskId = $did
        Xml = (New-UnattendXml $u $UsbUI.Pass.Password ($win11 -and [bool]$UsbUI.Bypass.IsChecked) ([bool]$UsbUI.DeployOn.IsChecked -and $UsbUI.Deploy)); Dl = (Join-Path $UserProfilePath 'Downloads'); Tools = $AppToolsDir }
    $Sync.Usb = [hashtable]::Synchronized(@{ Phase = 'Préparation'; Pct = -1; Detail = ''; Done = $false; Ok = $false; Msg = ''; Tech = '' })
    $UsbUI.Form.Visibility = 'Collapsed'; $UsbUI.Run.Visibility = 'Visible'; $UsbUI.Ok.Visibility = 'Collapsed'; $UsbUI.Cancel.Content = 'Interrompre'
    Write-UiLog ('Clé USB Windows {0} : création lancée sur « {1} ».' -f $Sync.UsbParams.Win, $sel.Content) 'APP'
    Start-BgJob 'Usb' $UsbScript
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromMilliseconds(400)
    $t.Add_Tick({
        $s = $Sync.Usb; if (-not $s -or -not $UsbUI.Win) { return }
        $UsbUI.Phase.Text = $s.Phase; $UsbUI.Detail.Text = $s.Detail
        $UsbUI.Bar.IsIndeterminate = $s.Pct -lt 0; if ($s.Pct -ge 0) { $UsbUI.Bar.Value = $s.Pct }
    })
    $UsbUI.Timer = $t; $t.Start()
}
$BgJobDone['Usb'] = {
    $s = $Sync.Usb
    if ($UsbUI.Timer) { $UsbUI.Timer.Stop() }
    $ok = $s -and $s.Ok
    if (-not $ok -and $s -and $s.Tech) { Write-FileLog "Clé USB Windows : détail de l'échec : $($s.Tech)" 'ERROR' }
    Write-UiLog $(if ($ok) { "Clé USB Windows prête : $($s.Msg)" } else { "Clé USB Windows : échec - $(if ($s) { $s.Msg } else { 'tâche interrompue' })" }) $(if ($ok) { 'OK' } else { 'ERROR' })
    Add-SessionEvent 'Maintenance' 'Clé USB d''installation de Windows' $(if ($ok) { 'créée' } else { 'échec' }) $(if ($ok) { 'ok' } else { 'error' })
    $dep = $ok -and $UsbUI.DeployOn -and $UsbUI.DeployOn.IsChecked -and $UsbUI.Deploy -and (Start-CfgDeploy "$($s.Root)")
    if ($dep) { $s.Msg += "`n`nDéploiement : sauvegarde de ce PC en cours d'écriture sur la clé (Journal) ; ne pas retirer la clé avant la fin." }
    if ($UsbUI.Win) {
        $UsbUI.Phase.Text = $(if ($ok) { 'Clé prête' } else { 'Échec' }); $UsbUI.Bar.IsIndeterminate = $false; $UsbUI.Bar.Value = $(if ($ok) { 100 } else { 0 })
        $UsbUI.Detail.Text = $(if ($ok) { "$($s.Msg)`n`nDémarrer le PC à installer sur la clé (menu de démarrage : F12, F11, F8 ou Échap selon la marque)." } else { "$(if ($s) { $s.Msg } else { 'tâche interrompue' })" })
        $UsbUI.Cancel.Content = 'Fermer'; $UsbUI.Cancel.IsEnabled = $true
    }
}
# partie commune à la clé USB et au passage à Windows 11 : état, téléchargement et lecture de l'image. L'appelant pose $p
# (Tools), $st (état affiché) et $CancelKey (demande d'arrêt)
$IsoLib = @'
function Set-UsbState([string]$Phase, [double]$Pct, [string]$Detail) { $st.Phase = $Phase; $st.Pct = $Pct; $st.Detail = $Detail }
function Test-UsbCancel { if ($Sync[$CancelKey]) { throw 'interrompu à la demande.' } }
# langues d'interface de l'image (sources\lang.ini, section [Available UI Languages])
function Get-IsoUiLanguage([string]$Root) {
    $li = Join-Path $Root 'sources\lang.ini'; if (-not (Test-Path -LiteralPath $li)) { return @() }
    $sec = $false
    @(foreach ($l in [IO.File]::ReadAllLines($li)) {
        if ($l -match '^\s*\[') { $sec = $l -match '(?i)Available UI Languages'; continue }
        if ($sec -and $l -match '^\s*([A-Za-z]{2,3}-[A-Za-z0-9-]+)\s*=') { $Matches[1] }
    })
}
# langue d'interface du fichier de réponses absente de l'image (ISO anglaise sur un PC français) : remplacée par celle de
# l'image (avant : langue du PC imposée, installation arrêtée sur une erreur de langue). Image sans lang.ini lisible : inchangé
function Set-UnattendUiLanguage([string]$Xml, [string[]]$IsoLangs) {
    $l = @($IsoLangs | Where-Object { $_ }); if (-not $l.Count) { return $Xml }
    $cur = [regex]::Match($Xml, '<UILanguage>([^<]*)</UILanguage>').Groups[1].Value
    if ($cur -and @($l | Where-Object { $_ -ieq $cur }).Count) { return $Xml }
    $Xml -replace '<UILanguage>[^<]*</UILanguage>', ('<UILanguage>{0}</UILanguage>' -f $l[0])
}
# image ISO contrôlée avant tout effacement de la clé : programme d'installation et fichiers de démarrage présents et lisibles,
# aucun fichier refusé par FAT32 (4 Go) hors install.wim (découpé), tout tient sur la clé. $null si tout va bien, sinon le motif
# (avant : clé effacée d'abord, ISO sans rapport avec Windows ou illisible découverte ensuite)
function Get-UsbIsoError([string]$Src, [double]$KeySize) {
    $img = @('install.wim', 'install.esd', 'install.swm' | ForEach-Object { Join-Path $Src "sources\$_" } | Where-Object { [IO.File]::Exists($_) })[0]
    if (-not $img) { return 'ce n''est pas une image d''installation de Windows (sources\install.wim ou install.esd absent).' }
    $bw = Join-Path $Src 'sources\boot.wim'
    if (-not [IO.File]::Exists($bw)) { return 'image sans programme d''installation (sources\boot.wim absent).' }
    $boot = @('bootmgr', 'bootmgr.efi', 'efi\boot\bootx64.efi', 'efi\boot\bootaa64.efi' | Where-Object { [IO.File]::Exists((Join-Path $Src $_)) })
    if (-not $boot.Count) { return 'image sans fichiers de démarrage : la clé ne démarrerait pas.' }
    foreach ($f in $img, $bw) {
        try {
            $fs = [IO.File]::OpenRead($f)
            try { $b = New-Object byte[] 5; $n = $fs.Read($b, 0, 5); if ($n -ne 5 -or [Text.Encoding]::ASCII.GetString($b) -ne 'MSWIM') { return "image abîmée ($([IO.Path]::GetFileName($f)) illisible)." } } finally { $fs.Dispose() }
        } catch { return "image illisible : $($_.Exception.GetBaseException().Message)" }
    }
    $tot = [double]0
    try {
        foreach ($f in [IO.DirectoryInfo]::new($Src).EnumerateFiles('*', 'AllDirectories')) {
            $tot += $f.Length
            if ($f.Length -ge 4GB - 1 -and $f.Name -ine 'install.wim') { return ('{0} ({1:N1} Go) dépasse la limite de 4 Go d''une clé démarrable.' -f $f.Name, ($f.Length / 1GB)) }
        }
    } catch { return "image illisible : $($_.Exception.GetBaseException().Message)" }
    # place utile : partition FAT32 (32 Go au plus), 100 Mo gardés pour ses tables et le fichier de réponses
    $room = [math]::Min([double]$KeySize, [double]32GB) - 100MB
    if ($tot -gt $room) { return ('image trop grande pour cette clé ({0:N1} Go pour {1:N1} Go utilisables).' -f ($tot / 1GB), ($room / 1GB)) }
    $null
}
function Test-UsbIsoAttached([string]$Path) { try { [bool](Get-DiskImage -ImagePath $Path -ErrorAction Stop).Attached } catch { $false } }
# image ISO de Windows téléchargée chez Microsoft dans $Dir ; rend son chemin
# langue de Windows (fr-FR) -> nom attendu par Fido ; vide : Fido choisit d'après la langue d'affichage
function Get-FidoLanguage([string]$Culture) {
    $x = @{ 'en-GB' = 'English International'; 'fr-CA' = 'French Canadian'; 'es-MX' = 'Spanish (Mexico)'; 'pt-BR' = 'Brazilian Portuguese'; 'zh-CN' = 'Chinese (Simplified)'; 'zh-TW' = 'Chinese (Traditional)'; 'nb-NO' = 'Norwegian'; 'sr-Latn-RS' = 'Serbian Latin' }
    if (-not $Culture) { return '' }; if ($x[$Culture]) { return $x[$Culture] }
    try { ([Globalization.CultureInfo]::GetCultureInfo($Culture).EnglishName -split ' \(')[0] } catch { '' }
}
function Get-WinIso([string]$Win, [string]$Dir, [string]$Lang) {
    # 1. lien officiel : Fido (dépôt GitHub de Pete Batard), signature Akeo Consulting exigée
    Set-UsbState 'Recherche du lien de téléchargement chez Microsoft' -1 'Script Fido (github.com/pbatard/Fido)'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # script exécuté en administrateur depuis ce dossier : refusé si ses droits ne sont pas sûrs (remplaçable entre le
    # contrôle de signature et l'exécution)
    if (-not $Sync.AppDirSafe) { throw "dossier de l'application ($env:ProgramData\Oliv_Maintenance) non sécurisé : script Fido non exécuté (fournir une image ISO)." }
    [void][IO.Directory]::CreateDirectory($p.Tools)
    $fido = Join-Path $p.Tools 'Fido.ps1'
    (New-Object Net.WebClient).DownloadFile('https://raw.githubusercontent.com/pbatard/Fido/master/Fido.ps1', $fido)
    $sig = Get-AuthenticodeSignature -FilePath $fido
    # script exécuté en administrateur : signature Authenticode valide d'Akeo Consulting (éditeur de Fido et Rufus) exigée ;
    # avant, un script non signé était aussi accepté (dépôt compromis = code exécuté en administrateur)
    if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch '(?i)O=Akeo Consulting') { throw "signature du script Fido absente ou d'un autre éditeur ($($sig.Status), $($sig.SignerCertificate.Subject)) : script refusé." }
    $out = & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $fido -Win $Win -Rel Latest -Ed Pro -Arch x64 @($(if ($Lang) { '-Lang', $Lang })) -GetUrl 2>&1 | Out-String
    $url = @([regex]::Matches($out, 'https://\S+\.iso\S*') | ForEach-Object { $_.Value })[0]
    if ($url -and ([uri]$url).Host -notmatch '(?i)(^|\.)microsoft\.com$') { throw "lien hors des serveurs Microsoft refusé : $(([uri]$url).Host)" }
    # réponse brute de Fido : fichier journal seulement (avant : collée dans le message du Journal et de la fenêtre)
    if (-not $url) { $st.Tech = 'réponse de Fido : ' + ($out.Trim() -replace '\s+', ' '); throw 'Microsoft n''a pas donné de lien (blocage possible : VPN, réseau d''entreprise, trop de demandes).' }
    Test-UsbCancel
    # 2. téléchargement de l'ISO dans Téléchargements (réutilisable), avancement réel
    $name = ([uri]$url).Segments[-1]; if ($name -notlike '*.iso') { $name = "Windows$Win.iso" }
    $iso = Join-Path $Dir $name
    # ISO du même nom ouverte (montée) dans l'Explorateur : impossible à remplacer ; dit avant le téléchargement (avant : échec
    # après plusieurs Go, fichier .part laissé dans Téléchargements)
    if ((Test-Path -LiteralPath $iso) -and (Test-UsbIsoAttached $iso)) { throw ("{0} est ouverte dans l'Explorateur (image montée) : l'éjecter (clic droit sur le lecteur > Éjecter), puis relancer." -f $name) }
    $req = [Net.HttpWebRequest]::Create($url); $req.Timeout = 30000; $req.ReadWriteTimeout = 60000
    $resp = $req.GetResponse(); $tot = [double]$resp.ContentLength
    $in = $resp.GetResponseStream(); $fs = [IO.File]::Create($iso + '.part'); $buf = [byte[]]::new(1MB); $done = [double]0; $t0 = [DateTime]::Now; $tl = $t0
    # téléchargement interrompu, en erreur ou incomplet : fichier .part (jusqu'à 6 Go) supprimé de Téléchargements
    $dlOk = $false
    try {
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $fs.Write($buf, 0, $n); $done += $n
            if (([DateTime]::Now - $tl).TotalMilliseconds -ge 500) {
                $tl = [DateTime]::Now; Test-UsbCancel
                $sp = $done / [math]::Max([double]1, ([DateTime]::Now - $t0).TotalSeconds)
                Set-UsbState "Téléchargement de Windows $($Win)" $(if ($tot -gt 0) { 100 * $done / $tot } else { -1 }) ('{0:N2} Go sur {1:N2} Go  ·  {2:N1} Mo/s' -f ($done / 1GB), ($tot / 1GB), ($sp / 1MB))
            }
        }
        $dlOk = -not ($tot -gt 0 -and $done -lt $tot)
    } finally {
        $fs.Dispose(); $in.Dispose(); $resp.Dispose()
        if (-not $dlOk) { Remove-Item -LiteralPath ($iso + '.part') -Force -ErrorAction SilentlyContinue }
    }
    if (-not $dlOk) { throw 'téléchargement incomplet.' }
    try {
        if (Test-Path -LiteralPath $iso) { Remove-Item -LiteralPath $iso -Force -ErrorAction Stop }
        Rename-Item -LiteralPath ($iso + '.part') -NewName $name -ErrorAction Stop
    } catch {
        # ancienne ISO verrouillée (ouverte par un autre programme) : téléchargement retiré, pas de .part de plusieurs Go laissé
        Remove-Item -LiteralPath ($iso + '.part') -Force -ErrorAction SilentlyContinue
        throw ("{0} déjà présente et ouverte par un autre programme (image montée ?) : la fermer ou l'éjecter, puis relancer ({1})." -f $name, $_.Exception.Message)
    }
    $iso
}
# lettre attribuée parfois avec un léger retard après le montage : relue 10 s au plus
function Get-IsoLetter([string]$Iso) {
    $letter = ''
    for ($k = 0; $k -lt 20 -and -not $letter; $k++) { $letter = "$((Get-DiskImage -ImagePath $Iso | Get-Volume -ErrorAction SilentlyContinue).DriveLetter)" -replace '[^A-Za-z]', ''; if (-not $letter) { Start-Sleep -Milliseconds 500 } }
    $letter
}
'@
$UsbScript = $IsoLib + "`n" + @'
$p = $Sync.UsbParams; $st = $Sync.Usb
$CancelKey = 'UsbCancel'; $own = $false; $erased = $false; $iso = $null
try {
    $iso = $(if ($p.Iso) { $p.Iso } else { Get-WinIso $p.Win $p.Dl })
    Test-UsbCancel
    # 3. image ISO contrôlée AVANT l'effacement : lisible, hors de la clé, montée, complète et de taille compatible. Image déjà
    # montée par l'utilisateur (ouverte dans l'Explorateur) : sa lettre est reprise et elle reste montée ; sinon démontée à la fin
    Set-UsbState 'Vérification de l''image ISO' -1 ([IO.Path]::GetFileName($iso))
    try { $fs = [IO.File]::Open($iso, 'Open', 'Read', 'ReadWrite'); try { if ($fs.Length -lt 100MB) { throw 'fichier incomplet' } } finally { $fs.Dispose() } } catch { throw "image ISO illisible : $($_.Exception.GetBaseException().Message)" }
    $isoL = "$([IO.Path]::GetPathRoot($iso))".TrimEnd('\').TrimEnd(':')
    if ($isoL.Length -eq 1 -and @(Get-Partition -DiskNumber $p.Disk -ErrorAction SilentlyContinue | Where-Object { "$($_.DriveLetter)" -eq $isoL }).Count) { throw 'l''image ISO se trouve sur la clé à effacer : la copier d''abord sur le PC.' }
    if (-not (Test-UsbIsoAttached $iso)) { $own = $true; [void](Mount-DiskImage -ImagePath $iso -PassThru -ErrorAction Stop) }
    $letter = Get-IsoLetter $iso
    if (-not $letter) { throw 'image ISO montée sans lettre de lecteur : copie impossible.' }
    $src = "${letter}:\"
    $bad = Get-UsbIsoError $src ([double]$p.DiskId.Z); if ($bad) { throw $bad }
    Test-UsbCancel
    # 4. clé : effacée, MBR, partition FAT32 active (32 Go au plus : limite du formatage FAT32 de Windows)
    Set-UsbState 'Préparation de la clé USB' -1 'Effacement et formatage (FAT32)'
    $d = Get-Disk -Number $p.Disk -ErrorAction Stop
    if ("$($d.BusType)" -ne 'USB') { throw 'le disque choisi n''est plus une clé USB : arrêt.' }
    if ($d.IsSystem -or $d.IsBoot -or "$($d.UniqueId)" -ne $p.DiskId.U -or "$($d.SerialNumber)".Trim() -ne $p.DiskId.S -or [long]$d.Size -ne $p.DiskId.Z) { throw ('le disque n° {0} n''est plus la clé choisie (clé retirée ou autre disque USB branché) : rien n''a été effacé, relancer après avoir rebranché la clé.' -f $p.Disk) }
    if ($d.IsReadOnly) { Set-Disk -Number $p.Disk -IsReadOnly $false }
    # clé déjà en GPT (préparée par un autre outil) : Clear-Disk / Initialize-Disk échouaient sans bruit, la clé restait en
    # GPT et New-Partition -IsActive était refusé (« MbrType and IsActive cannot be used on a GPT disk »). Tout par diskpart :
    # effacement, conversion MBR, partition principale active (32 Go au plus : limite FAT32 de Windows), formatage FAT32 rapide,
    # lettre ; style de partition et lettre contrôlés ensuite (variable $pst : $st est l'état partagé avec l'interface)
    $mb = [math]::Floor(([math]::Min([double]$d.Size, [double]32GB) - 8MB) / 1MB)
    # commandes passées à diskpart par son entrée standard, sans aucun fichier (avant : script dans un dossier, réécrit par un
    # programme sans élévation si les droits du dossier n'étaient pas sûrs : select disk 0 + clean)
    $dpIn = "select disk {0}`r`nattributes disk clear readonly noerr`r`nclean`r`nconvert mbr`r`ncreate partition primary size={1}`r`nactive`r`nformat fs=fat32 quick label=WIN{2}`r`nassign`r`nrescan`r`nexit`r`n" -f $p.Disk, $mb, $p.Win
    Set-UsbState 'Préparation de la clé USB' -1 'diskpart : effacement, MBR, partition FAT32 active'
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; $erased = $true
    try { $dpo = $dpIn | & "$env:windir\System32\diskpart.exe" 2>&1; $dpc = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    $dpTxt = ((@($dpo) | ForEach-Object { "$_".Trim() } | Where-Object { $_ } | Select-Object -Last 4) -join ' ')
    Start-Sleep -Seconds 3
    $pst = "$((Get-Disk -Number $p.Disk -ErrorAction Stop).PartitionStyle)"
    if ($pst -ne 'MBR') { throw ('conversion de la clé en MBR impossible (style actuel : {0}, diskpart code {1}) : {2}' -f $pst, $dpc, $dpTxt) }
    $part = @(Get-Partition -DiskNumber $p.Disk -ErrorAction Stop | Where-Object { $_.Size -gt 1GB } | Sort-Object Size -Descending)[0]
    if (-not $part) { throw "partition non créée sur la clé (diskpart code $dpc) : $dpTxt" }
    if (-not $part.DriveLetter -or "$($part.DriveLetter)" -eq [char]0) { Add-PartitionAccessPath -DiskNumber $p.Disk -PartitionNumber $part.PartitionNumber -AssignDriveLetter -ErrorAction Stop; Start-Sleep -Seconds 2; $part = Get-Partition -DiskNumber $p.Disk -PartitionNumber $part.PartitionNumber }
    $fs = "$((Get-Volume -Partition $part -ErrorAction SilentlyContinue).FileSystem)"
    if ($fs -ne 'FAT32') { throw "formatage FAT32 non effectué (système de fichiers : $(if ($fs) { $fs } else { 'aucun' }), diskpart code $dpc) : $dpTxt" }
    $dst = "$($part.DriveLetter):\"; $st.Root = $dst
    Test-UsbCancel
    # 5. copie des fichiers de l'ISO (install.wim > 4 Go découpé par DISM)
    Set-UsbState 'Copie des fichiers de Windows' 0 'Lecture de l''image ISO'
    $files = @(Get-ChildItem -LiteralPath $src -Recurse -File -Force)
    $wim = @($files | Where-Object { $_.FullName -ieq (Join-Path $src 'sources\install.wim') })[0]
    $split = $wim -and $wim.Length -ge 4GB - 1MB
    $tot = [double]0; foreach ($f in $files) { if (-not ($split -and $f -eq $wim)) { $tot += $f.Length } }
    $done = [double]0; $tc = [DateTime]::Now
    foreach ($f in $files) {
        if ($split -and $f -eq $wim) { continue }
        Test-UsbCancel
        $rel = $f.FullName.Substring($src.Length); $to = Join-Path $dst $rel
        [void][IO.Directory]::CreateDirectory((Split-Path $to))
        $pc = 100 * $done / [math]::Max([double]1, $tot)
        Set-UsbState 'Copie des fichiers de Windows' $pc ('{0:N0} %  ·  {1:N2} Go sur {2:N2} Go  ·  {3}' -f $pc, ($done / 1GB), ($tot / 1GB), $rel)
        # copie par blocs de 4 Mo : avancement mis à jour pendant les gros fichiers (boot.wim, install.wim...), pas seulement entre deux fichiers
        $fin = [IO.File]::OpenRead($f.FullName); $fout = [IO.File]::Create($to)
        try {
            $buf = New-Object byte[] 4194304; $tl = [DateTime]::Now
            while (($n = $fin.Read($buf, 0, $buf.Length)) -gt 0) {
                $fout.Write($buf, 0, $n); $done += $n
                if (([DateTime]::Now - $tl).TotalMilliseconds -ge 400) {
                    $tl = [DateTime]::Now; Test-UsbCancel
                    $pc = 100 * $done / [math]::Max([double]1, $tot); $sp = $done / [math]::Max([double]1, ([DateTime]::Now - $tc).TotalSeconds)
                    Set-UsbState 'Copie des fichiers de Windows' $pc ('{0:N0} %  ·  {1:N2} Go sur {2:N2} Go  ·  {3:N1} Mo/s  ·  {4}' -f $pc, ($done / 1GB), ($tot / 1GB), ($sp / 1MB), $rel)
                }
            }
        } finally { $fout.Dispose(); $fin.Dispose() }
    }
    if ($split) {
        Set-UsbState 'Découpage de l''image Windows (plus de 4 Go)' 0 'DISM /Split-Image : install.wim en morceaux de 3,8 Go'
        $psi = [Diagnostics.ProcessStartInfo]::new("$env:windir\System32\dism.exe", ('/Split-Image /ImageFile:"{0}" /SWMFile:"{1}" /FileSize:3800' -f $wim.FullName, (Join-Path $dst 'sources\install.swm')))
        $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
        $pr = [Diagnostics.Process]::Start($psi)
        # DISM n'écrit son pourcentage qu'avec des retours chariot (aucune ligne lue tant qu'il travaille) : avancement réel =
        # taille des morceaux install*.swm déjà écrits sur la clé rapportée à la taille de install.wim
        $outTask = $pr.StandardOutput.ReadToEndAsync(); $t0 = [DateTime]::Now; $swmDir = Join-Path $dst 'sources'
        while (-not $pr.WaitForExit(500)) {
            $w = [double]0; foreach ($sf in @(Get-ChildItem -LiteralPath $swmDir -Filter 'install*.swm' -File -ErrorAction SilentlyContinue)) { $w += $sf.Length }
            $pc = [math]::Min([double]99, 100 * $w / [math]::Max([double]1, $wim.Length))
            $sp = $w / [math]::Max([double]1, ([DateTime]::Now - $t0).TotalSeconds)
            Set-UsbState 'Découpage de l''image Windows (plus de 4 Go)' $pc ('{0:N0} %  ·  {1:N2} Go sur {2:N2} Go écrits sur la clé  ·  {3:N1} Mo/s  ·  {4:N0} s' -f $pc, ($w / 1GB), ($wim.Length / 1GB), ($sp / 1MB), ([DateTime]::Now - $t0).TotalSeconds)
            if ($Sync.UsbCancel) { try { $pr.Kill() } catch {} ; Test-UsbCancel }
        }
        $pr.WaitForExit(); [void]$outTask.Wait(5000); if ($pr.ExitCode -ne 0) { throw "DISM /Split-Image : code $($pr.ExitCode)." }
    }
    # 6. démarrage BIOS (secteur de démarrage de l'ISO) et fichier de réponses
    Set-UsbState 'Finalisation' 99 'Secteur de démarrage et fichier de réponses'
    # bootsect.exe de l'ISO (ISO modifiable sans élévation avant son montage) : jamais exécuté tel quel ; copié seul dans un
    # sous-dossier du dossier protégé de l'application, signature Microsoft contrôlée sur la copie, puis exécuté depuis la
    # copie. Dossier non protégé ou signature refusée : secteur BIOS non écrit, signalé (la clé démarre en UEFI)
    $bs = Join-Path $src 'boot\bootsect.exe'; $bsNote = ''
    if (Test-Path -LiteralPath $bs) {
        if (-not $Sync.AppDirSafe) { $bsNote = 'dossier de l''application non sécurisé' }
        else {
            $bsd = Join-Path $p.Tools ('bootsect-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($bsd)
            $bsc = Join-Path $bsd 'bootsect.exe'
            try {
                [IO.File]::Copy($bs, $bsc, $true)
                $sig = Get-AuthenticodeSignature -LiteralPath $bsc
                if ("$($sig.Status)" -eq 'Valid' -and "$($sig.SignerCertificate.Subject)" -match 'O=Microsoft Corporation') { $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { & $bsc /nt60 $dst.TrimEnd('\') /mbr 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { $bsNote = "bootsect.exe code $LASTEXITCODE" } } finally { $ErrorActionPreference = $eap } }
                else { $bsNote = "bootsect.exe de l'image sans signature Microsoft valide ($($sig.Status))" }
            } finally { try { [_OlivM.SafeFs]::RemoveTree($bsd) } catch { $null = $_ } }
        }
    }
    $isoLangs = @(); try { $isoLangs = @(Get-IsoUiLanguage $src) } catch { $isoLangs = @() }
    [IO.File]::WriteAllText((Join-Path $dst 'autounattend.xml'), (Set-UnattendUiLanguage $p.Xml $isoLangs), [Text.UTF8Encoding]::new($false))
    $st.Msg = 'Windows {0} sur {1} ({2}).' -f $p.Win, $dst.TrimEnd('\'), [IO.Path]::GetFileName($iso)
    if ($bsNote) { $st.Msg += "`nDémarrage en mode BIOS (ancien) non préparé : $bsNote. La clé démarre en mode UEFI." }
    $st.Ok = $true
} catch {
    $m = "$($_.Exception.Message)".Trim(); if (-not $m -and $_.ErrorDetails) { $m = "$($_.ErrorDetails.Message)".Trim() }
    if (-not $m) { $m = '{0} ({1})' -f $_.Exception.GetType().Name, $_.FullyQualifiedErrorId }
    # message et étape pour l'utilisateur ; ligne et code en cause au fichier journal seulement (Tech, BgJobDone['Usb'])
    $st.Msg = '{0} - étape : {1}{2}' -f $m, $st.Phase, $(if ($erased) { '' } else { '. La clé n''a pas été modifiée.' })
    if ($_.InvocationInfo) { $st.Tech = (@($st.Tech, ('ligne {0} : {1}' -f $_.InvocationInfo.ScriptLineNumber, "$($_.InvocationInfo.Line)".Trim())) | Where-Object { $_ }) -join ' ; ' }
}
finally {
    # montée ici : démontée dans tous les cas (échec, interruption, montage resté sans lettre)
    if ($own) { try { if (Test-UsbIsoAttached $iso) { Dismount-DiskImage -ImagePath $iso -ErrorAction Stop | Out-Null } } catch { $st.Tech = (@($st.Tech, "image ISO non démontée : $($_.Exception.Message)") | Where-Object { $_ }) -join ' ; ' } }
    $st.Done = $true
}
'@
# Fichier de réponses : passes windowsPE (langue, contrat, contrôles levés en option), specialize (BypassNRO), oobeSystem
# (langue, écrans de compte en ligne masqués, compte local administrateur, fuseau horaire). Architecture amd64.
function New-UnattendXml([string]$User, [string]$Pass, [bool]$Bypass, [bool]$Deploy) {
    $e = { param($t) [Security.SecurityElement]::Escape("$t") }
    $lang = [Globalization.CultureInfo]::CurrentCulture.Name; if (-not $lang) { $lang = 'fr-FR' }
    $ui = [Globalization.CultureInfo]::CurrentUICulture.Name; if (-not $ui) { $ui = $lang }
    $kb = '040c:0000040c'
    try { $t = @((Get-WinUserLanguageList)[0].InputMethodTips)[0]; if ($t -match '^[0-9A-Fa-f]{4}:[0-9A-Fa-f]{8}$') { $kb = $t.ToLower() } } catch { Write-Ignored 'Clavier pour autounattend.xml' $_ }
    $tz = [TimeZoneInfo]::Local.Id
    $cmp = 'processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"'
    $intl = "<InputLocale>$kb</InputLocale><SystemLocale>$lang</SystemLocale><UILanguage>$ui</UILanguage><UserLocale>$lang</UserLocale>"
    $lab = ''
    if ($Bypass) {
        $i = 0
        $cmds = @('BypassTPMCheck', 'BypassSecureBootCheck', 'BypassRAMCheck') | ForEach-Object { $i++; "<RunSynchronousCommand wcm:action=`"add`"><Order>$i</Order><Path>reg add HKLM\SYSTEM\Setup\LabConfig /v $_ /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand>" }
        $lab = '<RunSynchronous>' + ($cmds -join '') + '</RunSynchronous>'
    }
    @"
<?xml version="1.0" encoding="utf-8"?>
<!-- Généré par Oliv_Maintenance $AppVersion le $(Get-Date -Format 'dd/MM/yyyy HH:mm') : installation sans compte Microsoft -->
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-International-Core-WinPE" $cmp>
      <SetupUILanguage><UILanguage>$ui</UILanguage></SetupUILanguage>
      $intl
    </component>
    <component name="Microsoft-Windows-Setup" $cmp>
      $lab
      <UserData><AcceptEula>true</AcceptEula></UserData>
    </component>
  </settings>
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" $cmp>
      <RunSynchronous><RunSynchronousCommand wcm:action="add"><Order>1</Order><Path>reg add HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE /v BypassNRO /t REG_DWORD /d 1 /f</Path></RunSynchronousCommand></RunSynchronous>
    </component>
  </settings>
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-International-Core" $cmp>
      $intl
    </component>
    <component name="Microsoft-Windows-Shell-Setup" $cmp>
      <OOBE>
        <HideEULAPage>true</HideEULAPage>
        <HideOEMRegistrationScreen>true</HideOEMRegistrationScreen>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideWirelessSetupInOOBE>false</HideWirelessSetupInOOBE>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
      <UserAccounts>
        <LocalAccounts>
          <LocalAccount wcm:action="add">
            <Name>$(& $e $User)</Name>
            <DisplayName>$(& $e $User)</DisplayName>
            <Group>Administrators</Group>
            <Password><Value>$(& $e $Pass)</Value><PlainText>true</PlainText></Password>
          </LocalAccount>
        </LocalAccounts>
      </UserAccounts>
      <TimeZone>$(& $e $tz)</TimeZone>$(if ($Deploy) { '
      <FirstLogonCommands>
        <SynchronousCommand wcm:action="add"><Order>1</Order><Description>Oliv_Maintenance</Description><CommandLine>cmd /c if exist "%SystemDrive%\Oliv_Deploiement\Oliv_Maintenance.exe" start "" "%SystemDrive%\Oliv_Deploiement\Oliv_Maintenance.exe"</CommandLine></SynchronousCommand>
      </FirstLogonCommands>' })
    </component>
  </settings>
</unattend>
"@
}

# ---- configuration sauvegardée : même exportation et même importation que Paramètres (81-parametres.ps1), un seul format

# ---------- Ports ouverts et connexions (onglet Sécurité) : écoutes TCP accessibles depuis le réseau (hors boucle locale)
# avec le programme qui écoute ; ports connus de Windows nommés et en gris, les autres en orange (à vérifier).
$KnownPorts = @{ 135 = 'appel de procédure à distance (RPC)'; 139 = 'NetBIOS'; 445 = 'partage de fichiers (SMB)'; 3389 = 'Bureau à distance'; 5040 = 'appareils connectés (CDP)'
    5357 = 'découverte d''appareils (WSD)'; 7680 = 'partage des mises à jour (Optimisation de distribution)'; 5985 = 'gestion à distance (WinRM)'; 2869 = 'UPnP'; 1900 = 'UPnP'
    49664 = 'service système Windows (RPC)'; 49665 = 'service système Windows (RPC)'; 49666 = 'service système Windows (RPC)'; 49667 = 'service système Windows (RPC)'; 49668 = 'service système Windows (RPC)'; 49669 = 'service système Windows (RPC)'; 49670 = 'service système Windows (RPC)' }
# section de la carte Réseau de l'accueil : intertitre, ports, liens Actualiser / Connexions actives
# carte Réseau de l'accueil : un seul bouton, ports ouverts et connexions actives dans une fenêtre
function New-NetPortSection($Body) {
    $hd = [Windows.Controls.DockPanel]::new(); $hd.Margin = New-Thickness 46 10 18 2
    $bt = New-Button 'Ports et connexions'; $bt.MinWidth = 140; $bt.HorizontalAlignment = 'Left'
    $bt.ToolTip = 'Ports ouverts sur le réseau (programmes joignables depuis d''autres postes) et connexions actives'
    $bt.Add_Click({ param($s, $e) Start-NetConnRead $s })
    [void]$hd.Children.Add($bt); [void]$Body.Children.Add($hd)
}
# noms des processus relus une fois par affichage (lecture en arrière-plan) : avant, un Get-Process par port et par
# connexion, fenêtre figée une à quelques secondes avec beaucoup de connexions
$ProcNames = @{}
function Get-ProcName([int]$ProcId) {
    if ($ProcId -eq 4) { return 'System' }
    $(if ($ProcNames.ContainsKey($ProcId)) { $ProcNames[$ProcId] } else { "processus $ProcId" })
}
# connexions TCP (une seule requête Get-NetTCPConnection, écoutes et connexions établies triées ensuite) et noms des
# processus lus en arrière-plan : module NetTCPIP et requête CIM, une à plusieurs secondes au premier appel. Bouton grisé
# « Lecture... » pendant la lecture, fenêtre ouverte à l'arrivée. Avant : deux requêtes sur le fil d'interface.
$NetConnScript = @'
$r = @{ Listen = [Collections.Generic.List[object]]::new(); Est = [Collections.Generic.List[object]]::new(); Names = @{}; Error = $null }
try {
    foreach ($c in @(Get-NetTCPConnection -ErrorAction Stop)) {
        $st = "$($c.State)"
        if ($st -eq 'Listen') { $r.Listen.Add([pscustomobject]@{ LocalAddress = "$($c.LocalAddress)"; LocalPort = [int]$c.LocalPort; OwningProcess = [int]$c.OwningProcess }) }
        elseif ($st -eq 'Established') { $r.Est.Add([pscustomobject]@{ RemoteAddress = "$($c.RemoteAddress)"; RemotePort = [int]$c.RemotePort; OwningProcess = [int]$c.OwningProcess }) }
    }
    foreach ($p in [Diagnostics.Process]::GetProcesses()) { try { $r.Names[$p.Id] = $p.ProcessName } finally { $p.Dispose() } }
} catch { $r.Error = $_.Exception.Message }
$Sync.NetConn = $r
'@
function Start-NetConnRead($Btn) {
    if ($BgJobs.ContainsKey('NetConn')) { return }
    $Sync.NetConn = $null
    $Btn.IsEnabled = $false; $Btn.Tag = $Btn.Content; $Btn.Content = 'Lecture...'
    $NetConnUI.Btn = $Btn
    $BgJobDone['NetConn'] = {
        $b = $NetConnUI.Btn; $NetConnUI.Btn = $null
        if ($b) { $b.IsEnabled = $true; if ($b.Tag) { $b.Content = $b.Tag } }
        Invoke-OutOfTick { param($a) Show-NetConnection $a.R } @{ R = $Sync.NetConn }
    }
    Start-BgJob 'NetConn' $NetConnScript
}
$NetConnUI = @{ Btn = $null }
# ports en écoute (hors boucle locale) : lignes « Port 445 : System · partage de fichiers (SMB) », non standard signalés
function Get-NetPortLine($Listen) {
    $ls = @($Listen | Where-Object { $_ -and $_.LocalAddress -notin '127.0.0.1', '::1' -and $_.LocalAddress -notlike '127.*' })
    $byPort = $ls | Group-Object LocalPort | Sort-Object { [int]$_.Name }
    $sys = @($byPort | Where-Object { [int]$_.Name -ge 49664 -and [int]$_.Name -le 49680 -and (Get-ProcName $_.Group[0].OwningProcess) -in 'lsass', 'wininit', 'services', 'svchost', 'spoolsv' })
    $out = @(foreach ($g in $byPort) {
            if ($sys -contains $g) { continue }
            $port = [int]$g.Name; $known = $KnownPorts[$port]
            'Port {0,-6} {1}{2}' -f $port, (Get-ProcName $g.Group[0].OwningProcess), $(if ($known) { '  ·  ' + $known } else { '  ·  port non standard : vérifier que ce programme doit être joignable' })
        })
    if ($sys.Count) { $out += '+ {0} ports système de Windows (RPC dynamiques)' -f $sys.Count }
    if (-not $out.Count) { $out = @('aucun') }
    $out
}
function Show-NetConnection($R) {
    if (-not $R -or $R.Error) { Show-Info ('Lecture impossible : {0}' -f $(if ($R) { $R.Error } else { 'lecture interrompue' })) 'Error'; return }
    $ProcNames.Clear(); foreach ($k in @($R.Names.Keys)) { $ProcNames[[int]$k] = "$($R.Names[$k])" }
    $ports = @(Get-NetPortLine $R.Listen)
    $cn = @($R.Est | Where-Object { $_ -and $_.RemoteAddress -notin '127.0.0.1', '::1' })
    $lines = @($cn | ForEach-Object { '{0}  >  {1} : {2}' -f (Get-ProcName $_.OwningProcess), $_.RemoteAddress, $_.RemotePort } | Sort-Object)
    $all = @('PORTS OUVERTS SUR LE RÉSEAU') + $ports + @('', ('CONNEXIONS ACTIVES ({0})  ·  programme  >  adresse distante : port' -f $lines.Count)) + $(if ($lines.Count) { $lines } else { @('aucune') })
    [void](Show-Dialog 'Ports ouverts et connexions actives' 'Info' $null $all)
}

# ---------- Passer de Windows 10 à Windows 11 en gardant fichiers et applications, même sur un PC non compatible
# Image officielle (téléchargée comme pour la clé USB, ou fichier ISO choisi), contrôles de compatibilité levés dans le
# registre, puis installateur de Microsoft ouvert depuis l'image : l'utilisateur y choisit ce qu'il garde et valide.
# Valeurs du registre : celles de Rufus (res/setup/setup.c), nécessaires depuis Windows 11 24H2. Seule limite impossible à
# lever : processeur sans SSE4.2, Windows 11 n'y démarre pas.
$W11Dir = Join-Path $AppToolsDir 'Windows11'
# proposé seulement sur un Windows 10 64 bits (PC, pas serveur)
function Test-W11Offer([int]$Build, [string]$Arch, [string]$InstallType) { $Build -ge 10240 -and $Build -lt 22000 -and $Arch -eq 'AMD64' -and $InstallType -eq 'Client' }
# l'image publique de Microsoft contient Famille, Professionnel et Éducation, pas Entreprise ni LTSC
function Test-W11PublicEdition([string]$Edition) { $Edition -match '^(Core|Professional|Education)' }
function Show-W11Dialog {
    if (Test-JobPending 'W11') { Show-Toast 'Installation de Windows 11 déjà en cours ou en file d''attente' $false; return }
    # processeur : fonction de Windows fiable depuis la version 2004 ; avant, l'installateur fait lui-même le contrôle
    if ([Environment]::OSVersion.Version.Build -ge 19041 -and -not [_OlivM.Perf]::Sse42()) {
        Show-Info "Windows 11 ne peut pas fonctionner sur ce PC.`n`nLe processeur n'a pas les instructions SSE4.2 : Windows 11 ne démarrerait pas, et ce contrôle ne peut pas être levé." 'Warn'; return
    }
    $pub = Test-W11PublicEdition "$((Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID)"
    $msg = "Installer Windows 11 sur ce PC, même s'il n'est pas compatible ?`n`nLes contrôles TPM, démarrage sécurisé, mémoire et processeur sont levés, puis l'installateur de Microsoft s'ouvre. Fichiers et applications sont gardés si l'option est laissée cochée dans sa fenêtre.`n`n" +
           "Sur un PC non compatible, Microsoft ne garantit ni les mises à jour ni le bon fonctionnement. Sauvegarder les fichiers importants avant, et brancher le secteur sur un portable.`n`nTéléchargement d'environ 8 Go, 40 Go libres nécessaires." +
           $(if ($pub) { '' } else { "`n`nCette édition de Windows (Entreprise ou LTSC) n'est pas dans l'image publique de Microsoft : choisir un fichier ISO de la même édition." })
    $bt = @(@{ T = 'Annuler'; V = ''; C = $true }, @{ T = 'Choisir un fichier ISO...'; V = 'iso' }); if ($pub) { $bt += @{ T = 'Télécharger et installer'; V = 'dl'; S = 'WarnBtn' } }
    $v = "$(Show-Dialog $msg 'Warn' $bt)"; $iso = $null
    if ($v -eq 'iso') {
        $o = [Microsoft.Win32.OpenFileDialog]::new(); $o.Title = 'Image ISO de Windows 11'; $o.Filter = 'Image disque (*.iso)|*.iso'; $o.InitialDirectory = (Join-Path $UserProfilePath 'Downloads')
        if (-not $o.ShowDialog($Window)) { return }; $iso = $o.FileName
    } elseif ($v -ne 'dl') { return }
    [void](Request-Run @{ Kind = 'Job'; Key = 'W11'; Ids = @('W11'); Go = 'Start-W11Job'; Arg = @{ Iso = $iso }; Label = 'Installation de Windows 11' })
}
function Start-W11Job($A) {
    $Sync.W11Cancel = $false
    $Sync.W11Params = @{ Iso = $A.Iso; Dir = $W11Dir; Tools = $AppToolsDir }
    $Sync.W11 = [hashtable]::Synchronized(@{ Phase = 'Préparation'; Pct = -1; Detail = ''; Ok = $false; Msg = ''; Tech = ''; Setup = $false })
    Write-UiLog 'Windows 11 : préparation de l''installation.' 'APP'
    Start-BgJob 'W11' $W11Script
    if (-not $W11UI.Timer) { $W11UI.Timer = [Windows.Threading.DispatcherTimer]::new(); $W11UI.Timer.Interval = [TimeSpan]::FromMilliseconds(500); $W11UI.Timer.Add_Tick({ Update-W11Activity }) }
    $W11UI.Timer.Start(); Update-W11Activity
}
$W11UI = @{ Timer = $null }
function Update-W11Activity {
    $s = $Sync.W11; if (-not $s) { return }
    # installateur de Microsoft ouvert : plus d'interruption d'ici, il se ferme depuis sa fenêtre
    $stop = $(if ($s.Setup) { $null } else { { $Sync.W11Cancel = $true; Show-Toast 'Arrêt demandé' } })
    Set-BgActivity 'W11' ('Windows 11 : {0}{1}' -f $s.Phase, $(if ($s.Detail) { "  ·  $($s.Detail)" } else { '' })) ([double]$s.Pct) '' $stop
}
$BgJobDone['W11'] = {
    if ($W11UI.Timer) { $W11UI.Timer.Stop() }
    Remove-BgActivity 'W11'
    $s = $Sync.W11; $ok = $s -and $s.Ok; $m = $(if ($s -and $s.Msg) { "$($s.Msg)" } else { 'tâche interrompue.' })
    if ($s -and $s.Tech) { Write-FileLog "Windows 11 : détail : $($s.Tech)" 'WARN' }
    Add-SessionEvent 'Maintenance' 'Installation de Windows 11' $(if ($ok) { 'installateur fermé' } elseif ($Sync.W11Cancel) { 'interrompue' } else { 'échec' }) $(if ($ok -or $Sync.W11Cancel) { 'ok' } else { 'error' })
    if ($ok) { Write-UiLog "Windows 11 : $m" 'APP'; Show-Toast 'Installateur de Windows 11 fermé' }
    elseif ($Sync.W11Cancel) { Write-UiLog 'Windows 11 : installation interrompue.' 'APP' }
    else { Write-UiLog "Windows 11 : $m" 'ERROR'; Show-Info "Installation de Windows 11 impossible.`n`n$m" 'Error' }
}
$W11Script = $IsoLib + "`n" + @'
$p = $Sync.W11Params; $st = $Sync.W11; $CancelKey = 'W11Cancel'; $own = $false; $iso = $null
# contrôles levés (mêmes valeurs que Rufus) ; résultats de compatibilité déjà mémorisés par Windows effacés
function Set-W11Bypass([Microsoft.Win32.RegistryKey]$Root) {
    $ac = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags'
    foreach ($k in 'CompatMarkers', 'Shared', 'TargetVersionUpgradeExperienceIndicators') { $Root.DeleteSubKeyTree("$ac\$k", $false) }
    $h = $Root.CreateSubKey("$ac\HwReqChk")
    try { $h.SetValue('HwReqChkVars', [string[]]@('SQ_SecureBootCapable=TRUE', 'SQ_SecureBootEnabled=TRUE', 'SQ_TpmVersion=2', 'SQ_RamMB=8192'), [Microsoft.Win32.RegistryValueKind]::MultiString) } finally { $h.Close() }
    $h = $Root.CreateSubKey('SYSTEM\Setup\MoSetup')
    try { $h.SetValue('AllowUpgradesWithUnsupportedTPMOrCPU', 1, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $h.Close() }
}
# langue de l'image différente de celle de Windows : l'installateur ne pourrait garder ni fichiers ni applications
function Test-W11Language([string]$Win, [string[]]$Iso) { $l = @($Iso | Where-Object { $_ }); -not $Win -or -not $l.Count -or @($l | Where-Object { $_ -ieq $Win }).Count -gt 0 }
try {
    # langue d'installation de Windows : demandée au téléchargement (avant : langue d'affichage, image de 8 Go parfois refusée ensuite)
    $win = ''; try { $win = [Globalization.CultureInfo]::GetCultureInfo([Convert]::ToInt32("$((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\Language').InstallLanguage)", 16)).Name } catch { $st.Tech = "langue de Windows illisible : $($_.Exception.Message)" }
    $bad = $false; $iso = $p.Iso
    if (-not $iso -and [IO.Directory]::Exists($p.Dir)) { $iso = @(Get-ChildItem -LiteralPath $p.Dir -Filter '*.iso' -File | Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })[0] }
    $need = $(if ($iso) { 30 } else { 40 }); $free = [IO.DriveInfo]::new($env:SystemDrive).AvailableFreeSpace
    if ($free -lt $need * 1GB) { throw ('{0:N0} Go libres sur le disque système, {1} Go nécessaires : libérer de la place, puis réessayer.' -f ($free / 1GB), $need) }
    if (-not $iso) {
        # dossier protégé : image non remplaçable par un programme sans droits avant l'ouverture de son installateur
        if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non sécurisé : choisir un fichier ISO.' }
        [void][IO.Directory]::CreateDirectory($p.Dir); $iso = Get-WinIso '11' $p.Dir (Get-FidoLanguage $win)
    }
    Test-UsbCancel
    Set-UsbState 'vérification de l''image' -1 ([IO.Path]::GetFileName($iso))
    if (-not (Test-UsbIsoAttached $iso)) { $own = $true; [void](Mount-DiskImage -ImagePath $iso -PassThru -ErrorAction Stop) }
    $letter = Get-IsoLetter $iso; if (-not $letter) { throw 'image ISO montée sans lettre de lecteur.' }
    $src = "${letter}:\"; $exe = Join-Path $src 'setup.exe'
    $img = @('install.wim', 'install.esd' | ForEach-Object { Join-Path $src "sources\$_" } | Where-Object { [IO.File]::Exists($_) })[0]
    if (-not $img -or -not [IO.File]::Exists($exe)) { throw 'ce fichier n''est pas une image d''installation de Windows.' }
    if ([version]"$((Get-WindowsImage -ImagePath $img -Index 1 -ErrorAction Stop).Version)" -lt [version]'10.0.22000') { throw 'cette image n''est pas celle de Windows 11.' }
    $langs = @(Get-IsoUiLanguage $src)
    if (-not (Test-W11Language $win $langs)) { $bad = $true; throw ('image en {0} alors que Windows est installé en {1} : fichiers et applications ne pourraient pas être gardés. Choisir une image ISO en {1}.' -f ($langs -join ', '), $win) }
    $sig = Get-AuthenticodeSignature -LiteralPath $exe
    if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O=Microsoft Corporation') { throw "installateur de l'image sans signature Microsoft valide ($($sig.Status)) : non ouvert." }
    Test-UsbCancel
    Set-W11Bypass ([Microsoft.Win32.Registry]::LocalMachine)
    $st.Setup = $true; Set-UsbState 'suivre la fenêtre de l''installateur' -1 'le PC redémarre plusieurs fois'
    $pr = Start-Process -FilePath $exe -PassThru -ErrorAction Stop; $pr.WaitForExit()
    # setup.exe peut rendre la main avant l'installateur qu'il a ouvert
    do { Start-Sleep -Seconds 3 } while (@(Get-Process -Name SetupPrep, SetupHost -ErrorAction SilentlyContinue).Count)
    $st.Msg = 'installateur fermé.' + $(if ($p.Iso) { '' } else { ' Image gardée 7 jours pour un nouvel essai, puis supprimée.' }); $st.Ok = $true
} catch {
    $st.Msg = "$($_.Exception.Message)".Trim()
    if ($_.InvocationInfo) { $st.Tech = (@($st.Tech, ('ligne {0} : {1}' -f $_.InvocationInfo.ScriptLineNumber, "$($_.InvocationInfo.Line)".Trim())) | Where-Object { $_ }) -join ' ; ' }
} finally {
    # application fermée pendant que l'installateur travaille : l'image lui reste
    $busy = $st.Setup -and @(Get-Process -Name SetupPrep, SetupHost -ErrorAction SilentlyContinue).Count
    if ($own -and -not $busy) { try { if (Test-UsbIsoAttached $iso) { Dismount-DiskImage -ImagePath $iso -ErrorAction Stop | Out-Null } } catch { $st.Tech = (@($st.Tech, "image ISO non démontée : $($_.Exception.Message)") | Where-Object { $_ }) -join ' ; ' } }
    # image téléchargée dans une autre langue : supprimée, sinon reprise et refusée à chaque essai
    if ($bad -and $iso -and -not $p.Iso) { try { [IO.File]::Delete($iso) } catch { $st.Tech = (@($st.Tech, "image ISO non supprimée : $($_.Exception.Message)") | Where-Object { $_ }) -join ' ; ' } }
}
'@
# image téléchargée (8 Go) : supprimée une fois Windows 11 installé ou après 7 jours ; téléchargement interrompu : toujours
function Clear-W11Image([string]$Dir, [int]$Build, [DateTime]$Now) {
    foreach ($f in @(Get-ChildItem -LiteralPath $Dir -File -ErrorAction SilentlyContinue)) {
        if ($f.Extension -eq '.part' -or $Build -ge 22000 -or ($Now - $f.LastWriteTime).TotalDays -ge 7) { try { $f.Delete() } catch { Write-Ignored 'Image de Windows 11' $_ } }
    }
}
if ([IO.Directory]::Exists($W11Dir)) { [void]$Window.Dispatcher.BeginInvoke([Action]{ Clear-W11Image $W11Dir ([Environment]::OSVersion.Version.Build) ([DateTime]::Now) }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) }
New-InstallCard
