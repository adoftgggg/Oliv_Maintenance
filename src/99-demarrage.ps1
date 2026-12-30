Initialize-InfoPage
Update-CleanSize
Update-ApplyButton
Update-MaxState
$sp = 'Info'
try {
    if (Test-Path -LiteralPath $StartFile) { $sp = [IO.File]::ReadAllText($StartFile).Trim() }
} catch {
    Write-Ignored 'Lecture de l''onglet de démarrage' $_
}
# onglet de démarrage choisi en mode Expert : Accueil en mode Simple (son onglet n'y est pas affiché)
if ($sp -notin $PageNames -or -not (Test-PageAllowed $sp $OvUI.Mode)) { $sp = 'Info' }
Show-Page $sp
$Sync.TimeUi = $AppClock.Elapsed.TotalSeconds
# redimensionnement : repositionnement direct, sauf juste après un changement d'onglet (l'animation est alors recalée)
$Ui.TabStrip.Add_SizeChanged({
    if (-not $Sync.CurPage) { return }
    $recent = $Sync.TabMoveTime -and ([DateTime]::Now - $Sync.TabMoveTime).TotalMilliseconds -lt 500
    Move-TabIndicator $Sync.CurPage $recent
})
$Window.Add_ContentRendered({
    if ($Sync.CurPage) { Move-TabIndicator $Sync.CurPage $false }
    if ($Sync.Started) { return }
    $Sync.Started = $true
    Write-PerfMark 'rendered'; Write-PerfIdle 'idle'
    Write-FileLog ('Fenêtre affichée en {0:N1} s (préparation {1:N1} s).' -f $AppClock.Elapsed.TotalSeconds, $Sync.TimeUi) 'APP'
    # ouverture de session en cours (moins de 3 min) : services Windows saturés, calcul du nettoyage et recherche
    # constructeur automatique reportés de 60 s (lecture Windows Update et diagnostic gardés : cartes de l'Accueil)
    $late = $false
    try { $lg = (Get-RefTime).Logon; $late = $lg -gt [DateTime]::MinValue -and ([DateTime]::Now - $lg).TotalMinutes -lt 3 } catch { Write-Ignored 'Heure d''ouverture de session' $_ }
    if (-not $late -or $Sync.ShownPage -eq 'Maint') { Start-CleanScan }
    Start-DiagCollector
    # mode jeu retiré en 2.0 b32 : bandeau s'il était encore actif, sinon ménage des raccourcis et fichiers
    try { Initialize-GameRemoval } catch { Write-Ignored 'Mode jeu retiré' $_ }
    $Sync.WuOnline = $false; [void](Start-WuSearch)
    # recherche constructeur automatique dès l'affichage : premier lancement ou dernière recherche de plus de 7 jours
    $last = $null
    try { $last = [DateTime]::Parse("$($Sync.OemResult.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch {}
    $oem = -not $last -or ([DateTime]::Now - $last).TotalDays -ge 7
    $gpu = Test-GpuScanDue $Sync.GpuResult ([DateTime]::Now)
    if ($gpu -and -not $late) { try { Start-GpuScan } catch { Write-Ignored 'Recherche des pilotes graphiques' $_ } }
    if ($oem -and -not $late) { Start-OemScan $true }
    if ($late) {
        $dt = [Windows.Threading.DispatcherTimer]::new(); $dt.Interval = [TimeSpan]::FromSeconds(60); $dt.Tag = @{ Oem = $oem; Gpu = $gpu }
        $dt.Add_Tick({ param($s, $e)
            $s.Stop()
            # calcul déjà lancé entre-temps (Actualiser, fin d'un nettoyage) : pas relancé
            try { if (-not $Sync.CleanScanAt) { Start-CleanScan } } catch { Write-Ignored 'Calcul du nettoyage' $_ }
            try { if ($s.Tag.Gpu) { Start-GpuScan } } catch { Write-Ignored 'Recherche des pilotes graphiques' $_ }
            try { if ($s.Tag.Oem) { Start-OemScan $true } } catch { Write-Ignored 'Recherche constructeur automatique' $_ }
        })
        $dt.Start()
    }
    try { Start-TweakPrefetch } catch { Write-Ignored 'Lecture anticipée des réglages' $_ }
    Initialize-LazyStep
    [void]$Window.Dispatcher.BeginInvoke([Action]{ Invoke-LazyNext }, [Windows.Threading.DispatcherPriority]::Background)
})
Write-UiLog ('Oliv_Maintenance {0} démarré - réglages utilisateur appliqués à {1} ({2})' -f $AppVersionLabel, $UserName, $UserSid) 'APP'
if ($UpgradeNote) { Write-UiLog $UpgradeNote 'APP' }
if ($env:_OLIVM_EXE) { Write-FileLog "Lancé par $env:_OLIVM_EXE (script extrait dans $SelfPath)." 'APP' }
if ($AppDirState -eq 'fixed') { Write-FileLog ("Droits du dossier $env:ProgramData\Oliv_Maintenance corrigés : écriture réservée aux administrateurs et à SYSTEM." + $(if ($AppDirIssue) { " Écart trouvé : $AppDirIssue." } else { '' })) }
elseif (-not $AppDirSafe) { Write-UiLog ("Droits du dossier $env:ProgramData\Oliv_Maintenance non conformes ($AppDirState" + $(if ($AppDirIssue) { " ; $AppDirIssue" } else { '' }) + ') : vérifier le propriétaire et les droits (icacls), puis relancer l''application.') 'WARN' }
# erreurs survenues avant l'interface (rangement des journaux...)
foreach ($w in $EarlyWarn) { Write-FileLog $w 'WARN' }; $EarlyWarn.Clear()
# boucle de messages du répartiteur (et non ShowDialog) : la fenêtre peut être masquée dans la zone de notification sans
# terminer l'application ; fin de la boucle à la fermeture de la fenêtre
$Window.Add_Closed({ Complete-UpdOpen; $Window.Dispatcher.InvokeShutdown() })
# erreur non interceptée dans un gestionnaire d'interface (clic, minuteur) : consignée dans le journal, l'application reste
# ouverte au lieu de se fermer en erreur fatale
$Window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    $x = $e.Exception; $er = $(if ($x -is [Management.Automation.IContainsErrorRecord]) { $x.ErrorRecord } else { $null })
    $where = $(if ($er -and $er.InvocationInfo) { ' (ligne {0} : {1})' -f $er.InvocationInfo.ScriptLineNumber, "$($er.InvocationInfo.Line)".Trim() } else { '' })
    try { Write-UiLog ('Erreur interne interceptée : {0}{1}' -f $x.Message, $where) 'ERROR' } catch { $null = $_ }
    $e.Handled = $true
})
# redémarrage programmé avant la fermeture de l'application : compte à rebours de nouveau visible
if ($Sync.RebootAt) { try { Show-RebootCountdown } catch { Write-Ignored 'Compte à rebours du redémarrage' $_ } }
Write-PerfMark 'ready'
Start-MainWindow
# surveillance des blocages de l'interface (fil de fond, 95-activites)
try { Start-BgJob 'Watchdog' $WatchdogScript } catch { Write-Ignored 'Surveillance de l''interface' $_ }
# démarrage terminé : dernière action mise en file, exécutée par la boucle de messages (témoin de la mise à jour)
[void]$Window.Dispatcher.BeginInvoke([Action]{ Complete-UpdOpen }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
[Windows.Threading.Dispatcher]::Run()
Exit-App 0
