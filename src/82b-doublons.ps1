# ---------- Fichiers en double (Nettoyage) : lecteur entier ou dossier choisi, fichiers au contenu identique
# Inventaire (taille >= minimum choisi) groupé par taille, liens physiques ramenés à un nom, puis empreintes SHA-256 des 64 premiers Ko,
# des 64 derniers Ko et du contenu entier des fichiers encore candidats (code natif _OlivM.DupFind). Exclus du parcours d'un lecteur : Windows, Program Files,
# ProgramData, AppData, corbeille, points de restauration, node_modules, .git (supprimer un double à ces endroits casse un
# logiciel). Cochés d'avance : seulement les copies rangées dans les dossiers personnels, hors dossiers synchronisés (supprimer y vaut aussi
# en ligne) et hors dossier d'un logiciel ou d'un projet. Suppression : corbeille (opération de l'Explorateur), un fichier de chaque groupe toujours conservé.
$DupUI = @{}
$DupTypes = [ordered]@{
    All   = @{ T = 'Tout'; E = $null }
    Photo = @{ T = 'Photos'; E = @('.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tif', '.tiff', '.heic', '.heif', '.webp', '.raw', '.cr2', '.cr3', '.nef', '.arw', '.dng', '.orf', '.rw2', '.psd', '.svg', '.ico', '.avif', '.jxl') }
    Video = @{ T = 'Vidéos'; E = @('.mp4', '.mkv', '.avi', '.mov', '.wmv', '.m4v', '.mpg', '.mpeg', '.webm', '.flv', '.3gp', '.ts', '.m2ts', '.vob') }
    Music = @{ T = 'Musique'; E = @('.mp3', '.flac', '.wav', '.aac', '.m4a', '.ogg', '.opus', '.wma', '.alac', '.aiff') }
    Doc   = @{ T = 'Documents'; E = @('.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.odt', '.ods', '.odp', '.txt', '.rtf', '.csv', '.epub', '.md') }
    Arch  = @{ T = 'Archives'; E = @('.zip', '.rar', '.7z', '.tar', '.gz', '.bz2', '.xz', '.iso', '.img', '.vhd', '.vhdx', '.cab', '.msi', '.exe') }
}
$DupScanScript = @'
$q = $Sync.Dup
$skip = '(?i)^[A-Z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData|\$Recycle\.Bin|System Volume Information|Recovery|\$WinREAgent|\$Windows\.~BT|\$Windows\.~WS|\$SysReset)(\\|$)|\\AppData(\\|$)|\\node_modules(\\|$)|\\\.git(\\|$)'
# dossier choisi lui-même dans une zone exclue (AppData...) : parcouru sans exclusion
$useSkip = $q.Root -notmatch $skip
# inventaire natif (dossier illisible noté dans $q.Errs, une fois par motif)
$q.Seen = @{}
# emplacement d'un fichier : '' = dossier personnel (coché d'avance), sinon ce qui empêche de le cocher : 'cloud' (synchronisé),
# 'app' (dossier d'un logiciel ou d'un projet, un des dossiers entre le fichier et le dossier personnel), 'other' (ailleurs)
function Get-DupPlace([string]$P, [string[]]$Personal, [string[]]$Cloud, $Seen) {
    foreach ($c in $Cloud) { if ($c -and $P.StartsWith($c, [StringComparison]::OrdinalIgnoreCase)) { return 'cloud' } }
    $root = @($Personal | Where-Object { $_ -and $P.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) } | Sort-Object Length -Descending)[0]
    if (-not $root) { return 'other' }
    $d = [IO.Path]::GetDirectoryName($P)
    while ($d) {
        $top = ($d.TrimEnd('\') -ieq $root.TrimEnd('\'))
        if (-not $Seen.ContainsKey($d)) { $Seen[$d] = Test-DupAppFolder $d $top }
        if ($Seen[$d]) { return 'app' }
        if ($top) { break }
        $d = [IO.Path]::GetDirectoryName($d)
    }
    ''
}
# dossier d'un logiciel (programme ou bibliothèque dedans) ou d'un projet (dépôt, solution, paquet) ; dossier personnel lui-même
# (Téléchargements, Bureau : installeurs posés là) : projet seulement
function Test-DupAppFolder([string]$D, [bool]$Top) {
    try {
        foreach ($n in '.git', '.svn', '.hg', '.vs', '.idea', '.vscode', 'node_modules') { if ([IO.Directory]::Exists([IO.Path]::Combine($D, $n))) { return $true } }
        foreach ($f in [IO.Directory]::EnumerateFiles($D)) {
            $n = [IO.Path]::GetFileName($f)
            if ($n -match '(?i)\.(sln|slnx|[a-z]{2}proj|uproject|unity|xcworkspace)$|^(package\.json|pyproject\.toml|requirements\.txt|cargo\.toml|go\.mod|pom\.xml|build\.gradle(\.kts)?|composer\.json|cmakelists\.txt|makefile|\.gitignore)$') { return $true }
            if (-not $Top -and $n -match '(?i)\.(exe|dll|ocx|sys|msix|jar)$') { return $true }
        }
        return $false
    } catch { return $true }
}
$bySize = [_OlivM.DupFind]::List($q, $q.Root, [long]$q.Min, $(if ($useSkip) { $skip } else { '' }), $q.Ext)
$tot = [double]0; foreach ($k in $bySize.Keys) { $tot += [double]$k * $bySize[$k].Count }
$done = [double]0
# partage d'une liste par empreinte ; fichier illisible ou modifié pendant la lecture : écarté
$split = { param($List, [scriptblock]$Key)
    $m = @{}
    foreach ($x in $List) { if ($q.Cancel) { break }; try { $h = & $Key $x; if (-not $m[$h]) { $m[$h] = [Collections.Generic.List[object]]::new() }; $m[$h].Add($x) } catch { $null = $_ } }
    foreach ($v in $m.Values) { if ($v.Count -gt 1) { , $v } }
}
$groups = [Collections.Generic.List[object]]::new()
foreach ($sz in @($bySize.Keys | Sort-Object -Descending)) {
    if ($q.Cancel) { break }
    $q.Phase = 'Comparaison du contenu : {0:N0} %' -f $(if ($tot) { 100 * $done / $tot } else { 100 })
    $sl = [long]$sz
    # 1) deux noms du même fichier (liens physiques) : un seul gardé, rien à libérer en supprimant l'autre
    $ids = @{}; $uniq = @(foreach ($x in $bySize[$sz]) { $id = [_OlivM.DupFind]::FileId($x.P); if (-not $ids.ContainsKey($id)) { $ids[$id] = 1; $x } })
    if ($uniq.Count -lt 2) { $done += [double]$sz * $bySize[$sz].Count; continue }
    # 2) 64 premiers Ko, 3) 64 derniers Ko (vidéos et archives d'en-tête identique écartées sans tout lire), 4) contenu entier
    $parts = @(& $split $uniq { param($x) [_OlivM.DupFind]::Hash($x.P, 0, [Math]::Min($sl, 65536), $null) })
    if ($sl -gt 131072) { $parts = @(foreach ($pl in $parts) { & $split $pl { param($x) [_OlivM.DupFind]::Hash($x.P, $sl - 65536, 65536, $null) } }) }
    if ($sl -gt 65536) { $parts = @(foreach ($pl in $parts) { & $split $pl { param($x) [_OlivM.DupFind]::Hash($x.P, 0, -1, $q) } }) }
    foreach ($fl in $parts) { $groups.Add(@{ Size = [double]$sz; Files = @($fl | Sort-Object { $_.T }) }) }
    $done += [double]$sz * $bySize[$sz].Count
}
$q.Groups = @($groups | Sort-Object { $_.Size * ($_.Files.Count - 1) } -Descending)
# emplacement des fichiers des groupes affichés (300 au plus), lu ici : contenu des dossiers, hors du fil d'interface
$q.Phase = 'Emplacement des fichiers'
foreach ($g in @($q.Groups | Select-Object -First 300)) { if ($q.Cancel) { break }; $g.Place = @{}; foreach ($x in $g.Files) { $g.Place[$x.P] = Get-DupPlace $x.P @($q.Personal) @($q.Cloud) $q.Seen } }
$q.Done = $true
'@
$DupDelScript = @'
$q = $Sync.DupDel; $q.Ok = 0; $q.Freed = [double]0; $q.Fail = @(); $q.NoKeep = @()
foreach ($f in $q.Files) {
    if (-not (Test-Path -LiteralPath $f.P)) { continue }
    # un fichier gardé du groupe doit encore exister avec la même taille (déplacé, supprimé ou modifié depuis la recherche :
    # copie conservée, sinon plus aucun exemplaire hors de la corbeille)
    $keep = @($f.K | Where-Object { $fi = [IO.FileInfo]::new($_); $fi.Exists -and [double]$fi.Length -eq [double]$f.S })
    if (-not $keep.Count) { $q.NoKeep += $f.P; continue }
    $rc = [_OlivM.DirScan]::Delete($f.P, $true)
    if ($rc -eq 0 -and -not (Test-Path -LiteralPath $f.P)) { $q.Ok++; $q.Freed += $f.S } else { $q.Fail += $f.P }
}
'@
# dossiers personnels du compte de la session (emplacements réels, déplacés compris) et dossiers synchronisés par OneDrive
# (compte personnel, professionnel, bibliothèques SharePoint), iCloud (Drive et Photos), Dropbox et les autres services
# déclarés à Windows (SyncRootManager), avec barre finale
function Get-DupPersonalRoot {
    $k = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $all = @(foreach ($x in @(@('Desktop', 'Desktop'), @('Personal', 'Documents'), @('My Pictures', 'Pictures'), @('My Video', 'Videos'), @('My Music', 'Music'), @('{374DE290-123F-4565-9164-39C4925E467B}', 'Downloads'))) {
        (Join-Path $UserProfilePath $x[1])
        $v = "$(Get-RegValue $k $x[0])" -replace '(?i)%USERPROFILE%', $UserProfilePath
        if ($v -and $v -notmatch '%' -and $v -match '^[A-Za-z]:\\.') { $v }
    })
    @($all | ForEach-Object { $_.TrimEnd('\') + '\' } | Sort-Object -Unique)
}
function Get-DupCloudRoot {
    $all = @(
        try { [IO.Directory]::GetDirectories($UserProfilePath, 'OneDrive*') } catch { $null = $_ }
        foreach ($n in 'iCloudDrive', 'iCloudPhotos', 'iCloud Photos', 'Pictures\iCloud Photos', 'Dropbox') { Join-Path $UserProfilePath $n }
        $rm = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager'
        $h = Open-RegKey $rm
        if ($h) { try { foreach ($n in $h.GetSubKeyNames()) { $v = "$(Get-RegValue "$rm\$n\UserSyncRoots" $UserSid)"; if ($v -match '^[A-Za-z]:\\.') { $v } } } finally { $h.Close() } }
        foreach ($x in @(@('HKCU\Software\Microsoft\OneDrive\Accounts', 'UserFolder'), @('HKCU\Software\SyncEngines\Providers\OneDrive', 'MountPoint'))) {
            $h = Open-RegKey $x[0]; if (-not $h) { continue }
            try { foreach ($n in $h.GetSubKeyNames()) { $v = "$(Get-RegValue "$($x[0])\$n" $x[1])"; if ($v -match '^[A-Za-z]:\\.') { $v } } } finally { $h.Close() }
        })
    @($all | ForEach-Object { "$_".TrimEnd('\') + '\' } | Sort-Object -Unique)
}
# fichier coché d'avance : copie d'un dossier personnel, quand le fichier gardé en est un aussi (sinon la copie rangée par
# l'utilisateur partirait et celle d'un autre dossier resterait)
function Test-DupPreCheck($Place, [string]$P, [string]$KeepP) { [bool]($Place -and "$($Place[$P])" -eq '' -and $Place.ContainsKey($P) -and $Place.ContainsKey($KeepP) -and "$($Place[$KeepP])" -eq '') }
$DupPlaceText = @{
    cloud = @{ T = 'synchronisé en ligne'; Tip = 'Dans un dossier synchronisé (OneDrive, iCloud, Dropbox...) : le supprimer ici le supprime aussi en ligne et sur les autres appareils' }
    app   = @{ T = 'logiciel ou projet'; Tip = 'Dans le dossier d''un logiciel ou d''un projet, qui peut en avoir besoin : non coché d''avance' }
    other = @{ T = 'hors dossiers personnels'; Tip = 'Hors du Bureau, de Documents, Images, Vidéos, Musique et Téléchargements : non coché d''avance' }
}
function Show-DupFinder {
    if ($DupUI.Win -and $DupUI.Win.IsVisible) { $DupUI.Win.Activate(); return }
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Fichiers en double" Width="1040" Height="760" MinWidth="720" MinHeight="480" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <!-- 2.0 b14 : en-tête comme les pages, volumes en tuiles (jauge), filtres en boutons segmentés sur une ligne -->
    <StackPanel Margin="0,0,0,10">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="Pick" Content="Choisir un dossier..." Style="{DynamicResource ActionBtn}" Margin="6,0,0,0"/>
          <Button x:Name="Stop" Content="Annuler" Style="{DynamicResource WarnBtn}" MinWidth="100" Margin="6,0,0,0" Visibility="Collapsed"/>
          <Button x:Name="Go" Content="Rechercher" Style="{DynamicResource PrimaryBtn}" MinWidth="110" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel>
          <TextBlock Text="Fichiers en double" FontSize="20" FontWeight="SemiBold"/>
          <TextBlock Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,2,0,0" Text="Fichiers au contenu identique (contenu entier comparé, empreinte SHA-256), même sous un autre nom. Un exemplaire de chaque groupe est toujours gardé."/>
        </StackPanel>
      </DockPanel>
      <WrapPanel x:Name="Drives" Margin="0,12,0,0"/>
    </StackPanel>
    <WrapPanel Grid.Row="1" Margin="0,0,0,10" VerticalAlignment="Center">
      <TextBlock Text="Type" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" Margin="0,0,8,6"/>
      <Border Style="{DynamicResource SegBox}" Margin="0,0,20,6"><StackPanel x:Name="Types" Orientation="Horizontal"/></Border>
      <TextBlock Text="Taille minimale" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" Margin="0,0,8,6"/>
      <Border Style="{DynamicResource SegBox}" Margin="0,0,20,6"><StackPanel x:Name="Mins" Orientation="Horizontal"/></Border>
      <TextBlock x:Name="PathText" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" Margin="0,0,0,6" TextTrimming="CharacterEllipsis" MaxWidth="360"/>
    </WrapPanel>
    <Border Grid.Row="2" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8" Padding="6">
      <Grid>
        <ScrollViewer x:Name="ListScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="4"/></ScrollViewer>
        <StackPanel x:Name="Hint" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="480">
          <Border Width="56" Height="56" CornerRadius="28" Background="{DynamicResource AccentSoftBrush}" HorizontalAlignment="Center">
            <TextBlock Text="&#xE8C8;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" Foreground="{DynamicResource HeadBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="HintTitle" FontSize="16" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,12,0,0" Text="Photos, vidéos et documents copiés plusieurs fois"/>
          <TextBlock x:Name="HintText" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" Text="Lecteur entier : Windows, Program Files, ProgramData, AppData, corbeille et dossiers de développement ne sont pas parcourus (un double à ces endroits sert à un logiciel). Les doublons vont à la corbeille. Cochés d'avance : seulement ceux du Bureau, de Documents, Images, Vidéos, Musique et Téléchargements, hors OneDrive."/>
        </StackPanel>
      </Grid>
    </Border>
    <DockPanel Grid.Row="3" Margin="0,10,0,0">
      <ProgressBar x:Name="Prog" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
      <!-- zoom propre à la fenêtre (Initialize-ChildZoom) -->
      <Border DockPanel.Dock="Left" Height="32" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
      <Button x:Name="Del" DockPanel.Dock="Right" Content="Mettre la sélection à la corbeille" Style="{DynamicResource WarnBtn}" Padding="12,0" IsEnabled="False"/>
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,12,0">
        <TextBlock Text="Garder" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" Margin="0,0,8,0"/>
        <Border Style="{DynamicResource SegBox}"><StackPanel x:Name="Keep" Orientation="Horizontal"/></Border>
      </StackPanel>
      <TextBlock x:Name="Status" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis" Margin="0,0,10,0"/>
    </DockPanel>
  </Grid>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $w.Resources.MergedDictionaries.Add($Window.Resources)
    Set-ChildWindow $w 'Doublons'
    if ($AppIcon) { $w.Icon = $AppIcon }
    $DupUI.Clear(); $DupUI.Win = $w
    foreach ($n in 'Drives', 'Mins', 'Types', 'Keep', 'Pick', 'Stop', 'Go', 'PathText', 'List', 'ListScroll', 'Hint', 'HintTitle', 'HintText', 'Prog', 'Status', 'Del') { $DupUI[$n] = $w.FindName($n) }
    # zoom après la lecture des éléments de cette fenêtre (avant : appliqué à la liste de la fenêtre précédente, fermée)
    Initialize-ChildZoom $w
    Register-IdleBar $DupUI.Prog
    $DupUI.Min = 1MB; $DupUI.Sel = @{}
    # lecteurs fixes
    $DupUI.DriveBtns = @()
    # 2.0 b14 : valeur du choix dans DataContext, Tag réservé à l'état « on » des boutons segmentés (style SegBtn)
    $seg = { param($Panel, $Text, $Val, [scriptblock]$Click, $Tip) $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('SegBtn'); $b.Content = $Text; $b.DataContext = $Val; if ($Tip) { $b.ToolTip = $Tip }; $b.Add_Click($Click); [void]$Panel.Children.Add($b); $b }
    foreach ($d in @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })) {
        $v = @{ Name = $d.Name; Label = $d.VolumeLabel; Rem = $false; Total = [double]$d.TotalSize; Free = [double]$d.TotalFreeSpace }
        $b = New-DriveTile $v; $b.DataContext = $d.Name
        $b.Add_Click({ param($s, $e) Set-DupTarget "$($s.DataContext)" }); [void]$DupUI.Drives.Children.Add($b); $DupUI.DriveBtns += $b
    }
    $DupUI.MinBtns = @()
    foreach ($m in @(@('100 Ko', 100KB), @('1 Mo', 1MB), @('10 Mo', 10MB), @('100 Mo', 100MB))) {
        $DupUI.MinBtns += & $seg $DupUI.Mins $m[0] ([double]$m[1]) { param($s, $e) $DupUI.Min = [double]$s.DataContext; Update-DupChoice } $null
    }
    # types de fichiers (extensions) : un seul choix, Tout par défaut
    $DupUI.Type = 'All'; $DupUI.TypeBtns = @()
    foreach ($k in $DupTypes.Keys) {
        $DupUI.TypeBtns += & $seg $DupUI.Types $DupTypes[$k].T $k { param($s, $e) $DupUI.Type = "$($s.DataContext)"; Update-DupChoice } $(if ($DupTypes[$k].E) { ($DupTypes[$k].E -join ' ') } else { 'Tous les fichiers' })
    }
    # fichier gardé dans chaque groupe : le plus ancien (défaut) ou le plus récent ; cases recochées en conséquence
    $DupUI.KeepNew = $false; $DupUI.KeepBtns = @()
    foreach ($o in @(@($false, 'le plus ancien'), @($true, 'le plus récent'))) {
        $DupUI.KeepBtns += & $seg $DupUI.Keep $o[1] $o[0] { param($s, $e) $DupUI.KeepNew = [bool]$s.DataContext; Update-DupChoice; if (@($DupUI.Groups).Count) { Show-DupGroup } } $null
    }
    Set-DupTarget "$env:SystemDrive\"
    $DupUI.Pick.Add_Click({ $f = Select-Folder 'Dossier où chercher les doublons' $DupUI.Target $DupUI.Win; if ($f) { Set-DupTarget $f } })
    $DupUI.Go.Add_Click({ Start-DupScan })
    $DupUI.Stop.Add_Click({ if ($Sync.Dup) { $Sync.Dup.Cancel = $true }; $DupUI.Stop.IsEnabled = $false; $DupUI.Status.Text = 'Annulation en cours...' })
    $DupUI.Del.Add_Click({ Remove-DupSelection })
    $DupUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $DupUI.Timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $DupUI.Timer.Add_Tick({ Update-DupScan })
    # fermeture : recherche annulée, runspace confié au minuteur principal (libéré à son arrêt), groupes et lignes libérés
    # (avant : runspace jamais libéré, tous les groupes gardés en mémoire jusqu'à la fin de la session)
    $w.Add_Closed({
        $DupUI.Timer.Stop(); if ($Sync.Dup) { $Sync.Dup.Cancel = $true }
        if ($DupUI.Job) { $BgOrphans.Add($DupUI.Job); $DupUI.Job = $null }
        if ($DupUI.List) { $DupUI.List.Children.Clear() }
        $DupUI.Groups = $null; $DupUI.Sel = @{}; $Sync.Dup = $null; $DupUI.Win = $null
        try { Invoke-MemoryTrim } catch { [GC]::Collect() }
    })
    $w.Show()
}
function Update-DupChoice {
    foreach ($b in $DupUI.DriveBtns) { $b.Tag = $(if ("$($b.DataContext)" -eq $DupUI.Target) { 'on' } else { '' }) }
    foreach ($b in $DupUI.TypeBtns) { $b.Tag = $(if ("$($b.DataContext)" -eq $DupUI.Type) { 'on' } else { '' }) }
    foreach ($b in $DupUI.KeepBtns) { $b.Tag = $(if ([bool]$b.DataContext -eq [bool]$DupUI.KeepNew) { 'on' } else { '' }) }
    foreach ($b in $DupUI.MinBtns) { $b.Tag = $(if ([double]$b.DataContext -eq $DupUI.Min) { 'on' } else { '' }) }
    # 2.0 b22 : un seul bouton (en-tête), qui nomme sa cible (avant : « Rechercher » en haut et « Rechercher dans C: » au centre)
    if ($DupUI.Go) { $DupUI.Go.Content = 'Rechercher dans {0}' -f $(if ("$($DupUI.Target)".Length -le 3) { "$($DupUI.Target)".TrimEnd('\') } else { Split-Path $DupUI.Target -Leaf }) }
}
function Set-DupTarget([string]$P) { $DupUI.Target = $P; $DupUI.PathText.Text = $(if ($P.Length -le 3) { '' } else { "Dossier : $P" }); Update-DupChoice }
function Start-DupScan {
    if ($DupUI.Job) { return }
    $ext = $null; if ($DupTypes[$DupUI.Type].E) { $ext = [Collections.Generic.HashSet[string]]::new([string[]]@($DupTypes[$DupUI.Type].E)) }
    $Sync.Dup = [hashtable]::Synchronized(@{ Root = $DupUI.Target; Min = [long]$DupUI.Min; Ext = $ext; Phase = 'Préparation'; Cancel = $false; Done = $false; Groups = @(); Files = 0; Errs = [hashtable]::Synchronized(@{}); Personal = @(Get-DupPersonalRoot); Cloud = @(Get-DupCloudRoot) })
    $DupUI.List.Children.Clear(); $DupUI.Sel = @{}; $DupUI.Hint.Visibility = 'Collapsed'; $DupUI.Del.IsEnabled = $false
    $DupUI.Go.Visibility = 'Collapsed'; $DupUI.Stop.Visibility = 'Visible'; $DupUI.Stop.IsEnabled = $true; $DupUI.Pick.IsEnabled = $false; $DupUI.Prog.Visibility = 'Visible'
    $DupUI.T0 = [DateTime]::Now
    $DupUI.Job = New-PsJob $DupScanScript
    Write-UiLog ('Fichiers en double : recherche dans {0} (fichiers de {1} et plus).' -f $DupUI.Target, (Format-SizeUi $DupUI.Min)) 'APP'
    $DupUI.Timer.Start()
}
function Update-DupScan {
    $q = $Sync.Dup; if (-not $q) { return }
    $j = $DupUI.Job
    if ($j -and -not $j.Handle.IsCompleted) { $DupUI.Status.Text = '{0}  ·  {1}' -f $q.Phase, (Format-Elapsed ([DateTime]::Now - $DupUI.T0)); return }
    $DupUI.Timer.Stop()
    if ($j) { try { [void]$j.PS.EndInvoke($j.Handle) } catch { Write-Ignored 'Fichiers en double' $_ }; try { $j.PS.Dispose() } catch { $null = $_ }; $DupUI.Job = $null }
    $DupUI.Go.Visibility = 'Visible'; $DupUI.Stop.Visibility = 'Collapsed'; $DupUI.Pick.IsEnabled = $true; $DupUI.Prog.Visibility = 'Collapsed'
    $gs = @($q.Groups | Where-Object { $_ })
    $DupUI.Groups = $gs
    foreach ($k in @($q.Errs.Keys)) { Write-FileLog "Fichiers en double : dossier en partie illisible ($($q.Errs[$k]))." 'WARN' }
    $waste = [double]0; foreach ($g in $gs) { $waste += $g.Size * ($g.Files.Count - 1) }
    Write-UiLog ('Fichiers en double : {0} ({1:N0} fichiers parcourus{2}).' -f $(if ($gs.Count) { '{0:N0} {1}, {2} récupérables' -f $gs.Count, (Get-Plural $gs.Count 'groupe' 'groupes'), (Format-SizeUi $waste) } else { 'aucun doublon' }), $q.Files, $(if ($q.Cancel) { ', recherche annulée' } else { '' })) 'OK'
    Show-DupGroup
}
# groupes du plus rentable au moins rentable, 300 au plus à l'écran ; dans chaque groupe le fichier gardé (le plus ancien
# ou le plus récent, au choix) est en tête et décoché, les autres cochés s'ils sont dans un dossier personnel (Test-DupPreCheck)
# Construction par tranches de 40 groupes (avant : jusqu'à 300 groupes, 600 à 3 000 lignes, d'un bloc sur le fil
# d'interface, à la fin de la recherche et à chaque choix « Garder ») : la 1re tout de suite, la suite en priorité
# Background ; une nouvelle construction annule la précédente (numéro de génération). « Mettre à la corbeille » attend la
# fin de la construction (cases des groupes pas encore affichés).
function Show-DupGroup {
    $l = $DupUI.List; $l.Children.Clear(); $DupUI.Sel = @{}
    $DupUI.Gen = 1 + [int]$DupUI.Gen; $DupUI.Pending = $null
    $gs = @($DupUI.Groups)
    if (-not $gs.Count) { $DupUI.HintTitle.Text = 'Aucun fichier en double'; $DupUI.HintText.Text = 'Rien à libérer pour ce type de fichier et cette taille minimale ; essayer « Tout » ou une taille plus petite.'; $DupUI.Hint.Visibility = 'Visible'; Update-DupStatus; return }
    $DupUI.Pending = [Collections.Generic.Queue[object]]::new()
    foreach ($g in @($gs | Select-Object -First 300)) { $DupUI.Pending.Enqueue($g) }
    Add-DupGroupChunk $DupUI.Gen
}
function Add-DupGroupChunk([int]$Gen) {
    if ($Gen -ne $DupUI.Gen -or -not $DupUI.Pending -or -not $DupUI.Win) { return }
    $l = $DupUI.List; $n = 0; $i0 = $l.Children.Count
    while ($DupUI.Pending.Count -and $n -lt 40) { Add-DupGroupRow $l $DupUI.Pending.Dequeue(); $n++ }
    # zoom de la fenêtre appliqué aux lignes ajoutées (avant : seulement à celles présentes au moment du zoom)
    for ($i = $i0; $i -lt $l.Children.Count; $i++) { Update-DupRowZoom $l.Children[$i] }
    if ($DupUI.Pending.Count) {
        Update-DupStatus
        [void]$DupUI.Win.Dispatcher.BeginInvoke([Action[object]]{ param($x) try { Add-DupGroupChunk $x } catch { $DupUI.Pending = $null; Write-Ignored 'Fichiers en double (affichage)' $_ } }, [Windows.Threading.DispatcherPriority]::Background, [object]$Gen)
        return
    }
    $DupUI.Pending = $null
    $gs = @($DupUI.Groups)
    if ($gs.Count -gt 300) { $m = New-Text ('{0} autres groupes plus petits non affichés : relancer avec une taille minimale plus grande ou sur un dossier.' -f ($gs.Count - 300)) 'Muted'; $m.Margin = New-Thickness 4 10 4 4; [void]$l.Children.Add($m); Update-DupRowZoom $m }
    Update-DupStatus
}
# zoom d'une ligne ajoutée : seules les tailles fixées (date, styles) sont agrandies ; un texte qui hérite sa taille de la
# liste (déjà agrandie, ScrollViewer) n'est pas pris comme racine (sinon agrandi deux fois)
function Update-DupRowZoom($C) {
    if ($C -is [Windows.Controls.TextBlock] -and "$([Windows.DependencyPropertyHelper]::GetValueSource($C, [Windows.Controls.TextBlock]::FontSizeProperty).BaseValueSource)" -in 'Inherited', 'Default') { return }
    Update-WinTextZoom $DupUI.Win $C
}
# un groupe : en-tête puis une ligne par fichier (le fichier gardé en tête, décoché)
function Add-DupGroupRow($l, $g) {
    $h = New-Text ('{0} fichiers identiques  ·  {1} chacun  ·  {2} récupérables' -f $g.Files.Count, (Format-SizeUi $g.Size), (Format-SizeUi ($g.Size * ($g.Files.Count - 1))))
    $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 4 10 4 2; [void]$l.Children.Add($h)
    $first = $true; $keepP = ''
    foreach ($f in @($g.Files | Sort-Object { $_.T } -Descending:([bool]$DupUI.KeepNew))) {
        $row = [Windows.Controls.Border]::new(); $row.Style = $Window.FindResource('SvcRow'); $row.Padding = New-Thickness 8 2 6 2; $row.Margin = New-Thickness 14 1 4 1
        $dp = [Windows.Controls.DockPanel]::new(); $row.Child = $dp
        $ob = [Windows.Controls.Button]::new(); $ob.Style = $Window.FindResource('IconBtn'); $ob.Content = [string][char]0xE838; $ob.Width = 28; $ob.Height = 24; $ob.ToolTip = 'Ouvrir l''emplacement'; $ob.Tag = $f.P
        $ob.Add_Click({ param($s, $e) Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $s.Tag) })
        [Windows.Controls.DockPanel]::SetDock($ob, 'Right'); [void]$dp.Children.Add($ob)
        $dt = New-Text ('{0:dd/MM/yyyy HH:mm}' -f $f.T) 'Muted'; $dt.VerticalAlignment = 'Center'; $dt.Margin = New-Thickness 10 0 6 0
        [Windows.Controls.DockPanel]::SetDock($dt, 'Right'); [void]$dp.Children.Add($dt)
        if ($first) { $keepP = $f.P }
        $pl = $(if ($g.Place) { $DupPlaceText["$($g.Place[$f.P])"] } else { $null })
        if ($pl) { $nt = New-Text $pl.T 'Muted'; $nt.FontSize = 11; $nt.VerticalAlignment = 'Center'; $nt.Margin = New-Thickness 10 0 0 0; $nt.ToolTip = $pl.Tip; [Windows.Controls.DockPanel]::SetDock($nt, 'Right'); [void]$dp.Children.Add($nt) }
        $pre = -not $first -and (Test-DupPreCheck $g.Place $f.P $keepP)
        $cb = New-CheckBox $f.P $pre $null @{ P = $f.P; S = $g.Size; G = $g }
        if ($pre) { $DupUI.Sel[$f.P] = $cb.Tag }
        $cb.Add_Click({ param($s, $e)
            $t = $s.Tag
            if ($s.IsChecked) {
                # jamais tous les fichiers d'un groupe : au moins un gardé
                $n = @($t.G.Files | Where-Object { $DupUI.Sel.ContainsKey($_.P) }).Count
                if ($n + 1 -ge $t.G.Files.Count) { $s.IsChecked = $false; Show-Info 'Au moins un fichier de chaque groupe est conservé.'; return }
                $DupUI.Sel[$t.P] = $t
            } else { $DupUI.Sel.Remove($t.P) }
            Update-DupStatus })
        [void]$dp.Children.Add($cb); [void]$l.Children.Add($row)
        $first = $false
    }
}
function Update-DupStatus {
    $s = [double]0; foreach ($v in $DupUI.Sel.Values) { $s += $v.S }
    $DupUI.Status.Text = $(if ($DupUI.Pending) { 'Affichage des groupes... ({0} sur {1})' -f ([math]::Min([double]300, @($DupUI.Groups).Count) - $DupUI.Pending.Count), [math]::Min([double]300, @($DupUI.Groups).Count) }
        else { '{0} {1}  ·  {2} {3}  ·  {4}' -f @($DupUI.Groups).Count, (Get-Plural @($DupUI.Groups).Count 'groupe' 'groupes'), $DupUI.Sel.Count, (Get-Plural $DupUI.Sel.Count 'fichier coché' 'fichiers cochés'), (Format-SizeUi $s) })
    $DupUI.Del.IsEnabled = $DupUI.Sel.Count -gt 0 -and -not $DupUI.Pending
}
function Remove-DupSelection {
    if (-not $DupUI.Sel.Count -or $BgJobs.ContainsKey('DupDel')) { return }
    # K : fichiers gardés du groupe (non cochés), revérifiés juste avant la suppression
    $files = @($DupUI.Sel.Values | ForEach-Object { $t = $_; @{ P = $t.P; S = $t.S; K = @($t.G.Files | Where-Object { -not $DupUI.Sel.ContainsKey($_.P) } | ForEach-Object { $_.P }) } })
    $s = [double]0; foreach ($f in $files) { $s += $f.S }
    $nc = @($DupUI.Sel.Values | Where-Object { $_.G.Place -and "$($_.G.Place[$_.P])" -eq 'cloud' }).Count
    $cl = $(if ($nc) { "`n`nDossiers synchronisés (OneDrive, iCloud, Dropbox...) : {0} aussi en ligne et sur les autres appareils." -f $(if ($nc -eq $files.Count) { 'suppression' } else { '{0} {1}' -f $nc, (Get-Plural $nc 'fichier supprimé' 'fichiers supprimés') }) } else { '' })
    if (-not (Confirm-Action ("Mettre {0} {1} à la corbeille ({2}) ?`n`nUn fichier de chaque groupe est conservé. Restauration possible depuis la corbeille ; l'espace est rendu une fois la corbeille vidée.{3}" -f $files.Count, (Get-Plural $files.Count 'fichier en double' 'fichiers en double'), (Format-SizeUi $s), $cl))) { return }
    $Sync.DupDel = [hashtable]::Synchronized(@{ Files = $files })
    $DupUI.Del.IsEnabled = $false; $DupUI.Status.Text = 'Mise à la corbeille en cours...'; $DupUI.Prog.Visibility = 'Visible'
    Start-BgJob 'DupDel' $DupDelScript
}
$BgJobDone['DupDel'] = {
    $q = $Sync.DupDel; if (-not $q) { return }
    Request-CleanRemeasure
    $nk = @($q.NoKeep).Count
    Write-UiLog ('Fichiers en double : {0} mis à la corbeille ({1}){2}{3}.' -f $q.Ok, (Format-SizeUi $q.Freed), $(if (@($q.Fail).Count) { ", $(@($q.Fail).Count) refusés" } else { '' }), $(if ($nk) { ', {0} {1} (fichier gardé du groupe déplacé ou modifié depuis la recherche)' -f $nk, (Get-Plural $nk 'conservé' 'conservés') } else { '' })) $(if (@($q.Fail).Count -or $nk) { 'WARN' } else { 'OK' })
    Add-SessionEvent 'Espace disque' 'Fichiers en double' ('{0} {1} à la corbeille, {2}' -f $q.Ok, (Get-Plural $q.Ok 'fichier' 'fichiers'), (Format-SizeUi $q.Freed)) 'ok'
    Show-Toast ('Doublons : {0}' -f (Format-FreedText $q.Freed $true))
    if ($DupUI.Win) {
        $DupUI.Prog.Visibility = 'Collapsed'
        $gone = @{}; foreach ($f in $q.Files) { if (-not (Test-Path -LiteralPath $f.P)) { $gone[$f.P] = 1 } }
        foreach ($k in @($q.Files | ForEach-Object { @($_.K) })) { if (-not (Test-Path -LiteralPath $k)) { $gone[$k] = 1 } }
        $DupUI.Groups = @($DupUI.Groups | ForEach-Object { $fs = @($_.Files | Where-Object { -not $gone.ContainsKey($_.P) }); if ($fs.Count -gt 1) { @{ Size = $_.Size; Files = $fs; Place = $_.Place } } })
        Show-DupGroup
    }
}
