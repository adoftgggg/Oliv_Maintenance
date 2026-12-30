# Tâches d'arrière-plan (runspaces) : création, lancement avec la bibliothèque Windows Update, nettoyage des tâches terminées.
# Ouvrir un runspace (CreateDefault2 + Open) prend 100 à 300 ms sur le fil d'interface. Des runspaces de réserve sont
# ouverts à l'avance (OpenAsync, hors fil d'interface) : 3 au démarrage (collectes lancées à l'affichage de la fenêtre),
# 1 ensuite (chaque runspace ouvert occupe plusieurs Mo) ; une tâche prend une réserve déjà ouverte et ne démarre en synchrone que si aucune n'est prête.
$SpareRs = [Collections.Generic.List[object]]::new()
# erreurs non bloquantes dans les runspaces : même règle que Write-Ignored (02-journaux.ps1), fichier journal seulement
$Sync.WarnOnce = $WarnOnce
$Sync.FileLog = $TweakLog
# chemins des modules limités aux dossiers réservés aux administrateurs (00-entree.ps1), repris par chaque tâche de fond
$Sync.ModulePath = $env:PSModulePath
# dossier C:\ProgramData\Oliv_Maintenance protégé (00-entree.ps1) : condition de toute copie d'outil exécuté en administrateur
$Sync.AppDirSafe = [bool]$AppDirSafe
$IgnoreLib = @'
if ($Sync.ModulePath) { $env:PSModulePath = $Sync.ModulePath }
function Write-Ignored([string]$What, $Err) {
    $m = $(if ($Err -is [Management.Automation.ErrorRecord]) { $Err.Exception.Message } elseif ($Err -is [Exception]) { $Err.Message } elseif ($Err) { "$Err" } else { 'erreur inconnue' })
    $k = "$What|$m"
    if ($Sync.WarnOnce) { if ($Sync.WarnOnce.ContainsKey($k)) { return }; $Sync.WarnOnce[$k] = 1 }
    # incident non bloquant : fichier journal du jour seulement (jamais dans le Journal de l'application ni le bilan de la tâche)
    if ($Sync.FileLog) { try { [IO.File]::AppendAllText($Sync.FileLog, ('{0:yyyy-MM-dd HH:mm:ss} [WARN ] {1} : {2}{3}' -f (Get-Date), $What, $m, [Environment]::NewLine), [Text.Encoding]::UTF8) } catch { $null = $_ } }
}
'@
function New-BgRunspace([bool]$Async = $false) {
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault2()
    try { $iss.ExecutionPolicy = [Microsoft.PowerShell.ExecutionPolicy]::Bypass } catch {}
    $rs = [runspacefactory]::CreateRunspace($iss)
    if ($Async) { $rs.OpenAsync() } else { $rs.Open() }
    $rs
}
function Add-SpareRunspace([int]$Count) {
    while ($SpareRs.Count -lt $Count) { try { $SpareRs.Add((New-BgRunspace $true)) } catch { break } }
}
function Get-BgRunspace {
    $rs = $null
    foreach ($r in @($SpareRs)) {
        $st = "$($r.RunspaceStateInfo.State)"
        if ($st -eq 'Opened') { $rs = $r; [void]$SpareRs.Remove($r); break }
        if ($st -in 'Broken', 'Closed') { [void]$SpareRs.Remove($r); try { $r.Dispose() } catch {} }
    }
    if (-not $rs) { $rs = New-BgRunspace }
    Add-SpareRunspace 1
    $rs
}
function New-PsJob([string]$Script) {
    $rs = Get-BgRunspace
    $rs.SessionStateProxy.SetVariable('Sync', $Sync)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($IgnoreLib + "`n" + $Script)
    @{ PS = $ps; Handle = $ps.BeginInvoke() }
}
# état « en cours » remis à zéro à la fin de chaque tâche (y compris interrompue par une erreur) : nouvelle tentative possible
$BgJobDone = @{
    Ssid    = { $Sync.SsidRunning = $false; if ($Sync.SsidAgain) { $Sync.SsidAgain = $false; Start-SsidJob } }
    Diag    = { $Sync.DiagRunning = $false; if ($Sync.DiagAgain) { $Sync.DiagAgain = $false; Invoke-OutOfTick { Start-DiagCollector } } }
    Wu      = { $Sync.WuSearching = $false; if ($Sync.WuAgain) { $Sync.WuAgain = $false; $Sync.WuOnline = $false; Invoke-OutOfTick { [void](Start-WuSearch) } } }
    Clean   = { $Sync.CleanScanDone = $true }
    Oem     = { $Sync.OemRunning = $false }
    OemInst = { $Sync.OemInstalling = $false; $Sync.OemInstFinished = $true }
    OemTool = { $Sync.OemInstalling = $false; $Sync.OemToolFinished = $true }
    # lecture de Mes applications demandée pendant une lecture déjà en cours (fin d'une désinstallation d'application
    # préinstallée) : relancée à sa fin, sinon le résultat lu avant la suppression faisait réapparaître la ligne
    # recherche des mises à jour terminée : analyse des logiciels hors winget et Microsoft Store apparus depuis (catalogues,
    # installeur d'origine, lien public), une fois par logiciel, enregistrée (75b-configuration.ps1)
    Soft    = { $Sync.WgRunning = $false; if ($SoftUI.SearchAfter) { $SoftUI.SearchAfter = $false; $SoftUI.RelistAfter = $false; try { Start-SoftSearch } catch { Write-Ignored 'Recherche des logiciels demandée' $_ } } elseif ($SoftUI.RelistAfter) { $SoftUI.RelistAfter = $false; try { Start-SoftSearch -ListOnly } catch { Write-Ignored 'Actualisation de Mes applications' $_ } } elseif (-not $Sync.WgListOnly) { try { Start-SoftExtra } catch { Write-Ignored 'Analyse des logiciels hors winget' $_ } } }
    Appx    = { $Sync.AppxRunning = $false }
    Info    = { $Sync.InfoBaseDone = $true }
}
# libération d'une tâche : arrêt si demandé, fin d'invocation, runspace et instance libérés
# Tâche encore en cours à remplacer : arrêt demandé sans attendre (PowerShell.Stop attend la fin de l'appel en cours, un
# appel COM Windows Update pouvait figer l'interface plusieurs secondes) ; libérée par Close-BgJob une fois arrêtée.
$BgOrphans = [Collections.Generic.List[object]]::new()
function Remove-BgJob([string]$Key, [bool]$Stop = $false) {
    $j = $BgJobs[$Key]; if (-not $j) { return }
    $BgJobs.Remove($Key)
    if ($Stop -and "$($j.PS.InvocationStateInfo.State)" -in 'Running', 'NotStarted') {
        try { [void]$j.PS.BeginStop($null, $null) } catch {}
        $BgOrphans.Add($j)
        return
    }
    Close-PsJob $j $Key
}
# erreur bloquante du script (état Failed) et 5 premières erreurs non bloquantes écrites au fichier journal (jamais dans le
# Journal de l'application) ; avant : perdues, une tâche de fond en échec ne laissait aucune trace
function Close-PsJob($J, [string]$Key = '') {
    try { [void]$J.PS.EndInvoke($J.Handle) } catch { $null = $_ }
    try {
        $is = $J.PS.InvocationStateInfo
        if ("$($is.State)" -eq 'Failed' -and $is.Reason) { Write-FileLog ('Tâche de fond {0} : {1}' -f $Key, $is.Reason.Message) 'WARN' }
        foreach ($e in @($J.PS.Streams.Error | Select-Object -First 5)) { Write-Ignored "Tâche de fond $Key" $e }
    } catch { $null = $_ }
    try { $J.PS.Runspace.Dispose() } catch {}
    try { $J.PS.Dispose() } catch {}
}
# Tâches d'arrière-plan ponctuelles (diagnostic, recherche Windows Update...) : runspace mémorisé puis libéré par le
# minuteur dès la fin du script. Une tâche de même clé encore présente est arrêtée et libérée avant (sinon elle continuait
# sans suivi, en écrivant dans $Sync en même temps que la nouvelle).
function Start-BgJob([string]$Key, [string]$Script) {
    if ($BgJobs.ContainsKey($Key)) { Remove-BgJob $Key $true }
    Write-PerfMark 'job' $Key
    $BgJobs[$Key] = New-PsJob ($WuLib + "`n" + $Script)
}
# tâches terminées libérées et leur suite exécutée ($BgJobDone) ; arrêt à la fermeture : 91-fermeture.ps1 (BeginStop)
function Close-BgJob {
    foreach ($k in @($BgJobs.Keys)) {
        $st = "$($BgJobs[$k].PS.InvocationStateInfo.State)"
        if ($st -notin 'Completed', 'Failed', 'Stopped') { continue }
        Remove-BgJob $k; Write-PerfMark 'job-end' $k
        # suite nommée pour le message de blocage (avant : toutes regroupées sous « tâches de fond »)
        if ($BgJobDone[$k]) { $was = $Sync.UiStep; $Sync.UiStep = "fin de la tâche de fond $k"; try { & $BgJobDone[$k] } finally { $Sync.UiLast = "fin de la tâche de fond $k"; $Sync.UiStep = $was } }
    }
    foreach ($j in @($BgOrphans)) {
        if ("$($j.PS.InvocationStateInfo.State)" -in 'Completed', 'Failed', 'Stopped') { Close-PsJob $j; [void]$BgOrphans.Remove($j) }
    }
}
# Mémoire : PowerShell et .NET gardent la mémoire des objets devenus inutiles (analyse du script, XAML, résultats des
# collectes, runspaces terminés) jusqu'au prochain passage du ramasse-miettes, déclenché seulement sous pression. Libération
# complète (tas des gros objets compacté) aux moments sans interaction : 15 s après le démarrage, fin d'une exécution de
# tâches, réduction de la fenêtre.
function Invoke-MemoryTrim {
    [Runtime.GCSettings]::LargeObjectHeapCompactionMode = [Runtime.GCLargeObjectHeapCompactionMode]::CompactOnce
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
}
$BgJobs = @{}
Add-SpareRunspace 3
