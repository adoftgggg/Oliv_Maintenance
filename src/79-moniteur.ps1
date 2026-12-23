# Moniteur de ressources, présentation du Gestionnaire des tâches de Windows : ouvert par un clic sur Processeur, Mémoire
# ou Réseau (bandeau d'activité de l'Accueil), trié sur la colonne correspondante.
# Sections Applications / Processus en arrière-plan / Processus Windows (classement natif, _OlivM.ProcMon) ; processus de
# même exécutable regroupés (« Brave Browser (21) »), groupe déplié par la flèche. Colonnes Processeur, Mémoire, Disque,
# Réseau : total du poste dans l'en-tête, cellules teintées selon la charge (bleu clair = faible, bleu soutenu = forte), tri par
# clic sur l'en-tête. Relevé toutes les secondes tant que la fenêtre est ouverte et non réduite ; lignes réutilisées
# d'un relevé à l'autre (texte et teinte modifiés seulement s'ils changent).
# Clic droit : terminer la tâche (tous les processus du groupe), le processus ou son arborescence, afficher l'exécutable
# dans l'Explorateur. Processus critiques de Windows et l'application elle-même protégés.
$MonUI = @{ Sort = 'Name'; Desc = $false; Groups = @{}; Kids = @{}; Open = @{}; Sel = $null; NetPrev = $null; Icons = @{} }
$MonProtected = 'System', 'Idle', 'Registry', 'Secure System', 'Memory Compression', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'LsaIso', 'svchost', 'fontdrvhost', 'dwm', 'MsMpEng', 'NisSrv', 'SgrmBroker', 'audiodg'
$MonSections = @(@{ K = 0; T = 'Applications' }, @{ K = 1; T = 'Processus en arrière-plan' }, @{ K = 2; T = 'Processus Windows' })
# colonnes de valeurs : clé de tri, libellé, largeur ; teinte pleine à : processeur 50 %, mémoire 25 % de la mémoire
# physique, disque 50 Mo/s, réseau 100 Mbit/s
$MonCols = @(
    @{ K = 'Cpu'; T = 'Processeur'; W = 96 }
    @{ K = 'Mem'; T = 'Mémoire'; W = 110 }
    @{ K = 'Disk'; T = 'Disque'; W = 100 }
    @{ K = 'Net'; T = 'Réseau'; W = 110 }
)
$MonXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Moniteur de ressources" Width="1040" Height="760" MinWidth="760" MinHeight="460" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,10">
      <Border x:Name="FindBox" DockPanel.Dock="Right" Width="240" Height="32" CornerRadius="16" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1.5" VerticalAlignment="Center" Cursor="IBeam">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Foreground="{DynamicResource AccentBrush}" Margin="12,0,8,0" VerticalAlignment="Center"/>
          <TextBox x:Name="Find" Grid.Column="1" BorderThickness="0" Background="Transparent" Foreground="{DynamicResource FgBrush}" CaretBrush="{DynamicResource FgBrush}" VerticalAlignment="Center" Margin="0,0,12,0" FontSize="13"/>
          <TextBlock x:Name="FindHint" Grid.Column="1" Text="Rechercher un processus" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" IsHitTestVisible="False"/>
        </Grid>
      </Border>
      <Button x:Name="EndTask" DockPanel.Dock="Right" Content="Terminer la tâche" Style="{DynamicResource ActionBtn}" Height="32" Padding="14,0" Margin="0,0,10,0" IsEnabled="False"/>
      <!-- 2.0 b14 : en-tête comme les pages ; vitesse d'actualisation en bouton segmenté (avant : menu) -->
      <StackPanel VerticalAlignment="Center">
        <StackPanel Orientation="Horizontal">
          <TextBlock Text="Moniteur de ressources" FontSize="20" FontWeight="SemiBold" VerticalAlignment="Center"/>
          <Border Style="{DynamicResource SegBox}" Margin="18,0,0,0" VerticalAlignment="Center" ToolTip="Vitesse d'actualisation des relevés (mémorisée)"><StackPanel x:Name="Rates" Orientation="Horizontal"/></Border>
        </StackPanel>
        <TextBlock Foreground="{DynamicResource MutedBrush}" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"><Run x:Name="Count"/> processus · clic sur un titre de colonne pour trier · clic droit sur une ligne : terminer, afficher le fichier</TextBlock>
        <!-- températures (processeur, carte graphique) quand le matériel les fournit ; sous le titre (avant : coupées par la recherche) -->
        <TextBlock x:Name="Temps" FontSize="13" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
      </StackPanel>
    </DockPanel>
    <!-- 2.0 b14 : 4 tuiles (processeur, mémoire, disque, réseau) : valeur, détail et courbe de la dernière minute ; clic = tri -->
    <UniformGrid x:Name="Perf" Grid.Row="1" Columns="4" Margin="-5,0,-5,10"/>
    <Border Grid.Row="2" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="6">
      <Grid>
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Grid x:Name="Head" Margin="5,0,22,0"/>
        <Border Grid.Row="1" Height="1" VerticalAlignment="Top" Background="{DynamicResource LineBrush}"/>
        <ScrollViewer x:Name="Scroll" Grid.Row="1" VerticalScrollBarVisibility="Visible" Focusable="False"><StackPanel x:Name="List" Margin="4,2,4,4"/></ScrollViewer>
        <TextBlock x:Name="Hint" Grid.Row="1" Foreground="{DynamicResource MutedBrush}" HorizontalAlignment="Center" VerticalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="20"/>
      </Grid>
    </Border>
    <DockPanel Grid.Row="3" Margin="0,10,0,0" LastChildFill="False">
      <Border DockPanel.Dock="Left" Height="32" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center"
              ToolTip="Taille du texte de la liste (80 à 150 %) : Ctrl + molette ou Ctrl + / Ctrl -, clic sur le pourcentage ou Ctrl + 0 pour revenir à 100 %">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
    </DockPanel>
  </Grid>
