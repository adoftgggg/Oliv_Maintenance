$RepairButtons = 'SmartBtn', 'BatteryBtn', 'OptimizeBtn', 'PersoRestore', 'WuResetBtn', 'NetResetBtn', 'SpoolResetBtn', 'TimeSyncBtn', 'StoreResetBtn', 'GpuResetBtn', 'NetCheckBtn', 'GpForceBtn', 'AadResetBtn'
function Set-Busy([bool]$Busy) {
    $Ui.StopBtn.IsEnabled = $Busy
    # pendant une tâche : dépannage, rapports, réparation et nettoyage restent utilisables, mis en file d'attente (avant :
    # boutons et cases grisés, rien ne pouvait être programmé)
    $Ui.CleanRescan.IsEnabled = -not $Busy
    Update-RepairButton
    # installation Windows Update possible pendant une tâche : mise en file d'attente (96-file-attente.ps1)
    Update-WuInstallButton
    # mises à jour constructeur : ni recherche ni installation pendant une tâche (même règle que Windows Update)
    if ($InfoUI.OemBtn -and -not $Sync.OemRunning -and -not $Sync.OemInstalling) { $InfoUI.OemBtn.IsEnabled = -not $Busy }
    Update-OemInstallButton
    Update-ApplyButton
}

# -Queued : lancement par la file d'attente (Start-RunItem). Lancement direct (boutons de dépannage, réparation, rapports,
# désinstallation, installation d'applications) refusé avec un message pendant une installation constructeur ou si des
# actions attendent dans la file (avant : lancé en même temps que les pilotes constructeur, ou devant la file)
function Start-Worker([string[]]$Ids, [switch]$Queued) {
    if ($Sync.Running) { return $false }
    if (-not $Queued) {
        if (-not (Test-DirectRunAllowed)) { $Sync.RepairRun = $null; return $false }
        $RunCur.Sig = $null
    }
    $Sync.Selected = $Ids
    # « Redémarrer à la fin si nécessaire » proposé seulement si une des tâches peut réellement demander un redémarrage :
    # réinitialisation réseau, ou mise à jour Windows dont Windows Update annonce un redémarrage (RebootBehavior 1 ou 2)
    $Sync.RebootPossible = ($Ids -contains 'NetReset') -or ($Ids -contains 'WuInstall' -and @(@($Sync.WuPending.Items) | Where-Object { $_ -and (-not $Sync.WuSel -or @($Sync.WuSel) -contains $_.Id) -and ($null -eq $_.Rb -or [int]$_.Rb -ne 0) }).Count -gt 0)
    if (-not $Sync.RebootPossible -and $Sync.AutoReboot) { $Sync.AutoReboot = $false; $Ui.AutoReboot.IsChecked = $false }
    $Sync.Cancel   = $false
    if (-not $Sync.WuSearching) { $Sync.WuCancel = $false }
    $Sync.Aborted  = $false
    $Sync.ChildPid = $null; $Sync.ChildKind = $null
    $Sync.TaskPct  = -1; $Sync.TaskIdx = 0; $Sync.TaskCount = $Ids.Count; $Sync.TaskStart = [DateTime]::Now
    $Sync.RunStart = [DateTime]::Now
    $Sync.TaskResults = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new())
    $Sync.WuErrOwn.Clear()
    $Sync.WuInstalled = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new())
    $Sync.SpaceGain = $null
    # nouveau nettoyage : bilan du précédent retiré (recréé par le worker au début du nettoyage)
    if ($Ids -contains 'Clean') { $Sync.CleanRun = $null }
    $Sync.Done     = $false
    $Sync.Status   = 'Démarrage...'
    $cat = switch -Regex ($Ids[0]) {
        '^(Dism|Sfc|Chk)' { 'Reparation' } '^(Clean|WindowsOld)$' { 'Nettoyage' } '^(Smart|Optimize|Battery)$' { 'Disques' }
        '^AppxRemove$' { 'Applications' } '^RestorePoint$' { 'Restauration' } '^WuInstall$' { 'AccueilWu' } '^(SoftUpgrade|AppInstall)$' { 'Logiciels' } default { 'Depannage' }
    }
    $suffix = $(switch ($cat) { 'Depannage' { $Ids[0].ToLower() } 'AccueilWu' { 'mises-a-jour-windows' } 'Restauration' { 'point-de-restauration' } 'Disques' { 'disques' } default { $cat.ToLower() } })
    $Sync.LogRoot  = $LogDir
    $Sync.UserProfile = $UserProfilePath; $Sync.UserSession = $UserSession
    $Sync.UserName = $(if ($HkuSidOk) { $UserName } else { [Security.Principal.WindowsIdentity]::GetCurrent().Name })
    $Sync.LogFile  = Join-Path (Get-LogPath $cat) ('{0}_{1:yyyyMMdd-HHmmss}_{2}.log' -f $env:COMPUTERNAME, (Get-Date), $suffix)
    $Sync.DisksDir = Get-LogPath 'Disques'
    $Sync.Running  = $true
    $Sync.FooterKeep = $true
    # journal de la session conservé d'une exécution à l'autre : ligne vide de séparation avant la nouvelle exécution
    if ($LogView.Lines.Count) { Add-LogLine "`n" }
    Set-Busy $true
    # détection des navigateurs de tous les profils (jusqu'à près d'une seconde) faite seulement pour le nettoyage, seule
    # tâche qui s'en sert (avant : refaite au début de chaque tâche du worker)
    $pre = $(if ($Ids -contains 'Clean') { '' } else { '$CleanSkipBrowsers = $true' + "`n" })
    $j = New-PsJob ($pre + $CleanLib + "`n" + $WuLib + "`n" + $WorkerScript)
    $Sync.PS = $j.PS; $Sync.Handle = $j.Handle
    $true
}

