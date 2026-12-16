# ---------- Rapport d'erreur : texte anonymisé (version, Windows, problème, dernières lignes du journal) que l'utilisateur
# copie ou envoie sur GitHub : nouveau ticket prérempli ouvert dans son navigateur, qu'il valide lui-même (compte GitHub
# gratuit). Rien ne part sans son clic : aucun jeton dans l'application (il serait lisible par tous dans l'exe), aucun envoi
# automatique. Noms de l'utilisateur et du poste, dossier du profil et adresses e-mail remplacés avant affichage.
$ReportRing = [Collections.Generic.Queue[string]]::new()
$ReportMax = 80
function Protect-ReportText([string]$Text, [string[]]$Names, [string[]]$Profiles) {
    # adresses e-mail d'abord (sinon le nom masqué avant l'arobase les rendrait méconnaissables)
    $t = [regex]::Replace($Text, '[\w.+-]+@[\w-]+(\.[\w-]+)+', '<adresse e-mail>')
    foreach ($p in @($Profiles | Where-Object { $_ -and $_.Length -ge 4 } | Sort-Object Length -Descending)) { $t = [regex]::Replace($t, [regex]::Escape($p), '%USERPROFILE%', 'IgnoreCase') }
    foreach ($n in @($Names | Where-Object { $_ -and $_.Length -ge 3 } | Sort-Object Length -Descending)) { $t = [regex]::Replace($t, '(?<![\w-])' + [regex]::Escape($n) + '(?![\w-])', '<masqué>', 'IgnoreCase') }
    $t
}
function Get-ErrorReport([string]$Err, [int]$Max = $ReportMax) {
    $os = '{0} (build {1}.{2})' -f $OsCaption, $cvTop.CurrentBuild, $cvTop.UBR
    $log = @($ReportRing); if ($log.Count -gt $Max) { $log = @($log | Select-Object -Last $Max) }
    $l = [Collections.Generic.List[string]]::new()
    foreach ($x in @('### Problème', $(if ($Err) { $Err } else { '(à décrire)' }), '', '### Ce que je faisais', '(à compléter)', '',
            '### Poste', "- Oliv_Maintenance $AppVersion", "- $os", ('- Mode {0}, page {1}' -f $OvUI.Mode, $Sync.ShownPage), '',
            ('### Journal ({0} dernières lignes)' -f $log.Count), '```')) { $l.Add([string]$x) }
    foreach ($x in $log) { $l.Add("$x".TrimEnd()) }
    $l.Add('```')
    Protect-ReportText ($l -join "`n") @($env:USERNAME, $UserName, $env:COMPUTERNAME) @($env:USERPROFILE, $UserProfilePath)
}
# adresse du ticket prérempli : journal raccourci tant que l'adresse dépasse ce que les navigateurs acceptent (environ 8 000)
function Get-ReportUrl([string]$Err) {
    $title = $(if ($Err) { 'Erreur : ' + $(if ($Err.Length -gt 90) { $Err.Substring(0, 90) + '...' } else { $Err }) } else { 'Problème signalé' })
    $title = Protect-ReportText $title @($env:USERNAME, $UserName, $env:COMPUTERNAME) @($env:USERPROFILE, $UserProfilePath)
    $n = $ReportMax
    while ($true) {
        $url = 'https://github.com/{0}/issues/new?title={1}&body={2}' -f $UpdRepo, [Uri]::EscapeDataString($title), [Uri]::EscapeDataString((Get-ErrorReport $Err $n))
        if ($url.Length -le 7500 -or $n -le 0) { return $url }
        $n = [int][math]::Floor($n / 2)
    }
}
function Show-ErrorReport([string]$Err) {
    $txt = Get-ErrorReport $Err
    $ready = {
        param($dlg, $bp)
        $cp = New-Button 'Copier le rapport'; $cp.MinWidth = 96; $cp.Margin = New-Thickness 8 0 0 0; $cp.Tag = $txt
        $cp.Add_Click({ param($s, $e) [void](Invoke-CopyButton $s "$($s.Tag)" 'Copié' 'Rapport d''erreur copié.') })
        $gh = New-Button 'Envoyer sur GitHub'; $gh.MinWidth = 96; $gh.Margin = New-Thickness 8 0 0 0; $gh.Tag = $Err
        $gh.ToolTip = 'Ouvre un ticket prérempli dans le navigateur : il reste à le relire et à cliquer sur « Create »'
        $gh.Add_Click({ param($s, $e)
            try {
                Open-WebPage (Get-ReportUrl "$($s.Tag)")
                $s.Content = 'Ouvert dans le navigateur'; $s.IsEnabled = $false
                Write-UiLog 'Rapport d''erreur : ticket GitHub prérempli ouvert dans le navigateur.' 'APP'
            } catch { Show-Toast 'Navigateur introuvable : copier le rapport à la place' $false; Write-FileLog "Rapport d'erreur : $($_.Exception.Message)" 'WARN' }
        })
        $bp.Children.Insert(0, $gh); $bp.Children.Insert(0, $cp)
    }
    [void](Show-Dialog ("Signaler un problème`n`nCe rapport aide à corriger le problème. Les noms de l'utilisateur et du poste et les adresses e-mail en sont retirés. Rien n'est envoyé sans votre accord.") 'Info' @(@{ T = 'Fermer'; V = 'Close'; C = $true }) ($txt -split "`n") 'Envoyer sur GitHub : un ticket prérempli s''ouvre dans le navigateur (compte GitHub gratuit), à relire puis valider. Sans compte : copier le rapport et l''envoyer par message.' 760 $null $ready)
}
