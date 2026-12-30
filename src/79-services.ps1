# ---------- Onglet Services : services Windows (Win32_Service), séparés en Microsoft / autres éditeurs
# Éditeur = CompanyName du fichier qui porte le service : l'exécutable, ou pour svchost.exe la DLL du service
# (Parameters\ServiceDll). Lecture et actions dans une tâche de fond (un arrêt peut attendre jusqu'à 30 s ou plus).
# Actions à l'unité : Démarrer / Arrêter (Stop-Service -Force : services dépendants arrêtés aussi), Désactiver
# (démarrage Désactivé + arrêt) / Réactiver (type de démarrage d'avant, mémorisé dans _etat\services-desactives.json).
$SvcUI = @{ Data = $null; Reading = $false; Busy = $null; Scope = 'All'; RunOnly = $false; Rows = @{} }
$SvcStateFile = Join-Path (Get-LogPath 'Etat') 'services-desactives.json'
# services indispensables à Windows ou à l'application : ni arrêt ni désactivation proposés
$SvcCritical = @('RpcSs', 'RpcEptMapper', 'DcomLaunch', 'LSM', 'SamSs', 'EventLog', 'EventSystem', 'PlugPlay', 'Power', 'BrokerInfrastructure',
    'CoreMessagingRegistrar', 'SystemEventsBroker', 'Schedule', 'ProfSvc', 'gpsvc', 'Winmgmt', 'UserManager', 'StateRepository', 'TimeBrokerSvc',
    'Dhcp', 'Dnscache', 'nsi', 'BFE', 'mpssvc', 'WinDefend', 'WdNisSvc', 'SecurityHealthService', 'Sense', 'TrustedInstaller', 'CryptSvc', 'KeyIso', 'AppXSvc', 'ClipSVC',
    # élévation (UAC : l'application elle-même ne pourrait plus se relancer en administrateur), réseau, son, coffre des identifiants, installeur
    'Appinfo', 'Wcmsvc', 'netprofm', 'NlaSvc', 'LanmanWorkstation', 'WlanSvc', 'Netman', 'Audiosrv', 'AudioEndpointBuilder', 'VaultSvc', 'msiserver', 'wscsvc',
    # code PIN de la session, saisie au clavier et clavier tactile, touches multimédia, mises à jour de Windows
    'NgcSvc', 'NgcCtnrSvc', 'TextInputManagementService', 'hidserv', 'wuauserv', 'UsoSvc', 'BITS')
# importance affichée à côté du nom : Critique (arrêt et désactivation bloqués), Désactivable si... (service de Windows
# inutile dans un cas précis), Windows (à laisser par défaut), Logiciel (installé par un logiciel : utile tant qu'il sert)
# « toujours... » : sans condition ; « jamais conseillé : ... » : à garder, avec la raison (Get-SvcOptionalText)
$SvcOptional = @{
    Fax = 'aucun fax n''est utilisé'; Spooler = 'aucune imprimante (ni impression PDF) n''est utilisée'; PrintNotify = 'aucune imprimante n''est utilisée'
    bthserv = 'aucun appareil Bluetooth n''est utilisé'; BTAGService = 'aucun casque Bluetooth n''est utilisé'; WSearch = 'la recherche de fichiers n''est pas utilisée (recherche alors plus lente)'
    DiagTrack = 'toujours (télémétrie envoyée à Microsoft)'; dmwappushservice = 'toujours (télémétrie envoyée à Microsoft)'
    MapsBroker = 'l''application Cartes n''est pas utilisée'; RetailDemo = 'toujours (mode démo des magasins)'; WMPNetworkSvc = 'le partage de bibliothèque Windows Media n''est pas utilisé'
    XblAuthManager = 'aucun jeu Xbox / Game Pass'; XblGameSave = 'aucun jeu Xbox / Game Pass'; XboxNetApiSvc = 'aucun jeu Xbox / Game Pass'; XboxGipSvc = 'aucune manette ou accessoire Xbox'
    RemoteRegistry = 'toujours sur un PC personnel (accès au registre à distance)'; PhoneSvc = 'aucune téléphonie (Mobile connecté, appels)'; lfsvc = 'la localisation n''est pas utilisée'
    WbioSrvc = 'aucun lecteur d''empreinte ni reconnaissance faciale (Windows Hello biométrique)'; wisvc = 'pas d''inscription au programme Windows Insider'
    SCardSvr = 'aucune carte à puce'; ScDeviceEnum = 'aucune carte à puce'; stisvc = 'aucun scanner ni appareil photo branché'; TermService = 'le Bureau à distance entrant n''est pas utilisé'
    SessionEnv = 'le Bureau à distance entrant n''est pas utilisé'; UmRdpService = 'le Bureau à distance entrant n''est pas utilisé'; WerSvc = 'les rapports d''erreurs envoyés à Microsoft ne sont pas souhaités'
    PcaSvc = 'l''assistant de compatibilité des anciens programmes n''est pas souhaité'; icssvc = 'le point d''accès mobile (partage de connexion) n''est pas utilisé'
    SharedAccess = 'le partage de connexion Internet n''est pas utilisé'; WpcMonSvc = 'le contrôle parental n''est pas utilisé'; Wecsvc = 'toujours sur un PC personnel (collecte d''événements d''entreprise)'
    TrkWks = 'aucun partage de fichiers en réseau d''entreprise'; edgeupdate = 'jamais conseillé : Edge ne serait plus mis à jour'; edgeupdatem = 'jamais conseillé : Edge ne serait plus mis à jour'
    gupdate = 'jamais conseillé : Google Chrome ne serait plus mis à jour'; gupdatem = 'jamais conseillé : Google Chrome ne serait plus mis à jour'; Netlogon = 'le PC n''est pas joint à un domaine'
    WinRM = 'aucune administration à distance (PowerShell à distance)'; AJRouter = 'aucun appareil connecté AllJoyn'; FrameServerMonitor = 'aucune caméra'; MixedRealityOpenXRSvc = 'aucun casque de réalité mixte'
}
# phrase affichée au survol de la pastille et dans le détail ('' : service sans conseil particulier). Avant : « Désactivable si : »
# devant toutes les raisons, même « jamais conseillé » (Edge, Chrome) et « désactivable » (télémétrie)
function Get-SvcOptionalText([string]$Name) {
    $c = "$($SvcOptional[($Name -split '_')[0]])"
    if (-not $c) { return '' }
    if ($c -match '^jamais conseillé : (.+)$') { return "À garder : $($Matches[1])." }
    if ($c -match '^toujours (.+)$') { return "Désactivable $($Matches[1])." }
    "Désactivable si $c."
}
function Get-SvcLevel($S) {
    if ($S.Name -in $SvcCritical) { return @{ L = 'Critique'; B = 'ErrFgBrush'; T = 'Indispensable à Windows, à sa sécurité ou à ses mises à jour : arrêt et désactivation bloqués.' } }
    $c = Get-SvcOptionalText "$($S.Name)"
    if ($c) { $keep = $c -like 'À garder*'; return @{ L = $(if ($keep) { 'À garder' } else { 'Désactivable' }); B = $(if ($keep) { 'WarnFgBrush' } else { 'OkFgBrush' }); T = $c } }
    if ($S.Ms) { return @{ L = 'Windows'; B = 'MutedBrush'; T = 'Service de Windows : à laisser tel quel sauf besoin précis.' } }
    @{ L = 'Logiciel'; B = 'AccentBrush'; T = 'Installé par ' + $(if ($S.Co) { $S.Co } else { 'un logiciel' }) + ' : utile tant que ce logiciel est utilisé ; s''il ne sert plus, le désinstaller plutôt que désactiver le service.' }
}
# pastille d'importance (petit cadre coloré, explication au survol)
function New-LevelBadge($Lv) {
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(8); $b.BorderThickness = New-Thickness 1 1 1 1; $b.Padding = New-Thickness 6 0 6 1; $b.Margin = New-Thickness 8 1 0 0; $b.VerticalAlignment = 'Center'
    $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $Lv.B)
    $t = New-Text $Lv.L; $t.FontSize = 10.5; $t.TextWrapping = 'NoWrap'; $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $Lv.B)
    $b.Child = $t; $b
}
# cellule « importance » : pastille + « ? » (explication au survol ou au clic)
function New-LevelCell($Lv) {
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'
    $bd = New-LevelBadge $Lv; $bd.Margin = New-Thickness 0 1 0 0; [void]$sp.Children.Add($bd)
    $hm = New-HelpMark $Lv.T; $hm.Margin = New-Thickness 6 0 0 0; [void]$sp.Children.Add($hm); $sp
}
$SvcStartText = @{ Auto = 'Automatique'; Delayed = 'Automatique (différé)'; Manual = 'Manuel'; Disabled = 'Désactivé'; Boot = 'Démarrage'; System = 'Système' }

