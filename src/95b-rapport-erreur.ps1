# ---------- Rapport d'erreur : texte anonymisé (version, Windows, problème, dernières lignes du journal) que l'utilisateur
# relit puis envoie d'un clic, sans compte : le relais des rapports (Cloudflare Workers, dossier relais du dépôt) crée le
# ticket GitHub avec sa propre clé. Aucune clé dans l'application (elle serait lisible par tous dans l'exe), aucun envoi
# sans le clic de l'utilisateur. Noms de l'utilisateur et du poste, dossier du profil et adresses e-mail remplacés avant
# affichage. Sans relais configuré : copie du rapport seulement.
# relais des rapports (Cloudflare Workers, mis en place le 2026-12-17)
$ReportRelay = 'https://oliv-rapports.oliv-maintenance.workers.dev/rapport'
$ReportRing = [Collections.Generic.Queue[string]]::new()
$ReportMax = 80
$ReportUI = @{ Btn = $null }
# limites d'un nom : ni lettre, ni chiffre, ni tiret (avant : \w, qui compte « _ », laissait passer « NOM_2026.. »)
function Protect-ReportText([string]$Text, [string[]]$Names, [string[]]$Profiles) {
    # adresses e-mail d'abord (sinon le nom masqué avant l'arobase les rendrait méconnaissables)
    $t = [regex]::Replace($Text, '[\w.+-]+@[\w-]+(\.[\w-]+)+', '<adresse e-mail>')
    foreach ($p in @($Profiles | Where-Object { $_ -and $_.Length -ge 4 } | Sort-Object Length -Descending)) { $t = [regex]::Replace($t, [regex]::Escape($p), '%USERPROFILE%', 'IgnoreCase') }
    foreach ($n in @($Names | Where-Object { $_ -and $_.Length -ge 3 } | Sort-Object Length -Descending)) { $t = [regex]::Replace($t, '(?<![\p{L}\p{N}-])' + [regex]::Escape($n) + '(?![\p{L}\p{N}-])', '<masqué>', 'IgnoreCase') }
    # identifiant de compte Windows (SID local, de domaine ou Entra) : désigne le poste ou l'entreprise
    [regex]::Replace($t, 'S-1-(5-21|12-1)(-\d+)+', '<identifiant>', 'IgnoreCase')
}
# noms à masquer : compte de l'élévation et compte de la session, avec et sans leur domaine, dossier du profil, domaine
function Get-ReportName([string[]]$Accounts, [string[]]$Profiles, [string[]]$Others) {
    @(@($Accounts) + @($Accounts | Where-Object { $_ } | ForEach-Object { $_ -split '\\' }) + @($Profiles | Where-Object { $_ } | ForEach-Object { Split-Path -Leaf $_ }) + @($Others) | Where-Object { $_ } | Select-Object -Unique)
}
function Protect-ReportLocal([string]$Text) {
    # OneDrive professionnel : « OneDrive - Nom de l'entreprise »
    $t = [regex]::Replace($Text, 'OneDrive - [^\\/"\r\n]+', 'OneDrive - <masqué>')
    $pr = @($env:USERPROFILE, $UserProfilePath)
    Protect-ReportText $t (Get-ReportName @($env:USERNAME, $UserName) $pr @($env:COMPUTERNAME, $env:USERDOMAIN)) $pr
}
function Get-ErrorReport([string]$Err, [string]$Doing) {
    $os = '{0} (build {1}.{2})' -f $OsCaption, $cvTop.CurrentBuild, $cvTop.UBR
    $log = @($ReportRing)
    $l = [Collections.Generic.List[string]]::new()
    foreach ($x in @('### Problème', $(if ($Err) { $Err } else { '(non précisé)' }), '', '### Ce que faisait l''utilisateur', $(if ("$Doing".Trim()) { "$Doing".Trim() } else { '(non précisé)' }), '',
            '### Poste', "- Oliv_Maintenance $AppVersion", "- $os", ('- Mode {0}, page {1}' -f $OvUI.Mode, $Sync.ShownPage), '',
            ('### Journal ({0} dernières lignes)' -f $log.Count), '```')) { $l.Add([string]$x) }
    foreach ($x in $log) { $l.Add("$x".TrimEnd()) }
    $l.Add('```')
    Protect-ReportLocal ($l -join "`n")
}
# envoi au relais en arrière-plan (fenêtre libre) ; réponse lue par la suite de la tâche ($BgJobDone.Rapport)
$ReportSendScript = @'
$r = @{ Ok = $false; Msg = '' }
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $b = [Text.Encoding]::UTF8.GetBytes($Sync.ReportJson)
    $j = Invoke-RestMethod -Uri $Sync.ReportRelay -Method Post -Body $b -ContentType 'application/json; charset=utf-8' -Headers @{ 'User-Agent' = 'Oliv_Maintenance' } -TimeoutSec 20 -UseBasicParsing -ErrorAction Stop
    if ($j.ok) { $r.Ok = $true; $r.Msg = "$($j.numero)" } else { $r.Msg = "$($j.erreur)" }
} catch {
    $m = $_.Exception.Message
    try { $s = $_.Exception.Response.GetResponseStream(); $t = [IO.StreamReader]::new($s).ReadToEnd(); $e = $t | ConvertFrom-Json; if ($e.erreur) { $m = "$($e.erreur)" } } catch { $null = $_ }
    $r.Msg = $m
}
$Sync.ReportRes = $r
'@
# problème signalé (rapport envoyé ou copié) : son bandeau disparaît, il n'y a plus rien à faire. Autre erreur arrivée
# entre-temps : bandeau gardé
function Close-ReportedBanner([string]$Err) {
    if (-not $Err) { return }
    if ($ErrBanner.Row -and "$($ErrBanner.Last)" -ceq $Err) { Close-ErrorBanner }
    if ($WuFailUI.Row -and "$($WuFailUI.Msg)" -ceq $Err) { Hide-WuFailBanner }
}
$BgJobDone['Rapport'] = {
    $r = $Sync.ReportRes; $b = $ReportUI.Btn
    if ($r -and $r.Ok) {
        if ($b) { $b.Content = 'Envoyé'; $b.IsEnabled = $false }
        Write-UiLog ('Rapport d''erreur envoyé (n° {0}), merci.' -f $r.Msg) 'OK'; Show-Toast 'Rapport envoyé, merci'
        Close-ReportedBanner "$($ReportUI.Err)"
    } else {
        if ($b) { $b.Content = 'Réessayer'; $b.IsEnabled = $true }
        $m = $(if ($r) { $r.Msg } else { 'pas de réponse' })
        Write-FileLog "Rapport d'erreur non envoyé : $m" 'WARN'; Show-Toast ('Envoi impossible : {0}. Copier le rapport à la place.' -f $m) $false
    }
}
function Send-ErrorReport($Btn, [string]$Err, [string]$Doing) {
    if ($BgJobs.ContainsKey('Rapport')) { return }
    $title = Protect-ReportLocal $(if ($Err) { $(if ($Err.Length -gt 120) { $Err.Substring(0, 120) + '...' } else { $Err }) } else { 'Problème signalé' })
    $Sync.ReportJson = ConvertTo-Json -Compress -InputObject ([ordered]@{ app = 'Oliv_Maintenance'; version = "$AppVersion"; titre = $title; texte = (Get-ErrorReport $Err $Doing) })
    $Sync.ReportRelay = $ReportRelay; $Sync.ReportRes = $null
    $ReportUI.Btn = $Btn; $ReportUI.Err = $Err; $Btn.Content = 'Envoi...'; $Btn.IsEnabled = $false
    Start-BgJob 'Rapport' $ReportSendScript
}
function Show-ErrorReport([string]$Err) {
    $txt = Get-ErrorReport $Err ''
    # ce que faisait l'utilisateur (facultatif), ajouté au rapport à l'envoi ou à la copie ; noms de variables distincts
    # de ceux de Show-Dialog, où $ready est exécuté (sa liste s'appelle $tb)
    $sp = [Windows.Controls.StackPanel]::new()
    $lb = New-Text 'Ce que vous faisiez (facultatif) :' 'Muted'; $lb.Margin = New-Thickness 0 0 0 4; [void]$sp.Children.Add($lb)
    $rpDoing = [Windows.Controls.TextBox]::new(); $rpDoing.Height = 54; $rpDoing.TextWrapping = 'Wrap'; $rpDoing.AcceptsReturn = $true; $rpDoing.Padding = New-Thickness 6 4 6 4
    $rpDoing.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'BgBrush'); $rpDoing.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
    $rpDoing.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, 'LineBrush'); $rpDoing.SetResourceReference([Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, 'FgBrush')
    [void]$sp.Children.Add($rpDoing)
    $ready = {
        param($dlg, $bp)
        $cp = New-Button 'Copier le rapport'; $cp.MinWidth = 96; $cp.Margin = New-Thickness 8 0 0 0; $cp.Tag = @{ Err = $Err; Box = $rpDoing }
        $cp.Add_Click({ param($s, $e) if (Invoke-CopyButton $s (Get-ErrorReport $s.Tag.Err $s.Tag.Box.Text) 'Copié' 'Rapport d''erreur copié.') { Close-ReportedBanner "$($s.Tag.Err)" } })
        $bp.Children.Insert(0, $cp)
        if ($ReportRelay) {
            $se = New-Button 'Envoyer'; $se.MinWidth = 96; $se.Margin = New-Thickness 8 0 0 0; $se.Tag = @{ Err = $Err; Box = $rpDoing }
            $se.ToolTip = 'Envoie ce rapport au développeur, sans compte'
            $se.Add_Click({ param($s, $e) Send-ErrorReport $s $s.Tag.Err $s.Tag.Box.Text })
            $bp.Children.Insert(1, $se)
        }
    }
    $foot = $(if ($ReportRelay) { 'Envoyer : le rapport part directement au développeur, sans compte ni navigateur.' } else { 'Copier le rapport puis l''envoyer au développeur par message.' })
    [void](Show-Dialog ("Signaler un problème`n`nCe rapport aide à corriger le problème. Les noms de l'utilisateur et du poste et les adresses e-mail en sont retirés. Rien n'est envoyé sans votre accord.") 'Info' @(@{ T = 'Fermer'; V = 'Close'; C = $true }) ($txt -split "`n") $foot 760 $sp $ready)
}
