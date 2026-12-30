# ---------- Zone de notification et bouton Fermer : réglages propres à chaque compte
# Registre de l'utilisateur ciblé (HKCU\Software\Oliv_Maintenance\Maintenance) :
#   ReduireZoneNotification = 1 : réduire masque la fenêtre, icône dans la zone de notification
#   FermerReduit            = 1 : le bouton Fermer réduit dans la zone de notification ; Quitter (clic droit sur l'icône) ferme
#                             absente : choix demandé au premier clic sur la croix (Request-CloseChoice), modifiable ensuite
#                             dans Paramètres > Général > Démarrage
#   OuvertureSession        = 1 / 0 : choix fait pour l'ouverture de session ; absente : activée au prochain lancement
#   Statistiques            = 0 : statistiques d'utilisation désactivées (actives par défaut)
# Fenêtre masquée par Hide() : boucle de messages Dispatcher.Run (99-demarrage), pas ShowDialog.
$TrayKey = 'HKCU\Software\Oliv_Maintenance\Maintenance'
$Tray = @{ StartMin = $false; Min = $false; Close = $false; CloseSet = $false; Quit = $false; Hidden = $false; Tip = $false; LastState = 'Normal'; Stats = $true }
$AutoTaskName = 'Maintenance - ouverture de session ' + ($(if ($HkuSidOk) { $UserName } else { [Security.Principal.WindowsIdentity]::GetCurrent().Name }) -replace '[\\/:*?"<>|]', '_')

function Read-TraySetting {
    $k = Open-RegKey $TrayKey
    if (-not $k) { return }
    try {
        $Tray.Min = [int]$k.GetValue('ReduireZoneNotification', 0) -eq 1
        $Tray.StartMin = [int]$k.GetValue('DemarrageReduit', 0) -eq 1
        $Tray.Stats = [int]$k.GetValue('Statistiques', 1) -ne 0
        $c = $k.GetValue('FermerReduit', $null)
        $Tray.CloseSet = $null -ne $c; $Tray.Close = $Tray.CloseSet -and [int]$c -eq 1
    } finally { $k.Close() }
}
function Save-TraySetting {
    $k = Open-RegKey $TrayKey $true $true
    try {
        $k.SetValue('ReduireZoneNotification', [int]$Tray.Min, [Microsoft.Win32.RegistryValueKind]::DWord)
        $k.SetValue('DemarrageReduit', [int]$Tray.StartMin, [Microsoft.Win32.RegistryValueKind]::DWord)
        $k.SetValue('Statistiques', [int]$Tray.Stats, [Microsoft.Win32.RegistryValueKind]::DWord)
        if ($Tray.CloseSet) { $k.SetValue('FermerReduit', [int]$Tray.Close, [Microsoft.Win32.RegistryValueKind]::DWord) }
    } finally { $k.Close() }
    # icône présente dès qu'un des deux réglages est actif (sinon seulement pour les notifications de fin de tâche)
    if ($Tray.Min -or $Tray.Close) { [void](Initialize-AppNotifier) }
}