</Window>
'@
# teinte de charge : bleu de l'application dont l'opacité suit la charge (au plus 55 % : texte lisible en thème clair et
# sombre), 20 niveaux en cache
$MonHeat = @{}
function Get-HeatBrush([double]$Frac) {
    $lv = [int][math]::Round([math]::Max([double]0, [math]::Min([double]1, $Frac)) * 20)
    $b = $MonHeat[$lv]
    if (-not $b) {
        $b = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromArgb([byte](16 + 6 * $lv), 59, 130, 246)); $b.Freeze(); $MonHeat[$lv] = $b
    }
    $b
}
function Format-MonValue([string]$Col, [double]$V) {
    switch ($Col) {
        'Cpu' { '{0:N1} %' -f $V }
        'Mem' { $(if ($V -ge 1GB) { '{0:N2} Go' -f ($V / 1GB) } else { '{0:N1} Mo' -f ($V / 1MB) }) }
        'Disk' { $(if ($V -lt 0.05MB) { '0 Mo/s' } else { '{0:N1} Mo/s' -f ($V / 1MB) }) }
        'Net' { $(if ($V * 8 -lt 50000) { '0 Mbit/s' } else { '{0:N1} Mbit/s' -f ($V * 8 / 1e6) }) }
    }
}
function Get-MonFrac([string]$Col, [double]$V) {
    switch ($Col) {
        'Cpu' { $V / 50 }
        'Mem' { $(if ($MonUI.RamTotal) { 4 * $V / $MonUI.RamTotal } else { 0 }) }
        'Disk' { $V / 50MB }
        'Net' { $V * 8 / 100e6 }
    }
}
# icône de l'exécutable (16 px, cache par chemin) ; sans chemin lisible : icône générique
function Get-MonIcon([string]$Path) {
    if (-not $Path) { return $null }
    if ($MonUI.Icons.ContainsKey($Path)) { return $MonUI.Icons[$Path] }
    $src = $null
    try {
        if (-not $Sync.FormsLoaded) { Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $Sync.FormsLoaded = $true }
        $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($Path)
        if ($ic) {
            try { $src = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ic.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromWidthAndHeight(16, 16)); $src.Freeze() } finally { $ic.Dispose() }
        }
    } catch { $src = $null }
    $MonUI.Icons[$Path] = $src
    $src
}
function Show-ResourceMonitor([string]$Tab = 'Cpu') {
    Write-PerfMark 'win' 'Monitor'; Write-PerfIdle 'win-idle' 'Monitor'
    $MonUI.Sort = $(switch ($Tab) { 'Mem' { 'Mem' } 'Disk' { 'Disk' } 'Net' { 'Net' } default { 'Cpu' } }); $MonUI.Desc = $true
    if ($MonUI.Win) {
        if ($MonUI.Win.WindowState -eq 'Minimized') { $MonUI.Win.WindowState = 'Normal' }
        $MonUI.Win.Activate(); Update-MonHead; Update-MonList; return
    }
    $w = [Windows.Markup.XamlReader]::Parse($MonXaml)
    $w.Resources.MergedDictionaries.Add($Window.Resources)
    Set-ChildWindow $w 'Moniteur'
    Initialize-ChildZoom $w
    if ($AppIcon) { $w.Icon = $AppIcon }
    foreach ($n in 'FindBox', 'Find', 'FindHint', 'EndTask', 'Head', 'Scroll', 'List', 'Hint', 'Count', 'Rates', 'Perf', 'Temps') { $MonUI[$n] = $w.FindName($n) }
    New-MonPerfStrip
    $MonUI.Win = $w; $MonUI.Groups = @{}; $MonUI.Kids = @{}; $MonUI.Sel = $null; $MonUI.NetPrev = $null; $MonUI.Order = ''; $MonUI.Data = $null
    # filtre appliqué 200 ms après la dernière frappe (avant : liste entière refaite à chaque touche)
    $MonUI.FindTimer = [Windows.Threading.DispatcherTimer]::new(); $MonUI.FindTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $MonUI.FindTimer.Add_Tick({ $MonUI.FindTimer.Stop(); Update-MonList })
    $MonUI.Find.Add_TextChanged({
            $MonUI.FindHint.Visibility = $(if ($MonUI.Find.Text) { 'Hidden' } else { 'Visible' })
            $MonUI.FindTimer.Stop(); $MonUI.FindTimer.Start()
        })
    $MonUI.FindBox.Add_MouseLeftButtonDown({ [void]$MonUI.Find.Focus() })
    $MonUI.EndTask.Add_Click({ if ($MonUI.Sel) { Stop-MonTarget $MonUI.Sel $false } })
    New-MonHead
    $tm = [Windows.Threading.DispatcherTimer]::new(); $tm.Interval = [TimeSpan]::FromMilliseconds([math]::Max([int]500, [int]$MonUI.Rate))
    $tm.Add_Tick({ if ($MonUI.Win -and $MonUI.Win.WindowState -ne 'Minimized') { Invoke-TickStep 'moniteur de ressources' { Update-MonData } } })
    $MonUI.Timer = $tm
    $w.Add_Closed({
            $MonUI.Timer.Stop(); $MonUI.FindTimer.Stop(); if ($MonUI.TempTimer) { $MonUI.TempTimer.Stop() } $MonUI.Win = $null; $MonUI.Groups = @{}; $MonUI.Kids = @{}; $MonUI.Data = $null; $MonUI.Sel = $null
            try { [_OlivM.ProcMon]::Reset(); [_OlivM.DiskMon]::Close() } catch { Write-Ignored 'Moniteur de ressources (arrêt)' $_ }
            # éléments de la fenêtre fermée libérés (liste, icônes, courbes : plusieurs Mo gardés jusqu'à la réouverture) ;
            # préférences (tri, fréquence, groupes dépliés, icônes en cache) gardées
            foreach ($k in @($MonUI.Keys)) { if ($MonUI[$k] -is [Windows.DependencyObject] -or $k -in 'Tiles', 'HeadCells', 'RateBtns', 'TempRows', 'PerfCells') { $MonUI[$k] = $null } }
        })
    try { [_OlivM.ProcMon]::Reset() } catch { Write-Ignored 'Moniteur de ressources' $_ }
    # fenêtre affichée d'abord, premier relevé juste après son rendu (avant : relevé complet, icônes comprises, avant
    # l'affichage, interface principale figée pendant ce temps) ; icônes complétées au fil des relevés
    New-MonRateBar
    $w.Show()
    [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ if ($MonUI.Win) { Invoke-TickStep 'moniteur de ressources' { Update-MonData } } })
    if ($MonUI.Rate -gt 0) { $tm.Start() }
    # températures : relevé demandé toutes les 3 s au fil permanent des capteurs (Request-TempReading), relevé arrivé
    # affiché au contrôle suivant (toutes les 500 ms)
    $MonUI.TempTimer = [Windows.Threading.DispatcherTimer]::new(); $MonUI.TempTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $MonUI.TempTimer.Add_Tick({
            Invoke-TickStep 'températures (affichage)' { Show-TempReading }
            $MonUI.TempN = 1 + [int]$MonUI.TempN
            if ($MonUI.TempN % 6 -eq 0 -and $MonUI.Win -and $MonUI.Win.WindowState -ne 'Minimized') { Invoke-TickStep 'températures (demande)' { Request-TempReading } }
        })
    $MonUI.TempN = 0; $MonUI.TempTimer.Start(); Request-TempReading
}
# Températures (relevé de fond toutes les 2 s sur l'Accueil, 3 s dans le moniteur) : processeur = charge par cœur et
# capteurs internes par le pilote PawnIO (Intel : cœurs et boîtier ; AMD : Tctl, puces de cœurs, cœurs) ; cartes graphiques
# NVIDIA = NVAPI ou nvidia-smi (température, ventilateur), autres = données de performance du pilote ; disques = journal
# NVMe, SMART (SATA) ou compteurs de fiabilité (toutes les 30 s) ; batterie = IOCTL_BATTERY
# Un seul fil permanent pour les capteurs (avant : runspace neuf à chaque relevé, bibliothèque et module CIM rechargés,
# runspace libéré sur le fil d'interface ; relevés parfois lancés en double) : il attend une demande de l'interface
# ($Sync.TempWant + $Sync.TempWake), fait le relevé avec une session CIM ouverte une fois, et publie $Sync.MonTemp (Seq).
$Sync.TempWake = [Threading.AutoResetEvent]::new($false)
$MonTempScript = @'
# module PawnIO de la release officielle namazso/PawnIO.Modules 0.2.12, téléchargé une fois dans ProgramData, empreinte
# SHA-256 vérifiée à chaque lecture ; octets du module, ou tableau vide si l'empreinte ne correspond pas
# Empreinte calculée sur les octets lus une seule fois, ceux-là mêmes qui sont renvoyés (avant : fichier vérifié puis relu,
# remplaçable entre les deux lectures)
function Get-PawnModule([string]$Name, [string]$Sha) {
    $dir = Join-Path $env:ProgramData 'Oliv_Maintenance\PawnIO'; $f = Join-Path $dir $Name
    $hash = { param([byte[]]$Data) $h = [Security.Cryptography.SHA256]::Create(); try { [BitConverter]::ToString($h.ComputeHash($Data)).Replace('-', '') } finally { $h.Dispose() } }
    $b = $null; if (Test-Path -LiteralPath $f) { $b = [IO.File]::ReadAllBytes($f) }
    if (-not $b -or (& $hash $b) -ne $Sha) {
        $null = New-Item -ItemType Directory -Path $dir -Force; $zip = Join-Path $dir 'modules.zip'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/namazso/PawnIO.Modules/releases/download/0.2.12/release_0_2_12.zip' -OutFile $zip -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $za = [IO.Compression.ZipFile]::OpenRead($zip)
        try { $e = $za.Entries | Where-Object { $_.Name -eq $Name } | Select-Object -First 1; [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $f, $true) } finally { $za.Dispose() }
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        $b = [IO.File]::ReadAllBytes($f)
        if ((& $hash $b) -ne $Sha) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; throw "empreinte du module $Name incorrecte" }
    }
    $b
}
# session CIM locale ouverte une fois et reprise par toutes les requêtes des relevés (avant : une connexion par requête)
$cs = $null
try { $cs = New-CimSession -ErrorAction Stop; $PSDefaultParameterValues['Get-CimInstance:CimSession'] = $cs } catch { $cs = $null; Write-Ignored 'Températures (session CIM)' $_ }
$TempRead = {
$r = @{ Cpu = $null; Gpu = @() }
# processeur : charge de chaque cœur (toujours) ; température par les capteurs internes du processeur seulement, lus par
# le pilote signé PawnIO (Intel : capteurs numériques par cœur et boîtier ; AMD : Tctl, puces de cœurs, cœurs). Plus de
# zone thermique ACPI (sonde de la carte mère, présentée comme le processeur : trompeuse)
try {
    if ($null -eq $Sync.CpuName) { $Sync.CpuName = "$((Get-CimInstance Win32_Processor -Property Name | Select-Object -First 1).Name)".Trim() }
    if ($null -eq $Sync.CoreNames) { $Sync.CoreNames = @([_OlivM.CpuCores]::Names()) }
    $r.Loads = @([_OlivM.CpuCores]::Loads())
    if ($r.Loads.Count) { $r.Load = [int][math]::Round(($r.Loads | Measure-Object -Average).Average) }
} catch { $r.CpuDiag = "$($_.Exception.Message)" }
$pawnOk = Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO'
if ($Sync.CpuName -match 'Intel') {
    if (-not $pawnOk) { $r.PawnMissing = $true; $r.CpuDiag = 'PawnIO non installé' }
    else {
        try {
            if (-not $Sync.MsrMod) {
                if ($Sync.MsrModErrAt -and ([DateTime]::UtcNow - $Sync.MsrModErrAt).TotalMinutes -lt 10) { throw "$($Sync.MsrModErr)" }
                try { $Sync.MsrMod = Get-PawnModule 'IntelMSR.bin' '30A5A302283DE1E080DFEE99E686ECA91D7E53E911095CB91A320FB961F1CE12' }
                catch { $Sync.MsrModErrAt = [DateTime]::UtcNow; $Sync.MsrModErr = $_.Exception.Message; throw }
            }
            $it = [_OlivM.CpuTemp]::ReadIntel($Sync.MsrMod)
            if ($it) {
                if (-not [double]::IsNaN($it[0])) { $r.Cpu = [int][math]::Round($it[0]); $r.CpuSrc = 'PawnIO' }
                $r.Cores = @(for ($k = 1; $k -lt $it.Count; $k++) { @{ N = "$($Sync.CoreNames[$k - 1])"; T = $(if ([double]::IsNaN($it[$k])) { $null } else { [int][math]::Round($it[$k]) }); L = $(if ($r.Loads.Count -ge $k) { [int][math]::Round($r.Loads[$k - 1]) } else { $null }) } })
            }
            $r.CpuDiag = "$([_OlivM.CpuTemp]::IntelDiag)"
        } catch { $r.CpuDiag = "$($_.Exception.Message)" }
    }
}
# processeur AMD Ryzen : pilote signé PawnIO + module AMDFamily17.bin
# (release officielle namazso/PawnIO.Modules 0.2.12, empreinte SHA-256 vérifiée, téléchargée une fois dans ProgramData)
if ($null -eq $r.Cpu) {
    try {
        if ($null -eq $Sync.CpuName) { $Sync.CpuName = "$((Get-CimInstance Win32_Processor -Property Name, Manufacturer | Select-Object -First 1).Name)" }
        if ($Sync.CpuName -match 'AMD Ryzen|Threadripper|EPYC') {
            $pk = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO'
            if (-not (Test-Path $pk)) { $r.PawnMissing = $true; $r.CpuDiag = 'PawnIO non installé' }
            else {
                if (-not $Sync.PawnMod) {
                    # téléchargement en échec (poste hors ligne, proxy) : nouvel essai 10 min plus tard (avant : à chaque relevé,
                    # jusqu'à 60 s chacun), même message en attendant
                    if ($Sync.PawnModErrAt -and ([DateTime]::UtcNow - $Sync.PawnModErrAt).TotalMinutes -lt 10) { throw "$($Sync.PawnModErr)" }
                    try { $Sync.PawnMod = Get-PawnModule 'AMDFamily17.bin' 'DAE74615761B78BDF064DFB3E136252DDCC6FC727D88F14738D0E5800D427A91' }
                    catch { $Sync.PawnModErrAt = [DateTime]::UtcNow; $Sync.PawnModErr = $_.Exception.Message; throw }
                }
                $t = [_OlivM.CpuTemp]::ReadAmd($Sync.PawnMod)
                # décalage Tctl des anciens modèles (table du pilote Linux k10temp, reprise par LibreHardwareMonitor)
                if (-not [double]::IsNaN($t)) {
                    if ($Sync.CpuName -match '1600X|1700X|1800X') { $t -= 20 } elseif ($Sync.CpuName -match 'Threadripper (19|29)') { $t -= 27 } elseif ($Sync.CpuName -match '2700X') { $t -= 10 }
                    $r.Cpu = [int][math]::Round($t); $r.CpuSrc = 'PawnIO'
                    # CCD : Raphael / Granite Ridge (modèles 61h, 44h) à 0x59B08, autres Zen 2-4 à 0x59954 (table LibreHardwareMonitor)
                    if ($null -eq $Sync.CpuModel) { $wp = Get-CimInstance Win32_Processor -Property Description, NumberOfCores | Select-Object -First 1; $Sync.CpuCores = [int]$wp.NumberOfCores; $Sync.CpuModel = $(if ("$($wp.Description)" -match 'Model (\d+)') { [int]$Matches[1] } else { 0 }) }
                    $cb = $(if ($Sync.CpuModel -in 0x61, 0x44) { [uint32]0x59B08 } else { [uint32]0x59954 })
                    $cc = [_OlivM.CpuTemp]::ReadCcds($Sync.PawnMod, $cb); $i = 0
                    $r.Ccd = @(foreach ($v in $cc) { $i++; if (-not [double]::IsNaN($v)) { @{ I = $i; T = [int][math]::Round($v) } } })
                    # nom lisible : cœurs couverts par chaque puce (cœurs répartis également entre les puces présentes)
                    $nc = @($r.Ccd).Count; $per = $(if ($nc -and $Sync.CpuCores) { [int]($Sync.CpuCores / $nc) } else { 0 }); $j = 0
                    # nom : « Puce de cœurs n » (avant : « Cœurs 1 à 1 », « 2 à 2 »... quand chaque puce était comptée pour un cœur) ;
                    # nombre de puces invraisemblable (autant que de cœurs) : registres vides lus comme des puces, écartés
                    if ($nc -gt 1 -and $Sync.CpuCores -and $nc -ge $Sync.CpuCores) { $r.Ccd = @() }
                    foreach ($x in $r.Ccd) { $x.N = 'Puce de cœurs {0} (CCD)' -f $x.I; $j++ }
                    # par cœur : table PM du SMU, module RyzenSMU.bin de la même release (empreinte vérifiée). Tables connues (Zen 3
                    # de bureau) ; autres Ryzen : emplacement des températures cherché dans la table (CpuTemp.Find), d'après le
                    # nombre de cœurs et Tctl
                    if ($null -eq $Sync.SmuMod) { try { $Sync.SmuMod = Get-PawnModule 'RyzenSMU.bin' '301D9CA397108E09F31BFBD5AC4C9BB4F352A5DE68532C32DB3BA7DDCDE93450' } catch { $Sync.SmuMod = [byte[]]@(); $r.SmuDiag = "$($_.Exception.Message)" } }
                    if ($Sync.SmuMod.Length) {
                        $co = [_OlivM.CpuTemp]::ReadCores($Sync.SmuMod, [int]$Sync.CpuCores, [double]$t); $r.SmuDiag = "$([_OlivM.CpuTemp]::SmuDiag)"
                        # températures non trouvées : table brute enregistrée une fois (dossier d'état) pour ajouter ce modèle
                        if (-not $co -and $r.SmuDiag -match 'non trouvées' -and -not $Sync.PmDumped) {
                            $Sync.PmDumped = $true
                            try { $dp = [_OlivM.CpuTemp]::Dump($Sync.SmuMod); if ($dp) { [IO.File]::WriteAllText((Join-Path $Sync.LogRoot ('_etat\table-pm-{0}.txt' -f ($dp -split ';')[0])), ("$($Sync.CpuName)`r`ncœurs $($Sync.CpuCores), Tctl $t`r`n" + $dp), [Text.UTF8Encoding]::new($false)) } } catch { Write-Ignored 'Table PM (copie)' $_ }
                        }
                        if ($co) { $k = 0; $r.Cores = @(foreach ($v in $co) { $k++; if (-not [double]::IsNaN($v)) { @{ N = $(if ($Sync.CoreNames.Count -ge $k) { "$($Sync.CoreNames[$k - 1])" } else { "Cœur $k" }); T = [int][math]::Round($v); L = $(if ($r.Loads.Count -ge $k) { [int][math]::Round($r.Loads[$k - 1]) } else { $null }) } } }) }
                    }
                }
                $r.CpuDiag = "$([_OlivM.CpuTemp]::Diag)"
            }
        }
    } catch { $r.CpuDiag = "$($_.Exception.Message)" }
}
# cœurs sans température lue (pas de PawnIO, modèle non pris en charge) : charge seule
if (-not @($r.Cores).Count -and @($r.Loads).Count) { $k = 0; $r.Cores = @(foreach ($v in $r.Loads) { $k++; @{ N = $(if ($Sync.CoreNames.Count -ge $k) { "$($Sync.CoreNames[$k - 1])" } else { "Cœur $k" }); T = $null; L = [int][math]::Round($v) } }) }
# noms réels des cartes (Win32_VideoController, lus une fois) : NVIDIA pour NVAPI, sinon carte dédiée puis toute carte
if ($null -eq $Sync.GpuNames) { try { $Sync.GpuNames = @(Get-CimInstance Win32_VideoController -Property Name -ErrorAction Stop | ForEach-Object { "$($_.Name)".Trim() } | Where-Object { $_ -and $_ -notmatch 'Basic|Microsoft|Remote|Virtual|Parsec|Meta' }) } catch { $Sync.GpuNames = @() } }
$nvN = @($Sync.GpuNames | Where-Object { $_ -match 'NVIDIA' }); $anyN = @($Sync.GpuNames)
# NVIDIA : NVAPI d'abord (natif, sans processus) ; « pas de pilote NVIDIA » mémorisé pour la session (avant : 2 exceptions
# levées à chaque relevé), nvidia-smi alors inutile (NVAPI est installé avec tout pilote NVIDIA)
$r.Smi = ''
if ($Sync.NvapiNone) { $r.NvDiag = 'pas de pilote NVIDIA' }
else {
    try { $k = 0; $r.GpuSrc = 'NVAPI'; $r.Gpu = @([_OlivM.NvTemp]::Read() | ForEach-Object { @{ N = $(if ($nvN.Count -gt $k) { $nvN[$k] } else { 'NVIDIA' }); T = [int]$_ }; $k++ }) } catch { $null = $_ }
    $r.NvDiag = "$([_OlivM.NvTemp]::Diag)"; if ($r.NvDiag -eq 'pas de pilote NVIDIA') { $Sync.NvapiNone = $true }
}
# nvidia-smi, seulement si NVAPI ne donne rien : System32 (pilotes récents), dossier NVSMI (anciens), sinon magasin de
# pilotes (nv_dispi.inf_*) ; délai maximal de 3 s (processus arrêté au-delà : avant, un nvidia-smi sans réponse figeait les
# relevés sans aucun signe), résultat repris pendant 10 s (avant : un processus lancé à chaque relevé)
if (-not @($r.Gpu).Count -and -not $Sync.NvapiNone) {
    $cand = @("$env:windir\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")
    # chemin trouvé gardé pour la session (recherche dans le magasin de pilotes faite une seule fois)
    if ($Sync.SmiPath) { $cand = @($Sync.SmiPath) + $cand }
    elseif ($null -eq $Sync.SmiPath -and -not (@($cand | Where-Object { Test-Path -LiteralPath $_ }).Count)) {
        $Sync.SmiPath = ''
        try { $x = @(Get-ChildItem -Path "$env:windir\System32\DriverStore\FileRepository" -Directory -Filter 'nv*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'nvidia-smi.exe' } | Where-Object { Test-Path -LiteralPath $_ }); if ($x.Count) { $Sync.SmiPath = $x[0]; $cand += $x[0] } } catch { $null = $_ }
    }
    foreach ($p in $cand) { if (Test-Path -LiteralPath $p) { $r.Smi = $p; break } }
    if ($r.Smi) {
        if (-not $Sync.SmiAt -or ([DateTime]::UtcNow - $Sync.SmiAt).TotalSeconds -ge 10) {
            $Sync.SmiAt = [DateTime]::UtcNow; $Sync.SmiGpu = @()
            try {
                $smiInfo = [Diagnostics.ProcessStartInfo]::new($r.Smi, '--query-gpu=name,temperature.gpu --format=csv,noheader,nounits')
                $smiInfo.UseShellExecute = $false; $smiInfo.RedirectStandardOutput = $true; $smiInfo.CreateNoWindow = $true
                $smiProc = [Diagnostics.Process]::Start($smiInfo)
                try {
                    $smiOut = $smiProc.StandardOutput.ReadToEndAsync()
                    if ($smiProc.WaitForExit(3000)) {
                        $Sync.SmiGpu = @("$($smiOut.Result)" -split "`r?`n" | ForEach-Object { $a = "$_" -split ','; if ($a.Count -ge 2 -and "$($a[1])".Trim() -match '^\d+$') { @{ N = $a[0].Trim(); T = [int]$a[1].Trim() } } })
                    } else { try { $smiProc.Kill() } catch { $null = $_ }; $r.SmiDiag = 'nvidia-smi sans réponse en 3 s' }
                } finally { $smiProc.Dispose() }
            } catch { $null = $_ }
        }
        $r.GpuSrc = 'SMI'; $r.Gpu = @($Sync.SmiGpu | Where-Object { $_ } | ForEach-Object { $_.Clone() })
    }
}
# carte graphique sans NVAPI ni nvidia-smi (AMD, Intel) : données de performance du pilote, comme le Gestionnaire des
# tâches (_OlivM.GpuTemp)
if (-not @($r.Gpu).Count) { try { $k = 0; $r.GpuSrc = 'KMT'; $r.Gpu = @([_OlivM.GpuTemp]::Read() | ForEach-Object { @{ N = $(if ($anyN.Count -gt $k) { $anyN[$k] } else { 'Carte graphique' }); T = [int]$_ }; $k++ }) } catch { $null = $_ }; $r.KmtDiag = "$([_OlivM.GpuTemp]::Diag)" }
# disques : liste par CIM (Win32_DiskDrive + MSFT_PhysicalDisk, sans charger le module Storage, lent au 1er appel),
# lue une fois par session ; NVMe = journal de santé (IOCTL), autres = compteur de fiabilité associé ; relevé toutes les
# 30 s, dernière valeur reprise entre deux (avant : à chaque relevé, commande SMART ou NVMe envoyée au disque toutes les 2 s,
# qui le sortait de ses états d'économie d'énergie)
$r.Disk = @()
if ($Sync.TempDiskAt -and ([DateTime]::UtcNow - $Sync.TempDiskAt).TotalSeconds -lt 30) { $r.Disk = @($Sync.TempDiskLast | Where-Object { $_ } | ForEach-Object { $_.Clone() }) }
else {
$Sync.TempDiskAt = [DateTime]::UtcNow
try {
    if (-not $Sync.TempDisks) {
        $pds = @{}; try { foreach ($x in @(Get-CimInstance -Namespace root\Microsoft\Windows\Storage -ClassName MSFT_PhysicalDisk -ErrorAction Stop)) { $pds["$($x.DeviceId)"] = $x } } catch { $null = $_ }
        $Sync.TempDisks = @(Get-CimInstance Win32_DiskDrive -Property Index, Model, PNPDeviceID -ErrorAction Stop | Sort-Object Index | ForEach-Object {
            $pd = $pds["$($_.Index)"]
            $nvme = $false; try { $nvme = [bool]([_OlivM.Nvme]::HealthLog([int]$_.Index)) } catch { $nvme = $false }
            $ty = $(if ($nvme) { 'NVMe' } elseif ($pd -and [int]$pd.MediaType -eq 3) { 'HDD' } elseif ($pd -and [int]$pd.MediaType -eq 4) { 'SSD' } else { 'disque' })
            @{ Id = [int]$_.Index; Name = $(if ($pd -and $pd.FriendlyName) { "$($pd.FriendlyName)" } else { "$($_.Model)" }); Ty = $ty; Nvme = $nvme; Pd = $pd; Pnp = "$($_.PNPDeviceID)" } })
    }
    # SATA : attributs SMART (root\wmi, même source que la carte Stockage) : C2 (194) puis BE (190), octet bas brut
    $smart = @{}
    if (@($Sync.TempDisks | Where-Object { -not $_.Nvme }).Count) {
        try { foreach ($x in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSStorageDriver_FailurePredictData -ErrorAction Stop)) {
            $v = [byte[]]$x.VendorSpecific; $tt = $null
            foreach ($want in 194, 190) { for ($i = 2; $i + 12 -le 362 -and $i + 12 -le $v.Length; $i += 12) { if ([int]$v[$i] -eq $want -and $v[$i + 5] -gt 0 -and $v[$i + 5] -lt 120) { $tt = [int]$v[$i + 5]; break } }; if ($null -ne $tt) { break } }
            if ($null -ne $tt) { $smart["$($x.InstanceName)"] = $tt } } } catch { $null = $_ }
    }
    foreach ($d in @($Sync.TempDisks)) {
        $t = $null
        if (-not $d.Nvme -and $d.Pnp) { foreach ($k in $smart.Keys) { if ($k -like ($d.Pnp + '*')) { $t = $smart[$k]; break } } }
        if ($d.Nvme) { try { $nv = [_OlivM.Nvme]::HealthLog($d.Id); if ($nv) { $x = [int]([BitConverter]::ToUInt16($nv, 1)) - 273; if ($x -gt 0 -and $x -lt 150) { $t = $x } } } catch { $null = $_ } }
        if ($null -eq $t -and $d.Pd -and -not $smart.Count) { try { $rc = Get-CimAssociatedInstance -InputObject $d.Pd -ResultClassName MSFT_StorageReliabilityCounter -ErrorAction Stop | Select-Object -First 1; if ($rc.Temperature -gt 0 -and $rc.Temperature -lt 150) { $t = [int]$rc.Temperature } } catch { $null = $_ } }
        # nom court : sans capacité (250GB, 1TB...) ni type (SSD, HDD, NVMe), déjà dans la carte Stockage
        $nm = ($d.Name -replace '(?i)\b\d+([.,]\d+)?\s?(GB|TB|Go|To|G|T)\b', '' -replace '(?i)\b(SSD|HDD|NVMe)\b', '' -replace '\s{2,}', ' ').Trim()
        if (-not $nm) { $nm = $d.Name }
        $r.Disk += @{ N = $nm; T = $t; Id = $d.Id }
    }
    # même modèle en double (2 x 860 EVO) : lettres de lecteur de chaque disque (carte Stockage), sinon n° de disque
    foreach ($grp in @($r.Disk | Group-Object { $_.N } | Where-Object { $_.Count -gt 1 })) {
        foreach ($x in $grp.Group) {
            $lt = "$((@($Sync.InfoSlow.Disks) | Where-Object { $_ -and "$($_.Id)" -eq "$($x.Id)" } | Select-Object -First 1).Letters)"
            $x.N = '{0} ({1})' -f $x.N, $(if ($lt) { $lt } else { "disque $($x.Id)" })
        }
    }
} catch { $null = $_ }
$Sync.TempDiskLast = @($r.Disk | ForEach-Object { $_.Clone() })
}
# ventilateurs des cartes NVIDIA (tr/min, NVAPI) ; batterie (température si le contrôleur la donne, puissance signée)
$r.Fans = @()
if (-not $Sync.NvapiNone) { try { $k = 0; $r.Fans = @([_OlivM.NvTemp]::Fans() | ForEach-Object { if ($_ -ge 0) { @{ N = $(if ($nvN.Count -gt $k) { $nvN[$k] } else { 'NVIDIA' }); V = [int]$_ } }; $k++ }) } catch { $r.Fans = @() } }
try { $r.Bat = @([_OlivM.Bat]::Read() | ForEach-Object { $p = "$_" -split '\|'; @{ T = $(if ($p[0]) { [int]$p[0] } else { $null }); W = $(if ($p[1]) { [math]::Round([double]$p[1] / 1000, 1) } else { $null }); S = $p[2] } }) } catch { $r.Bat = @() }
# numéro du relevé : affiché une seule fois par l'interface (Show-TempReading)
$r.Seq = 1 + [int]$Sync.TempSeq; $Sync.TempSeq = $r.Seq
$Sync.MonTemp = $r
}
# boucle du fil des capteurs : un relevé par demande (demandes arrivées pendant un relevé regroupées), arrêt à la fermeture ;
# sortie d'erreur du relevé ignorée (elle s'accumulerait dans ce fil permanent)
while (-not $Sync.InfoStop) {
    [void]$Sync.TempWake.WaitOne(1000)
    if ($Sync.InfoStop) { break }
    if (-not $Sync.TempWant) { continue }
    $Sync.TempWant = $false
    try { $null = & $TempRead 2>$null } catch { Write-Ignored 'Températures' $_ }
}
if ($cs) { try { Remove-CimSession -CimSession $cs -ErrorAction Stop } catch { $null = $_ } }
'@
# relevé demandé au fil des capteurs, lancé s'il ne tourne pas (premier appel, ou fil arrêté par une erreur : relancé)
function Request-TempReading {
    if (-not $BgJobs.ContainsKey('Temp')) { Start-BgJob 'Temp' $MonTempScript }
    $Sync.TempWant = $true; [void]$Sync.TempWake.Set()
}
# relevé arrivé (nouveau numéro) : carte Températures de l'Accueil et en-tête du moniteur ; appelé par les minuteurs des
# températures (Accueil, moniteur) toutes les 500 ms
# source réelle d'une température, pour l'infobulle (avant : « pilote NVIDIA » écrit pour toute carte graphique, AMD et Intel
# comprises)
function Get-TempSourceText([string]$Kind, [string]$Name, [string]$Src) {
    if ($Kind -eq 'Cpu') { return $(if ($Src -eq 'PawnIO') { 'Processeur : capteurs internes, lus par le pilote PawnIO.' } else { '' }) }
    'Carte graphique : {0} ({1}).' -f $Name, $(switch ($Src) { 'NVAPI' { 'lue par le pilote NVIDIA' } 'SMI' { 'lue par l''outil nvidia-smi du pilote NVIDIA' } default { 'donnée par le pilote à Windows, comme dans le Gestionnaire des tâches' } })
}
function Show-TempReading {
    $r = $Sync.MonTemp; if (-not $r -or "$($r.Seq)" -eq "$($script:TempShown)") { return }
    $script:TempShown = $r.Seq
    # 1er relevé de la session : résultat au journal (diagnostic quand rien ne s'affiche)
    if (-not $script:TempLogged) { $script:TempLogged = $true; Write-FileLog ('Températures : processeur {0}, carte graphique {1} (nvidia-smi : {2}).' -f $(if ($null -ne $r.Cpu) { "$($r.Cpu) °C" } else { 'non fournie' }), $(if (@($r.Gpu).Count) { (@($r.Gpu | ForEach-Object { "$($_.N) $($_.T) °C" }) -join ', ') } else { 'non fournie' }), $(if ($r.Smi) { $r.Smi } elseif ($r.NvDiag -eq 'pas de pilote NVIDIA') { 'sans objet' } else { 'non lancé' })) 'APP'; Write-FileLog ('Températures, détail : processeur {2}, par cœur {3} ; NVAPI {0} ; pilote graphique {1}.' -f $r.NvDiag, $r.KmtDiag, $(if ($r.CpuSrc) { "$($r.CpuSrc) ($($r.CpuDiag))" } elseif ($r.CpuDiag) { $r.CpuDiag } else { 'ACPI' }), $(if ($r.SmuDiag) { $r.SmuDiag } else { 'non lu' })) 'APP'}
    if ($r.SmuDiag -and -not $script:SmuLogged) { $script:SmuLogged = $true; Write-FileLog ('Températures par cœur : {0} ({1}).' -f $r.SmuDiag, $Sync.CpuName) }
    # Accueil : carte Températures (actuel, min, max de la session)
    try {
        Update-TempCard $r
    } catch { Write-Ignored 'Températures (Accueil)' $_ }
    $t = $MonUI.Temps; if (-not $t) { return }
    $t.Inlines.Clear(); $tip = @()
    # $Deg et $run : noms distincts (PowerShell ne distingue pas la casse, un « $v = Run » écrasait la valeur « $V »)
    $add = { param($Lab, [int]$Deg)
        if ($t.Inlines.Count) { $t.Inlines.Add([Windows.Documents.Run]::new('   ')) }
        $l = [Windows.Documents.Run]::new("$Lab "); $l.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush'); $t.Inlines.Add($l)
        $run = [Windows.Documents.Run]::new("$Deg °C"); $run.FontWeight = [Windows.FontWeights]::SemiBold
        $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, $(if ($Deg -ge 90) { 'ErrFgBrush' } elseif ($Deg -ge 75) { 'WarnFgBrush' } else { 'OkFgBrush' })); $t.Inlines.Add($run) }
    if ($null -ne $r.Cpu) { & $add 'Processeur' $r.Cpu; $tip += Get-TempSourceText 'Cpu' '' $r.CpuSrc }
    foreach ($g in @($r.Gpu)) { & $add 'Carte graphique' $g.T; $tip += Get-TempSourceText 'Gpu' $g.N $r.GpuSrc }
    $tip = @($tip | Where-Object { $_ }); $t.ToolTip = $(if ($tip.Count) { ($tip + 'Orange dès 75 °C, rouge dès 90 °C.') -join "`n" } else { $null })
}
# en-tête : Nom puis, par colonne, total du poste (grand, teinté) et libellé ; clic = tri (nouveau clic : sens inverse)
function New-MonHead {
    $h = $MonUI.Head; $h.Children.Clear(); $h.ColumnDefinitions.Clear(); $MonUI.HeadCells = @{}
    $c0 = [Windows.Controls.ColumnDefinition]::new(); [void]$h.ColumnDefinitions.Add($c0)
    foreach ($c in $MonCols) { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = [Windows.GridLength]::new($c.W); [void]$h.ColumnDefinitions.Add($cd) }
    $cells = @(@{ K = 'Name'; T = 'Nom' }) + $MonCols
    for ($i = 0; $i -lt $cells.Count; $i++) {
        $c = $cells[$i]
        $b = [Windows.Controls.Border]::new(); $b.Padding = New-Thickness 8 6 8 6; $b.Cursor = [Windows.Input.Cursors]::Hand; $b.Background = [Windows.Media.Brushes]::Transparent; $b.Tag = $c.K
        if ($i) { $b.BorderThickness = New-Thickness 1 0 0 0; $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') }
        $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Bottom'
        $big = New-Text ''; $big.FontSize = 17; $big.HorizontalAlignment = $(if ($i) { 'Right' } else { 'Left' })
        $lab = New-Text $c.T 'Muted'; $lab.HorizontalAlignment = $(if ($i) { 'Right' } else { 'Left' })
        [void]$sp.Children.Add($big); [void]$sp.Children.Add($lab); $b.Child = $sp
        $b.Add_MouseLeftButtonUp({
                param($s, $e)
                $k = "$($s.Tag)"
                if ($MonUI.Sort -eq $k) { $MonUI.Desc = -not $MonUI.Desc } else { $MonUI.Sort = $k; $MonUI.Desc = ($k -ne 'Name') }
                Update-MonHead; Update-MonList
            })
        [Windows.Controls.Grid]::SetColumn($b, $i); [void]$h.Children.Add($b)
        $b.ToolTip = $(switch ($c.K) {
                'Cpu' { 'Processeur : part du temps processeur (tous les cœurs) ; en tête, charge totale du poste' }
                'Mem' { 'Mémoire privée du processus ; en tête, mémoire physique utilisée' }
                'Disk' { 'Lectures et écritures du processus (fichiers, et certaines entrées/sorties hors disque) ; en tête, activité réelle des disques' }
                'Net' { 'Débit TCP du processus (UDP non mesuré par Windows par processus) ; en tête, part de la vitesse des cartes réseau utilisée' }
                default { 'Trier par nom' }
            })
        $MonUI.HeadCells[$c.K] = @{ Border = $b; Big = $big; Label = $lab; Title = $c.T }
    }
    Update-MonHead
}
# vitesse d'actualisation (comme le Gestionnaire des tâches), choisie dans une liste ouverte par le bouton, mémorisée
$MonRateFile = Join-Path (Get-LogPath 'Etat') 'moniteur-actualisation.txt'
$MonRates = [ordered]@{ 500 = 'Rapide (0,5 s)'; 1000 = 'Normale (1 s)'; 3000 = 'Lente (3 s)'; 0 = 'Pause' }
$MonUI.Rate = 1000
try {
    if (Test-Path -LiteralPath $MonRateFile) { $v = [int][IO.File]::ReadAllText($MonRateFile).Trim(); if ($MonRates.Contains($v)) { $MonUI.Rate = $v } }
} catch { Write-Ignored 'Moniteur de ressources (actualisation mémorisée)' $_ }
function New-MonRateBar {
    $MonUI.RateBtns = @()
    foreach ($k in $MonRates.Keys) {
        $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('SegBtn'); $b.DataContext = [int]$k
        $b.Content = $(switch ([int]$k) { 500 { '0,5 s' } 1000 { '1 s' } 3000 { '3 s' } default { 'Pause' } }); $b.ToolTip = $MonRates[[object]$k]
        $b.Add_Click({ param($s, $e) Set-MonRate ([int]$s.DataContext) }); [void]$MonUI.Rates.Children.Add($b); $MonUI.RateBtns += $b
    }
    Set-MonRate $MonUI.Rate $false
}
function Set-MonRate([int]$Ms, [bool]$Save = $true) {
    $MonUI.Rate = $Ms
    foreach ($b in @($MonUI.RateBtns)) { $b.Tag = $(if ([int]$b.DataContext -eq $Ms) { 'on' } else { '' }) }
    if ($MonUI.Timer) {
        $MonUI.Timer.Stop()
        if ($Ms -gt 0) { $MonUI.Timer.Interval = [TimeSpan]::FromMilliseconds($Ms); $MonUI.Timer.Start() }
    }
    if ($Save) { try { [IO.File]::WriteAllText($MonRateFile, "$Ms") } catch { Write-Ignored 'Moniteur de ressources (actualisation)' $_ } }
}
function Update-MonHead {
    foreach ($k in @($MonUI.HeadCells.Keys)) {
        $hc = $MonUI.HeadCells[$k]
        $arrow = $(if ($MonUI.Sort -eq $k) { $(if ($MonUI.Desc) { ' ' + [char]0x25BE } else { ' ' + [char]0x25B4 }) } else { '' })
        $t = $hc.Title + $arrow; if ($hc.Label.Text -ne $t) { $hc.Label.Text = $t }
        $hc.Label.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($MonUI.Sort -eq $k) { 'FgBrush' } else { 'MutedBrush' }))
    }
    $tot = $MonUI.Totals; if (-not $tot) { return }
    foreach ($c in $MonCols) {
        $hc = $MonUI.HeadCells[$c.K]; $v = $tot[$c.K]
        $txt = $(if ($null -eq $v -or $v -lt 0) { '' } else { '{0:N0} %' -f $v })
        if ($hc.Big.Text -ne $txt) { $hc.Big.Text = $txt }
        $hc.Border.Background = $(if ($txt) { Get-HeatBrush ($v / 100) } else { [Windows.Media.Brushes]::Transparent })
    }
}
# regroupement : même exécutable dans la même section ; section Applications pour tout le groupe si l'un de ses
# processus a une fenêtre ; nom et icône du groupe = ceux de son plus ancien processus. Boucles simples (avant : un
# Where-Object et un Sort-Object par groupe à chaque relevé, plusieurs centaines d'appels de pipeline par seconde)
function Group-MonProc($Procs) {
    $byName = @{}
    foreach ($p in $Procs) { $k = "$($p.Name)"; $l = $byName[$k]; if (-not $l) { $l = [Collections.Generic.List[object]]::new(); $byName[$k] = $l }; $l.Add($p) }
    $groups = @{}
    foreach ($k in $byName.Keys) {
        $list = $byName[$k]
        $hasApp = $false; foreach ($p in $list) { if ($p.Kind -eq 0) { $hasApp = $true; break } }
        foreach ($p in $list) {
            $kind = $(if ($p.Kind -eq 2) { 2 } elseif ($hasApp) { 0 } else { 1 })
            $gk = '{0}|{1}' -f $kind, $k
            $g = $groups[$gk]; if (-not $g) { $g = @{ Key = $gk; Kind = $kind; Name = $k; Procs = [Collections.Generic.List[object]]::new() }; $groups[$gk] = $g }
            $g.Procs.Add($p)
        }
    }
    foreach ($g in $groups.Values) {
        $first = $null; $cpu = [double]0; $mem = [double]0; $disk = [double]0; $net = [double]0
        foreach ($p in $g.Procs) {
            if ($null -eq $first -or [long]$p.Created -lt [long]$first.Created) { $first = $p }
            $cpu += $p.Cpu; $mem += $p.Private; $disk += $p.Disk; $net += $p.Net
        }
        $g.Desc = $(if ($first.Desc) { $first.Desc } else { $first.Name }); $g.Path = $first.Path
        $g.Cpu = $cpu; $g.Mem = $mem; $g.Disk = $disk; $g.Net = $net
    }
    $groups
}
# ordre d'une liste (groupes ou processus) : indices calculés par _OlivM.ProcMon.Order (tri natif) ; $Num : clé numérique
# (ou $null), $Name : nom (ou $null)
function Get-MonSorted($Items, [string]$Num, [string]$Name, [bool]$Desc) {
    if ($null -eq $Items) { return , @() }
    $n = $Items.Count; if ($n -lt 2) { return , @($Items) }
    $nv = $null; $sv = $null
    if ($Num) { $nv = [double[]]::new($n); for ($i = 0; $i -lt $n; $i++) { $nv[$i] = [double]$Items[$i].$Num } }
    if ($Name) { $sv = [string[]]::new($n); for ($i = 0; $i -lt $n; $i++) { $sv[$i] = "$($Items[$i].$Name)" } }
    $out = [object[]]::new($n); $k = 0
    foreach ($i in [_OlivM.ProcMon]::Order($nv, $sv, $Desc)) { $out[$k++] = $Items[$i] }
    , $out
}
# relevé : processus (classement, processeur, mémoire, E/S disque, débit TCP) et totaux du poste
# 2.0 b14 : tuiles de performances du moniteur (courbe des 60 derniers relevés, même dessin que l'activité de l'Accueil)
$MonPerfDef = [ordered]@{ Cpu = @('Processeur', 'AccentBrush'); Mem = @('Mémoire', 'MemChartBrush'); Disk = @('Disque', 'DiskChartBrush'); Net = @('Réseau', 'OkFgBrush') }
function New-MonPerfStrip {
    $MonUI.Perf.Children.Clear(); $MonUI.Tiles = @{}
    $MonUI.Perf.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 640) { 2 } else { 4 }); if ($s.Columns -ne $n) { $s.Columns = $n } })
    foreach ($k in $MonPerfDef.Keys) {
        $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(10); $bd.BorderThickness = New-Thickness 1 1 1 1; $bd.Padding = New-Thickness 14 10 14 8; $bd.Margin = New-Thickness 5 0 5 0
        $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
        $bd.Cursor = [Windows.Input.Cursors]::Hand; $bd.Tag = $k; $bd.ToolTip = 'Trier la liste sur cette colonne'
        $bd.Add_MouseLeftButtonUp({ param($s, $e) $MonUI.Sort = "$($s.Tag)"; $MonUI.Desc = $true; Update-MonHead; Update-MonList })
        $sp = [Windows.Controls.StackPanel]::new(); $bd.Child = $sp
        $top = [Windows.Controls.DockPanel]::new(); [void]$sp.Children.Add($top)
        $lab = New-Text $MonPerfDef[$k][0] 'Muted'; [Windows.Controls.DockPanel]::SetDock($lab, 'Left'); [void]$top.Children.Add($lab)
        $det = New-Text '' 'Muted'; $det.TextAlignment = 'Right'; $det.TextTrimming = 'CharacterEllipsis'; $det.Margin = New-Thickness 8 0 0 0; [void]$top.Children.Add($det)
        $val = New-Text '...'; $val.FontSize = 22; $val.FontWeight = [Windows.FontWeights]::SemiBold; [void]$sp.Children.Add($val)
        $cv = [Windows.Controls.Canvas]::new(); $cv.Height = 30; $cv.ClipToBounds = $true; $cv.Margin = New-Thickness 0 4 0 0; [void]$sp.Children.Add($cv)
        $fill = [Windows.Shapes.Polygon]::new(); $fill.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $MonPerfDef[$k][1]); $fill.Opacity = 0.16
        $line = [Windows.Shapes.Polyline]::new(); $line.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, $MonPerfDef[$k][1]); $line.StrokeThickness = 1.6; $line.StrokeLineJoin = 'Round'
        [void]$cv.Children.Add($fill); [void]$cv.Children.Add($line)
        $t = @{ Value = $val; Detail = $det; Canvas = $cv; Fill = $fill; Line = $line; H = [Collections.Generic.List[double]]::new(); Border = $bd }
        $cv.Tag = $t; $cv.Add_SizeChanged({ param($s, $e) Update-MonGraph $s.Tag })
        [void]$MonUI.Perf.Children.Add($bd); $MonUI.Tiles[$k] = $t
    }
}
# points de la courbe : 60 relevés sur la largeur, valeur en % (0 en bas, 100 en haut) ; Close : polygone de remplissage
function Get-MonGraphPoint($Hist, [double]$W, [double]$H, [int]$N, [bool]$Close) {
    $pc = [Windows.Media.PointCollection]::new(); if ($N -lt 2 -or $W -le 0) { return , $pc }
    $step = $W / ($N - 1); $c = @($Hist).Count; $x0 = ($N - $c) * $step
    for ($i = 0; $i -lt $c; $i++) { [void]$pc.Add([Windows.Point]::new($x0 + $i * $step, $H - 1 - [math]::Min([double]1, [math]::Max([double]0, [double]$Hist[$i] / 100)) * ($H - 2))) }
    if ($Close -and $c) { [void]$pc.Add([Windows.Point]::new($W, $H)); [void]$pc.Add([Windows.Point]::new($x0, $H)) }
    , $pc
}
function Update-MonGraph($T) {
    $w = $T.Canvas.ActualWidth; $h = $T.Canvas.ActualHeight; if ($w -le 0 -or $h -le 0) { return }
    $T.Line.Points = Get-MonGraphPoint $T.H $w $h 60 $false; $T.Fill.Points = Get-MonGraphPoint $T.H $w $h 60 $true
}
function Update-MonPerf($Tot, $Mem, [double]$Bits, [double]$Speed) {
    if (-not $MonUI.Tiles) { return }
    foreach ($k in $MonPerfDef.Keys) {
        $t = $MonUI.Tiles[$k]; $v = $Tot[$k]; if ($null -eq $v -or $v -lt 0) { continue }
        $t.H.Add([double]$v); if ($t.H.Count -gt 60) { $t.H.RemoveAt(0) }
        $big = $(switch ($k) {
                'Mem' { if ($Mem) { '{0:N1} Go' -f (([double]$Mem[0] - [double]$Mem[1]) / 1GB) } else { '{0:N0} %' -f $v } }
                'Net' { if ($Bits -ge 0) { if ($Bits -ge 1e6) { '{0:N1} Mbit/s' -f ($Bits / 1e6) } else { '{0:N0} kbit/s' -f ($Bits / 1e3) } } else { '{0:N0} %' -f $v } }
                default { '{0:N0} %' -f $v } })
        $det = $(switch ($k) {
                'Mem' { if ($Mem) { 'sur {0:N1} Go  ·  {1:N0} %' -f ([double]$Mem[0] / 1GB), $v } else { '' } }
                'Disk' { 'temps actif' }
                'Net' { if ($Speed -gt 0) { '{0:N1} % de {1}' -f $v, $(if ($Speed -ge 1e9) { '{0:N0} Gbit/s' -f ($Speed / 1e9) } else { '{0:N0} Mbit/s' -f ($Speed / 1e6) }) } else { '' } }
                default { 'tous les cœurs' } })
        if ($t.Value.Text -ne $big) { $t.Value.Text = $big }; if ($t.Detail.Text -ne $det) { $t.Detail.Text = $det }
        $t.Border.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($MonUI.Sort -eq $k) { 'AccentBrush' } else { 'LineBrush' }))
        Update-MonGraph $t
    }
}
# octets échangés et vitesse de liaison des cartes matérielles (_OlivM.NetIf) ; à défaut, cartes actives qui ont une passerelle.
# Avant : toutes les cartes actives, un même trafic compté deux fois avec un VPN, Hyper-V ou un pont
function Get-MonNet {
    $p = $null; try { $p = [_OlivM.NetIf]::Physical() } catch { Write-Ignored 'Moniteur de ressources (cartes réseau)' $_ }
    if ($p) { return @(($p[0] + $p[1]), $p[2]) }
    $bytes = [double]0; $speed = [double]0
    foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ("$($n.OperationalStatus)" -ne 'Up' -or "$($n.NetworkInterfaceType)" -in 'Loopback', 'Tunnel') { continue }
        try { if (-not $n.GetIPProperties().GatewayAddresses.Count) { continue }; $st = $n.GetIPStatistics(); $bytes += [double]$st.BytesReceived + [double]$st.BytesSent; if ($n.Speed -gt 0) { $speed += [double]$n.Speed } } catch { Write-Ignored 'Moniteur de ressources (carte réseau)' $_ }
    }
    @($bytes, $speed)
}
function Update-MonData {
    if (-not $MonUI.Win) { return }
    $procs = [_OlivM.ProcMon]::Sample()
    $tot = @{ Cpu = [_OlivM.ProcMon]::SystemCpu; Disk = [_OlivM.DiskMon]::Busy() }
    $m = $null; try { $m = [_OlivM.Perf]::Mem() } catch { Write-Ignored 'Moniteur de ressources (mémoire)' $_ }
    if ($m) { $MonUI.RamTotal = [double]$m[0]; $tot.Mem = 100 * ([double]$m[0] - [double]$m[1]) / [math]::Max([double]1, [double]$m[0]) }
    # réseau : débit total des cartes matérielles / somme de leurs vitesses de liaison
    $now = [DateTime]::UtcNow; $nt = Get-MonNet; $bytes = [double]$nt[0]; $speed = [double]$nt[1]
    $pv = $MonUI.NetPrev; $MonUI.NetPrev = @($now, $bytes)
    $tot.Net = $(if ($pv -and $speed -gt 0) { $dt = ($now - $pv[0]).TotalSeconds; $(if ($dt -gt 0.2) { [math]::Min([double]100, 100 * 8 * [math]::Max([double]0, $bytes - $pv[1]) / $dt / $speed) } else { -1 }) } else { -1 })
    $MonUI.Totals = $tot
    try { Update-MonPerf $tot $m $(if ($pv -and ($now - $pv[0]).TotalSeconds -gt 0.2) { 8 * [math]::Max([double]0, $bytes - $pv[1]) / ($now - $pv[0]).TotalSeconds } else { -1 }) $speed } catch { Write-Ignored 'Moniteur de ressources (tuiles)' $_ }
    $MonUI.Data = @{ Groups = (Group-MonProc $procs); Count = @($procs).Count; Time = [DateTime]::Now }
    Update-MonHead; Update-MonList
    Set-MonText $MonUI.Count "$($MonUI.Data.Count)"
}
# ligne (groupe ou processus) : flèche, icône, nom, 4 cellules de valeur teintées
function New-MonRow([bool]$Child) {
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('HoverLine'); $b.CornerRadius = [Windows.CornerRadius]::new(3)
    $g = [Windows.Controls.Grid]::new(); $b.Child = $g; $g.MinHeight = 28
    $c0 = [Windows.Controls.ColumnDefinition]::new(); [void]$g.ColumnDefinitions.Add($c0)
    foreach ($c in $MonCols) { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = [Windows.GridLength]::new($c.W); [void]$g.ColumnDefinitions.Add($cd) }
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'; $sp.Margin = New-Thickness $(if ($Child) { 44 } else { 6 }) 0 8 0
    $ar = New-FoldChevron $false; $ar.Text = ''; $ar.Width = 18; $ar.Cursor = [Windows.Input.Cursors]::Hand
    $ic = [Windows.Controls.Image]::new(); $ic.Width = 16; $ic.Height = 16; $ic.Margin = New-Thickness 2 0 10 0; $ic.VerticalAlignment = 'Center'
    $nm = New-Text ''; $nm.VerticalAlignment = 'Center'; $nm.TextTrimming = 'CharacterEllipsis'
    if (-not $Child) { [void]$sp.Children.Add($ar) }
    [void]$sp.Children.Add($ic); [void]$sp.Children.Add($nm)
    [void]$g.Children.Add($sp)
    $cells = @{}
    for ($i = 0; $i -lt $MonCols.Count; $i++) {
        $cb = [Windows.Controls.Border]::new(); $cb.Padding = New-Thickness 8 0 8 0
        $t = New-Text ''; $t.HorizontalAlignment = 'Right'; $t.VerticalAlignment = 'Center'; $cb.Child = $t
        [Windows.Controls.Grid]::SetColumn($cb, $i + 1); [void]$g.Children.Add($cb)
        $cells[$MonCols[$i].K] = @{ Border = $cb; Text = $t; Lv = -1 }
    }
    $r = @{ Border = $b; Arrow = $ar; Icon = $ic; Name = $nm; Cells = $cells; Child = $Child }
    $b.Tag = $r
    $b.Add_MouseLeftButtonDown({ param($s, $e) Set-MonSelection $s.Tag; if ($e.ClickCount -eq 2 -and -not $s.Tag.Child) { Switch-MonGroup $s.Tag } })
    $ar.Tag = $r
    $ar.Add_MouseLeftButtonDown({ param($s, $e) Switch-MonGroup $s.Tag; $e.Handled = $true })
    $b.Add_MouseRightButtonUp({ param($s, $e) Set-MonSelection $s.Tag; Show-MonMenu $s.Tag })
    Update-WinTextZoom $MonUI.Win $b
    $r
}
function Switch-MonGroup($R) {
    if (-not $R.G -or $R.G.Procs.Count -lt 2) { return }
    $MonUI.Open[$R.G.Key] = -not [bool]$MonUI.Open[$R.G.Key]
    Update-MonList
}
# filtre : groupe retenu si son nom, sa description, le PID ou le chemin d'un de ses processus correspond
function Test-MonMatch($G, [string]$Q) {
    if ((Test-TextHas "$($G.Desc)" $Q) -or (Test-TextHas "$($G.Name)" $Q)) { return $true }
    foreach ($p in $G.Procs) { if ("$($p.Pid)" -eq $Q -or (Test-TextHas "$($p.Path)" $Q)) { return $true } }
    $false
}
function Set-MonValue($R, $V) {
    foreach ($c in $MonCols) {
        $cell = $R.Cells[$c.K]; $val = [double]$V[$c.K]
        # valeur inchangée depuis le relevé précédent (processus au repos : 0 %, 0 Mo/s) : rien à recalculer
        if ($cell.Lv -ge 0 -and $cell.V -eq $val) { continue }
        $cell.V = $val
        $txt = Format-MonValue $c.K $val; if ($cell.Text.Text -ne $txt) { $cell.Text.Text = $txt }
        $lv = [int][math]::Round([math]::Max([double]0, [math]::Min([double]1, (Get-MonFrac $c.K $val))) * 20)
        if ($lv -ne $cell.Lv) { $cell.Lv = $lv; $cell.Border.Background = Get-HeatBrush ($lv / 20) }
    }
}
function Set-MonText($T, [string]$Text) { if ($T.Text -ne $Text) { $T.Text = $Text } }
function Set-MonIcon($R, [string]$Path) {
    if ($R.IconPath -eq $Path) { return }
    # icônes pas encore lues : 12 au plus par relevé, les suivantes aux relevés d'après (avant : toutes lues d'un coup à
    # l'ouverture, 0,5 à 2 s d'interface figée)
    if ($Path -and -not $MonUI.Icons.ContainsKey($Path)) { if ([int]$MonUI.IconBudget -le 0) { return }; $MonUI.IconBudget = [int]$MonUI.IconBudget - 1 }
    $R.IconPath = $Path; $R.Icon.Source = Get-MonIcon $Path
}
# liste : sections, groupes triés, processus des groupes dépliés ; enfants réordonnés seulement si l'ordre change
function Update-MonList {
    if (-not $MonUI.Win -or -not $MonUI.Data) { return }
    $MonUI.IconBudget = 12
    $q = "$($MonUI.Find.Text)".Trim()
    # clé de tri des groupes (valeur, puis nom) et des processus d'un groupe déplié (valeur, ou PID pour le tri par nom)
    $gNum = $(if ($MonUI.Sort -eq 'Name') { $null } else { $MonUI.Sort })
    $pNum = $(switch ($MonUI.Sort) { 'Cpu' { 'Cpu' } 'Mem' { 'Private' } 'Disk' { 'Disk' } 'Net' { 'Net' } default { 'Pid' } })
    $order = [Collections.Generic.List[object]]::new(); $sig = [Text.StringBuilder]::new()
    $liveG = @{}; $liveK = @{}
    # groupes répartis par section (et filtrés) en une seule boucle
    $bySec = @{ 0 = [Collections.Generic.List[object]]::new(); 1 = [Collections.Generic.List[object]]::new(); 2 = [Collections.Generic.List[object]]::new() }
    foreach ($g in $MonUI.Data.Groups.Values) {
        if ($q -and -not (Test-MonMatch $g $q)) { continue }
        $bySec[[int]$g.Kind].Add($g)
    }
    foreach ($sec in $MonSections) {
        $gs = $bySec[[int]$sec.K]
        if (-not $gs.Count) { continue }
        $hk = "sec|$($sec.K)"
        $h = $MonUI.Groups[$hk]
        if (-not $h) {
            $tb = New-Text ''; $tb.FontSize = 15; $tb.FontWeight = [Windows.FontWeights]::SemiBold; $tb.Margin = New-Thickness 8 14 0 6
            $h = @{ Border = $tb; Header = $true }; $MonUI.Groups[$hk] = $h; Update-WinTextZoom $MonUI.Win $tb
        }
        $nProc = 0; foreach ($g in $gs) { $nProc += $g.Procs.Count }
        Set-MonText $h.Border ('{0} ({1})' -f $sec.T, $nProc)
        $liveG[$hk] = 1; $order.Add($h.Border); [void]$sig.Append($hk).Append(',')
        $gs = Get-MonSorted $gs $gNum 'Desc' ([bool]$MonUI.Desc)
        foreach ($g in $gs) {
            $r = $MonUI.Groups[$g.Key]; if (-not $r) { $r = New-MonRow $false; $MonUI.Groups[$g.Key] = $r }
            $r.G = $g; $liveG[$g.Key] = 1
            $n = $g.Procs.Count; $open = $n -gt 1 -and [bool]$MonUI.Open[$g.Key]
            Set-MonText $r.Name $(if ($n -gt 1) { '{0} ({1})' -f $g.Desc, $n } else { "$($g.Desc)" })
            Set-MonText $r.Arrow $(if ($n -lt 2) { '' } else { Get-FoldGlyph $open })
            Set-MonIcon $r $g.Path
            Set-MonValue $r $g
            $order.Add($r.Border); [void]$sig.Append($g.Key).Append(',')
            if ($open) {
                foreach ($p in (Get-MonSorted $g.Procs $pNum $null ($MonUI.Sort -ne 'Name' -and [bool]$MonUI.Desc))) {
                    $kk = '{0}|{1}' -f $p.Pid, $p.Created
                    $c = $MonUI.Kids[$kk]; if (-not $c) { $c = New-MonRow $true; $MonUI.Kids[$kk] = $c }
                    $c.P = $p; $c.G = $g; $liveK[$kk] = 1
                    Set-MonText $c.Name ('{0}  (PID {1})' -f $(if ($p.Desc) { $p.Desc } else { $p.Name }), $p.Pid)
                    Set-MonIcon $c $p.Path
                    Set-MonValue $c @{ Cpu = $p.Cpu; Mem = [double]$p.Private; Disk = $p.Disk; Net = $p.Net }
                    $order.Add($c.Border); [void]$sig.Append($kk).Append(',')
                }
            }
        }
    }
    foreach ($k in @($MonUI.Groups.Keys)) { if (-not $liveG.ContainsKey($k)) { if ($MonUI.Sel -eq $MonUI.Groups[$k]) { Set-MonSelection $null }; $MonUI.Groups.Remove($k) } }
    foreach ($k in @($MonUI.Kids.Keys)) { if (-not $liveK.ContainsKey($k)) { if ($MonUI.Sel -eq $MonUI.Kids[$k]) { Set-MonSelection $null }; $MonUI.Kids.Remove($k) } }
    $s = $sig.ToString()
    if ($s -ne $MonUI.Order) {
        $MonUI.Order = $s
        # lignes déplacées à leur nouvelle place, disparues retirées (avant : liste vidée puis remplie, défilement et survol
        # perdus à chaque relevé trié par processeur)
        $ch = $MonUI.List.Children
        for ($i = 0; $i -lt $order.Count; $i++) {
            $el = $order[$i]
            if ($i -lt $ch.Count -and [object]::ReferenceEquals($ch[$i], $el)) { continue }
            $at = $ch.IndexOf($el); if ($at -ge 0) { $ch.RemoveAt($at) }
            $ch.Insert($i, $el)
        }
        while ($ch.Count -gt $order.Count) { $ch.RemoveAt($ch.Count - 1) }
    }
    $MonUI.Hint.Text = $(if ($order.Count) { '' } elseif ($q) { 'Aucun processus pour ce filtre.' } else { 'Relevé en cours...' })
    $MonUI.Hint.Visibility = $(if ($MonUI.Hint.Text) { 'Visible' } else { 'Collapsed' })
}
function Set-MonSelection($R) {
    if ($MonUI.Sel -and $MonUI.Sel.Border -and -not $MonUI.Sel.Header) { $MonUI.Sel.Border.ClearValue([Windows.Controls.Border]::BackgroundProperty) }
    $MonUI.Sel = $(if ($R -and -not $R.Header) { $R } else { $null })
    if ($MonUI.Sel) { $MonUI.Sel.Border.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') }
    $MonUI.EndTask.IsEnabled = $MonUI.Sel -and -not (Test-MonProtected $MonUI.Sel)
}
# cible d'une action : processus (ligne dépliée) ou tous les processus du groupe
function Get-MonTargetProc($R) { if ($R.Child) { @($R.P) } else { @($R.G.Procs) } }
function Test-MonProtected($R) {
    foreach ($p in @(Get-MonTargetProc $R)) { if ($p.Pid -le 4 -or $p.Pid -eq $PID -or "$($p.Name)" -in $MonProtected) { return $true } }
    $false
}
function Show-MonMenu($R) {
    $prot = Test-MonProtected $R
    $own = @(Get-MonTargetProc $R | Where-Object { $_.Pid -eq $PID }).Count -gt 0
    $why = $(if ($own) { 'Processus de l''application elle-même' } elseif ($prot) { 'Processus critique de Windows : protégé' } else { '' })
    $path = @(Get-MonTargetProc $R | Where-Object { $_.Path } | Select-Object -First 1 | ForEach-Object { $_.Path })
    $m = [Windows.Controls.ContextMenu]::new(); $m.PlacementTarget = $R.Border
    $add = {
        param([string]$Head, [scriptblock]$Act0, [bool]$On, [string]$Tip)
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $Head; $mi.IsEnabled = $On; $mi.Tag = $R
        if ($Tip) { $mi.ToolTip = $Tip; [Windows.Controls.ToolTipService]::SetShowOnDisabled($mi, $true) }
        if ($Act0) { $mi.Add_Click($Act0) }
        [void]$m.Items.Add($mi)
    }
    if ($R.Child) {
        & $add 'Terminer le processus' { param($s, $e) Stop-MonTarget $s.Tag $false } (-not $prot) $why
        & $add 'Terminer l''arborescence de processus' { param($s, $e) Stop-MonTarget $s.Tag $true } (-not $prot) $why
    } else {
        & $add $(if ($R.G.Procs.Count -gt 1) { "Terminer la tâche ($($R.G.Procs.Count) processus)" } else { 'Terminer la tâche' }) { param($s, $e) Stop-MonTarget $s.Tag $false } (-not $prot) $why
    }
    [void]$m.Items.Add([Windows.Controls.Separator]::new())
    $tip = $(if ($path.Count) { '' } else { 'Chemin de l''exécutable non lisible (processus protégé)' })
    $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = 'Afficher dans l''Explorateur'; $mi.IsEnabled = $path.Count -gt 0; $mi.Tag = "$($path | Select-Object -First 1)"
    if ($tip) { $mi.ToolTip = $tip; [Windows.Controls.ToolTipService]::SetShowOnDisabled($mi, $true) }
    $mi.Add_Click({ param($s, $e) Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $s.Tag) })
    [void]$m.Items.Add($mi)
    $m.IsOpen = $true
}
# PID descendants (à toute profondeur) d'un processus, d'après la liste { Pid ; Parent } de tous les processus
function Get-MonDescendant([int]$Root, $All) {
    $seen = [Collections.Generic.HashSet[int]]::new(); $todo = [Collections.Generic.Queue[int]]::new(); $todo.Enqueue($Root)
    while ($todo.Count) { $x = $todo.Dequeue(); foreach ($c in @($All | Where-Object { [int]$_.Parent -eq $x -and [int]$_.Pid -ne $x })) { if ($seen.Add([int]$c.Pid)) { $todo.Enqueue([int]$c.Pid) } } }
    @($seen)
}
# processus encore celui du relevé : même PID et même heure de création (FILETIME du moniteur, 1 s de tolérance) ; heure
# inconnue ou illisible (processus non ouvrable) : accepté seulement si le nom est toujours le même (revue 1.20.16, X-09)
function Test-MonSameProc([int]$ProcId, [long]$Created, [string]$Name = '') {
    $sp = Get-Process -Id $ProcId -ErrorAction SilentlyContinue; if (-not $sp) { return $false }
    $same = { (-not $Name) -or ($sp.ProcessName -eq ($Name -replace '\.exe$', '')) }
    if (-not $Created) { return (& $same) }
    try { [math]::Abs($sp.StartTime.ToFileTime() - $Created) -lt 10000000 } catch { & $same }
}
function Stop-MonTarget($R, [bool]$Tree) {
    if (Test-MonProtected $R) { return }
    $ps = @(Get-MonTargetProc $R)
    $name = $(if ($R.Child) { "$($R.P.Name) (PID $($R.P.Pid))" } else { "$($R.G.Desc)" })
    $what = $(if ($Tree) { "le processus $name et tous les processus qu'il a lancés" } elseif ($ps.Count -gt 1) { "la tâche $name ($($ps.Count) processus)" } else { "la tâche $name" })
    # arborescence qui contient l'application elle-même (explorer.exe, console qui l'a lancée) : refusée, taskkill /T
    # l'aurait arrêtée aussi
    if ($Tree) {
        $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId -ErrorAction SilentlyContinue | ForEach-Object { @{ Pid = [int]$_.ProcessId; Parent = [int]$_.ParentProcessId } })
        foreach ($p in $ps) { if ($PID -in @(Get-MonDescendant $p.Pid $all)) { Show-Info "Terminer l'arborescence de $name arrêterait aussi Oliv_Maintenance, lancée depuis ce processus : terminer seulement le processus, ou fermer l'application d'abord." 'Warn'; return } }
    }
    if (-not (Confirm-Action ("Terminer $what ?`n`nLes données non enregistrées dans ce programme seront perdues."))) { return }
    $ko = [Collections.Generic.List[string]]::new()
    foreach ($p in $ps) {
        # PID réutilisé par un autre processus pendant la confirmation : ignoré (sinon un autre programme était terminé)
        if (-not (Test-MonSameProc $p.Pid $p.Created "$($p.Name)")) { continue }
        try {
            if ($Tree) {
                $out = & "$env:windir\System32\taskkill.exe" /PID $p.Pid /T /F 2>&1
                if ($LASTEXITCODE -ne 0) { throw ((@($out) -join ' ').Trim()) }
            } else { Stop-Process -Id $p.Pid -Force -ErrorAction Stop }
        } catch {
            # processus déjà terminé avec son parent : pas une erreur
            if (Get-Process -Id $p.Pid -ErrorAction SilentlyContinue) { $ko.Add(('PID {0} : {1}' -f $p.Pid, $_.Exception.Message)) }
        }
    }
    if ($ko.Count) {
        Write-UiLog ('Moniteur de ressources : {0} non terminé - {1}' -f $what, ($ko -join ' ; ')) 'WARN'
        Show-Info ("Impossible de terminer $what.`n`n" + ($ko -join "`n")) 'Warn'
    } else {
        Write-UiLog ('Moniteur de ressources : {0} terminé.' -f $what)
        Add-SessionEvent 'Moniteur' $name $(if ($Tree) { 'arborescence terminée' } else { 'terminé' }) 'ok'
    }
    Update-MonData
}

