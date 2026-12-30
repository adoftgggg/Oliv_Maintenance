# Tâches du worker, partie 2 : réparation (SFC, DISM, CHKDSK), réseau, dépannage
$WorkerScript += "`n" + @'
function Invoke-Task_SfcVerify   { Invoke-SfcRun '/verifyonly' }
function Invoke-Task_Sfc         { Invoke-SfcRun '/scannow' }
# code de retour de « fsutil dirty set » lu (avant : succès annoncé même en cas d'échec)
function Invoke-Task_ChkBoot {
    $rc = Invoke-Native "$env:windir\System32\fsutil.exe" @('dirty', 'set', $SysDrive)
    if ($rc -ne 0) { if (-not $Sync.Aborted) { Write-TaskLog ('CHKDSK non programmé : fsutil dirty set a échoué (code {0}).' -f $rc) 'ERROR' }; return }
    [void](Invoke-Native "$env:windir\System32\fsutil.exe" @('dirty', 'query', $SysDrive))
    Write-TaskLog 'Vérification du disque programmée au prochain redémarrage.' 'OK'
}
# événements NTFS de corruption : 55, et 98 de niveau critique, erreur ou avertissement seulement (98 de niveau
# Information « volume sain, aucune action nécessaire » écrit à chaque montage : avant, compté comme corruption)
function Get-NtfsEventXPath([long]$Ms) {
    "*[System[Provider[@Name='Ntfs' or @Name='Microsoft-Windows-Ntfs'] and (EventID=55 or EventID=98) and (Level=1 or Level=2 or Level=3) and TimeCreated[timediff(@SystemTime) <= $Ms]]]"
}
function Invoke-Task_ChkState {
    $dirty = $null
    $h = [_OlivM.VolDirty]::CreateFile("\\.\$SysDrive", 0, 3, [IntPtr]::Zero, 3, 0, [IntPtr]::Zero)
    try {
        $o = [uint32]0; $r = [uint32]0
        if (-not $h.IsInvalid -and [_OlivM.VolDirty]::DeviceIoControl($h, 0x90078, [IntPtr]::Zero, 0, [ref]$o, 4, [ref]$r, [IntPtr]::Zero)) { $dirty = [bool]($o -band 1) }
    } finally { $h.Dispose() }
    if ($null -eq $dirty) { Write-TaskLog "Bit dirty de $SysDrive : lecture impossible (FSCTL_IS_VOLUME_DIRTY)." 'WARN' }
    elseif ($dirty) { Write-TaskLog "Bit dirty de $SysDrive : positionné, CHKDSK /F s'exécutera au prochain démarrage." 'WARN' }
    else { Write-TaskLog "Bit dirty de $SysDrive : non positionné." 'OK' }
    $since = (Get-Date).AddDays(-30)
    $ms = [long]([DateTime]::Now - $since).TotalMilliseconds
    $ntfs = @(Get-WinEvent -LogName System -FilterXPath (Get-NtfsEventXPath $ms) -ErrorAction SilentlyContinue)
    if ($ntfs.Count) {
        Write-TaskLog ('Événements NTFS 55 / 98 (corruption, CHKDSK hors ligne requis) sur 30 jours : {0}, dernier le {1:dd/MM/yyyy HH:mm}.' -f $ntfs.Count, $ntfs[0].TimeCreated) 'WARN'
        Write-TaskLog ('  ' + ("$($ntfs[0].Message)" -split "`r?`n")[0])
    } else { Write-TaskLog 'Événements NTFS 55 / 98 sur 30 jours : aucun.' 'OK' }
    $last = Get-WinEvent -LogName Application -FilterXPath "*[System[Provider[@Name='Wininit' or @Name='Chkdsk'] and EventID=1001]]" -MaxEvents 1 -ErrorAction SilentlyContinue
    if ($last) { Write-TaskLog ('Dernier résultat CHKDSK : {0:dd/MM/yyyy HH:mm} ({1}, Application, ID 1001).' -f $last.TimeCreated, $last.ProviderName) }
    else { Write-TaskLog 'Dernier résultat CHKDSK : aucun dans le journal Application.' }
    if ($dirty -or $ntfs.Count) { Write-TaskLog 'Réparation recommandée : Disque > Réparer (programmé au prochain démarrage).' 'WARN' }
    else { Write-TaskLog 'Disque système sain, aucune réparation nécessaire.' 'OK' }
}
function Invoke-Task_WindowsOld {
    if (-not (Test-Path -LiteralPath "$SysDrive\Windows.old")) { Write-TaskLog 'Aucun dossier Windows.old.' 'OK'; return }
    Start-CleanMgr -Id 778 -Include @('Previous Installations')
    if ($Sync.Aborted) { return }
    if (Test-Path -LiteralPath "$SysDrive\Windows.old") { throw 'Windows.old toujours présent : redémarrer le PC, puis relancer le nettoyage' } else { Write-TaskLog 'Windows.old supprimé.' 'OK' }
}
# arrêt d'un service, 60 s au plus ; bloqué en cours d'arrêt (wuauserv après une grosse mise à jour) : son processus est
# arrêté de force s'il n'héberge que lui (jamais un svchost partagé avec d'autres services). Renvoie vrai si arrêté.
function Stop-ServiceWait([string[]]$Names) {
    $all = $true
    foreach ($n in $Names) {
        $s = Get-Service -Name $n -ErrorAction SilentlyContinue
        if (-not $s -or $s.Status -eq 'Stopped') { continue }
        try { $s.Stop() } catch {}
        try { $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(60)); Write-TaskLog "Service $n arrêté."; continue } catch { $null = $_ }
        $ok = $false
        try {
            $w = Get-CimInstance Win32_Service -Filter "Name='$n'" -ErrorAction Stop
            $sp = [int]$w.ProcessId
            if ($sp -gt 0) {
                $co = @(Get-CimInstance Win32_Service -Filter "ProcessId=$sp" -ErrorAction Stop)
                if ($co.Count -eq 1) {
                    Write-TaskLog "Service $n bloqué en cours d'arrêt depuis 60 s : processus $sp (svchost dédié) arrêté de force." 'WARN'
                    Stop-Process -Id $sp -Force -ErrorAction Stop
                    $s.Refresh(); try { $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(15)); $ok = $true } catch { $null = $_ }
                } else { Write-TaskLog ("Service $n bloqué : son processus $sp héberge aussi {0}, non arrêté de force." -f ((@($co | Where-Object { $_.Name -ne $n } | ForEach-Object { $_.Name })) -join ', ')) 'WARN' }
            }
        } catch { Write-TaskLog "Service $n : arrêt forcé impossible ($($_.Exception.Message))." 'WARN' }
        if ($ok) { Write-TaskLog "Service $n arrêté." } else { Write-TaskLog "Service $n : arrêt non confirmé." 'WARN'; $all = $false }
    }
    $all
}
# cause d'un échec de démarrage : code Win32 du service et dernier événement 7000 / 7001 / 7023 / 7024 / 7031 du journal Système
function Get-ServiceFailText([string]$Name) {
    $t = @(); $w = $null
    try { $w = Get-CimInstance Win32_Service -Filter "Name='$Name'" -ErrorAction Stop; $t += 'état {0}, code de sortie {1}{2}, démarrage {3}' -f $w.State, $w.ExitCode, $(if ($w.ServiceSpecificExitCode) { " / spécifique $($w.ServiceSpecificExitCode)" } else { '' }), $w.StartMode } catch { $null = $_ }
    # événement du service demandé (nom court ou nom affiché), parmi les 50 derniers (avant : filtre figé sur Windows Update
    # et 5 événements lus avant le filtre, cause de wuauserv attribuée à bits ou cryptsvc)
    $dn = $(if ($w -and "$($w.DisplayName)") { "$($w.DisplayName)" } else { $Name })
    $pat = '(?i)\b(' + [regex]::Escape($Name) + '|' + [regex]::Escape($dn) + ')\b'
    try {
        $e = Get-WinEvent -LogName System -FilterXPath "*[System[Provider[@Name='Service Control Manager'] and (EventID=7000 or EventID=7001 or EventID=7023 or EventID=7024 or EventID=7031) and TimeCreated[timediff(@SystemTime) <= 600000]]]" -MaxEvents 50 -ErrorAction Stop | Where-Object { "$($_.Message)" -match $pat } | Select-Object -First 1
        if ($e) { $t += ('événement {0} : {1}' -f $e.Id, (("$($e.Message)" -split "`r?`n")[0])) }
    } catch { $null = $_ }
    $t -join ' ; '
}
function Invoke-Task_WuReset {
    $ko = 0
    # Orchestrateur de mises à jour (UsoSvc) arrêté aussi : il relançait wuauserv pendant le renommage (DataStore refusé)
    if (-not (Stop-ServiceWait 'bits', 'usosvc', 'wuauserv', 'cryptsvc')) { $ko++ }
    foreach ($f in @(Get-ChildItem -LiteralPath "$env:ProgramData\Microsoft\Network\Downloader" -Filter 'qmgr*.dat' -File -Force -ErrorAction SilentlyContinue)) {
        try {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
            Write-TaskLog "Supprimé : $($f.FullName)"
        } catch { Write-TaskLog "$($f.Name) : $($_.Exception.Message)" 'WARN' }
    }
    $stamp = '{0:yyyyMMdd-HHmmss}' -f (Get-Date)
    foreach ($p in "$env:windir\SoftwareDistribution\DataStore", "$env:windir\SoftwareDistribution\Download", "$env:windir\System32\catroot2") {
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $new = '{0}.bak_{1}' -f (Split-Path $p -Leaf), $stamp
        $done = $false
        for ($k = 0; $k -lt 2 -and -not $done; $k++) {
            try { Rename-Item -LiteralPath $p -NewName $new -ErrorAction Stop; Write-TaskLog "Renommé : $p -> $new"; $done = $true }
            catch {
                # 1er refus : service relancé entre-temps par Windows, nouvel arrêt puis 2e essai
                if ($k -eq 0) { Write-TaskLog "$p verrouillé : nouvel arrêt des services et 2e essai." 'WARN'; [void](Stop-ServiceWait 'usosvc', 'wuauserv', 'cryptsvc'); Start-Sleep -Seconds 2 }
                else { Write-TaskLog "$p non renommé : $($_.Exception.Message)" 'ERROR'; $ko++ }
            }
        }
    }
    foreach ($n in 'cryptsvc', 'bits', 'wuauserv', 'usosvc') {
        try {
            # service désactivé (0x80070422) : démarrage impossible, donc réactivé avec le mode de démarrage de Windows
            if ("$((Get-CimInstance Win32_Service -Filter "Name='$n'" -ErrorAction SilentlyContinue).StartMode)" -eq 'Disabled') {
                Set-Service -Name $n -StartupType $(if ($n -in 'cryptsvc', 'usosvc') { 'Automatic' } else { 'Manual' }) -ErrorAction Stop
                Write-TaskLog "Service $n désactivé : réactivé." 'WARN'
            }
            Start-Service -Name $n -ErrorAction Stop
            Write-TaskLog "Service $n démarré."
        } catch {
            # usosvc démarre à la demande : refus sans conséquence
            if ($n -eq 'usosvc') { Write-TaskLog "Service $n : démarré à la demande par Windows." ; continue }
            $ko++; Write-TaskLog ("Service $n : $($_.Exception.Message)" + $(if ($t = Get-ServiceFailText $n) { " ($t)" } else { '' })) 'ERROR'
        }
    }
    # sauvegardes des réinitialisations précédentes supprimées seulement si celle-ci a réussi (avant : supprimées même après
    # un échec, la seule copie saine pouvait partir) ; celle de cette réinitialisation est gardée (retour arrière possible)
    if (-not $ko) {
        $freed = [double]0
        foreach ($d in "$env:windir\SoftwareDistribution", "$env:windir\System32") {
            foreach ($b in @(Get-ChildItem -LiteralPath $d -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(DataStore|Download|catroot2)\.bak_\d{8}-\d{6}$' -and -not $_.Name.EndsWith($stamp) })) {
                $sz = Get-DirSize $b.FullName; Remove-TreeSafe $b.FullName
                if (-not (Test-Path -LiteralPath $b.FullName)) { $freed += $sz; Write-TaskLog "Ancienne sauvegarde supprimée : $($b.FullName)" }
            }
        }
        if ($freed -gt 0) { Write-TaskLog ('Anciennes sauvegardes de Windows Update supprimées : {0} libérés.' -f (Format-Size $freed)) }
        Write-TaskLog 'Composants Windows Update réinitialisés. L''historique affiché dans Paramètres repart de zéro ; lancer une recherche de mises à jour.' 'OK'
    } else {
        # avant : « réinitialisés » en OK même quand wuauserv ne s'arrêtait ni ne redémarrait
        Write-TaskLog ('Réinitialisation incomplète ({0} {1} en échec, anciennes sauvegardes gardées). Redémarrer le PC, puis relancer la réparation.' -f $ko, (Get-Plural $ko 'étape' 'étapes')) 'ERROR'
    }
}
# échec d'installation qui justifie un nouveau téléchargement : codes liés aux fichiers de la mise à jour seulement
# (0x80246007 non téléchargée, 0x8024200D nouveau téléchargement nécessaire, 0x80070002 fichier introuvable). Avant :
# aussi 0x80240022 (code global « tout a échoué »), 0x8024200B (échec de l'installeur), 0x80242006 (métadonnées) et
# 0x80246008 (BITS injoignable), sans rapport avec les fichiers : plusieurs centaines de Mo téléchargés pour rien
function Test-WuRefetchCode([int64]$Code) {
    if ($Code -lt 0) { $Code += 4294967296 }
    ('{0:X8}' -f $Code) -in '80246007', '8024200D', '80070002'
}
# message du Journal après un échec d'installation et son niveau : correctif déjà en place = avertissement, pas une erreur
function Get-WuFailText([int]$Result, [int64]$Code, [bool]$Active, [string]$Build) {
    if ($Code -lt 0) { $Code += 4294967296 }
    $hex = '{0:X8}' -f $Code
    if ($Active) {
        return @{ Level = 'WARN'; Text = "   Correctif déjà en place sur ce poste (build $Build). Windows le repropose car il lui manque des composants (0x$hex) : bouton Réparer et réessayer du bandeau, ou Maintenance > Mises à jour en échec > Réparer." }
    }
    $why = @{ '80246007' = 'fichiers de la mise à jour absents ou incomplets'; '80240022' = 'Windows Update a refusé l''installation'; '800F0922' = 'partition système réservée pleine ou connexion coupée pendant l''installation'; '80073701' = 'composants Windows manquants'; '80073712' = 'magasin de composants Windows endommagé'; '800F081F' = 'fichiers sources des composants Windows introuvables'; '80070002' = 'fichiers introuvables' }[$hex]
    # suite : celle du bandeau (Get-WuRepairKind), même conseil partout
    $k = Get-WuRepairKind $Code $false @()
    $do = $(if ($k.Kind -eq 'None') { $k.Tip } else { 'Pour corriger : bouton Réparer et réessayer du bandeau, ou Maintenance > Mises à jour en échec > Réparer.' })
    @{ Level = 'ERROR'; Text = ('   Installation en échec (code {0}, 0x{1}{2}). {3}' -f $Result, $hex, $(if ($why) { " : $why" } else { '' }), $do) }
}
# échec d'une mise à jour : bilan (avec l'identifiant et le code, repris par « Réparer et réessayer ») et message sans second
# bandeau rouge. Avant : échec de téléchargement ou exception absents du bilan
function Add-WuFail($U, [string]$Kb, [int64]$Code, [bool]$Active, [string]$Text, [string]$Level = 'ERROR') {
    if ($Code -lt 0) { $Code += 4294967296 }
    if ($Level -eq 'ERROR') { [void]$Sync.WuErrOwn.Add($Text) }
    Write-TaskLog $Text $Level
    [void]$Sync.WuInstalled.Add(@{ Id = "$($U.Identity.UpdateID)"; Title = "$($U.Title)"; Kb = $Kb; Ok = $false; Active = $Active; Code = $Code })
}
function Invoke-Task_WuInstall {
    # valeurs de l'installation précédente effacées dès le début (retours anticipés compris : redémarrage demandé à tort)
    $Sync.WuReboot = $false; $Sync.WuOkCount = 0; $Sync.WuGone = $false
    $rep = "$($Sync.Params.WuRepair)"
    if ($rep) {
        if (@($Sync.TaskResults | Where-Object { $_.Err }).Count) { Write-TaskLog 'Réparation en échec : mise à jour non réessayée.' 'WARN'; return }
        if (-not @($Sync.WuSel | Where-Object { $_ }).Count -and -not $Sync.Params.WuKb) { Write-TaskLog 'Aucune mise à jour à réessayer.' 'OK'; return }
    }
    Write-TaskLog 'Mises à jour disponibles dans Windows Update (hors facultatives et préversions)...'
    # après une réparation : recherche en ligne (liste locale de Windows Update vidée ou périmée)
    $p = Get-PendingUpdate ([bool]$rep) 'Cancel'
    $s = $p.Session; $list = @($p.Updates)
    if (-not $list.Count) { $Sync.WuGone = $true; Write-TaskLog 'Aucune mise à jour disponible.' 'OK'; return }
    # sélection faite dans l'Accueil (identifiants Windows Update) : les autres restent en attente
    $want = @($Sync.WuSel | Where-Object { $_ })
    if ($want.Count -or $rep) {
        # mise à jour remplacée depuis la recherche (définitions Defender : nouvelle version toutes les quelques heures, nouvel
        # identifiant) : reprise par son KB ou par son titre sans numéro de version. Avant : « plus disponible », rien installé
        $fam = { param($t) ("$t" -replace '(?i)\(?\s*version\s*[\d.]+\s*\)?', '' -replace '\d+(\.\d+){2,}', '' -replace '\s+', ' ').Trim() }
        $old = @($Sync.WuPending.Items | Where-Object { $_ -and $want -contains "$($_.Id)" })
        $kbs = @($old | ForEach-Object { "$($_.KB)" -replace '^KB', '' } | Where-Object { $_ })
        if ($rep -and $Sync.Params.WuKb) { $kbs = @($kbs) + ("$($Sync.Params.WuKb)" -replace '^KB', '') }
        $fams = @($old | ForEach-Object { & $fam $_.Title } | Where-Object { $_ })
        $isWant = { param($u)
            if ($want -contains "$($u.Identity.UpdateID)") { return $true }
            if ($kbs.Count -and @(@($u.KBArticleIDs) | Where-Object { $kbs -contains "$_" }).Count) { return $true }
            $fams -contains (& $fam $u.Title) }
        $skip = @($list | Where-Object { -not (& $isWant $_) })
        $list = @($list | Where-Object { & $isWant $_ })
        foreach ($u in @($list | Where-Object { $want -notcontains "$($_.Identity.UpdateID)" })) { Write-TaskLog "Remplacée depuis la recherche par une version plus récente, installée à sa place : $($u.Title)" }
        foreach ($u in $skip) { Write-TaskLog "Non sélectionnée, non installée : $($u.Title)" }
        if (-not $list.Count) {
            $Sync.WuGone = $true
            if ($rep) { Write-TaskLog 'La mise à jour n''est plus proposée par Windows Update : déjà installée ou remplacée.' 'OK'; return }
            Write-TaskLog 'Les mises à jour sélectionnées ne sont plus disponibles (déjà installées ou retirées par Windows Update).' 'WARN'
            return
        }
    }
    Write-TaskLog ('{0} {1} à installer.' -f $list.Count, (Get-Plural $list.Count 'mise à jour' 'mises à jour'))
    $n = $list.Count; $i = 0; $ok = 0; $ko = 0; $reboot = $false
    foreach ($u in $list) {
        if ($Sync.Cancel) { Write-TaskLog 'Arrêt demandé : mises à jour suivantes non installées.' 'WARN'; break }
        $i++
        $kb = Get-KB $u.Title
        $Sync.Status = 'Mise à jour {0}/{1}  {2}' -f $i, $n, $(if ($kb) { $kb } else { $u.Title })
        $Sync.TaskPct = 100 * ($i - 1) / $n
        Write-TaskLog ('[{0}/{1}] {2}' -f $i, $n, $u.Title)
        try {
            if ($u.InstallationBehavior.CanRequestUserInput) {
                Add-WuFail $u $kb 0x80240020L $false '   Non installée : pose une question à l''écran, à installer depuis Paramètres > Windows Update.' 'WARN'
                $ko++
                continue
            }
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            $c = New-Object -ComObject Microsoft.Update.UpdateColl; [void]$c.Add($u)
            # téléchargement (forcé : IsForced reprend aussi une mise à jour que Windows croit déjà téléchargée ; il ne vide pas le
            # cache : Windows peut ne rien télécharger, d'où la taille mesurée dans $dlInfo.Tot, -1 = inconnue)
            $dlInfo = @{ Tot = [double]-1 }
            $dlRun = {
                param([bool]$Force)
                $d = $s.CreateUpdateDownloader(); $d.Updates = $c; if ($Force) { $d.IsForced = $true }
                $job = $null; $dlInfo.Tot = [double]-1
                try { $job = $d.BeginDownload($null, $null, $null) } catch {}
                if ($job) {
                    # taille réelle pour ce poste = TotalBytesToDownload calculé par Windows (fichiers express / différentiels)
                    $tot = [double]0; $t0 = [DateTime]::Now; $lastLog = [DateTime]::Now; $lastPc = -1
                    Write-TaskLog '   Téléchargement...'
                    while (-not $job.IsCompleted) {
                        if ($Sync.Cancel) { $job.RequestAbort() }
                        $pc = -1
                        try {
                            $pg = $job.GetProgress()
                            $tot = [double]$pg.TotalBytesToDownload
                            $done = [double]$pg.TotalBytesDownloaded
                            $pc = [int]$pg.PercentComplete
                        } catch { $done = 0 }
                        # état toujours affiché (avant : rien tant que Windows ne donnait pas la taille, impression de blocage) :
                        # Mo reçus si la taille est connue, sinon pourcentage de Windows Update, temps écoulé dans tous les cas
                        $el = [DateTime]::Now - $t0
                        $Sync.Status = 'Mise à jour {0}/{1}  {2}  -  téléchargement {3}  ·  {4}' -f $i, $n, $(if ($kb) { $kb } else { '' }), $(if ($tot -gt 0) { '{0:N1} / {1:N1} Mo ({2:N0} %)' -f ($done / 1MB), ($tot / 1MB), (100 * $done / $tot) } elseif ($pc -ge 0) { "$pc %" } else { 'en préparation' }), (Format-Elapsed $el)
                        if ($tot -gt 0) { $Sync.TaskPct = 100 * ($i - 1 + 0.5 * $done / $tot) / $n } elseif ($pc -ge 0) { $Sync.TaskPct = 100 * ($i - 1 + 0.5 * $pc / 100) / $n }
                        $cp = $(if ($tot -gt 0) { [int](100 * $done / $tot) } else { $pc })
                        if (($cp -ge 0 -and [math]::Floor($cp / 10) -ne [math]::Floor($lastPc / 10)) -or ([DateTime]::Now - $lastLog).TotalMinutes -ge 2) {
                            Write-TaskLog ('   Téléchargement : {0}{1} écoulées.' -f $(if ($cp -ge 0) { "$cp %, " } else { '' }), (Format-Elapsed $el)); $lastPc = $cp; $lastLog = [DateTime]::Now
                        }
                        Start-Sleep -Milliseconds 500
                    }
                    # téléchargement terminé avant la première mesure : dernière lecture de la progression
                    if ($tot -le 0) { try { $tot = [double]$job.GetProgress().TotalBytesToDownload } catch {} }
                    $dr = $d.EndDownload($job)
                    $dlInfo.Tot = $tot
                    if ($tot -gt 0) { Write-TaskLog ('   Taille réelle téléchargée sur ce poste : {0:N1} Mo' -f ($tot / 1MB)) }
                } else { $dr = $d.Download() }
                $dr
            }
            # installation suivie (BeginInstall) : pourcentage de la mise à jour donné par Windows Update et temps écoulé, affichés
            # dans l'état de la tâche et dans la barre (2e moitié de la part de cette mise à jour) ; Windows ne donne rien :
            # installation classique (Install), temps écoulé seul. Avant : Install() sans aucun avancement pendant de longues minutes
            $insRun = {
                param([string]$Tag)
                $ins = $s.CreateUpdateInstaller(); $ins.Updates = $c
                $job = $null; try { $job = $ins.BeginInstall($null, $null, $null) } catch { $job = $null }
                $t0 = [DateTime]::Now; $lastPct = -1; $lastLog = [DateTime]::Now
                if (-not $job) { $Sync.Status = 'Mise à jour {0}/{1}  {2}  -  installation{3}' -f $i, $n, $(if ($kb) { $kb } else { '' }), $Tag; return $ins.Install() }
                while (-not $job.IsCompleted) {
                    $pc = -1; try { $pc = [int]$job.GetProgress().CurrentUpdatePercentComplete } catch { $pc = -1 }
                    $el = [DateTime]::Now - $t0
                    $Sync.Status = 'Mise à jour {0}/{1}  {2}  -  installation{3} {4}  ·  {5}' -f $i, $n, $(if ($kb) { $kb } else { '' }), $Tag, $(if ($pc -ge 0) { "$pc %" } else { '' }), (Format-Elapsed $el)
                    if ($pc -ge 0) { $Sync.TaskPct = 100 * ($i - 0.5 + 0.5 * $pc / 100) / $n }
                    # ligne au Journal à chaque palier de 10 % et au moins toutes les 2 min : preuve que l'installation avance
                    if (($pc -ge 0 -and [math]::Floor($pc / 10) -ne [math]::Floor($lastPct / 10)) -or ([DateTime]::Now - $lastLog).TotalMinutes -ge 2) {
                        Write-TaskLog ('   Installation : {0}{1} écoulées.' -f $(if ($pc -ge 0) { "$pc %, " } else { '' }), (Format-Elapsed $el)); $lastPct = $pc; $lastLog = [DateTime]::Now
                    }
                    Start-Sleep -Milliseconds 500
                }
                $ins.EndInstall($job)
            }
            # arrêt demandé pendant le téléchargement : interruption, pas un échec. Abandonné par Windows (ResultCode 5) sans
            # arrêt demandé : échec (avant : compté comme un arrêt, mises à jour suivantes sautées sans rien dire)
            $dlStop = { [bool]$Sync.Cancel }
            # code réel de la mise à jour (GetUpdateResult) : le code global 0x80240022 dit seulement « tout a échoué »
            $codeOf = { param($R) $h = [int64]$R.HResult; try { $h2 = [int64]$R.GetUpdateResult(0).HResult; if ($h2) { $h = $h2 } } catch {}; if ($h -lt 0) { $h += 4294967296 }; $h }
            if (-not $u.IsDownloaded) {
                $dr = & $dlRun $false
                if (& $dlStop) { Write-TaskLog '   Téléchargement interrompu : mises à jour suivantes non installées.' 'WARN'; break }
                if ($dr.ResultCode -notin 2, 3) {
                    $hd = & $codeOf $dr
                    Add-WuFail $u $kb $hd $false ('   Téléchargement en échec (code {0}, 0x{1:X8}).' -f $dr.ResultCode, $hd)
                    $ko++
                    continue
                }
            } else { Write-TaskLog '   Fichiers déjà présents sur ce poste (téléchargement précédent) : installation directe.' }
            $Sync.Status = 'Mise à jour {0}/{1}  {2}  -  installation' -f $i, $n, $(if ($kb) { $kb } else { '' })
            $Sync.TaskPct = 100 * ($i - 0.5) / $n
            $ir = & $insRun ''
            $hc = & $codeOf $ir
            # échec dû aux fichiers de la mise à jour seulement (Test-WuRefetchCode) : nouveau téléchargement forcé puis 2e et
            # dernier essai. Windows n'a rien retéléchargé (fichiers qu'il croit présents) : pas de 2e essai identique, renvoi
            # vers la réinitialisation des composants (qui vide le cache des téléchargements)
            if ($ir.ResultCode -notin 2, 3 -and -not $Sync.Cancel -and (Test-WuRefetchCode $hc)) {
                Write-TaskLog ('   Installation en échec (0x{0:X8}) : fichiers locaux absents ou abîmés, nouveau téléchargement forcé...' -f $hc) 'WARN'
                $dr = & $dlRun $true
                if (& $dlStop) { Write-TaskLog '   Téléchargement interrompu : mises à jour suivantes non installées.' 'WARN'; break }
                if ($dr.ResultCode -in 2, 3 -and $dlInfo.Tot -eq 0) {
                    Write-TaskLog '   Fichiers non retéléchargés par Windows Update (déjà présents pour lui) : pas de 2e essai.' 'WARN'
                } elseif ($dr.ResultCode -in 2, 3) {
                    $Sync.Status = 'Mise à jour {0}/{1}  {2}  -  installation (2e essai)' -f $i, $n, $(if ($kb) { $kb } else { '' })
                    $ir = & $insRun ' (2e essai)'; $hc = & $codeOf $ir
                } else { Write-TaskLog ('   Nouveau téléchargement en échec (code {0}, 0x{1:X8}).' -f $dr.ResultCode, (& $codeOf $dr)) 'WARN' }
            }
            $active = $false
            if ($ir.ResultCode -in 2, 3) {
                $ok++
                Write-TaskLog '   Installée.' 'OK'
                [void]$Sync.WuInstalled.Add(@{ Id = "$($u.Identity.UpdateID)"; Title = "$($u.Title)"; Kb = $kb; Ok = $true; Active = $false; Code = [int64]0 })
            } else {
                $ko++
                $build = $(try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop; '{0}.{1}' -f $cv.CurrentBuild, $cv.UBR } catch { '' })
                $active = (Test-WuStoreCode $hc) -and (Test-WuBuildReached $u.Title $build)
                $ft = Get-WuFailText $ir.ResultCode $hc $active $build
                Add-WuFail $u $kb $hc $active $ft.Text $ft.Level
            }
            if ($ir.RebootRequired) { $reboot = $true }
        } catch { $ko++; $ex = $_.Exception; if ($ex.InnerException) { $ex = $ex.InnerException }; Add-WuFail $u $kb ([int64]$ex.HResult) $false ('   ' + $ex.Message) }
    }
    $Sync.TaskPct = 100
    $Sync.WuReboot = $reboot; $Sync.WuOkCount = $ok
    Write-TaskLog ('Mises à jour : {0} {1}, {2} {3}{4}.' -f $ok, (Get-Plural $ok 'installée' 'installées'), $ko, (Get-Plural $ko 'en échec ou ignorée' 'en échec ou ignorées'), $(if ($reboot) { ' - redémarrage requis' } else { '' })) $(if ($ko) { 'WARN' } else { 'OK' })
}
# codes de retour lus (avant : redémarrage demandé même quand rien n'avait été réinitialisé)
function Get-NetResetVerdict([int]$Dns, [int]$Winsock) {
    if ($Winsock -ne 0) { return @{ Level = 'ERROR'; Text = "Connexion non réinitialisée (netsh winsock reset, code $Winsock) : redémarrer le PC, puis réessayer." } }
    @{ Level = 'OK'; Text = $(if ($Dns -eq 0) { 'Connexion réinitialisée' } else { "Connexion réinitialisée, cache des adresses non vidé (code $Dns), il le sera au redémarrage" }) + ' : redémarrer le PC pour terminer.' }
}
function Invoke-Task_NetReset {
    $dns = Invoke-Native "$env:windir\System32\ipconfig.exe" @('/flushdns')
    $ws = Invoke-Native "$env:windir\System32\netsh.exe" @('winsock', 'reset')
    if ($Sync.Aborted) { return }
    $v = Get-NetResetVerdict $dns $ws; Write-TaskLog $v.Text $v.Level
}
# Dossier de la file d'impression (revue 1.20.16, X-07) : valeur du registre retenue seulement si c'est un dossier « PRINTERS »
# hors emplacement protégé (SafeFs.Protected) ; sinon dossier par défaut. Avant : tout fichier du dossier indiqué supprimé
# (valeur mal réglée = C:\Windows\System32 vidé de ses fichiers).
function Get-SpoolDir([string]$Value, [string]$Default) {
    $v = "$Value".Trim().TrimEnd('\')
    if (-not $v -or -not [IO.Path]::IsPathRooted($v) -or [IO.Path]::GetFileName($v) -ne 'PRINTERS') { return $Default }
    $why = $(try { [_OlivM.SafeFs]::Protected($v) } catch { 'illisible' })
    $(if ($why) { $Default } else { $v })
}
function Invoke-Task_SpoolReset {
    $def = "$env:windir\System32\spool\PRINTERS"
    $reg = "$((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Print\Printers' -ErrorAction SilentlyContinue).DefaultSpoolDirectory)"
    $dir = Get-SpoolDir $reg $def
    if ($reg -and $dir -ne $reg.TrimEnd('\')) { Write-TaskLog "Dossier de la file d'impression du registre ignoré ($reg) : $dir utilisé." 'WARN' }
    [void](Stop-ServiceWait 'Spooler')
    $n = 0
    # seuls les travaux d'impression (.SPL, .SHD, .TMP), supprimés par handle sous le dossier vérifié
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.spl', '.shd', '.tmp' })) {
        try {
            $r = [_OlivM.SafeFs]::Remove($f.FullName, $dir, $false)
            if ($r[0]) { $n++ } else { Write-TaskLog "$($f.Name) : non supprimé (fichier ouvert ou lien)." 'WARN' }
        } catch { Write-TaskLog "$($f.Name) : $($_.Exception.InnerException.Message)" 'WARN' }
    }
    Write-TaskLog ("$n $(Get-Plural $n 'fichier' 'fichiers') de file d'attente $(Get-Plural $n 'supprimé' 'supprimés') dans $dir.")
    try {
        Start-Service -Name Spooler -ErrorAction Stop
        Write-TaskLog 'Spouleur d''impression redémarré.' 'OK'
    } catch { Write-TaskLog "Spouleur : $($_.Exception.Message)" 'ERROR' }
}
# Heure du poste : service de temps démarré (désactivé = repassé en manuel), puis resynchronisation. Poste du domaine :
# hiérarchie du domaine (contrôleur de domaine), source jamais modifiée. Hors domaine : source configurée gardée ; aucune
# source réseau (horloge CMOS locale) = time.windows.com, serveur par défaut de Windows. Écart restant mesuré ensuite.
function Invoke-Task_TimeSync {
    $w32 = "$env:windir\System32\w32tm.exe"
    $svc = Get-CimInstance Win32_Service -Filter "Name='W32Time'" -ErrorAction SilentlyContinue
    if (-not $svc) { Write-TaskLog 'Service de temps Windows (W32Time) absent du poste.' 'ERROR'; return }
    if ("$($svc.StartMode)" -eq 'Disabled') { Set-Service -Name W32Time -StartupType Manual; Write-TaskLog 'Service de temps Windows réactivé (démarrage manuel).' }
    if ("$($svc.State)" -ne 'Running') {
        try { Start-Service -Name W32Time -ErrorAction Stop; Write-TaskLog 'Service de temps Windows démarré.' } catch { Write-TaskLog "Service de temps Windows : $($_.Exception.Message)" 'ERROR'; return }
    }
    $domain = [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain
    # code de retour lu : un message d'erreur de w32tm (service qui démarre à peine) n'est pas un nom de source. Source
    # toujours illisible après un 2e essai : configuration laissée telle quelle (une source réglée n'est jamais remplacée)
    $srcErr = $false
    foreach ($try in 1, 2) {
        $src = "$(& $w32 /query /source 2>&1 | Select-Object -First 1)".Trim()
        $srcErr = $LASTEXITCODE -ne 0
        if (-not $srcErr) { break }
        $src = ''
        if ($try -eq 1) { Start-Sleep -Seconds 2 }
    }
    Write-TaskLog ('Source de temps : {0}' -f $(if ($srcErr) { 'illisible (w32tm), configuration inchangée' } elseif ($src) { $src } else { 'aucune' }))
    if ($domain) { Write-TaskLog 'Poste du domaine : synchronisation sur la hiérarchie du domaine, source inchangée.' }
    elseif (-not $srcErr -and (-not $src -or $src -match '(?i)CMOS|Free-running')) {
        Write-TaskLog 'Aucune source réseau : time.windows.com configuré (serveur de temps par défaut de Windows).'
        [void](Invoke-Native $w32 @('/config', '/manualpeerlist:"time.windows.com,0x9"', '/syncfromflags:manual', '/update'))
        $src = 'time.windows.com'
    }
    $rc = Invoke-Native $w32 @('/resync', '/rediscover')
    if ($rc -ne 0 -and -not $Sync.Aborted) {
        # source pas encore jointe juste après le démarrage du service ou un changement de configuration : nouvel essai
        Start-Sleep -Seconds 3
        $rc = Invoke-Native $w32 @('/resync')
    }
    # interruption par l'utilisateur : sortie sans message (« Interrompu » est déjà au journal), pas de faux diagnostic réseau
    if ($Sync.Aborted) { return }
    if ($rc -ne 0) { Write-TaskLog 'Heure non synchronisée : source de temps injoignable (réseau, pare-feu UDP 123 ou serveur de temps).' 'ERROR'; return }
    # écart restant avec la source (1 mesure) ; source locale ou illisible : pas de mesure
    $peer = ($src -replace ',0x[0-9a-f]+$', '').Trim()
    if ($peer -and $peer -notmatch '(?i)CMOS|Free-running|VM IC') {
        $line = "$(& $w32 /stripchart "/computer:$peer" /samples:1 /dataonly 2>&1 | Select-Object -Last 1)"
        $m = [regex]::Match($line, '([+-]\d+[.,]\d+)s')
        if ($m.Success) { Write-TaskLog ('Heure synchronisée sur {0} : écart restant {1} s.' -f $peer, ($m.Groups[1].Value -replace '\.', ',')) 'OK'; return }
    }
    Write-TaskLog 'Heure synchronisée.' 'OK'
}
function Invoke-Task_GpForce {
    # gpupdate peut demander une déconnexion ou un redémarrage (O/N) : réponse « N » envoyée d'office, l'outil ne redémarre rien
    $psi = [Diagnostics.ProcessStartInfo]::new("$env:windir\System32\gpupdate.exe", '/force /wait:600')
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardInput = $true
    Write-TaskLog "> $($psi.FileName) $($psi.Arguments)" 'CMD'
    $p = [Diagnostics.Process]::Start($psi)
    $Sync.ChildPid = $p.Id; $Sync.ChildName = 'GPUPDATE'
    try {
        try { $p.StandardInput.WriteLine('N'); $p.StandardInput.WriteLine('N'); $p.StandardInput.Close() } catch {}
        Read-NativeLine $p.StandardOutput.BaseStream { param($l) $t = $l.Trim(); if ($t -and $t -notmatch '\((O/N|Y/N)\)\s*$') { Write-TaskLog $t } }
        $p.WaitForExit()
    } finally { $Sync.ChildPid = $null; $Sync.ChildName = $null }
    Write-TaskLog "Code retour : $($p.ExitCode)" $(if ($p.ExitCode -eq 0) { 'OK' } else { 'WARN' })
    # stratégies réellement appliquées : rapport XML de gpresult (étendue ordinateur, puis utilisateur de la session),
    # résumé lisible au journal. Avant : sortie texte brute de gpresult /r (accents et dates illisibles)
    $gpr = Join-Path $env:windir 'System32\gpresult.exe'
    foreach ($sc in 'computer', 'user') {
        if ($Sync.Aborted) { return }
        $xf = Join-Path $env:TEMP ('gpresult-{0}-{1}.xml' -f $sc, [guid]::NewGuid().ToString('N'))
        $a = @('/scope', $sc, '/x', $xf, '/f'); if ($sc -eq 'user' -and $Sync.UserName) { $a = @('/user', "$($Sync.UserName)") + $a }
        $who = $(if ($sc -eq 'computer') { "Ordinateur $env:COMPUTERNAME" } else { "Utilisateur $($Sync.UserName)" })
        try {
            $psi = [Diagnostics.ProcessStartInfo]::new($gpr, (($a | ForEach-Object { if ("$_" -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '))
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $p2 = [Diagnostics.Process]::Start($psi); [void]$p2.StandardOutput.ReadToEnd(); [void]$p2.StandardError.ReadToEnd(); $p2.WaitForExit()
            if (-not [IO.File]::Exists($xf)) { Write-TaskLog "$who : bilan gpresult indisponible (code $($p2.ExitCode))." 'WARN'; continue }
            $x = [xml][IO.File]::ReadAllText($xf)
            $res = $x.SelectSingleNode($(if ($sc -eq 'computer') { "//*[local-name()='ComputerResults']" } else { "//*[local-name()='UserResults']" }))
            if (-not $res) { Write-TaskLog "$who : aucune donnée de stratégie." 'WARN'; continue }
            $v = { param($n, $q) $o = $n.SelectSingleNode("*[local-name()='$q']"); if ($o) { "$($o.InnerText)".Trim() } else { '' } }
            Write-TaskLog "--- $who" 'STEP'
            $sl = & $v $res 'SlowLink'
            $gpos = @($res.SelectNodes("*[local-name()='GPO']"))
            $ok = [Collections.Generic.List[string]]::new(); $ko = [Collections.Generic.List[string]]::new()
            foreach ($g in $gpos) {
                $nm = & $v $g 'Name'
                $why = $(if ((& $v $g 'Enabled') -eq 'false') { 'désactivée' } elseif ((& $v $g 'IsValid') -eq 'false') { 'non valide' } elseif ((& $v $g 'AccessDenied') -eq 'true') { 'refusée (filtrage de sécurité)' } elseif ((& $v $g 'FilterAllowed') -eq 'false') { 'refusée (filtre WMI {0})' -f (& $v $g 'FilterName') } else { '' })
                $lk = $g.SelectSingleNode("*[local-name()='Link']")
                if (-not $why -and $lk -and (& $v $lk 'Enabled') -eq 'false') { $why = 'lien désactivé' }
                $empty = -not $g.SelectSingleNode("*[local-name()='ExtensionName']")
                if ($why) { $ko.Add("$nm : $why") } elseif ($empty) { $ko.Add("$nm : vide (aucun paramètre)") } else { $ok.Add($nm) }
            }
            Write-TaskLog ('GPO appliquées ({0}) : {1}' -f $ok.Count, $(if ($ok.Count) { $ok -join '  ·  ' } else { 'aucune' })) $(if ($ok.Count) { 'OK' } else { 'WARN' })
            foreach ($k in $ko) { Write-TaskLog "Non appliquée : $k" 'INFO' }
            if ($sl -eq 'true') { Write-TaskLog 'Liaison lente détectée : certaines extensions ne sont pas appliquées.' 'WARN' }
            foreach ($es in @($res.SelectNodes("*[local-name()='ExtensionStatus']"))) {
                $er = & $v $es 'Error'
                if ($er -and $er -ne '0') { Write-TaskLog ('Extension {0} : erreur {1}.' -f (& $v $es 'Name'), $er) 'WARN' }
            }
            $grp = @($res.SelectNodes("*[local-name()='SecurityGroup']/*[local-name()='Name']") | ForEach-Object { ("$($_.InnerText)" -split '\\')[-1] } | Where-Object { $_ } | Select-Object -Unique)
            if ($grp.Count) { Write-TaskLog ('Groupes ({0}) : {1}' -f $grp.Count, ($grp -join ', ')) }
        } catch { Write-TaskLog "$who : bilan gpresult illisible ($($_.Exception.Message))." 'WARN' }
        finally { try { [IO.File]::Delete($xf) } catch { $null = $_ } }
    }
}
function Invoke-Task_NetCheck {
    $fail = @(); $warn = @()
    # 2.0 b18 : état de chaque étape pour la chaîne affichée dans la carte (ok, warn, fail ; absent = pas testé)
    $st = [ordered]@{ Carte = $null; Passerelle = $null; DNS = $null; Internet = $null }; $Sync.NetSteps = $st
    $cfg = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway -and "$($_.NetAdapter.Status)" -eq 'Up' })
    if (-not $cfg) {
        $st.Carte = 'fail'
        Write-TaskLog 'Carte réseau : aucune carte connectée avec une passerelle IPv4.' 'ERROR'
        Write-TaskLog 'Résultat : échec dès la connexion locale (câble, Wi-Fi, DHCP).' 'ERROR'
        return
    }
    foreach ($c in $cfg) {
        $ip = @($c.IPv4Address)[0]
        Write-TaskLog ('Carte {0} : {1}/{2}  ·  passerelle {3}  ·  DNS {4}' -f $c.InterfaceAlias, $ip.IPAddress, $ip.PrefixLength, $c.IPv4DefaultGateway[0].NextHop, ((@($c.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ' / ')))
        if ("$($ip.IPAddress)" -like '169.254.*') { $fail += 'adresse APIPA (DHCP injoignable)' }
    }
    $st.Carte = $(if ($fail.Count) { 'fail' } else { 'ok' })
    $c = $cfg[0]; $gw = $c.IPv4DefaultGateway[0].NextHop
    if (Test-Connection -ComputerName $gw -Count 2 -Quiet -ErrorAction SilentlyContinue) { Write-TaskLog "Passerelle $gw : répond au ping." 'OK'; $st.Passerelle = 'ok' }
    else {
        Write-TaskLog "Passerelle $gw : pas de réponse au ping (ICMP parfois filtré, à confirmer par les tests suivants)." 'WARN'
        $warn += 'passerelle'; $st.Passerelle = 'warn'
    }
    $dns = @($c.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })
    $dnsOk = 0
    foreach ($d in $dns) {
        try {
            $r = Resolve-DnsName -Name 'www.microsoft.com' -Server $d -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.Type -eq 'A' } | Select-Object -First 1
            Write-TaskLog "DNS $d : résolution externe OK (www.microsoft.com -> $($r.IPAddress))." 'OK'
            $dnsOk++
        }
        catch { Write-TaskLog "DNS $d : échec de résolution ($($_.Exception.Message))." 'ERROR' }
    }
    if ($dns.Count -and -not $dnsOk) { $fail += 'résolution DNS'; $st.DNS = 'fail' } elseif ($dnsOk -lt $dns.Count) { $warn += 'un serveur DNS'; $st.DNS = 'warn' } else { $st.DNS = 'ok' }
    $cs = Get-CimInstance Win32_ComputerSystem -Property PartOfDomain, Domain -ErrorAction SilentlyContinue
    if ($cs.PartOfDomain) {
        try {
            $srv = @(Resolve-DnsName -Name "_ldap._tcp.dc._msdcs.$($cs.Domain)" -Type SRV -DnsOnly -ErrorAction Stop | Where-Object { $_.Type -eq 'SRV' })
            Write-TaskLog ('Domaine {0} : {1} {3} ({2}).' -f $cs.Domain, $srv.Count, (($srv | Select-Object -First 3 | ForEach-Object { $_.NameTarget }) -join ', '), (Get-Plural $srv.Count 'contrôleur annoncé' 'contrôleurs annoncés')) 'OK'
            $dc = "$(@($srv)[0].NameTarget)"
            $t = [Net.Sockets.TcpClient]::new(); $ok = $false
            try { $ok = $t.ConnectAsync($dc, 389).Wait(3000) -and $t.Connected } catch {} finally { $t.Dispose() }
            if ($ok) { Write-TaskLog "Contrôleur $dc : port LDAP 389 joignable." 'OK' } else {
                Write-TaskLog "Contrôleur $dc : port LDAP 389 injoignable." 'ERROR'
                $fail += 'contrôleur de domaine'
            }
        } catch {
            Write-TaskLog "Domaine $($cs.Domain) : enregistrements SRV des contrôleurs introuvables ($($_.Exception.Message))." 'ERROR'
            $fail += 'domaine'
        }
    } else { Write-TaskLog 'Domaine : poste hors domaine, test ignoré.' }
    $t = [Net.Sockets.TcpClient]::new(); $ok = $false
    try { $ok = $t.ConnectAsync('www.microsoft.com', 443).Wait(4000) -and $t.Connected } catch {} finally { $t.Dispose() }
    if ($ok) { Write-TaskLog 'Internet : connexion HTTPS (www.microsoft.com:443) OK.' 'OK'; $st.Internet = 'ok' } else {
        Write-TaskLog 'Internet : connexion HTTPS (www.microsoft.com:443) impossible.' 'ERROR'
        $fail += 'accès Internet HTTPS'; $st.Internet = 'fail'
    }
    try {
        $w = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 6 -ErrorAction Stop
        if ("$($w.Content)".Trim() -eq 'Microsoft Connect Test') { Write-TaskLog 'Test de connectivité Windows (msftconnecttest.com) : OK.' 'OK' }
        else {
            Write-TaskLog 'Test de connectivité Windows : réponse inattendue (portail captif ou proxy filtrant).' 'WARN'
            $warn += 'portail captif ou proxy'; if ($st.Internet -eq 'ok') { $st.Internet = 'warn' }
        }
    } catch { Write-TaskLog "Test de connectivité Windows : échec ($($_.Exception.Message))." 'ERROR'; $fail += 'accès HTTP' }
    # variable intermédiaire : Invoke-Capture renvoie , $tableau (un seul élément dans un pipeline)
    $raw = Invoke-Capture "$env:windir\System32\netsh.exe" 'winhttp show proxy'
    $px = @($raw | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
    if ($px) { Write-TaskLog ('Proxy WinHTTP : ' + ($px[-1])) }
    if ($fail.Count) { Write-TaskLog ('Résultat : échec - ' + ($fail -join ', ') + '.') 'ERROR' }
    elseif ($warn.Count) { Write-TaskLog ('Résultat : réseau fonctionnel, à surveiller - ' + ($warn -join ', ') + '.') 'WARN' }
    else { Write-TaskLog 'Résultat : réseau local, DNS et Internet fonctionnels.' 'OK' }
}
# Connexion aux applications Microsoft 365 bloquée (boucle d'authentification, « Une erreur s'est produite », compte
# introuvable, licence non reconnue) : caches de jetons et de comptes de l'utilisateur de la session supprimés, recréés à la
# prochaine connexion. Applications Office, Teams et gestionnaire de comptes Windows (AAD Broker) fermés avant.
function Invoke-Task_AadReset {
    $root = "$($Sync.UserProfile)"
    if (-not $root -or -not [IO.Directory]::Exists($root)) { Write-TaskLog "Profil de l'utilisateur introuvable ($root)." 'ERROR'; return }
    $names = 'Microsoft.AAD.BrokerPlugin', 'OUTLOOK', 'olk', 'WINWORD', 'EXCEL', 'POWERPNT', 'ONENOTE', 'MSACCESS', 'MSPUB', 'VISIO', 'WINPROJ', 'lync', 'ms-teams', 'Teams'
    $procs = @(Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $Sync.UserSession })
    if ($procs.Count) {
        $list = (@($procs | ForEach-Object { $_.ProcessName }) | Select-Object -Unique) -join ', '
        foreach ($p in $procs) { try { [void]$p.CloseMainWindow() } catch { Write-Ignored 'Fermeture des applications Office' $_ } }
        $t0 = [DateTime]::Now
        while (([DateTime]::Now - $t0).TotalSeconds -lt 8 -and @($procs | Where-Object { -not $_.HasExited }).Count) { Start-Sleep -Milliseconds 300; foreach ($p in $procs) { $p.Refresh() } }
        foreach ($p in @($procs | Where-Object { -not $_.HasExited })) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { Write-Ignored 'Fermeture forcée des applications Office' $_ } }
        Start-Sleep -Milliseconds 800
        Write-TaskLog "Fermés avant le nettoyage : $list."
    }
    $loc = Join-Path $root 'AppData\Local'
    $targets = @(
        (Join-Path $loc 'Packages\Microsoft.AAD.BrokerPlugin_cw5n1h2txyewy'),
        (Join-Path $loc 'Microsoft\Identity'),
        (Join-Path $loc 'Microsoft\IdentityCache'),
        (Join-Path $loc 'Microsoft\OneAuth'))
    $ok = 0; $ko = 0
    foreach ($t in $targets) {
        if (-not [IO.Directory]::Exists($t)) { Write-TaskLog "$t : absent, rien à supprimer." 'OK'; $ok++; continue }
        try {
            $r = [_OlivM.SafeFs]::Remove($t, [IO.Path]::GetDirectoryName($t), $false)
            if ([IO.Directory]::Exists($t)) { $ko++; Write-TaskLog ('{0} : {1} {3}, {2} {4} par un programme.' -f $t, $r[0], $r[1], (Get-Plural $r[0] 'élément supprimé' 'éléments supprimés'), (Get-Plural $r[1] 'encore ouvert' 'encore ouverts')) 'WARN' }
            else { $ok++; Write-TaskLog ('{0} : supprimé ({1} {2}).' -f $t, $r[0], (Get-Plural $r[0] 'élément' 'éléments')) 'OK' }
        } catch { $ko++; Write-TaskLog "$t : $($_.Exception.Message)" 'ERROR' }
    }
    if ($ko) { Write-TaskLog 'Caches de connexion Microsoft 365 en partie supprimés : fermer la session Windows de l''utilisateur puis relancer.' 'WARN' }
    else { Write-TaskLog 'Caches de connexion Microsoft 365 supprimés : ouvrir Outlook ou Teams et se reconnecter au compte professionnel.' 'OK' }
}
function Invoke-Task_StoreReset {
    $pkg = Join-Path $Sync.UserProfile 'AppData\Local\Packages\Microsoft.WindowsStore_8wekyb3d8bbwe'
    if (-not (Test-Path -LiteralPath $pkg)) { Write-TaskLog "Microsoft Store absent du profil ciblé ($pkg)." 'WARN'; return }
    $procs = @(Get-Process -Name 'WinStore.App' -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $Sync.UserSession })
    if ($procs) { $procs | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1; Write-TaskLog 'Microsoft Store fermé.' }
    $freed = Clear-Folder (Join-Path $pkg 'LocalCache')
    Write-TaskLog ('Cache du Microsoft Store vidé ({0}) : {1}\LocalCache.' -f (Format-Size $freed 'déjà vide'), $pkg) 'OK'
}
function Invoke-Task_GpuReset {
    if ([Environment]::OSVersion.Version.Build -lt 19041) {
        Write-TaskLog 'pnputil /restart-device nécessite Windows 10 2004 (build 19041) ou plus récent.' 'ERROR'
        return
    }
    $devs = @(Get-PnpDevice -Class Display -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'PCI\*' })
    if (-not $devs) { Write-TaskLog 'Aucune carte graphique PCI détectée (machine virtuelle ou affichage de base).' 'WARN'; return }
    foreach ($d in $devs) {
        Write-TaskLog ('{0} - état {1} - {2}' -f $d.FriendlyName, $d.Status, $d.InstanceId)
        $rc = Invoke-Native "$env:windir\System32\pnputil.exe" @('/restart-device', ('"{0}"' -f $d.InstanceId))
        if ($rc -eq 3010) { Write-TaskLog "$($d.FriendlyName) : redémarrage du poste nécessaire pour terminer." 'WARN' }
        elseif ($rc -eq 0) { Write-TaskLog "$($d.FriendlyName) : pilote redémarré." 'OK' }
    }
}
function Invoke-Task_Optimize {
    try {
        $n  = (Get-Partition -DriveLetter $SysLetter | Get-Disk).Number
        $pd = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq "$n" }
        Write-TaskLog "Disque $n - type de support : $(V $pd.MediaType)"
    } catch {}
    # erreurs d'Optimize-Volume (non bloquantes par défaut) lues : avant, « Optimisation terminée » en OK dans tous les cas
    try {
        Optimize-Volume -DriveLetter $SysLetter -Verbose -ErrorAction Stop 4>&1 | ForEach-Object { Write-TaskLog "$_" 'OUT' }
        Write-TaskLog 'Optimisation terminée.' 'OK'
    } catch { Write-TaskLog "Optimisation impossible : $($_.Exception.Message)" 'ERROR' }
}
'@
