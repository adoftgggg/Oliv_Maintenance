# ---------- File d'attente des actions : pendant une tâche (mises à jour des logiciels, nettoyage...), les actions
# suivantes ne sont plus refusées mais mises en attente et lancées l'une après l'autre à la fin de la précédente.
# Éléments : Kind = 'Worker' (tâches du worker : Ids, Params, WuSel), 'Oem' (mises à jour constructeur : Ids) ou 'Job'
# (2.0.14, opération de fond Key de $BgJobs : analyse antivirus, BitLocker, DNS, langues, Windows 11... ; Go = fonction de
# lancement appelée avec Arg, Drop = fonction appelée si l'action est retirée de la file) ; Label.
# Bouton « File d'attente (N) » du pied de page ; vidée si la tâche en cours est interrompue ou arrêtée.
# Redémarrage : jamais pendant la chaîne. Demandé par un élément alors que la suite attend, il est reporté à la fin de toute
# la file ($Sync.RebootDeferred) ; un redémarrage programmé bloque la file (rien n'est lancé avant son annulation).
# rang de l'action en cours dans la chaîne (lancée directement, puis suites de la file) : barre et texte du bas sur
# l'ensemble, « Action 2/4 » (avant : « [1/1] » de l'action seule alors que d'autres attendaient)
$ChainState = @{ Started = 0 }
function Get-ChainPos { $k = [math]::Max(1, [int]$ChainState.Started); @{ K = $k; N = $k + $RunQueue.Count } }
function Get-ChainPrefix { $c = Get-ChainPos; $(if ($c.N -gt 1) { 'Action {0}/{1}  ·  ' -f $c.K, $c.N } else { '' }) }
# avancement de l'action en cours (0-100) ramené à la chaîne entière
function Get-ChainPct([double]$Pct) { $c = Get-ChainPos; 100 * (($c.K - 1) + [math]::Max([double]0, [math]::Min([double]100, $Pct)) / 100) / $c.N }
# mises à jour Windows / constructeur en cours ou en file d'attente : boutons d'installation grisés (pas de doublon)
function Test-WuInstallBusy { [bool](($Sync.Running -and @($Sync.Selected) -contains 'WuInstall') -or @($RunQueue | Where-Object { $_.Kind -eq 'Worker' -and @($_.Ids) -contains 'WuInstall' }).Count) }
function Test-OemInstallBusy { [bool]($Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst') -or @($RunQueue | Where-Object { $_.Kind -eq 'Oem' }).Count) }
function Test-RunBusy { [bool]($Sync.Running -or $Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst') -or (Get-RunJob)) }
# redémarrage programmé (ou en cours depuis moins de 5 min) : la file ne lance plus rien, une installation constructeur
# (BIOS, firmware) ne doit pas être coupée par le redémarrage
function Test-QueueBlocked($RebootAt, [DateTime]$Now) { [bool]($RebootAt -and [DateTime]$RebootAt -gt $Now.AddMinutes(-5)) }
# redémarrage demandé à la fin d'un élément : reporté si une action attend dans la file ou si une installation tourne
function Test-RebootDefer([int]$Queued, [bool]$Busy) { [bool]($Queued -gt 0 -or $Busy) }
# demandes de redémarrage reportées regroupées en une seule question (raisons distinctes, une par ligne)
function Get-DeferredReboot($List) {
    $l = @($List | Where-Object { $_ -and $_.Intro })
    $intro = @($l | ForEach-Object { "$($_.Intro)" } | Select-Object -Unique) -join "`n"
    $why = @($l | ForEach-Object { "$($_.Reason)" } | Where-Object { $_ } | Select-Object -Unique)
    @{ Intro = $intro; Reason = $(if ($why.Count -eq 1) { $why[0] } elseif ($why.Count) { 'pour finaliser les mises à jour et les modifications en attente' } else { 'pour finaliser les mises à jour' }) }
}
# texte stable d'une valeur (tables aux clés triées) : deux demandes identiques donnent toujours la même signature
function ConvertTo-RunKey($Value) {
    if ($null -eq $Value) { return '' }
    if ($Value -is [Collections.IDictionary]) { return '{' + (@($Value.Keys | Sort-Object { "$_" } | ForEach-Object { "$_=" + (ConvertTo-RunKey $Value[$_]) }) -join ';') + '}' }
    if ($Value -is [Collections.IEnumerable] -and $Value -isnot [string]) { return '[' + (@($Value | ForEach-Object { ConvertTo-RunKey $_ }) -join ',') + ']' }
    "$Value"
}
function Get-RunSignature([hashtable]$Item) { ConvertTo-RunKey @{ Kind = "$($Item.Kind)"; Ids = @($Item.Ids); Params = $Item.Params; WuSel = $Item.WuSel } }
# doublon : 'run' (même action en cours), 'queue' (déjà en file), '' sinon
function Get-RunDuplicate([string]$Sig, [string[]]$Queued, [string]$Current) {
    if ($Current -and $Sig -eq $Current) { return 'run' }
    if (@($Queued) -contains $Sig) { return 'queue' }
    ''
}
# action demandée : lancée tout de suite si rien ne tourne (et file vide), sinon ajoutée à la file ; doublon refusé
function Request-Run([hashtable]$Item) {
    $dup = Get-RunDuplicate (Get-RunSignature $Item) @($RunQueue | ForEach-Object { Get-RunSignature $_ }) $(if (Test-RunBusy) { $RunCur.Sig } else { '' })
    if ($dup) {
        Show-Toast $(if ($dup -eq 'run') { 'Déjà en cours : {0}' -f $Item.Label } else { 'Déjà en file d''attente : {0}' -f $Item.Label }) $false
        return $false
    }
    # recherche constructeur en cours : installation mise en file, lancée à sa fin (avant : refusée sans rien dire)
    $wait = $Sync.OemRunning -and ($Item.Kind -eq 'Oem' -or $Item.Key -eq 'OemTool')
    if (-not (Test-RunBusy) -and -not $RunQueue.Count -and -not $wait) {
        if (($Item.Kind -eq 'Oem' -or "$($Item.Key)" -in 'W11', 'OemTool', 'NvTweak', 'WinLang', 'OffLang') -and (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now))) {
            Show-Info ("Un redémarrage du poste est programmé à {0:HH:mm} : cette action ne doit pas être interrompue par un redémarrage.`n`n{1}`n`nAnnuler d'abord le redémarrage programmé, puis la relancer." -f $Sync.RebootAt, $Item.Label) 'Warn'
            return $false
        }
        # nouvelle chaîne (rien en cours, file vide)
        $ChainState.Started = 0
        return (Start-RunItem $Item)
    }
    $RunQueue.Add($Item)
    Write-UiLog ("En file d'attente : {0} (position {1}, lancement à la fin de ce qui est en cours)." -f $Item.Label, $RunQueue.Count) 'APP'
    Show-Toast ("En file d'attente : {0}" -f $Item.Label)
    Update-QueueInfo
    $true
}
# tâche simple du worker (dépannage, rapports...) : lancée tout de suite, ou mise en file d'attente pendant une autre tâche
function Request-Task([string]$Id) { [void](Request-Run @{ Kind = 'Worker'; Ids = @($Id); Params = @{}; Label = "$($TaskLabels[$Id])" }) }
function Start-RunItem([hashtable]$Item) {
    $RunCur.Sig = Get-RunSignature $Item; $RunCur.Upd = [bool]$Item.Upd; $RunCur.Label = "$($Item.Label)"; $RunCur.Job = ''
    $ChainState.Started++
    if ($Item.Kind -eq 'Job') {
        # clé posée avant le lancement : la première ligne affichée porte déjà son rang
        $RunCur.Job = "$($Item.Key)"; & $Item.Go $Item.Arg
        return $BgJobs.ContainsKey("$($Item.Key)")
    }
    if ($Item.Kind -eq 'Oem') {
        if ($Sync.OemRunning) { return $false }
        $Sync.GpuOpt = $Item.Gpu; Start-OemInstall @($Item.Ids); return [bool]$Sync.OemInstalling
    }
    $Sync.Params = $(if ($Item.Params) { $Item.Params } else { @{} })
    # suivi de la dernière analyse / réparation (DISM, SFC, CHKDSK) porté par l'élément de la file
    $Sync.RepairRun = $(if ($Item.Repair) { $Item.Repair } else { $null })
    if ($Item.ContainsKey('WuSel')) { $Sync.WuSel = @($Item.WuSel) }
    Start-Worker @($Item.Ids) -Queued
}
# lancement direct (boutons qui appellent Start-Worker sans passer par la file) : motif du refus, vide si possible
function Get-DirectRunBlock([bool]$Running, [bool]$OemBusy, [string[]]$Queued) {
    if ($Running) { return 'Une tâche est déjà en cours. Relancer une fois terminée.' }
    if ($OemBusy) { return "Installation des mises à jour constructeur en cours (pilotes, BIOS, firmware) : rien d'autre n'est lancé en même temps.`n`nRelancer une fois l'installation terminée." }
    if (@($Queued).Count) { return ("Des actions attendent dans la file d'attente : {0}.`n`nRelancer une fois la file terminée (ou la vider)." -f (@($Queued) -join ', ')) }
    ''
}
# refus affiché à l'utilisateur ; vrai si le lancement direct est possible
function Test-DirectRunAllowed {
    $why = Get-DirectRunBlock ([bool]($Sync.Running -or (Get-RunJob))) ([bool]($Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst'))) @($RunQueue | ForEach-Object { "$($_.Label)" })
    if (-not $why) { return $true }
    Show-Info $why 'Warn'
    $false
}
# suivante de la file : appelée à la fin d'une tâche du worker, d'une installation constructeur ou d'une recherche
# constructeur ; file vide et rien en cours : fin de chaîne (Complete-RunChain)
function Start-NextQueued {
    if (Test-RunBusy) { Update-QueueInfo; return }
    if (-not $RunQueue.Count) { Complete-RunChain; Update-QueueInfo; return }
    if (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now)) { Update-QueueInfo; return }
    $it = $RunQueue[0]
    # constructeur (mises à jour, outil) : attend la fin de la recherche en cours, dit dans le pied de page
    if (($it.Kind -eq 'Oem' -or $it.Key -eq 'OemTool') -and $Sync.OemRunning) { $Ui.StatusText.Text = "$($it.Label) : en attente de la fin de la recherche constructeur"; $Ui.ProgressBar.IsIndeterminate = $true; Update-QueueInfo; return }
    $RunQueue.RemoveAt(0)
    Write-UiLog ("File d'attente : lancement de {0}." -f $it.Label) 'APP'
    # lancement en erreur : dit au Journal, et l'action rend la main à ses boutons (Drop)
    $ok = $false; try { $ok = Start-RunItem $it } catch { Write-UiLog ("File d'attente : {0} - {1}" -f $it.Label, $_.Exception.Message) 'ERROR'; if ($it.Drop) { try { & $it.Drop } catch { Write-Ignored 'Retrait de la file' $_ } } }
    if (-not $ok) {
        Write-UiLog ("File d'attente : {0} n'a pas pu démarrer." -f $it.Label) 'WARN'
        if (-not $RunQueue.Count -and -not (Test-RunBusy)) { Complete-RunChain }
    }
    Update-QueueInfo
}
# passage du minuteur (Watch-Oem) : élément suivant à lancer, ou fin de chaîne à traiter
function Test-QueueStep {
    if (Test-RunBusy) { return $false }
    if ($RunQueue.Count) { return -not (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now)) }
    [bool]($Sync.RebootDeferred -or $Sync.WuSearchDeferred)
}
# fin de chaîne : recherche
# Windows Update et redémarrage reportés pendant la chaîne
function Complete-RunChain {
    $ChainState.Started = 0
    if ($Sync.WuSearchDeferred) {
        $Sync.WuSearchDeferred = $false
        try { $Sync.WuOnline = $true; [void](Start-WuSearch); Start-DiagCollector } catch { Write-Ignored 'Recherche Windows Update après la chaîne' $_ }
    }
    if ($Sync.RebootDeferred) {
        $d = Get-DeferredReboot $Sync.RebootDeferred; $Sync.RebootDeferred = $null
        if ($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now) { Write-UiLog ('Redémarrage du poste nécessaire : déjà programmé à {0:HH:mm}.' -f $Sync.RebootAt) 'APP'; return }
        # hors du passage du minuteur : la question ouverte dedans l'arrêtait (journal et avancements figés jusqu'à la réponse)
        Invoke-OutOfTick { param($a) Request-Reboot $a.I $a.R } @{ I = $d.Intro; R = $d.Reason }
    }
}
function Clear-RunQueue([string]$Why) {
    if (-not $RunQueue.Count) { return }
    Write-UiLog ("File d'attente vidée{0} : {1}." -f $(if ($Why) { " ($Why)" } else { '' }), (@($RunQueue | ForEach-Object { $_.Label }) -join ', ')) 'WARN'
    $gone = @($RunQueue); $RunQueue.Clear()
    foreach ($it in $gone) { if ($it.Drop) { try { & $it.Drop } catch { Write-Ignored 'Retrait de la file' $_ } } }
    Update-QueueInfo
}
# file d'attente : actions qui ne seront pas lancées (interruption, fermeture), vide si la file est vide
function Get-QueueNote {
    if (-not $RunQueue.Count) { return '' }
    "Actions en file d'attente non lancées : {0}." -f (@($RunQueue | ForEach-Object { $_.Label }) -join ', ')
}
function Update-QueueInfo {
    try { Update-WuInstallButton; Update-OemInstallButton } catch { Write-Ignored 'Boutons d''installation' $_ }
    if ($QueueUI.Win) { Update-QueueWindow }
    # ligne à part seulement quand la file est arrêtée par un redémarrage programmé ; sinon bouton « File d'attente (N) »
    if (-not $RunQueue.Count -or (Test-RunBusy) -or -not (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now))) { Remove-BgActivity 'Queue'; Update-Footer; return }
    $txt = "File d'attente : " + (@($RunQueue | ForEach-Object { $_.Label }) -join '  >  ') + ('  ·  en attente : redémarrage programmé à {0:HH:mm}, l''annuler pour continuer' -f $Sync.RebootAt)
    Set-BgActivity 'Queue' $txt ([double]::NaN) 'Clic : voir la file, retirer ou réordonner les actions. Lancées automatiquement, dans cet ordre, à la fin de ce qui est en cours (jamais pendant un redémarrage programmé).' { Show-QueueWindow }
    $a = $Activities['Queue']; $a.Btn.Content = 'Gérer la file'
    if (-not $a.Click) { $a.Click = $true; $a.Row.Cursor = [Windows.Input.Cursors]::Hand; $a.Row.Add_MouseLeftButtonUp({ param($s, $e) if ($e.OriginalSource -isnot [Windows.Controls.Button]) { Show-QueueWindow } }) }
}
# Fenêtre de la file d'attente : action en cours (non modifiable), puis actions en attente dans leur ordre de lancement,
# chacune montée / descendue / retirée à la volée ; Vider la file. Mise à jour en direct (élément lancé, ajouté).
$QueueUI = @{ Win = $null; Sig = '' }
$ActivityNames = @{ WuSearch = 'recherche Windows Update'; OemSearch = 'recherche des mises à jour constructeur'; UpdDl = 'téléchargement de la nouvelle version de l''application'; BitLocker = 'chiffrement BitLocker (fait par Windows)' }
function Show-QueueWindow {
    if ($QueueUI.Win) { $QueueUI.Win.Activate(); return }
    $sp = [Windows.Controls.StackPanel]::new(); $QueueUI.Body = $sp
    $QueueUI.Sig = ''; Update-QueueWindow
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromSeconds(1); $t.Add_Tick({ Update-QueueWindow }); $QueueUI.Timer = $t; $t.Start()
    [void](Show-Dialog "File d'attente`n`nActions lancées l'une après l'autre, dans cet ordre, à la fin de ce qui est en cours." 'Info' @(@{ T = 'Vider la file'; V = 'clear'; S = 'WarnBtn'; K = 'QClear' }, @{ T = 'Fermer'; V = 'x'; C = $true }) $null $null 680 $sp { param($w, $b) $QueueUI.Win = $w; foreach ($c in $b.Children) { if ($c.Name -eq 'QClear') { $c.IsCancel = $false; $c.Tag = @{ V = 'clear'; R = @{ V = $null }; W = ([pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Close -Value { } -PassThru) }; $c.Add_Click({ param($s, $e) if ($RunQueue.Count -and (Confirm-Action "Vider la file d'attente ?`n`nLes actions en attente ne seront pas lancées.")) { Clear-RunQueue 'à la demande' } }) } } })
    $t.Stop(); $QueueUI.Win = $null; $QueueUI.Timer = $null
    if ($sp.Parent) { $sp.Parent.Content = $null }
}
function Update-QueueWindow {
    $b = $QueueUI.Body; if (-not $b) { return }
    $cur = $(if ($Sync.Running) { (@($Sync.Selected) | ForEach-Object { $Sync.Labels[$_] }) -join ', ' } elseif ($Sync.OemInstalling) { 'Mises à jour constructeur' } elseif (Get-RunJob) { $RunCur.Label } else { '' })
    # ce qui tourne en même temps sans passer par la file (recherches, téléchargement de l'application, chiffrement par Windows)
    $also = @($Activities.Keys | Where-Object { $ActivityNames[$_] -and $_ -ne (Get-RunJob) })
    $sig = $cur + '|' + (@($also | ForEach-Object { '{0}{1}' -f $_, [bool]$Activities[$_].Btn.Tag }) -join ',') + '|' + (@($RunQueue | ForEach-Object { Get-RunSignature $_ }) -join '|')
    if ($sig -eq $QueueUI.Sig) { return }
    $QueueUI.Sig = $sig; $b.Children.Clear()
    $h = New-Text $(if ($cur) { "En cours : $cur" } else { 'Rien en cours' }); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 0 0 10; $h.TextWrapping = 'Wrap'; [void]$b.Children.Add($h)
    foreach ($k in $also) {
        $row = [Windows.Controls.DockPanel]::new(); $row.Margin = New-Thickness 0 0 0 8
        if ($Activities[$k].Btn.Tag) {
            $bt = New-Button 'Interrompre'; $bt.Tag = $k; [Windows.Controls.DockPanel]::SetDock($bt, 'Right')
            $bt.Add_Click({ param($s, $e) $a = $Activities["$($s.Tag)"]; if ($a -and $a.Btn.Tag) { & $a.Btn.Tag; $s.IsEnabled = $false } }); [void]$row.Children.Add($bt)
        }
        $tx = New-Text ('Aussi en cours : ' + $ActivityNames[$k]); $tx.VerticalAlignment = 'Center'; $tx.TextWrapping = 'Wrap'; [void]$row.Children.Add($tx); [void]$b.Children.Add($row)
    }
    if (-not $RunQueue.Count) { $e = New-Text 'File d''attente vide.' 'Muted'; [void]$b.Children.Add($e); return }
    for ($i = 0; $i -lt $RunQueue.Count; $i++) {
        $it = $RunQueue[$i]
        # ligne glissable (poignée à gauche, toute la ligne déplaçable) ; dépôt sur une autre ligne = prend sa place
        $bd = [Windows.Controls.Border]::new(); $bd.Padding = New-Thickness 8 6 6 6; $bd.Margin = New-Thickness 0 2 0 2; $bd.CornerRadius = [Windows.CornerRadius]::new(6); $bd.BorderThickness = New-Thickness 1 1 1 1
        $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
        $bd.AllowDrop = $true; $bd.Tag = $i; $bd.Cursor = [Windows.Input.Cursors]::SizeAll; $bd.ToolTip = 'Faire glisser pour changer l''ordre'
        $row = [Windows.Controls.DockPanel]::new(); $bd.Child = $row
        $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; $bp.VerticalAlignment = 'Center'; [Windows.Controls.DockPanel]::SetDock($bp, 'Right')
        foreach ($x in @(@(0xE70E, 'Monter', -1, ($i -gt 0)), @(0xE70D, 'Descendre', 1, ($i -lt $RunQueue.Count - 1)), @(0xE711, 'Retirer de la file', 0, $true))) {
            $bt = [Windows.Controls.Button]::new(); $bt.Content = [string][char]$x[0]; $bt.Style = $Window.FindResource($(if ($x[2] -eq 0) { 'CloseBtn' } else { 'IconBtn' })); $bt.Width = 36; $bt.Height = 32; $bt.Margin = New-Thickness 4 0 0 0; $bt.ToolTip = $x[1]; $bt.IsEnabled = $x[3]; $bt.Cursor = [Windows.Input.Cursors]::Arrow
            $bt.Tag = @{ I = $i; D = $x[2] }
            $bt.Add_Click({ param($s, $e) Edit-RunQueue $s.Tag.I $s.Tag.D })
            [void]$bp.Children.Add($bt)
        }
        $gr = New-Text ([string][char]0xE76F); $gr.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $gr.VerticalAlignment = 'Center'; $gr.Margin = New-Thickness 0 0 10 0; $gr.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush'); [Windows.Controls.DockPanel]::SetDock($gr, 'Left')
        $tx = New-Text ('{0}.  {1}' -f ($i + 1), $it.Label); $tx.VerticalAlignment = 'Center'; $tx.TextWrapping = 'Wrap'
        [void]$row.Children.Add($bp); [void]$row.Children.Add($gr); [void]$row.Children.Add($tx)
        $bd.Add_PreviewMouseLeftButtonDown({ param($s, $e) $QueueUI.DragFrom = [int]$s.Tag; $QueueUI.DragPt = $e.GetPosition($s) })
        $bd.Add_PreviewMouseMove({ param($s, $e)
            if ($e.LeftButton -ne 'Pressed' -or $null -eq $QueueUI.DragFrom -or $e.OriginalSource -is [Windows.Controls.Button]) { return }
            $p = $e.GetPosition($s); if ([math]::Abs($p.Y - $QueueUI.DragPt.Y) -lt 4 -and [math]::Abs($p.X - $QueueUI.DragPt.X) -lt 4) { return }
            $s.Opacity = 0.5
            try { [void][Windows.DragDrop]::DoDragDrop($s, [string]$QueueUI.DragFrom, [Windows.DragDropEffects]::Move) } finally { $s.Opacity = 1; $QueueUI.DragFrom = $null }
        })
        $bd.Add_DragOver({ param($s, $e) $e.Effects = [Windows.DragDropEffects]::Move; $s.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush'); $e.Handled = $true })
        $bd.Add_DragLeave({ param($s, $e) $s.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') })
        $bd.Add_Drop({ param($s, $e)
            $s.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
            $from = -1; if (-not [int]::TryParse("$($e.Data.GetData([string]))", [ref]$from)) { return }
            Move-RunQueueItem $from ([int]$s.Tag)
        })
        [void]$b.Children.Add($bd)
    }
}
function Move-RunQueueItem([int]$From, [int]$To) {
    if ($From -eq $To -or $From -lt 0 -or $To -lt 0 -or $From -ge $RunQueue.Count -or $To -ge $RunQueue.Count) { return }
    $it = $RunQueue[$From]; $RunQueue.RemoveAt($From); $RunQueue.Insert($To, $it)
    Write-UiLog ("File d'attente : « {0} » passe en position {1}." -f $it.Label, ($To + 1)) 'APP'
    Update-QueueInfo; Update-QueueWindow
}
# file modifiée à la volée : $Dir -1 monte, 1 descend, 0 retire
function Edit-RunQueue([int]$Index, [int]$Dir) {
    if ($Index -lt 0 -or $Index -ge $RunQueue.Count) { return }
    $it = $RunQueue[$Index]
    if ($Dir -eq 0) {
        $RunQueue.RemoveAt($Index); if ($it.Drop) { try { & $it.Drop } catch { Write-Ignored 'Retrait de la file' $_ } }
        Write-UiLog ("Retrait de la file d'attente : {0}." -f $it.Label) 'APP'; Show-Toast ('Retrait de la file : {0}' -f $it.Label)
    } else {
        $j = $Index + $Dir; if ($j -lt 0 -or $j -ge $RunQueue.Count) { return }
        $RunQueue.RemoveAt($Index); $RunQueue.Insert($j, $it)
        Write-UiLog ("File d'attente : « {0} » passe en position {1}." -f $it.Label, ($j + 1)) 'APP'
    }
    Update-QueueInfo; Update-QueueWindow
}
