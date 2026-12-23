# ---------- Onglet Réseau : outils de diagnostic en un clic (gauche) et terminal PowerShell / CMD (droite). Chaque
# commande tourne dans un processus enfant (administrateur, comme l'application), lu en tâche de fond ; sortie relayée
# ligne par ligne par un minuteur. Une commande à la fois, arrêt possible (processus et ses enfants). Dossier courant
# gardé entre deux commandes (cd / Set-Location traités par l'application). Fichier journal : programme lancé seulement.
$ShellUI = @{ Built = $false; Mode = 'PS'; Cwd = $env:SystemDrive + '\'; Hist = [Collections.Generic.List[string]]::new(); HistPos = -1; Timer = $null }
$Sync.ShellQ = [Collections.Concurrent.ConcurrentQueue[string]]::new()
$ShellScript = @'
$q = $Sync.ShellReq; $Sync.ShellPid = $null
$oem = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
$ansi = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
$u8 = [Text.UTF8Encoding]::new($false, $true)
# UTF-8 valide d'abord, sinon OEM ou ANSI : celui qui donne le plus de caractères français
$dec = {
    param([byte[]]$B)
    $t = try { $u8.GetString($B) } catch {
        $o = $oem.GetString($B); $a = $ansi.GetString($B)
        $sc = { param($s) ([regex]::Matches($s, '[éèêëàâäùûüôöîïçÉÈÊËÀÂÙÛÔÎÏÇœŒ«» \u2019]')).Count }
        $(if ((& $sc $a) -gt (& $sc $o)) { $a } else { $o })
    }
    $t.TrimEnd("`r").Replace("`0", '').Replace([string][char]0x200E, '').Replace([string][char]0x200F, '')
}
try {
    $psi = [Diagnostics.ProcessStartInfo]::new($q.File, $q.Args)
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $q.Cwd
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
    $p = [Diagnostics.Process]::Start($psi); $Sync.ShellPid = $p.Id
    try { $p.StandardInput.Close() } catch { $null = $_ }
    $err = $p.StandardError.BaseStream.CopyToAsync(($ms = [IO.MemoryStream]::new()))
    $st = $p.StandardOutput.BaseStream; $buf = New-Object byte[] 8192; $pend = [Collections.Generic.List[byte]]::new()
    while (($n = $st.Read($buf, 0, $buf.Length)) -gt 0) {
        $s0 = 0
        while ($s0 -lt $n) {
            $i = [Array]::IndexOf($buf, [byte]10, $s0, $n - $s0)
            if ($i -lt 0) { $pend.AddRange([ArraySegment[byte]]::new($buf, $s0, $n - $s0)); break }
            $pend.AddRange([ArraySegment[byte]]::new($buf, $s0, $i - $s0)); $Sync.ShellQ.Enqueue((& $dec $pend.ToArray())); $pend.Clear()
            $s0 = $i + 1
        }
    }
    if ($pend.Count) { $Sync.ShellQ.Enqueue((& $dec $pend.ToArray())) }
    $p.WaitForExit(); [void]$err.Wait(5000)
    if ($ms.Length) { foreach ($l in ((& $dec $ms.ToArray()) -split "`n")) { $Sync.ShellQ.Enqueue('! ' + $l.TrimEnd("`r")) } }
    $Sync.ShellRc = $p.ExitCode
} catch { $Sync.ShellQ.Enqueue("! $($_.Exception.Message)"); $Sync.ShellRc = -1 }
finally { $Sync.ShellPid = $null }
'@
function Add-ShellText([string]$Text) {
    $o = $Ui.ShellOut
    $o.AppendText($Text + [Environment]::NewLine)
    # 400 000 caractères au plus : début retiré (ping continu, netstat répétés)
    if ($o.Text.Length -gt 400000) { $o.Text = $o.Text.Substring($o.Text.Length - 300000) }
    $o.ScrollToEnd()
}
# commande en cours, ou terminée avec une fin de sortie encore à afficher
function Test-ShellBusy { $BgJobs.ContainsKey('Shell') -or [bool]$ShellUI.End }
# nom écrit au fichier journal : programme ou commande reconnu, jamais ses arguments (mots de passe). Avant : ligne entière.
# Reconnu = fichier existant (chemin, entre guillemets ou non, ou dossiers du PATH), commande interne ou applet « Verbe-Nom » ;
# tout le reste (affectation, texte, variable, mot inconnu peut-être collé par erreur) : « commande »
$ShellBuiltins = @('assoc', 'cat', 'copy', 'del', 'dir', 'echo', 'erase', 'for', 'ftype', 'gci', 'if', 'ls', 'md', 'mkdir', 'move', 'popd', 'ps', 'pushd', 'pwd', 'rd', 'ren', 'rename', 'rmdir', 'set', 'title', 'tree', 'type', 'ver', 'vol')
function Get-ShellLogName([string]$Text, [string]$Mode, [string]$Cwd) {
    $any = 'commande'; $t = "$Text".Trim(); $call = $false
    if ($Mode -eq 'PS' -and $t -match '^[&.]\s+(.+)$') { $t = $Matches[1]; $call = $true }
    # texte entre guillemets : un programme pour CMD ou après « & », une simple chaîne sinon
    if ($t -match '^(["''])(.+?)\1(\s|$)') { if ($Mode -eq 'PS' -and -not $call) { return $any }; $n = $Matches[2] }
    else { $n = ($t -split '\s+')[0] }
    if ($n -notmatch '^[\p{L}\p{N} ._:\\/()~-]+$') { return $any }
    try {
        if ($n -match '[\\/]') {
            $p = $(if ([IO.Path]::IsPathRooted($n)) { $n } else { Join-Path $Cwd $n })
            foreach ($x in '', '.exe', '.cmd', '.bat') { if ([IO.File]::Exists($p + $x)) { return [IO.Path]::GetFileName($p) } }
            return $any
        }
        if ($n -in $ShellBuiltins) { return $n.ToLower() }
        if ($Mode -eq 'PS' -and $n -match '^([A-Za-z]+)-[A-Za-z]+$' -and (Get-Verb -verb $Matches[1])) { return $n }
        foreach ($d in @("$env:PATH" -split ';' | Where-Object { $_ })) { foreach ($x in '', '.exe', '.cmd', '.bat', '.com', '.msc') { if ([IO.Path]::GetExtension($n + $x) -and [IO.File]::Exists([IO.Path]::Combine($d.Trim('"'), $n + $x))) { return $n } } }
    } catch { Write-Ignored 'Terminal (nom du programme)' $_ }
    $any
}
function Update-ShellState {
    $busy = Test-ShellBusy
    $Ui.ShellRun.IsEnabled = -not $busy; $Ui.ShellStop.IsEnabled = $busy
    $Ui.ShellPs.Tag = $(if ($ShellUI.Mode -eq 'PS') { 'on' } else { '' }); $Ui.ShellCmd.Tag = $(if ($ShellUI.Mode -eq 'CMD') { 'on' } else { '' })
    $Ui.ShellPrompt.Text = $(if ($ShellUI.Mode -eq 'PS') { "PS $($ShellUI.Cwd)>" } else { "$($ShellUI.Cwd)>" })
    foreach ($b in @($ShellUI.Buttons)) { $b.IsEnabled = -not $busy }
}
# $Mode : PS ou CMD ; $Shown : texte affiché (commande des boutons de gauche)
function Invoke-ShellCommand([string]$Text, [string]$Mode = $ShellUI.Mode, [string]$Shown = '') {
    $t = "$Text".Trim(); if (-not $t) { return }
    if (Test-ShellBusy) { Show-Toast 'Une commande est déjà en cours : l''arrêter ou attendre sa fin' $false; return }
    if (-not $Shown) { if (-not $ShellUI.Hist.Count -or $ShellUI.Hist[$ShellUI.Hist.Count - 1] -ne $t) { $ShellUI.Hist.Add($t) }; $ShellUI.HistPos = -1 }
    Add-ShellText ('{0} {1}' -f $(if ($Mode -eq 'PS') { "PS $($ShellUI.Cwd)>" } else { "$($ShellUI.Cwd)>" }), $(if ($Shown) { $Shown } else { $t }))
    # effacement et changement de dossier : traités ici (chaque commande tourne dans un nouveau processus)
    if ($t -match '^(?i)(cls|clear|clear-host)$') { $Ui.ShellOut.Clear(); return }
    if ($t -match '^(?i)(cd|chdir|sl|set-location)(\s+/d)?\s*$') { Add-ShellText $ShellUI.Cwd; return }
    if ($t -match '^(?i)(cd|chdir|sl|set-location)(\s+/d)?\s+(.+)$') {
        $arg = $Matches[3].Trim().Trim('"', "'")
        try {
            $np = [IO.Path]::GetFullPath($(if ([IO.Path]::IsPathRooted($arg)) { $arg } else { Join-Path $ShellUI.Cwd $arg }))
            if ([IO.Directory]::Exists($np)) { $ShellUI.Cwd = $np } else { Add-ShellText "! Dossier introuvable : $np" }
        } catch { Add-ShellText "! $($_.Exception.Message)" }
        Update-ShellState; return
    }
    if (-not [IO.Directory]::Exists($ShellUI.Cwd)) { $ShellUI.Cwd = $env:SystemDrive + '\' }
    Write-FileLog ('Terminal ({0}) : {1}' -f $Mode, (Get-ShellLogName $t $Mode $ShellUI.Cwd))
    $sys = [Environment]::GetFolderPath('System')
    if ($Mode -eq 'PS') {
        # sortie UTF-8, objets mis en forme comme dans la console (Out-String), barres de progression masquées
        $code = "[Console]::OutputEncoding = [Text.Encoding]::UTF8; `$ProgressPreference = 'SilentlyContinue'; & { $t } 2>&1 | Out-String -Stream -Width 220"
        $Sync.ShellReq = @{ File = (Join-Path $sys 'WindowsPowerShell\v1.0\powershell.exe'); Args = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code)); Cwd = $ShellUI.Cwd }
    } else {
        $Sync.ShellReq = @{ File = (Join-Path $sys 'cmd.exe'); Args = '/d /s /c "' + $t + '"'; Cwd = $ShellUI.Cwd }
    }
    $Sync.ShellRc = $null
    Start-BgJob 'Shell' $ShellScript
    $ShellUI.Timer.Start()
    Update-ShellState
}
# commande terminée : le minuteur affiche le reste de la sortie, tranche par tranche, puis s'arrête (Complete-ShellOutput).
# Avant : une seule tranche de 2 000 lignes était lue ici, la suite ne s'affichait qu'à la commande suivante
$BgJobDone['Shell'] = { $ShellUI.End = $true; Receive-ShellOutput; Complete-ShellOutput }
function Complete-ShellOutput {
    if (-not $ShellUI.End -or -not $Sync.ShellQ.IsEmpty) { return }
    $ShellUI.End = $false; $ShellUI.Timer.Stop()
    if ($null -ne $Sync.ShellRc -and $Sync.ShellRc -ne 0) { Add-ShellText ('(code retour {0})' -f $Sync.ShellRc) }
    Add-ShellText ''
    Update-ShellState
}
# sortie en retard de plus de 20 000 lignes : les plus anciennes sont passées (le terminal ne garde que les 300 000 derniers
# caractères), 40 ms au plus par passage pour ne pas figer l'interface
function Skip-ShellBacklog($Queue, [int]$Keep = 20000, [int]$MaxMs = 40) {
    $sw = [Diagnostics.Stopwatch]::StartNew(); $l = $null; $n = 0
    $over = $Queue.Count - $Keep
    while ($n -lt $over -and $Queue.TryDequeue([ref]$l)) { $n++; if ($n % 500 -eq 0 -and $sw.ElapsedMilliseconds -ge $MaxMs) { break } }
    $n
}
function Receive-ShellOutput {
    $l = $null; $sb = [Text.StringBuilder]::new(); $n = 0
    $cut = Skip-ShellBacklog $Sync.ShellQ
    if ($cut) { [void]$sb.AppendLine(('(... {0:N0} lignes non affichées)' -f $cut)) }
    while ($n -lt 2000 -and $Sync.ShellQ.TryDequeue([ref]$l)) { [void]$sb.AppendLine($l); $n++ }
    if ($sb.Length) { $o = $Ui.ShellOut; $o.AppendText($sb.ToString()); if ($o.Text.Length -gt 400000) { $o.Text = $o.Text.Substring($o.Text.Length - 300000) }; $o.ScrollToEnd() }
}
# arrêt : processus de la commande et ses enfants (ping -t, tracert...) ; uniquement le processus lancé par le terminal
function Stop-ShellCommand {
    # commande finie, fin de sortie en cours d'affichage : reste abandonné
    if ($ShellUI.End) { $Sync.ShellQ = [Collections.Concurrent.ConcurrentQueue[string]]::new(); Complete-ShellOutput; return }
    $id = $Sync.ShellPid; if (-not $id) { return }
    try { & (Join-Path ([Environment]::GetFolderPath('System')) 'taskkill.exe') /PID $id /T /F 2>&1 | Out-Null } catch { Write-Ignored 'Arrêt de la commande du terminal' $_ }
    Add-ShellText '^C (commande arrêtée)'
}
# cible saisie (nom ou adresse) : lettres, chiffres, point, tiret, deux-points (IPv6), souligné ; sinon refus
# cibles proposées : passerelle de la 1re carte active (lue sans CIM, instantané), DNS publics, un site
function Get-NetTargetPreset {
    $gw = $null
    try {
        foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ("$($n.OperationalStatus)" -ne 'Up' -or "$($n.NetworkInterfaceType)" -in 'Loopback', 'Tunnel') { continue }
            $g = @($n.GetIPProperties().GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and "$($_.Address)" -ne '0.0.0.0' })[0]
            if ($g) { $gw = "$($g.Address)"; break }
        }
    } catch { Write-Ignored 'Passerelle (cibles du diagnostic)' $_ }
    if ($gw) { @{ T = 'Passerelle'; V = $gw; Tip = 'Box ou routeur du réseau local' } }
    @{ T = '8.8.8.8'; V = '8.8.8.8'; Tip = 'DNS public de Google' }
    @{ T = '1.1.1.1'; V = '1.1.1.1'; Tip = 'DNS public de Cloudflare' }
    @{ T = 'microsoft.com'; V = 'www.microsoft.com'; Tip = 'Site Internet (résolution DNS comprise)' }
}
function Get-NetTarget {
    $t = "$($ShellUI.Target.Text)".Trim()
    if (-not $t) { Show-Toast 'Saisir une adresse ou un nom dans « Cible »' $false; return $null }
    if ($t -notmatch '^[A-Za-z0-9._:\-]{1,253}$') { Show-Toast 'Cible invalide : nom ou adresse IP seulement' $false; return $null }
    $t
}
function New-NetCard([string]$Title, [string]$Desc, [int]$Glyph) {
    $c = New-Card $Title $Desc ([string][char]$Glyph)
    # sous « Dépannage de la connexion », au-dessus des cartes Wi-Fi et hosts (construites avant, à la fin du démarrage)
    $ix = [int]$ShellUI.NetN; if ($ix -gt $Ui.NetLeft.Children.Count) { $ix = $Ui.NetLeft.Children.Count }
    [void]$Ui.NetLeft.Children.Insert($ix, $c.Card); $ShellUI.NetN = $ix + 1
    $c.Body
}
function New-NetButton($Panel, [string]$Text, [string]$Tip, [scriptblock]$Click) {
    $b = New-Button $Text 'ActionBtn'; $b.MinWidth = 0; $b.Padding = New-Thickness 12 0 12 0; $b.Margin = New-Thickness 0 0 8 8
    $b.ToolTip = $Tip; $b.Add_Click($Click); [void]$Panel.Children.Add($b); $ShellUI.Buttons += $b
}
# 2.0 b12 (maquette) : tuile « nom + ce que ça donne » (commande exacte au survol), 3 par ligne
function New-NetTile($Panel, [string]$Text, [string]$Desc, [string]$Tip, [scriptblock]$Click) {
    $b = New-Button '' 'ActionBtn'; $b.MinWidth = 0; $b.Height = [double]::NaN; $b.Padding = New-Thickness 12 9 12 9; $b.Margin = New-Thickness 0 0 8 8
    $b.HorizontalContentAlignment = 'Left'; $b.ToolTip = $Tip; $b.Add_Click($Click)
    $sp = [Windows.Controls.StackPanel]::new()
    $t = New-Text $Text; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($t)
    $d = New-Text $Desc 'Muted'; $d.TextTrimming = 'CharacterEllipsis'; $d.Margin = New-Thickness 0 2 0 0; [void]$sp.Children.Add($d)
    $b.Content = $sp; [void]$Panel.Children.Add($b); $ShellUI.Buttons += $b
}
function New-NetPage {
    if ($ShellUI.Built) { return }
    $ShellUI.Built = $true; $ShellUI.Buttons = @(); $ShellUI.NetN = 1
    # ---- cible
    $body = New-NetCard 'Diagnostic' 'Cible : nom de domaine, nom de poste ou adresse IP' 0xE968
    $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 38 0 16 10
    foreach ($w in 0, 1) { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w) { [Windows.GridLength]::new(90) } else { [Windows.GridLength]::new(1, [Windows.GridUnitType]::Star) }); [void]$g.ColumnDefinitions.Add($cd) }
    $mk = { param($v, $tip) $x = [Windows.Controls.TextBox]::new(); $x.Text = $v; $x.Height = 32; $x.Padding = New-Thickness 8 0 8 0; $x.VerticalContentAlignment = 'Center'; $x.ToolTip = $tip
        $x.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'BgBrush'); $x.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush'); $x.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, 'LineBrush'); $x }
    $ShellUI.Target = & $mk '8.8.8.8' 'Cible : nom ou adresse IP'
    $ShellUI.Port = & $mk '443' 'Port TCP (test de port)'; $ShellUI.Port.Margin = New-Thickness 8 0 0 0; [Windows.Controls.Grid]::SetColumn($ShellUI.Port, 1)
    [void]$g.Children.Add($ShellUI.Target); [void]$g.Children.Add($ShellUI.Port); [void]$body.Children.Add($g)
    # 2.0 b18 (maquette) : cibles courantes en puces (boutons segmentés) : clic = cible remplie ; puce allumée = cible saisie
    $box = [Windows.Controls.Border]::new(); $box.Style = $Window.FindResource('SegBox'); $box.HorizontalAlignment = 'Left'; $box.Margin = New-Thickness 38 0 16 10
    $seg = [Windows.Controls.WrapPanel]::new(); $box.Child = $seg; [void]$body.Children.Add($box); $ShellUI.TargetChips = @()
    foreach ($x in @(Get-NetTargetPreset)) {
        $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('SegBtn'); $b.Content = $x.T; $b.DataContext = $x.V; $b.ToolTip = '{0} ({1})' -f $x.Tip, $x.V
        # passerelle relue au clic (réseau changé, adresse renouvelée depuis l'ouverture de la page)
        $b.Add_Click({ param($s, $e)
            if ("$($s.Content)" -eq 'Passerelle') { $gp = @(Get-NetTargetPreset | Where-Object { $_.T -eq 'Passerelle' })[0]; if ($gp) { $s.DataContext = $gp.V; $s.ToolTip = '{0} ({1})' -f $gp.Tip, $gp.V } }
            $ShellUI.Target.Text = "$($s.DataContext)" })
        [void]$seg.Children.Add($b); $ShellUI.TargetChips += $b
    }
    $ShellUI.Target.Add_TextChanged({ foreach ($b in @($ShellUI.TargetChips)) { $b.Tag = $(if ("$($b.DataContext)" -eq "$($ShellUI.Target.Text)".Trim()) { 'on' } else { '' }) } })
    foreach ($b in @($ShellUI.TargetChips)) { $b.Tag = $(if ("$($b.DataContext)" -eq "$($ShellUI.Target.Text)".Trim()) { 'on' } else { '' }) }
    $w = [Windows.Controls.WrapPanel]::new(); $w.Margin = New-Thickness 38 0 10 8; [void]$body.Children.Add($w)
    New-NetButton $w 'Tester (ping)' 'ping -n 4 <cible>' { $t = Get-NetTarget; if ($t) { Invoke-ShellCommand "ping -n 4 $t" 'CMD' } }
    New-NetButton $w 'Tester en continu' 'ping -t <cible> : bouton Arrêter pour finir' { $t = Get-NetTarget; if ($t) { Invoke-ShellCommand "ping -t $t" 'CMD' } }
    New-NetButton $w 'Chemin (tracert)' 'tracert -d <cible> : chemin jusqu''à la cible, sans résolution des noms' { $t = Get-NetTarget; if ($t) { Invoke-ShellCommand "tracert -d -w 1000 $t" 'CMD' } }
    New-NetButton $w 'Pertes par routeur (pathping)' 'pathping -n <cible> : chemin et pertes par routeur (plusieurs minutes)' { $t = Get-NetTarget; if ($t) { Invoke-ShellCommand "pathping -n -q 25 $t" 'CMD' } }
    New-NetButton $w 'Résoudre le nom (nslookup)' 'nslookup <cible> : résolution DNS' { $t = Get-NetTarget; if ($t) { Invoke-ShellCommand "nslookup $t" 'CMD' } }
    New-NetButton $w 'Test du port' 'Test-NetConnection <cible> -Port <port>' {
        $t = Get-NetTarget; if (-not $t) { return }
        $p = "$($ShellUI.Port.Text)".Trim(); if ($p -notmatch '^\d{1,5}$' -or [int]$p -gt 65535) { Show-Toast 'Port invalide (1 à 65535)' $false; return }
        Invoke-ShellCommand "Test-NetConnection -ComputerName '$t' -Port $p -InformationLevel Detailed" 'PS'
    }
    # ---- configuration du poste
    $body = New-NetCard 'Configuration et outils' 'Cartes, adresses, DNS, routes et connexions' 0xE839
    $w = [Windows.Controls.Primitives.UniformGrid]::new(); $w.Columns = 3; $w.Margin = New-Thickness 38 0 2 8; [void]$body.Children.Add($w)
    $w.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 420) { 2 } else { 3 }); if ($s.Columns -ne $n) { $s.Columns = $n } })
    New-NetTile $w 'Ma configuration' 'ipconfig /all' 'ipconfig /all' { Invoke-ShellCommand 'ipconfig /all' 'CMD' }
    New-NetTile $w 'IP publique' 'adresse vue d''Internet' 'Adresse IP publique du poste (api.ipify.org)' { Invoke-ShellCommand "'IP publique : ' + (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 10)" 'PS' 'IP publique' }
    New-NetTile $w 'Serveurs DNS' 'utilisés par chaque carte' 'Get-DnsClientServerAddress (IPv4)' { Invoke-ShellCommand "Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { `$_.ServerAddresses } | Format-Table InterfaceAlias, ServerAddresses -AutoSize" 'PS' 'Serveurs DNS' }
    New-NetTile $w 'Vider le cache DNS' 'noms résolus à neuf' 'ipconfig /flushdns' { Invoke-ShellCommand 'ipconfig /flushdns' 'CMD' }
    New-NetTile $w 'Renouveler l''IP' 'nouvelle adresse DHCP' 'ipconfig /renew : nouvelle demande au serveur DHCP' { if (Confirm-Action "Renouveler l'adresse IP des cartes en DHCP ?`n`nLa connexion réseau peut être coupée quelques secondes.") { Invoke-ShellCommand 'ipconfig /renew' 'CMD' } }
    New-NetTile $w 'Wi-Fi' 'réseau, signal, débit' 'netsh wlan show interfaces : réseau, signal, débit' { Invoke-ShellCommand 'netsh wlan show interfaces' 'CMD' }
    New-NetTile $w 'Appareils voisins' 'table ARP' 'arp -a' { Invoke-ShellCommand 'arp -a' 'CMD' }
    New-NetTile $w 'Routes' 'table de routage' 'route print' { Invoke-ShellCommand 'route print' 'CMD' }
    New-NetTile $w 'Connexions' 'ports en écoute, PID' 'netstat -ano : connexions et ports en écoute, avec le PID' { Invoke-ShellCommand 'netstat -ano' 'CMD' }
    New-NetTile $w 'Partages' 'lecteurs réseau connectés' 'net use : lecteurs réseau connectés' { Invoke-ShellCommand 'net use' 'CMD' }
    # ---- terminal
    $ShellUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $ShellUI.Timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $ShellUI.Timer.Add_Tick({ Receive-ShellOutput; Complete-ShellOutput })
    $Ui.ShellPs.Add_Click({ $ShellUI.Mode = 'PS'; Update-ShellState; [void]$Ui.ShellIn.Focus() })
    $Ui.ShellCmd.Add_Click({ $ShellUI.Mode = 'CMD'; Update-ShellState; [void]$Ui.ShellIn.Focus() })
    $Ui.ShellRun.Add_Click({ $c = $Ui.ShellIn.Text; $Ui.ShellIn.Clear(); Invoke-ShellCommand $c })
    $Ui.ShellStop.Add_Click({ Stop-ShellCommand })
    $Ui.ShellClear.Add_Click({ $Ui.ShellOut.Clear(); [void]$Ui.ShellIn.Focus() })
    $Ui.ShellIn.Add_PreviewKeyDown({
            param($s, $e)
            $h = $ShellUI.Hist
            switch ("$($e.Key)") {
                'Return' { $c = $s.Text; $s.Clear(); Invoke-ShellCommand $c; $e.Handled = $true }
                'Up' { if ($h.Count) { if ($ShellUI.HistPos -lt 0) { $ShellUI.HistPos = $h.Count } ; $ShellUI.HistPos = [math]::Max([int]0, [int]($ShellUI.HistPos - 1)); $s.Text = $h[$ShellUI.HistPos]; $s.CaretIndex = $s.Text.Length }; $e.Handled = $true }
                'Down' { if ($h.Count -and $ShellUI.HistPos -ge 0) { $ShellUI.HistPos++; if ($ShellUI.HistPos -ge $h.Count) { $ShellUI.HistPos = -1; $s.Clear() } else { $s.Text = $h[$ShellUI.HistPos]; $s.CaretIndex = $s.Text.Length } }; $e.Handled = $true }
            }
        })
    Add-ShellText ('Terminal {0} : PowerShell 5.1 ou CMD, exécuté en administrateur sur {1}. Flèches haut / bas : commandes précédentes.' -f $AppVersion, $env:COMPUTERNAME)
    Add-ShellText ''
    Update-ShellState
}
# Dépannage de la connexion : test et réinitialisation réseau en tête de l'onglet Réseau (avant : carte Dépannage de
# Maintenance, loin des outils réseau). Lignes du XAML déplacées au chargement, mêmes boutons et mêmes états.
function Move-NetRepairRow {
    # 2.0.9 : test et réparation dans une seule carte
    $c = New-Card 'Connexion' 'Pas d''accès au réseau ou à Internet' ([string][char]0xE90F)
    $row = $Ui.NetCheckBtn; while ($row -and -not ($row -is [Windows.Controls.Border])) { $row = [Windows.LogicalTreeHelper]::GetParent($row) }
    if (-not $row) { return }
    [void]$row.Parent.Children.Remove($row); $row.Margin = New-Thickness 20 0 18 8; [void]$c.Body.Children.Add($row)
    Add-Spacer $c.Body
    [void]$Ui.NetLeft.Children.Insert(0, $c.Card)
}
try { Move-NetRepairRow } catch { Write-Ignored 'Dépannage de la connexion' $_ }
# 2.0 b18 : chaîne du test de connexion : Carte > Passerelle > DNS > Internet, une pastille par étape (vert, orange, rouge,
# gris = pas testée car une étape précédente a échoué)
$NetStepLook = @{ ok = @('OkFgBrush', 0xE73E, 'fonctionne'); warn = @('WarnFgBrush', 0xE7BA, 'à surveiller'); fail = @('ErrFgBrush', 0xE711, 'en échec'); '' = @('MutedBrush', 0xE9CE, 'pas testé') }
function Get-NetStepState($V) { $(if ("$V" -in 'ok', 'warn', 'fail') { "$V" } else { '' }) }
function Show-NetChain($Steps) {
    $p = $Ui.NetChain; if (-not $p -or -not $Steps) { return }
    $p.Children.Clear(); $first = $true
    foreach ($k in @($Steps.Keys)) {
        if (-not $first) { $sep = New-Text ([string][char]0xE76C); $sep.FontFamily = $FontIconUi; $sep.FontSize = 9; $sep.VerticalAlignment = 'Center'; $sep.Margin = New-Thickness 4 0 4 0; $sep.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [void]$p.Children.Add($sep) }
        $first = $false
        $s = Get-NetStepState $Steps[$k]; $lk = $NetStepLook[$s]
        $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(10); $b.Padding = New-Thickness 8 2 10 2; $b.Margin = New-Thickness 0 2 0 2
        $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $b.ToolTip = '{0} : {1}' -f $k, $lk[2]
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $b.Child = $sp
        $g = New-Text ([string][char]$lk[1]); $g.FontFamily = $FontIconUi; $g.FontSize = 10; $g.VerticalAlignment = 'Center'; $g.Margin = New-Thickness 0 0 6 0; $g.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $lk[0])
        $t = New-Text $k; $t.FontSize = 12; $t.VerticalAlignment = 'Center'
        [void]$sp.Children.Add($g); [void]$sp.Children.Add($t); [void]$p.Children.Add($b)
    }
    $p.Visibility = 'Visible'; if ($Ui.NetChainHint) { $Ui.NetChainHint.Visibility = 'Collapsed' }
}