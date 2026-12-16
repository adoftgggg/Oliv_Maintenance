# ---------- Onglet Réseau : outils de diagnostic en un clic (gauche) et terminal PowerShell / CMD (droite). Chaque
# commande tourne dans un processus enfant (administrateur, comme l'application), lu en tâche de fond ; sortie relayée
# ligne par ligne par un minuteur. Une commande à la fois, arrêt possible (processus et ses enfants). Dossier courant
# gardé entre deux commandes (cd / Set-Location traités par l'application). Commandes écrites au fichier journal.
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
function Update-ShellState {
    $busy = $BgJobs.ContainsKey('Shell')
    $Ui.ShellRun.IsEnabled = -not $busy; $Ui.ShellStop.IsEnabled = $busy
    $Ui.ShellPs.Tag = $(if ($ShellUI.Mode -eq 'PS') { 'on' } else { '' }); $Ui.ShellCmd.Tag = $(if ($ShellUI.Mode -eq 'CMD') { 'on' } else { '' })
    $Ui.ShellPrompt.Text = $(if ($ShellUI.Mode -eq 'PS') { "PS $($ShellUI.Cwd)>" } else { "$($ShellUI.Cwd)>" })
    foreach ($b in @($ShellUI.Buttons)) { $b.IsEnabled = -not $busy }
}
# $Mode : PS ou CMD ; $Shown : texte affiché (commande des boutons de gauche)
function Invoke-ShellCommand([string]$Text, [string]$Mode = $ShellUI.Mode, [string]$Shown = '') {
    $t = "$Text".Trim(); if (-not $t) { return }
    if ($BgJobs.ContainsKey('Shell')) { Show-Toast 'Une commande est déjà en cours : l''arrêter ou attendre sa fin' $false; return }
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
    Write-FileLog ('Terminal ({0}, {1}) : {2}' -f $Mode, $ShellUI.Cwd, $t)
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
$BgJobDone['Shell'] = {
    Receive-ShellOutput
    if ($null -ne $Sync.ShellRc -and $Sync.ShellRc -ne 0) { Add-ShellText ('(code retour {0})' -f $Sync.ShellRc) }
    Add-ShellText ''
    $ShellUI.Timer.Stop(); Update-ShellState
}
function Receive-ShellOutput {
    $l = $null; $sb = [Text.StringBuilder]::new(); $n = 0
    while ($n -lt 2000 -and $Sync.ShellQ.TryDequeue([ref]$l)) { [void]$sb.AppendLine($l); $n++ }
    if ($sb.Length) { $o = $Ui.ShellOut; $o.AppendText($sb.ToString()); if ($o.Text.Length -gt 400000) { $o.Text = $o.Text.Substring($o.Text.Length - 300000) }; $o.ScrollToEnd() }
}
# arrêt : processus de la commande et ses enfants (ping -t, tracert...) ; uniquement le processus lancé par le terminal
function Stop-ShellCommand {
    $id = $Sync.ShellPid; if (-not $id) { return }
    try { & (Join-Path ([Environment]::GetFolderPath('System')) 'taskkill.exe') /PID $id /T /F 2>&1 | Out-Null } catch { Write-Ignored 'Arrêt de la commande du terminal' $_ }
    Add-ShellText '^C (commande arrêtée)'
}
# cible saisie (nom ou adresse) : lettres, chiffres, point, tiret, deux-points (IPv6), souligné ; sinon refus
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
    $b = New-Button $Text 'ActionBtn'; $b.Height = 30; $b.MinWidth = 0; $b.Padding = New-Thickness 12 0 12 0; $b.Margin = New-Thickness 0 0 8 8
    $b.ToolTip = $Tip; $b.Add_Click($Click); [void]$Panel.Children.Add($b); $ShellUI.Buttons += $b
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
    $body = New-NetCard 'Configuration réseau' 'Cartes, adresses, DNS, routes et connexions' 0xE839
    $w = [Windows.Controls.WrapPanel]::new(); $w.Margin = New-Thickness 38 0 10 8; [void]$body.Children.Add($w)
    New-NetButton $w 'Ma configuration (ipconfig)' 'ipconfig /all' { Invoke-ShellCommand 'ipconfig /all' 'CMD' }
    New-NetButton $w 'IP publique' 'Adresse IP publique du poste (api.ipify.org)' { Invoke-ShellCommand "'IP publique : ' + (Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 10)" 'PS' 'IP publique' }
    New-NetButton $w 'Serveurs DNS' 'Get-DnsClientServerAddress (IPv4)' { Invoke-ShellCommand "Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { `$_.ServerAddresses } | Format-Table InterfaceAlias, ServerAddresses -AutoSize" 'PS' 'Serveurs DNS' }
    New-NetButton $w 'Vider le cache DNS' 'ipconfig /flushdns' { Invoke-ShellCommand 'ipconfig /flushdns' 'CMD' }
    New-NetButton $w 'Renouveler l''IP' 'ipconfig /renew : nouvelle demande au serveur DHCP' { if (Confirm-Action "Renouveler l'adresse IP des cartes en DHCP ?`n`nLa connexion réseau peut être coupée quelques secondes.") { Invoke-ShellCommand 'ipconfig /renew' 'CMD' } }
    New-NetButton $w 'Wi-Fi' 'netsh wlan show interfaces : réseau, signal, débit' { Invoke-ShellCommand 'netsh wlan show interfaces' 'CMD' }
    New-NetButton $w 'Appareils voisins (ARP)' 'arp -a' { Invoke-ShellCommand 'arp -a' 'CMD' }
    New-NetButton $w 'Routes' 'route print' { Invoke-ShellCommand 'route print' 'CMD' }
    New-NetButton $w 'Connexions' 'netstat -ano : connexions et ports en écoute, avec le PID' { Invoke-ShellCommand 'netstat -ano' 'CMD' }
    New-NetButton $w 'Partages' 'net use : lecteurs réseau connectés' { Invoke-ShellCommand 'net use' 'CMD' }
    # ---- terminal
    $ShellUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $ShellUI.Timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $ShellUI.Timer.Add_Tick({ Receive-ShellOutput })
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
    $c = New-Card 'Dépannage de la connexion' 'Pas d''accès au réseau ou à Internet' ([string][char]0xE90F)
    foreach ($nm in 'NetCheckBtn', 'NetResetBtn') {
        $row = $Ui[$nm]; while ($row -and -not ($row -is [Windows.Controls.Border])) { $row = [Windows.LogicalTreeHelper]::GetParent($row) }
        if (-not $row) { continue }
        [void]$row.Parent.Children.Remove($row); [void]$c.Body.Children.Add($row)
    }
    Add-Spacer $c.Body
    [void]$Ui.NetLeft.Children.Insert(0, $c.Card)
}
try { Move-NetRepairRow } catch { Write-Ignored 'Dépannage de la connexion' $_ }