# Instance unique par session Windows. Instance en cours décrite dans ProgramData\Oliv_Maintenance\instance-<session>.txt
# (« version|PID »). Nouvelle ouverture :
# - même version : fenêtre déjà ouverte ramenée au premier plan (éventuellement depuis la zone de notification), arrêt ;
# - autre version : question « fermer la version X et ouvrir celle-ci ? » ; oui = fermeture demandée à l'ancienne
#   (événement Oliv_Maintenance_Quitter, avertissement habituel si une tâche tourne), puis démarrage ; version antérieure
#   à ce mécanisme (pas de fichier d'instance) : processus arrêté.
# Attente de 4 s au plus avant tout : relance après réinitialisation, ancienne instance encore en cours de fermeture.
# Objets nommés créés avec des droits réservés aux Administrateurs et à SYSTEM : avec les droits par défaut, un programme
# sans élévation de la session pouvait déclencher « Quitter » (fermeture de l'application) ou prendre le verrou d'instance.
# Objet déjà créé par un autre programme avec des droits qui nous excluent : message clair au lieu d'une erreur fatale.
# Limite : un objet créé AVANT le lancement par un programme sans élévation reste utilisable par lui (blocage ou fermeture
# de l'application, sans exécution de code).
function New-AppSyncObject([string]$Name, [switch]$Signal) {
    $created = $false
    $sids = @([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'), [Security.Principal.SecurityIdentifier]::new('S-1-5-18'))
    try {
        if ($Signal) {
            $sec = [Security.AccessControl.EventWaitHandleSecurity]::new()
            foreach ($s in $sids) { $sec.AddAccessRule([Security.AccessControl.EventWaitHandleAccessRule]::new($s, [Security.AccessControl.EventWaitHandleRights]::FullControl, [Security.AccessControl.AccessControlType]::Allow)) }
            return [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::AutoReset, $Name, [ref]$created, $sec)
        }
        $sec = [Security.AccessControl.MutexSecurity]::new()
        foreach ($s in $sids) { $sec.AddAccessRule([Security.AccessControl.MutexAccessRule]::new($s, [Security.AccessControl.MutexRights]::FullControl, [Security.AccessControl.AccessControlType]::Allow)) }
        [Threading.Mutex]::new($false, $Name, [ref]$created, $sec)
    } catch [UnauthorizedAccessException] {
        [void](New-Object -ComObject WScript.Shell).Popup("Oliv_Maintenance ne peut pas démarrer : l'objet système « $Name » a été créé par un autre programme avec des droits qui l'en excluent.`n`nRedémarrer la session Windows puis relancer l'application.", 0, 'Oliv_Maintenance', 16 + 0x40000 + 0x10000)
        [Environment]::Exit(1)
    }
}
$AppMutex = New-AppSyncObject 'Local\Oliv_Maintenance'
$AppShowEvent = New-AppSyncObject 'Local\Oliv_Maintenance_Afficher' -Signal
$AppQuitEvent = New-AppSyncObject 'Local\Oliv_Maintenance_Quitter' -Signal
# fichier d'instance propre à la session Windows, comme le verrou (Local\) : avec un fichier commun, la session B écrasait
# celui de A et la question de A annonçait la version de B. instance.txt (versions précédentes) relu en repli
$AppSession = (Get-Process -Id $PID).SessionId
$AppInstFile = Join-Path $env:ProgramData ('Oliv_Maintenance\instance-{0}.txt' -f $AppSession)
$AppInstOld = Join-Path $env:ProgramData 'Oliv_Maintenance\instance.txt'
function Get-MutexOwned([int]$Ms) { try { $AppMutex.WaitOne($Ms) } catch { ($_.Exception -is [Threading.AbandonedMutexException]) -or ($_.Exception.InnerException -is [Threading.AbandonedMutexException]) } }
$owned = Get-MutexOwned 4000
if (-not $owned) {
    $other = @(); foreach ($f in $AppInstFile, $AppInstOld) { try { $other = @([IO.File]::ReadAllText($f).Trim() -split '\|'); break } catch { $other = @() } }
    $ov = "$($other[0])"
    # témoin d'ouverture de session posé pour cette instance qui se ferme : retiré (sinon la prochaine ouverture à la main était réduite)
    try { [IO.File]::Delete((Join-Path $env:ProgramData 'Oliv_Maintenance\ouverture.txt')) } catch { $null = $_ }
    if ($ov -eq $AppVersion) { [void]$AppShowEvent.Set(); [Environment]::Exit(0) }
    $sh = New-Object -ComObject WScript.Shell
    $q = 'Oliv_Maintenance {0} est déjà ouvert.{1}{1}Le fermer et ouvrir la version {2} ?{1}{1}Non : la fenêtre déjà ouverte est affichée.' -f $(if ($ov) { $ov } else { '(version antérieure)' }), [Environment]::NewLine, $AppVersion
    # au premier plan, au-dessus de toutes les fenêtres (MB_TOPMOST 0x40000, MB_SETFOREGROUND 0x10000) : avant, ouverte
    # derrière les autres fenêtres, invisible, le lancement semblait ne rien faire
    if ($sh.Popup($q, 0, 'Oliv_Maintenance', 4 + 32 + 0x40000 + 0x10000) -ne 6) { [void]$AppShowEvent.Set(); [Environment]::Exit(0) }
    [void]$AppQuitEvent.Set()
    $owned = Get-MutexOwned 30000
    if (-not $owned -and -not $ov) {
        # version antérieure sans fermeture à distance : arrêt de ses processus PowerShell, reconnus à la variable propre au
        # lanceur (avant : tout powershell dont la ligne de commande contenait « Oliv_Maintenance », scripts du dossier compris)
        try {
            # processus de cette session seulement (ceux des autres sessions ont leur propre verrou et ne sont pas concernés)
            Get-CimInstance Win32_Process -Filter "Name='powershell.exe' AND SessionId=$AppSession" -ErrorAction Stop | Where-Object { $_.ProcessId -ne $PID -and "$($_.CommandLine)" -match '_OlivMScriptPath|_OLIVM_SELF' } |
                ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        } catch { $null = $_ }
        $owned = Get-MutexOwned 10000
    }
    if (-not $owned) { [void]$sh.Popup('L''autre fenêtre d''Oliv_Maintenance ne s''est pas fermée (tâche en cours ?). Réessayer une fois fermée.', 0, 'Oliv_Maintenance', 48 + 0x40000 + 0x10000); [Environment]::Exit(0) }
}
try { [IO.File]::WriteAllText($AppInstFile, "$AppVersion|$PID") } catch { $null = $_ }
$Build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild

function Get-InteractiveUserSid {
    try {
        $sess = (Get-Process -Id $PID).SessionId
        $ex = Get-Process -Name explorer -IncludeUserName -ErrorAction Stop | Where-Object { $_.SessionId -eq $sess -and $_.UserName } | Select-Object -First 1
        if ($ex) { return [Security.Principal.NTAccount]::new($ex.UserName).Translate([Security.Principal.SecurityIdentifier]).Value }
    } catch { Write-Ignored 'Utilisateur de la session (explorer.exe)' $_ }
    ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
}
$UserSid     = Get-InteractiveUserSid
$UserSession = (Get-Process -Id $PID).SessionId
$UserName    = try { [Security.Principal.SecurityIdentifier]::new($UserSid).Translate([Security.Principal.NTAccount]).Value } catch { $UserSid }
$HkuSidOk    = $false
try { $k = [Microsoft.Win32.Registry]::Users.OpenSubKey($UserSid); if ($k) { $HkuSidOk = $true; $k.Close() } } catch {}
if (-not $HkuSidOk) { $UserName = "$env:USERDOMAIN\$env:USERNAME (repli HKCU)" }
$UserProfilePath = [Environment]::ExpandEnvironmentVariables("$((Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$UserSid" -ErrorAction SilentlyContinue).ProfileImagePath)")
if (-not $UserProfilePath) { $UserProfilePath = $env:USERPROFILE }
# démarrage de Windows : heure actuelle moins la durée comptée par Windows. Avant : heure notée par Windows au démarrage, fausse
# quand l'horloge du PC l'était (pile usée, heure corrigée ensuite par Internet) : « Allumé depuis 14 j » après 25 minutes
function Get-BootTime { [DateTime]::Now.AddMilliseconds(-[_OlivM.Duree]::Allume()) }
$BootTime = Get-BootTime

