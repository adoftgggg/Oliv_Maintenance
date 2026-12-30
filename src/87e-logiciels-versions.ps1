# ---------- Logiciels : nouveautés d'une mise à jour et retour à la version précédente
# Nouveautés : lues dans le manifeste du paquet sur le dépôt public de winget (microsoft/winget-pkgs), dans la langue
# par défaut du manifeste ; indépendant de la langue de Windows (avant : aucune note, seulement les numéros de version).
# Seul l'identifiant du paquet est envoyé (adresse du fichier), rien sur le poste ni l'utilisateur.
# Retour en arrière : depuis l'Historique, réinstallation de la version d'avant une mise à jour réussie (winget install
# --version), logiciel exclu des mises à jour pour qu'elle ne soit pas reproposée aussitôt.

# chemin d'un manifeste dans winget-pkgs : manifests/<1re lettre>/<identifiant, un dossier par segment>/<version>/<fichier>
function Get-WingetManifestUrl([string]$Id, [string]$Ver, [string]$File) {
    if (-not $Id -or -not $Ver -or $Id -notmatch '^[\w+-]+(\.[\w.+-]+)+$') { return '' }
    'https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/{0}/{1}/{2}/{3}' -f $Id.Substring(0, 1).ToLower(), ($Id -replace '\.', '/'), [uri]::EscapeDataString($Ver), $File
}
# paquet du dépôt winget (pas une application du Store ni un paquet local) : notes et versions antérieures disponibles
function Test-WingetRepoId([string]$Id) { [bool]($Id -and $Id -notmatch '^MSIX\\' -and $Id -notmatch '^[0-9A-Z]{12}$' -and $Id -match '^[\w+-]+(\.[\w.+-]+)+$') }
# ReleaseNotes (texte sur une ligne, ou bloc « | » / « > » indenté) et ReleaseNotesUrl d'un manifeste de langue
function ConvertFrom-ManifestNote([string]$Yaml) {
    $r = @{ Notes = ''; Url = '' }
    $lines = @($Yaml -split "`r?`n")
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '^ReleaseNotesUrl:\s*(.*)$') { $r.Url = $Matches[1].Trim().Trim('"', "'"); continue }
        if ($l -notmatch '^ReleaseNotes:\s*(.*)$') { continue }
        $v = $Matches[1].Trim()
        if ($v -match '^[|>][-+]?$') {
            $blk = [Collections.Generic.List[string]]::new()
            for ($j = $i + 1; $j -lt $lines.Count -and ($lines[$j] -match '^\s' -or $lines[$j] -eq ''); $j++) { $blk.Add($lines[$j]) }
            $ind = @($blk | Where-Object { $_.Trim() } | ForEach-Object { $_.Length - $_.TrimStart().Length } | Measure-Object -Minimum).Minimum
            $r.Notes = (@($blk | ForEach-Object { if ($_.Length -ge $ind) { $_.Substring($ind) } else { '' } }) -join "`n").Trim()
            $i = $j - 1
        } else { $r.Notes = $v.Trim('"', "'") -replace '\\n', "`n" }
    }
    if ($r.Url -notmatch '^https?://') { $r.Url = '' }
    $r
}
# téléchargement des manifestes en arrière-plan : manifeste de version (langue par défaut), puis manifeste de cette langue
$SoftNotesScript = @'
$r = @{ Ok = $false; Yaml = ''; Msg = '' }
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $h = @{ 'User-Agent' = 'Oliv_Maintenance' }
    $v = Invoke-WebRequest -Uri ($Sync.NotesBase + $Sync.NotesId + '.yaml') -Headers $h -TimeoutSec 20 -UseBasicParsing -ErrorAction Stop
    $loc = 'en-US'; if ("$($v.Content)" -match '(?m)^DefaultLocale:\s*([\w-]+)') { $loc = $Matches[1] }
    $l = Invoke-WebRequest -Uri ($Sync.NotesBase + $Sync.NotesId + '.locale.' + $loc + '.yaml') -Headers $h -TimeoutSec 20 -UseBasicParsing -ErrorAction Stop
    $r.Yaml = "$($l.Content)"; $r.Ok = $true
} catch {
    $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { $null = $_ }
    $r.Msg = $(if ($c -eq 404) { 'introuvable' } else { $_.Exception.Message })
}
$Sync.NotesRes = $r
'@
$BgJobDone['SoftNotes'] = {
    $r = $Sync.NotesRes; $a = $Sync.NotesApp; $nm = Get-SoftShortName "$($a.Name)"
    if (-not $r -or -not $r.Ok) {
        if ($r -and $r.Msg -eq 'introuvable') { Show-Toast ('Aucune note publiée pour {0} {1}' -f $nm, $a.To) $false }
        else { Write-FileLog ('Nouveautés de {0} : {1}' -f $a.Id, $(if ($r) { $r.Msg } else { 'pas de réponse' })) 'WARN'; Show-Toast 'Nouveautés indisponibles : pas de réponse du dépôt winget' $false }
        return
    }
    $n = ConvertFrom-ManifestNote $r.Yaml
    if (-not $n.Notes -and -not $n.Url) { Show-Toast ('Aucune note publiée pour {0} {1}' -f $nm, $a.To) $false; return }
    $btns = @()
    if ($n.Url) { $btns += @{ T = 'Ouvrir la page des nouveautés'; V = 'Url'; S = 'PrimaryBtn' } }
    $btns += @{ T = 'Fermer'; V = $null; C = $true; D = -not $n.Url }
    $list = $(if ($n.Notes) { @($n.Notes -split "`n" | Select-Object -First 120) } else { @() })
    $msg = ('Nouveautés de {0} {1}' -f $nm, $a.To) + $(if ($a.From) { "`n`nVersion installée : $($a.From)" } else { '' }) + $(if (-not $n.Notes) { "`n`nL'éditeur publie ses notes sur sa page." } else { '' })
    # fenêtre ouverte après le passage du minuteur (suite de tâche de fond)
    Invoke-OutOfTick {
        param($x)
        if ((Show-Dialog $x.Msg 'Info' $x.Btns $x.List 'Source : manifeste du paquet dans le dépôt winget.') -eq 'Url') {
            try { Open-WebPage $x.Url } catch { Write-UiLog "Ouverture de la page des nouveautés : $($_.Exception.Message)" 'ERROR' }
        }
    } @{ Msg = $msg; Btns = $btns; List = $list; Url = $n.Url }
}
function Show-SoftNote($App) {
    if (-not $App -or -not $App.To -or -not (Test-WingetRepoId "$($App.Id)")) { return }
    if ($BgJobs.ContainsKey('SoftNotes')) { return }
    $u = Get-WingetManifestUrl "$($App.Id)" "$($App.To)" 'x'; if (-not $u) { return }
    $Sync.NotesBase = $u.Substring(0, $u.Length - 1); $Sync.NotesId = "$($App.Id)"; $Sync.NotesApp = $App; $Sync.NotesRes = $null
    Show-Toast ('Recherche des nouveautés de {0}...' -f (Get-SoftShortName "$($App.Name)"))
    Start-BgJob 'SoftNotes' $SoftNotesScript
}
# entrée d'historique dont on peut réinstaller la version d'avant : mise à jour réussie d'un paquet winget, versions lisibles et
# différentes (installation depuis le catalogue : pas de version d'avant)
function Test-SoftRollback($H) { [bool]($H -and $H.Ok -and "$($H.From)" -and "$($H.To)" -and "$($H.From)" -ne "$($H.To)" -and (Test-WingetRepoId "$($H.Id)") -and "$($H.From)" -notmatch '^(unknown|inconnu|<)') }
# retours de version réellement faits (version relue différente de celle d'avant) : logiciels à exclure des mises à jour
# mise à jour refusée à winget par l'éditeur (0x8A150114) : logiciels à exclure, à mettre à jour depuis le logiciel lui-même
function Get-SoftEditorDone($Soft, $Items) { @($Soft | Where-Object { $_ -and $Items["$($_.Id)"] -and "$($Items["$($_.Id)"].State)" -eq 'skip' -and "$($Items["$($_.Id)"].Phase)" -eq 'editeur' } | ForEach-Object { @{ Name = "$($_.Name)"; Id = "$($_.Id)"; Src = "$($_.Src)" } }) }
function Get-SoftRollbackDone($Soft, $Items) { @($Soft | Where-Object { $_ -and $_.Rollback -and $Items["$($_.Id)"] -and "$($Items["$($_.Id)"].State)" -eq 'ok' } | ForEach-Object { @{ Name = "$($_.Name)"; Id = "$($_.Id)"; Src = "$($_.Src)" } }) }
function Invoke-SoftRollback($H) {
    if (-not (Test-SoftRollback $H)) { return }
    $nm = Get-SoftShortName "$($H.Name)"
    $msg = "Revenir à {0} {1} ?`n`nLa version {2} est remplacée par la {1}, installée par-dessus (winget). Possible seulement si winget propose encore cette version.`n`n{0} est exclu des mises à jour pour que la {2} ne soit pas reproposée ; à réintégrer depuis Exclus quand une version corrigée sort." -f $nm, $H.From, $H.To
    if (-not (Confirm-Action $msg)) { return }
    $app = @{ Name = "$($H.Name)"; Id = "$($H.Id)"; Src = 'winget' }
    # logiciel installé par utilisateur (Discord, Slack...) : ancienne version installée sous son compte, pas dans le profil
    # de l'administrateur qui exécute l'application
    # exclusion des mises à jour posée à la fin, seulement si winget a réussi (Complete-Run, Rollback) ; avant : posée ici,
    # un retour en échec laissait le logiciel exclu
    $prm = @{ Soft = @(@{ Rollback = $true; Name = "$($H.Name)"; Id = "$($H.Id)"; Src = 'winget'; Pfn = ''; From = "$($H.To)"; To = "$($H.From)"; Ver = "$($H.From)"; Match = $false; Unknown = $false; User = ($AppUserScope.Contains("$($H.Id)") -or (Test-SoftUserScope $app)) }) }
    [void](Request-Run @{ Kind = 'Worker'; Ids = @('SoftUpgrade'); Params = $prm; Label = ('Retour de {0} à la version {1}' -f $nm, $H.From) })
    Update-SoftStatus
}