$SvcReadScript = @'
$items = [Collections.Generic.List[object]]::new()
try {
    $co = @{}
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Services'
    foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction Stop)) {
        $n = "$($s.Name)"; $p = "$($s.PathName)".Trim(); $exe = ''
        if ($p -match '^"([^"]+)"') { $exe = $Matches[1] } elseif ($p -match '^(.+?\.(exe|sys))(\s|$)') { $exe = $Matches[1] } else { $exe = ($p -split '\s')[0] }
        $exe = [Environment]::ExpandEnvironmentVariables($exe) -replace '^\\\?\?\\', '' -replace '^\\SystemRoot', $env:windir
        $img = $exe; $type = 0; $delayed = $false
        try {
            $k = Get-ItemProperty -LiteralPath (Join-Path $base $n) -ErrorAction Stop
            $type = [int]$k.Type; $delayed = [int]$k.DelayedAutostart -eq 1
            if ($exe -match '\\svchost\.exe$') {
                $dll = "$((Get-ItemProperty -LiteralPath (Join-Path $base "$n\Parameters") -ErrorAction SilentlyContinue).ServiceDll)"
                if (-not $dll) { $dll = "$($k.ServiceDll)" }
                if ($dll) { $img = [Environment]::ExpandEnvironmentVariables($dll) }
            }
        } catch { $null = $_ }
        if (-not $co.ContainsKey($img)) {
            $c = ''; try { if ($img -and (Test-Path -LiteralPath $img)) { $c = "$([Diagnostics.FileVersionInfo]::GetVersionInfo($img).CompanyName)".Trim() } } catch { $null = $_ }
            $co[$img] = $c
        }
        $start = "$($s.StartMode)"; if ($start -eq 'Auto' -and $delayed) { $start = 'Delayed' }
        $items.Add([pscustomobject]@{
            Name = $n; Disp = $(if ($s.DisplayName) { "$($s.DisplayName)" } else { $n }); Desc = "$($s.Description)"; State = "$($s.State)"; Start = $start
            Co = $co[$img]; Ms = $co[$img] -match '^Microsoft'; File = $img; Stop = [bool]$s.AcceptStop
            # service par utilisateur (modèle 0x40 ou instance 0x80) : type de démarrage géré par Windows
            User = [bool]($type -band 0xC0)
        })
    }
    $Sync.SvcRead = @{ Items = $items.ToArray(); Stamp = [DateTime]::Now }
} catch { $Sync.SvcRead = @{ Error = $_.Exception.Message } }
'@

