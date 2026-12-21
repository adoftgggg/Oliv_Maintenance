# ---------- Menaces détectées par Microsoft Defender (2.0 b32, demande d'Olivier : « faut une fenêtre pour intervenir et
# choisir ce que l'on fait ») : historique des détections de Defender, une ligne par menace (dernière détection), avec son
# état et l'action possible :
#  - menaces actives (Defender n'a pas pu ou pas encore agi) : « Supprimer les menaces actives » = Remove-MpThreat
#    (Defender applique son traitement : suppression ou quarantaine ; il n'agit pas menace par menace), ou « Autoriser »
#    (faux positif : Add-MpPreference ThreatIDDefaultAction Allow) ;
#  - en quarantaine : « Restaurer » = autorisée puis rendue à son emplacement (MpCmdRun -Restore -Name), comme le bouton
#    Restaurer de Sécurité Windows ; sans l'autorisation, Defender la remettrait en quarantaine aussitôt ;
#  - autorisée : « Ne plus autoriser » ;
#  - « Ouvrir dans Sécurité Windows » (historique de protection) pour tout le reste.
# Ouverte depuis le bouton « Menaces (N) » de la ligne Antivirus, le menu Analyser, et à la fin d'une analyse qui en trouve.
# Lecture et actions en tâche de fond (Get-MpThreatDetection peut prendre quelques secondes).
$AvUI = @{}
# états d'une détection (ThreatStatusID, documentation MSFT_MpThreatDetection) : libellé, couleur, menace à traiter
$AvStatus = @{
    0 = @('État inconnu', 'MutedBrush'); 1 = @('Détectée', 'WarnFgBrush'); 2 = @('Nettoyée', 'OkFgBrush'); 3 = @('En quarantaine', 'OkFgBrush')
    4 = @('Supprimée', 'OkFgBrush'); 5 = @('Autorisée', 'WarnFgBrush'); 6 = @('Bloquée', 'OkFgBrush'); 102 = @('Quarantaine en échec', 'ErrFgBrush')
    103 = @('Suppression en échec', 'ErrFgBrush'); 104 = @('Autorisation en échec', 'ErrFgBrush'); 105 = @('Abandonnée', 'WarnFgBrush'); 107 = @('Blocage en échec', 'ErrFgBrush')
}
$AvSeverity = @{ 1 = 'gravité faible'; 2 = 'gravité moyenne'; 4 = 'gravité élevée'; 5 = 'gravité critique' }
# état affiché d'une menace : active (Defender n'a rien pu faire) > autorisée (préférence de l'utilisateur) > état de la
# dernière détection
function Get-AvThreatState($T) {
    if ($T.Active) { return @{ L = 'Active, à traiter'; B = 'ErrFgBrush'; K = 'Active' } }
    # autorisée mais encore en quarantaine (restauration interrompue) : « Restaurer » reste proposé
    if ($T.Allowed) { return @{ L = 'Autorisée'; B = 'WarnFgBrush'; K = $(if ([int]$T.Status -eq 3) { 'AllowedQ' } else { 'Allowed' }) } }
    $s = $(if ($AvStatus.ContainsKey([int]$T.Status)) { $AvStatus[[int]$T.Status] } else { $AvStatus[0] })
    @{ L = $s[0]; B = $s[1]; K = $(if ([int]$T.Status -eq 3) { 'Quarantine' } else { 'Done' }) }
}
# chemin lisible d'une ressource de détection (« file:_C:\... », « containerfile:_... », « process:_pid:..., ProcessStart:... »)
function Format-AvResource([string]$R) { ($R -replace '^[A-Za-z]+:_', '' -replace '->.*$', '').Trim() }
# menaces regroupées par identifiant : dernière détection, nombre de détections, fichiers concernés (sans doublon)
function Group-AvDetection($Det, $Threats, $AllowedIds) {
    $th = @{}; foreach ($t in @($Threats)) { if ($t) { $th["$($t.Id)"] = $t } }
    $al = @{}; foreach ($i in @($AllowedIds)) { $al["$i"] = 1 }
    @(@($Det) | Where-Object { $_ } | Group-Object { "$($_.Id)" } | ForEach-Object {
        $l = @($_.Group | Sort-Object { $_.Time } -Descending); $d = $l[0]; $t = $th[$_.Name]
        @{
            Id = $d.Id; Name = $(if ($t -and $t.Name) { "$($t.Name)" } else { "Menace $($d.Id)" }); HasName = [bool]($t -and $t.Name); Sev = $(if ($t) { [int]$t.Sev } else { 0 })
            Active = [bool]($t -and $t.Active); Allowed = $al.ContainsKey($_.Name); Status = [int]$d.Status; Time = $d.Time; Count = $l.Count
            Files = @($l | ForEach-Object { @($_.Files) } | Where-Object { $_ } | ForEach-Object { Format-AvResource $_ } | Select-Object -Unique)
        }
    } | Sort-Object { -[int][bool]$_.Active }, { -([DateTime]$_.Time).Ticks })
}
$AvReadScript = @'
$r = @{ Ok = $false; Msg = ''; Det = @(); Threats = @(); Allowed = @() }
try {
    $r.Threats = @(Get-MpThreat -ErrorAction Stop | ForEach-Object { @{ Id = [int64]$_.ThreatID; Name = "$($_.ThreatName)"; Sev = [int]$_.SeverityID; Active = [bool]$_.IsActive } })
    $r.Det = @(Get-MpThreatDetection -ErrorAction Stop | ForEach-Object { @{ Id = [int64]$_.ThreatID; Status = [int]$_.ThreatStatusID; Time = $_.InitialDetectionTime; Files = @(@($_.Resources) | ForEach-Object { "$_" }) } })
    # menaces autorisées par l'utilisateur (action par défaut Allow = 6)
    $p = Get-MpPreference -ErrorAction SilentlyContinue
    $ids = @($p.ThreatIDDefaultAction_Ids); $acts = @($p.ThreatIDDefaultAction_Actions)
    $r.Allowed = @(for ($i = 0; $i -lt $ids.Count; $i++) { if ($null -ne $ids[$i] -and "$($acts[$i])" -in '6', 'Allow') { [int64]$ids[$i] } })
    $r.Ok = $true
} catch { $r.Msg = $_.Exception.Message }
$Sync.AvThreats = $r
'@
# MpCmdRun le plus récent (plateforme mise à jour par Windows Update), sinon celui de Program Files
function Get-MpCmdRun {
    $pl = Join-Path $env:ProgramData 'Microsoft\Windows Defender\Platform'
    $c = @(Get-ChildItem -LiteralPath $pl -Directory -ErrorAction SilentlyContinue | Sort-Object { try { [version]($_.Name -replace '-.*$', '') } catch { [version]'0.0' } } -Descending | ForEach-Object { Join-Path $_.FullName 'MpCmdRun.exe' } | Where-Object { Test-Path -LiteralPath $_ })
    $(if ($c.Count) { $c[0] } else { Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe' })
}
$AvActScript = @'
$a = $Sync.AvAct; $r = @{ Ok = $false; Msg = '' }
try {
    switch ($a.Kind) {
        'Remove'  { Remove-MpThreat -ErrorAction Stop }
        'Allow'   { Add-MpPreference -ThreatIDDefaultAction_Ids $a.Id -ThreatIDDefaultAction_Actions Allow -ErrorAction Stop }
        'Unallow' { Remove-MpPreference -ThreatIDDefaultAction_Ids $a.Id -ThreatIDDefaultAction_Actions Allow -ErrorAction Stop }
        'Restore' {
            if (-not $a.WasAllowed) { Add-MpPreference -ThreatIDDefaultAction_Ids $a.Id -ThreatIDDefaultAction_Actions Allow -ErrorAction Stop }
            # sortie d'erreur de MpCmdRun jamais transformée en erreur bloquante : réussite lue sur le code de retour
            $ErrorActionPreference = 'Continue'
            $o = & $a.Mp -Restore -Name $a.Name -All 2>&1 | Out-String
            if ($LASTEXITCODE) {
                # 2.0 b36 : restauration refusée : autorisation posée juste avant retirée (avant : menace laissée « Autorisée »
                # alors que le fichier restait en quarantaine)
                if (-not $a.WasAllowed) { try { Remove-MpPreference -ThreatIDDefaultAction_Ids $a.Id -ThreatIDDefaultAction_Actions Allow -ErrorAction Stop } catch { $null = $_ } }
                throw ('MpCmdRun : code {0} - {1}' -f $LASTEXITCODE, $o.Trim())
            }
        }
    }
    $r.Ok = $true
} catch { $r.Msg = $_.Exception.Message }
$Sync.AvActRes = $r
'@
function Show-AvThreat {
    if ($AvUI.Win -and $AvUI.Win.IsVisible) { $AvUI.Win.Activate(); Start-AvThreatRead; return }
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Menaces détectées" Width="900" Height="600" MinWidth="620" MinHeight="380" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,12">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="OpenSec" Content="Ouvrir dans Sécurité Windows" Style="{DynamicResource ActionBtn}" Margin="6,0,0,0" ToolTip="Historique de protection de Sécurité Windows"/>
      </StackPanel>
      <StackPanel>
        <TextBlock Text="Menaces détectées" FontSize="20" FontWeight="SemiBold"/>
        <TextBlock Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,2,0,0" Text="Historique de Microsoft Defender : ce qu'il a trouvé, ce qu'il en a fait, et ce qui reste à décider."/>
      </StackPanel>
    </DockPanel>
    <Border Grid.Row="1" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8" Padding="6">
      <Grid>
        <ScrollViewer x:Name="ListScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="4"/></ScrollViewer>
        <StackPanel x:Name="Hint" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="500">
          <Border Width="56" Height="56" CornerRadius="28" Background="{DynamicResource AccentSoftBrush}" HorizontalAlignment="Center">
            <TextBlock Text="&#xE83D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" Foreground="{DynamicResource HeadBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="HintTitle" FontSize="16" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,12,0,0" Text="Lecture de l'historique..."/>
          <TextBlock x:Name="HintText" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0"/>
        </StackPanel>
      </Grid>
    </Border>
    <DockPanel Grid.Row="2" Margin="0,10,0,0">
      <ProgressBar x:Name="Prog" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
      <!-- zoom propre à la fenêtre (Initialize-ChildZoom) -->
      <Border DockPanel.Dock="Left" Height="32" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
      <Button x:Name="Del" DockPanel.Dock="Right" Content="Supprimer les menaces actives" Style="{DynamicResource WarnBtn}" Padding="12,0" Visibility="Collapsed"
              ToolTip="Microsoft Defender applique son traitement à toutes les menaces actives : suppression ou quarantaine"/>
      <TextBlock x:Name="Status" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,10,0"/>
    </DockPanel>
  </Grid>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $w.Resources.MergedDictionaries.Add($Window.Resources)
    # zoom propre à la fenêtre (Set-WindowZoom) : liste et message d'attente ($WinZoomRoots est déclaré par 60-fenetres)
    $WinZoomRoots['Menaces'] = { @($AvUI.ListScroll, $AvUI.Hint) }
    Set-ChildWindow $w 'Menaces'
    if ($AppIcon) { $w.Icon = $AppIcon }
    $AvUI.Clear(); $AvUI.Win = $w
    foreach ($n in 'OpenSec', 'List', 'ListScroll', 'Hint', 'HintTitle', 'HintText', 'Prog', 'Status', 'Del') { $AvUI[$n] = $w.FindName($n) }
    Initialize-ChildZoom $w
    Register-IdleBar $AvUI.Prog
    $AvUI.OpenSec.Add_Click({ Open-AvSecurityCenter })
    $AvUI.Del.Add_Click({ Start-AvAction 'Remove' $null })
    $w.Add_Closed({ if ($AvUI.List) { $AvUI.List.Children.Clear() }; $AvUI.Items = $null; $AvUI.Win = $null })
    $w.Show()
    Start-AvThreatRead
}
function Open-AvSecurityCenter {
    try { Start-Process 'windowsdefender://threat/' } catch { Write-UiLog "Sécurité Windows : ouverture impossible - $($_.Exception.Message)" 'ERROR'; Show-Info "Ouverture de Sécurité Windows impossible.`n`n$($_.Exception.Message)" 'Error' }
}
function Start-AvThreatRead {
    if ($BgJobs.ContainsKey('AvThreats')) { return }
    $Sync.AvThreats = $null
    if ($AvUI.Win) { $AvUI.Prog.Visibility = 'Visible'; $AvUI.Status.Text = 'Lecture de l''historique de Microsoft Defender...'; $AvUI.Del.IsEnabled = $false }
    Start-BgJob 'AvThreats' $AvReadScript
}
$BgJobDone['AvThreats'] = {
    $r = $Sync.AvThreats
    if (-not $AvUI.Win) { return }
    $AvUI.Prog.Visibility = 'Collapsed'
    if (-not $r -or -not $r.Ok) {
        $m = $(if ($r) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog "Menaces détectées : lecture impossible - $m" 'ERROR'
        $AvUI.Items = @(); $AvUI.List.Children.Clear(); $AvUI.Hint.Visibility = 'Visible'
        $AvUI.HintTitle.Text = 'Historique de Microsoft Defender illisible'; $AvUI.HintText.Text = "$m`n`nLe détail reste visible dans Sécurité Windows."
        $AvUI.Status.Text = ''; $AvUI.Del.Visibility = 'Collapsed'; return
    }
    $AvUI.Items = @(Group-AvDetection $r.Det $r.Threats $r.Allowed)
    Show-AvThreatList
}
function New-AvRowButton([string]$Text, [string]$Kind, $T, [string]$Tip) {
    $b = New-Button $Text; $b.Margin = New-Thickness 6 0 0 0; $b.VerticalAlignment = 'Center'; $b.ToolTip = $Tip; $b.Tag = @{ K = $Kind; T = $T }
    $b.Add_Click({ param($s, $e) Start-AvAction $s.Tag.K $s.Tag.T }); [Windows.Controls.DockPanel]::SetDock($b, 'Right'); $b
}
function Show-AvThreatList {
    $l = $AvUI.List; $l.Children.Clear()
    $items = @($AvUI.Items)
    if (-not $items.Count) {
        $AvUI.HintTitle.Text = 'Aucune menace dans l''historique'
        $AvUI.HintText.Text = 'Microsoft Defender n''a rien détecté sur ce poste (ou son historique a été vidé).'
        $AvUI.Hint.Visibility = 'Visible'; $AvUI.Status.Text = ''; $AvUI.Del.Visibility = 'Collapsed'; return
    }
    $AvUI.Hint.Visibility = 'Collapsed'
    $busy = $BgJobs.ContainsKey('AvAct')
    foreach ($t in $items) {
        $st = Get-AvThreatState $t
        $row = [Windows.Controls.Border]::new(); $row.Style = $Window.FindResource('SvcRow'); $row.Padding = New-Thickness 10 6 6 6; $row.Margin = New-Thickness 4 1 4 1
        $dp = [Windows.Controls.DockPanel]::new(); $row.Child = $dp
        # actions selon l'état (la suppression des menaces actives est globale : bouton du bas)
        $acts = @()
        switch ($st.K) {
            'Active'     { $acts += New-AvRowButton 'Autoriser' 'Allow' $t 'Faux positif certain : Defender ne signalera plus cette menace sur ce poste' }
            'Quarantine' { if ($t.HasName) { $acts += New-AvRowButton 'Restaurer' 'Restore' $t 'Faux positif certain : fichier rendu à son emplacement et menace autorisée' } }
            'Allowed'    { $acts += New-AvRowButton 'Ne plus autoriser' 'Unallow' $t 'Defender signalera de nouveau cette menace' }
            'AllowedQ'   {
                $acts += New-AvRowButton 'Ne plus autoriser' 'Unallow' $t 'Defender signalera de nouveau cette menace'
                if ($t.HasName) { $acts += New-AvRowButton 'Restaurer' 'Restore' $t 'Fichier encore en quarantaine : le rendre à son emplacement' }
            }
        }
        $f = @($t.Files | Where-Object { $_ -match '^[A-Za-z]:\\' })
        $dir = $(if ($f.Count) { Split-Path -Parent $f[0] } else { '' })
        if ($dir -and [IO.Directory]::Exists($dir)) {
            $ob = [Windows.Controls.Button]::new(); $ob.Style = $Window.FindResource('IconBtn'); $ob.Content = [string][char]0xE838; $ob.Width = 32; $ob.Height = 28; $ob.ToolTip = 'Ouvrir le dossier'; $ob.Tag = $dir
            $ob.Margin = New-Thickness 6 0 0 0; $ob.Add_Click({ param($s, $e) Start-Process explorer.exe -ArgumentList ('"{0}"' -f $s.Tag) })
            [Windows.Controls.DockPanel]::SetDock($ob, 'Right'); [void]$dp.Children.Add($ob)
        }
        foreach ($b in $acts) { $b.IsEnabled = -not $busy; [void]$dp.Children.Add($b) }
        $bd = New-LevelBadge @{ L = $st.L; B = $st.B }; [Windows.Controls.DockPanel]::SetDock($bd, 'Right'); $bd.Margin = New-Thickness 10 0 4 0; [void]$dp.Children.Add($bd)
        $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'
        $t1 = New-Text $t.Name; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'; $t1.ToolTip = $t.Name
        $meta = @(); if ($t.Time) { $meta += '{0:dd/MM/yyyy HH:mm}' -f ([DateTime]$t.Time) }
        if ($AvSeverity.ContainsKey([int]$t.Sev)) { $meta += $AvSeverity[[int]$t.Sev] }
        if ($t.Count -gt 1) { $meta += '{0} détections' -f $t.Count }
        $t2 = New-Text ($meta -join '  ·  ') 'Muted'; $t2.FontSize = 11
        [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2)
        if ($t.Files.Count) {
            $t3 = New-Text ($t.Files[0] + $(if ($t.Files.Count -gt 1) { '  (+{0})' -f ($t.Files.Count - 1) } else { '' })) 'Muted'; $t3.FontSize = 11; $t3.TextTrimming = 'CharacterEllipsis'
            $t3.ToolTip = ($t.Files -join "`n"); [void]$sp.Children.Add($t3)
        }
        [void]$dp.Children.Add($sp); [void]$l.Children.Add($row)
    }
    # zoom de la fenêtre sur les lignes ajoutées
    foreach ($c in $l.Children) { Update-WinTextZoom $AvUI.Win $c }
    $na = @($items | Where-Object { $_.Active }).Count
    $AvUI.Status.Text = '{0} {1}{2}' -f $items.Count, (Get-Plural $items.Count 'menace dans l''historique' 'menaces dans l''historique'), $(if ($na) { '  ·  {0} {1}' -f $na, (Get-Plural $na 'active à traiter' 'actives à traiter') } else { '  ·  aucune menace active' })
    $AvUI.Del.Content = 'Supprimer les menaces actives ({0})' -f $na
    $AvUI.Del.Visibility = $(if ($na) { 'Visible' } else { 'Collapsed' }); $AvUI.Del.IsEnabled = -not $busy
}
# confirmation de chaque action : autoriser ou restaurer une vraie menace la laisse s'exécuter librement
function Get-AvConfirmText([string]$Kind, $T, [int]$Active) {
    switch ($Kind) {
        'Remove'  { 'Supprimer {0} {1} ?' -f $Active, (Get-Plural $Active 'menace active' 'menaces actives') }
        'Allow'   { "Autoriser « $($T.Name) » ?" }
        'Restore' { "Restaurer « $($T.Name) » ?" }
        'Unallow' { "Ne plus autoriser « $($T.Name) » ?" }
    }
}
$AvConfirmFoot = @{
    Remove  = 'Microsoft Defender applique son traitement à chaque menace active : suppression du fichier ou mise en quarantaine.'
    Allow   = 'Defender ne signalera plus cette menace sur ce poste. À réserver à un faux positif certain (logiciel connu, outil de dépannage) : une vraie menace autorisée peut agir librement.'
    Restore = 'Le fichier est rendu à son emplacement et la menace autorisée (sinon Defender la remettrait en quarantaine). À réserver à un faux positif certain : une vraie menace restaurée peut agir librement.'
    Unallow = 'Defender signalera et traitera de nouveau cette menace à sa prochaine détection.'
}
function Start-AvAction([string]$Kind, $T) {
    if ($BgJobs.ContainsKey('AvAct')) { return }
    $na = @($AvUI.Items | Where-Object { $_.Active }).Count
    if ($Kind -eq 'Remove' -and -not $na) { return }
    $files = $(if ($Kind -eq 'Remove') { @($AvUI.Items | Where-Object { $_.Active } | ForEach-Object { $_.Name }) } elseif ($T) { @($T.Files) } else { @() })
    $style = $(if ($Kind -in 'Allow', 'Restore') { 'WarnBtn' } else { 'PrimaryBtn' })
    $yes = @{ Remove = 'Supprimer'; Allow = 'Autoriser'; Restore = 'Restaurer'; Unallow = 'Ne plus autoriser' }[$Kind]
    if (-not (Confirm-List (Get-AvConfirmText $Kind $T $na) $files $AvConfirmFoot[$Kind] $yes $style)) { return }
    $Sync.AvAct = @{ Kind = $Kind; Id = $(if ($T) { [int64]$T.Id } else { 0 }); Name = $(if ($T) { "$($T.Name)" } else { '' }); Mp = (Get-MpCmdRun); WasAllowed = [bool]($T -and $T.Allowed) }
    $Sync.AvActRes = $null; $Sync.AvActCount = $(if ($T) { 1 } else { $na }); $Sync.AvActLabel = $(if ($T) { "$($T.Name)" } else { '{0} {1}' -f $na, (Get-Plural $na 'menace active' 'menaces actives') })
    Start-BgJob 'AvAct' $AvActScript
    # boutons grisés pendant l'action (tâche déjà enregistrée)
    if ($AvUI.Win) { Show-AvThreatList; $AvUI.Prog.Visibility = 'Visible'; $AvUI.Status.Text = 'Microsoft Defender : action en cours...' }
}
$BgJobDone['AvAct'] = {
    $r = $Sync.AvActRes; $a = $Sync.AvAct; $what = $Sync.AvActLabel
    $done = @{ Remove = $(if ($Sync.AvActCount -gt 1) { 'supprimées par Microsoft Defender' } else { 'supprimée par Microsoft Defender' }); Allow = 'autorisée'; Restore = 'restaurée et autorisée'; Unallow = 'n''est plus autorisée' }[$a.Kind]
    if ($r -and $r.Ok) {
        Write-UiLog "Menaces : $what $done." 'OK'
        Add-SessionEvent 'Sécurité' 'Menaces détectées' "$what $done" 'ok'
        Show-Toast "$what : $done"
    } else {
        $m = $(if ($r) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog "Menaces : $what, action impossible - $m" 'ERROR'
        Invoke-OutOfTick { param($x) [void](Show-Dialog $x.T 'Error') } @{ T = "Microsoft Defender : action impossible sur $what.`n`n$m" }
    }
    Start-AvThreatRead
    Start-DiagCollector
}
