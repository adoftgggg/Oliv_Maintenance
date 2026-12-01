# ---------- File d'attente des actions : pendant une tâche (mises à jour des logiciels, nettoyage...), les actions
# suivantes ne sont plus refusées mais mises en attente et lancées l'une après l'autre à la fin de la précédente.
# Éléments : Kind = 'Worker' (tâches du worker : Ids, Params, WuSel) ou 'Oem' (mises à jour constructeur : Ids) ; Label.
# Bandeau d'activité « File d'attente » (bouton Vider) ; vidée si la tâche en cours est interrompue.
$RunQueue = [Collections.Generic.List[object]]::new()
$ChainLogs = @()
# mises à jour Windows / constructeur en cours ou en file d'attente : boutons d'installation grisés (pas de doublon)
function Test-WuInstallBusy { [bool](($Sync.Running -and @($Sync.Selected) -contains 'WuInstall') -or @($RunQueue | Where-Object { $_.Kind -eq 'Worker' -and @($_.Ids) -contains 'WuInstall' }).Count) }
function Test-OemInstallBusy { [bool]($Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst') -or @($RunQueue | Where-Object { $_.Kind -eq 'Oem' }).Count) }
function Test-RunBusy { [bool]($Sync.Running -or $Sync.OemInstalling -or $BgJobs.ContainsKey('OemInst')) }
# action demandée : lancée tout de suite si rien ne tourne (et file vide), sinon ajoutée à la file
function Request-Run([hashtable]$Item) {
    if (-not (Test-RunBusy) -and -not $RunQueue.Count) { return (Start-RunItem $Item) }
    $RunQueue.Add($Item)
    Write-UiLog ("Mis en file d'attente : {0} (position {1}, lancé à la fin de ce qui est en cours)." -f $Item.Label, $RunQueue.Count) 'APP'
    Show-Toast ("En file d'attente : {0}" -f $Item.Label)
    Update-QueueInfo
    $true
}
function Start-RunItem([hashtable]$Item) {
    if ($Item.Kind -eq 'Oem') {
        if ($Sync.OemRunning) { return $false }
        Start-OemInstall @($Item.Ids); return [bool]$Sync.OemInstalling
    }
    $Sync.Params = $(if ($Item.Params) { $Item.Params } else { @{} })
    if ($Item.ContainsKey('WuSel')) { $Sync.WuSel = @($Item.WuSel) }
    Start-Worker @($Item.Ids)
}
# suivante de la file : appelée à la fin d'une tâche du worker, d'une installation constructeur ou d'une recherche constructeur
function Start-NextQueued {
    if (-not $RunQueue.Count -or (Test-RunBusy)) { Update-QueueInfo; return }
    $it = $RunQueue[0]
    if ($it.Kind -eq 'Oem' -and $Sync.OemRunning) { Update-QueueInfo; return }
    $RunQueue.RemoveAt(0)
    Write-UiLog ("File d'attente : lancement de {0}." -f $it.Label) 'APP'
    if (-not (Start-RunItem $it)) { Write-UiLog ("File d'attente : {0} n'a pas pu démarrer." -f $it.Label) 'WARN' }
    Update-QueueInfo
}
function Clear-RunQueue([string]$Why) {
    if (-not $RunQueue.Count) { return }
    Write-UiLog ("File d'attente vidée{0} : {1}." -f $(if ($Why) { " ($Why)" } else { '' }), (@($RunQueue | ForEach-Object { $_.Label }) -join ', ')) 'WARN'
    $RunQueue.Clear(); Update-QueueInfo
}
function Update-QueueInfo {
    try { Update-WuInstallButton; Update-OemInstallButton } catch { Write-Ignored 'Boutons d''installation' $_ }
    if (-not $RunQueue.Count) { Remove-BgActivity 'Queue'; return }
    $txt = "File d'attente : " + (@($RunQueue | ForEach-Object { $_.Label }) -join '  >  ')
    Set-BgActivity 'Queue' $txt 0 'Actions lancées automatiquement, dans cet ordre, à la fin de ce qui est en cours.' { if (Confirm-Action "Vider la file d'attente ?`n`nLes actions en attente ne seront pas lancées.") { Clear-RunQueue 'à la demande' } }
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
    if (-not (Confirm-List ('Installer toutes les mises à jour ({0}) ?' -f $n) $lines 'Windows Update d''abord, puis constructeur. Un redémarrage peut être nécessaire à la fin. BIOS et firmware : sur un portable, brancher le secteur avant.' 'Tout installer' 'ActionBtn')) { return }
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
