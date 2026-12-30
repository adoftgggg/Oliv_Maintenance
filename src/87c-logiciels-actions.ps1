# Logiciels : actions (désinstallation, réinstallation, mise à jour, entrées orphelines) et chargement de l'inventaire enregistré
# Logiciel ouvert pendant sa mise à jour : certains installeurs (Discord, Slack... installeur Squirrel dans le profil)
# échouent au lieu de le fermer (« accès refusé » en déplaçant leur dossier). Bloquent ce dossier : le logiciel lui-même,
# mais aussi tout processus qui a chargé une de ses DLL (superposition Discord injectée dans les jeux, extension de
# l'Explorateur...). Repérés avant la confirmation : exécutable portant le nom du logiciel, exécutable ou DLL chargée
# dans son dossier d'installation (clé de désinstallation : InstallLocation, sinon dossier du désinstalleur).
# dossier propre à un logiciel : jamais Windows (ni dessous), jamais une racine commune (Program Files, Common Files,
# ProgramData, Utilisateurs, profil, AppData et ses sous-dossiers Local / Roaming / LocalLow / Programs) ni un de leurs parents
function Test-SoftDirSpecific([string]$Dir) {
    $d = "$Dir".Trim().TrimEnd('\'); if ($d.Length -lt 4 -or $d -notmatch '^[A-Za-z]:\\') { return $false }
    try { $d = [IO.Path]::GetFullPath($d).TrimEnd('\') } catch { return $false }
    # dossier directement à la racine d'un lecteur (D:\Jeux, D:\Outils : souvent partagé par plusieurs logiciels) : jamais
    # retenu (revue 1.20.16, X-06 : tous les programmes lancés depuis ce dossier étaient fermés de force)
    if ($d -match '^[A-Za-z]:\\[^\\]+$') { return $false }
    $win = "$env:windir".TrimEnd('\')
    if ($d -ieq $win -or $d.StartsWith($win + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $prof = "$UserProfilePath".TrimEnd('\')
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}, $env:ProgramData,
        (Split-Path $prof -Parent), $prof, "$prof\AppData", "$prof\AppData\Local", "$prof\AppData\Roaming", "$prof\AppData\LocalLow", "$prof\AppData\Local\Programs",
        "$prof\AppData\Local\Microsoft", "$prof\AppData\Roaming\Microsoft", "$prof\Documents", "$prof\Desktop", "$prof\Downloads") | Where-Object { $_ } | ForEach-Object { "$_".TrimEnd('\') }
    foreach ($r in $roots) { if ($d -ieq $r -or $r.StartsWith($d + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false } }
    # dossiers partagés par plusieurs produits : applications du Store (WindowsApps et dessous), dossier d'un éditeur dans
    # Common Files (Adobe, Microsoft Shared...) : tout programme lancé depuis là était fermé de force avant l'installeur
    foreach ($r in @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }) {
        $wa = "$r".TrimEnd('\') + '\WindowsApps'
        if ($d -ieq $wa -or $d.StartsWith($wa + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    foreach ($r in @($env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}) | Where-Object { $_ }) {
        if ([IO.Path]::GetDirectoryName($d) -ieq "$r".TrimEnd('\')) { return $false }
    }
    $true
}
# dossier situé dans le profil de l'utilisateur ciblé
function Test-SoftDirInProfile([string]$Dir) {
    $prof = "$UserProfilePath".TrimEnd('\'); if (-not $prof -or -not $Dir) { return $false }
    try { $d = [IO.Path]::GetFullPath($Dir).TrimEnd('\') } catch { return $false }
    $d.StartsWith($prof + '\', [StringComparison]::OrdinalIgnoreCase)
}
# entrées de désinstallation (3 racines) lues une seule fois pour une action sur plusieurs logiciels, gardées 15 s : avant,
# 2 à 3 parcours complets du registre par logiciel (« Installer tout (20) » : 2 à 5 s de fenêtre figée avant la confirmation)
function Get-SoftArpIndex {
    $c = $SoftUI.ArpIdx
    if ($c -and ([DateTime]::UtcNow - $c.T).TotalSeconds -lt 15) { return $c.L }
    $l = [Collections.Generic.List[object]]::new()
    foreach ($root in 'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        $k = Open-RegKey $root; if (-not $k) { continue }
        try {
            foreach ($n in $k.GetSubKeyNames()) {
                $sk = $k.OpenSubKey($n); if (-not $sk) { continue }
                try { $l.Add(@{ Root = $root; Name = "$($sk.GetValue('DisplayName'))"; Pub = "$($sk.GetValue('Publisher'))"; Loc = "$($sk.GetValue('InstallLocation'))"; Ver = "$($sk.GetValue('DisplayVersion'))"; Un = "$($sk.GetValue('UninstallString'))" }) } finally { $sk.Close() }
            }
        } finally { $k.Close() }
    }
    $SoftUI.ArpIdx = @{ T = [DateTime]::UtcNow; L = $l }
    $l
}
function Get-SoftInstallDir($App) {
    $dirs = [Collections.Generic.List[string]]::new()
    foreach ($e in (Get-SoftArpIndex)) {
        if ($e.Name -ne "$($App.Name)") { continue }
        $d = "$($e.Loc)".Trim().Trim('"')
        if (-not $d) { $us = $e.Un; if ($us -match '^\s*"([^"]+\.exe)"' -or $us -match '^\s*(\S+\.exe)') { $d = Split-Path $Matches[1] } }
        $d = [Environment]::ExpandEnvironmentVariables($d).TrimEnd('\')
        # dossiers trop généraux écartés : sinon tout programme lancé depuis ce dossier est fermé de force avant
        # l'installeur (entrée de désinstallation mal renseignée pointant sur System32 ou AppData\Local...)
        # entrée du profil (HKCU, modifiable sans élévation) : dossier retenu seulement dans le profil, sinon une
        # entrée de même nom désignait un dossier tiers (antivirus...) dont les programmes étaient fermés de force
        if ($e.Root.StartsWith('HKCU') -and -not (Test-SoftDirInProfile $d)) { continue }
        if (-not (Test-SoftDirSpecific $d) -or -not (Test-Path -LiteralPath $d)) { continue }
        # dossier qui contient celui d'un autre logiciel (InstallLocation = dossier de l'éditeur : Microsoft Office, Adobe...) :
        # écarté, sinon Word ou Acrobat ouverts étaient fermés de force pendant la mise à jour d'un autre composant
        $shared = $false
        foreach ($o in (Get-SoftArpIndex)) {
            if (-not $o.Loc -or $o.Name -eq $e.Name) { continue }
            $ol = [Environment]::ExpandEnvironmentVariables("$($o.Loc)".Trim().Trim('"')).TrimEnd('\')
            if ($ol -and ($ol -ieq $d -or $ol.StartsWith($d + '\', [StringComparison]::OrdinalIgnoreCase))) { $shared = $true; break }
        }
        if (-not $shared) { $dirs.Add($d + '\') }
    }
    @($dirs | Select-Object -Unique)
}# Programmes qui bloquent le logiciel : recherche complète (processus du même nom + fichiers du dossier ouverts, gestionnaire
# de redémarrage de Windows) faite par la tâche juste avant l'installeur (Find-SoftLocker), jamais par l'interface :
# l'énumération des processus et de leurs fichiers prend plusieurs secondes et figeait la fenêtre (« Ne répond pas »).
# Ici : nom court et dossiers d'installation (registre, quelques ms) transmis à la tâche, et programmes ouverts du même
# nom (liste des processus seule, sans ouvrir chaque processus) pour les nommer dans la confirmation.
function Get-SoftLockInfo($App) {
    @{ Base = ((Get-SoftShortName "$($App.Name)") -replace '[^\p{L}\p{N}]', ''); Dirs = @(Get-SoftInstallDir $App) }
}
function Get-SoftOpenName($Items) {
    $run = @{}
    foreach ($p in [Diagnostics.Process]::GetProcesses()) { try { $run[$p.ProcessName] = 1 } finally { $p.Dispose() } }
    $out = @{}
    # nom court seul (avant : Get-SoftLockInfo, qui parcourait aussi le registre pour des dossiers inutilisés ici)
    foreach ($a in $Items) { $b = (Get-SoftShortName "$($a.Name)") -replace '[^\p{L}\p{N}]', ''; if ($b.Length -ge 3 -and $run.ContainsKey($b)) { $out["$($a.Id)"] = "$b.exe" } }
    $out
}
# logiciel installé dans le profil de l'utilisateur (identifiant « ARP\User\... » ou entrée de désinstallation de son
# registre) : winget lancé sous son compte, sans élévation (Invoke-SoftToolAsUser)
function Test-SoftUserScope($App) {
    if ($App.Pfn) { return $false }
    if ("$(Get-SoftLocalId $App)" -match '^ARP\\User\\') { return $true }
    foreach ($e in (Get-SoftArpIndex)) { if ($e.Root.StartsWith('HKCU') -and $e.Name -eq "$($App.Name)") { return $true } }
    $false
}
function Get-SoftLocalId($App) { $(if ($App.LocalId) { "$($App.LocalId)" } elseif (-not $App.Match -and -not $App.Truncated) { "$($App.Id)" } else { '' }) }
# Désinstallation ou réinstallation (désinstallation puis installation de la dernière version) via winget, mêmes suivi,
# historique et rapport que les mises à jour ; logiciel ouvert fermé avant.
function Invoke-SoftRemove($Items, [string]$Mode) {
    $sel = @($Items | Where-Object { $_ -and (Get-SoftLocalId $_) })
    if (-not $sel.Count) { return }
    # tâche, installation constructeur ou file d'attente : refus avant la confirmation (Start-Worker refuserait ensuite)
    $re = $Mode -eq 'reinstall'; $one = $sel.Count -eq 1
    $head = $(if ($re) { $(if ($one) { 'Réinstaller {0} ?' -f (Get-SoftShortName $sel[0].Name) } else { "Réinstaller ces $($sel.Count) logiciels ?" }) } else { $(if ($one) { 'Désinstaller {0} ?' -f (Get-SoftShortName $sel[0].Name) } else { "Désinstaller ces $($sel.Count) logiciels ?" }) })
    $lines = @($sel | ForEach-Object { '{0}  ·  {1}  ·  {2}' -f $_.Name, $_.From, $_.SrcLabel })
    $foot = $(if ($re) { 'La dernière version est d''abord téléchargée : sans connexion, ou si elle n''est plus disponible, rien n''est désinstallé. Le logiciel est ensuite désinstallé puis réinstallé ; ses réglages peuvent être perdus.' } else { 'Désinstallation silencieuse quand l''éditeur la prévoit, sinon le désinstalleur du logiciel s''affiche.' })
    $open = Get-SoftOpenName $sel
    $foot += ' Les programmes qui bloquent le dossier du logiciel sont fermés juste avant (travail non enregistré perdu)' + $(if ($open.Count) { ', dont ' + (@($open.Values | Select-Object -Unique) -join ', ') + '.' } else { '.' })
    if (-not (Confirm-List $head $lines $foot $(if ($re) { 'Réinstaller' } else { 'Désinstaller' }) 'WarnBtn')) { return }
    # désinstallation : noms, éditeur et dossiers d'installation relevés avant (recherche des restes proposée à la fin)
    if (-not $re) {
        if (-not $SoftUI.RemoveHints) { $SoftUI.RemoveHints = @{} }
        foreach ($a in $sel) {
            $pub = ''; foreach ($e in (Get-SoftArpIndex)) { if ($e.Name -eq "$($a.Name)" -and $e.Pub) { $pub = $e.Pub; break } }
            $dirs = @(); try { $dirs = @(Get-SoftInstallDir $a) } catch { Write-Ignored 'Restes de logiciels (dossier d''installation)' $_ }
            $SoftUI.RemoveHints["$($a.Id)"] = @{ Name = (Get-SoftShortName "$($a.Name)"); Names = @("$($a.Name)", (Get-SoftShortName "$($a.Name)")); Pub = $pub; Dirs = $dirs }
        }
    }
    $prm = @{ Soft = @($sel | ForEach-Object { @{ Mode = $Mode; Name = "$($_.Name)"; Id = "$($_.Id)"; LocalId = (Get-SoftLocalId $_); Src = "$($_.Src)"; Pfn = "$($_.Pfn)"; From = "$($_.From)"; To = ''; Match = [bool]$_.Match; Unknown = $false; User = (Test-SoftUserScope $_); Lock = (Get-SoftLockInfo $_) } }) }
    [void](Request-Run @{ Kind = 'Worker'; Ids = @('SoftUpgrade'); Params = $prm; Label = $(if ($re) { 'Réinstallation' } else { 'Désinstallation' }) + $(if ($one) { ' de ' + (Get-SoftShortName $sel[0].Name) } else { " de $($sel.Count) logiciels" }) })
    Update-SoftStatus
}
# Désinstalleur de l'éditeur qui rend la main tout de suite et continue seul (fenêtre à part, copie de lui-même dans Temp) :
# logiciel « encore présent » à la fin de la tâche, ligne gardée et jamais retirée ensuite (avant). Surveillé ici : entrées de
# désinstallation relues toutes les 10 s pendant 15 min au plus, ligne retirée dès que le logiciel a disparu. Seuls les
# logiciels présents dans le registre au départ sont suivis (sinon « disparu » d'emblée à tort).
function Watch-SoftRemoval([object[]]$Items, [int]$Minutes = 15) {
    if (-not $SoftUI.RmWatch) { $SoftUI.RmWatch = @{} }
    $SoftUI.ArpIdx = $null; $names = @{}; foreach ($e in (Get-SoftArpIndex)) { $names[$e.Name] = 1 }
    foreach ($i in $Items) { if ($i.Name -and $names.ContainsKey($i.Name)) { $SoftUI.RmWatch[$i.Id] = @{ Name = $i.Name; Until = [DateTime]::Now.AddMinutes($Minutes) } } }
    Start-SoftWatchTimer
}
# mise à jour dont l'installeur finit après coup (état « pend ») : version relue dans les entrées de désinstallation toutes
# les 10 s pendant 15 min ; nouvelle version reportée dans la liste, mise à jour retirée. Sinon, mise à jour toujours proposée
function Watch-SoftVersion([object[]]$Items) {
    if (-not $SoftUI.RmWatch) { $SoftUI.RmWatch = @{} }
    foreach ($i in $Items) { if ($i.Name) { $SoftUI.RmWatch[$i.Id] = @{ Name = $i.Name; From = "$($i.From)"; Pfn = "$($i.Pfn)"; Ver = $true; Until = [DateTime]::Now.AddMinutes(15) } } }
    Start-SoftWatchTimer
}
function Start-SoftWatchTimer {
    if (-not $SoftUI.RmWatch.Count) { return }
    if (-not $SoftUI.RmTimer) {
        $SoftUI.RmTimer = [Windows.Threading.DispatcherTimer]::new(); $SoftUI.RmTimer.Interval = [TimeSpan]::FromSeconds(10)
        $SoftUI.RmTimer.Add_Tick({ try { Test-SoftRemovalDone } catch { $SoftUI.RmTimer.Stop(); Write-Ignored 'Suivi des désinstallations' $_ } })
    }
    $SoftUI.RmTimer.Start()
}
# logiciel rouvert, nouvelle version en place : état et bilan de la dernière installation mis à jour
function Complete-SoftWait([string]$Id) {
    $it = $(if ($Sync.SoftRun) { $Sync.SoftRun.Items[$Id] } else { $null })
    if (-not $it -or "$($it.State)" -ne 'pend') { return }
    $it.State = 'ok'; if ($SoftUI.Done -and $SoftUI.Done.Wait) { $SoftUI.Done.Wait--; $SoftUI.Done.Ok++ }
}
# liste relue : installations en attente dont la version a changé entre-temps (installeur qui finit après coup)
function Update-SoftWaitState($Apps) {
    if (-not $Sync.SoftRun) { return }
    foreach ($k in @($Sync.SoftRun.Items.Keys)) {
        $it = $Sync.SoftRun.Items[$k]; if ("$($it.State)" -ne 'pend') { continue }
        $a = @($Apps | Where-Object { $_ -and "$($_.Id)" -eq $k })[0]
        if ($a -and "$($a.From)" -and "$($a.From)" -ne "$($it.From)") { Complete-SoftWait $k; if ($SoftUI.RmWatch) { [void]$SoftUI.RmWatch.Remove($k) } }
    }
}
# version relue par winget ou Windows (application au format MSIX comme Teams, absente des entrées de désinstallation) : au plus
# une fois par minute, en arrière-plan, pour les seuls logiciels à rouvrir
$SoftVerScript = @'
$res = @{}
foreach ($q in @($Sync.SoftVerReq)) {
    try {
        if ($q.Pfn) { $v = "$(@(Get-AppxPackage -Name ("$($q.Pfn)" -split '_')[0] -ErrorAction Stop | Sort-Object Version -Descending)[0].Version)" }
        else { Import-Module Microsoft.WinGet.Client -ErrorAction Stop; $v = "$(@(Get-WinGetPackage -Id $q.Id -MatchOption Equals -ErrorAction Stop)[0].InstalledVersion)" }
        if ($v) { $res["$($q.Id)"] = $v }
    } catch { Write-Ignored 'Version d''un logiciel à rouvrir' $_ }
}
$Sync.SoftVerRes = $res
'@
$BgJobDone['SoftVer'] = { try { Test-SoftRemovalDone } catch { Write-Ignored 'Suivi des mises à jour' $_ } }
function Test-SoftRemovalDone {
    $req = @(foreach ($k in @($SoftUI.RmWatch.Keys)) { if ($SoftUI.RmWatch[$k].Ver) { @{ Id = "$k"; Pfn = "$($SoftUI.RmWatch[$k].Pfn)" } } })
    if ($req.Count -and -not $Sync.Running -and -not $Sync.WgRunning -and -not $BgJobs.ContainsKey('SoftVer') -and (-not $SoftUI.VerAt -or ([DateTime]::Now - $SoftUI.VerAt).TotalSeconds -ge 60)) {
        $SoftUI.VerAt = [DateTime]::Now; $Sync.SoftVerReq = $req; Start-BgJob 'SoftVer' $SoftVerScript
    }
    $rd = $Sync.SoftVerRes; $Sync.SoftVerRes = $null
    $SoftUI.ArpIdx = $null; $names = @{}; foreach ($e in (Get-SoftArpIndex)) { $names[$e.Name] = "$($e.Ver)" }
    $done = [Collections.Generic.List[string]]::new(); $upd = 0
    foreach ($k in @($SoftUI.RmWatch.Keys)) {
        $w = $SoftUI.RmWatch[$k]
        if ($w.Ver) {
            $v = $names[$w.Name]; if ((-not $v -or $v -eq $w.From) -and $rd -and $rd[$k]) { $v = $rd[$k] }
            if ($v -and $v -ne $w.From) {
                [void]$SoftUI.RmWatch.Remove($k); $upd++
                foreach ($a in @($Sync.WgResult.Apps | Where-Object { $_ -and "$($_.Id)" -eq $k })) { $a.From = $v; if ($a.To -and "$($a.To)" -ne 'non publiée' -and (Compare-Ver "$($a.To)" $v) -gt 0) { continue }; $a.To = $null; $a.Unknown = $false }
                Complete-SoftWait $k
                Write-UiLog ('{0} : mise à jour terminée (version {1}).' -f $w.Name, $v) 'OK'
            } elseif ([DateTime]::Now -gt $w.Until) { [void]$SoftUI.RmWatch.Remove($k) }
            continue
        }
        if (-not $names.ContainsKey($w.Name)) { $done.Add($k); [void]$SoftUI.RmWatch.Remove($k); Write-UiLog ('{0} : désinstallation terminée, retiré de la liste.' -f $w.Name) 'OK' }
        elseif ([DateTime]::Now -gt $w.Until) { [void]$SoftUI.RmWatch.Remove($k) }
    }
    if (-not $SoftUI.RmWatch.Count) { $SoftUI.RmTimer.Stop() }
    if (-not $done.Count -and -not $upd) { return }
    if ($done.Count -and $Sync.WgResult -and $Sync.WgResult.Apps) { $Sync.WgResult.Apps = @($Sync.WgResult.Apps | Where-Object { "$($_.Id)" -notin $done }) }
    foreach ($g in $done) { if ($Sync.SoftRun) { [void]$Sync.SoftRun.Items.Remove($g) }; if (-not $Sync.SoftGone) { $Sync.SoftGone = @{} }; $Sync.SoftGone[$g] = [DateTime]::Now }
    Save-SoftInventory 'Inventaire des logiciels'
    $SoftUI.CacheStamp = $null
    Update-SoftAfterChange @($done)
    if ($done.Count) { try { Request-LeftAfterRemove @($done) } catch { Write-Ignored 'Restes de logiciels' $_ } }
}
# liste des logiciels modifiée sur place (désinstallation, mise à jour, entrée retirée) : toutes les vues qui la montrent.
# Le résumé (bandeau, « Mettre à jour (N) ») ne se recalcule que si sa signature change : le Stamp de l'inventaire ne
# change pas ici, signature effacée (avant : bandeau figé sur les logiciels déjà mis à jour). Vignettes « Installé » du
# catalogue retirées (avant : logiciel désinstallé impossible à réinstaller depuis le catalogue), recherche globale à refaire,
# services et tâches à relire (désinstalleur ou installeur qui en ajoute ou en retire)
function Update-SoftAfterChange([string[]]$Gone) {
    $SoftUI.CardSig = $null
    if ($SearchUI) { $SearchUI.Dirty = $true }
    if (@($Gone).Count -and $AppsUI.Built -and $AppsUI.Installed) {
        foreach ($g in $Gone) { [void]$AppsUI.Installed.Remove("$g") }
        # identifiant local (ARP\..., MSIX\...) du logiciel retiré : badge du catalogue recalculé sur l'inventaire restant
        try { Update-AppsInstalledFromInv } catch { Write-Ignored 'Catalogue des applications' $_ }
    }
    try { Reset-SvcTskList } catch { Write-Ignored 'Services et tâches après les logiciels' $_ }
    if (@($Gone).Count) { try { Request-SystemListRefresh $false } catch { Write-Ignored 'Listes du système' $_ } }
    Update-SoftCard
    if ($SoftUI.Win) { Update-SoftView }
}# entrées orphelines : sauvegardées (.reg, dossier d'état) puis supprimées du registre ; lignes retirées de l'inventaire
function Remove-SoftOrphan($Items) {
    $sel = @($Items | Where-Object { $_.Orphan -and $_.RegKey })
    if (-not $sel.Count) { return }
    $lines = @($sel | ForEach-Object { '{0}  ·  {1}' -f $_.Name, $_.RegKey })
    if (-not (Confirm-List $(if ($sel.Count -eq 1) { 'Retirer l''entrée de {0} ?' -f (Get-SoftShortName $sel[0].Name) } else { "Retirer ces $($sel.Count) entrées ?" }) $lines 'Logiciel déjà absent du poste : seule son entrée de désinstallation est supprimée du registre, après sauvegarde (.reg) dans le dossier d''état de l''application.' 'Retirer' 'WarnBtn')) { return }
    $dir = Join-Path (Get-LogPath 'Etat') 'entrees-retirees'
    try { [void][IO.Directory]::CreateDirectory($dir) } catch { Write-Ignored 'Dossier de sauvegarde des entrées' $_ }
    $done = [Collections.Generic.List[string]]::new()
    foreach ($a in $sel) {
        $file = Join-Path $dir ('{0:yyyyMMdd-HHmmss}_{1}.reg' -f (Get-Date), (("$($a.Name)" -replace '[^\w\-]+', '_').Trim('_')))
        try {
            # HKCU = ruche du compte qui exécute l'application : c'est celle que winget (Get-WinGetPackage, processus élevé) a
            # inventoriée et où l'entrée a été jugée orpheline (87a). Avant, la suppression visait la ruche de l'utilisateur
            # ciblé : avec un administrateur différent, une clé de même nom, non orpheline, pouvait y être supprimée
            $rk = $(if ($a.RegKey -like 'HKCU\*') { 'HKU\{0}\{1}' -f $AccSelf, $a.RegKey.Substring(5) } else { $a.RegKey })
            $out = & "$env:windir\System32\reg.exe" export $rk $file /y 2>&1
            if ($LASTEXITCODE -ne 0) { throw "sauvegarde impossible : $((@($out) -join ' ').Trim())" }
            Remove-RegKey $rk
            if (Test-RegKey $rk) { throw 'clé toujours présente après suppression (droits ?)' }
            $done.Add("$($a.Id)")
            Write-UiLog ('Entrée orpheline retirée : {0} ({1}), sauvegarde {2}' -f $a.Name, $a.RegKey, $file) 'OK'
            Add-SessionEvent 'Logiciels' $a.Name 'entrée orpheline retirée' 'ok'
        } catch { Write-UiLog ('Entrée de {0} non retirée : {1}' -f $a.Name, $_.Exception.Message) 'WARN' }
    }
    if ($done.Count -and $Sync.WgResult) {
        $Sync.WgResult.Apps = @($Sync.WgResult.Apps | Where-Object { $done -notcontains "$($_.Id)" })
        Save-SoftInventory
        try { Update-SoftAfterChange @($done) } catch { Write-Ignored 'Vues des logiciels' $_ }
        $SoftUI.CacheStamp = $null; Update-SoftView
    }
}
# mise à jour demandée : question, liste, précisions et programmes ouverts qui seraient fermés (aussi pour « Tout corriger »)
function Get-SoftUpgradePlan($Items) {
    $sel = @($Items | Where-Object { $_ -and $_.To -and $_.Src })
    if (-not $sel.Count) { return }
    $one = $sel.Count -eq 1
    $head = $(if ($one) { 'Installer la mise à jour de {0} ?' -f (Get-SoftShortName $sel[0].Name) } else { "Installer ces $($sel.Count) mises à jour ?" })
    $lines = @($sel | ForEach-Object { '{0}  ·  {1} > {2}  ·  {3}' -f $_.Name, $_.From, $_.To, $_.SrcLabel })
    $foot = 'Installation silencieuse' + $(if ($one) { '' } else { ', un logiciel après l''autre' }) + '. Les logiciels ouverts peuvent être fermés par leur installeur.'
    if (@($sel | Where-Object { $_.Match }).Count) { $foot += ' Logiciel rattaché par son nom : la nouvelle version est installée par-dessus l''existante.' }
    $open = Get-SoftOpenName $sel
    $warn = $(if ($open.Count) { 'Programmes ouverts qui bloquent la mise à jour, fermés juste avant (travail non enregistré perdu) : ' + (@($open.Values | Select-Object -Unique) -join ', ') + '.' } else { '' })
    @{ Sel = $sel; Head = $head; Lines = $lines; Foot = $foot; Warn = $warn }
}
function Invoke-SoftUpgrade($Items) {
    $p = Get-SoftUpgradePlan $Items; if (-not $p) { return }
    if (-not (Confirm-List $p.Head $p.Lines ("$($p.Foot) $($p.Warn)".Trim()) 'Installer' 'ActionBtn')) { return }
    Start-SoftUpgrade $p.Sel
}
function Start-SoftUpgrade($Items) {
    $sel = @($Items); $one = $sel.Count -eq 1
    $prm = @{ Soft = @($sel | ForEach-Object { @{ Name = "$($_.Name)"; Id = "$($_.Id)"; Src = "$($_.Src)"; Pfn = "$($_.Pfn)"; From = "$($_.From)"; To = "$($_.To)"; Match = [bool]$_.Match; Unknown = [bool]$_.Unknown; User = (Test-SoftUserScope $_); Lock = (Get-SoftLockInfo $_) } }) }
    [void](Request-Run @{ Kind = 'Worker'; Ids = @('SoftUpgrade'); Params = $prm; Label = $(if ($one) { 'Mise à jour de ' + (Get-SoftShortName $sel[0].Name) } else { "Mises à jour de $($sel.Count) logiciels" }); Upd = $true })
    try { Update-SoftUpdBanner } catch { Write-Ignored 'Bandeau des mises à jour des logiciels' $_ }
    Update-SoftStatus
}
# barre de progression du pied de page cliquable pendant une tâche : fenêtre Logiciels pendant leur mise à jour,
# fenêtre de suivi pour DISM, SFC et CHKDSK, onglet Journal (avancement détaillé) pour les autres tâches
$Ui.FooterStatus.Add_MouseLeftButtonUp({
    if (-not $Sync.Running) { return }
    if (Test-SoftUpgrading) { try { Show-SoftWindow } catch { Write-UiLog "Fenêtre Logiciels : $($_.Exception.Message)" 'ERROR' } }
    elseif (Test-RepairRun) { try { Show-RepairWindow } catch { Write-UiLog "Suivi de la réparation : $($_.Exception.Message)" 'ERROR' } }
    else { Show-Page 'Log' }
})
# dernier inventaire enregistré (logiciels.json) chargé dès le démarrage : Mes applications, Mettre à jour et le catalogue
# Installer l'affichent tout de suite, la relecture se fait ensuite en arrière-plan. Le chargement était fait par la carte
# Logiciels de Maintenance, retirée : la liste était relue entièrement à chaque ouverture de l'application.
try {
    if (-not $Sync.WgResult -and (Test-Path -LiteralPath $SoftFile)) {
        $Sync.WgResult = Get-Content -LiteralPath $SoftFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $SoftUI.Shown = $Sync.WgResult.Stamp
    }
} catch { Write-Ignored 'Lecture du dernier inventaire des logiciels' $_ }
$SoftUI.Fresh = $true
