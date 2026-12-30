<# :
@echo off
set "_OLIVM_SELF=%~f0"
set "_OLIVM_HIDDEN=1"
set "_OLIVM_EXE="
set "_OLIVM_EXE_SHA256="
set "_OLIVM_SCRIPT_SHA256="
set "PSModulePath=%windir%\System32\WindowsPowerShell\v1.0\Modules;%ProgramFiles%\WindowsPowerShell\Modules"
start "" /min "%windir%\System32\conhost.exe" "%windir%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$global:_OlivMScriptPath=$env:_OLIVM_SELF; . ([scriptblock]::Create([IO.File]::ReadAllText($env:_OLIVM_SELF, [Text.Encoding]::UTF8)))"
exit /b
#>

$AppVersion = '0.99.31'
$BuildDate  = '2026-11-16 10:45'
# libellé affiché : version bêta « 2.0.0-beta.1 » écrite « 2.0.0 bêta 1 »
$AppVersionLabel = $AppVersion -replace '-beta\.(\d+)$', ' bêta $1'

# dossiers de Windows relus auprès de Windows : ces variables peuvent être remplacées dans HKCU\Environment, sans droits
# (avant : un programme du compte pouvait faire lancer le sien en administrateur à la place de ceux de System32)
$env:windir = [IO.Path]::GetDirectoryName([Environment]::SystemDirectory); $env:SystemRoot = $env:windir; $env:SystemDrive = $env:windir.Substring(0, 2); $env:ComSpec = [Environment]::SystemDirectory + '\cmd.exe'
$env:ProgramData = [Environment]::GetFolderPath('CommonApplicationData'); $env:ALLUSERSPROFILE = $env:ProgramData
$env:ProgramFiles = [Environment]::GetFolderPath('ProgramFiles'); if ([Environment]::GetFolderPath('ProgramFilesX86')) { ${env:ProgramFiles(x86)} = [Environment]::GetFolderPath('ProgramFilesX86') }

$SelfPath = if ($PSCommandPath) { $PSCommandPath } elseif ($global:_OlivMScriptPath) { $global:_OlivMScriptPath } else { $null }
# variables de l'exe lanceur crues seulement pour le script écrit par le lanceur dans le dossier protégé : lancé autrement
# (.cmd, copie .ps1), elles peuvent venir de HKCU\Environment (modifiable sans élévation) et désigner un exe quelconque
if (-not $SelfPath -or -not [string]::Equals($SelfPath, (Join-Path $env:ProgramData 'Oliv_Maintenance\App\Oliv_Maintenance.ps1'), [StringComparison]::OrdinalIgnoreCase)) {
    $env:_OLIVM_EXE = $null; $env:_OLIVM_EXE_SHA256 = $null
}

