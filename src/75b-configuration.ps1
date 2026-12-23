# ---------- Sauvegarde et restauration de la configuration (Maintenance > Installation propre de Windows), éléments choisis
# dans une fenêtre à cases à cocher (reprise de la sauvegarde du poste de la version PRO, complétée) :
#  - lus par l'interface : réglages de Windows faits avec l'application, paramètres de l'application, applications ;
#  - copiés par la tâche CfgBackup (20c-taches-worker.ps1) : navigateurs, Wi-Fi, imprimantes, PST, identifiants, dossiers.
# Applications : celles que winget ou le Microsoft Store savent réinstaller sont cochées et réinstallées automatiquement à
# la restauration (tâche AppInstall) ; les autres sont listées dans applications.txt (à réinstaller à la main).
# Déploiement : la fenêtre de la clé USB prépare sur la clé un dossier sources\$OEM$\$1\Oliv_Deploiement (copié par
# l'installation de Windows dans C:\Oliv_Deploiement) avec l'exe de l'application, la sauvegarde et les choix ; ouvert à la
# 1re ouverture de session (FirstLogonCommands de autounattend.xml), restauration proposée en un clic.
$CfgParts = [ordered]@{
    Self      = @('Oliv_Maintenance', 'L''application elle-même : copiée avec la sauvegarde, installée sur le PC restauré (raccourcis Bureau et menu Démarrer)', 'ui')
    Reglages  = @('Réglages de Windows', 'Réglages faits avec l''application : confidentialité, interface, performances, mises à jour...', 'ui')
    Interface = @('Paramètres de l''application', 'Thème, taille, démarrage, ouverture de session, onglets et cartes masqués, ordre des cartes', 'ui')
    Apps      = @('Applications', 'Réinstallées automatiquement par winget ou le Microsoft Store (liste ci-dessous)', 'ui')
    Browsers  = @('Navigateurs', 'Chrome, Edge, Brave, Opera, Vivaldi, Firefox : favoris, historique, préférences (fermés pendant la copie). Mots de passe : garantis seulement par la synchronisation ou l''export du navigateur', 'file')
    Wifi      = @('Réseaux Wi-Fi', 'Réseaux enregistrés avec leur clé, reconnectés automatiquement', 'file')
    Printers  = @('Imprimantes', 'Imprimantes, pilotes et ports (PrintBrm, outil de Microsoft), imprimantes partagées', 'file')
    Pst       = @('Fichiers PST d''Outlook', 'PST rattachés aux profils Outlook et ceux des dossiers habituels (Outlook fermé pendant la copie)', 'file')
    AppData   = @('Identifiants Windows et signatures', 'Gestionnaire d''identifiants, coffre, clés de chiffrement du compte, signatures Outlook', 'file')
    Folders   = @('Dossiers personnels', 'Copie des dossiers cochés ci-dessous (peut être volumineux)', 'file')
}
# 2.0 b20 : icône de chaque élément dans la fenêtre de choix
$CfgPartGlyph = @{ Self = 0xE90F; Reglages = 0xE713; Interface = 0xE771; Apps = 0xE71D; Browsers = 0xE774; Wifi = 0xE701; Printers = 0xE749; Pst = 0xE715; AppData = 0xE8D7; Folders = 0xE8B7 }
# nom affiché, coché par défaut, valeur de User Shell Folders (même table que $BkFolders du script des tâches)
$CfgFolders = [ordered]@{ Desktop = @('Bureau', $true, 'Desktop'); Documents = @('Documents', $true, 'Personal'); Pictures = @('Images', $true, 'My Pictures'); Music = @('Musique', $false, 'My Music'); Videos = @('Vidéos', $false, 'My Video'); Downloads = @('Téléchargements', $false, '{374DE290-123F-4565-9164-39C4925E467B}') }
# case « Dossiers personnels » cochée à l'ouverture : oui, sauf sur la clé d'installation (32 Go au plus). Avant : décochée
# partout alors que Bureau, Documents et Images paraissaient cochés dessous : rien n'était sauvegardé
function Test-CfgPartDefault([string]$Part, [string]$Mode) { $Part -ne 'Folders' -or $Mode -ne 'Deploy' }
# destination de la sauvegarde : 'inside' = dans un dossier sauvegardé, 'system' = sur le disque de Windows, '' = correcte
function Get-CfgDestIssue([string]$Dest, [string[]]$Source, [string]$SysDrive) {
    try { $d = [IO.Path]::GetFullPath($Dest).TrimEnd('\') + '\' } catch { return '' }
    foreach ($s in @($Source | Where-Object { $_ })) { if ($d.StartsWith($s.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return 'inside' } }
    if ($SysDrive -and $d.StartsWith($SysDrive.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return 'system' }
    ''
}
# dossiers personnels du compte (déplacés vers OneDrive ou un autre disque compris) et données des logiciels
function Get-CfgSourcePath([string[]]$Folders) {
    foreach ($f in $Folders) {
        $v = "$(Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$UserSid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name $CfgFolders[$f][2] -ErrorAction SilentlyContinue | ForEach-Object { $_.($CfgFolders[$f][2]) })"
        [Environment]::ExpandEnvironmentVariables($(if ($v) { $v -replace '(?i)%USERPROFILE%', $UserProfilePath } else { Join-Path $UserProfilePath $f }))
    }
    Join-Path $UserProfilePath 'AppData'
}
# décochés seulement les composants déjà fournis par Windows 11 ou réinstallés tout seuls avec les applications du Store
# (App Installer, Edge, OneDrive, VCLibs, UI.Xaml, Windows App Runtime, .NET Native, WebView2) ; les runtimes dont
# dépendent les logiciels et les jeux (Visual C++, .NET Desktop Runtime, DirectX, XNA, PhysX...) restent cochés : avant,
# décochés eux aussi, ils n'étaient pas réinstallés et certains logiciels ne démarraient plus
$CfgAppSkip = '^(Microsoft\.(VCLibs|UI\.Xaml|WindowsAppRuntime|AppInstaller|DesktopAppInstaller|EdgeWebView2Runtime|Edge|Edge\.Update|OneDrive|Teams\.Classic|DotNet\.Native)|Oliv)'
$CfgOtherSkip = '(?i)^(Photos|Microsoft Photos|Paint|Bloc-notes|Notepad|Calculatrice|Horloge|Caméra|Pense-bêtes|Lecteur multimédia|Outil Capture.*|Capture d.écran.*|Microsoft Store|Xbox.*|Courrier et calendrier|Météo|Cartes|Enregistreur.*|Terminal|Windows (Security|Terminal|Media Player)|Sécurité Windows)$|^(Microsoft (Visual C\+\+|\.NET|Edge|Update Health|Windows Desktop Runtime|GameInput)|Windows (SDK|Driver|App Runtime|Subsystem)|Mise à jour|Update for|Security Update)|pilote|driver|runtime|redistributable|realtek|dolby|intel\(r\)|synaptics|elan |nvidia|amd (software|chipset)|vantage|dell (peripheral|core|support|update|command)|hp (support|smart)|bios|firmware|support ?assist|trackpoint|preboot|uup|webview2'
$CfgDeployDir = Join-Path $env:SystemDrive 'Oliv_Deploiement'
$CfgUI = @{}

# données lues par l'interface (réglages, paramètres, onglets et cartes masqués)
function Get-CfgUiData {
    New-DeferredPage
    $tw = [ordered]@{}; foreach ($r in @($TweakRows)) { if ($r.Tweak -and $r.Enabled -and $null -ne $r.Current) { $tw["$($r.Tweak.Id)"] = $r.Current } }
    @{ Reglages = $tw; Interface = (Get-AppPref); OngletsMasques = @($HiddenTabs); CartesMasquees = @($HiddenCards) }
}
# applications de ce PC : réinstallables (Id winget ou Microsoft Store) et autres (noms) ; $null si l'inventaire n'est pas prêt
# 2.0 b14 : inventaire des applications pas encore prêt = attente automatique (relu chaque seconde, 2 minutes au plus),
# fenêtre ouverte dès qu'il l'est (avant : message demandant de refaire la commande plus tard)
$CfgWait = @{}
function Wait-AppsInventory([scriptblock]$Then) {
    if ($CfgWait.Timer) { $CfgWait.Timer.Stop() }
    $CfgWait.Then = $Then; $CfgWait.T0 = [DateTime]::Now
    Show-Toast 'Inventaire des applications installées en cours : la fenêtre s''ouvre dès qu''il est terminé'
    $tm = [Windows.Threading.DispatcherTimer]::new(); $tm.Interval = [TimeSpan]::FromSeconds(1); $CfgWait.Timer = $tm
    $tm.Add_Tick({
            if (Test-AppsInventoryReady) { $CfgWait.Timer.Stop(); $CfgWait.Timer = $null; try { & $CfgWait.Then } catch { Write-UiLog "Configuration : $(Format-ErrorText $_.Exception.Message)" 'ERROR' }; return }
            if (([DateTime]::Now - $CfgWait.T0).TotalSeconds -gt 120) { $CfgWait.Timer.Stop(); $CfgWait.Timer = $null; Show-Info 'L''inventaire des applications installées n''a pas abouti en 2 minutes : ouvrir la page Applications pour voir où il en est, puis recommencer.' }
        })
    $tm.Start()
}
function Get-CfgAppList {
    if (-not $AppsUI.Built) { try { New-AppsPage } catch { Write-Ignored 'Catalogue Applications' $_ } }
    if (-not (Test-AppsInventoryReady)) { return $null }
    $auto = [ordered]@{}; $other = [Collections.Generic.List[string]]::new()
    foreach ($a in @($Sync.WgResult.Apps)) {
        $id = "$($a.Id)"
        if ("$($a.Src)" -eq 'winget' -and $id -and $id -notmatch '^(MSIX|ARP)\\') {
            if (-not $auto.Contains($id)) { $auto[$id] = @{ Id = $id; Name = "$($a.Name)"; Source = $(if ("$($a.SrcLabel)" -match 'Store') { 'msstore' } else { 'winget' }); Note = $(if ($a.Match) { 'correspondance par le nom' } else { '' }) } }
        # à réinstaller à la main : logiciels classiques seulement (applications du Store préinstallées, composants de
        # Windows, pilotes et outils du constructeur exclus : réinstallés par Windows ou par les pilotes)
        } elseif ("$($a.Name)" -and $id -notmatch '^MSIX\\' -and "$($a.Src)" -ne 'store' -and "$($a.Name)" -notmatch $CfgOtherSkip) { $other.Add(("$($a.Name)" -replace '\s+', ' ').Trim()) }
    }
    if ($AppsUI.Installed) {
        foreach ($id in @($AppsUI.Installed)) {
            $t = $AppsUI.Tiles["$id"]; if (-not $t -or $auto.Contains("$id")) { continue }
            $auto["$id"] = @{ Id = "$id"; Name = "$($t.A[0])"; Source = $(if ($t.A.Count -gt 4 -and "$($t.A[4])" -eq 'msstore') { 'msstore' } else { 'winget' }); Note = '' }
        }
    }
    @{ Auto = @($auto.Values | Sort-Object { Get-CfgAppLabel $_ }); Others = @($other | Sort-Object -Unique) }
}
# applications du catalogue absentes de la liste (déploiement : applications à ajouter au nouveau PC)
function Get-CfgCatalogExtra($Have) {
    if (-not $AppsUI.Built) { try { New-AppsPage } catch { Write-Ignored 'Catalogue Applications' $_ } }
    @(foreach ($id in @($AppsUI.Tiles.Keys)) {
        if ($Have -contains "$id") { continue }
        $t = $AppsUI.Tiles["$id"]
        @{ Id = "$id"; Name = "$($t.A[0])"; Source = $(if ($t.A.Count -gt 4 -and "$($t.A[4])" -eq 'msstore') { 'msstore' } else { 'winget' }); Note = "$($t.A[3])" }
    }) | Sort-Object { Get-CfgAppLabel $_ }
}
# éléments présents dans une sauvegarde (sauvegarde.json, ancienne configuration .json)
function Get-CfgManPart($Man) {
    $p = [Collections.Generic.List[string]]::new()
    if ($Man.Exe) { $p.Add('Self') }
    if ($Man.Reglages -and @($Man.Reglages.PSObject.Properties).Count) { $p.Add('Reglages') }
    if ($Man.Interface -or @($Man.OngletsMasques).Count -or @($Man.CartesMasquees).Count) { $p.Add('Interface') }
    if (@($Man.Applications).Count -or @($Man.Manuels).Count) { $p.Add('Apps') }
    foreach ($k in 'Browsers', 'Wifi', 'Printers', 'Pst', 'AppData', 'Folders') { if (@($Man.Parties) -contains $k) { $p.Add($k) } }
    @($p)
}
# application d'une sauvegarde : Id + nom + source (format actuel) ou identifiant du catalogue seul (ancien format)
function ConvertTo-CfgApp($A) {
    if ($A -is [string]) {
        $t = $AppsUI.Tiles["$A"]; if (-not $t) { return $null }
        return @{ Id = "$A"; Name = "$($t.A[0])"; Source = $(if ($t.A.Count -gt 4 -and "$($t.A[4])" -eq 'msstore') { 'msstore' } else { 'winget' }); Note = '' }
    }
    if (-not "$($A.Id)") { return $null }
    @{ Id = "$($A.Id)"; Name = $(if ("$($A.Name)") { "$($A.Name)" } else { "$($A.Id)" }); Source = $(if ("$($A.Source)" -eq 'msstore') { 'msstore' } else { 'winget' }); Note = '' }
}
# élément de la tâche AppInstall (même forme que l'installation depuis le catalogue)
function ConvertTo-CfgSoftItem($A) {
    $ms = "$($A.Source)" -eq 'msstore'
    @{ Name = "$($A.Name)"; Id = "$($A.Id)"; Src = 'winget'; Source = $(if ($ms) { 'msstore' } else { '' }); Pfn = ''; From = ''; To = 'dernière version'; Match = $true; Install = $true; Unknown = $false; User = ($ms -or $AppUserScope.Contains("$($A.Id)")) }
}

# Fenêtre de choix : Mode Save (sauvegarde de ce PC), Deploy (préparation de la clé USB), Restore (sauvegarde $Man).
# Renvoie @{ Parts; Apps; Others; Folders; Dest } ou $null (annulé)
function Show-CfgDialog([string]$Mode, $Man, [string]$Title, [string]$Intro) {
    $x = [xml]@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance" Width="780" Height="760" WindowStartupLocation="CenterOwner" ResizeMode="CanResize" MinWidth="600" MinHeight="420"
        ShowInTaskbar="False" Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True">
  <DockPanel>
    <Border DockPanel.Dock="Bottom" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,1,0,0" Padding="22,12,22,12">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
          <Button x:Name="Ok" Style="{DynamicResource PrimaryBtn}" MinWidth="130" Margin="8,0,0,0"/>
          <Button x:Name="Cancel" Content="Annuler" Style="{DynamicResource ActionBtn}" MinWidth="96" Margin="8,0,0,0" IsCancel="True"/>
        </StackPanel>
        <TextBlock x:Name="Sum" VerticalAlignment="Center" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap"/>
      </DockPanel>
    </Border>
    <StackPanel DockPanel.Dock="Top" Margin="22,18,22,8">
      <!-- 2.0 b20 : en-tête comme les pages ; destination en tuile (dossier, espace libre du volume, bouton Choisir) -->
      <TextBlock x:Name="Head" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
      <TextBlock x:Name="Intro" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,2,0,0"/>
      <Border x:Name="DestRow" Margin="0,14,0,0" Padding="14,10,10,10" CornerRadius="10" BorderThickness="1" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}">
        <DockPanel>
          <TextBlock DockPanel.Dock="Left" Text="&#xE8B7;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" Foreground="{DynamicResource AccentBrush}" VerticalAlignment="Center" Margin="0,0,14,0"/>
          <Button x:Name="DestBtn" DockPanel.Dock="Right" Content="Choisir..." Style="{DynamicResource ActionBtn}" MinWidth="100" Margin="10,0,0,0" VerticalAlignment="Center"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="Destination" FontWeight="SemiBold"/>
            <TextBox x:Name="Dest" IsReadOnly="True" BorderThickness="0" Background="Transparent" Padding="0" Foreground="{DynamicResource MutedBrush}" Text="" ToolTip="Clé USB, disque externe ou partage réseau"/>
            <TextBlock x:Name="DestFree" Foreground="{DynamicResource MutedBrush}" FontSize="11.5" Visibility="Collapsed"/>
          </StackPanel>
        </DockPanel>
      </Border>
    </StackPanel>
    <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="22,4,10,10">
      <StackPanel x:Name="Body" Margin="0,0,12,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
    $dlg = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $dlg.Resources.MergedDictionaries.Add($Window.Resources)
    $own = Get-ActiveAppWindow; if ($own) { $dlg.Owner = $own } else { $dlg.WindowStartupLocation = 'CenterScreen' }
    if ($AppIcon) { $dlg.Icon = $AppIcon }
    # barre de titre de l'application (comme le moniteur, l'espace disque...) : icône, nom de la fenêtre, boutons
    $dlg.Title = $Title
    Set-ChildWindow $dlg 'Configuration'
    $u = @{ Win = $dlg; Mode = $Mode; Checks = [ordered]@{}; Apps = [Collections.Generic.List[object]]::new(); Fold = [ordered]@{}; Res = $null; Others = @() }
    foreach ($n in 'Ok', 'Cancel', 'Sum', 'Head', 'Intro', 'DestRow', 'DestBtn', 'Dest', 'DestFree', 'Body') { $u[$n] = $dlg.FindName($n) }
    $CfgUI.D = $u
    $u.Head.Text = $Title; $u.Intro.Text = $Intro
    $u.Ok.Content = @{ Save = 'Sauvegarder'; Deploy = 'Valider'; Restore = 'Restaurer' }[$Mode]
    if ($Mode -ne 'Save') { $u.DestRow.Visibility = 'Collapsed' }
    $u.DestBtn.Add_Click({ $d = Select-Folder 'Dossier de destination (clé USB, disque externe, partage réseau)' '' $CfgUI.D.Win; if ($d) { $CfgUI.D.Dest.Text = $d; Update-CfgDestFree; Update-CfgSum } })
    $u.Dest.Text = ''; Update-CfgDestFree
    # éléments proposés : tous (sauvegarde, déploiement) ou ceux de la sauvegarde (restauration)
    $have = $(if ($Mode -eq 'Restore') { @(Get-CfgManPart $Man) } else { @($CfgParts.Keys) })
    $apps = @(); $extra = @(); $inst = $null
    if ($Mode -eq 'Restore') {
        $apps = @(@($Man.Applications) | ForEach-Object { ConvertTo-CfgApp $_ } | Where-Object { $_ })
        # applications déjà présentes : inventaire du PC si connu (sinon toutes cochées, winget saute celles déjà installées)
        if ($Sync.WgResult -and @($Sync.WgResult.Apps).Count) { $inst = [Collections.Generic.HashSet[string]]::new([string[]]@($Sync.WgResult.Apps | ForEach-Object { "$($_.Id)" }), [StringComparer]::OrdinalIgnoreCase); if ($AppsUI.Installed) { foreach ($i in $AppsUI.Installed) { [void]$inst.Add("$i") } } }
        $u.Others = @($Man.AutresApplications); $u.ManSaved = @{}
        foreach ($m in @($Man.Manuels)) { if ($m -and "$($m.Name)") { $u.ManSaved["$($m.Name)"] = $m; if ($u.Others -notcontains "$($m.Name)") { $u.Others += "$($m.Name)" } } }
    } else {
        $l = Get-CfgAppList
        if (-not $l) { Wait-AppsInventory $(if ($Mode -eq 'Deploy') { { Show-CfgDeployChoice } } else { { Show-CfgSave } }); return $null }
        $apps = @($l.Auto); $u.Others = @($l.Others)
        if ($Mode -eq 'Deploy') { $extra = @(Get-CfgCatalogExtra @($apps | ForEach-Object { $_.Id })) }
    }
    $mk = {
        param($Text, $Sub, [bool]$On, [bool]$Enabled = $true, [int]$Glyph = 0)
        $cb = New-CfgCheck; $cb.IsChecked = $On; $cb.IsEnabled = $Enabled; $cb.Margin = New-Thickness 0 6 0 6
        # 2.0 b20 : icône de l'élément devant le titre, centrée comme la case (TaskCheck : case centrée sur le contenu)
        $row = [Windows.Controls.DockPanel]::new()
        if ($Glyph) { $gl = New-Text ([string][char]$Glyph); $gl.FontFamily = $FontIconUi; $gl.FontSize = 16; $gl.Margin = New-Thickness 2 0 12 0; $gl.VerticalAlignment = 'Center'; $gl.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); [Windows.Controls.DockPanel]::SetDock($gl, 'Left'); [void]$row.Children.Add($gl) }
        $sp = [Windows.Controls.StackPanel]::new(); [void]$row.Children.Add($sp)
        $t1 = New-Text $Text; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextWrapping = 'Wrap'; [void]$sp.Children.Add($t1)
        if ($Sub) { $t2 = New-Text $Sub 'Muted'; $t2.TextWrapping = 'Wrap'; [void]$sp.Children.Add($t2) }
        $cb.Content = $row; $cb.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
        $cb.Add_Click({ Update-CfgSum })
        $cb
    }
    $lastKind = ''
    foreach ($k in $CfgParts.Keys) {
        if ($have -notcontains $k) { continue }
        # 2.0 b20 : deux groupes (Réglages et applications, puis Fichiers), titre comme les sections des pages
        $kind = "$($CfgParts[$k][2])"
        if ($kind -ne $lastKind) {
            $sh = New-Text $(if ($kind -eq 'file') { 'Fichiers et données' } else { 'Réglages et applications' }); $sh.FontSize = 15; $sh.FontWeight = [Windows.FontWeights]::SemiBold
            $sh.Margin = New-Thickness 0 $(if ($lastKind) { 16 } else { 4 }) 0 2; $sh.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'HeadBrush'); [void]$u.Body.Children.Add($sh); $lastKind = $kind
        }
        # restauration d'un déploiement : choix faits sur la clé
        $on = $(if ($Man -and $Man.Deploy) { @($Man.Deploy.Parts) -contains $k } else { Test-CfgPartDefault $k $Mode })
        $sub = $CfgParts[$k][1]
        if ($k -eq 'Reglages' -and $Mode -eq 'Restore') { $sub = '{0} réglages enregistrés, seuls ceux qui diffèrent de ce PC sont modifiés (instantané pris avant)' -f @($Man.Reglages.PSObject.Properties).Count }
        if ($k -eq 'Self' -and $Mode -eq 'Deploy') { $sub = 'Toujours copiée sur la clé (elle lance la restauration) ; cochée : installée sur le nouveau PC avec ses raccourcis' }
        if ($k -eq 'Self' -and $Mode -eq 'Restore') { $sub = 'Installée sur ce PC : raccourcis Bureau et menu Démarrer, ouverture de session selon les paramètres' }
        $cb = & $mk $CfgParts[$k][0] $sub $on $true ([int]$CfgPartGlyph[$k])
        [void]$u.Body.Children.Add($cb); $u.Checks[$k] = $cb
        if ($k -eq 'Folders') {
            $wp = [Windows.Controls.WrapPanel]::new(); $wp.Margin = New-Thickness 28 0 0 8
            $fl = $(if ($Mode -eq 'Restore') { @($Man.Dossiers) } else { @($CfgFolders.Keys) })
            foreach ($f in $fl) {
                if (-not $CfgFolders.Contains("$f")) { continue }
                $fc = New-CfgCheck; $fc.Content = (New-CfgLabel $CfgFolders["$f"][0]); $fc.IsChecked = ($on -and ($Mode -eq 'Restore' -or $CfgFolders["$f"][1])); $fc.Margin = New-Thickness 0 2 18 2
                $fc.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush'); $fc.Add_Click({ Sync-CfgFolderCheck $false; Update-CfgSum })
                if ($Mode -eq 'Restore') { $fc.IsEnabled = $false }
                [void]$wp.Children.Add($fc); $u.Fold["$f"] = $fc
            }
            [void]$u.Body.Children.Add($wp); $cb.Add_Click({ Sync-CfgFolderCheck $true; Update-CfgSum })
        }
        if ($k -eq 'Apps') {
            $box = [Windows.Controls.Border]::new(); $box.Margin = New-Thickness 28 2 0 8; $box.Padding = New-Thickness 10 8 10 8; $box.CornerRadius = [Windows.CornerRadius]::new(6); $box.BorderThickness = New-Thickness 1 1 1 1
            $box.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $box.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
            $bs = [Windows.Controls.StackPanel]::new(); $box.Child = $bs
            $bar = [Windows.Controls.WrapPanel]::new(); $bar.Margin = New-Thickness 0 0 0 6
            foreach ($bx in @(@('Tout cocher', $true), @('Tout décocher', $false))) {
                $b = New-Button $bx[0]; $b.Height = 32; $b.MinWidth = 0; $b.Padding = New-Thickness 12 0 12 0; $b.Margin = New-Thickness 0 0 8 0; $b.Tag = $bx[1]
                $b.Add_Click({ param($s, $e) foreach ($c in $CfgUI.D.Apps) { if ($c.Cb.IsEnabled -and $c.Cb.Visibility -eq 'Visible') { $c.Cb.IsChecked = [bool]$s.Tag } }; Update-CfgSum })
                [void]$bar.Children.Add($b)
            }
            # 2.0 b20 : même champ de recherche que les pages (loupe, texte d'aide, cadre arrondi)
            $fb = New-FindBox 'Rechercher une application' 240; $q = $fb.Text
            $q.Add_TextChanged({ param($s, $e) $t = "$($s.Text)".Trim(); foreach ($c in $CfgUI.D.Apps) { $c.Cb.Visibility = $(if (-not $t -or (Test-TextHas "$($c.A.Name)" $t) -or (Test-TextHas "$($c.A.Id)" $t)) { 'Visible' } else { 'Collapsed' }) } })
            [void]$bar.Children.Add($fb.Box)
            [void]$bs.Children.Add($bar)
            $addList = {
                param($List, $Head, [bool]$Default)
                if (-not @($List).Count) { return }
                $h = New-Text $Head; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 10 0 4; [void]$bs.Children.Add($h)
                $g = New-CfgGrid
                foreach ($a in @($List | Sort-Object { Get-CfgAppLabel $_ })) {
                    $done = $inst -and $inst.Contains("$($a.Id)")
                    $on = $(if ($done) { $false } elseif ($Man -and $Man.Deploy) { @($Man.Deploy.Apps) -contains "$($a.Id)" } elseif ($Default) { "$($a.Id)" -notmatch $CfgAppSkip } else { $false })
                    $c = New-CfgCheck; $c.IsChecked = $on; $c.Margin = New-Thickness 0 0 12 0
                    # identifiant winget / Microsoft Store affiché (nom de l'application au survol)
                    $c.Content = New-CfgLabel ((Get-CfgAppLabel $a) + $(if ($done) { '  (déjà installée)' } else { '' })); $c.Content.ToolTip = $null; $c.ToolTip = ('{0}{1}' -f $(if ("$($a.Source)" -eq 'msstore') { "$($a.Name)`nMicrosoft Store : $($a.Id)" } else { $a.Name }), $(if ($a.Note) { "`n$($a.Note)" } else { '' }))
                    $c.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
                    if ($done) { $c.IsEnabled = $false }
                    $c.Add_Click({ Update-CfgSum })
                    [void]$g.Children.Add($c); $CfgUI.D.Apps.Add(@{ Cb = $c; A = $a })
                }
                [void]$bs.Children.Add($g)
                if (-not $CfgUI.D.AutoGrid) { $CfgUI.D.AutoGrid = $g }
            }
            & $addList $apps $(if ($Mode -eq 'Restore') { 'Applications de la sauvegarde' } else { 'Applications de ce PC réinstallables automatiquement (composants déjà fournis par Windows décochés)' }) $true
            & $addList $extra 'Autres applications du catalogue, à ajouter au nouveau PC' $false
            # à réinstaller à la main : même grille, repliée (liste aussi écrite dans applications.txt)
            if (@($u.Others).Count) {
                # dépliant commun (chevron, animation) à la place de l'Expander de WPF
                $eh = New-Text ''; $eh.FontWeight = [Windows.FontWeights]::SemiBold; $eh.TextWrapping = 'Wrap'; $u.OtherHead = $eh
                $og = [Windows.Controls.StackPanel]::new(); $og.Margin = New-Thickness 22 6 0 0; $u.OtherGrid = $og; $u.OtherRows = [ordered]@{}
                foreach ($n in @($u.Others | Sort-Object)) { $u.OtherRows["$n"] = New-CfgManualRow "$n" $og }
                $ex = New-FoldHeader $eh $og $false; $ex.Margin = New-Thickness 0 12 0 0; [void]$bs.Children.Add($ex)
                Update-CfgOtherHead
                # vraie recherche dans les catalogues winget et Microsoft Store (sauvegarde, déploiement)
                # analyse faite avec la recherche des mises à jour des logiciels : lue ici ; encore en cours : avancement affiché
                if ($Mode -ne 'Restore') { $u.Comp = 0; Update-CfgOtherRow; if ($BgJobs.ContainsKey('SoftExtra')) { Start-CfgProgress } }
            }
            [void]$u.Body.Children.Add($box)
        }
    }
    if (-not $u.Checks.Count) { Show-Info 'Rien à restaurer dans cette sauvegarde.' 'Warn'; return $null }
    # sauvegarde incomplète : ce qui manque est dit avant de restaurer
    $lack = @(if ($Mode -eq 'Restore') { if ($Man.Interrompue) { 'sauvegarde interrompue avant la fin' }; @($Man.Manquants) | Where-Object { $_ } })
    if ($lack.Count) { [void](New-NoteText ("Cette sauvegarde est incomplète :`n" + ((@($lack | Select-Object -First 10 | ForEach-Object { '- ' + $_ }) + $(if ($lack.Count -gt 10) { '- ...' })) -join "`n")) 'Warn' (New-Thickness 0 10 0 0) $u.Body) }
    [void](New-NoteText $(if ($Mode -eq 'Restore') { 'Les fichiers du même nom sont remplacés (favoris, mots de passe et profils des navigateurs compris). Navigateurs et Outlook sont fermés pendant la copie.' } else { 'La sauvegarde contient des mots de passe (navigateurs, Wi-Fi, identifiants) : la garder en lieu sûr. Après une réinstallation de Windows, les mots de passe des navigateurs peuvent rester illisibles : activer leur synchronisation ou les exporter avant.' }) 'Warn' (New-Thickness 0 10 0 0) $u.Body)
    $u.Cancel.Add_Click({ $CfgUI.D.Win.Close() })
    $u.Ok.Add_Click({
        $d = $CfgUI.D; $r = Get-CfgSelection
        if (-not $r.Parts.Count) { Show-Toast 'Cocher au moins un élément' $false; return }
        if ($r.Parts -contains 'Apps' -and -not $r.Apps.Count) { $r.Parts = @($r.Parts | Where-Object { $_ -ne 'Apps' }) }
        if ($r.Parts -contains 'Folders' -and -not $r.Folders.Count) { $r.Parts = @($r.Parts | Where-Object { $_ -ne 'Folders' }) }
        if ($d.Mode -eq 'Save' -and -not $r.Dest) { Show-Toast 'Choisir la destination de la sauvegarde' $false; return }
        if ($d.Mode -eq 'Save') {
            $bad = Get-CfgDestIssue $r.Dest @(Get-CfgSourcePath @($r.Folders)) $env:SystemDrive
            if ($bad -eq 'inside') { Show-Info 'Cette destination est dans un dossier à sauvegarder. Choisir une clé USB, un disque externe ou un partage réseau.' 'Warn'; return }
            if ($bad -eq 'system' -and -not (Confirm-Action "Cette destination est sur le disque de Windows ($env:SystemDrive) : la sauvegarde sera effacée si Windows est réinstallé.`n`nSauvegarder quand même ici ?")) { return }
        }
        $d.Res = $r; $d.Win.Close()
    })
    Update-CfgSum
    [void]$dlg.ShowDialog()
    $res = $u.Res; $CfgUI.D = $null
    $res
}
# cases et grilles de la fenêtre : même style partout, 2 colonnes de largeur fixe, une ligne par nom (coupé avec « ... »,
# nom complet au survol) : lignes de hauteur égale et colonnes alignées (avant : grille uniforme, hauteur de ligne prise
# sur l'élément le plus haut, décalages entre les listes)
# case « Dossiers personnels » et cases des dossiers toujours d'accord : décochée = aucun dossier ; cochée = au moins un
function Sync-CfgFolderCheck([bool]$FromPart) {
    $d = $CfgUI.D; if (-not $d -or -not $d.Checks.Contains('Folders')) { return }
    $p = $d.Checks['Folders']; $n = @($d.Fold.Values | Where-Object { $_.IsChecked }).Count
    if (-not $FromPart) { $p.IsChecked = $n -gt 0 }
    elseif (-not $p.IsChecked) { foreach ($c in $d.Fold.Values) { $c.IsChecked = $false } }
    elseif (-not $n) { foreach ($k in $d.Fold.Keys) { $d.Fold[$k].IsChecked = ($d.Mode -eq 'Restore' -or $CfgFolders["$k"][1]) } }
}
function New-CfgCheck {
    New-CheckBox $null $false
}
function New-CfgLabel([string]$Text) {
    $t = New-Text (($Text -replace '\s+', ' ').Trim()); $t.TextWrapping = 'NoWrap'; $t.ToolTip = $t.Text; $t.VerticalAlignment = 'Center'; $t
}
# largeur de colonne = élément le plus large (noms jamais coupés), recalculée à chaque ajout ; toutes les grilles de la
# fenêtre ont la même largeur de colonne (colonnes alignées d'une liste à l'autre)
function New-CfgGrid { $g = [Windows.Controls.WrapPanel]::new(); $g.ItemHeight = 28; $g.Add_Loaded({ Update-CfgGridWidth }); if ($CfgUI.D) { if (-not $CfgUI.D.Grids) { $CfgUI.D.Grids = [Collections.Generic.List[object]]::new() }; $CfgUI.D.Grids.Add($g) }; $g }
function Update-CfgGridWidth {
    $d = $CfgUI.D; if (-not $d -or -not $d.Grids) { return }
    $w = [double]200
    foreach ($g in $d.Grids) { foreach ($c in $g.Children) { $c.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); if ($c.DesiredSize.Width -gt $w) { $w = $c.DesiredSize.Width } } }
    foreach ($g in $d.Grids) { $g.ItemWidth = [math]::Ceiling($w + 8) }
}
# ---- Analyse des logiciels hors winget et Microsoft Store, faite une fois en arrière-plan après chaque inventaire des
# logiciels (tâche SoftExtra) et enregistrée avec lui (logiciels-installeurs.json) : la fenêtre de sauvegarde ne fait que
# lire le résultat. Pour chaque logiciel :
#  1. catalogues : nom réduit à son nom de base, recherche par nom exact puis par contenu dans winget puis le Microsoft
#     Store, choix du paquet (nom identique, identifiant qui termine le nom, déclinaison de langue) ; trouvé = réinstallable ;
#     composant d'un autre logiciel (service de mise à jour, complément, base de compatibilité) écarté ;
#  2. installeur d'origine : BundleCachePath (Package Cache), source MSI enregistrée par Windows Installer, copie MSI
#     gardée par Windows seulement si elle est complète, dossier d'installation d'origine, puis .exe / .msi du même nom dans
#     Téléchargements, Bureau, Documents, OneDrive et Package Cache (3 niveaux) ;
#  3. lien public direct déclaré par l'éditeur (adresse https d'un .exe / .msi), site de l'éditeur pour la liste affichée
#     après la restauration. Logiciels déjà analysés : repris tels quels (installeur trouvé : présence revérifiée).
$SoftExtraFile = Join-Path (Get-LogPath 'Etat') 'logiciels-installeurs.json'
$Sync.SoftExtra = [hashtable]::Synchronized(@{})
try { if (Test-Path -LiteralPath $SoftExtraFile) { $j = Get-Content -LiteralPath $SoftExtraFile -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $Sync.SoftExtra[$p.Name] = ConvertTo-StateTable $p.Value } } } catch { Write-Ignored 'Lecture de l''analyse des logiciels' $_ }
$CfgScanComp = '(?i)(maintenance service|update service|updater|add-in|add in|complément|fix database|launcher ?service|helper|redistributable|runtime)'
# logiciels de l'inventaire ni winget ni Microsoft Store (classiques, hors composants de Windows et pilotes)
function Get-CfgOtherName {
    @(foreach ($a in @($Sync.WgResult.Apps)) {
        $id = "$($a.Id)"
        if (-not ("$($a.Src)" -eq 'winget' -and $id -and $id -notmatch '^(MSIX|ARP)\\') -and "$($a.Name)" -and $id -notmatch '^MSIX\\' -and "$($a.Src)" -ne 'store' -and "$($a.Name)" -notmatch $CfgOtherSkip) { ("$($a.Name)" -replace '\s+', ' ').Trim() }
    }) | Select-Object -Unique
}
function Start-SoftExtra {
    if ($BgJobs.ContainsKey('SoftExtra') -or -not $Sync.WgResult) { return }
    $todo = @(Get-CfgOtherName | Where-Object { $x = $Sync.SoftExtra[$_]; -not $x -or "$($x.Kind)" -eq 'err' -or "$($x.How)" -eq 'installeur trouvé sur ce PC' -or ("$($x.File)" -and -not [IO.File]::Exists("$($x.File)")) })
    if (-not $todo.Count) { return }
    $Sync.SoftExtraIn = $todo; $Sync.SoftExtraComp = $CfgScanComp; $Sync.CfgScanComp = $CfgScanComp; $Sync.SoftExtraTot = $todo.Count; $Sync.SoftExtraIdx = 0; $Sync.SoftExtraCur = ''
    $Sync.SoftExtraProf = $UserProfilePath; $Sync.SoftExtraSid = $UserSid
    Write-FileLog ('Analyse des logiciels hors winget et Microsoft Store : {0} à analyser.' -f $todo.Count) 'APP'
    Start-BgJob 'SoftExtra' $SoftExtraScript
    if ($CfgUI.D -and $CfgUI.D.OtherRows) { Start-CfgProgress }
}
$SoftExtraScript = @'
function Get-NormName([string]$N) { ($N.ToLower() -replace '[^a-z0-9]', '') }
function Get-BaseName([string]$N) {
    $t = $N -replace '\((x64|x86|amd64|arm64|64[- ]?bits?|32[- ]?bits?)[^)]*\)', '' -replace '\b(x64|x86|amd64|arm64|64[- ]?bit|32[- ]?bit)\b', ''
    $t = $t -replace '\s+v?\d+([._]\d+)+\S*.*$', '' -replace '\s+(version|release)\s+\d.*$', '' -replace '\s+\(\s*\)', '' -replace '\s+-\s+[\p{L}]{2,}(-[\p{L}]{2,})?$', '' -replace '\s+(release|version)$', '' -replace '[\s\-_,]+$', ''
    $t.Trim()
}
function Get-NameWord([string]$N) { @(($N -replace '\(.*?\)', '' -replace '\s+v?\d+([._]\d+)+.*$', '') -split '[^\p{L}\p{N}]+' | Where-Object { $_.Length -ge 3 -and $_ -notmatch '^(the|and|for|microsoft|windows|version|setup|installer|install|by|de|du|la|le)$' }) }
function ConvertTo-PackedGuid([string]$G) {
    $g = $G.Trim('{}').Replace('-', ''); if ($g.Length -ne 32) { return '' }
    $rev = { param($t) -join ($t.ToCharArray()[($t.Length - 1)..0]) }
    $o = (& $rev $g.Substring(0, 8)) + (& $rev $g.Substring(8, 4)) + (& $rev $g.Substring(12, 4))
    for ($i = 16; $i -lt 32; $i += 2) { $o += (& $rev $g.Substring($i, 2)) }
    $o
}
# .msi utilisable seul : chaque cabinet du Media est intégré (« #nom ») et présent dans le fichier
function Test-MsiComplete([string]$Path) {
    try {
        $wi = New-Object -ComObject WindowsInstaller.Installer
        $db = $wi.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $wi, @($Path, 0))
        $cabs = @(); $v = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @('SELECT `Cabinet` FROM `Media`')); [void]$v.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $v, $null)
        while ($rec = $v.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $v, $null)) { $cabs += "$($rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1))" }
        if (-not $cabs.Count -or @($cabs | Where-Object { $_ -and $_ -notlike '#*' }).Count) { return $false }
        $st = @(); $v2 = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @('SELECT `Name` FROM `_Streams`')); [void]$v2.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $v2, $null)
        while ($rec = $v2.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $v2, $null)) { $st += "$($rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, 1))" }
        foreach ($c in @($cabs | Where-Object { $_ })) { if ($st -notcontains $c.Substring(1)) { return $false } }
        $true
    } catch { $false }
}
$out = $Sync.SoftExtra; $prof = "$($Sync.SoftExtraProf)"
$wgOk = $true; try { Import-Module Microsoft.WinGet.Client -ErrorAction Stop } catch { $wgOk = $false }
# entrées de désinstallation indexées par nom
$arp = @{}
foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', "Registry::HKEY_USERS\$($Sync.SoftExtraSid)\Software\Microsoft\Windows\CurrentVersion\Uninstall") {
    foreach ($e in @(Get-ChildItem $k -ErrorAction SilentlyContinue)) { $p = Get-ItemProperty $e.PSPath -ErrorAction SilentlyContinue; if ($p.DisplayName) { $arp["$($p.DisplayName)".Trim().ToLower()] = @{ P = $p; Key = $e.PSChildName } } }
}
# fichiers candidats (une seule lecture des dossiers)
$files = [Collections.Generic.List[string]]::new()
$roots = @((Join-Path $prof 'Downloads'), (Join-Path $prof 'Desktop'), (Join-Path $prof 'Documents'), (Join-Path $env:ProgramData 'Package Cache'), (Join-Path $prof 'OneDrive'))
foreach ($r in $roots) {
    if (-not [IO.Directory]::Exists($r)) { continue }
    $q = [Collections.Generic.Queue[object]]::new(); $q.Enqueue(@($r, 0))
    while ($q.Count) {
        $it = $q.Dequeue()
        try {
            foreach ($f in [IO.Directory]::GetFiles($it[0])) { if ($f -match '(?i)\.(exe|msi)$') { $files.Add($f) } }
            if ($it[1] -lt 3) { foreach ($d in [IO.Directory]::GetDirectories($it[0])) { if (-not ([IO.File]::GetAttributes($d) -band [IO.FileAttributes]::ReparsePoint)) { $q.Enqueue(@($d, $it[1] + 1)) } } }
        } catch { $null = $_ }
    }
}
foreach ($n in @($Sync.SoftExtraIn)) {
    $Sync.SoftExtraCur = $n; $Sync.SoftExtraIdx++
    if ($n -match $Sync.CfgScanComp) { $out[$n] = @{ Kind = 'comp' }; continue }
    # noms commerciaux sans paquet du même nom : Microsoft 365 Apps / Office (Click-to-Run) = paquet Microsoft.Office
    if ($n -match '(?i)^Microsoft (365 Apps|Office (365|Professionnel|Professional|Famille|Home|Standard))') { $out[$n] = @{ Kind = 'found'; Id = 'Microsoft.Office'; Name = 'Microsoft 365 Apps'; Source = 'winget' }; continue }
    $base = Get-BaseName $n; $nb = Get-NormName $base
    $res = $null
    foreach ($src in $(if ($wgOk -and $nb.Length -ge 3) { @('winget', 'msstore') } else { @() })) {
        $c = @(); try { $c = @(Find-WinGetPackage -Name $base -Source $src -MatchOption EqualsCaseInsensitive -ErrorAction Stop) } catch { $null = $_ }
        if (-not $c.Count) { try { $c = @(Find-WinGetPackage -Query $base -Source $src -Count 30 -ErrorAction Stop) } catch { $null = $_ } }
        # nom du paquet identique au nom de base (« Microsoft 365 Apps for business » / « Microsoft 365 Apps for business »),
        # ou contenu dans un sens ou l'autre quand un seul paquet correspond
        $hit = @($c | Where-Object { (Get-NormName (Get-BaseName "$($_.Name)")) -eq $nb })
        if (-not $hit.Count) { $hit = @($c | Where-Object { $p = Get-NormName (Get-BaseName "$($_.Name)"); $p.Length -ge 4 -and ($nb.StartsWith($p) -or $p.StartsWith($nb)) }); if ($hit.Count -gt 1) { $hit = @() } }
        if ($hit.Count -gt 1) {
            $all = $hit
            $hit = @($all | Where-Object { (Get-NormName ("$($_.Id)" -split '\.')[-1]) -eq $nb })
            if (-not $hit.Count) { $hit = @($all | Where-Object { $s = Get-NormName ("$($_.Id)" -split '\.')[-1]; $s.Length -ge 3 -and $nb.EndsWith($s) }) }
            if ($hit.Count -eq 1 -and $n -match '\((?:[^)]*\s)?([a-z]{2}(?:-[A-Za-z]{2})?)\)\s*$') { $lid = "$($hit[0].Id).$($Matches[1])"; $loc = @($all | Where-Object { "$($_.Id)" -ieq $lid }); if ($loc.Count -eq 1) { $hit = $loc } }
            if ($hit.Count -gt 1) { $hit = @($hit | Sort-Object { "$($_.Id)".Length } | Select-Object -First 1) }
        }
        if ($hit.Count -eq 1) { $res = @{ Kind = 'found'; Id = "$($hit[0].Id)"; Name = "$($hit[0].Name)"; Source = $src }; break }
    }
    if ($res) { $out[$n] = $res; continue }
    $o = @{ File = ''; How = ''; Site = ''; Url = '' }
    $a = $arp[$n.Trim().ToLower()]
    if ($a) {
        $p = $a.P
        $o.Site = "$(@($p.URLUpdateInfo, $p.URLInfoAbout, $p.HelpLink) | Where-Object { "$_" -match '^https?://' } | Select-Object -First 1)"
        # lien public direct déclaré par l'éditeur (adresse https d'un .exe / .msi) : téléchargé à la restauration
        $o.Url = "$(@($p.URLUpdateInfo, $p.URLInfoAbout, $p.HelpLink, $p.DownloadUrl) | Where-Object { "$_" -match '^https://\S+\.(exe|msi)(\?\S*)?$' } | Select-Object -First 1)"
        if ("$($p.BundleCachePath)" -and [IO.File]::Exists("$($p.BundleCachePath)")) { $o.File = "$($p.BundleCachePath)"; $o.How = 'installeur gardé dans Package Cache' }
        if (-not $o.File -and $a.Key -match '^\{[0-9A-Fa-f-]{36}\}$') {
            $pg = ConvertTo-PackedGuid $a.Key
            $sl = "HKLM:\SOFTWARE\Classes\Installer\Products\$pg\SourceList"
            $pn = "$((Get-ItemProperty $sl -ErrorAction SilentlyContinue).PackageName)"
            if ($pn) { foreach ($v in @((Get-ItemProperty "$sl\Net" -ErrorAction SilentlyContinue).PSObject.Properties | Where-Object { $_.Name -match '^\d+$' })) { $c = Join-Path ([Environment]::ExpandEnvironmentVariables("$($v.Value)")) $pn; if ([IO.File]::Exists($c)) { $o.File = $c; $o.How = 'installeur MSI d''origine'; break } } }
            if (-not $o.File) {
                foreach ($u in @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData' -ErrorAction SilentlyContinue)) {
                    $lp = "$((Get-ItemProperty "$($u.PSPath)\Products\$pg\InstallProperties" -ErrorAction SilentlyContinue).LocalPackage)"
                    if ($lp -and [IO.File]::Exists($lp)) { if (Test-MsiComplete $lp) { $o.File = $lp; $o.How = 'copie MSI complète gardée par Windows' }; break }
                }
            }
        }
        if (-not $o.File -and "$($p.InstallSource)" -and [IO.Directory]::Exists("$($p.InstallSource)")) {
            $c = @([IO.Directory]::GetFiles("$($p.InstallSource)") | Where-Object { $_ -match '(?i)\.(msi|exe)$' -and $_ -notmatch '(?i)unins' })
            if ($c.Count -eq 1) { $o.File = $c[0]; $o.How = 'dossier d''installation d''origine' }
        }
    }
    if (-not $o.File) {
        $w = @(Get-NameWord $n)
        if ($w.Count) {
            # nom de fichier contenant les mots du logiciel (tous, sinon le plus long), le plus récent ; désinstalleurs écartés
            $sure = $true; $c = @($files | Where-Object { $fn = [IO.Path]::GetFileName($_) -replace '[^\p{L}\p{N}]', ''; $fn -notmatch '(?i)^unins' -and @($w | Where-Object { $fn -notmatch [regex]::Escape($_) }).Count -eq 0 })
            if (-not $c.Count) { $lw = @($w | Sort-Object Length -Descending)[0]; if ($lw.Length -ge 5) { $sure = $false; $c = @($files | Where-Object { ([IO.Path]::GetFileName($_) -replace '[^\p{L}\p{N}]', '') -match [regex]::Escape($lw) -and [IO.Path]::GetFileName($_) -notmatch '(?i)^unins' }) } }
            if ($c.Count) { $o.File = @($c | Sort-Object { [IO.File]::GetLastWriteTime($_) } -Descending)[0]; $o.How = $(if ($sure) { 'trouvé par son nom sur ce PC' } else { 'nom approchant : à vérifier' }) }
        }
    }
    $o.Kind = $(if ($wgOk) { 'none' } else { 'err' }); $out[$n] = $o
}
'@
$BgJobDone['SoftExtra'] = {
    try { $o = @{}; foreach ($k in @($Sync.SoftExtra.Keys)) { $o[$k] = $Sync.SoftExtra[$k] }; Write-FileAtomic $SoftExtraFile (ConvertTo-Json -InputObject $o -Depth 4) } catch { Write-Ignored 'Enregistrement de l''analyse des logiciels' $_ }
    if ($CfgUI.D -and $CfgUI.D.OtherRows) { Update-CfgOtherRow }
}
# en-tête de la liste : avancement de l'analyse si elle tourne, sinon bilan
function Update-CfgOtherHead {
    $d = $CfgUI.D; if (-not $d -or -not $d.OtherHead) { return }
    $n = $d.OtherRows.Count
    $tot = [math]::Max(1, [int]$Sync.SoftExtraTot); $i = [int]$Sync.SoftExtraIdx
    $d.OtherHead.Text = $(if ($BgJobs.ContainsKey('SoftExtra')) { 'Analyse des logiciels hors winget et Microsoft Store : {0} %  ({1}/{2}){3}' -f [int](100 * $i / $tot), $i, $tot, $(if ("$($Sync.SoftExtraCur)") { '  ·  ' + $Sync.SoftExtraCur } else { '' }) }
                          else { $k = @($d.OtherRows.Values | Where-Object { $_.Src }).Count
                                 'Hors winget et Microsoft Store ({0}) : {1} avec installeur ou lien, installés en un clic à la restauration{2}' -f $n, $k, $(if ($d.Comp) { ' ({0} {1} avec d''autres logiciels, non listés)' -f $d.Comp, (Get-Plural $d.Comp 'composant installé' 'composants installés') } else { '' }) })
}
function Start-CfgProgress {
    if (-not $CfgUI.ScanTimer) { $CfgUI.ScanTimer = [Windows.Threading.DispatcherTimer]::new(); $CfgUI.ScanTimer.Interval = [TimeSpan]::FromMilliseconds(500); $CfgUI.ScanTimer.Add_Tick({ if ($CfgUI.D -and $BgJobs.ContainsKey('SoftExtra')) { Update-CfgOtherHead } else { $CfgUI.ScanTimer.Stop() } }) }
    $CfgUI.ScanTimer.Start(); Update-CfgOtherHead
}
# lignes « hors winget » remplies depuis l'analyse : trouvé dans un catalogue = passé dans les réinstallables (sans doublon),
# composant = retiré, sinon installeur / lien / site de l'éditeur
function Update-CfgOtherRow {
    $d = $CfgUI.D; if (-not $d -or -not $d.OtherRows) { return }
    $nf = 0
    foreach ($n in @($d.OtherRows.Keys)) {
        $t = $d.OtherRows[$n]; $x = $Sync.SoftExtra[$n]
        if (-not $x) { continue }
        switch ("$($x.Kind)") {
            'found' {
                $d.OtherRows.Remove($n); [void]$d.OtherGrid.Children.Remove($t.Row); $d.Others = @($d.Others | Where-Object { $_ -ne $n })
                $nn = ("$($x.Name)" -replace '\(.*?\)', '').ToLower() -replace '[^a-z0-9]', ''
                if (@($d.Apps | Where-Object { "$($_.A.Id)" -eq "$($x.Id)" -or (("$($_.A.Name)" -replace '\(.*?\)', '').ToLower() -replace '[^a-z0-9]', '') -eq $nn }).Count -or -not $d.AutoGrid) { continue }
                $a = @{ Id = "$($x.Id)"; Name = $(if ($x.Source -eq 'msstore') { "$($x.Name)" } else { $n }); Source = $(if ($x.Source -eq 'msstore') { 'msstore' } else { 'winget' }); Note = 'trouvée dans le catalogue : ' + "$($x.Name)" }
                $cb = New-CfgCheck; $cb.IsChecked = $true; $cb.Margin = New-Thickness 0 0 12 0
                $cb.Content = New-CfgLabel (Get-CfgAppLabel $a); $cb.Content.ToolTip = $null; $cb.ToolTip = "$n`n$($a.Note)"
                $cb.Add_Click({ Update-CfgSum })
                [void]$d.AutoGrid.Children.Add($cb); $d.Apps.Add(@{ Cb = $cb; A = $a }); $nf++
            }
            'comp' { $d.OtherRows.Remove($n); [void]$d.OtherGrid.Children.Remove($t.Row); $d.Others = @($d.Others | Where-Object { $_ -ne $n }); $d.Comp++ }
            default {
                $t.Site = "$($x.Site)"
                if ("$($x.File)" -and [IO.File]::Exists("$($x.File)")) { $t.File = "$($x.File)"; $t.How = "$($x.How)" } elseif ("$($x.Url)") { $t.Url = "$($x.Url)" }
                $t.Searched = $true; Update-CfgManualRow $t
            }
        }
    }
    if ($nf -and $d.AutoGrid) { $kids = @($d.AutoGrid.Children | Sort-Object { "$($_.Content.Text)" }); $d.AutoGrid.Children.Clear(); foreach ($k in $kids) { [void]$d.AutoGrid.Children.Add($k) } }
    Update-CfgGridWidth; Update-CfgOtherHead; Update-CfgSum
}
# libellé d'une application : identifiant winget (Mozilla.Firefox) ; Microsoft Store : nom de l'application suivi de
# « (Store) », son identifiant (9NKSQGP7F2NH) ne disant rien (au survol seulement). Sert aussi au tri des listes.
function Get-CfgAppLabel($A) { if ("$($A.Source)" -eq 'msstore') { "$($A.Name) (Store)" } else { "$($A.Id)" } }
function New-CfgManualRow([string]$Name, $Panel) {
    $d = $CfgUI.D
    $row = [Windows.Controls.DockPanel]::new(); $row.Margin = New-Thickness 0 2 0 2; $row.LastChildFill = $true
    $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; [Windows.Controls.DockPanel]::SetDock($bp, 'Right')
    $m = @{ Name = $Name; Row = $row; Msi = ''; File = ''; Url = ''; Fichier = ''; Src = ''; Site = ''; How = ''; User = $false; Searched = $false }
    $cb = New-CfgCheck; $cb.Margin = New-Thickness 0 0 10 0; $cb.Add_Click({ Update-CfgSum }); [Windows.Controls.DockPanel]::SetDock($cb, 'Left')
    $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'
    $t1 = New-CfgLabel $Name; [void]$sp.Children.Add($t1)
    $t2 = New-Text '' 'Muted'; $t2.TextWrapping = 'Wrap'; [void]$sp.Children.Add($t2)
    $m.Cb = $cb; $m.Info = $t2; $m.Searched = ($d.Mode -eq 'Restore')
    if ($d.Mode -eq 'Restore' -and $d.ManSaved -and $d.ManSaved.ContainsKey($Name)) {
        $sv = $d.ManSaved[$Name]; $m.Fichier = "$($sv.Fichier)"; $m.Url = "$($sv.Url)"; $m.Site = "$($sv.Site)"; $m.Searched = $true
    }
    [void]$row.Children.Add($bp); [void]$row.Children.Add($cb); [void]$row.Children.Add($sp)
    [void]$Panel.Children.Add($row)
    Update-CfgManualRow $m
    $m
}
function Update-CfgManualRow($M) {
    $was = [bool]$M.Src
    $M.Src = $(if ($M.Msi) { 'msi' } elseif ($M.File) { 'file' } elseif ($M.Fichier) { 'saved' } elseif ($M.Url) { 'url' } else { '' })
    $M.Info.Text = switch ($M.Src) {
        'msi'   { 'Installeur joint à la sauvegarde : ' + $M.Msi }
        'file'  { 'Installeur joint à la sauvegarde ({0}) : {1}' -f $(if ($M.How) { $M.How } else { 'choisi' }), $M.File }
        'saved' { 'Installeur dans la sauvegarde : ' + [IO.Path]::GetFileName($M.Fichier) + ' (installé en un clic)' }
        'url'   { 'Lien public de l''éditeur, téléchargé et installé à la restauration : ' + $M.Url }
        default { $(if (-not $M.Searched) { $(if ($BgJobs.ContainsKey('SoftExtra')) { 'analyse en cours...' } else { 'pas encore analysé : fait avec la prochaine recherche des mises à jour des logiciels' }) } else { 'Ni installeur sur ce PC ni lien public : listé dans le fichier affiché après la restauration' + $(if ($M.Site) { ' (site de l''éditeur : ' + $M.Site + ')' } else { '' }) }) }
    }
    # case cochée seulement quand la ligne devient installable (avant : recochée à chaque passage, un choix « décoché » fait
    # pendant l'analyse était annulé à la fin de la tâche SoftExtra et l'installeur joint à la sauvegarde)
    $M.Cb.IsEnabled = [bool]$M.Src
    if (-not $M.Src) { $M.Cb.IsChecked = $false } elseif (-not $was) { $M.Cb.IsChecked = $M.How -ne 'nom approchant : à vérifier' }
    Update-CfgOtherHead; Update-CfgSum
}
function Get-CfgSelection {
    $d = $CfgUI.D
    @{ Parts = @($d.Checks.Keys | Where-Object { $d.Checks[$_].IsChecked }); Apps = @($d.Apps | Where-Object { $_.Cb.IsChecked } | ForEach-Object { $_.A })
       Folders = @($d.Fold.Keys | Where-Object { $d.Fold[$_].IsChecked }); Dest = $(if ($d.Dest.Tag) { '' } else { "$($d.Dest.Text)" }); Others = @($d.Others)
       Manual = @(if ($d.OtherRows) { foreach ($m in $d.OtherRows.Values) { @{ Name = $m.Name; Msi = $m.Msi; File = $m.File; Url = $m.Url; Fichier = $m.Fichier; Site = $m.Site; Install = [bool]($m.Src -and $m.Cb.IsChecked) } } }) }
}
# 2.0 b20 : espace libre du volume de destination (lecteur local ou clé ; partage réseau : rien affiché)
# Format-SizeUi : Format-Size n'existe que dans le script des tâches (avant : erreur ignorée, espace libre jamais affiché)
function Get-CfgFreeText([string]$Path) {
    if (-not $Path -or $Path -like '\\*') { return '' }
    try { $dr = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Path)); if (-not $dr.IsReady) { return '' }; '{0} libres sur {1}' -f (Format-SizeUi $dr.AvailableFreeSpace), (Format-SizeUi $dr.TotalSize) }
    catch { Write-Ignored 'Espace libre de la destination' $_; '' }
}
function Update-CfgDestFree {
    $d = $CfgUI.D; if (-not $d -or -not $d.DestFree) { return }
    if (-not "$($d.Dest.Text)") { $d.Dest.Text = 'Aucun dossier choisi' ; $d.Dest.Tag = 'vide' } else { $d.Dest.Tag = $null }
    $t = $(if ($d.Dest.Tag) { '' } else { Get-CfgFreeText "$($d.Dest.Text)" })
    $d.DestFree.Text = $t; $d.DestFree.Visibility = $(if ($t) { 'Visible' } else { 'Collapsed' })
}
function Update-CfgSum {
    $d = $CfgUI.D; if (-not $d) { return }
    $r = Get-CfgSelection
    $d.Sum.Text = '{0} {1} sur {2}{3}' -f $r.Parts.Count, (Get-Plural $r.Parts.Count 'élément coché' 'éléments cochés'), $d.Checks.Count, $(if ($d.Checks.Contains('Apps')) { '  ·  {0} {1}' -f ($r.Apps.Count + @($r.Manual | Where-Object { $_.Install }).Count), (Get-Plural ($r.Apps.Count + @($r.Manual | Where-Object { $_.Install }).Count) 'application' 'applications') } else { '' })
}

