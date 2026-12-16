# ---------- Fichiers en double (Nettoyage) : lecteur entier ou dossier choisi, fichiers au contenu identique
# Inventaire (taille >= minimum choisi) groupé par taille, puis empreinte des 64 premiers Ko, puis empreinte complète (MD5,
# comparaison seulement) des fichiers encore candidats. Exclus du parcours d'un lecteur : Windows, Program Files,
# ProgramData, AppData, corbeille, points de restauration, node_modules, .git (supprimer un double à ces endroits casse un
# logiciel). Suppression : corbeille (opération de l'Explorateur), un fichier de chaque groupe toujours conservé.
$DupUI = @{}
$DupTypes = [ordered]@{
    All   = @{ T = 'Tout'; E = $null }
    Photo = @{ T = 'Photos'; E = @('.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tif', '.tiff', '.heic', '.heif', '.webp', '.raw', '.cr2', '.cr3', '.nef', '.arw', '.dng', '.orf', '.rw2', '.psd', '.svg', '.ico', '.avif', '.jxl') }
    Video = @{ T = 'Vidéos'; E = @('.mp4', '.mkv', '.avi', '.mov', '.wmv', '.m4v', '.mpg', '.mpeg', '.webm', '.flv', '.3gp', '.ts', '.m2ts', '.vob') }
    Music = @{ T = 'Musique'; E = @('.mp3', '.flac', '.wav', '.aac', '.m4a', '.ogg', '.opus', '.wma', '.alac', '.aiff') }
    Doc   = @{ T = 'Documents'; E = @('.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.odt', '.ods', '.odp', '.txt', '.rtf', '.csv', '.epub', '.md') }
    Arch  = @{ T = 'Archives et images disque'; E = @('.zip', '.rar', '.7z', '.tar', '.gz', '.bz2', '.xz', '.iso', '.img', '.vhd', '.vhdx', '.cab', '.msi', '.exe') }
}
$DupScanScript = @'
$q = $Sync.Dup
$skip = '(?i)^[A-Z]:\\(Windows|Program Files|Program Files \(x86\)|ProgramData|\$Recycle\.Bin|System Volume Information|Recovery|\$WinREAgent|\$Windows\.~BT|\$Windows\.~WS|\$SysReset)(\\|$)|\\AppData(\\|$)|\\node_modules(\\|$)|\\\.git(\\|$)'
$useSkip = $q.Root -notmatch $skip
$bySize = @{}; $st = [Collections.Stack]::new(); $st.Push($q.Root); $n = 0
while ($st.Count -and -not $q.Cancel) {
    $d = $st.Pop()
    if ($useSkip -and $d -ne $q.Root -and $d -match $skip) { continue }
    # fichiers puis sous-dossiers dans deux essais séparés : un fichier illisible (nom trop long, supprimé pendant le
    # parcours, erreur réseau) ne fait plus sauter le reste du dossier ni tous ses sous-dossiers ; motif noté au journal
    # (fichier), une fois par motif
    $di = [IO.DirectoryInfo]::new($d)
    try {
        foreach ($f in $di.EnumerateFiles()) {
            $n++
            if ($f.Length -lt $q.Min -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($f.Attributes -band [IO.FileAttributes]::Offline)) { continue }
            # fichier OneDrive non téléchargé (attribut « rappel à l'accès ») : jamais lu (le lire le téléchargerait)
            if ([int]$f.Attributes -band 0x400000) { continue }
            if ($q.Ext -and -not $q.Ext.Contains($f.Extension.ToLower())) { continue }
            $l = $f.Length
            if (-not $bySize.ContainsKey($l)) { $bySize[$l] = [Collections.Generic.List[object]]::new() }
            $bySize[$l].Add(@{ P = $f.FullName; T = $f.LastWriteTime })
        }
    } catch { if (-not $q.Errs.ContainsKey($_.Exception.GetType().Name)) { $q.Errs[$_.Exception.GetType().Name] = "$d : $($_.Exception.Message)" } }
    try {
        foreach ($s in $di.EnumerateDirectories()) { if (-not ($s.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $st.Push($s.FullName) } }
    } catch { if (-not $q.Errs.ContainsKey('dir:' + $_.Exception.GetType().Name)) { $q.Errs['dir:' + $_.Exception.GetType().Name] = "$d : $($_.Exception.Message)" } }
    if ($n % 400 -eq 0) { $q.Phase = 'Inventaire : {0:N0} fichiers parcourus' -f $n }
}
$q.Files = $n
$cand = @($bySize.Keys | Where-Object { $bySize[$_].Count -gt 1 })
$tot = [double]0; foreach ($k in $cand) { $tot += [double]$k * $bySize[$k].Count }
$md5 = [Security.Cryptography.MD5]::Create(); $done = [double]0
# empreinte des 64 premiers Ko (lus jusqu'au bout : un seul Read peut rendre moins, sur un partage réseau) ; fichier de
# 64 Ko au plus (empreinte = contenu entier) lu en entier ou écarté (avant : groupé sur une lecture partielle)
$hash = { param($P, [long]$Len)
    $fs = [IO.File]::Open($P, 'Open', 'Read', 'ReadWrite')
    try {
        if ($Len -gt 0) {
            $want = [int][Math]::Min($Len, 65536); $b = New-Object byte[] $want; $r = 0
            while ($r -lt $want) { $k = $fs.Read($b, $r, $want - $r); if ($k -le 0) { break }; $r += $k }
            if ($Len -le 65536 -and $r -ne $Len) { throw 'lecture incomplète' }
            [BitConverter]::ToString($md5.ComputeHash($b, 0, $r))
        } else { [BitConverter]::ToString($md5.ComputeHash($fs)) }
    } finally { $fs.Dispose() } }
$groups = [Collections.Generic.List[object]]::new()
foreach ($sz in @($cand | Sort-Object -Descending)) {
    if ($q.Cancel) { break }
    $q.Phase = 'Comparaison du contenu : {0:N0} %' -f $(if ($tot) { 100 * $done / $tot } else { 100 })
    $part = @{}
    foreach ($f in $bySize[$sz]) { try { $h = & $hash $f.P $sz; if (-not $part[$h]) { $part[$h] = [Collections.Generic.List[object]]::new() }; $part[$h].Add($f) } catch { $null = $_ } }
    foreach ($pl in $part.Values) {
        if ($pl.Count -lt 2) { continue }
        $full = @{}
        foreach ($f in $pl) {
            if ($q.Cancel) { break }
            try { $h = $(if ($sz -le 65536) { 'p' } else { & $hash $f.P 0 }); if (-not $full[$h]) { $full[$h] = [Collections.Generic.List[object]]::new() }; $full[$h].Add($f) } catch { $null = $_ }
        }
        foreach ($fl in $full.Values) { if ($fl.Count -gt 1) { $groups.Add(@{ Size = [double]$sz; Files = @($fl | Sort-Object { $_.T }) }) } }
    }
    $done += [double]$sz * $bySize[$sz].Count
}
$q.Groups = @($groups | Sort-Object { $_.Size * ($_.Files.Count - 1) } -Descending)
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
function Show-DupFinder {
    if ($DupUI.Win -and $DupUI.Win.IsVisible) { $DupUI.Win.Activate(); return }
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Fichiers en double" Width="1040" Height="760" MinWidth="720" MinHeight="480" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,8">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
        <Button x:Name="Pick" Content="Choisir un dossier..." Style="{DynamicResource ActionBtn}" Height="30" Margin="6,0,0,0"/>
        <Button x:Name="Stop" Content="Annuler" Style="{DynamicResource WarnBtn}" Height="30" MinWidth="100" Margin="6,0,0,0" Visibility="Collapsed"/>
        <Button x:Name="Go" Content="Rechercher" Style="{DynamicResource PrimaryBtn}" Height="30" MinWidth="110" Margin="6,0,0,0"/>
      </StackPanel>
      <TextBlock Text="Emplacement" VerticalAlignment="Center" FontWeight="SemiBold" Margin="0,0,10,0"/>
      <WrapPanel x:Name="Drives" VerticalAlignment="Center"/>
    </DockPanel>
    <DockPanel Grid.Row="1" Margin="0,0,0,8">
      <WrapPanel x:Name="Mins" DockPanel.Dock="Right" VerticalAlignment="Center"/>
      <WrapPanel x:Name="Types" DockPanel.Dock="Bottom" VerticalAlignment="Center" Margin="0,8,0,0"/>
      <TextBlock x:Name="PathText" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center" TextWrapping="Wrap"/>
    </DockPanel>
    <Border Grid.Row="2" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8" Padding="6">
      <Grid>
        <ScrollViewer x:Name="ListScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="4"/></ScrollViewer>
        <TextBlock x:Name="Hint" Foreground="{DynamicResource MutedBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="20"
                   Text="Choisir un lecteur (ou un dossier) puis Rechercher.&#x0a;Lecteur entier : Windows, Program Files, ProgramData, AppData, corbeille et dossiers de développement ne sont pas parcourus."/>
      </Grid>
    </Border>
    <DockPanel Grid.Row="3" Margin="0,10,0,0">
      <ProgressBar x:Name="Prog" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
      <!-- zoom propre à la fenêtre (Initialize-ChildZoom) -->
      <Border DockPanel.Dock="Left" Height="30" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
      <WrapPanel x:Name="Keep" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="0,0,12,0"/>
      <Button x:Name="Del" DockPanel.Dock="Right" Content="Mettre la sélection à la corbeille" Style="{DynamicResource WarnBtn}" Height="30" Padding="12,0" IsEnabled="False"/>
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
    foreach ($n in 'Drives', 'Mins', 'Types', 'Keep', 'Pick', 'Stop', 'Go', 'PathText', 'List', 'ListScroll', 'Hint', 'Prog', 'Status', 'Del') { $DupUI[$n] = $w.FindName($n) }
    # zoom après la lecture des éléments de cette fenêtre (avant : appliqué à la liste de la fenêtre précédente, fermée)
    Initialize-ChildZoom $w
    Register-IdleBar $DupUI.Prog
    $DupUI.Min = 1MB; $DupUI.Sel = @{}
    # lecteurs fixes
    $DupUI.DriveBtns = @()
    foreach ($d in @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })) {
        $b = New-Button ('{0}  {1}' -f $d.Name.TrimEnd('\'), $d.VolumeLabel); $b.Height = 28; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 0 0 6 0; $b.Tag = $d.Name
        $b.Add_Click({ param($s, $e) Set-DupTarget "$($s.Tag)" }); [void]$DupUI.Drives.Children.Add($b); $DupUI.DriveBtns += $b
    }
    $t = New-Text 'Taille minimale' 'Muted'; $t.VerticalAlignment = 'Center'; $t.Margin = New-Thickness 0 0 8 0; [void]$DupUI.Mins.Children.Add($t)
    $DupUI.MinBtns = @()
    foreach ($m in @(@('100 Ko', 100KB), @('1 Mo', 1MB), @('10 Mo', 10MB), @('100 Mo', 100MB))) {
        $b = New-Button $m[0]; $b.Height = 28; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 0 0 6 0; $b.Tag = [double]$m[1]
        $b.Add_Click({ param($s, $e) $DupUI.Min = [double]$s.Tag; Update-DupChoice }); [void]$DupUI.Mins.Children.Add($b); $DupUI.MinBtns += $b
    }
    # types de fichiers (extensions) : un seul choix, Tout par défaut
    $DupUI.Type = 'All'; $DupUI.TypeBtns = @()
    $t = New-Text 'Type' 'Muted'; $t.VerticalAlignment = 'Center'; $t.Margin = New-Thickness 0 0 8 0; [void]$DupUI.Types.Children.Add($t)
    foreach ($k in $DupTypes.Keys) {
        $b = New-Button $DupTypes[$k].T; $b.Height = 28; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 0 0 6 0; $b.Tag = $k
        $b.ToolTip = $(if ($DupTypes[$k].E) { ($DupTypes[$k].E -join ' ') } else { 'Tous les fichiers' })
        $b.Add_Click({ param($s, $e) $DupUI.Type = "$($s.Tag)"; Update-DupChoice }); [void]$DupUI.Types.Children.Add($b); $DupUI.TypeBtns += $b
    }
    # fichier gardé dans chaque groupe : le plus ancien (défaut) ou le plus récent ; cases recochées en conséquence
    $DupUI.KeepNew = $false; $DupUI.KeepBtns = @()
    $t = New-Text 'Garder' 'Muted'; $t.VerticalAlignment = 'Center'; $t.Margin = New-Thickness 0 0 8 0; [void]$DupUI.Keep.Children.Add($t)
    foreach ($o in @(@($false, 'le plus ancien'), @($true, 'le plus récent'))) {
        $b = New-Button $o[1]; $b.Height = 28; $b.Padding = New-Thickness 10 0 10 0; $b.Margin = New-Thickness 0 0 6 0; $b.Tag = $o[0]
        $b.Add_Click({ param($s, $e) $DupUI.KeepNew = [bool]$s.Tag; Update-DupChoice; if (@($DupUI.Groups).Count) { Show-DupGroup } }); [void]$DupUI.Keep.Children.Add($b); $DupUI.KeepBtns += $b
    }
    Set-DupTarget "$env:SystemDrive\"
    $DupUI.Pick.Add_Click({ $f = Select-Folder 'Dossier où chercher les doublons' $DupUI.Target $DupUI.Win; if ($f) { Set-DupTarget $f } })
    $DupUI.Go.Add_Click({ Start-DupScan })
    $DupUI.Stop.Add_Click({ if ($Sync.Dup) { $Sync.Dup.Cancel = $true }; $DupUI.Stop.IsEnabled = $false; $DupUI.Status.Text = 'Annulation en cours...' })
    $DupUI.Del.Add_Click({ Remove-DupSelection })
    $DupUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $DupUI.Timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $DupUI.Timer.Add_Tick({ Update-DupScan })
    $w.Add_Closed({ $DupUI.Timer.Stop(); if ($Sync.Dup) { $Sync.Dup.Cancel = $true }; $DupUI.Win = $null; [GC]::Collect() })
    $w.Show()
}
function Update-DupChoice {
    foreach ($b in $DupUI.DriveBtns) { $b.Style = $Window.FindResource($(if ("$($b.Tag)" -eq $DupUI.Target) { 'PrimaryBtn' } else { 'ActionBtn' })) }
    foreach ($b in $DupUI.TypeBtns) { $b.Style = $Window.FindResource($(if ("$($b.Tag)" -eq $DupUI.Type) { 'PrimaryBtn' } else { 'ActionBtn' })) }
    foreach ($b in $DupUI.KeepBtns) { $b.Style = $Window.FindResource($(if ([bool]$b.Tag -eq [bool]$DupUI.KeepNew) { 'PrimaryBtn' } else { 'ActionBtn' })) }
    foreach ($b in $DupUI.MinBtns) { $b.Style = $Window.FindResource($(if ([double]$b.Tag -eq $DupUI.Min) { 'PrimaryBtn' } else { 'ActionBtn' })) }
}
function Set-DupTarget([string]$P) { $DupUI.Target = $P; $DupUI.PathText.Text = $P; Update-DupChoice }
function Start-DupScan {
    if ($DupUI.Job) { return }
    $ext = $null; if ($DupTypes[$DupUI.Type].E) { $ext = [Collections.Generic.HashSet[string]]::new([string[]]@($DupTypes[$DupUI.Type].E)) }
    $Sync.Dup = [hashtable]::Synchronized(@{ Root = $DupUI.Target; Min = [long]$DupUI.Min; Ext = $ext; Phase = 'Préparation'; Cancel = $false; Done = $false; Groups = @(); Files = 0; Errs = [hashtable]::Synchronized(@{}) })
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
# ou le plus récent, au choix) est en tête et décoché, les autres cochés
# Construction par tranches de 40 groupes (avant : jusqu'à 300 groupes, 600 à 3 000 lignes, d'un bloc sur le fil
# d'interface, à la fin de la recherche et à chaque choix « Garder ») : la 1re tout de suite, la suite en priorité
# Background ; une nouvelle construction annule la précédente (numéro de génération). « Mettre à la corbeille » attend la
# fin de la construction (cases des groupes pas encore affichés).
function Show-DupGroup {
    $l = $DupUI.List; $l.Children.Clear(); $DupUI.Sel = @{}
    $DupUI.Gen = 1 + [int]$DupUI.Gen; $DupUI.Pending = $null
    $gs = @($DupUI.Groups)
    if (-not $gs.Count) { $DupUI.Hint.Text = 'Aucun fichier en double trouvé.'; $DupUI.Hint.Visibility = 'Visible'; Update-DupStatus; return }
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
    $first = $true
    foreach ($f in @($g.Files | Sort-Object { $_.T } -Descending:([bool]$DupUI.KeepNew))) {
        $row = [Windows.Controls.Border]::new(); $row.Style = $Window.FindResource('SvcRow'); $row.Padding = New-Thickness 8 2 6 2; $row.Margin = New-Thickness 14 1 4 1
        $dp = [Windows.Controls.DockPanel]::new(); $row.Child = $dp
        $ob = [Windows.Controls.Button]::new(); $ob.Style = $Window.FindResource('IconBtn'); $ob.Content = [string][char]0xE838; $ob.Width = 28; $ob.Height = 24; $ob.ToolTip = 'Ouvrir l''emplacement'; $ob.Tag = $f.P
        $ob.Add_Click({ param($s, $e) Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $s.Tag) })
        [Windows.Controls.DockPanel]::SetDock($ob, 'Right'); [void]$dp.Children.Add($ob)
        $dt = New-Text ('{0:dd/MM/yyyy HH:mm}' -f $f.T) 'Muted'; $dt.VerticalAlignment = 'Center'; $dt.Margin = New-Thickness 10 0 6 0
        [Windows.Controls.DockPanel]::SetDock($dt, 'Right'); [void]$dp.Children.Add($dt)
        $cb = New-CheckBox $f.P (-not $first) $null @{ P = $f.P; S = $g.Size; G = $g }
        if (-not $first) { $DupUI.Sel[$f.P] = $cb.Tag }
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
        else { '{0} {1}  ·  {2} {3}  ·  {4} à libérer' -f @($DupUI.Groups).Count, (Get-Plural @($DupUI.Groups).Count 'groupe' 'groupes'), $DupUI.Sel.Count, (Get-Plural $DupUI.Sel.Count 'fichier coché' 'fichiers cochés'), (Format-SizeUi $s) })
    $DupUI.Del.IsEnabled = $DupUI.Sel.Count -gt 0 -and -not $DupUI.Pending
}
function Remove-DupSelection {
    if (-not $DupUI.Sel.Count -or $BgJobs.ContainsKey('DupDel')) { return }
    # K : fichiers gardés du groupe (non cochés), revérifiés juste avant la suppression
    $files = @($DupUI.Sel.Values | ForEach-Object { $t = $_; @{ P = $t.P; S = $t.S; K = @($t.G.Files | Where-Object { -not $DupUI.Sel.ContainsKey($_.P) } | ForEach-Object { $_.P }) } })
    $s = [double]0; foreach ($f in $files) { $s += $f.S }
    if (-not (Confirm-Action ("Mettre {0} {1} à la corbeille ({2}) ?`n`nUn fichier de chaque groupe est conservé. Restauration possible depuis la corbeille." -f $files.Count, (Get-Plural $files.Count 'fichier en double' 'fichiers en double'), (Format-SizeUi $s)))) { return }
    $Sync.DupDel = [hashtable]::Synchronized(@{ Files = $files })
    $DupUI.Del.IsEnabled = $false; $DupUI.Status.Text = 'Mise à la corbeille en cours...'; $DupUI.Prog.Visibility = 'Visible'
    Start-BgJob 'DupDel' $DupDelScript
}
$BgJobDone['DupDel'] = {
    $q = $Sync.DupDel; if (-not $q) { return }
    $nk = @($q.NoKeep).Count
    Write-UiLog ('Fichiers en double : {0} mis à la corbeille ({1}){2}{3}.' -f $q.Ok, (Format-SizeUi $q.Freed), $(if (@($q.Fail).Count) { ", $(@($q.Fail).Count) refusés" } else { '' }), $(if ($nk) { ', {0} {1} (fichier gardé du groupe déplacé ou modifié depuis la recherche)' -f $nk, (Get-Plural $nk 'conservé' 'conservés') } else { '' })) $(if (@($q.Fail).Count -or $nk) { 'WARN' } else { 'OK' })
    Add-SessionEvent 'Espace disque' 'Fichiers en double' ('{0} {1} à la corbeille, {2}' -f $q.Ok, (Get-Plural $q.Ok 'fichier' 'fichiers'), (Format-SizeUi $q.Freed)) 'ok'
    Show-Toast ('Doublons : {0} libérés' -f (Format-SizeUi $q.Freed))
    if ($DupUI.Win) {
        $DupUI.Prog.Visibility = 'Collapsed'
        $gone = @{}; foreach ($f in $q.Files) { if (-not (Test-Path -LiteralPath $f.P)) { $gone[$f.P] = 1 } }
        foreach ($k in @($q.Files | ForEach-Object { @($_.K) })) { if (-not (Test-Path -LiteralPath $k)) { $gone[$k] = 1 } }
        $DupUI.Groups = @($DupUI.Groups | ForEach-Object { $fs = @($_.Files | Where-Object { -not $gone.ContainsKey($_.P) }); if ($fs.Count -gt 1) { @{ Size = $_.Size; Files = $fs } } })
        Show-DupGroup
    }
}