# Commande du processus relancé (administrateur, Windows PowerShell 5.1 64 bits, STA). Le script est relu dans son dossier
# (souvent Téléchargements, modifiable sans élévation) : il n'est exécuté que si son empreinte SHA-256 est celle du fichier
# lancé, calculée ici avant l'invite UAC (fichier remplacé entre-temps : refusé, avec un message). Chemin entre apostrophes,
# toutes les formes d'apostrophe doublées : PowerShell traite aussi U+2018 à U+201B comme des apostrophes (un nom de
# dossier avec une apostrophe typographique coupait la chaîne et le processus administrateur s'arrêtait sans rien afficher).
function Get-RelaunchCommand([string]$Path) {
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes($Path))).Replace('-', '')
    $q = [regex]::Replace($Path, ("['" + [char]0x2018 + [char]0x2019 + [char]0x201A + [char]0x201B + ']'), '$0$0')
    # processus élevé : environnement relu dans le registre de l'utilisateur (HKCU\Environment, modifiable sans élévation).
    # Modules de Windows seulement avant toute commande (un module déposé dans Documents\WindowsPowerShell\Modules remplaçait
    # évaluation de texte ou création d'objet COM par cmdlet, exécutées en administrateur), variables de l'exe lanceur vidées (sinon un exe désigné par
    # l'utilisateur devenait l'exe stable lancé en administrateur), aucune cmdlet avant le contrôle d'empreinte
    $mp = "$env:windir\System32\WindowsPowerShell\v1.0\Modules;$env:ProgramFiles\WindowsPowerShell\Modules".Replace("'", "''")
    '-NoProfile -STA -ExecutionPolicy Bypass -Command "$env:PSModulePath=''{2}''; $env:_OLIVM_EXE=$null; $env:_OLIVM_EXE_SHA256=$null; $env:_OLIVM_SCRIPT_SHA256=$null; $env:_OLIVM_HIDDEN=''1''; $global:_OlivMScriptPath=''{0}''; $b=[IO.File]::ReadAllBytes($global:_OlivMScriptPath); if ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)).Replace(''-'','''') -ne ''{1}'') {{ [void][Activator]::CreateInstance([type]::GetTypeFromProgID(''WScript.Shell'')).Popup(''Oliv_Maintenance : le fichier a été modifié depuis son lancement, exécution refusée. Relancer l''''application.'',0,''Oliv_Maintenance'',16); exit 1 }}; . ([scriptblock]::Create([Text.Encoding]::UTF8.GetString($b).TrimStart([char]65279)))"' -f $q, $sha, $mp
}
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$need64  = [Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess
$isCore  = $PSVersionTable.PSEdition -eq 'Core'
$notSta  = [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'

if (-not $isAdmin -or $need64 -or $isCore -or $notSta) {
    $psExe = if ($need64) { "$env:windir\sysnative\WindowsPowerShell\v1.0\powershell.exe" } else { "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" }
    if (-not $SelfPath) { Write-Warning 'Lancer Oliv_Maintenance par double-clic sur Oliv_Maintenance.cmd.'; return }
    try {
        # lecteur réseau (Z:) : le processus administrateur ne voit pas les lecteurs de l'utilisateur, rien ne s'ouvrait et sans
        # message ; chemin complet du partage donné à la place
        if ($SelfPath -match '^([A-Za-z]:)\\' -and [IO.DriveInfo]::new($Matches[1]).DriveType -eq 'Network') {
            $unc = "$(([wmi]"Win32_LogicalDisk.DeviceID='$($Matches[1])'").ProviderName)"
            if ($unc) { $SelfPath = $unc.TrimEnd('\') + $SelfPath.Substring(2) }
        }
        $argLine = Get-RelaunchCommand $SelfPath
        $con = "$env:windir\System32\conhost.exe"
        if (Test-Path -LiteralPath $con) { $exe = $con; $al = "`"$psExe`" $argLine" } else { $exe = $psExe; $al = $argLine }
        if ($isAdmin) { Start-Process -FilePath $exe -ArgumentList $al -WindowStyle Hidden }
        else          { Start-Process -FilePath $exe -ArgumentList $al -Verb RunAs -WindowStyle Hidden }
        Write-Host 'Relance en Windows PowerShell 5.1 administrateur...' -ForegroundColor Cyan
    } catch {
        Write-Warning "Elevation refusee ou impossible : $($_.Exception.Message)"
    }
    return
}
# script lu dans la page de codes ANSI (lancement direct d'une copie .ps1 sans BOM) : relu en UTF-8 et exécuté seulement si
# ses octets sont exactement ceux du texte en cours d'exécution (texte analysé au lancement, racine de l'arbre syntaxique).
# Avant : relu dans son dossier (souvent Téléchargements, modifiable sans élévation) et exécuté sans aucun contrôle, alors
# que ce processus est déjà administrateur. Octets lus une seule fois, puis décodés : aucun écart entre contrôle et exécution.
if ('é'.Length -ne 1) {
    if ($SelfPath) {
        $b = [IO.File]::ReadAllBytes($SelfPath)
        $a = { }.Ast; while ($a.Parent) { $a = $a.Parent }
        if ([Text.Encoding]::Default.GetString($b) -cne $a.Extent.Text) {
            # texte lu en ANSI ici : lettres accentuées écrites par leur code
            $m = 'Oliv_Maintenance : le fichier a {0}t{0} modifi{0} depuis son lancement, ex{0}cution refus{0}e. Relancer l''application.' -f [char]0xE9
            try { [void][Activator]::CreateInstance([type]::GetTypeFromProgID('WScript.Shell')).Popup($m, 0, 'Oliv_Maintenance', 16 + 0x40000 + 0x10000) } catch { $null = $_ }
            return
        }
        $global:_OlivMScriptPath = $SelfPath; . ([scriptblock]::Create([Text.Encoding]::UTF8.GetString($b).TrimStart([char]65279)))
    }
    return
}

trap {
    # erreur fatale : aucun témoin d'ouverture à écrire (94-mise-a-jour). La fenêtre d'erreur ci-dessous fait tourner la file
    # d'attente de l'interface : le témoin partait quand même, une version en panne passait pour bonne
    [AppDomain]::CurrentDomain.SetData('OlivMFatal', $true)
    $err = $_
    $msg = "ERREUR FATALE {0:yyyy-MM-dd HH:mm:ss}`r`nLigne {1} : {2}`r`n{3}`r`n" -f (Get-Date), $err.InvocationInfo.ScriptLineNumber, "$($err.InvocationInfo.Line)".Trim(), $err.Exception.ToString()
    try {
        $crashDir = Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\Erreurs'
        New-Item -ItemType Directory -Path $crashDir -Force | Out-Null
        Set-Content -Path (Join-Path $crashDir 'crash.log') -Value ("Oliv_Maintenance $AppVersion`r`n" + $msg) -Encoding UTF8
        Add-Content -Path (Join-Path $crashDir 'crash-historique.log') -Value ("Oliv_Maintenance $AppVersion`r`n" + $msg) -Encoding UTF8
    } catch {}
    if ($env:_OLIVM_HIDDEN) {
        # fenêtre d'erreur avec un bouton « Ouvrir le journal » (dossier des erreurs) ; repli sur une simple boîte si WinForms
        # ne se charge pas (crash très précoce)
        $shown = $false
        try {
            Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop
            $f = New-Object Windows.Forms.Form; $f.Text = 'Oliv_Maintenance - erreur fatale'; $f.StartPosition = 'CenterScreen'
            $f.Size = New-Object Drawing.Size(640, 440); $f.TopMost = $true; $f.ShowIcon = $false; $f.MinimizeBox = $false; $f.MaximizeBox = $false
            $lbl = New-Object Windows.Forms.Label; $lbl.Text = 'Oliv_Maintenance a rencontré une erreur et doit se fermer.'; $lbl.AutoSize = $true; $lbl.Location = New-Object Drawing.Point(14, 14); $lbl.Font = New-Object Drawing.Font($f.Font, [Drawing.FontStyle]::Bold); $f.Controls.Add($lbl)
            $tb = New-Object Windows.Forms.TextBox; $tb.Multiline = $true; $tb.ReadOnly = $true; $tb.ScrollBars = 'Vertical'; $tb.WordWrap = $true
            $tb.Text = $msg; $tb.Location = New-Object Drawing.Point(14, 42); $tb.Size = New-Object Drawing.Size(600, 300); $tb.Anchor = 'Top,Bottom,Left,Right'; $f.Controls.Add($tb)
            $dir = Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\Erreurs'
            $bOpen = New-Object Windows.Forms.Button; $bOpen.Text = 'Ouvrir le journal'; $bOpen.Size = New-Object Drawing.Size(150, 30); $bOpen.Location = New-Object Drawing.Point(14, 356); $bOpen.Anchor = 'Bottom,Left'
            $bOpen.Add_Click({ try { Start-Process explorer.exe "/select,`"$(Join-Path $dir 'crash.log')`"" } catch { try { Start-Process $dir } catch {} } }.GetNewClosure())
            $f.Controls.Add($bOpen)
            $bClose = New-Object Windows.Forms.Button; $bClose.Text = 'Fermer'; $bClose.Size = New-Object Drawing.Size(110, 30); $bClose.Location = New-Object Drawing.Point(504, 356); $bClose.Anchor = 'Bottom,Right'; $bClose.DialogResult = 'OK'
            $f.Controls.Add($bClose); $f.AcceptButton = $bClose
            [void]$f.ShowDialog(); $f.Dispose(); $shown = $true
        } catch { $shown = $false }
        if (-not $shown) { try { [void](New-Object -ComObject WScript.Shell).Popup(($msg.Substring(0, [math]::Min(1500, $msg.Length)) + "`r`n`r`nDétail : $env:ProgramData\Oliv_Maintenance\Maintenance\Erreurs\crash.log"), 0, 'Oliv_Maintenance - erreur fatale', 16 + 0x40000 + 0x10000) } catch {} }
    } else {
        Write-Host $msg -ForegroundColor Red
        Write-Host "Détail enregistré dans $env:ProgramData\Oliv_Maintenance\Maintenance\Erreurs\crash.log" -ForegroundColor Yellow
        Read-Host 'Appuyer sur Entrée pour fermer'
    }
    # arrêt complet : sans cela, les tâches de fond (collecteur de l'Accueil en boucle, recherches) gardaient le processus en vie
    try { if (Get-Command Exit-App -ErrorAction SilentlyContinue) { Exit-App 1 } } catch {}
    [Environment]::Exit(1)
}


# ---------- Droits du dossier de l'application (C:\ProgramData\Oliv_Maintenance)
# Hérités de ProgramData, ils laissent tout utilisateur standard créer des fichiers dans les sous-dossiers et en devenir
# propriétaire : il pouvait modifier le script extrait par le lanceur Oliv_Maintenance.exe avant son exécution (ou, avant
# la 0.104, déposer une DLL dans _etat\cache). Le code natif est contrôlé par son empreinte avant d'être chargé (01-natif.ps1).
# Mise en conformité (une seule fois par poste, contrôle de quelques millisecondes ensuite) : propriétaire Administrateurs
# partout, héritage coupé à la racine, Administrateurs et SYSTEM en contrôle total, Utilisateurs en lecture, contenu remis
# en héritage seul, ancien cache de DLL supprimé. Code natif commun avec le lanceur (native\Droits.cs, AppDir.Fix) : droits
# posés par handle, dossier par dossier, avant d'en énumérer le contenu (avant : takeown /R et icacls /T, qui parcouraient
# par nom une arborescence où l'utilisateur pouvait encore recréer des liens). Appel : 01-natif.ps1, une fois la DLL chargée.
$SidAdmins = 'S-1-5-32-544'; $SidSystem = 'S-1-5-18'
# Rules : { Sid ; Allow ; Rights (masque FileSystemRights) }. Sûr = héritage coupé, propriétaire Administrateurs ou SYSTEM,
# aucun autre compte autorisé en écriture (données, ajout, attributs, suppression, droits, propriétaire, GENERIC_WRITE / ALL).
function Test-AclSafe([bool]$Protected, [string]$Owner, [object[]]$Rules) {
    if (-not $Protected -or $Owner -notin $SidAdmins, $SidSystem) { return $false }
    foreach ($r in $Rules) {
        if ($r.Allow -and ($r.Sid -notin $SidAdmins, $SidSystem) -and ([int64]$r.Rights -band 0x500D0156)) { return $false }
    }
    $true
}
function Get-DirAclState([string]$Path) {
    $acl = [IO.Directory]::GetAccessControl($Path)
    $rules = @(foreach ($r in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        @{ Sid = $r.IdentityReference.Value; Allow = ($r.AccessControlType -eq 'Allow'); Rights = [int64][int]$r.FileSystemRights }
    })
    Test-AclSafe $acl.AreAccessRulesProtected "$($acl.GetOwner([Security.Principal.SecurityIdentifier]))" $rules
}
# Liens (jonctions, liens symboliques) : attributs du lien lui-même, cible jamais suivie. Une jonction posée à la place du
# dossier par un utilisateur standard (création libre dans ProgramData) faisait appliquer takeown / icacls à sa cible
# (C:\Windows...) puis écrire dans un dossier contrôlé par cet utilisateur. Même règle dans le lanceur.
function Test-PathLink([string]$Path) {
    try { ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0 }
    catch [IO.FileNotFoundException] { $false }
    catch [IO.DirectoryNotFoundException] { $false }
}
# lien supprimé sans toucher à sa cible (sur une jonction, Directory.Delete non récursif ne retire que le lien)
function Remove-PathLink([string]$Path) {
    if (([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Delete($Path, $false) } else { [IO.File]::Delete($Path) }
}
# liens du dossier supprimés sans suivre leur cible : à toute profondeur (-Deep) ou au premier niveau ; renvoie leur nombre
function Remove-DirLink([string]$Path, [switch]$Deep) {
    $n = 0
    foreach ($e in [IO.Directory]::GetFileSystemEntries($Path)) {
        $a = [IO.File]::GetAttributes($e)
        if (($a -band [IO.FileAttributes]::ReparsePoint) -ne 0) { Remove-PathLink $e; $n++ }
        elseif ($Deep -and ($a -band [IO.FileAttributes]::Directory) -ne 0) { $n += Remove-DirLink $e -Deep }
    }
    $n
}
# écart de l'arborescence (chemin et motif) ou chaîne vide ; contrôle natif commun avec le lanceur (AppDir.Check)
$AppDirIssue = ''
function Test-AppDirTree([string]$Path) {
    try { "$([_OlivM.AppDir]::Check($Path, 200000))" } catch { "$Path : contrôle impossible ($($_.Exception.Message))" }
}
function Protect-AppDir([string]$Path) {
    if (Test-PathLink $Path) { Remove-PathLink $Path }
    [void][IO.Directory]::CreateDirectory($Path)
    # racine conforme : contrôle profond de toute l'arborescence (revue 1.20.16, I-02 : droits d'un sous-dossier réécrits par
    # un handle ouvert avant la mise en conformité), quelques dizaines de ms ; écart : nouvelle mise en conformité
    if ($(try { Get-DirAclState $Path } catch { $false })) {
        $why = Test-AppDirTree $Path
        if (-not $why) { return 'ok' }
        $script:AppDirIssue = $why
    }
    # droits non conformes : racine puis contenu, par handle, de haut en bas (liens et fichiers à plusieurs noms retirés)
    [void][_OlivM.AppDir]::Fix($Path)
    $cache = Join-Path $Path 'Maintenance\_etat\cache'
    if (Test-Path -LiteralPath $cache) { try { [_OlivM.SafeFs]::RemoveTree($cache) } catch { $null = $_ } }
    # écart encore présent juste après la mise en conformité (droits réécrits aussitôt par un handle resté ouvert) : non
    # sûr, les fonctions qui exécutent un outil en administrateur depuis ce dossier sont alors refusées ($AppDirSafe)
    if (-not (Get-DirAclState $Path) -or (Test-PathLink $Path)) { return 'unsafe' }
    $after = Test-AppDirTree $Path
    if ($after) { $script:AppDirIssue = $after; return 'unsafe' }
    'fixed'
}

# ---------- Modules PowerShell chargés seulement depuis des dossiers réservés aux administrateurs
# Par défaut, Documents\WindowsPowerShell\Modules du compte passe en premier : un module déposé là par un programme sans
# élévation (même nom qu'un module de Windows, BitLocker, Storage..., ou que Lenovo.Client.Update) était chargé par
# l'application en administrateur. Gardés : dossiers sous Windows puis sous Program Files, Windows en premier. Cet ordre
# diffère aussi de la valeur du registre : Windows PowerShell 5.1 ne rajoute alors plus le dossier Documents à l'ouverture
# de chaque runspace (vérifié). Valeur reprise par chaque tâche de fond ($Sync.ModulePath, 49-arriere-plan.ps1).
function Get-SafeModulePath([string]$Value) {
    $roots = @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' }
    $keep = @(foreach ($e in @($Value -split ';')) {
        $x = [Environment]::ExpandEnvironmentVariables($e.Trim()).TrimEnd('\')
        if ($x -and @($roots | Where-Object { ($x + '\').StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count) { $x }
    })
    $win = $env:windir.TrimEnd('\') + '\'
    $sys = @($keep | Where-Object { ($_ + '\').StartsWith($win, [StringComparison]::OrdinalIgnoreCase) })
    $oth = @($keep | Where-Object { -not ($_ + '\').StartsWith($win, [StringComparison]::OrdinalIgnoreCase) })
    (@($sys + $oth) | Select-Object -Unique) -join ';'
}
$env:PSModulePath = Get-SafeModulePath $env:PSModulePath
