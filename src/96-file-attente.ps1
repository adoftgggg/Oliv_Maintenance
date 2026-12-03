# ---------- File d'attente des actions : pendant une tâche (mises à jour des logiciels, nettoyage...), les actions
# suivantes ne sont plus refusées mais mises en attente et lancées l'une après l'autre à la fin de la précédente.
# Éléments : Kind = 'Worker' (tâches du worker : Ids, Params, WuSel) ou 'Oem' (mises à jour constructeur : Ids) ; Label.
# Bandeau d'activité « File d'attente » (bouton Vider) ; vidée si la tâche en cours est interrompue ou arrêtée.
# Redémarrage : jamais pendant la chaîne. Demandé par un élément alors que la suite attend, il est reporté à la fin de toute
# la file ($Sync.RebootDeferred) ; un redémarrage programmé bloque la file (rien n'est lancé avant son annulation).
$RunQueue = [Collections.Generic.List[object]]::new()
$ChainLogs = @()
# signature de l'action lancée par Request-Run ou par la file : même demande refusée tant qu'elle tourne
$RunCur = @{ Sig = $null }
# mises à jour Windows / constructeur en cours ou en file d'attente : boutons d'installation grisés (pas de doublon)
function Test-WuInstallBusy { [bool](($Sync.Running -and @($Sync.Selected) -contains 'WuInstall') -or @($RunQueue | Where-Object { $_.Kind -eq 'Worker' -and @($_.Ids) -contains 'WuInstall' }).Count) }
function Test-OemInstallBusy { [bool]($Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst') -or @($RunQueue | Where-Object { $_.Kind -eq 'Oem' }).Count) }
function Test-RunBusy { [bool]($Sync.Running -or $Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst')) }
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
    if (-not (Test-RunBusy) -and -not $RunQueue.Count) {
        if ($Item.Kind -eq 'Oem' -and (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now))) {
            Show-Info ("Un redémarrage du poste est programmé à {0:HH:mm} : les mises à jour constructeur (BIOS, firmware) ne doivent pas être interrompues par un redémarrage.`n`nAnnuler d'abord le redémarrage programmé, puis relancer l'installation." -f $Sync.RebootAt) 'Warn'
            return $false
        }
        return (Start-RunItem $Item)
    }
    $RunQueue.Add($Item)
    Write-UiLog ("Mis en file d'attente : {0} (position {1}, lancé à la fin de ce qui est en cours)." -f $Item.Label, $RunQueue.Count) 'APP'
    Show-Toast ("En file d'attente : {0}" -f $Item.Label)
    Update-QueueInfo
    $true
}
function Start-RunItem([hashtable]$Item) {
    $RunCur.Sig = Get-RunSignature $Item
    if ($Item.Kind -eq 'Oem') {
        if ($Sync.OemRunning) { return $false }
        Start-OemInstall @($Item.Ids); return [bool]$Sync.OemInstalling
    }
    $Sync.Params = $(if ($Item.Params) { $Item.Params } else { @{} })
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
    $why = Get-DirectRunBlock ([bool]$Sync.Running) ([bool]($Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst'))) @($RunQueue | ForEach-Object { "$($_.Label)" })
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
    if ($it.Kind -eq 'Oem' -and $Sync.OemRunning) { Update-QueueInfo; return }
    $RunQueue.RemoveAt(0)
    Write-UiLog ("File d'attente : lancement de {0}." -f $it.Label) 'APP'
    if (-not (Start-RunItem $it)) {
        Write-UiLog ("File d'attente : {0} n'a pas pu démarrer." -f $it.Label) 'WARN'
        if (-not $RunQueue.Count -and -not (Test-RunBusy)) { Complete-RunChain }
    }
    Update-QueueInfo
}
# passage du minuteur (Watch-Oem) : élément suivant à lancer, ou fin de chaîne à traiter
function Test-QueueStep {
    if (Test-RunBusy) { return $false }
    if ($RunQueue.Count) { return -not (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now)) }
    [bool]($Sync.RebootDeferred -or $Sync.WuSearchDeferred -or $Script:ChainLogs.Count)
}
# fin de chaîne : journaux de la chaîne oubliés (pied de page remis en état si la suite n'a pas démarré), puis recherche
# Windows Update et redémarrage reportés pendant la chaîne
function Complete-RunChain {
    if ($Script:ChainLogs.Count) {
        $last = $Script:ChainLogs[-1]; $Script:ChainLogs = @()
        if ("$($Ui.StatusText.Text)".Contains('suite : ')) {
            $Ui.ProgressBar.IsIndeterminate = $false; $Ui.ProgressBar.Value = 100
            Set-RunInfoLog "$($last.Label) : terminé - journal : " $last.Path $Ui.StatusText
        }
    }
    if ($Sync.WuSearchDeferred) {
        $Sync.WuSearchDeferred = $false
        try { $Sync.WuOnline = $true; [void](Start-WuSearch); Start-DiagCollector } catch { Write-Ignored 'Recherche Windows Update après la chaîne' $_ }
    }
    if ($Sync.RebootDeferred) {
        $d = Get-DeferredReboot $Sync.RebootDeferred; $Sync.RebootDeferred = $null
        if ($Sync.RebootAt -and $Sync.RebootAt -gt [DateTime]::Now) { Write-UiLog ('Redémarrage du poste nécessaire : déjà programmé à {0:HH:mm}.' -f $Sync.RebootAt) 'APP'; return }
        Request-Reboot $d.Intro $d.Reason
    }
}
function Clear-RunQueue([string]$Why) {
    if (-not $RunQueue.Count) { return }
    Write-UiLog ("File d'attente vidée{0} : {1}." -f $(if ($Why) { " ($Why)" } else { '' }), (@($RunQueue | ForEach-Object { $_.Label }) -join ', ')) 'WARN'
    $RunQueue.Clear(); Update-QueueInfo
}
# file d'attente : actions qui ne seront pas lancées (interruption, fermeture), vide si la file est vide
function Get-QueueNote {
    if (-not $RunQueue.Count) { return '' }
    "Actions en file d'attente non lancées : {0}." -f (@($RunQueue | ForEach-Object { $_.Label }) -join ', ')
}
function Update-QueueInfo {
    try { Update-WuInstallButton; Update-OemInstallButton } catch { Write-Ignored 'Boutons d''installation' $_ }
    if (-not $RunQueue.Count) { Remove-BgActivity 'Queue'; return }
    $txt = "File d'attente : " + (@($RunQueue | ForEach-Object { $_.Label }) -join '  >  ')
    if (-not (Test-RunBusy) -and (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now))) { $txt += '  ·  en attente : redémarrage programmé à {0:HH:mm}, l''annuler pour continuer' -f $Sync.RebootAt }
    Set-BgActivity 'Queue' $txt 0 'Actions lancées automatiquement, dans cet ordre, à la fin de ce qui est en cours (jamais pendant un redémarrage programmé).' { if (Confirm-Action "Vider la file d'attente ?`n`nLes actions en attente ne seront pas lancées.") { Clear-RunQueue 'à la demande' } }
    $Activities['Queue'].Btn.Content = 'Vider la file'
}
# « Tout installer » : mises à jour Windows puis constructeur, l'une après l'autre (jamais en même temps : les pilotes
# constructeur passent aussi par Windows Update)
function Start-AllUpdateInstall {
    $wu = @($Sync.WuPending.Items | Where-Object { $_ -and $_.Id })
    $oem = @($Sync.OemResult.Items | Where-Object { $_ -and $_.Id })
    if (-not $wu.Count -and -not $oem.Count) { Show-Info 'Aucune mise à jour à installer : lancer d''abord « Tout rechercher ».'; return }
    $lines = @()
    if ($wu.Count) { $lines += "Windows Update ($($wu.Count)) :"; $lines += @($wu | ForEach-Object { '   ' + $_.Title }) }
    if ($oem.Count) { $lines += "Constructeur ($($oem.Count)) :"; $lines += @($oem | ForEach-Object { '   ' + $_.Title + $(if ($_.Version) { "  ·  version $($_.Version)" } else { '' }) }) }
    $n = $wu.Count + $oem.Count
    if (-not (Confirm-List ('Installer toutes les mises à jour ({0}) ?' -f $n) $lines 'Windows Update d''abord, puis constructeur. Un redémarrage peut être nécessaire : il est proposé à la fin de tout (jamais entre les deux). BIOS et firmware : sur un portable, brancher le secteur avant.' 'Tout installer' 'ActionBtn')) { return }
    if ($wu.Count) { [void](Request-Run @{ Kind = 'Worker'; Ids = @('WuInstall'); WuSel = @($wu | ForEach-Object { $_.Id }); Label = 'Mises à jour Windows' }) }
    if ($oem.Count) { [void](Request-Run @{ Kind = 'Oem'; Ids = @($oem | ForEach-Object { "$($_.Id)" }); Label = 'Mises à jour constructeur' }) }
}
function Update-AllInstallButton {
    if (-not $InfoUI.AllInstBtn) { return }
    $n = @($Sync.WuPending.Items | Where-Object { $_ -and $_.Id }).Count + @($Sync.OemResult.Items | Where-Object { $_ -and $_.Id }).Count
    $InfoUI.AllInstBtn.Content = $(if ($n) { "Tout installer ($n)" } else { 'Tout installer' })
    $busy = (Test-WuInstallBusy) -or (Test-OemInstallBusy)
    $InfoUI.AllInstBtn.IsEnabled = $n -gt 0 -and -not $Sync.WuSearching -and -not $Sync.OemRunning -and -not $busy
    $InfoUI.AllInstBtn.ToolTip = $(if ($busy) { 'Installation déjà en cours ou en attente' } else { 'Installe toutes les mises à jour trouvées : Windows Update d''abord, puis constructeur' })
}