# PawnIO absent (processeur Intel ou AMD) : pastille sous la ligne Processeur de l'Accueil.
# Installateur officiel 2.2.0 (namazso/PawnIO.Setup, empreinte du manifeste winget vérifiée), mode silencieux.
function Test-PawnAutoDue([bool]$Missing, [bool]$Tried, [bool]$Busy) { $Missing -and -not $Tried -and -not $Busy }
function Start-PawnIoInstall {
    if ($Sync.PawnBusy) { return }
    $Sync.PawnBusy = $true; $InfoUI.TempSig = ''; if ($Sync.MonTemp) { Update-TempCard $Sync.MonTemp }
    Start-BgJob 'PawnSetup' @'
$Sync.PawnSetup = ''
# installateur (pilote noyau, lancé en administrateur) : dossier protégé de l'application, nom unique, jamais %TEMP%
# (inscriptible sans élévation : fichier remplaçable entre le contrôle de l'empreinte et le lancement) ; refusé si ce
# dossier n'est pas protégé ; fichier toujours supprimé, empreinte fausse comprise
try {
    if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non protégé : installation refusée' }
    $d = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils'; [void][IO.Directory]::CreateDirectory($d)
    $f = Join-Path $d ('PawnIO_setup-' + [guid]::NewGuid().ToString('N') + '.exe')
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/namazso/PawnIO.Setup/releases/download/2.2.0/PawnIO_setup.exe' -OutFile $f -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
        if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash -ne '1F519A22E47187F70A1379A48CA604981C4FCF694F4E65B734AAA74A9FBA3032') { throw 'empreinte de l''installateur incorrecte' }
        $p = Start-Process -FilePath $f -ArgumentList '-install', '-silent' -Wait -PassThru
        if ($p.ExitCode -notin 0, 3010) { throw "code de sortie $($p.ExitCode)" }
    } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    $Sync.PawnSetup = 'OK'
} catch { $Sync.PawnSetup = "$($_.Exception.Message)" }
'@
}
$BgJobDone['PawnSetup'] = {
    $Sync.PawnBusy = $false; $InfoUI.TempSig = ''
    if ($Sync.PawnSetup -eq 'OK') { Write-FileLog 'PawnIO installé (température du processeur).' 'APP'; Show-Toast 'PawnIO installé : température du processeur affichée.'; Request-TempReading }
    else { Write-FileLog "Installation de PawnIO en échec : $($Sync.PawnSetup)" 'WARN'; Show-Toast "Installation de PawnIO en échec : $($Sync.PawnSetup)" $false }
}

