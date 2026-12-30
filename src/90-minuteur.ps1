# ---------- Minuteur de l'interface (250 ms) : relais entre les runspaces (état dans $Sync) et l'affichage.
# Chaque tick enchaîne des étapes indépendantes : une étape en erreur n'empêche plus les suivantes (auparavant une
# exception arrêtait le reste du tick sans trace). Erreur journalisée une seule fois par étape et par message.
$TickErrors = @{}
function Invoke-TickStep([string]$Name, [scriptblock]$Step) {
    $Sync.UiStep = $Name
    # mesure (_OLIVM_PERF=1 seulement) : temps cumulé par étape, écrit toutes les 10 s par Write-PerfTick
    $sw = $(if ($PerfLog) { [Diagnostics.Stopwatch]::StartNew() })
    # étape remise à vide même après une erreur (avant : l'étape en échec restait affichée et le blocage suivant, un clic
    # par exemple, lui était attribué) ; dernière étape terminée gardée pour le message de blocage
    try { & $Step }
    catch {
        $m = $_.Exception.Message
        if ($TickErrors[$Name] -ne $m) { $TickErrors[$Name] = $m; Write-FileLog ('Rafraîchissement ({0}) : {1}' -f $Name, $m) 'WARN' }
    }
    finally { $Sync.UiLast = $Name; $Sync.UiStep = '' }
    if ($sw) { $PerfTick.Steps[$Name] = [double]$PerfTick.Steps[$Name] + $sw.Elapsed.TotalMilliseconds }
}
# mesure : temps du minuteur principal (total, par étape) et opérations du fil d'interface par priorité, cumulés sur 10 s
# puis écrits dans perf.tsv avec l'état de la fenêtre ; rien hors mesure
$PerfTick = @{ Steps = @{}; Ops = @{}; Ms = [double]0; N = 0; Start = [DateTime]::UtcNow }
if ($PerfLog) {
    # opération comptée par priorité et méthode appelée (champ interne _method : repère seulement, illisible = '?')
    $PerfTick.Fm = [Windows.Threading.DispatcherOperation].GetField('_method', [Reflection.BindingFlags]'NonPublic, Instance')
    $Window.Dispatcher.Hooks.Add_OperationCompleted({
        param($s, $e)
        $m = '?'; try { $d = $PerfTick.Fm.GetValue($e.Operation); if ($d) { $m = '{0}.{1}' -f $d.Method.DeclaringType.Name, $d.Method.Name } } catch { $null = $_ }
        $k = "$($e.Operation.Priority)/$m"; $PerfTick.Ops[$k] = 1 + [int]$PerfTick.Ops[$k]
    })
}
# mesure : éléments dont une propriété est animée (horloge en cours), à chaque changement d'état de la fenêtre
function Get-PerfAnimated($Root) {
    # arbre visuel (modèles compris) de toutes les fenêtres et fenêtres surgissantes ouvertes ; élément, transformation ou
    # pinceau animé ; barres de progression en mode indéterminé visibles
    $l = [Collections.Generic.List[string]]::new(); $st = [Collections.Generic.Stack[object]]::new(); $n = 0
    foreach ($ps in @([Windows.PresentationSource]::CurrentSources)) { if ($ps.RootVisual) { $st.Push($ps.RootVisual) } }
    if (-not $st.Count) { $st.Push($Root) }
    while ($st.Count -and $n -lt 80000) {
        $o = $st.Pop(); $n++
        if ($o -is [Windows.UIElement]) {
            $id = '{0}:{1}' -f $o.GetType().Name, $o.Name
            if ($o.HasAnimatedProperties -and -not ($o -is [Windows.Controls.TextBlock] -and $o.Text -ne '...')) { $l.Add("$id") }
            foreach ($pn in 'RenderTransform', 'Background', 'Foreground', 'Fill', 'Stroke', 'BorderBrush', 'OpacityMask', 'Effect') {
                $pv = $o.PSObject.Properties[$pn]; if ($pv) { $v = $pv.Value; if ($v -is [Windows.Media.Animation.Animatable] -and $v.HasAnimatedProperties) { $l.Add("$id.$pn") } }
            }
            if ($o -is [Windows.Controls.ProgressBar] -and $o.IsIndeterminate -and $o.IsVisible) { $l.Add("$id(indéterminée)") }
        }
        if ($o -is [Windows.Media.Visual] -or $o -is [Windows.Media.Media3D.Visual3D]) {
            $nc = [Windows.Media.VisualTreeHelper]::GetChildrenCount($o)
            for ($i = 0; $i -lt $nc; $i++) { $st.Push([Windows.Media.VisualTreeHelper]::GetChild($o, $i)) }
        }
    }
    '{0} éléments, animés : {1}' -f $n, $(if ($l.Count) { (@($l | Select-Object -First 12) -join ' ; ') + $(if ($l.Count -gt 12) { " (+$($l.Count - 12))" } else { '' }) } else { 'aucun' })
}
function Write-PerfTick {
    $st = $(if (-not $Window.IsVisible) { 'cachee' } elseif ($Window.WindowState -eq 'Minimized') { 'reduite' } else { 'visible' })
    if ($st -ne $PerfTick.State) { $PerfTick.State = $st; $PerfTick.Again = $false; Write-PerfMark 'anim' ('{0}|{1}' -f $st, (Get-PerfAnimated $Window)) }
    if (([DateTime]::UtcNow - $PerfTick.Start).TotalSeconds -lt 10) { return }
    # relevé refait une seule fois, 10 s après le changement d'état (parcours de tout l'arbre : 0,5 à 1 s, qui fausserait la
    # mesure du repos s'il était répété)
    if ($st -ne 'visible' -and -not $PerfTick.Again) { $PerfTick.Again = $true; Write-PerfMark 'anim' ('{0}|{1}' -f $st, (Get-PerfAnimated $Window)) }
    $steps = @($PerfTick.Steps.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { '{0}={1:N0}' -f $_.Key, $_.Value }) -join ';'
    $ops = @($PerfTick.Ops.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8 | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ';'
    Write-PerfMark 'tick' ('{0}|{1:N1}s|ticks={2}|total={3:N0}ms|{4}|ops:{5}' -f $st, ([DateTime]::UtcNow - $PerfTick.Start).TotalSeconds, $PerfTick.N, $PerfTick.Ms, $steps, $ops)
    $PerfTick.Steps = @{}; $PerfTick.Ops = @{}; $PerfTick.Ms = [double]0; $PerfTick.N = 0; $PerfTick.Start = [DateTime]::UtcNow
}

# journal : lignes en attente des runspaces
function Receive-LogQueue {
    $sb = [System.Text.StringBuilder]::new(); $line = $null
    while ($Sync.Queue.TryDequeue([ref]$line)) {
        [void]$sb.AppendLine($line)
        if ($Sync.Running) { $RunTail.Add($line); if ($RunTail.Count -gt 600) { $RunTail.RemoveRange(0, 200) } }
        # dernières lignes gardées pour le rapport d'erreur (95b-rapport-erreur)
        if ($ReportRing) { $ReportRing.Enqueue($line); if ($ReportRing.Count -gt $ReportMax) { [void]$ReportRing.Dequeue() } }
        # toute erreur (interface, tâches, recherches) rendue visible : bandeau rouge avec accès au journal
        if ($line -match '^\S+ \[ERROR\] (.+)$' -and -not $UiErrDialog.Remove($Matches[1])) {
            # déjà dite par le bandeau « Réparer et réessayer » (Show-WuFailBanner)
            $m = $Matches[1]; if ($Sync.WuErrOwn.Contains($m)) { $Sync.WuErrOwn.Remove($m) } else { try { Show-ErrorBanner $m } catch { $null = $_ } }
        }
    }
    if ($sb.Length -gt 0) { Add-LogLine $sb.ToString() }
}

# résultats des collectes en arrière-plan : affichés une seule fois par horodatage
function Update-BgResult {
    $wp = $Sync.WuPending
    if ($wp -and $wp.Stamp -ne $Sync.WuShown -and $InfoUI.WuPanel) { $Sync.WuShown = $wp.Stamp; Invoke-TickStep 'Windows Update (affichage)' { Show-WuPending } }
    $dg = $Sync.Diag
    if ($dg -and $dg.Stamp -ne $Sync.DiagShown) { $Sync.DiagShown = $dg.Stamp; Invoke-TickStep 'diagnostic' { Show-DiagResult $dg } }
    $slow = $Sync.InfoSlow
    if ($slow -and $slow.Stamp -ne $Sync.InfoShown) { $Sync.InfoShown = $slow.Stamp; Invoke-TickStep 'Accueil (collecte)' { Show-InfoSlow $slow } }
    if ($Sync.InfoBaseDone -and -not $script:BatteryCardDone) { Invoke-TickStep 'carte Disques et batterie' { Update-BatteryCard } }
    if (-not $script:DomainCardDone -and $slow -and $slow.ContainsKey('InDomain')) { Invoke-TickStep 'carte des réglages de l''entreprise' { Update-DomainCard } }

}

# Windows Update : avancement de la recherche, puis événement de session et notification à la fin
function Watch-WuSearch {
    Update-WuProgress
    if ($Sync.WuSearching) { $InfoUI.WuWasOnline = [bool]$Sync.WuOnline; return }
    if (-not ($InfoUI.WuWasOnline -and $Sync.WuStartT)) { return }
    $InfoUI.WuWasOnline = $false
    $wp = $Sync.WuPending
    if ($Sync.WuCancel) { Add-SessionEvent 'Windows Update' 'Recherche des mises à jour' 'annulée' 'warn'; return }
    if (-not $wp) { return }
    $nW = @($wp.Items).Count; $nR = @($wp.Reboot | Where-Object { $_ }).Count
    $found = '{0} {1}' -f $nW, (Get-Plural $nW 'mise à jour disponible' 'mises à jour disponibles')
    Add-SessionEvent 'Windows Update' 'Recherche des mises à jour' $(if ($wp.Error) { 'impossible : ' + $wp.Error } elseif ($nW) { $found } else { 'aucune mise à jour disponible' }) `
        $(if ($wp.Error) { 'error' } elseif ($nW) { 'warn' } else { 'ok' }) $(if ($nR) { '{0} {1}, redémarrage requis' -f $nR, (Get-Plural $nR 'installée' 'installées') } else { '' })
    Send-AppNotification 'Recherche Windows Update terminée' $(if ($wp.Error) { 'Recherche impossible : ' + $wp.Error } elseif ($nW) { $found } else { 'Aucune mise à jour disponible' }) `
        $(if ($wp.Error) { 'Error' } else { 'Info' }) ([DateTime]::Now - $Sync.WuStartT)
}

# constructeur : fin de recherche, fin d'installation de l'outil, fin d'installation des mises à jour
function Watch-Oem {
    Update-OemScanActivity
    if ($Sync.OemRunning) { $InfoUI.OemWasScan = $true; $InfoUI.OemWasAuto = [bool]$Sync.OemAuto }
    elseif ($InfoUI.OemWasScan) {
        $InfoUI.OemWasScan = $false
        $r = $Sync.OemResult
        $tt = $(if ($InfoUI.OemWasAuto) { 'Recherche automatique des mises à jour constructeur' } else { 'Recherche des mises à jour constructeur' })
        if ($Sync.OemCancelled) { Add-SessionEvent 'Constructeur' $tt 'annulée' 'warn' }
        elseif ($r) {
            $nO = @($r.Items | Where-Object { $_ }).Count
            $found = '{0} {1}' -f $nO, (Get-Plural $nO 'mise à jour disponible' 'mises à jour disponibles')
            Add-SessionEvent 'Constructeur' $tt $(if ($r.Error) { "impossible : $($r.Error)" } elseif ($nO) { $found } else { 'aucune mise à jour disponible' }) $(if ($r.Error) { 'error' } elseif ($nO) { 'warn' } else { 'ok' }) "$($r.Tool)"
            # notification pour une recherche lancée à la main seulement
            if (-not $InfoUI.OemWasAuto) {
                Send-AppNotification 'Recherche constructeur terminée' $(if ($r.Error) { "$($r.Error)" } elseif ($nO) { $found } else { 'Aucune mise à jour disponible' }) $(if ($r.Error) { 'Error' } else { 'Info' }) ([DateTime]::Now - $Sync.OemStart)
            }
        }
    }
    # 1 passage sur 4 (au repos : le seul traité, multiple de 4 ; avant : Tick % 4 = 3, jamais fait fenêtre réduite)
    if ($Sync.Tick % 4 -eq $(if (Test-TimerIdle) { 0 } else { 3 }) -and ($Sync.OemRunning -or $InfoUI.OemRunShown -or ($Sync.OemResult -and "$($Sync.OemResult.Time)" -ne $InfoUI.OemShown))) {
        $InfoUI.OemShown = "$($Sync.OemResult.Time)"
        Show-OemResult; if ($Sync.OemInstalling -and (Test-GpuRun)) { Show-GpuResult }
    }
    if ($Sync.OemToolFinished) {
        $Sync.OemToolFinished = $false
        Add-SessionEvent 'Constructeur' "Installation de $($Sync.OemToolName)" $(if ($Sync.OemToolOk) { 'installé' } else { 'échec' }) $(if ($Sync.OemToolOk) { 'ok' } else { 'error' })
        if ($Sync.OemToolOk) { Write-UiLog "$($Sync.OemToolName) installé : nouvelle recherche des mises à jour constructeur." 'OK'; Start-OemScan }
        else { Write-UiLog "Installation de $($Sync.OemToolName) en échec - journal : $($Sync.OemLog)" 'ERROR'; Show-OemResult }
    }
    if ($Sync.OemInstFinished) {
        # pilote graphique seul : nommé comme tel, et sa recherche refaite (pas celle du constructeur, plusieurs minutes)
        $gp = Test-GpuRun; $wh = $(if ($gp) { 'Pilote graphique' } else { 'Mises à jour constructeur' })
        $Sync.OemInstFinished = $false; if (-not $gp) { $InfoUI.OemSel = @{} }
        Write-UiLog "$wh : installation terminée - journal : $($Sync.OemLog)"
        try { Add-OemRunToSession } catch { Write-FileLog "Rapport (constructeur) : $($_.Exception.Message)" 'WARN' }
        $its = @(); if ($Sync.OemRun) { $its = @($Sync.OemRun.Items.Values) }
        $nOk = @($its | Where-Object { $_.State -eq 'ok' }).Count; $nKo = @($its | Where-Object { $_.State -eq 'fail' }).Count
        $nBad = @(if ($gp) { Get-GpuFailName @($its | ForEach-Object { $_.Bad }) })
        Show-RunToast $wh $(if (-not $gp) { '{0} {1}{2}' -f $nOk, (Get-Plural $nOk 'installée' 'installées'), $(if ($nKo) { ", $nKo en échec" } else { '' }) } elseif ($nKo) { 'installation en échec' } elseif ($nBad.Count) { "installé, sauf : $($nBad -join ', ')" } else { 'installé' }) (-not $nKo)
        Send-AppNotification "$wh : installation terminée" ('{0} {1}{2}' -f $nOk, (Get-Plural $nOk 'installée' 'installées'), $(if ($nKo) { ", $nKo en échec" } else { '' })) $(if ($nKo) { 'Error' } else { 'Info' }) ([DateTime]::Now - $Sync.OemStart)
        # mises à jour installées retirées du dernier résultat : plus proposées même si la nouvelle recherche est annulée
        if ($Sync.OemRun -and $Sync.OemResult -and $Sync.OemResult.Items) {
            $okIds = @(foreach ($k in @($Sync.OemRun.Items.Keys)) { if ("$($Sync.OemRun.Items[$k].State)" -eq 'ok') { "$k" } })
            if ($okIds.Count) { $Sync.OemResult.Items = @($Sync.OemResult.Items | Where-Object { $_ -and $okIds -notcontains "$($_.Id)" }) }
        }
        if ($gp) { Save-GpuBoot; Start-GpuScan; Show-GpuResult } else { Start-OemScan }
        if ($Sync.OemReboot) {
            # pilote graphique : rappel tenu par $Sync.GpuBoot jusqu'au redémarrage
            if ($gp) { $Sync.OemReboot = $false }
            # question posée hors du passage du minuteur (Invoke-OutOfTick)
            Invoke-OutOfTick { param($a) Request-Reboot $a.T } @{ T = $(if ($gp) { 'Pilote graphique installé : un redémarrage du poste est nécessaire pour le finaliser.' } elseif ([int]$Sync.OemOkCount -lt 2) { 'Mise à jour constructeur installée : un redémarrage du poste est nécessaire pour la finaliser.' } else { 'Mises à jour constructeur installées : un redémarrage du poste est nécessaire pour les finaliser.' }) }
        }
    }
    # file d'attente : installation constructeur terminée, recherche finie ou redémarrage programmé annulé, action suivante
    # lancée ; file finie : recherche et redémarrage reportés (Complete-RunChain)
    if (Test-QueueStep) { Start-NextQueued }
    # file arrêtée par un redémarrage programmé : ligne affichée aussi après une analyse ou une installation constructeur
    elseif ($RunQueue.Count -and -not (Test-RunBusy) -and -not $Activities['Queue']) { Update-QueueInfo }
}

# fenêtre réduite ou dans la zone de notification, sans tâche en cours : 1 passage du minuteur sur 4
function Test-TimerIdle { ($Window.WindowState -eq 'Minimized' -or -not $Window.IsVisible) -and -not $Sync.Running }
# passage qui relève les tâches de fond terminées : 1 sur 4 ; au repos, sur le seul passage traité (Tick multiple de 4).
# Auparavant toujours au 2e : au repos, aucune tâche de fond n'était jamais terminée (nouvelle version jamais signalée,
# vérification suivante bloquée, fins de BitLocker, du DNS et des téléchargements perdues)
function Test-BgJobTick([int]$Tick, [bool]$Idle) { if ($Idle) { $Tick % 4 -eq 0 } else { $Tick % 4 -eq 2 } }
# rafraîchissements périodiques : 1 s pour l'essentiel, page visible seulement, rien si la fenêtre est réduite
function Update-Periodic {
    # fenêtre réduite ou masquée dans la zone de notification (bouton Fermer, démarrage réduit : WindowState reste Normal) :
    # rien d'affiché à rafraîchir (avant : Accueil et points de restauration relus chaque seconde fenêtre masquée)
    $t = $Sync.Tick; $idle = Test-TimerIdle; $min = $Window.WindowState -eq 'Minimized' -or -not $Window.IsVisible
    if ((Test-BgJobTick $t $idle) -and ($BgJobs.Count -or $BgOrphans.Count)) { Invoke-TickStep 'tâches de fond' { Close-BgJob } }
    # au repos, seul le passage multiple de 4 est traité : étape décalée sur lui (avant : jamais faite fenêtre réduite)
    if ($t % 4 -eq $(if ($idle) { 0 } else { 1 }) -and $GpRows.Count) { Invoke-TickStep 'stratégies de groupe' { Update-GpRow } }
    if ($t % 4 -eq 0 -and -not $min) { Invoke-TickStep 'points de restauration' { Update-RestoreLast } }
    # anciennetés affichées (« à l'instant », « il y a 3 min ») recalculées chaque minute (avant : figées jusqu'à l'action suivante)
    if ($t % 240 -eq 60 -and -not $min) { Invoke-TickStep 'anciennetés' { $Sync.RestoreShown = $null; Update-RestoreLast; Update-LastRun } }
    if ($t % 4 -eq 0) { Invoke-TickStep 'logiciels' { Update-SoftCard } }
    # alertes du poste en notification (toutes les 60 s ; minuteur à 250 ms)
    if ($t % 240 -eq 120) { Invoke-TickStep 'alertes' { Watch-PcAlert } }
    # historique Windows Update (installations faites hors de l'application) : toutes les 2 min
    if ($t % 480 -eq 240) { Invoke-TickStep 'historique Windows Update' { Watch-WuHistory } }
    # fenêtre Logiciels pendant une mise à jour : avancement et état de chaque logiciel 2 fois par seconde
    if ($SoftUI.Win -and $t % 2 -eq 0 -and (Test-SoftUpgrading)) { Invoke-TickStep 'mise à jour des logiciels' {
        Update-SoftStatus
        Update-SoftRunRow
    } }
    # onglet Applications pendant une installation : état de chaque application 2 fois par seconde
    if ($AppsUI.Built -and $t % 2 -eq 0 -and $Sync.Running -and $Sync.Selected -contains 'AppInstall') { Invoke-TickStep 'installation d''applications' { Update-AppsRunState } }
    # thème du système relu fenêtre visible seulement (avant : aussi réduite ou dans la zone de notification, 1 800 lectures du
    # registre par heure pour rien) ; relu au plus 2 s après la réapparition de la fenêtre
    if ($Sync.ThemeMode -eq 'Systeme' -and $t % 8 -eq 0 -and -not $min) { Invoke-TickStep 'thème' {
        $th = Get-SystemTheme
        if ($th -ne $Sync.Theme) { Set-Theme $th }
    } }
    if ($t % 4 -ne 0 -or $min) { return }
    if ($Ui.PageInfo.Visibility -eq 'Visible') { Invoke-TickStep 'Accueil (rafraîchissement)' { Update-Uptime; Update-DiagAge; Update-WuAge; Update-InfoFast }; Invoke-TickStep 'vue d''ensemble' { Update-Overview } }
    if ($Ui.PageMaint.Visibility -eq 'Visible') {
        $sig = '{0}|{1}' -f $Sync.CleanSizes.Count, $Sync.CleanScanDone
        if ($sig -ne $Sync.CleanSig -or $t % 20 -eq 0) { $Sync.CleanSig = $sig; Invoke-TickStep 'nettoyage' { Update-CleanSize } }
    }
}

# installation constructeur en cours (hors worker) : avancement affiché dans le pied de page, comme Windows Update
function Update-OemFooter {
    if (-not $Sync.OemInstalling) { return }
    $run = $Sync.OemRun
    $pct = $(if ($run) { [double]$run.Pct } else { -1 })
    $step = $(if ($run -and $run.Step) { "$($run.Step)" } else { "$($Sync.OemInstStatus)" })
    $Ui.ProgressBar.IsIndeterminate = $pct -lt 0
    if ($pct -ge 0) { $Ui.ProgressBar.Value = Get-ChainPct $pct }
    $Ui.StatusText.Text = (Get-ChainPrefix) + $(if (Test-GpuRun) { 'Pilote graphique' } else { 'Mises à jour constructeur' }) + ' : {0}{1}  ·  {2:hh\:mm\:ss}' -f $step, $(if ($pct -ge 0) { ' - {0:N0} %' -f [math]::Floor($pct) } else { '' }), ([DateTime]::Now - $Sync.OemStart)
}
# mise à jour, installation ou désinstallation de logiciels ($Sync.SoftRun) : logiciel en cours, rang et étape
# (« : Mozilla Firefox (2/5), téléchargement ») ; applications du Microsoft Store, mises à jour en parallèle (Cur vide,
# Invoke-StoreUpdate) : celles en cours d'installation (« : Photos et Calculatrice (Microsoft Store) », une seule : avec
# son étape), sinon la vérification (« : Microsoft Store, vérification de 4 applications ») ; '' sans rien en cours.
# 2.0.6 : avant, « Mise à jour des logiciels - 34 % » seul pendant toute la tâche, sans dire quel logiciel
function Get-SoftRunDetail($Run) {
    if (-not $Run -or -not $Run.Items) { return '' }
    $short = { param($N) $sh = Get-SoftShortName "$N"; if ($sh) { $sh } else { "$N" } }
    if ("$($Run.Cur)") {
        $it = $Run.Items["$($Run.Cur)"]; if (-not $it -or -not "$($it.Name)") { return '' }
        return ' : {0} ({1}/{2}){3}' -f (& $short $it.Name), [int]$Run.Index, [int]$Run.Count, $(if ("$($it.Phase)") { ', ' + $it.Phase } else { '' })
    }
    $run = @($Run.Items.Values | Where-Object { "$($_.State)" -eq 'run' -and "$($_.Name)" } | Sort-Object { "$($_.Name)" })
    if (-not $run.Count) { return '' }
    $act = @($run | Where-Object { "$($_.Phase)" -and "$($_.Phase)" -ne 'vérification' })
    if (-not $act.Count) { return ' : Microsoft Store, vérification de {0} {1}' -f $run.Count, (Get-Plural $run.Count 'application' 'applications') }
    $noms = @($act | Select-Object -First 2 | ForEach-Object { & $short $_.Name })
    $txt = $(if ($act.Count -eq 1) { $noms[0] } elseif ($act.Count -eq 2) { '{0} et {1}' -f $noms[0], $noms[1] } else { '{0}, {1} et {2} autres' -f $noms[0], $noms[1], ($act.Count - 2) })
    ' : {0} (Microsoft Store){1}' -f $txt, $(if ($act.Count -eq 1) { ', ' + $act[0].Phase } else { '' })
}
# tâches en cours : avancement réel (tâche et ensemble), sans estimation de temps restant
function Update-RunProgress {
    if (-not $Sync.Running) { Update-OemFooter; return }
    $pct = [double]$Sync.TaskPct
    # nettoyage : avancement calculé par élément (les outils lancés dedans, pnputil ou cleanmgr, remettent TaskPct à -1)
    $cr = $Sync.CleanRun
    if ($cr -and -not $cr.Done -and $Sync.TaskRes -and $Sync.TaskRes.Id -eq 'Clean') { $pct = [double]$cr.Pct }
    $nT = [math]::Max(1, [int]$Sync.TaskCount); $it = [math]::Max(1, [int]$Sync.TaskIdx)
    $known = $pct -ge 0
    $Ui.ProgressBar.IsIndeterminate = -not $known
    # barre du bas : ensemble de la chaîne (action en cours et actions en file d'attente), pas seulement l'action en cours
    $Ui.ProgressBar.Value = Get-ChainPct $(if ($known) { 100 * (($it - 1) + $pct / 100) / $nT } else { 100 * ($it - 1) / $nT })
    # « [1/1] » d'une action seule retiré : rang dans la chaîne en tête (Get-ChainPrefix)
    $stx = "$($Sync.Status)" -replace '^\[1/1\] ', ''; $pre = Get-ChainPrefix
    # nettoyage : élément en cours et rang dans la sélection (avant : « [1/1] Nettoyage » seul pendant toute la tâche)
    $det = ''
    if ($cr -and -not $cr.Done -and $Sync.TaskRes -and $Sync.TaskRes.Id -eq 'Clean' -and $cr.Cur -and $cr.Items[$cr.Cur]) {
        $ord = @($cr.Order); $det = ' : {0} ({1}/{2})' -f $cr.Items[$cr.Cur].Label, ([array]::IndexOf($ord, $cr.Cur) + 1), $ord.Count
    }
    elseif ($Sync.TaskRes -and $Sync.TaskRes.Id -in 'SoftUpgrade', 'AppInstall') { $det = Get-SoftRunDetail $Sync.SoftRun }
    $Ui.StatusText.Text = $pre + $stx + $det + $(if ($known) { ' - {0:N0} %' -f [math]::Floor($pct) } else { '' })
    $state = "$($Sync.PS.InvocationStateInfo.State)"
    if ($state -eq 'Failed') {
        Add-LogLine ('{0:HH:mm:ss} [ERROR] Erreur du runspace : {1}' -f (Get-Date), $Sync.PS.InvocationStateInfo.Reason)
        $Sync.Status = 'Erreur'; $Sync.Done = $true
    }
    if ($Sync.Done -or $state -in 'Completed', 'Stopped') { Complete-Run }
}

$Timer = [Windows.Threading.DispatcherTimer]::new()
$Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$Timer.Add_Tick({
    # passage en cours : un message (Show-Info) demandé par une suite de tâche de fond est ouvert après le passage
    $script:InMainTick = $true
    try {
        if ($PerfLog) { $sw = [Diagnostics.Stopwatch]::StartNew(); try { Invoke-MainTick } finally { $PerfTick.Ms += $sw.Elapsed.TotalMilliseconds; $PerfTick.N++; Write-PerfTick } }
        else { Invoke-MainTick }
    } finally { $script:InMainTick = $false }
})
function Invoke-MainTick {
    # interface vivante (surveillance des blocages, 95-activites) : avant tout autre traitement
    Watch-UiFreeze
    # effet visuel en cours : tick sauté (repris 250 ms plus tard), aucune image perdue
    if (Test-AnimBusy) { return }
    $Sync.Tick = 1 + [int]$Sync.Tick
    # fenêtre réduite sans tâche en cours : 1 passage par seconde au lieu de 4 (rien n'est affiché, fins de recherche et
    # notifications relevées au plus 1 s plus tard)
    # nouvelle ouverture de l'application (instance unique) : fenêtre existante ramenée au premier plan
    if ($AppShowEvent.WaitOne(0)) { Invoke-TickStep 'ouverture de la fenêtre' { Show-MainWindow } }
    # autre version lancée, fermeture acceptée : fermeture normale (avertissement si une tâche tourne)
    if ($AppQuitEvent.WaitOne(0)) { Invoke-TickStep 'fermeture pour une autre version' { Write-UiLog 'Fermeture demandée par une autre version de l''application.' 'APP'; $Tray.Quit = $true; Show-MainWindow; $Window.Close(); if ($Window.IsVisible) { $Tray.Quit = $false } } }
    if ((Test-TimerIdle) -and $Sync.Tick % 4) { return }
    Invoke-TickStep 'journal' { Receive-LogQueue }
    Invoke-TickStep 'informations du poste' { Watch-InfoRequest }
    Update-BgResult
    Invoke-TickStep 'Windows Update (recherche)' { Watch-WuSearch }
    Invoke-TickStep 'constructeur' { Watch-Oem }
    Invoke-TickStep 'pied de page' { Update-Footer }
    if ($OvUI.AskMode) { Invoke-TickStep 'mode d''affichage (question)' { Watch-AppModeChoice } }
    Update-Periodic
    Invoke-TickStep 'actualisation de la page' { Watch-PageRefresh }
    Invoke-TickStep 'tâches' { Update-RunProgress }
}
$Timer.Start()