function Set-RunInfoLog([string]$Prefix, [string]$Path, $Target = $Ui.StatusText) {
    $Target.Inlines.Clear()
    $Target.Inlines.Add([Windows.Documents.Run]::new($Prefix))
    $h = [Windows.Documents.Hyperlink]::new([Windows.Documents.Run]::new($Path))
    $h.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'AccentBrush')
    $h.ToolTip = "Ouvrir $Path"; $h.Cursor = [Windows.Input.Cursors]::Hand; $h.Tag = $Path
    $h.Add_Click({
        param($s, $e)
        if (Test-Path -LiteralPath $s.Tag) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $s.Tag) }
        else { Write-FileLog "Journal introuvable : $($s.Tag)" 'WARN'; Show-Toast ('Journal introuvable (supprimé ou déplacé) : {0}' -f $s.Tag) $false }
    })
    $Target.Inlines.Add($h)
}
function Confirm-Action([string]$Message) {
    (Show-Dialog $Message 'Warn' @(@{ T = 'Non'; V = $false; C = $true }, @{ T = 'Oui'; V = $true; S = 'PrimaryBtn'; D = $true })) -eq $true
}

function Complete-Run {
    $Sync.Running = $false
    [void]$Window.Dispatcher.BeginInvoke([Action]{
        try { Invoke-MemoryTrim } catch { Write-Ignored 'Libération de la mémoire' $_ }
    }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
    $Ui.ProgressBar.IsIndeterminate = $false
    if (-not $Sync.Aborted -and -not $Sync.Cancel) { $Ui.ProgressBar.Value = Get-ChainPct 100 }
    try { [void]$Sync.PS.EndInvoke($Sync.Handle) } catch {}
    try { $Sync.PS.Runspace.Dispose(); $Sync.PS.Dispose() } catch {}
    Set-Busy $false
    Set-RunInfoLog "$($Sync.Status) - journal : " $Sync.LogFile $Ui.StatusText
    # suite prévue dans la file d'attente : pas de « Terminé » tant que tout n'est pas fini, journal gardé pour la fin de
    # chaîne (Watch-Oem, Complete-RunChain : vidé quand la file est finie). Arrêt demandé : file vidée plus bas.
    if ($RunQueue.Count -and -not $Sync.Cancel) {
        $lbl = "$($Sync.Labels[@($Sync.Selected)[0]])"
        $Script:ChainLogs += @(@{ Label = $(if ($lbl) { $lbl } else { 'Tâche' }); Path = $Sync.LogFile })
        $Ui.StatusText.Text = '{0} : fait  ·  suite : {1}...' -f $(if (@($Sync.Selected) -contains 'WuInstall') { 'Mises à jour Windows' } else { 'Tâche' }), $RunQueue[0].Label
        $Ui.ProgressBar.IsIndeterminate = $true
    }
    try { Add-RunToSession } catch { Write-FileLog "Rapport d'intervention : $($_.Exception.Message)" 'WARN' }
    $dur = [DateTime]::Now - $Sync.RunStart
    $nErr = @($Sync.TaskResults | Where-Object { $_.Err }).Count
    $title = $(if ($Sync.Aborted -or $Sync.Cancel) { 'Tâche interrompue' } elseif ($nErr) { 'Tâche terminée avec des erreurs' } else { 'Tâche terminée' })
    $kind = $(if ($nErr) { 'Error' } elseif ($Sync.Aborted) { 'Warning' } else { 'Info' })
    $names = @($Sync.Selected | ForEach-Object { $Sync.Labels[$_] }) -join ', '
    Send-AppNotification $title ('{0}  ·  durée {1:hh\:mm\:ss}' -f $names, $dur) $kind $dur
    # applications préinstallées retirées : inventaire de Mes applications actualisé (lignes disparues)
    # lecture déjà en cours (commencée avant la suppression) : nouvelle lecture à sa fin (BgJobDone Soft)
    # logiciel installé ou réinstallé (désinstallé plus tôt dans la session) : plus écarté des lectures de la liste
    if (($Sync.Selected -contains 'AppInstall' -or $Sync.Selected -contains 'SoftUpgrade') -and $Sync.SoftGone -and $Sync.SoftRun) {
        foreach ($k in @($Sync.SoftRun.Items.Keys)) { $it = $Sync.SoftRun.Items[$k]; if ("$($it.State)" -in 'ok', 'pend' -and -not $it.Removed) { [void]$Sync.SoftGone.Remove("$k") } }
    }
    # 2.0 b30 : installation depuis le catalogue comprise (avant : logiciel installé absent de Mes applications pendant
    # 10 min, la liste venant d'être lue à l'ouverture de l'onglet)
    if ($Sync.Selected -contains 'AppxRemove' -or $Sync.Selected -contains 'AppInstall') {
        if ($Sync.WgRunning -or $BgJobs.ContainsKey('Soft')) { $SoftUI.RelistAfter = $true }
        else { try { Start-SoftSearch -ListOnly } catch { Write-Ignored 'Actualisation de Mes applications' $_ } }
    }
    if ($Sync.Selected -contains 'CfgBackup') { try { Complete-CfgBackup } catch { Write-Ignored 'Sauvegarde de la configuration' $_ } }
    if ($Sync.Selected -contains 'AppInstall') { try { Complete-AppsInstall } catch { Write-Ignored 'Onglet Applications' $_ } }
    if ($Sync.Selected -contains 'SoftUpgrade') {
        try { Update-SoftRunRow } catch { Write-Ignored 'Fenêtre Logiciels' $_ }
        # pas de nouvelle recherche automatique : bilan affiché dans la fenêtre Logiciels, nouvelle recherche au choix
        # (bouton Rechercher, libellé « Nouvelle recherche » tant que le bilan est affiché)
        $its = @($Sync.SoftRun.Items.Values)
        # bilan « mises à jour installées » : seulement s'il y avait des mises à jour (pas pour une désinstallation seule)
        $SoftUI.Done = $null
        if (@($Sync.Params.Soft | Where-Object { $_ -and -not $_.Mode }).Count) { $SoftUI.Done = @{ Ok = @($its | Where-Object { $_.State -eq 'ok' }).Count; Wait = @($its | Where-Object { $_.State -eq 'pend' }).Count; Fail = @($its | Where-Object { $_.State -eq 'fail' }).Count; Skip = @($its | Where-Object { $_.State -in 'skip', 'wait' }).Count } }
        # logiciels désinstallés (absents de l'inventaire après coup) : retirés tout de suite de la liste et de l'inventaire enregistré
        $gone = @($its | Where-Object { $_.Removed } | ForEach-Object { "$($_.Id)" })
        # retour à une version précédente réussi : logiciel exclu des mises à jour (la version refusée n'est pas reproposée)
        foreach ($a in @(Get-SoftRollbackDone $Sync.Params.Soft $Sync.SoftRun.Items)) { try { if (-not $SoftExcl[(Get-SoftKey $a)]) { Set-SoftExcluded @($a) $true } } catch { Write-Ignored 'Exclusion après un retour de version' $_ } }
        if ($gone.Count -and $Sync.WgResult -and $Sync.WgResult.Apps) {
            $Sync.WgResult.Apps = @($Sync.WgResult.Apps | Where-Object { "$($_.Id)" -notin $gone })
            foreach ($g in $gone) { [void]$Sync.SoftRun.Items.Remove($g); if (-not $Sync.SoftGone) { $Sync.SoftGone = @{} }; $Sync.SoftGone[$g] = [DateTime]::Now }
            Save-SoftInventory 'Inventaire des logiciels'
            $SoftUI.CacheStamp = $null
            Write-UiLog ('{0} : {1} {2}.' -f (Get-Plural $gone.Count 'Retiré de la liste' 'Retirés de la liste'), $gone.Count, (Get-Plural $gone.Count 'logiciel désinstallé' 'logiciels désinstallés')) 'APP'
        }
        if ($gone.Count) { try { Request-LeftAfterRemove $gone } catch { Write-Ignored 'Restes de logiciels' $_ } }
        # désinstalleur encore ouvert à la fin de la tâche (« encore présent ») : ligne retirée dès que la désinstallation se termine
        $still = @(foreach ($k in @($Sync.SoftRun.Items.Keys)) { $it = $Sync.SoftRun.Items[$k]; if ("$($it.Note)" -eq 'encore présent') { @{ Id = "$k"; Name = "$($it.Name)" } } })
        if ($still.Count) { try { Watch-SoftRemoval $still } catch { Write-Ignored 'Suivi des désinstallations' $_ } }
        # logiciels mis à jour : version installée reportée dans l'inventaire et mise à jour retirée (bouton « Installer
        # tout » grisé s'il ne reste rien, sans attendre une nouvelle recherche)
        # version relue par la tâche (Now) en priorité : juste aussi pour une réinstallation ou un retour à une version
        # précédente (avant : version d'avant gardée). Installeur qui finit après coup (« pend ») : mise à jour gardée
        # proposée, version relue toutes les 10 s pendant 15 min (Watch-SoftVersion)
        $pend = [Collections.Generic.List[object]]::new()
        if ($Sync.WgResult -and $Sync.WgResult.Apps) {
            $chg = 0
            foreach ($k in @($Sync.SoftRun.Items.Keys)) {
                $it = $Sync.SoftRun.Items[$k]; if ($it.State -notin 'ok', 'pend' -or $it.Removed) { continue }
                foreach ($a in @($Sync.WgResult.Apps | Where-Object { "$($_.Id)" -eq $k })) {
                    if ($it.State -eq 'pend') { $pend.Add(@{ Id = "$k"; Name = "$($a.Name)"; From = "$($a.From)"; Pfn = "$($a.Pfn)" }); if ($a.To) { Set-SoftWait $a; $chg++ }; continue }
                    # le Store n'a rien à installer : ligne retirée, version installée inchangée
                    if ($it.Clear) { if ($a.To) { $a.To = $null; $chg++ }; continue }
                    $nv = $(if ("$($it.Now)") { "$($it.Now)" } elseif ($a.To -and "$($it.To)" -and "$($it.To)" -ne 'non publiée') { "$($it.To)" } else { '' })
                    if ($nv -and $nv -ne "$($a.From)") { $a.From = $nv; $chg++ }
                    if ($a.To -and (-not $nv -or (Compare-Ver "$($a.To)" $nv) -le 0 -or "$($a.To)" -eq 'non publiée')) { $a.To = $null; $a.Unknown = $false; $chg++ }
                }
            }
            if ($chg) { Save-SoftInventory 'Inventaire des logiciels'; $SoftUI.CacheStamp = $null }
        }
        if ($pend.Count) { try { Watch-SoftVersion $pend } catch { Write-Ignored 'Suivi des mises à jour' $_ } }
        Update-SoftAfterChange $gone
        # versions réellement installées relues tout de suite (simple lecture, quelques secondes) : la liste suit sans relancer
        # l'application. Avant : anciennes versions gardées, logiciels à jour encore proposés jusqu'au lancement suivant
        if ($SoftUI.Done) {
            if ($Sync.WgRunning -or $BgJobs.ContainsKey('Soft')) { $SoftUI.RelistAfter = $true }
            else { try { Start-SoftSearch -ListOnly } catch { Write-Ignored 'Actualisation de la liste des logiciels' $_ } }
        }
    }
    if ($Sync.Selected -contains 'AppInstall') { try { Reset-SvcTskList } catch { Write-Ignored 'Services après installation' $_ } }
    if (@($Sync.Selected | Where-Object { $_ -in 'AppInstall', 'SoftUpgrade', 'AppxRemove', 'CfgRestore' }).Count) {
        try { Request-SystemListRefresh ($Sync.Selected -contains 'CfgRestore') } catch { Write-Ignored 'Listes du système' $_ }
    }
    [void](Update-LogStatistic)
    if ($Sync.Selected -contains 'Smart' -or $Sync.Selected -contains 'Battery') {
        Update-ReportStatus
        $new = if ($Sync.Selected -contains 'Smart') { $Sync.SmartReport } else { $Sync.BatteryReport }
        if ($new -and (Test-Path -LiteralPath $new) -and -not $Sync.Aborted) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $new) }
    }
    if ($Sync.Selected -contains 'Clean') {
        # tâche arrêtée avant la fin du nettoyage (Interrompre, erreur du runspace) : éléments restants marqués, bilan figé
        $cr = $Sync.CleanRun
        if ($cr -and -not $cr.Done) {
            foreach ($id in @($cr.Order)) { $e = $cr.Items[$id]; if ($e.State -eq 'run') { $e.State = 'stop' } elseif ($e.State -eq 'wait') { $e.State = 'skip' } }
            $cr.Cur = ''; $cr.End = [DateTime]::Now; $cr.Done = $true
        }
        # bilan dans une fenêtre, ouverte une fois la fin de tâche traitée (file d'attente non bloquée)
        if ($cr) { $Script:CleanReport = $cr; [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Show-CleanReport $Script:CleanReport } catch { Write-Ignored 'Bilan du nettoyage' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) }
        foreach ($c in $CleanUI.Values) { $c.Check.IsChecked = $false }
        foreach ($g in @($GroupUI.Keys)) { Update-GroupState $g }
        # décochage par code : pas d'événement Click, résumé, compteur et bouton recalculés ici
        Update-CleanSummary
        Start-CleanScan
    }
    foreach ($id in @($Sync.Selected)) { if ($LastRunIds.Contains($id)) { Save-LastRun $id (Get-TaskState $Sync.TaskResults @($id) $Sync.Status) } }
    # réparation de Windows Update par l'image seulement : date de la carte « Mises à jour en échec » mise à jour aussi
    if ($Sync.Params.WuRepair) { Save-LastRun 'WuReset' (Get-TaskState $Sync.TaskResults @($Sync.Selected) $Sync.Status) }
    Update-LastRun
    if ($Sync.Selected -contains 'NetCheck') { try { Show-NetChain $Sync.NetSteps } catch { Write-Ignored 'Chaîne du test de connexion' $_ } }
    if ($Sync.Selected -contains 'WuReset' -and -not $Sync.Aborted) { Start-DiagCollector }
    if ($Sync.Selected -contains 'WuInstall' -or $Sync.Params.WuRepair) { try { Complete-WuRun } catch { Write-Ignored 'Suite d''une mise à jour Windows' $_ } }
    if ($Sync.Selected -contains 'WuInstall') {
        $Sync.WuSel = $null
        # installation constructeur en file : nouvelle lecture Windows Update à la fin de la chaîne (Complete-RunChain), pas
        # pendant l'installation des pilotes constructeur qui passe aussi par Windows Update
        $Sync.WuSearchDeferred = -not $Sync.Cancel -and [bool]@($RunQueue | Where-Object { $_.Kind -eq 'Oem' }).Count
        # recherche en ligne après l'installation : liste à jour et heure de la dernière recherche mise à jour (avant : lecture du
        # cache local, « dernière recherche » restée à l'heure de la recherche précédente)
        $Sync.WuHistSeen = $null
        $Sync.WuOnline = $true; $Sync.WuPending = $null; $Sync.WuShown = $null; Show-WuPending
        if (-not $Sync.WuSearchDeferred) { [void](Start-WuSearch); Start-DiagCollector }
        if ($Sync.WuReboot -and -not $Sync.Cancel) {
            Update-PendingBar
            Request-Reboot $(if ([int]$Sync.WuOkCount -lt 2) { 'Mise à jour installée : un redémarrage du poste est nécessaire pour la finaliser.' } else { 'Mises à jour installées : un redémarrage du poste est nécessaire pour les finaliser.' })
        }
    }
    if ($Sync.Selected -contains 'NetReset' -and (Get-TaskState $Sync.TaskResults @('NetReset') $Sync.Status) -eq 'Terminé') {
        Update-PendingBar
        Request-Reboot 'Réinitialisation réseau effectuée : un redémarrage du poste est nécessaire pour la finaliser.' 'pour finaliser la réinitialisation réseau'
    }
    if ($Sync.RepairRun) {
        $run = $Sync.RepairRun; $Sync.RepairRun = $null
        try {
            ConvertTo-Json -InputObject ([pscustomobject]@{ Time = [DateTime]::Now.ToString('o'); Mode = $run.Mode; Tools = $run.Tools; Status = (Get-TaskState $Sync.TaskResults @($Sync.Selected) $Sync.Status); Note = (@($Sync.TaskResults | Where-Object { $_.Verdict } | ForEach-Object { $_.Verdict }) -join ', ') }) | Set-Content -LiteralPath $RepairFile -Encoding UTF8
        } catch {
            Write-Ignored 'Enregistrement de la dernière réparation' $_
        }
        Update-RepairButton
    }
    # file d'attente : action suivante lancée une fois cette fin traitée ; vidée si la tâche a été interrompue ou si l'arrêt
    # a été demandé (« Interrompre après la tâche en cours » : avant, la file continuait, installation constructeur comprise)
    if ($Sync.Cancel -or $Sync.Aborted) { Clear-RunQueue $(if ($Sync.Aborted) { 'tâche interrompue' } else { 'arrêt demandé' }) }
    [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Start-NextQueued } catch { Write-UiLog "File d'attente : $($_.Exception.Message)" 'ERROR' } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}
# logiciels installés, désinstallés ou configuration restaurée : listes du système qui en dépendent relues. Applications au
# démarrage (tout de suite si la page est affichée, sinon à sa prochaine ouverture), menu clic droit ; après une restauration,
# aussi les réseaux Wi-Fi et les imprimantes ajoutés. Avant : listes relues seulement par Actualiser ou F5
function Request-SystemListRefresh([bool]$Config) {
    $Sync.StartupDirty = $true
    if ("$($Sync.CurPage)" -eq 'Perf' -and $Lazy.Done) { $Sync.StartupDirty = $false; try { Update-StartupList } catch { Write-Ignored 'Applications au démarrage' $_ } }
    if ($ToolsUI.CtxBody) { try { Start-CtxRead } catch { Write-Ignored 'Menu clic droit' $_ } }
    if ($Config) {
        $Sync.PrnRequest = $true
        if ($ToolCache.Wifi) { $ToolCache.Wifi.Fresh = $false }
        if ($ToolsUI.WifiBody) { try { Start-WifiRead } catch { Write-Ignored 'Réseaux Wi-Fi' $_ } }
    }
}