$SvcActScript = @'
# démarrage et arrêt avec un délai maximal de 60 s (ServiceController.WaitForStatus). Avant : Start-Service / Stop-Service
# attendaient sans limite un service bloqué (« Arrêt... ») et l'onglet restait grisé jusqu'à la fermeture de l'application
Add-Type -AssemblyName System.ServiceProcess
function Wait-SvcStatus($Sc, [string]$Status, [string]$What) {
    try { $Sc.WaitForStatus($Status, [TimeSpan]::FromSeconds(60)) }
    catch [System.ServiceProcess.TimeoutException] { throw ('service « {0} » toujours en cours {1} après 60 s : il ne répond pas (réessayer plus tard ou redémarrer le PC).' -f $Sc.DisplayName, $What) }
}
function Stop-SvcWait([string]$Name) {
    $sc = [System.ServiceProcess.ServiceController]::new($Name)
    try {
        # services dépendants actifs arrêtés d'abord (comme Stop-Service -Force)
        foreach ($d in @($sc.DependentServices)) { if ("$($d.Status)" -ne 'Stopped') { Stop-SvcWait $d.ServiceName } }
        $sc.Refresh()
        if ("$($sc.Status)" -ne 'Stopped') {
            if ("$($sc.Status)" -ne 'StopPending') { $sc.Stop() }
            Wait-SvcStatus $sc 'Stopped' 'd''arrêt'
        }
    } finally { $sc.Dispose() }
}
function Start-SvcWait([string]$Name) {
    $sc = [System.ServiceProcess.ServiceController]::new($Name)
    try {
        if ("$($sc.Status)" -ne 'Running') {
            if ("$($sc.Status)" -ne 'StartPending') { $sc.Start() }
            Wait-SvcStatus $sc 'Running' 'de démarrage'
        }
    } finally { $sc.Dispose() }
}
$a = $Sync.SvcActReq; $r = @{ Name = $a.Name; Op = $a.Op; Ok = $false; Msg = '' }
try {
    # revue 1.20.16 (X-08) : contrôle refait ici, au moment de l'action (avant : seulement dans l'interface, sur la ligne
    # affichée) ; services dépendants critiques compris (arrêtés en cascade par Stop-SvcWait)
    $why = Test-SvcActionAllowed $a.Name $a.Op @(try { @([System.ServiceProcess.ServiceController]::new($a.Name).DependentServices | Where-Object { "$($_.Status)" -ne 'Stopped' } | ForEach-Object { $_.ServiceName }) } catch { @() }) $a.Critical
    if ($why) { throw $why }
    $sc = Join-Path $env:windir 'System32\sc.exe'
    switch ($a.Op) {
        'start' { Start-SvcWait $a.Name }
        'stop' { Stop-SvcWait $a.Name }
        'disable' {
            $o = & $sc config $a.Name start= disabled 2>&1
            if ($LASTEXITCODE -ne 0) { throw $(if ($LASTEXITCODE -eq 5) { 'accès refusé (service protégé par Windows)' } else { "sc.exe code $LASTEXITCODE : $((@($o) -join ' ').Trim())" }) }
            if ((Get-Service -Name $a.Name -ErrorAction Stop).Status -ne 'Stopped') { Stop-SvcWait $a.Name }
        }
        'enable' {
            $o = & $sc config $a.Name start= $a.Start 2>&1
            if ($LASTEXITCODE -ne 0) { throw $(if ($LASTEXITCODE -eq 5) { 'accès refusé (service protégé par Windows)' } else { "sc.exe code $LASTEXITCODE : $((@($o) -join ' ').Trim())" }) }
        }
    }
    $r.Ok = $true
} catch { $r.Msg = $_.Exception.Message }
try {
    $s = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f ($a.Name -replace "'", "''")) -ErrorAction Stop
    $d = [int](Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($a.Name)" -ErrorAction SilentlyContinue).DelayedAutostart -eq 1
    $r.State = "$($s.State)"; $r.Start = $(if ("$($s.StartMode)" -eq 'Auto' -and $d) { 'Delayed' } else { "$($s.StartMode)" }); $r.Stop = [bool]$s.AcceptStop
} catch { $null = $_ }
$Sync.SvcActRes = $r
'@

function Start-SvcRead {
    if ($SvcUI.Reading -or $SvcUI.Busy) { return }
    if (-not $SvcUI.Data) { $c = Read-ListCache 'services'; if ($c -and $c.Items.Count) { $SvcUI.Data = $c.Items; $SvcUI.Stamp = $c.Stamp; Update-SvcList } }
    $SvcUI.Reading = $true; $Sync.SvcRead = $null
    $Ui.SvcProg.IsIndeterminate = $true; $Ui.SvcProg.Visibility = 'Visible'; $Ui.SvcRefresh.IsEnabled = $false
    $Ui.SvcStatus.Text = $(if ($SvcUI.Data) { 'Liste du {0:dd/MM HH:mm} affichée  ·  actualisation en cours...' -f $SvcUI.Stamp } else { 'Lecture des services...' })
    if (-not $SvcUI.Data) { $Ui.SvcEmpty.Text = 'Lecture des services...'; $Ui.SvcEmpty.Visibility = 'Visible' }
    Start-BgJob 'SvcRead' $SvcReadScript
}
$BgJobDone['SvcRead'] = {
    $SvcUI.Reading = $false; $Ui.SvcProg.Visibility = 'Collapsed'; $Ui.SvcRefresh.IsEnabled = $true
    $r = $Sync.SvcRead
    if (-not $r -or $r.Error) {
        $m = 'Lecture des services impossible : ' + $(if ($r) { $r.Error } else { 'tâche interrompue' })
        $Ui.SvcStatus.Text = $m; if (-not $SvcUI.Data) { $Ui.SvcEmpty.Text = $m }
        Write-UiLog $m 'ERROR'; return
    }
    $SvcUI.Stamp = $r.Stamp; $SvcUI.Fresh = $true
    Merge-ListData $SvcUI 'Name' @($r.Items | Sort-Object Disp) { Update-SvcList } { param($k) Set-SvcRowLook $k } { param($s) New-SvcRow $s } $Ui.SvcList
    if ($SvcUI.Changed -or $SvcUI.SortKey -in 'State', 'Start') { Set-SvcOrder }
    Update-SvcFilter
    Save-ListCache 'services' $SvcUI.Data $SvcUI.Stamp
}