# Carte Températures de l'Accueil : une section par composant, une ligne par capteur (nom, jauge 20-100 °C, actuel,
# min, max). Lignes reconstruites seulement quand la liste des capteurs change, sinon valeurs mises à jour en place.
# Carte Températures de l'Accueil : une section par composant, une ligne par capteur (nom, mini-courbe des 60 dernières
# secondes, jauge, actuel, min, max). Lignes reconstruites seulement quand la liste des capteurs change.
# Unités : °C (jauge = part de la limite du composant, couleurs de seuil), tr/min (jauge sur 3 000).
# cœurs du relevé, ou à défaut charge de chaque cœur (température absente)
function Get-TempCoreList($R, $Names) {
    $c = @(@($R.Cores) | Where-Object { $_ })
    if ($c.Count) { return $c }
    $i = 0
    foreach ($l in @($R.Loads)) { $i++; @{ N = $(if (@($Names).Count -ge $i) { "$(@($Names)[$i - 1])" } else { 'Cœur {0}' -f $i }); T = $null; L = [int][math]::Round([double]$l) } }
}
function Update-TempCard($R) {
    $p = $InfoUI.TempPanel; if (-not $p) { return }
    $sec = [Collections.Generic.List[object]]::new()
    $cn = ("$($InfoUI.F['Processeur'].Text)" -split '\s+·\s+')[0].Trim(); if (-not $cn) { $cn = 'Processeur' }
    # processeur : ligne principale (température du boîtier ou Tctl, charge totale), détail par cœur (température si lue,
    # charge) ; sans PawnIO : charge seule et pastille d'installation du pilote (plus de zone thermique ACPI)
    $cpu = @(); if ($null -ne $R.Cpu -or $null -ne $R.Load) { $cpu += @{ N = $cn; T = $R.Cpu; L = $R.Load } }
    # 2.0 b22 : cœurs listés même sans température par cœur (charge de chacun, température « - » : avant, rien que la ligne
    # globale sur les processeurs dont la table n'est pas connue, Zen 5...) ; b23 : détail plié par défaut (chevron)
    # 2.0 b22 : PawnIO absent (Intel, AMD Ryzen) : installé tout seul, sans confirmation, une fois par session (demande
    # d'Olivier) ; en échec, la pastille reste pour réessayer
    if (Test-PawnAutoDue ([bool]$R.PawnMissing) ([bool]$script:PawnAutoTried) ([bool]$Sync.PawnBusy)) {
        $script:PawnAutoTried = $true; Write-UiLog 'Température du processeur : installation du pilote PawnIO...' 'APP'
        Invoke-OutOfTick { Start-PawnIoInstall }
    }
    $cores = @(Get-TempCoreList $R $Sync.CoreNames)
    # puces de cœurs (CCD) seulement sans température par cœur (sinon doublon du détail par cœur)
    $coreT = @(@($R.Cores) | Where-Object { $_ -and $null -ne $_.T }).Count -gt 0
    if (-not $coreT) { foreach ($x in @($R.Ccd)) { if ($x) { $cpu += @{ N = "$($x.N)"; T = $x.T; Sub = $true } } } }
    # cœurs : charge transmise (avant : perdue, colonne Charge vide et courbe plate)
    foreach ($x in $cores) { $cpu += @{ N = "$($x.N)"; T = $x.T; L = $x.L; Sub = $true } }
    if ($cpu.Count -or $R.PawnMissing) { $sec.Add(@{ H = 'Processeur'; L = $cpu; Pawn = [bool]$R.PawnMissing; Lim = 90 }) }
    $g = @(@($R.Gpu) | Where-Object { $_ }); if ($g.Count) { $sec.Add(@{ H = 'Carte graphique'; L = (Set-UniqueSensorName @($g | ForEach-Object { @{ N = $_.N; T = $_.T } })); Lim = 90 }) }
    $f = @(@($R.Fans) | Where-Object { $_ }); if ($f.Count) { $sec.Add(@{ H = 'Ventilateurs'; L = (Set-UniqueSensorName @($f | ForEach-Object { @{ N = $_.N; T = $_.V; U = 'tr/min' } })); Lim = 3000 }) }
    $d = @(@($R.Disk) | Where-Object { $_ }); if ($d.Count) { $sec.Add(@{ H = 'Stockage'; L = $d; Lim = 70 }) }
    $bl = @(); $bi = 0
    foreach ($x in @($R.Bat | Where-Object { $_ })) { $bi++; $sfx = $(if (@($R.Bat).Count -gt 1) { " $bi" } else { '' })
        if ($null -ne $x.T) { $bl += @{ N = "Batterie$sfx"; T = $x.T; Lim = 60 } }
}
    if ($bl.Count) { $sec.Add(@{ H = 'Batterie'; L = $bl; Lim = 60 }) }
    if (-not $sec.Count) { if ($p.Children.Count -eq 1 -and $p.Children[0] -is [Windows.Controls.TextBlock]) { $p.Children[0].Text = 'Aucun capteur de ce PC ne fournit de température à Windows.' }; return }
    foreach ($s0 in $sec) { foreach ($x in $s0.L) { if (-not $x.U) { $x.U = '°C' }; if (-not $x.Lim) { $x.Lim = $s0.Lim } } }
    if (-not $InfoUI.TempHist) { $InfoUI.TempHist = @{} }
    foreach ($s0 in $sec) { foreach ($x in $s0.L) { $k = "$($s0.H)|$($x.N)"
        # courbe des cœurs : leur charge, qui montre l'activité (la température d'un cœur varie peu) ; autres lignes : valeur
        $x.HL = [bool]($x.Sub -and $null -ne $x.L); $hv = $(if ($x.HL) { $x.L } else { $x.T })
        if ($null -ne $hv) {
            if (-not $InfoUI.TempHist.ContainsKey($k)) { $InfoUI.TempHist[$k] = [Collections.Generic.List[double]]::new() }
            if ($x.HL) { $hh = $InfoUI.TempHist[$k]; $hh.Add([double]$hv); while ($hh.Count -gt 30) { $hh.RemoveAt(0) } }
        }
        if ($null -eq $x.T) { continue }
        if (-not $InfoUI.TempMin.ContainsKey($k) -or $x.T -lt $InfoUI.TempMin[$k]) { $InfoUI.TempMin[$k] = $x.T }
        if (-not $InfoUI.TempMax.ContainsKey($k) -or $x.T -gt $InfoUI.TempMax[$k]) { $InfoUI.TempMax[$k] = $x.T }
        # historique : 30 relevés (60 s à 2 s)
        if (-not $InfoUI.TempHist.ContainsKey($k)) { $InfoUI.TempHist[$k] = [Collections.Generic.List[double]]::new() }
        if (-not $x.HL) { $h = $InfoUI.TempHist[$k]; $h.Add([double]$x.T); while ($h.Count -gt 30) { $h.RemoveAt(0) } } } }
    $busy = [bool]$Sync.PawnBusy; $st = $false; try { $st = [_OlivM.Stress]::Running } catch { $st = $false }
    $sig = "$([bool]$InfoUI.TempCpuOpen)|$st|" + (@($sec | ForEach-Object { "$($_.H):$($_.Pawn):${busy}:" + (@($_.L | ForEach-Object { $_.N }) -join ',') }) -join ';')
    if ($sig -ne $InfoUI.TempSig) {
        $InfoUI.TempSig = $sig; $p.Children.Clear(); $InfoUI.TempRows = @{}
        if ($st) { [void]$p.Children.Add((New-StressBanner)) }
        $hg = New-TempGrid; $hg.Margin = New-Thickness 8 0 8 2
        $i = 3; foreach ($hh in 'Actuel', 'Min', 'Max', 'Charge') { $tb = [Windows.Controls.TextBlock]::new(); $tb.Text = $hh; $tb.FontSize = 11; $tb.TextAlignment = 'Right'; $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [Windows.Controls.Grid]::SetColumn($tb, $i); [void]$hg.Children.Add($tb); $i++ }
        $tb = [Windows.Controls.TextBlock]::new(); $tb.Text = '60 s'; $tb.FontSize = 11; $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [Windows.Controls.Grid]::SetColumn($tb, 1); [void]$hg.Children.Add($tb)
        [void]$p.Children.Add($hg)
        foreach ($s0 in $sec) {
            $hd = [Windows.Controls.TextBlock]::new(); $hd.Text = $s0.H; $hd.FontWeight = [Windows.FontWeights]::SemiBold; $hd.Margin = New-Thickness 8 8 8 2
            $hd.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'FgBrush'); [void]$p.Children.Add($hd)
            $hasSub = @($s0.L | Where-Object { $_.Sub }).Count -gt 0
            foreach ($x in $s0.L) {
                if ($x.Sub -and -not $InfoUI.TempCpuOpen) { continue }
                $hb = [Windows.Controls.Border]::new(); $hb.Style = $Window.FindResource('HoverPlain')
                $rg = New-TempGrid; $rg.Margin = New-Thickness 8 3 8 3; $hb.Child = $rg
                $n = [Windows.Controls.TextBlock]::new(); $n.Text = $x.N; $n.TextTrimming = 'CharacterEllipsis'; $n.ToolTip = $x.N; $n.VerticalAlignment = 'Center'
                $n.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [void]$rg.Children.Add($n)
                if ($x.Sub) { $n.Margin = New-Thickness 22 0 0 0 }
                elseif ($hasSub) {
                    # chevron commun (New-FoldChevron) devant le nom, comme la ligne Mémoire
                    $n.Inlines.Clear(); $n.Inlines.Add((New-FoldChevron ([bool]$InfoUI.TempCpuOpen) -Run)); $n.Inlines.Add([Windows.Documents.Run]::new('  ' + $x.N))
                    $hb.Cursor = 'Hand'; $hb.ToolTip = $(if ($InfoUI.TempCpuOpen) { 'Masquer le détail par cœur' } else { 'Afficher le détail par cœur' })
                    $hb.Add_MouseLeftButtonUp({ $InfoUI.TempCpuOpen = -not $InfoUI.TempCpuOpen; if ($Sync.MonTemp) { Update-TempCard $Sync.MonTemp } })
                }
                # mini-courbe : polyligne sur 30 points, échelle propre à la ligne (min-max de la fenêtre, 4 unités au moins)
                $cv = [Windows.Controls.Canvas]::new(); $cv.Height = 18; $cv.Margin = New-Thickness 8 0 8 0; $cv.ClipToBounds = $true; $cv.VerticalAlignment = 'Center'
                $pl = [Windows.Shapes.Polyline]::new(); $pl.StrokeThickness = 1.5; $pl.StrokeLineJoin = 'Round'; [void]$cv.Children.Add($pl)
                [Windows.Controls.Grid]::SetColumn($cv, 1); [void]$rg.Children.Add($cv)
                $bg = [Windows.Controls.Border]::new(); $bg.Height = 6; $bg.CornerRadius = [Windows.CornerRadius]::new(3); $bg.Margin = New-Thickness 6 0 14 0; $bg.VerticalAlignment = 'Center'
                $bg.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush')
                $fill = [Windows.Controls.Border]::new(); $fill.CornerRadius = [Windows.CornerRadius]::new(3); $fill.HorizontalAlignment = 'Left'; $bg.Child = $fill
                $bg.Add_SizeChanged({ param($s1) $f1 = $s1.Child; if ($f1.Tag -is [double]) { $f1.Width = [math]::Max([double]4, $s1.ActualWidth * $f1.Tag) } })
                [Windows.Controls.Grid]::SetColumn($bg, 2); [void]$rg.Children.Add($bg)
                $v = @(); foreach ($ci in 3, 4, 5, 6) { $tb = [Windows.Controls.TextBlock]::new(); $tb.TextAlignment = 'Right'; $tb.VerticalAlignment = 'Center'; if ($ci -eq 3) { $tb.FontWeight = [Windows.FontWeights]::SemiBold } else { $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush') }; [Windows.Controls.Grid]::SetColumn($tb, $ci); [void]$rg.Children.Add($tb); $v += $tb }
                [void]$p.Children.Add($hb)
                $InfoUI.TempRows["$($s0.H)|$($x.N)"] = @{ Fill = $fill; Bg = $bg; Cur = $v[0]; Min = $v[1]; Max = $v[2]; Load = $v[3]; Line = $pl; Cv = $cv }
            }
            if ($s0.Pawn) { [void]$p.Children.Add((New-PawnPill)) }
        }
    }
    if ($st -and $InfoUI.StressLabel) { $rm = [_OlivM.Stress]::Remaining; $InfoUI.StressLabel.Text = 'Test de charge en cours : {0}:{1:00} restantes' -f [int][math]::Floor($rm / 60), ($rm % 60) }
    if ($InfoUI.StressWas -and -not $st) { $InfoUI.StressWas = $false; Invoke-OutOfTick { Show-StressResult } }
    foreach ($s0 in $sec) { foreach ($x in $s0.L) {
        $k = "$($s0.H)|$($x.N)"; $w = $InfoUI.TempRows[$k]; if (-not $w) { continue }
        # disque sans capteur (USB, carte SD, RAID, SATA sans attribut 194 / 190) : jamais de valeur, relevé fait (avant :
        # « lecture... » toute la session)
        $w.Load.Text = $(if ($null -ne $x.L) { "$($x.L) %" } else { '' })
        # courbe de charge d'un cœur : échelle fixe de 0 à 100 %, tracée même sans température lue
        if ($x.HL) {
            $h = $InfoUI.TempHist[$k]; $cw = $w.Cv.ActualWidth
            if ($h -and $h.Count -ge 2 -and $cw -gt 10) {
                $pc = [Windows.Media.PointCollection]::new(); $step = $cw / 29.0; $x0 = $cw - ($h.Count - 1) * $step
                for ($j = 0; $j -lt $h.Count; $j++) { $pc.Add([Windows.Point]::new($x0 + $j * $step, 1 + 16.0 * (1 - $h[$j] / 100.0))) }
                $w.Line.Points = $pc
            }
            $w.Line.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, 'AccentBrush'); $w.Cv.ToolTip = 'Charge du cœur sur 60 s'
        }
        if ($null -eq $x.T -and $s0.H -eq 'Processeur') { $w.Cur.Text = [string][char]0x2014; $w.Cur.ToolTip = $(if ($R.PawnMissing) { 'Température non lue : Windows ne la fournit pas, elle se lit par le pilote signé PawnIO (bouton « Afficher la température »).' } else { $(if ($R.SmuDiag -match 'non prise en charge') { 'Température par cœur pas encore lue sur ce modèle de processeur (' + $R.SmuDiag + ') : charge seule.' } else { 'Ce cœur ne fournit pas de température.' }) }); $w.Cur.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); $w.Min.Text = ''; $w.Max.Text = ''; continue }
        if ($null -eq $x.T) { $w.Cur.Text = 'non fournie'; $w.Cur.ToolTip = 'Ce disque ne communique pas sa température à Windows.'; $w.Cur.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); $w.Min.Text = ''; $w.Max.Text = ''; continue }
        $w.Cur.ToolTip = $null
        $isC = $x.U -eq '°C'
        $br = $(if (-not $isC) { 'AccentBrush' } elseif ($x.T -ge $x.Lim) { 'ErrFgBrush' } elseif ($x.T -ge $x.Lim - 15) { 'WarnFgBrush' } else { 'OkFgBrush' })
        # couleurs reposées seulement quand le seuil change (avant : 3 pinceaux par capteur à chaque relevé)
        $chg = $w.LastBr -ne $br; $w.LastBr = $br
        $w.Cur.Text = "$($x.T) $($x.U)"; if ($chg) { $w.Cur.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($isC) { $br } else { 'FgBrush' })) }
        $w.Min.Text = "$($InfoUI.TempMin[$k])"; $w.Max.Text = "$($InfoUI.TempMax[$k])"
        $w.Bg.ToolTip = $(if ($isC) { '{0} °C sur {1} °C, température à ne pas dépasser durablement ({2} %). Orange dès {3} °C, rouge dès {1} °C.' -f $x.T, $x.Lim, [int](100 * $x.T / $x.Lim), ($x.Lim - 15) } else { '{0} {1} (jauge sur {2} {1})' -f $x.T, $x.U, $x.Lim })
        if ($chg) { $w.Fill.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $br) }
        $w.Fill.Tag = [double][math]::Min([double]1, [math]::Max([double]0, $x.T / [double]$x.Lim)); $w.Fill.Width = [math]::Max([double]4, $w.Bg.ActualWidth * $w.Fill.Tag)
        # courbe (cœurs : courbe de charge, tracée plus haut)
        if ($x.HL) { continue }
        $h = $InfoUI.TempHist[$k]; $cw = $w.Cv.ActualWidth; $chh = 18.0
        if ($h -and $h.Count -ge 2 -and $cw -gt 10) {
            # minimum et maximum en une boucle (Measure-Object : deux pipelines par capteur et par relevé)
            $mn = [double]$h[0]; $mx = $mn; foreach ($v in $h) { if ($v -lt $mn) { $mn = [double]$v } elseif ($v -gt $mx) { $mx = [double]$v } }
            if ($mx - $mn -lt 4) { $mid = ($mx + $mn) / 2; $mn = $mid - 2; $mx = $mid + 2 }
            $pc = [Windows.Media.PointCollection]::new(); $step = $cw / 29.0; $x0 = $cw - ($h.Count - 1) * $step
            for ($j = 0; $j -lt $h.Count; $j++) { $pc.Add([Windows.Point]::new($x0 + $j * $step, 1 + ($chh - 2) * (1 - ($h[$j] - $mn) / ($mx - $mn)))) }
            $w.Line.Points = $pc
        }
        if ($chg) { $w.Line.SetResourceReference([Windows.Shapes.Shape]::StrokeProperty, $br) }
    } }
}
# deux capteurs de même nom (2 cartes graphiques identiques) : numérotés « (1) », « (2) » (avant : même clé, une ligne jamais
# mise à jour et l'autre recevant les deux valeurs tour à tour). Renvoie la liste (éléments modifiés sur place).
function Set-UniqueSensorName([object[]]$List) {
    $n = @{}; foreach ($x in $List) { $n["$($x.N)"] = 1 + [int]$n["$($x.N)"] }
    $i = @{}; foreach ($x in $List) { $k = "$($x.N)"; if ($n[$k] -gt 1) { $i[$k] = 1 + [int]$i[$k]; $x.N = '{0} ({1})' -f $k, $i[$k] } }
    , $List
}
function New-TempGrid {
    $g = [Windows.Controls.Grid]::new()
    # valeurs (Actuel, Min, Max, Charge) toujours entières, à largeur fixe ; nom, courbe et jauge se partagent le reste et
    # rétrécissent quand la fenêtre est étroite (avant : largeurs fixes, Max et Charge coupés à droite)
    foreach ($c in @(@(3, 60, 160), @(1, 0, 90), @(2, 0, 100000), @(0, 70), @(0, 50), @(0, 50), @(0, 64))) {
        $cd = [Windows.Controls.ColumnDefinition]::new()
        if ($c[0]) { $cd.Width = [Windows.GridLength]::new($c[0], 'Star'); $cd.MinWidth = $c[1]; $cd.MaxWidth = $c[2] } else { $cd.Width = [Windows.GridLength]::new($c[1]) }
        [void]$g.ColumnDefinitions.Add($cd)
    }
    $g
}
# ---------- test de charge du processeur (5 min) : tous les processeurs logiques à 100 %, min/max remis à zéro au départ,
# bandeau avec compte à rebours et bouton Arrêter, bilan des maximums à la fin
function Start-CpuStress {
    try { if ([_OlivM.Stress]::Running) { return } } catch { $null = $_ }
    if ((Show-Dialog "Test de charge du processeur`n`nTous les cœurs du processeur sont chargés à 100 % pendant 5 minutes pour vérifier le refroidissement : températures et ventilateurs relevés en direct, maximums affichés à la fin.`n`nLe PC reste utilisable mais ralenti ; arrêt possible à tout moment." 'Info' @(@{ T = 'Annuler'; V = $false; C = $true }, @{ T = 'Lancer le test'; V = $true; S = 'PrimaryBtn'; D = $true })) -ne $true) { return }
    $InfoUI.TempMin = @{}; $InfoUI.TempMax = @{}; $InfoUI.TempHist = @{}; $InfoUI.TempSig = ''
    [_OlivM.Stress]::Start(300); $InfoUI.StressWas = $true
    Write-FileLog 'Test de charge du processeur lancé (5 min).' 'APP'
    if ($Sync.MonTemp) { Update-TempCard $Sync.MonTemp }
}
function New-StressBanner {
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(8); $b.Padding = New-Thickness 12 7 8 7; $b.Margin = New-Thickness 8 0 8 10
    $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush'); $b.BorderThickness = New-Thickness 1 1 1 1
    $dp = [Windows.Controls.DockPanel]::new(); $b.Child = $dp
    $stop = New-Button 'Arrêter' 'WarnBtn'; $stop.Height = 26; $stop.Padding = New-Thickness 10 0 10 0
    $stop.Add_Click({ [_OlivM.Stress]::Cancel(); Write-FileLog 'Test de charge arrêté avant la fin.' 'APP'; if ($Sync.MonTemp) { Update-TempCard $Sync.MonTemp } })
    [Windows.Controls.DockPanel]::SetDock($stop, 'Right'); [void]$dp.Children.Add($stop)
    $t = [Windows.Controls.TextBlock]::new(); $t.VerticalAlignment = 'Center'; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.Text = 'Test de charge en cours...'
    $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); [void]$dp.Children.Add($t); $InfoUI.StressLabel = $t
    $b
}
function Show-StressResult {
    $l = @(foreach ($k in @($InfoUI.TempMax.Keys | Sort-Object)) { $nm = ($k -split '\|', 2)[1]; $u = $(if ($k -like 'Ventilateurs|*') { 'tr/min' } else { '°C' }); '{0} : max {1} {2} (min {3})' -f $nm, $InfoUI.TempMax[$k], $u, $InfoUI.TempMin[$k] })
    Write-FileLog ('Test de charge terminé : ' + ($l -join ' ; ')) 'APP'
    [void](Show-Dialog "Test de charge terminé`n`nValeurs relevées pendant le test :" 'Info' $null $l 'Processeur : jusqu''à 90 °C sous charge maximale reste courant ; au-delà, vérifier le refroidissement (pâte thermique, ventirad, flux d''air).')
}
function New-PawnPill {
    $wrap = [Windows.Controls.StackPanel]::new(); $wrap.Orientation = 'Horizontal'; $wrap.Margin = New-Thickness 8 4 8 2
    $pill = [Windows.Controls.Border]::new(); $pill.CornerRadius = [Windows.CornerRadius]::new(12); $pill.Padding = New-Thickness 11 4 12 5
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
    $ic = [Windows.Controls.TextBlock]::new(); $ic.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ic.FontSize = 12; $ic.Margin = New-Thickness 0 1 7 0; $ic.VerticalAlignment = 'Center'
    $tx = [Windows.Controls.TextBlock]::new(); $tx.FontWeight = [Windows.FontWeights]::SemiBold; $tx.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tx); $pill.Child = $sp; [void]$wrap.Children.Add($pill)
    $note = [Windows.Controls.TextBlock]::new(); $note.Margin = New-Thickness 12 0 0 0; $note.VerticalAlignment = 'Center'; $note.FontSize = 11.5; $note.TextWrapping = 'Wrap'
    $note.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [void]$wrap.Children.Add($note)
    if ($Sync.PawnBusy) {
        $ic.Text = [string][char]0xE895; $tx.Text = 'Installation du pilote...'; $note.Text = 'quelques secondes'
        $pill.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $pill.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $pill.BorderThickness = New-Thickness 1 1 1 1
        $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); $tx.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush')
    } else {
        $ic.Text = [string][char]0xE9CA; $tx.Text = 'Afficher la température'; $note.Text = 'pilote signé PawnIO requis'
        $pill.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'AccentBrush')
        $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OnAccentBrush'); $tx.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'OnAccentBrush')
        $pill.Cursor = 'Hand'
        $pill.ToolTip = "Windows ne fournit pas la température de ce processeur. Elle se lit par le pilote signé PawnIO (celui de LibreHardwareMonitor, FanControl et OpenRGB depuis que Defender bloque WinRing0).`nClic : installation silencieuse de PawnIO 2.2.0, installateur officiel à l'empreinte vérifiée."
        $pill.Add_MouseEnter({ param($s0) $s0.Opacity = 0.85 }); $pill.Add_MouseLeave({ param($s0) $s0.Opacity = 1 })
        $pill.Add_MouseLeftButtonDown({ param($s0, $e0) $e0.Handled = $true })
        $pill.Add_MouseLeftButtonUp({ param($s0, $e0) $e0.Handled = $true; Start-PawnIoInstall })
    }
    $wrap
}
