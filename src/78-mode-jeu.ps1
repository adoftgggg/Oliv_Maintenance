# ---------- Mode jeu : retiré en 2.0 b32 (Olivier, 2026-12-21 : 4 de ses 6 réglages existent déjà dans les onglets
# - plan d'alimentation, planification GPU, précision de la souris, mode jeu de Windows -, SysMain et Windows Search se
# suspendent depuis Services, et la priorité des jeux du planificateur multimédia n'apporte rien sur un Windows récent).
# Reste ici la sortie propre d'un poste où le mode jeu était actif à la mise à jour (règle : rien n'est perdu) :
#  - mode-jeu.json présent (valeurs d'avant) : bandeau « Mode jeu encore actif » avec « Rétablir les réglages d'avant »,
#    restauration à l'identique (même code qu'avant), en tâche de fond ;
#  - ensuite, ou si le mode jeu n'était pas actif : raccourcis « Mode jeu ON / OFF » du Bureau créés par l'application
#    (cible : mode-jeu.ps1 du dossier Outils) et fichiers du mode jeu supprimés.
$GameFiles = @('mode-jeu.ps1', 'mode-jeu-poste.json', 'oliv_maintenance.ico')
$GameRestoreScript = @'
param([string]$UserRoot = 'HKCU:')
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils'; $sf = Join-Path $dir 'mode-jeu.json'
$gd = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
$ms = "$UserRoot\Control Panel\Mouse"; $gb = "$UserRoot\Software\Microsoft\GameBar"
$pc = "$env:windir\System32\powercfg.exe"
# planificateur multimédia (MMCSS) : bridage réseau pendant les lectures, part du processeur réservée, priorité des jeux
$mm = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; $mg = "$mm\Tasks\Games"
# powercfg : sortie d'erreur jamais transformée en erreur bloquante (Windows PowerShell 5.1 avec $ErrorActionPreference
# = 'Stop' arrêtait tout le script sur le 1er message de powercfg, ex. plan Performances optimales absent sur ce poste) ;
# réussite lue sur le code de retour
function Invoke-Pc([string[]]$A) { $ErrorActionPreference = 'Continue'; & $pc @A 2>&1 | Out-Null; $LASTEXITCODE }
function Set-V($P, $N, $V, $T) {
    if ($null -eq $V) { Remove-ItemProperty -LiteralPath $P -Name $N -ErrorAction SilentlyContinue; return }
    if (-not (Test-Path -LiteralPath $P)) { [void](New-Item -Path $P -Force) }
    Set-ItemProperty -LiteralPath $P -Name $N -Value $V -Type $T
}
function Set-Mouse([int]$T1, [int]$T2, [int]$Sp) {
    if (-not ('_OlivM.Mouse' -as [type])) {
        Add-Type -Namespace _OlivMJeu -Name Spi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint p, int[] v, uint f);'
        [void][_OlivMJeu.Spi]::SystemParametersInfo(4, 0, [int[]]@($T1, $T2, $Sp), 2)
    } else { [void][_OlivM.Mouse]::Apply($T1, $T2, $Sp) }
}
if (-not (Test-Path -LiteralPath $sf)) { return 'déjà désactivé' }
# valeurs d'avant illisibles (fichier vide ou corrompu) : rien n'est restauré. Avant, un fichier vide donnait des valeurs
# nulles et la restauration supprimait les réglages de la souris, du mode jeu de Windows et de la planification GPU
$b = $null; try { $b = Get-Content -LiteralPath $sf -Raw | ConvertFrom-Json } catch { $b = $null }
if (-not $b -or -not $b.Since) { throw "valeurs d'avant illisibles ($sf) : rien n'a été restauré. Réglages à remettre à la main, puis supprimer ce fichier pour désactiver le mode jeu." }
if (-not $b.NoPower -and $b.Plan) { [void](Invoke-Pc @('/setactive', $b.Plan)) }
if (-not $b.NoHags) { Set-V $gd 'HwSchMode' $b.HwSchMode 'DWord' }
Set-V $ms 'MouseSpeed' $b.MouseSpeed 'String'; Set-V $ms 'MouseThreshold1' $b.MouseThreshold1 'String'; Set-V $ms 'MouseThreshold2' $b.MouseThreshold2 'String'
$sp = $(if ($null -ne $b.MouseSpeed) { [int]$b.MouseSpeed } else { 1 }); $t1 = $(if ($null -ne $b.MouseThreshold1) { [int]$b.MouseThreshold1 } else { 6 }); $t2 = $(if ($null -ne $b.MouseThreshold2) { [int]$b.MouseThreshold2 } else { 10 })
Set-Mouse $t1 $t2 $sp
Set-V $gb 'AutoGameModeEnabled' $b.AutoGameModeEnabled 'DWord'
if ($b.PSObject.Properties['SystemResponsiveness']) {
    Set-V $mm 'NetworkThrottlingIndex' $b.NetworkThrottlingIndex 'DWord'; Set-V $mm 'SystemResponsiveness' $b.SystemResponsiveness 'DWord'
    Set-V $mg 'GPU Priority' $b.GpuPriority 'DWord'; Set-V $mg 'Priority' $b.Priority 'DWord'; Set-V $mg 'Scheduling Category' $b.SchedCat 'String'; Set-V $mg 'SFIO Priority' $b.SfioPriority 'String'
    foreach ($n in @($b.Stopped)) { try { Start-Service -Name $n -ErrorAction Stop } catch { $null = $_ } }
}
Remove-Item -LiteralPath $sf -Force
'désactivé : réglages d''avant restaurés' + $(if (-not $b.NoHags) { ' (planification GPU après redémarrage)' } else { '' })
'@
function Get-GameModeOn { Test-Path -LiteralPath (Join-Path $AppToolsDir 'mode-jeu.json') }
$GameUI = @{ Row = $null }
$GameJobScript = @'
$q = $Sync.GameReq
try { $m = & ([scriptblock]::Create($q.Script)) -UserRoot $q.Root; $Sync.GameRes = @{ Ok = $true; Msg = "$m" } }
catch { $Sync.GameRes = @{ Ok = $false; Msg = $_.Exception.Message } }
'@
# raccourcis du Bureau créés par l'application : .lnk dont la cible lance mode-jeu.ps1 du dossier Outils (jamais un autre)
function Get-GameShortcut {
    $dk = "$(Get-RegValue 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' 'Desktop')"
    $desk = $(if ($dk) { $dk -replace '(?i)%USERPROFILE%', $UserProfilePath } else { Join-Path $UserProfilePath 'Desktop' })
    $desk = [Environment]::ExpandEnvironmentVariables($desk)
    $f = @(foreach ($m in 'ON', 'OFF') { $x = Join-Path $desk ('Mode jeu {0}.lnk' -f $m); if (Test-Path -LiteralPath $x) { $x } })
    if (-not $f.Count) { return @() }
    $sh = New-Object -ComObject WScript.Shell
    try { @($f | Where-Object { "$($sh.CreateShortcut($_).Arguments)" -like ('*{0}*' -f (Join-Path $AppToolsDir 'mode-jeu.ps1')) }) }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sh) }
}
# raccourcis et fichiers du mode jeu supprimés (mode jeu inactif seulement : sinon les valeurs d'avant seraient perdues)
function Remove-GameLeftover {
    if (Get-GameModeOn) { return }
    foreach ($f in @(Get-GameShortcut)) { try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop; Write-FileLog "Mode jeu retiré : raccourci supprimé ($f)." 'APP' } catch { Write-Ignored 'Raccourci du mode jeu' $_ } }
    foreach ($n in $GameFiles) { $p = Join-Path $AppToolsDir $n; if (Test-Path -LiteralPath $p) { try { Remove-Item -LiteralPath $p -Force -ErrorAction Stop } catch { Write-Ignored 'Fichier du mode jeu' $_ } } }
}
# au démarrage : bandeau si le mode jeu est encore actif, sinon ménage
function Initialize-GameRemoval {
    if (-not (Get-GameModeOn)) { Remove-GameLeftover; return }
    if ($GameUI.Row -or -not $Ui.BgList) { return }
    $since = ''
    try { $since = ' depuis le {0:dd/MM à HH:mm}' -f [DateTime]::Parse((Get-Content -LiteralPath (Join-Path $AppToolsDir 'mode-jeu.json') -Raw | ConvertFrom-Json).Since) } catch { $since = '' }
    $n = New-NoticeRow 'Warn' 0xE7FC $null
    $n.Title.Text = "Mode jeu encore actif$since"
    $n.Sub.Text = 'Le mode jeu a été retiré de l''application : rétablir les réglages d''avant (plan d''alimentation, souris, services...)'
    $GameUI.Btn = Add-NoticeButton $n 'Rétablir les réglages d''avant' { Start-GameRestore } 'PrimaryBtn'
    $GameUI.Row = $n.Row; $GameUI.Sub = $n.Sub
    [void]$Ui.BgList.Children.Insert(0, $n.Row); $Ui.BgBar.Visibility = 'Visible'
}
function Start-GameRestore {
    if ($BgJobs.ContainsKey('Game')) { return }
    $root = $(if ($HkuSidOk) { "Registry::HKEY_USERS\$UserSid" } else { 'HKCU:' })
    $Sync.GameReq = @{ Script = $GameRestoreScript; Root = $root }; $Sync.GameRes = $null
    if ($GameUI.Btn) { $GameUI.Btn.IsEnabled = $false; $GameUI.Btn.Content = 'Rétablissement en cours...' }
    Start-BgJob 'Game' $GameJobScript
}
$BgJobDone['Game'] = {
    $r = $Sync.GameRes
    if ($r -and $r.Ok) {
        Write-UiLog "Mode jeu $($r.Msg)." 'OK'
        Add-SessionEvent 'Réglages' 'Mode jeu' "$($r.Msg)" 'ok'
        if ($GameUI.Row) { [void]$Ui.BgList.Children.Remove($GameUI.Row); $GameUI.Row = $null; Update-BgBarVisibility }
        Show-Toast 'Réglages d''avant le mode jeu rétablis'
        Remove-GameLeftover
    } else {
        $m = $(if ($r) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog "Mode jeu : $m" 'ERROR'; Show-Info "Mode jeu : rétablissement impossible.`n`n$m" 'Error'
        if ($GameUI.Btn) { $GameUI.Btn.IsEnabled = $true; $GameUI.Btn.Content = 'Rétablir les réglages d''avant' }
    }
    # lignes des réglages concernés relues (plan, HAGS, souris, mode jeu de Windows), référence mise à jour (changement voulu)
    foreach ($x in @($TweakRows | Where-Object { $_.Tweak -and $_.Tweak.Id -in $GameTweakIds })) {
        try { $v = Get-TweakValue $x.Tweak; if ("$v" -ne "$($x.Current)") { Complete-TweakChange $x $v $v } } catch { Write-Ignored 'Mode jeu (lecture des réglages)' $_ }
    }
    try { Update-TweakReference $GameTweakIds } catch { Write-Ignored 'Réglages de référence' $_ }
    Update-PendingBar
    # SysMain et Windows Search relancés : liste des services à relire
    try { Reset-SvcTskList } catch { Write-Ignored 'Services après le mode jeu' $_ }
}