# ligne : nom affiché + nom court, état (pastille), démarrage, éditeur, 2 boutons (Démarrer/Arrêter, Désactiver/Réactiver)
# colonnes (largeurs) et en-têtes triables : clic = tri sur la colonne, nouveau clic = ordre inverse ; flèche sur la colonne
# 2.0 : nom (2 parts) et éditeur (1 part) prennent la place restante ; avant : 786 px de colonnes fixes, nom écrasé à zéro
# depuis la barre latérale (page de ~1000 px)
$SvcColW = @(-2, 110, 100, 130, 0, 206)
$LevelRank = @{ 'Critique' = 0; 'Importante' = 0; 'À garder' = 1; 'Windows' = 2; 'Logiciel' = 3; 'Désactivable' = 4 }
function Set-SvcOrder {
    Set-ListOrder $SvcUI $Ui.SvcList 'Name' {
        param($o)
        switch ($SvcUI.SortKey) {
            'Level' { $LevelRank[$SvcUI.Rows[$o.Name].Level.L] }
            'State' { $(if ($o.State -eq 'Running') { 0 } else { 1 }) }
            'Start' { $v = @{ Boot = 0; System = 0; Auto = 1; Delayed = 2; Manual = 3; Disabled = 4 }["$($o.Start)"]; $(if ($null -eq $v) { 9 } else { $v }) }
            'Co' { "$($o.Co)" }
            default { "$($o.Disp)" }
        }
    }
}
function New-SvcRow($S) {
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('SvcRow'); $b.Padding = New-Thickness 10 5 6 5; $b.DataContext = $S
    $g = [Windows.Controls.Grid]::new(); foreach ($w in $SvcColW) { [void]$g.ColumnDefinitions.Add((New-SvcCol $w)) }
    $np = [Windows.Controls.StackPanel]::new(); $np.Margin = New-Thickness 0 0 10 0; $np.VerticalAlignment = 'Center'
    $t1 = New-Text $S.Disp; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'; $t1.TextWrapping = 'NoWrap'
    $help = (@($S.Desc, ('Fichier : ' + $(if ($S.File) { $S.File } else { 'inconnu' }))) | Where-Object { $_ }) -join "`n`n"
    $t2 = New-Text $S.Name 'Muted'; $t2.FontSize = 11; $t2.TextTrimming = 'CharacterEllipsis'; $t2.TextWrapping = 'NoWrap'
    # 2.0 b19 : plus de « ? » : clic sur la ligne = panneau de détail (description, fichier, nom interne) ; résumé au survol
    $t1.ToolTip = "$($S.Disp)`n`n$help"; $t2.ToolTip = $S.Name; [void]$np.Children.Add($t1); [void]$np.Children.Add($t2); [void]$g.Children.Add($np)
    $chev = New-Text ([string][char]0xE70D); $chev.FontFamily = $FontIconUi; $chev.FontSize = 10; $chev.VerticalAlignment = 'Center'; $chev.HorizontalAlignment = 'Left'; $chev.Margin = New-Thickness -16 0 0 0
    $chev.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [void]$g.Children.Add($chev)
    $lv = Get-SvcLevel $S; $lb = New-LevelCell $lv; [Windows.Controls.Grid]::SetColumn($lb, 1); [void]$g.Children.Add($lb)
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'
    $dot = [Windows.Shapes.Ellipse]::new(); $dot.Width = 8; $dot.Height = 8; $dot.Margin = New-Thickness 0 0 8 0; $dot.VerticalAlignment = 'Center'
    $st = New-Text ''; $st.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($dot); [void]$sp.Children.Add($st); [Windows.Controls.Grid]::SetColumn($sp, 2); [void]$g.Children.Add($sp)
    $sm = New-Text ''; $sm.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($sm, 3); [void]$g.Children.Add($sm)
    $co = New-Text $(if ($S.Co) { $S.Co } else { 'inconnu' }) 'Muted'; $co.VerticalAlignment = 'Center'; $co.TextTrimming = 'CharacterEllipsis'; $co.TextWrapping = 'NoWrap'; $co.ToolTip = $co.Text; $co.Margin = New-Thickness 0 0 10 0
    [Windows.Controls.Grid]::SetColumn($co, 4); [void]$g.Children.Add($co)
    $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; $bp.VerticalAlignment = 'Center'
    $b1 = New-Button 'Démarrer'; $b2 = New-Button 'Désactiver'
    foreach ($x in $b1, $b2) { $x.Width = 98; $x.MinWidth = 0; $x.Height = 28; $x.Padding = New-Thickness 6 0 6 0; $x.Margin = New-Thickness 4 0 0 0; $x.Tag = $S.Name; [void]$bp.Children.Add($x) }
    $b1.Add_Click({ param($s, $e) Invoke-SvcAction "$($s.Tag)" $(if ($s.DataContext -eq 'stop') { 'stop' } else { 'start' }) })
    $b2.Add_Click({ param($s, $e) Invoke-SvcAction "$($s.Tag)" "$($s.DataContext)" })
    [Windows.Controls.Grid]::SetColumn($bp, 5); [void]$g.Children.Add($bp)
    $wrap = [Windows.Controls.StackPanel]::new(); [void]$wrap.Children.Add($g); $b.Child = $wrap; $b.Padding = New-Thickness 22 5 6 5
    $b.Cursor = [Windows.Input.Cursors]::Hand
    $b.Add_MouseLeftButtonUp({ param($s, $e) if (Test-InButton $e.OriginalSource) { return }; Switch-SvcDetail "$($s.DataContext.Name)" })
    $SvcUI.Rows[$S.Name] = @{ Row = $b; Dot = $dot; State = $st; Start = $sm; B1 = $b1; B2 = $b2; Level = $lv; Wrap = $wrap; Chev = $chev; Detail = $null }
    if ($SvcUI.Open -eq $S.Name) { Switch-SvcDetail $S.Name $true }
    Set-SvcRowLook $S.Name
    $b
}
# 2.0 b19 (maquette) : panneau de détail sous la ligne : description complète, fichier (ouvrir l'emplacement), nom interne
# (copier), conseil de désactivation ; un seul panneau ouvert à la fois
function Switch-SvcDetail([string]$Name, [bool]$Force = $false) {
    $r = $SvcUI.Rows[$Name]; if (-not $r) { return }
    $open = $Force -or -not ($r.Detail -and "$($r.Detail.Visibility)" -eq 'Visible')
    if ($open -and $SvcUI.Open -and $SvcUI.Open -ne $Name) { $o = $SvcUI.Rows[$SvcUI.Open]; if ($o -and $o.Detail) { $o.Detail.Visibility = 'Collapsed'; $o.Chev.Text = [string][char]0xE70D } }
    if ($open -and -not $r.Detail) { $r.Detail = New-SvcDetail $r.Row.DataContext; [void]$r.Wrap.Children.Add($r.Detail) }
    if ($r.Detail) { $r.Detail.Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' }) }
    $r.Chev.Text = [string][char]$(if ($open) { 0xE70E } else { 0xE70D })
    $SvcUI.Open = $(if ($open) { $Name } else { $null })
}
function New-SvcDetail($S) {
    $d = [Windows.Controls.Border]::new(); $d.Margin = New-Thickness 0 8 4 4; $d.Padding = New-Thickness 14 10 14 10; $d.CornerRadius = [Windows.CornerRadius]::new(8)
    $d.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); $d.Cursor = [Windows.Input.Cursors]::Arrow
    $sp = [Windows.Controls.StackPanel]::new(); $d.Child = $sp
    $ds = New-Text $(if ($S.Desc) { "$($S.Desc)" } else { 'Pas de description fournie par le service.' }) $(if ($S.Desc) { '' } else { 'Muted' }); $ds.TextWrapping = 'Wrap'; [void]$sp.Children.Add($ds)
    $opt = $(if ($S.Name -in $SvcCritical) { '' } else { Get-SvcOptionalText "$($S.Name)" })
    if ($opt) { $t = New-Text $opt; $t.TextWrapping = 'Wrap'; $t.Margin = New-Thickness 0 6 0 0; $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush'); [void]$sp.Children.Add($t) }
    $kv = [Windows.Controls.Grid]::new(); $kv.Margin = New-Thickness 0 10 0 0
    foreach ($w in 'Auto', '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$kv.ColumnDefinitions.Add($cd) }
    $i = 0
    foreach ($x in @(@('Fichier', $(if ($S.File) { "$($S.File)" } else { 'inconnu' }), 'file'), @('Nom interne', "$($S.Name)", 'copy'))) {
        [void]$kv.RowDefinitions.Add([Windows.Controls.RowDefinition]::new())
        $k = New-Text $x[0] 'Muted'; $k.Margin = New-Thickness 0 3 16 3; $k.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetRow($k, $i); [void]$kv.Children.Add($k)
        $v = New-Text $x[1]; $v.TextTrimming = 'CharacterEllipsis'; $v.TextWrapping = 'NoWrap'; $v.ToolTip = $x[1]; $v.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetRow($v, $i); [Windows.Controls.Grid]::SetColumn($v, 1); [void]$kv.Children.Add($v)
        $bt = New-Button $(if ($x[2] -eq 'file') { 'Ouvrir l''emplacement' } else { 'Copier' }); $bt.Padding = New-Thickness 10 0 10 0; $bt.Margin = New-Thickness 10 2 0 2; $bt.Tag = $x[1]
        if ($x[2] -eq 'file') { $bt.IsEnabled = [bool]$S.File -and (Test-Path -LiteralPath "$($S.File)"); $bt.Add_Click({ param($s, $e) try { Start-Process explorer.exe "/select,`"$($s.Tag)`"" } catch { Write-UiLog "Ouverture de l'emplacement : $($_.Exception.Message)" 'ERROR' } }) }
        else { $bt.Add_Click({ param($s, $e) [void](Invoke-CopyButton $s "$($s.Tag)") }) }
        [Windows.Controls.Grid]::SetRow($bt, $i); [Windows.Controls.Grid]::SetColumn($bt, 2); [void]$kv.Children.Add($bt); $i++
    }
    [void]$sp.Children.Add($kv)
    $d
}
function Set-SvcRowLook([string]$Name) {
    $r = $SvcUI.Rows[$Name]; if (-not $r) { return }
    $S = $r.Row.DataContext
    $run = $S.State -eq 'Running'; $dis = $S.Start -eq 'Disabled'; $crit = $S.Name -in $SvcCritical
    $r.State.Text = $(switch ($S.State) { 'Running' { 'En cours' } 'Stopped' { 'Arrêté' } 'Paused' { 'En pause' } 'Start Pending' { 'Démarrage...' } 'Stop Pending' { 'Arrêt...' } default { $S.State } })
    $r.Dot.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $(if ($run) { 'OkFgBrush' } elseif ($dis) { 'ErrFgBrush' } else { 'MutedBrush' }))
    $r.Start.Text = $(if ($SvcStartText[$S.Start]) { $SvcStartText[$S.Start] } else { $S.Start })
    $r.Start.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($dis) { 'ErrFgBrush' } else { 'FgBrush' }))
    $busy = [bool]$SvcUI.Busy
    # bouton 1 : Arrêter si démarré, sinon Démarrer (grisé si désactivé)
    $r.B1.DataContext = $(if ($run) { 'stop' } else { 'start' }); $r.B1.Content = $(if ($run) { 'Arrêter' } else { 'Démarrer' })
    $r.B1.IsEnabled = -not $busy -and $(if ($run) { $S.Stop -and -not $crit } else { -not $dis })
    $r.B1.ToolTip = $(if ($run -and $crit) { 'Service indispensable à Windows : arrêt non proposé' } elseif ($run -and -not $S.Stop) { 'Ce service refuse l''arrêt' } elseif (-not $run -and $dis) { 'Service désactivé : le réactiver d''abord' } else { $null })
    # bouton 2 : Désactiver / Réactiver
    $r.B2.DataContext = $(if ($dis) { 'enable' } else { 'disable' }); $r.B2.Content = $(if ($dis) { 'Réactiver' } else { 'Désactiver' })
    # service indispensable déjà désactivé (version précédente, autre outil) : « Réactiver » reste possible
    $r.B2.IsEnabled = -not $busy -and ($dis -or -not $crit) -and -not $S.User -and $S.Start -notin 'Boot', 'System'
    $r.B2.ToolTip = $(if ($crit -and -not $dis) { 'Service indispensable à Windows : désactivation non proposée' } elseif ($S.User) { 'Service par utilisateur : type de démarrage géré par Windows' } elseif ($dis) { 'Remet le type de démarrage d''avant la désactivation (Manuel si inconnu)' } else { 'Arrête le service et l''empêche de démarrer' })
}
function Test-SvcVisible($S, [string]$Q) {
    if ($SvcUI.Scope -eq 'Other' -and $S.Ms) { return $false }
    if ($SvcUI.Scope -eq 'Ms' -and -not $S.Ms) { return $false }
    if ($SvcUI.RunOnly -and $S.State -ne 'Running') { return $false }
    -not $Q -or (Test-TextHas "$($S.Disp)" $Q) -or (Test-TextHas "$($S.Name)" $Q) -or (Test-TextHas "$($S.Co)" $Q)
}
function Update-SvcList {
    $d = $SvcUI.Data; if (-not $d) { return }
    # construction par tranches de 40 lignes (avant : ~280 lignes d'un bloc, « Interface bloquée 2,4 à 3,0 s » à
    # l'ouverture de l'onglet) : la 1re tout de suite, la suite en priorité Background, l'interface se dessine et répond
    # entre deux tranches ; une nouvelle construction annule la précédente (numéro de génération). Tri et compteurs une
    # fois la liste complète.
    $SvcUI.Gen = 1 + [int]$SvcUI.Gen
    $Ui.SvcList.Children.Clear(); $SvcUI.Rows = @{}
    $SvcUI.Pending = [Collections.Generic.Queue[object]]::new()
    foreach ($s in @($d)) { if ($s) { $SvcUI.Pending.Enqueue($s) } }
    Add-SvcRowChunk $SvcUI.Gen
}
function Add-SvcRowChunk([int]$Gen) {
    if ($Gen -ne $SvcUI.Gen -or -not $SvcUI.Pending) { return }
    $q = "$($Ui.SvcFind.Text)".Trim() -replace '[\[\]\*\?]', ''
    $n = 0
    while ($SvcUI.Pending.Count -and $n -lt 40) {
        $s = $SvcUI.Pending.Dequeue(); $row = New-SvcRow $s
        # filtre et recherche en cours appliqués dès la construction
        $row.Visibility = $(if (Test-SvcVisible $s $q) { 'Visible' } else { 'Collapsed' })
        [void]$Ui.SvcList.Children.Add($row); $n++
    }
    if ($SvcUI.Pending.Count) {
        if (-not $SvcUI.Busy -and -not $SvcUI.Reading) { $Ui.SvcStatus.Text = 'Affichage des services... ({0} sur {1})' -f $SvcUI.Rows.Count, @($SvcUI.Data).Count }
        [void]$Window.Dispatcher.BeginInvoke([Action[object]]{ param($g) try { Add-SvcRowChunk $g } catch { $SvcUI.Pending = $null; Write-Ignored 'Liste des services' $_ } }, [Windows.Threading.DispatcherPriority]::Background, [object]$Gen)
        return
    }
    $SvcUI.Pending = $null
    Set-SvcOrder
    Update-SvcFilter
}
function Update-SvcFilter {
    $d = @($SvcUI.Data | Where-Object { $_ -and $_.Name }); $q = "$($Ui.SvcFind.Text)".Trim() -replace '[\[\]\*\?]', ''
    $n = 0
    foreach ($s in $d) {
        $r = $SvcUI.Rows[$s.Name]; if (-not $r) { continue }
        $v = Test-SvcVisible $s $q; $r.Row.Visibility = $(if ($v) { 'Visible' } else { 'Collapsed' }); if ($v) { $n++ }
    }
    $ms = @($d | Where-Object { $_.Ms }).Count
    $Ui.SvcFOther.Content = 'Autres éditeurs ({0})' -f ($d.Count - $ms); $Ui.SvcFMs.Content = 'Microsoft ({0})' -f $ms; $Ui.SvcFAll.Content = 'Tous ({0})' -f $d.Count
    foreach ($p in @(@($Ui.SvcFOther, 'Other'), @($Ui.SvcFMs, 'Ms'), @($Ui.SvcFAll, 'All'))) { $p[0].Tag = $(if ($p[1] -eq $SvcUI.Scope) { 'on' } else { '' }) }
    $Ui.SvcFRun.Tag = $(if ($SvcUI.RunOnly) { 'on' } else { '' })
    $Ui.SvcEmpty.Text = $(if ($n) { '' } elseif ($q) { 'Aucun service pour cette recherche.' } else { 'Aucun service dans cette vue.' })
    # construction par tranches en cours : ni « Aucun service » ni compteur partiel (repris à la fin de la construction)
    $Ui.SvcEmpty.Visibility = $(if ($n -or $SvcUI.Pending) { 'Collapsed' } else { 'Visible' })
    if (-not $SvcUI.Busy -and -not $SvcUI.Reading -and -not $SvcUI.Pending) {
        $run = @($d | Where-Object { $_.State -eq 'Running' }).Count
        $Ui.SvcStatus.Text = '{0} services affichés sur {1}  ·  {2} en cours  ·  lu {3}' -f $n, $d.Count, $run, (Format-Age $SvcUI.Stamp)
    }
}

# démarrage du type mémorisé à la désactivation (sc.exe : auto, delayed-auto, demand)
# fichier lu avec repli sur sa version précédente (.bak) et écrit de façon atomique ; aucun des deux lisible : jamais réécrit
# (avant : réécrit avec le seul service du moment, les types de démarrage mémorisés des autres services étaient perdus)
function Read-SvcSavedState {
    $st = Read-JsonState $SvcStateFile 'Services désactivés'
    $h = [ordered]@{}; if ($st.Data) { foreach ($p in $st.Data.PSObject.Properties) { $h[$p.Name] = "$($p.Value)" } }
    @{ Ok = $st.Ok; Start = $h }
}
function Get-SvcSavedStart([string]$Name) {
    $v = "$((Read-SvcSavedState).Start[$Name])"
    $(if ($v -in 'auto', 'delayed-auto', 'demand') { $v } else { 'demand' })
}
# $true si enregistré ; $false si le fichier est illisible (laissé tel quel) ou l'écriture impossible
function Save-SvcSavedStart([string]$Name, [string]$Start) {
    $st = Read-SvcSavedState; if (-not $st.Ok) { return $false }
    $h = $st.Start
    if ($Start) { $h[$Name] = $Start } else { $h.Remove($Name) }
    try { [void][IO.Directory]::CreateDirectory((Split-Path $SvcStateFile)); Write-FileAtomic $SvcStateFile (ConvertTo-Json -InputObject ([pscustomobject]$h)); $true } catch { Write-Ignored 'Services désactivés' $_; $false }
}
# Action permise sur un service (revue 1.20.16, X-08) : $null si permis, sinon le motif. Arrêt et désactivation refusés pour
# un nom vide ou générique, un service critique ($SvcCritical) ou un service dont un dépendant actif est critique (arrêté
# en cascade). Démarrage et réactivation toujours permis.
function Test-SvcActionAllowed([string]$Name, [string]$Op, [string[]]$Dependents, [string[]]$Critical) {
    if (-not "$Name".Trim() -or $Name.IndexOfAny([char[]]'*?\/') -ge 0) { return "nom de service refusé : « $Name »" }
    if ($Op -notin 'stop', 'disable') { return $null }
    if ($Critical -contains $Name) { return "service indispensable à Windows ($Name) : arrêt et désactivation refusés" }
    $hit = @($Dependents | Where-Object { $Critical -contains $_ })
    if ($hit.Count) { return ('arrêt refusé : service indispensable dépendant ({0})' -f ($hit -join ', ')) }
    $null
}
function Invoke-SvcAction([string]$Name, [string]$Op) {
    $r = $SvcUI.Rows[$Name]; if (-not $r -or $SvcUI.Busy -or $SvcUI.Reading) { return }
    $S = $r.Row.DataContext
    $who = '« {0} » ({1})' -f $S.Disp, $S.Name
    $warn = $(if ($S.Ms) { "`n`nService Microsoft : une fonction de Windows peut cesser de marcher (son nom et sa description, au survol de la ligne, indiquent laquelle)." } else { '' })
    $start = ''
    switch ($Op) {
        'stop' {
            $dep = @(); try { $dep = @((Get-Service -Name $Name -ErrorAction Stop).DependentServices | Where-Object { $_.Status -eq 'Running' } | ForEach-Object { $_.DisplayName }) } catch { Write-Ignored 'Services dépendants' $_ }
            $m = "Arrêter le service $who ?" + $(if ($dep.Count) { "`n`nServices dépendants arrêtés aussi : " + ($dep -join ', ') + '.' } else { '' }) + $warn + "`n`nIl redémarre au prochain démarrage de Windows si son démarrage est automatique."
            if (-not (Confirm-Action $m)) { return }
        }
        'disable' {
            # dépendants en cours : arrêtés aussi par Stop-Service -Force, nommés comme pour « Arrêter »
            $dep = @(); try { $dep = @((Get-Service -Name $Name -ErrorAction Stop).DependentServices | Where-Object { $_.Status -eq 'Running' } | ForEach-Object { $_.DisplayName }) } catch { Write-Ignored 'Services dépendants' $_ }
            if (-not (Confirm-Action (("Désactiver le service $who ?`n`nIl est arrêté et ne démarre plus, même au démarrage de Windows. Réactivable ici (type de démarrage actuel mémorisé : {0})." -f $SvcStartText[$S.Start]) + $(if ($dep.Count) { "`n`nServices dépendants arrêtés aussi : " + ($dep -join ', ') + '.' } else { '' }) + $warn))) { return }
            if (-not (Save-SvcSavedStart $Name $(switch ($S.Start) { 'Auto' { 'auto' } 'Delayed' { 'delayed-auto' } default { 'demand' } }))) {
                Write-UiLog ('Service « {0} » : type de démarrage actuel ({1}) non mémorisé, fichier {2} illisible ou impossible à écrire (laissé tel quel) ; « Réactiver » le remettra en Manuel.' -f $S.Disp, $SvcStartText[$S.Start], $SvcStateFile) 'WARN'
            }
        }
        'enable' { $start = Get-SvcSavedStart $Name }
    }
    # contrôle avant de marquer l'onglet occupé (avant : action refusée = onglet bloqué jusqu'au redémarrage de l'application)
    $deps = @(try { @((Get-Service -Name $Name -ErrorAction Stop).DependentServices | Where-Object { $_.Status -ne 'Stopped' } | ForEach-Object { $_.Name }) } catch { @() })
    $why = Test-SvcActionAllowed $Name $Op $deps $SvcCritical
    if ($why) { Write-UiLog ('Service « {0} » : {1}.' -f $S.Disp, $why) 'WARN'; Show-Info "Action refusée.`n`n$why"; return }
    $SvcUI.Busy = @{ Name = $Name; Op = $Op; Disp = $S.Disp; T0 = [DateTime]::Now }
    $Sync.SvcActReq = @{ Name = $Name; Op = $Op; Start = $start; Critical = $SvcCritical }; $Sync.SvcActRes = $null
    foreach ($k in @($SvcUI.Rows.Keys)) { $SvcUI.Rows[$k].B1.IsEnabled = $false; $SvcUI.Rows[$k].B2.IsEnabled = $false }
    $Ui.SvcRefresh.IsEnabled = $false; $Ui.SvcProg.IsIndeterminate = $true; $Ui.SvcProg.Visibility = 'Visible'
    Update-SvcBusyText
    # temps écoulé affiché pendant l'action (arrêt de service parfois long)
    if (-not $SvcUI.Timer) { $SvcUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $SvcUI.Timer.Interval = [TimeSpan]::FromSeconds(1); $SvcUI.Timer.Add_Tick({ Update-SvcBusyText }) }
    $SvcUI.Timer.Start()
    # contrôle des services critiques repris dans la tâche (même fonction, sans copie dans le code source)
    Start-BgJob 'SvcAct' ("function Test-SvcActionAllowed {`n$((Get-Item 'function:Test-SvcActionAllowed').Definition)`n}`n" + $SvcActScript)
}
function Update-SvcBusyText {
    $b = $SvcUI.Busy; if (-not $b) { if ($SvcUI.Timer) { $SvcUI.Timer.Stop() }; return }
    $v = $(switch ($b.Op) { 'start' { 'Démarrage' } 'stop' { 'Arrêt' } 'disable' { 'Désactivation' } default { 'Réactivation' } })
    $Ui.SvcStatus.Text = '{0} de « {1} »  ·  {2}' -f $v, $b.Disp, (Format-Elapsed ([DateTime]::Now - $b.T0))
}
$BgJobDone['SvcAct'] = {
    $b = $SvcUI.Busy; $SvcUI.Busy = $null; if ($SvcUI.Timer) { $SvcUI.Timer.Stop() }
    $Ui.SvcProg.Visibility = 'Collapsed'; $Ui.SvcRefresh.IsEnabled = $true
    $r = $Sync.SvcActRes
    # tâche de fond terminée sans résultat (runspace en erreur) : échec affiché (avant : état « en cours » effacé sans message)
    if ($b -and -not $r) { $r = @{ Ok = $false; Msg = 'action interrompue sans résultat (tâche de fond en erreur)' } }
    if ($b -and $r) {
        $row = $SvcUI.Rows[$b.Name]
        if ($row -and $r.State) { $row.Row.DataContext.State = $r.State; $row.Row.DataContext.Start = $r.Start; $row.Row.DataContext.Stop = $r.Stop }
        $v = $(switch ($b.Op) { 'start' { 'démarré' } 'stop' { 'arrêté' } 'disable' { 'désactivé' } default { 'réactivé' } })
        if ($r.Ok) {
            if ($b.Op -eq 'enable') { [void](Save-SvcSavedStart $b.Name '') }
            Write-UiLog ('Service « {0} » ({1}) {2}.' -f $b.Disp, $b.Name, $v) 'OK'
            Add-SessionEvent 'Réglages' ('Service ' + $b.Disp) $v 'ok'
        } else {
            Write-UiLog ('Service « {0} » ({1}) non {2} : {3}' -f $b.Disp, $b.Name, $v, $r.Msg) 'ERROR'
            Add-SessionEvent 'Réglages' ('Service ' + $b.Disp) "échec : $($r.Msg)" 'error'
            Show-Info ("Service « {0} » non {1}.`n`n{2}" -f $b.Disp, $v, $r.Msg) 'Error'
        }
    }
    foreach ($k in @($SvcUI.Rows.Keys)) { Set-SvcRowLook $k }
    Update-SvcFilter
    if ($b -and $r -and $r.Ok) {
        # réglages qui lisent ce service (Indexation de la recherche = WSearch...) : relus, référence mise à jour (sinon
        # signalés « modifiés hors de l'application » au lancement suivant)
        foreach ($tr in @($TweakRows | Where-Object { $_.Tweak -and $_.Tweak.Get -and "$($_.Tweak.Get)" -match ('(?i)\b{0}\b' -f [regex]::Escape($b.Name)) })) {
            try { $v = Get-TweakValue $tr.Tweak; if ("$v" -ne "$($tr.Current)") { Complete-TweakChange $tr $v $v } } catch { Write-Ignored 'Réglage lié au service' $_ }
        }
        # démarrer / arrêter / désactiver entraîne aussi les services dépendants ou requis : liste relue (fusion sur place)
        if ($b.Op -in 'start', 'stop', 'disable') { Start-SvcRead }
    }
}

# filtres et recherche (recalcul 200 ms après la dernière frappe)
foreach ($p in @(@($Ui.SvcFOther, 'Other'), @($Ui.SvcFMs, 'Ms'), @($Ui.SvcFAll, 'All'))) {
    $p[0].DataContext = $p[1]; $p[0].Add_Click({ param($s, $e) $SvcUI.Scope = "$($s.DataContext)"; Update-SvcFilter; $Ui.SvcScroll.ScrollToTop() })
}
$Ui.SvcFRun.Add_Click({ $SvcUI.RunOnly = -not $SvcUI.RunOnly; Update-SvcFilter; $Ui.SvcScroll.ScrollToTop() })
$Ui.SvcRefresh.Add_Click({ Start-SvcRead })
$SvcUI.FindTimer = [Windows.Threading.DispatcherTimer]::new(); $SvcUI.FindTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$SvcUI.FindTimer.Add_Tick({ $SvcUI.FindTimer.Stop(); Update-SvcFilter })
$Ui.SvcFind.Add_TextChanged({ $Ui.SvcFindHint.Visibility = $(if ($Ui.SvcFind.Text) { 'Collapsed' } else { 'Visible' }); $SvcUI.FindTimer.Stop(); $SvcUI.FindTimer.Start() })
$Ui.SvcFind.Add_GotKeyboardFocus({ $Ui.SvcFindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush') })
$Ui.SvcFind.Add_LostKeyboardFocus({ $Ui.SvcFindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') })
$Ui.SvcFindBox.Add_MouseLeftButtonDown({ [void]$Ui.SvcFind.Focus() })
# en-tête aligné sur les lignes : marge droite = largeur réelle de la barre de défilement
$Ui.SvcScroll.Add_ScrollChanged({ param($s, $e) if ($e.ViewportWidthChange -or $e.ExtentHeightChange) { Set-ListHeadMargin $Ui.SvcScroll $Ui.SvcHead } })

# en-tête des services : colonnes triables (tri par défaut : nom)
$SvcUI.SortKey = 'Name'; $SvcUI.SortDesc = $false
Set-ListHeader $Ui.SvcHead @(@{ T = 'SERVICE'; W = -2; K = 'Name' }, @{ T = 'IMPORTANCE'; W = 110; K = 'Level' }, @{ T = 'ÉTAT'; W = 100; K = 'State' }, @{ T = 'DÉMARRAGE'; W = 130; K = 'Start' }, @{ T = 'ÉDITEUR'; W = 0; K = 'Co' }, @{ T = ''; W = 206 }) $SvcUI { Set-SvcOrder }
Update-HeadArrow $SvcUI