function Show-MainWindow {
    # ShowActivated toujours vrai : faux avec une fenêtre agrandie, WPF refuse l'affichage (InvalidOperationException)
    $Window.ShowActivated = $true
    if (-not $Window.IsVisible) { $Window.Show() }
    if ($Window.WindowState -eq 'Minimized') { $Window.WindowState = $Tray.LastState }
    $Tray.Hidden = $false
    # premier plan : Activate seul peut être refusé par Windows (verrou de premier plan) ; Topmost bref en secours
    if (-not $Window.Activate()) { $Window.Topmost = $true; $Window.Topmost = $false; [void]$Window.Activate() }
}
function Hide-MainWindow {
    if (-not (Initialize-AppNotifier)) { $Window.WindowState = 'Minimized'; return }
    $Window.Hide(); $Tray.Hidden = $true
    if (-not $Tray.Tip) {
        $Tray.Tip = $true
        try { $script:Notif.ShowBalloonTip(5000, 'Oliv_Maintenance', 'L''application reste ouverte dans la zone de notification. Clic sur l''icône pour l''afficher, clic droit > Quitter pour la fermer.', [System.Windows.Forms.ToolTipIcon]::Info) } catch { Write-Ignored 'Notification Windows' $_ }
    }
}
# Premier clic sur la croix (choix jamais fait pour ce compte) : réduire dans la zone de notification ou fermer,
# choix enregistré puis appliqué ; Annuler = rien. Appelé hors de l'événement Closing (Hide / Close interdits dedans).
function Request-CloseChoice {
    $msg = "Que faire quand vous cliquez sur la croix ?`n`nRéduire : Oliv_Maintenance reste ouvert dans la zone de notification, près de l'horloge (clic droit sur l'icône > Quitter pour le fermer).`n`nChoix modifiable ensuite dans Paramètres > Général > Fenêtre et zone de notification > Bouton Fermer."
    $v = Show-Dialog $msg 'Question' @(@{ T = 'Annuler'; V = 'Cancel'; C = $true }, @{ T = 'Réduire dans la zone de notification'; V = 'Tray' }, @{ T = 'Fermer l''application'; V = 'Close'; S = 'PrimaryBtn'; D = $true })
    if ($v -notin 'Tray', 'Close') { return }
    $Tray.Close = $v -eq 'Tray'; $Tray.CloseSet = $true
    try { Save-TraySetting } catch { Write-UiLog "Bouton Fermer : $($_.Exception.Message)" 'ERROR' }
    if ($SetUI.TrayClose) { foreach ($b in $SetUI.TrayClose) { $b.Tag = $(if ($b.DataContext -eq $v) { 'on' } else { '' }) } }
    Write-UiLog $(if ($Tray.Close) { 'Bouton Fermer : réduit dans la zone de notification (modifiable dans Paramètres).' } else { 'Bouton Fermer : ferme l''application (modifiable dans Paramètres).' }) 'APP'
    if ($Tray.Close) { Hide-MainWindow }
    else { $Tray.Quit = $true; $Window.Close(); if ($Window.IsVisible) { $Tray.Quit = $false } }
}
# Quitter (menu de l'icône) : fenêtre jamais affichée (rien lancé) = arrêt direct ;
# sinon fenêtre ramenée puis fermée normalement (avertissement si une tâche tourne, position enregistrée)
function Exit-FromTray {
    if (-not $Sync.Started -and -not $Window.IsVisible) { Exit-App 0 }
    $Tray.Quit = $true
    Show-MainWindow
    $Window.Close()
    if ($Window.IsVisible) { $Tray.Quit = $false }
}

