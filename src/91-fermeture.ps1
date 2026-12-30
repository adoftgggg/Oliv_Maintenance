# Message de fermeture selon ce qui tourne réellement : tâche en cours, processus externe, tâches restantes, installation constructeur
# « La tâche suivante sera annulée. » / « Les N tâches suivantes seront annulées. » / rien
# + actions de la file d'attente, vidée à l'interruption (Complete-Run)
function Get-RestNote {
    $rest = @($Sync.Selected).Count - [math]::Max(1, [int]$Sync.TaskIdx)
    $t = $(if ($rest -le 0) { '' } elseif ($rest -eq 1) { "`n`nLa tâche suivante sera annulée." } else { "`n`nLes $rest tâches suivantes seront annulées." })
    $q = Get-QueueNote
    if ($q) { $t += $(if ($t) { "`n" } else { "`n`n" }) + $q }
    $t
}
# Réinitialisation de l'outil : refus si un traitement tourne ; sinon confirmation, fermeture (tâches de fond arrêtées),
# suppression de tout le dossier de l'outil (paramètres, journaux, rapports, instantanés, sauvegardes, résultats) sauf le suivi
# des modifications en attente de redémarrage, puis relance. Aucun réglage Windows n'est annulé.
# conservés aussi : ce qui sert à ANNULER un changement fait au poste (sinon impossible à défaire après réinitialisation) -
# copie d'origine du fichier hosts, liste des services désactivés par l'outil, redémarrage programmé, réglages NVIDIA d'avant, mises à jour masquées
$ResetKeep = @($PendingFile, $VersionFile, $HostsBackup, $SvcStateFile, $RebootFile, $DnsPrevFile, $NvBackupFile, $GpuBootFile, $WuHiddenFile)
# fichier gardé à la réinitialisation : $ResetKeep et la version précédente de chacun (.bak de l'écriture atomique), et les
# versions sauvegardées du fichier hosts (_etat\hosts-sauvegardes : seule copie d'un contenu personnalisé après « Restaurer
# l'original » ; avant, effacées sans que la confirmation le dise)
function Test-ResetKeep([string]$Path) {
    foreach ($k in $ResetKeep) { if ($k -and ($Path -ieq $k -or $Path -ieq ($k + '.bak'))) { return $true } }
    # revue 1.20.16 (X-03) : autres sauvegardes qui servent seules à défaire un changement fait au poste, gardées aussi.
    # Avant : effacées par la réinitialisation (stratégie locale d'origine, entrées de démarrage retirées, exports .reg des
    # entrées de désinstallation retirées), alors que la confirmation promettait de garder ce qui permet d'annuler.
    $etat = (Get-LogPath 'Etat').TrimEnd('\') + '\'
    foreach ($d in @(($HostsBakDir.TrimEnd('\') + '\'), ($etat + 'entrees-retirees\'),((Get-LogPath 'Demarrage').TrimEnd('\') + '\'), ((Get-LogPath 'TachesSuppr').TrimEnd('\') + '\'), ($etat + 'restes-sauvegardes\'))) {
        if ($Path.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    $Path.StartsWith($etat + 'gpo-sauvegarde\', [StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($Path) -match '^(Registry|gpt)_origine\.'
}
# Traitements en cours, nommés (réinitialisation, fermeture)
function Get-RunningTask {
    if (-not $Sync.Running) { return $null }
    $i = [math]::Max(1, [int]$Sync.TaskIdx); $id = "$(@($Sync.Selected)[$i - 1])"
    $(if ($TaskLabels.ContainsKey($id)) { $TaskLabels[$id] } elseif ($id) { $id } else { 'tâche de maintenance' })
}
function Get-ActiveWork {
    $l = @()
    $t = Get-RunningTask
    if ($t) { $l += $t + $(if ($Sync.ChildName -and $t -notmatch [regex]::Escape("$($Sync.ChildName)")) { " ($($Sync.ChildName))" } else { '' }) }
    if ($Sync.OemInstalling) {
        $l += $(if ($Sync.OemToolName -and "$($Sync.OemInstStatus)" -like 'installation de*') { "Installation de $($Sync.OemToolName)" } else { 'Installation des mises à jour constructeur' })
    }
    if ($Sync.OemRunning) { $l += 'Recherche des mises à jour constructeur' }
    if ($Sync.WuSearching) { $l += 'Recherche des mises à jour Windows' }
    if ($Sync.WgRunning) { $l += 'Recherche des mises à jour des logiciels' }
    if ($TreeUI.Job) { $l += "Analyse de l'espace disque ($($TreeUI.Target))" }
    if ($TreeUI.DelJob -or $BgJobs.ContainsKey('TreeDel')) { $l += "Suppression en cours dans l'analyseur d'espace disque" }
    # 2.0 b36 : suppression des restes de logiciels, action sur une menace de Microsoft Defender
    if ($BgJobs.ContainsKey('W11')) { $l += 'Installation de Windows 11' }
    if ($BgJobs.ContainsKey('NvTweak')) { $l += 'Modification du pilote graphique' }
    if ($BgJobs.ContainsKey('LeftDel')) { $l += 'Suppression des restes de logiciels' }
    if ($BgJobs.ContainsKey('AvAct')) { $l += 'Action sur une menace (Microsoft Defender)' }
    , $l
}
function Invoke-AppReset {
    # bloquant : ce qui modifie le poste (tâche, installation, suppression) ; les recherches et analyses sont simplement arrêtées
    $work = @(); foreach ($w in (Get-ActiveWork)) { if ($w -notlike 'Recherche*' -and $w -notlike 'Analyse*') { $work += $w } }
    if ($work.Count) {
        $head = $(if ($work.Count -eq 1) { "Réinitialisation impossible : « $($work[0]) » est en cours." } else { 'Réinitialisation impossible : plusieurs traitements sont en cours.' })
        [void](Show-Dialog ($head + "`n`nRelancer la réinitialisation une fois terminé.") 'Info' $null $(if ($work.Count -gt 1) { $work } else { $null }))
        return
    }
    $msg = "Réinitialiser l'application ?`n`n" +
           "Les paramètres de l'application (thème, onglet de démarrage, zone de notification) reviennent à leur état d'origine et tout son historique est supprimé : journaux, rapports, instantanés des réglages, copies datées de la stratégie locale et résultats mémorisés.`n" +
           "Dossier vidé : $LogDir`n`n" +
           "Conservés : onglets et cartes masqués, ordre des cartes, recherches au lancement et alertes (Paramètres > Onglets et cartes, Mises à jour), versions sauvegardées du fichier hosts, types de démarrage mémorisés des services désactivés, stratégie locale d'origine, sauvegardes des applications retirées du démarrage et des entrées de désinstallation retirées.`n" +
           "Les réglages Windows déjà appliqués ne sont pas annulés.`n`nL'application va redémarrer."
    if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Réinitialiser'; V = $true; S = 'WarnBtn' })) -ne $true) {
        return
    }
    $Sync.ResetPending = $true
    $Window.Close()
}
# fichiers et dossiers sous $Dir, sans jamais entrer dans un lien ou une jonction (ni les lister)
function Get-ResetEntry([string]$Dir) {
    $r = @{ Files = [Collections.Generic.List[object]]::new(); Dirs = [Collections.Generic.List[object]]::new() }
    $st = [Collections.Generic.Stack[object]]::new(); try { $st.Push([IO.DirectoryInfo]::new($Dir)) } catch { return $r }
    while ($st.Count) {
        $di = $st.Pop()
        try {
            foreach ($e in $di.EnumerateFileSystemInfos()) {
                if ($e.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($e -is [IO.DirectoryInfo]) { $r.Dirs.Add($e); $st.Push($e) } else { $r.Files.Add($e) }
            }
        } catch { Write-Ignored 'Réinitialisation (parcours)' $_ }
    }
    $r
}
function Complete-AppReset {
    # réglages du compte : zone de notification. Refus de l'utilisateur gardés (statistiques, ouverture avec Windows) : avant,
    # les deux étaient réactivés en silence
    $kept = @{}; foreach ($n in 'Statistiques', 'OuvertureSession') { $v = Get-RegValue $TrayKey $n; if ($null -ne $v) { $kept[$n] = [int]$v } }
    try { $k = Open-RegKey 'HKCU\Software\Oliv_Maintenance' $true; if ($k) { try { $k.DeleteSubKeyTree('Maintenance', $false) } finally { $k.Close() } } } catch { Write-Ignored 'Réglages de la zone de notification' $_ }
    try { if ($kept.Count) { $k = Open-RegKey $TrayKey $true $true; try { foreach ($n in $kept.Keys) { $k.SetValue($n, $kept[$n], [Microsoft.Win32.RegistryValueKind]::DWord) } } finally { $k.Close() } } } catch { Write-Ignored 'Choix gardés à la réinitialisation' $_ }
    # parcours de bas en haut : fichiers puis dossiers vidés ; le suivi des redémarrages en attente est conservé. Liens et
    # jonctions jamais suivis (Get-ChildItem -Recurse les traverse en 5.1 : une jonction posée sous le dossier faisait
    # supprimer les fichiers de sa cible) ; fichier supprimé par handle, chemin réel contrôlé sous $LogDir (SafeFs)
    $ents = Get-ResetEntry $LogDir
    foreach ($x in $ents.Files) {
        if (Test-ResetKeep $x.FullName) { continue }
        try { [void][_OlivM.SafeFs]::Remove($x.FullName, $LogDir, $false) } catch { Write-Ignored 'Réinitialisation' $_ }
    }
    foreach ($d in @($ents.Dirs | Sort-Object { $_.FullName.Length } -Descending)) {
        try { if (-not @($d.EnumerateFileSystemInfos()).Count) { $d.Delete() } } catch { Write-Ignored 'Réinitialisation' $_ }
    }
    # relance : lancée par l'exe, par l'exe (sinon l'instance relancée se croyait lancée par le .cmd : mise à jour dans
    # Téléchargements, exe stable non synchronisé) ; sinon même commande que l'auto-relance du démarrage, empreinte du script
    # comprise (déjà administrateur, donc sans RunAs)
    # exe relancé en administrateur : la copie du dossier protégé seulement (même empreinte que l'exe lancé) ; jamais l'exe de
    # Téléchargements, remplaçable sans élévation pendant que l'application tournait. Sinon : relance du script vérifié.
    $exe = ''
    try { if ($env:_OLIVM_EXE_SHA256 -and [IO.File]::Exists($StableExe) -and (Get-FileSha256 $StableExe) -eq $env:_OLIVM_EXE_SHA256) { $exe = $StableExe } } catch { Write-Ignored 'Relance (exe stable)' $_ }
    try {
        if ($exe -and (Test-Path -LiteralPath $exe)) { $np = Start-Process -FilePath $exe -PassThru }
        else {
            if (-not $SelfPath) { return }
            $psExe = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"; $argLine = Get-RelaunchCommand $SelfPath
            $con = "$env:windir\System32\conhost.exe"
            $np = $(if (Test-Path -LiteralPath $con) { Start-Process -FilePath $con -ArgumentList "`"$psExe`" $argLine" -WindowStyle Hidden -PassThru }
                    else { Start-Process -FilePath $psExe -ArgumentList $argLine -WindowStyle Hidden -PassThru })
        }
        $Sync.RelaunchPid = $np.Id
    } catch { Write-Ignored 'Relance de l''application' $_ }
}
function Get-CloseWarning {
    $q = 'êtes-vous sûr de vouloir fermer l''application ?'
    $head = $null; $more = @()
    if ($Sync.Running) {
        $i = [math]::Max(1, [int]$Sync.TaskIdx); $id = "$(@($Sync.Selected)[$i - 1])"
        $name = Get-RunningTask
        if ($id -eq 'WuInstall') { $head = "Des mises à jour Windows sont en cours d'installation, $q" }
        elseif ($Sync.ChildName -in 'DISM', 'SFC') {
            $head = "$($Sync.ChildName) est en cours d'exécution, $q"
            $more += "$($Sync.ChildName) se poursuivra en arrière-plan jusqu'à sa fin."
        }
        elseif ($Sync.ChildName) {
            $head = "La tâche « $name » est en cours, $q"
            $more += "Le processus $($Sync.ChildName) se poursuivra en arrière-plan."
        }
        else { $head = "La tâche « $name » est en cours, $q"; $more += 'Elle sera interrompue.' }
        $next = @(@($Sync.Selected) | Select-Object -Skip $i | ForEach-Object { $(if ($TaskLabels.ContainsKey("$_")) { $TaskLabels["$_"] } else { "$_" }) })
        if ($next.Count) {
            $more += $(if ($next.Count -eq 1) { "Tâche suivante annulée : $($next[0])." } else { "Tâches suivantes annulées : $($next -join ', ')." })
        }
    }
    if ($Sync.OemInstalling) {
        if ($head) { $more += "Des mises à jour constructeur sont aussi en cours d'installation." }
        else { $head = "Des mises à jour constructeur sont en cours d'installation, $q" }
        $more += 'L''installation en cours (BIOS, micrologiciel, pilote) se poursuit en arrière-plan jusqu''à sa fin : ne pas éteindre ni redémarrer le PC avant. Les mises à jour constructeur suivantes ne seront pas installées.'
    }
    if ($TreeUI.DelJob -or $BgJobs.ContainsKey('TreeDel')) {
        if ($head) { $more += "Une suppression est aussi en cours dans l'analyseur d'espace disque." }
        else { $head = "Une suppression est en cours dans l'analyseur d'espace disque, $q"; $more += 'Elle sera interrompue.' }
    }
    # installateur de Microsoft déjà ouvert : il continue seul (Get-ExitKillList l'épargne)
    if ($BgJobs.ContainsKey('W11') -and -not $Sync.W11.Setup) {
        if ($head) { $more += 'La préparation de Windows 11 est aussi en cours.' } else { $head = "La préparation de Windows 11 est en cours, $q"; $more += 'Elle sera interrompue.' }
    }
    foreach ($x in @(@('LeftDel', 'Une suppression de restes de logiciels'), @('AvAct', 'Une action sur une menace de Microsoft Defender'), @('NvTweak', 'Une modification du pilote graphique'))) {
        if (-not $BgJobs.ContainsKey($x[0])) { continue }
        if ($head) { $more += "$($x[1]) est aussi en cours." } else { $head = "$($x[1]) est en cours, $q"; $more += 'Elle sera interrompue.' }
    }
    # file d'attente (en attente de la tâche en cours ou d'un redémarrage programmé annulé) : perdue à la fermeture
    $qn = Get-QueueNote
    if ($qn) {
        if (-not $head) { $head = "Des actions attendent dans la file d'attente, $q" }
        $more += $qn
    }
    # redémarrage reporté à la fin de la file : plus proposé après la fermeture
    if ($Sync.RebootDeferred -and $head) { $more += 'Le redémarrage nécessaire ne sera pas proposé : redémarrer le poste plus tard.' }
    # recherches et analyses : sans conséquence, mais nommées si un avertissement est déjà affiché
    if ($head) {
        if ($Sync.OemRunning) { $more += 'La recherche des mises à jour constructeur sera interrompue.' }
        if ($Sync.WuSearching) { $more += 'La recherche des mises à jour Windows sera interrompue.' }
        if ($Sync.WgRunning) { $more += 'La recherche des mises à jour des logiciels sera interrompue.' }
        if ($TreeUI.Job) { $more += 'L''analyse de l''espace disque sera interrompue.' }
    }
    if (-not $head) { return $null }
    $head.Substring(0, 1).ToUpper() + $head.Substring(1) + $(if ($more.Count) { "`n`n" + ($more -join "`n") } else { '' })
}
$Window.Add_Closing({
    param($s, $e)
    # bouton Fermer = réduire dans la zone de notification (réglage de l'utilisateur) ; Quitter du menu de l'icône ferme
    # premier clic sur la croix, choix jamais fait pour ce compte : question posée juste après (hors de Closing)
    if (-not $Tray.CloseSet -and -not $Tray.Quit -and -not $Sync.ResetPending) {
        $e.Cancel = $true; [void]$Window.Dispatcher.BeginInvoke([Action]{ Request-CloseChoice }); return
    }
    if ($Tray.Close -and -not $Tray.Quit -and -not $Sync.ResetPending) {
        # Hide interdit pendant l'événement Closing : masquage juste après
        $e.Cancel = $true; [void]$Window.Dispatcher.BeginInvoke([Action]{ Hide-MainWindow }); return
    }
    $warn = Get-CloseWarning
    if ($warn -and -not (Confirm-Action $warn)) { $e.Cancel = $true; return }
    # actions en file jamais lancées : tracées (Journal et fichier) avant la fermeture
    try { Clear-RunQueue 'fermeture de l''application' } catch { Write-Ignored 'File d''attente' $_ }
    if ($Sync.Running) {
        $Sync.Cancel = $true
        try { [void]$Sync.PS.BeginStop($null, $null) } catch {}
    }
    $Timer.Stop()
    try { Save-TweakReference } catch { Write-Ignored 'Réglages de référence' $_ }
    Save-WindowPlacement 'Principale' $Window
    # fenêtres secondaires sans propriétaire : fermées explicitement
    foreach ($cw in @($TreeUI.Win, $SoftUI.Win, $MonUI.Win, $DupUI.Win, $EnvUI.Win, $LeftUI.Win, $AvUI.Win)) { if ($cw) { try { $cw.Close() } catch {} } }
    # processus d'aperçu de la webcam (test ouvert) : arrêté, tué s'il ne répond pas dans la demi-seconde
    try { [_OlivM.CamProxy]::Stop(500) } catch { Write-Ignored 'Aperçu de la webcam' $_ }
    # modification du pilote graphique coupée : redémarrage nécessaire noté quand même
    if ($BgJobs.ContainsKey('NvTweak')) { Save-GpuBoot }
    $Sync.InfoStop = $true
    $Sync.CleanScanStop = $true
    # arrêt non bloquant (Stop() attendait la fin d'un appel COM en cours, fenêtre figée à la fermeture)
    # commande du terminal (onglet Réseau) : processus arrêté avec ses enfants (ping -t...)
    if ($Sync.ShellPid) { try { [void]@(Stop-ProcTree $Sync.ShellPid) } catch { $null = $_ } }
    foreach ($k in @($BgJobs.Keys)) { try { [void]$BgJobs[$k].PS.BeginStop($null, $null) } catch {} }
    if ($Sync.ResetPending) { Complete-AppReset }
})