# ---- Sauvegarde de ce PC
function Show-CfgSave {
    if ($Sync.Running) { Show-Info 'Une tâche est en cours : sauvegarder une fois terminée.'; return }
    $r = Show-CfgDialog 'Save' $null 'Sauvegarder ma configuration' "Compte sauvegardé : $UserName ($UserProfilePath). Cocher ce qu'il faut garder pour le remettre sur ce PC ou un autre (bouton Restaurer une configuration)."
    if (-not $r) { return }
    $p = New-CfgBackupParam $r $r.Dest $false
    if (-not $p) { return }
    [void](Request-Run @{ Kind = 'Worker'; Ids = @('CfgBackup'); Params = @{ Cfg = $p }; Label = 'Sauvegarde de la configuration' })
}
# paramètres de la tâche CfgBackup : données de l'interface lues ici, fichiers copiés par la tâche
function New-CfgBackupParam($R, [string]$Dest, [bool]$Exact) {
    $ui = Get-CfgUiData
    @{ Dest = $Dest; Exact = $Exact; Parts = @($R.Parts); Sid = $UserSid; Version = $AppVersion; Folders = @($R.Folders)
       Reglages = $(if ($R.Parts -contains 'Reglages') { $ui.Reglages } else { [ordered]@{} })
       Interface = $(if ($R.Parts -contains 'Interface') { $ui.Interface } else { $null })
       OngletsMasques = $(if ($R.Parts -contains 'Interface') { $ui.OngletsMasques } else { @() }); CartesMasquees = $(if ($R.Parts -contains 'Interface') { $ui.CartesMasquees } else { @() })
       Apps = $(if ($R.Parts -contains 'Apps') { @($R.Apps | ForEach-Object { @{ Id = $_.Id; Name = $_.Name; Source = $_.Source } }) } else { @() }); Others = @($R.Others)
       Manual = $(if ($R.Parts -contains 'Apps') { @($R.Manual) } else { @() })
       Exe = $(if ($R.Parts -contains 'Self' -or $Exact) { Get-SelfExe } else { '' }) }
}
# verdict de la sauvegarde : complète, incomplète (éléments nommés), interrompue ou non faite. Avant : « Sauvegarde
# terminée » dans tous les cas, alors que l'étape suivante est souvent la réinstallation de Windows
function Get-CfgVerdict([bool]$Done, [bool]$Stop, [string[]]$Miss, [bool]$Usb) {
    $m = @($Miss | Where-Object { $_ }); $end = 'Ne pas réinstaller Windows avant d''avoir refait la sauvegarde ou copié ces éléments à la main.'
    if (-not $Done) { return @{ State = 'error'; Open = $false; Short = 'non faite'; Text = "La sauvegarde n'a pas été faite.`n`nDétail dans le Journal. Ne pas réinstaller Windows avant de l'avoir refaite." } }
    if (-not $Stop -and -not $m.Count) { return @{ State = 'ok'; Open = $true; Short = 'complète'; Text = '' } }
    $l = (@($m | Select-Object -First 10 | ForEach-Object { '- ' + $_ }) + $(if ($m.Count -gt 10) { '- ... (suite dans le Journal)' })) -join "`n"
    if ($Stop) { return @{ State = 'warn'; Open = $true; Short = 'interrompue'; Text = "Sauvegarde interrompue : elle est incomplète.$(if ($l) { "`n`nDéjà signalé :`n$l" })`n`n$end" } }
    @{ State = 'warn'; Open = $true; Short = "incomplète ($($m.Count))"; Text = "$(if ($Usb) { 'Clé USB prête, mais la sauvegarde qu''elle contient est incomplète.' } else { 'Sauvegarde incomplète.' })`n`nÀ savoir :`n$l`n`n$end" }
}
# fin de la sauvegarde (83-execution.ps1) : dossier ouvert
function Complete-CfgBackup {
    # clé d'installation reconnue aux paramètres de la tâche (avant : indicateur resté posé après une tâche refusée, la
    # sauvegarde suivante annonçait « Clé USB prête »)
    $d = "$($Sync.CfgDone)"; $usb = [bool]$Sync.Params.Cfg.Exact
    $v = Get-CfgVerdict ([bool]($d -and [IO.Directory]::Exists($d))) ([bool]($Sync.CfgStop -or $Sync.Cancel -or $Sync.Aborted)) @($Sync.CfgMiss) $usb
    if ($v.State -ne 'ok') {
        Add-SessionEvent 'Configuration' 'Sauvegarde de la configuration' $v.Short $v.State
        $btn = @(@{ T = 'Fermer'; V = 'x'; C = $true }); if ($v.Open) { $btn = @(@{ T = 'Ouvrir le dossier'; V = 'open' }) + $btn }
        if ((Show-Dialog $v.Text 'Warn' $btn) -eq 'open') { Start-Process explorer.exe -ArgumentList "`"$d`"" }
        return
    }
    if ($usb) { Show-Info "Clé USB prête, avec la configuration à remettre.`n`nDémarrer le PC à installer sur la clé : à la 1re ouverture de session, Oliv_Maintenance s'ouvre et propose la restauration." 'Ok'; return }
    Add-SessionEvent 'Configuration' 'Sauvegarde de la configuration' $d 'ok'
    if ((Show-Dialog "Sauvegarde terminée.`n`n$d`n`nDétail dans le Journal. Pour la remettre : bouton Restaurer une configuration, puis choisir le fichier sauvegarde.json de ce dossier." 'Ok' @(@{ T = 'Ouvrir le dossier'; V = 'open' }, @{ T = 'Fermer'; V = 'x'; C = $true })) -eq 'open') { Start-Process explorer.exe -ArgumentList "`"$d`"" }
}

# ---- Restauration : sauvegarde.json (dossier de sauvegarde) ou configuration .json (format de Paramètres > Exporter)
function Show-CfgRestore([string]$File, $Deploy) {
    if ($Sync.Running) { Show-Info 'Une tâche est en cours : restaurer une fois terminée.'; return }
    if (-not $File) {
        $o = [Microsoft.Win32.OpenFileDialog]::new(); $o.Title = 'Sauvegarde à restaurer : fichier sauvegarde.json du dossier de sauvegarde, ou configuration .json'
        $o.Filter = 'Sauvegarde ou configuration Oliv_Maintenance (*.json)|*.json'; $o.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if (-not $o.ShowDialog($Window)) { return }
        $File = $o.FileName
    }
    $man = try { Get-Content -LiteralPath $File -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { Show-Info "Fichier illisible.`n`n$($_.Exception.Message)" 'Error'; return }
    # ancien format (sauvegarde de l'onglet Système) : même chemin que l'importation de Paramètres
    if ("$($man.Application)" -ne 'Oliv_Maintenance') { if ("$($man.Type)" -like 'Oliv_Maintenance.*') { Import-PcConfig; return }; Show-Info 'Ce fichier n''est pas une sauvegarde Oliv_Maintenance.' 'Error'; return }
    $src = [IO.Path]::GetDirectoryName($File); $full = "$($man.Type)" -eq 'Sauvegarde'
    if ($full -and [IO.File]::Exists((Join-Path $src 'Oliv_Maintenance.exe'))) { $man | Add-Member -NotePropertyName Exe -NotePropertyValue $true -Force }
    # parties déjà remises en place lors d'un passage précédent : plus proposées (leur copie a été retirée du PC)
    if ($Deploy -and @($Deploy.Faits).Count) { $man.Parties = @(@($man.Parties) | Where-Object { @($Deploy.Faits) -notcontains $_ }) }
    if ($Deploy) { $man | Add-Member -NotePropertyName Deploy -NotePropertyValue $Deploy -Force }
    if (-not $AppsUI.Built) { try { New-AppsPage } catch { Write-Ignored 'Catalogue Applications' $_ } }
    if (-not $Sync.WgResult) { try { [void](Test-AppsInventoryReady) } catch { Write-Ignored 'Inventaire des applications' $_ } }
    $when = try { '{0:dd/MM/yyyy HH:mm}' -f [DateTime]$man.Date } catch { "$($man.Date)" }
    $intro = $(if ($Deploy) { "Préparé sur la clé USB depuis $($man.Poste) le $when. Vérifier les choix puis Restaurer : réglages tout de suite, puis fichiers, puis applications (winget attendu s'il n'est pas encore prêt sur ce PC tout juste installé)." }
               else { "Sauvegarde de $($man.Compte) sur $($man.Poste), $when. Restaurée pour $UserName sur ce PC." })
    $r = Show-CfgDialog 'Restore' $man $(if ($Deploy) { 'Remise en place après l''installation de Windows' } else { 'Restaurer une configuration' }) $intro
    if (-not $r) { return }
    Invoke-CfgRestore $man $src $r ([bool]$Deploy)
}
function Invoke-CfgRestore($Man, [string]$Src, $R, [bool]$Deploy) {
    $parts = @($R.Parts); $done = @()
    # 1. réglages et paramètres (interface) appliqués tout de suite
    if ($parts -contains 'Reglages') {
        $diff = @(Get-SnapshotDiff ([pscustomobject]@{ Values = $Man.Reglages }))
        if ($diff.Count) {
            Save-TweakSnapshot "Avant la configuration de $($Man.Poste)" @($diff | ForEach-Object { $_.Line })
            Invoke-TweakBatch $diff
            Update-ApplyButton
        }
        $done += "$($diff.Count) $(Get-Plural $diff.Count 'réglage modifié' 'réglages modifiés')"
    }
    if ($parts -contains 'Interface') {
        $tabs = @(@($Man.OngletsMasques) | Where-Object { $_ -and -not $HiddenTabs.Contains("$_") } | ForEach-Object { "$_" })
        $cards = @(@($Man.CartesMasquees) | Where-Object { $_ -and -not $HiddenCards.Contains("$_") } | ForEach-Object { "$_" })
        if ($tabs.Count) { foreach ($t in $tabs) { [void]$HiddenTabs.Add($t) }; Save-HiddenTab; Update-TabVisibility }
        if ($cards.Count) {
            foreach ($c in $cards) { [void]$HiddenCards.Add($c) }; Save-HiddenCard
            foreach ($pg in @($CardPages.Keys)) { try { Update-CardVisibility $pg } catch { Write-Ignored 'Restauration : cartes masquées' $_ } }
            try { Update-CardCount } catch { Write-Ignored 'Restauration : cartes masquées' $_ }
        }
        if ($Man.Interface) { Set-AppPref $Man.Interface }
        $done += 'paramètres de l''application'
    }
    # 2. l'application elle-même : exe stable dans ProgramData, raccourcis Bureau et menu Démarrer
    if ($parts -contains 'Self') {
        try { [void](Sync-StableExe); [void](New-DesktopShortcut); New-StartMenuShortcut; $done += 'Oliv_Maintenance installée (raccourcis)' }
        catch { Write-UiLog "Installation de l'application : $($_.Exception.Message)" 'WARN' }
    }
    Write-UiLog ('Configuration de {0} restaurée : {1}.' -f $Man.Poste, $(if ($done.Count) { $done -join ', ' } else { 'rien d''immédiat' })) 'OK'
    Add-SessionEvent 'Configuration' 'Restauration de la configuration' ($done -join ', ') 'ok'
    # 3. fichiers (tâche CfgRestore) puis applications (tâche AppInstall), dans la même exécution
    $files = @($parts | Where-Object { $CfgParts[$_][2] -eq 'file' })
    $soft = $(if ($parts -contains 'Apps') { @($R.Apps | ForEach-Object { ConvertTo-CfgSoftItem $_ }) } else { @() })
    $man = $(if ($parts -contains 'Apps') { @($R.Manual) } else { @() })
    $ids = @(); if ($files.Count -or $soft.Count -or $man.Count) { $ids += 'CfgRestore' }; if ($soft.Count) { $ids += 'AppInstall' }; if ($man.Count) { $ids += 'CfgManual' }
    if (-not $ids.Count) { Show-Toast 'Configuration restaurée'; return }
    $prm = @{ Cfg = @{ Src = $Src; Parts = $files; Sid = $UserSid; Deploy = $Deploy; Manual = $man; Tools = $AppToolsDir }; Soft = $soft }
    if ($soft.Count) {
        $AppsUI.Sel.Clear(); foreach ($a in $R.Apps) { if ($AppsUI.Tiles.ContainsKey("$($a.Id)")) { [void]$AppsUI.Sel.Add("$($a.Id)") } }
        foreach ($t in $AppsUI.Tiles.Values) { Set-AppTileLook $t }
    }
    [void](Request-Run @{ Kind = 'Worker'; Ids = $ids; Params = $prm; Label = 'Restauration de la configuration' })
    Show-Page 'Log'
}
function Save-AppConfig { Show-CfgSave }
function Restore-AppConfig { Show-CfgRestore }

# ---- Déploiement préparé sur la clé USB (fenêtre de la clé) : choix faits ici, écrits sur la clé après sa création
function Show-CfgDeployChoice {
    $r = Show-CfgDialog 'Deploy' $null 'À remettre après l''installation de Windows' 'Sauvegarde de ce PC copiée sur la clé avec Oliv_Maintenance. À la 1re ouverture de session sur le nouveau PC, l''application s''ouvre et propose la restauration avec ces choix. Applications : celles de ce PC et celles du catalogue cochées ici.'
    if (-not $r) { return }
    $UsbUI.Deploy = $r
    $UsbUI.DeployTxt.Text = '{0} {1}, {2} {3}' -f $r.Parts.Count, (Get-Plural $r.Parts.Count 'élément' 'éléments'), $r.Apps.Count, (Get-Plural $r.Apps.Count 'application' 'applications')
    $UsbUI.DeployOn.IsChecked = $true
}
# après la création de la clé : exe, choix et sauvegarde dans sources\$OEM$\$1\Oliv_Deploiement (copié dans C:\ par Windows)
function Start-CfgDeploy([string]$Root) {
    $r = $UsbUI.Deploy; if (-not $r -or -not $Root) { return $false }
    $dir = Join-Path $Root 'sources\$OEM$\$1\Oliv_Deploiement'
    try {
        [void][IO.Directory]::CreateDirectory($dir)
        $exe = Get-SelfExe
        if (-not $exe) { throw 'exe de l''application introuvable (lancée par le fichier .cmd) : lancer l''exe pour préparer le déploiement' }
        [IO.File]::Copy($exe, (Join-Path $dir 'Oliv_Maintenance.exe'), $true)
        $dep = [ordered]@{ Application = 'Oliv_Maintenance'; Type = 'Deploiement'; Date = (Get-Date).ToString('o'); Poste = $env:COMPUTERNAME; Etat = 'a faire'; Parts = @($r.Parts); Apps = @($r.Apps | ForEach-Object { "$($_.Id)" }) }
        [IO.File]::WriteAllText((Join-Path $dir 'deploiement.json'), (ConvertTo-Json -InputObject $dep -Depth 4), [Text.UTF8Encoding]::new($false))
        $p = New-CfgBackupParam $r (Join-Path $dir 'Sauvegarde') $true
        [void](Request-Run @{ Kind = 'Worker'; Ids = @('CfgBackup'); Params = @{ Cfg = $p }; Label = 'Sauvegarde de la configuration sur la clé USB' })
        Write-UiLog "Déploiement préparé sur la clé : $dir (sauvegarde en cours, détail dans le Journal)." 'APP'
        $true
    } catch { Write-UiLog "Déploiement sur la clé : $($_.Exception.Message)" 'ERROR'; Show-Info "Clé créée, mais déploiement non préparé.`n`n$($_.Exception.Message)" 'Error'; $false }
}
# 1er lancement sur le nouveau PC (exe lancé par FirstLogonCommands) : restauration proposée avec les choix de la clé
# Seulement si l'application a été lancée par l'exe de C:\Oliv_Deploiement (FirstLogonCommands) : tout compte peut créer un
# dossier à la racine de C:\, un C:\Oliv_Deploiement déposé par un compte standard ne doit pas faire proposer une
# restauration (installeurs compris) en administrateur à chaque lancement. Droits du dossier ensuite réservés aux
# administrateurs (même mise en conformité que le dossier de l'application, par handle, liens retirés), refus si elle échoue
# Restauration annulée ou en erreur : reproposée ensuite par l'exe installé (raccourcis, ouverture de session), seulement si le
# marqueur posé au premier passage dans le dossier protégé de l'application est là et si C:\Oliv_Deploiement a gardé ses droits.
# Avant : promise « au prochain lancement », mais l'exe de C:\Oliv_Deploiement n'est lancé qu'une fois
$CfgDeployMark = Join-Path $env:ProgramData 'Oliv_Maintenance\deploiement-en-attente.txt'
function Clear-CfgDeployMark { try { if ([IO.File]::Exists($CfgDeployMark)) { [IO.File]::Delete($CfgDeployMark) } } catch { Write-Ignored 'Déploiement : marqueur' $_ } }
function Test-CfgDeploy {
    $first = "$env:_OLIVM_EXE" -ieq (Join-Path $CfgDeployDir 'Oliv_Maintenance.exe')
    if (-not $first -and -not ($AppDirSafe -and "$env:_OLIVM_EXE" -ieq $StableExe -and [IO.File]::Exists($CfgDeployMark))) { return }
    $f = Join-Path $CfgDeployDir 'deploiement.json'; if (-not [IO.File]::Exists($f)) { if (-not $first) { Clear-CfgDeployMark }; return }
    $why = ''
    # dossier remplacé depuis le premier passage (droits perdus) : ignoré, jamais remis en conformité
    if (-not $first -and ((Test-PathLink $CfgDeployDir) -or -not (Get-DirAclState $CfgDeployDir))) { Clear-CfgDeployMark; Write-UiLog "Déploiement ignoré : droits de $CfgDeployDir modifiés." 'WARN'; return }
    try {
        if (Test-PathLink $CfgDeployDir) { $why = 'lien' }
        else { $bad = [_OlivM.AppDir]::Fix($CfgDeployDir); if ($bad) { $why = "$bad élément(s) non traité(s)" } elseif (-not (Get-DirAclState $CfgDeployDir)) { $why = 'droits non conformes' } }
    } catch { $why = $_.Exception.Message }
    if ($why) { Write-UiLog "Déploiement ignoré : droits de $CfgDeployDir non sécurisés ($why)." 'WARN'; return }
    $dep = try { Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null }
    if (-not $dep -or "$($dep.Etat)" -ne 'a faire') { Clear-CfgDeployMark; return }
    if ($AppDirSafe) { try { [IO.File]::WriteAllText($CfgDeployMark, $CfgDeployDir) } catch { Write-Ignored 'Déploiement : marqueur' $_ } }
    $man = Join-Path $CfgDeployDir 'Sauvegarde\sauvegarde.json'
    if (-not [IO.File]::Exists($man)) { Write-UiLog "Déploiement : sauvegarde absente de $CfgDeployDir." 'WARN'; return }
    # état laissé « a faire » tant que la restauration n'est pas terminée sans erreur (tâche CfgRestore) : reproposée au
    # lancement suivant si elle est annulée ou en erreur
    Write-UiLog "Déploiement préparé sur la clé USB trouvé ($CfgDeployDir) : restauration proposée." 'APP'
    Show-CfgRestore $man @{ Parts = @($dep.Parts); Apps = @($dep.Apps); Faits = @($dep.Faits | Where-Object { $_ }) }
}