# ---------- Lancement à l'ouverture de session, raccourci du menu Démarrer, épinglage
# Exe stable : copie de l'exe en cours dans C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe (écriture réservée aux
# administrateurs) ; tâche planifiée et raccourcis pointent dessus, sans dépendre du nom versionné de l'exe téléchargé.
# Tâche \Oliv_Maintenance\<nom> : déclencheur ouverture de session du compte ciblé (10 s après), droits les plus élevés
# (pas d'invite UAC au démarrage), action = exe stable.
$StableExe = Join-Path $env:ProgramData 'Oliv_Maintenance\Oliv_Maintenance.exe'
$StartLnk = Join-Path $UserProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Oliv_Maintenance.lnk'
# L'exe en cours est souvent dans un dossier modifiable sans élévation (Téléchargements) et n'est plus verrouillé (le
# lanceur se termine aussitôt) : copié d'abord dans le dossier protégé, sa copie n'est retenue que si son empreinte est
# celle que le lanceur a calculée sur sa propre image au démarrage ($env:_OLIVM_EXE_SHA256). Fichier remplacé entre-temps
# par un autre programme : copie refusée, exe stable inchangé.
# exe stable remplacé seulement par une version égale ou plus récente (versions de fichier des deux exe). Avant : un ancien
# exe resté dans Téléchargements, relancé après une mise à jour faite depuis l'exe stable, le rétrogradait (raccourcis,
# tâche d'ouverture de session et épingle sur l'ancienne version). Version de l'exe stable illisible : remplacé ; version
# de l'exe lancé illisible : jamais par-dessus un exe stable de version connue
function Test-StableReplace([string]$Cur, [string]$Stable) {
    # bêta comprise : 2.0.17-beta.6 < 2.0.17-beta.7 < 2.0.17
    $k = { param($t) if ($t -match '^(\d+(?:\.\d+){1,3})(?:-beta\.(\d+))?$') { $v = [version]$Matches[1]; , @([version]::new($v.Major, $v.Minor, [int][math]::Max([double]0, [double]$v.Build)), $(if ($Matches[2]) { [int]$Matches[2] } else { [int]::MaxValue })) } }
    $s = & $k $Stable; if (-not $s) { return $true }
    $c = & $k $Cur; if (-not $c) { return $false }
    $c[0] -gt $s[0] -or ($c[0] -eq $s[0] -and $c[1] -ge $s[1])
}
# empreinte SHA-256 (hexadécimal majuscule, comme Get-FileHash) par .NET : Get-FileHash charge son module au premier appel,
# 600 à 800 ms sur le chemin du démarrage (revue 1.20.16, P-08), contre une vingtaine de ms ici
function Get-FileSha256([string]$Path) {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
    try { $h = [Security.Cryptography.SHA256]::Create(); try { [BitConverter]::ToString($h.ComputeHash($fs)) -replace '-', '' } finally { $h.Dispose() } } finally { $fs.Dispose() }
}
# exe lancé (variable du lanceur) seulement s'il est encore identique à celui que le lanceur a vérifié : remplacé depuis
# (dossier modifiable par l'utilisateur), il serait copié sur une clé de déploiement ou dans une sauvegarde. Sinon : exe stable
function Get-SelfExe {
    $e = "$env:_OLIVM_EXE"
    try { if ($e -and $env:_OLIVM_EXE_SHA256 -and [IO.File]::Exists($e) -and (Get-FileSha256 $e) -eq $env:_OLIVM_EXE_SHA256) { return $e } } catch { Write-Ignored 'Exe de l''application (empreinte)' $_ }
    $(if ([IO.File]::Exists($StableExe)) { $StableExe } else { '' })
}
function Sync-StableExe {
    $cur = "$env:_OLIVM_EXE"; $want = "$env:_OLIVM_EXE_SHA256"
    if (-not $cur -or -not (Test-Path -LiteralPath $cur)) { return (Test-Path -LiteralPath $StableExe) }
    if ([string]::Equals([IO.Path]::GetFullPath($cur), $StableExe, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($want -notmatch '^[0-9A-Fa-f]{64}$' -or -not $AppDirSafe) { Write-FileLog 'Exe stable non mis à jour : empreinte du lanceur absente ou dossier de l''application non sécurisé.' 'WARN'; return (Test-Path -LiteralPath $StableExe) }
    try {
        if ((Test-Path -LiteralPath $StableExe) -and (Get-FileSha256 $StableExe) -eq $want) { return $true }
        $tmp = $StableExe + '.' + $PID + '.tmp'
        try {
            Copy-Item -LiteralPath $cur -Destination $tmp -Force -ErrorAction Stop
            if ((Get-FileSha256 $tmp) -ne $want) { throw 'exe modifié depuis son lancement (empreinte différente) : copie refusée' }
            if (Test-Path -LiteralPath $StableExe) {
                $vc = "$([Diagnostics.FileVersionInfo]::GetVersionInfo($tmp).ProductVersion)"; $vs = "$([Diagnostics.FileVersionInfo]::GetVersionInfo($StableExe).ProductVersion)"
                if (-not (Test-StableReplace $vc $vs)) { Write-FileLog ('Exe stable gardé : version {0} plus récente que celle de l''exe lancé ({1}, {2}).' -f $vs, $vc, $cur) 'APP'; return $true }
            }
            Move-Item -LiteralPath $tmp -Destination $StableExe -Force -ErrorAction Stop
        } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
        $true
    } catch { Write-Ignored 'Copie de l''exe dans ProgramData' $_; Test-Path -LiteralPath $StableExe }
}
function Get-AutoStartTask {
    try { $svc = New-Object -ComObject Schedule.Service; $svc.Connect(); $f = $svc.GetFolder('\Oliv_Maintenance'); $f.GetTask($AutoTaskName) } catch { $null }
}
# Compte membre du groupe Administrateurs (S-1-5-32-544) : $true, $false, ou $null si on ne peut pas savoir (groupe membre,
# domaine par exemple : appartenance indirecte possible). Membres = @{ Sid ; Group }
function Test-AdminMember([string]$Sid, $Members) {
    $ms = @($Members | Where-Object { $_ })
    if (@($ms | Where-Object { "$($_.Sid)" -eq $Sid }).Count) { return $true }
    if (@($ms | Where-Object { $_.Group }).Count) { return $null }
    $false
}
# membres du groupe Administrateurs local (ADSI WinNT : classe non traduite) ; lecture impossible : $null
function Get-AdminGroupMember {
    try {
        $n = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        $g = [ADSI]("WinNT://./$n,group")
        @(foreach ($m in @($g.Invoke('Members'))) { $o = [ADSI]$m; @{ Sid = [Security.Principal.SecurityIdentifier]::new([byte[]]$o.objectSid.Value, 0).Value; Group = "$($o.SchemaClassName)" -eq 'Group' } })
    } catch { Write-Ignored 'Membres du groupe Administrateurs' $_; $null }
}
# action de la tâche : l'exe est un programme .NET ouvert en administrateur sans question ; des variables d'environnement du
# compte (COR_PROFILER..., modifiables sans droits) lui feraient charger une bibliothèque quelconque avant sa première ligne.
# cmd.exe, qui n'est pas .NET, les retire puis ouvre l'exe (console masquée par conhost --headless ; /d : pas d'AutoRun).
# Commandes dans un fichier du dossier protégé, à côté de l'exe : conhost déforme les guillemets d'une commande plus longue
$DotNetEnv = @('COR_ENABLE_PROFILING', 'COR_PROFILER', 'COR_PROFILER_PATH', 'COR_PROFILER_PATH_32', 'COR_PROFILER_PATH_64', 'COMPLUS_Version', 'COMPLUS_InstallRoot', 'COMPLUS_ApplicationMigrationRuntimeActivationConfigPath', 'APPDOMAIN_MANAGER_ASM', 'APPDOMAIN_MANAGER_TYPE', 'DEVPATH')
function Get-AutoStartAction([string]$Exe) {
    $sys = [Environment]::SystemDirectory
    $cmd = Join-Path (Split-Path $Exe) 'ouverture.cmd'
    @{ Path = "$sys\conhost.exe"; Args = '--headless "{0}\cmd.exe" /d /c "{1}"' -f $sys, $cmd; Cmd = $cmd
       Text = (@('@echo off') + @($DotNetEnv | ForEach-Object { "set $_=" }) + @('>"%~dp0ouverture.txt" echo 1') + @('start "" "%~dp0{0}"' -f (Split-Path $Exe -Leaf)) -join "`r`n") + "`r`n" }
}
# témoin posé par cette commande dans le dossier protégé : application ouverte par la session (réduite), pas par
# l'utilisateur ; lu une fois, ignoré après 10 min (application déjà ouverte à ce moment-là)
$SessionMark = Join-Path (Split-Path $StableExe) 'ouverture.txt'
function Read-SessionMark([string]$File, [DateTime]$Now) {
    $f = [IO.FileInfo]::new($File); if (-not $f.Exists) { return $false }
    $age = ($Now - $f.LastWriteTime).TotalMinutes
    try { $f.Delete() } catch { Write-Ignored 'Témoin d''ouverture de session' $_ }
    $age -gt -1 -and $age -lt 10
}
# 2.0.13 : ouverture de session activée par défaut, une seule fois par compte ; un choix déjà fait n'est jamais changé.
# 'set' : à activer, 'keep' : tâche déjà là (choix à mémoriser), 'none' : rien (choix fait, ou demandé au 1er lancement)
function Get-AutoStartDefault($Saved, [bool]$First, [bool]$Task) { if ($null -ne $Saved -or $First) { 'none' } elseif ($Task) { 'keep' } else { 'set' } }
function Save-AutoStartChoice([bool]$On) {
    $k = Open-RegKey $TrayKey $true $true
    try { $k.SetValue('OuvertureSession', [int]$On, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $k.Close() }
}
function Initialize-AutoStart {
    $do = Get-AutoStartDefault (Get-RegValue $TrayKey 'OuvertureSession') $FirstRun ([bool](Get-AutoStartTask))
    if ($do -eq 'keep') { Save-AutoStartChoice $true }
    if ($do -ne 'set') { return }
    # compte standard ou exe absent : impossible sur ce poste, sans intérêt pour l'utilisateur (fichier journal seulement)
    try { Set-AutoStart $true } catch { Write-FileLog "Ouverture de session non activée par défaut : $($_.Exception.Message)" 'APP'; return }
    Write-UiLog 'Oliv_Maintenance s''ouvre maintenant à l''ouverture de session, réduit près de l''horloge (à désactiver dans Paramètres > Général > Démarrage).' 'APP'
    Show-Toast 'Ouverture avec Windows activée : modifiable dans Paramètres > Démarrage'
    if ($SetUI.AutoStart) { foreach ($b in $SetUI.AutoStart) { $b.Tag = $(if ($b.DataContext -eq 'On') { 'on' } else { '' }) } }
    if ($script:NotifAuto) { $script:NotifAuto.Checked = $true }
}
# fichier de commandes écrit s'il manque ou diffère
function Save-AutoStartCommand($A) {
    if ([IO.File]::Exists($A.Cmd) -and [IO.File]::ReadAllText($A.Cmd) -ceq $A.Text) { return }
    Write-FileAtomic $A.Cmd $A.Text ([Text.Encoding]::ASCII) -NoBackup
}
function Test-AutoStartAction([string]$Path, [string]$Arg, [string]$Exe) { $a = Get-AutoStartAction $Exe; $Path -eq $a.Path -and $Arg -eq $a.Args }
function Set-AutoStart([bool]$On) {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    $f = $null; try { $f = $svc.GetFolder('\Oliv_Maintenance') } catch { if ($On) { $f = $svc.GetFolder('\').CreateFolder('Oliv_Maintenance') } }
    # suppression refusée (droits, tâche verrouillée) alors que la tâche existe encore : erreur remontée (avant : « désactivé »
    # annoncé, l'application s'ouvrait toujours à la session suivante)
    if (-not $On) { if ($f) { try { $f.DeleteTask($AutoTaskName, 0) } catch { if (Get-AutoStartTask) { throw } } }; Save-AutoStartChoice $false; return }
    if (-not (Sync-StableExe)) { throw 'exe de l''application introuvable (lancement par le fichier .cmd : utiliser l''exe)' }
    $acct = $(if ($HkuSidOk) { $UserName } else { [Security.Principal.WindowsIdentity]::GetCurrent().Name })
    # compte standard : la tâche (droits les plus élevés = jeton standard) ne peut pas ouvrir l'exe, qui exige l'élévation ;
    # le Planificateur échouait sans rien afficher et l'option restait « Activée ». Refus explicite (appartenance inconnue : comme avant)
    $aSid = $(if ($HkuSidOk) { $UserSid } else { [Security.Principal.WindowsIdentity]::GetCurrent().User.Value })
    $mem = Get-AdminGroupMember
    if ($null -ne $mem -and $false -eq (Test-AdminMember $aSid $mem)) { throw "le compte $acct est un compte standard : Windows ne peut pas ouvrir l'application à l'ouverture de session sans demander l'autorisation d'un administrateur. Utiliser le raccourci du Bureau ou du menu Démarrer." }
    $td = $svc.NewTask(0)
    $td.RegistrationInfo.Description = 'Ouvre Oliv_Maintenance à l''ouverture de session (réglage Paramètres > Général > Démarrage).'
    $td.Settings.ExecutionTimeLimit = 'PT0S'; $td.Settings.DisallowStartIfOnBatteries = $false; $td.Settings.StopIfGoingOnBatteries = $false; $td.Settings.MultipleInstances = 2
    # priorité normale (4 à 6) ; 7 par défaut : processus, E/S et mémoire en priorité basse, démarrage 4 à 10 fois plus lent
    $td.Settings.Priority = 4
    $tr = $td.Triggers.Create(9); $tr.UserId = $acct; $tr.Delay = 'PT10S'
    $td.Principal.UserId = $acct; $td.Principal.LogonType = 3; $td.Principal.RunLevel = 1
    $ac = $td.Actions.Create(0); $as = Get-AutoStartAction $StableExe; Save-AutoStartCommand $as; $ac.Path = $as.Path; $ac.Arguments = $as.Args
    [void]$f.RegisterTaskDefinition($AutoTaskName, $td, 6, $acct, $null, 3)
    Save-AutoStartChoice $true
}
# au démarrage : exe stable à jour ; tâche existante ramenée sur l'action actuelle (anciennes versions : exe ouvert sans
# passer par Get-AutoStartAction, nom versionné) et
# réenregistrée si elle est restée à la priorité basse par défaut (7, versions 1.21.35 et avant)
function Update-AutoStart {
    $ok = Sync-StableExe
    $t = Get-AutoStartTask; if (-not $t) { return }
    try { if ($ok) { Save-AutoStartCommand (Get-AutoStartAction $StableExe) }; $a = @($t.Definition.Actions)[0]; if ($ok -and (-not (Test-AutoStartAction "$($a.Path)" "$($a.Arguments)" $StableExe) -or [int]$t.Definition.Settings.Priority -gt 6)) { Set-AutoStart $true; Write-FileLog 'Lancement à l''ouverture de session : tâche mise à jour.' 'APP' } } catch { Write-Ignored 'Lancement à l''ouverture de session' $_ }
}
# Bureau de l'utilisateur ciblé (dossier redirigé vers OneDrive pris en compte)
function Get-UserDesktop {
    $dk = "$(Get-RegValue 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' 'Desktop')"
    [Environment]::ExpandEnvironmentVariables($(if ($dk) { $dk -replace '(?i)%USERPROFILE%', $UserProfilePath } else { Join-Path $UserProfilePath 'Desktop' }))
}
# Raccourci vers l'exe stable écrit en administrateur dans un dossier du profil (Bureau, menu Démarrer) : préparé dans le
# dossier protégé de l'application, puis copié par handle sous le profil (aucun lien suivi, dossiers créés un à un). Avant :
# écrit par nom, une jonction posée sur le Bureau (chemin lu dans le registre de l'utilisateur) faisait écraser un fichier
# système. Emplacement hors du profil : refusé.
function Save-AppShortcut([string]$Dest) {
    $prof = "$UserProfilePath".TrimEnd('\')
    if (-not $prof -or -not [_OlivM.SafeFs]::Under([_OlivM.SafeFs]::Norm($Dest), [_OlivM.SafeFs]::Norm($prof))) { throw "emplacement hors du profil de l'utilisateur ($Dest)" }
    $tmp = Join-Path (Get-LogPath 'Etat') ('raccourci-{0}.lnk' -f [guid]::NewGuid().ToString('N'))
    $ws = New-Object -ComObject WScript.Shell
    try {
        $l = $ws.CreateShortcut($tmp)
        $l.TargetPath = $StableExe; $l.WorkingDirectory = Split-Path $StableExe; $l.IconLocation = "$StableExe,0"; $l.Description = 'Oliv_Maintenance : maintenance et réglages de Windows'; $l.Save()
        try { [_OlivM.SafeFs]::CopyFile($tmp, $Dest, $prof) } catch [Management.Automation.MethodInvocationException] { throw $_.Exception.InnerException }
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($ws)
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}
function New-DesktopShortcut {
    if (-not (Sync-StableExe)) { throw 'exe de l''application introuvable (lancement par le fichier .cmd : utiliser l''exe)' }
    $f = Join-Path (Get-UserDesktop) 'Oliv_Maintenance.lnk'
    Save-AppShortcut $f
    if (-not (Test-Path -LiteralPath $f)) { throw "raccourci non créé ($f)" }
    $f
}
# 1er lancement sur ce poste : raccourci sur le Bureau et mode de démarrage, modifiables ensuite dans Paramètres >
# Général (Démarrage, Raccourcis)
function Show-FirstRun {
    $sp = [Windows.Controls.StackPanel]::new()
    # case et boutons radio aux styles de l'application (avant : aspect Windows d'origine, blanc en thème sombre)
    $cb = New-CheckBox 'Créer un raccourci Oliv_Maintenance sur le Bureau' $true; $cb.Margin = New-Thickness 0 0 0 8; [void]$sp.Children.Add($cb)
    $ca = New-CheckBox 'Ouvrir avec Windows, réduite près de l''horloge' $true; $ca.Margin = New-Thickness 0 0 0 12; [void]$sp.Children.Add($ca)
    $t = New-Text 'À l''ouverture manuelle de l''application :'; $t.Margin = New-Thickness 0 0 0 4; [void]$sp.Children.Add($t)
    $r1 = New-RadioButton 'Fenêtre affichée' 'FrStart' $true
    $r2 = New-RadioButton 'Réduite dans la zone de notification (près de l''horloge)' 'FrStart' $false
    foreach ($r in $r1, $r2) { [void]$sp.Children.Add($r) }
    $v = Show-Dialog "Bienvenue dans Oliv_Maintenance`n`nQuelques choix avant de commencer, modifiables à tout moment dans Paramètres > Général." 'Question' @(@{ T = 'Valider'; V = 'ok'; S = 'PrimaryBtn'; D = $true }) $null $null 560 $sp
    if ($sp.Parent) { $sp.Parent.Content = $null }
    if ($v -ne 'ok') { return }
    $msg = @()
    if ($cb.IsChecked) {
        try { $f = New-DesktopShortcut; Write-UiLog "Raccourci créé sur le Bureau : $f." 'OK'; $msg += 'raccourci créé sur le Bureau' }
        catch { Write-UiLog "Raccourci sur le Bureau : $($_.Exception.Message)" 'ERROR'; Show-Info "Raccourci sur le Bureau impossible.`n`n$($_.Exception.Message)" 'Error' }
    }
    try { Set-AutoStart ([bool]$ca.IsChecked); if ($ca.IsChecked) { $msg += 'ouverture avec Windows' } } catch { Write-UiLog "Ouverture de session : $($_.Exception.Message)" 'WARN' }
    if ($SetUI.AutoStart) { foreach ($b in $SetUI.AutoStart) { $b.Tag = $(if (($b.DataContext -eq 'On') -eq [bool](Get-AutoStartTask)) { 'on' } else { '' }) } }
    $Tray.StartMin = [bool]$r2.IsChecked
    try { Save-TraySetting; $msg += $(if ($Tray.StartMin) { 'démarrage réduit dans la zone de notification' } else { 'démarrage en fenêtre affichée' }) } catch { Write-UiLog "Mode de démarrage : $($_.Exception.Message)" 'ERROR' }
    foreach ($b in @($SetUI.StartMin)) { if ($b) { $b.Tag = $(if (($b.DataContext -eq 'Tray') -eq $Tray.StartMin) { 'on' } else { '' }) } }
    if ($msg.Count) { Write-UiLog ('Premier lancement : {0}.' -f ($msg -join ', ')) 'APP'; Show-Toast (($msg -join ', ').Substring(0, 1).ToUpper() + ($msg -join ', ').Substring(1)) }
}
function New-StartMenuShortcut {
    if (-not (Sync-StableExe)) { throw 'exe de l''application introuvable (lancement par le fichier .cmd : utiliser l''exe)' }
    Save-AppShortcut $StartLnk
}
# épinglage : Windows ne permet à aucun programme de s'épingler lui-même ; raccourci du menu Démarrer créé, puis
# affiché dans l'Explorateur avec la marche à suivre (clic droit > Épingler à la barre des tâches)
function Request-TaskbarPin {
    try { New-StartMenuShortcut } catch { Show-Info "Raccourci impossible.`n`n$($_.Exception.Message)" 'Error'; return }
    Write-UiLog "Raccourci du menu Démarrer : $StartLnk." 'APP'
    Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $StartLnk)
    Show-Info "Épingler Oliv_Maintenance à la barre des tâches`n`nWindows réserve l'épinglage à l'utilisateur : aucun programme ne peut s'épingler lui-même. Dans la fenêtre de l'Explorateur qui vient de s'ouvrir, le raccourci Oliv_Maintenance est sélectionné : clic droit dessus > Afficher plus d'options > Épingler à la barre des tâches. Autre chemin : menu Démarrer > Toutes les applications > Oliv_Maintenance > clic droit > Épingler à la barre des tâches. Le raccourci suit les mises à jour de l'application." 'Info'
}

function Start-MainWindow {
    try { Read-TraySetting } catch { Write-Ignored 'Réglages de la zone de notification' $_ }
    # 2.0.5 : relance après une mise à jour automatique dans l'état d'avant (fichier témoin du dossier protégé,
    # 94-mise-a-jour : Read-UpdRelaunchMode, défini plus loin mais appelé ici au démarrage, quand tous les fichiers sont
    # chargés) : fenêtre cachée dans la zone de notification ('hidden') = démarrage réduit pour ce lancement seulement,
    # réglage enregistré inchangé ; réduite dans la barre des tâches ('min') = relancée réduite, sans prendre la main
    $relMode = ''; try { $relMode = "$(Read-UpdRelaunchMode)" } catch { Write-Ignored 'Mise à jour : relance dans le même état' $_ }
    $session = $false; try { $session = Read-SessionMark $SessionMark ([DateTime]::Now) } catch { Write-Ignored 'Témoin d''ouverture de session' $_ }
    $startMin = ($Tray.StartMin -or $session -or $relMode -eq 'hidden') -and -not $FirstRun
    # icône de la zone de notification (Windows Forms, attente de la barre des tâches) : avant l'affichage seulement pour un
    # démarrage réduit, sinon au premier repos après l'affichage (réduction ou fermeture qui la demande avant : créée à
    # ce moment par Initialize-AppNotifier)
    if ($startMin) { [void](Initialize-AppNotifier) }
    elseif ($Tray.Min -or $Tray.Close -or $Tray.StartMin) { [void]$Window.Dispatcher.BeginInvoke([Action]{ try { [void](Initialize-AppNotifier) } catch { Write-Ignored 'Zone de notification' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) }
    # démarrage réduit (Paramètres > Général > Démarrage) : fenêtre construite puis aussitôt rangée dans la zone de
    # notification (barre des tâches si l'icône est indisponible), sans bulle d'explication ; jamais au 1er lancement
    if ($startMin) {
        $Tray.Tip = $true; $Window.Show()
        [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Hide-MainWindow } catch { Write-Ignored 'Démarrage réduit' $_ } }, [Windows.Threading.DispatcherPriority]::Loaded)
    } else {
        # revue finale : réduite avant la mise à jour = affichée réduite dans la barre des tâches, sans activation (avant :
        # relancée affichée au premier plan, devant le travail de l'utilisateur ; position rendue sans afficher la fenêtre,
        # Restore-WindowPlacement)
        $relMin = $relMode -eq 'min' -and -not $FirstRun
        if ($relMin) { $Window.ShowActivated = $false; $Window.WindowState = 'Minimized' }
        $Window.Show()
        # activation rétablie pour les affichages suivants (sortie de la zone de notification)
        if ($relMin) { $Window.ShowActivated = $true }
    }
    if ($FirstRun) { [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Show-FirstRun } catch { Write-Ignored 'Premier lancement' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle) }
    # PC installé avec une clé préparée par l'application : restauration proposée (C:\Oliv_Deploiement)
    [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Test-CfgDeploy } catch { Write-Ignored 'Déploiement préparé sur la clé' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
    [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Update-AutoStart; Initialize-AutoStart } catch { Write-Ignored 'Lancement à l''ouverture de session' $_ } }, [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}

# Lancement à l'ouverture de session, activé / désactivé depuis n'importe quel endroit (Paramètres > Général,
# clic droit sur l'icône de la zone de notification) : même réglage partout, affichages remis à jour.
# Windows (Gestionnaire des tâches > Démarrage, Paramètres > Applications > Démarrage) ne liste pas les tâches planifiées :
# la tâche qui ouvre l'application sans demande d'autorisation n'y apparaît donc pas.
function Switch-AutoStart([bool]$On) {
    try { Set-AutoStart $On } catch { Write-UiLog "Ouverture de session : $($_.Exception.Message)" 'ERROR'; Show-Info "Réglage impossible.`n`n$($_.Exception.Message)" 'Error'; return $false }
    Write-UiLog $(if ($On) { "Lancement à l'ouverture de session activé (tâche \Oliv_Maintenance\$AutoTaskName, exe $StableExe)." } else { 'Lancement à l''ouverture de session désactivé.' }) 'APP'
    Show-Toast $(if ($On) { 'Oliv_Maintenance s''ouvrira à l''ouverture de session' } else { 'Oliv_Maintenance ne s''ouvrira plus à l''ouverture de session' })
    if ($SetUI.AutoStart) { foreach ($b in $SetUI.AutoStart) { $b.Tag = $(if (($b.DataContext -eq 'On') -eq $On) { 'on' } else { '' }) } }
    if ($script:NotifAuto) { $script:NotifAuto.Checked = $On }
    $true
}
