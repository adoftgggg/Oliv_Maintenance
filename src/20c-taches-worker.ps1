# Tâches du worker, partie 3 : winget, Microsoft Store, logiciels, applications, exécution des tâches
$WorkerScript += "`n" + @'
# winget lancé en administrateur : seul l'exécutable du paquet App Installer de Microsoft, installé sous
# %ProgramFiles%\WindowsApps (dossier protégé), est accepté. Ni PATH ni alias du profil (WindowsApps du compte) : un
# programme sans élévation du même compte pouvait y déposer son propre winget.exe, lancé ensuite en administrateur.
# Même code dans src\20c-taches-worker.ps1 et src\51-windows-update.ps1 (scripts des runspaces).
function Test-WingetPath([string]$Path) {
    if (-not $Path -or -not $env:ProgramFiles) { return $false }
    try { $f = [IO.Path]::GetFullPath($Path); $b = [IO.Path]::GetFullPath((Join-Path $env:ProgramFiles 'WindowsApps')).TrimEnd('\') + '\' } catch { return $false }
    $f.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -and $f.Substring($b.Length) -match '^Microsoft\.DesktopAppInstaller_[^\\]+_8wekyb3d8bbwe\\winget\.exe$'
}
function Find-Winget {
    $pk = @(Get-AppxPackage -AllUsers -Name Microsoft.DesktopAppInstaller -ErrorAction SilentlyContinue | Where-Object { "$($_.PublisherId)" -eq '8wekyb3d8bbwe' } | Sort-Object Version -Descending)
    foreach ($k in $pk) {
        $c = Join-Path "$($k.InstallLocation)" 'winget.exe'
        if ((Test-WingetPath $c) -and (Test-Path -LiteralPath $c -PathType Leaf)) { return $c }
    }
    $null
}
# Mise à jour des logiciels cochés dans la fenêtre Logiciels : winget upgrade silencieux, un à la fois
# Ligne de sortie de winget -> étape et pourcentage de l'installation en cours (sortie en anglais ou en français selon Windows) :
# « 12.0 MB / 85.3 MB » = téléchargement (octets reçus / taille) ; « 42% » = avancement ; vérification du hachage ; installation.
# Renvoie $null pour une ligne sans information d'avancement.
# Taille de l'installeur de la dernière version : URL lue dans « winget show » (« Installer Url » / « URL du programme
# d'installation »), puis en-tête Content-Length (requête HEAD, 8 s au plus). 0 si inconnue.
function Get-WingetInstallerSize([string]$Id, [string]$Wg) {
    try {
        # chemin de winget trouvé une fois par l'appelant (avant : Find-Winget, donc Get-AppxPackage -AllUsers, pour chaque logiciel)
        if (-not $Wg) { return [double]0 }
        $out = & $Wg show -e --id $Id --accept-source-agreements --disable-interactivity 2>$null
        $u = @($out | Where-Object { $_ -match '(?i)(installer url|url.{0,30}install\S*)\s*:\s*(https?://\S+)' } | ForEach-Object { $Matches[2] } | Select-Object -First 1)
        if (-not $u.Count) { return [double]0 }
        $r = Invoke-WebRequest -Uri $u[0] -Method Head -UseBasicParsing -TimeoutSec 8 -MaximumRedirection 5 -ErrorAction Stop
        $len = "$($r.Headers['Content-Length'])"; if ($len) { [double]$len } else { [double]0 }
    } catch { [double]0 }
}
function ConvertFrom-WingetLine([string]$Line) {
    $t = "$Line".Trim(); if (-not $t) { return $null }
    $u = @{ KB = 1KB; MB = 1MB; GB = 1GB; Ko = 1KB; Mo = 1MB; Go = 1GB }
    if ($t -match '(\d+(?:[.,]\d+)?)\s*(KB|MB|GB|Ko|Mo|Go)\s*/\s*(\d+(?:[.,]\d+)?)\s*(KB|MB|GB|Ko|Mo|Go)') {
        $a = [double]::Parse(($Matches[1] -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) * $u[$Matches[2]]
        $b = [double]::Parse(($Matches[3] -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) * $u[$Matches[4]]
        return @{ Phase = 'téléchargement'; Pct = $(if ($b -gt 0) { [int][math]::Min([double]100, [math]::Floor(100 * $a / $b)) } else { 0 }) }
    }
    # barre de progression seule (« 42% », reste de la barre retiré) : pourcentage de l'étape en cours (téléchargement, ou
    # déploiement d'un paquet MSIX pendant l'installation)
    if ($t.Length -le 12 -and $t -match '(\d{1,3})\s*%') { return @{ Phase = $null; Pct = [int][math]::Min(100, [int]$Matches[1]) } }
    if ($t -match '(?i)hash|hachage') { return @{ Phase = 'vérification'; Pct = -1 } }
    # « Successfully installed » / « Installé correctement » : installation terminée
    if ($t -match '(?i)success\w*\s+install|install\S*\s+(correctement|avec succ)') { return @{ Phase = 'installation'; Pct = 100 } }
    if ($t -match '(?i)^downloading|^t\S{1,3}l\S{1,3}chargement') { return @{ Phase = 'téléchargement'; Pct = 0 } }
    # « Starting package install... » / « Démarrage de l'installation du package... » / « Installing... » : accents et
    # apostrophe typographique ignorés (sortie lue en UTF-8 ou en page de codes selon la version de winget)
    if ($t -match '(?i)install') { return @{ Phase = 'installation'; Pct = -1 } }
    $null
}
# ligne de commande : argument vide ou contenant une espace entre guillemets (« --override "--quiet --force" » était
# passé en 3 arguments, override faux) ; guillemet intérieur retiré, comme pour le lancement sans élévation
function Join-ProcessArg([string[]]$A) { @($A | ForEach-Object { $x = "$_" -replace '"', ''; if ($x -eq '' -or $x -match '\s') { '"' + $x + '"' } else { $x } }) -join ' ' }
function Invoke-SoftTool([string]$Exe, [string[]]$A, [string]$Name, [scriptblock]$OnLine) {
    $line = Join-ProcessArg $A
    Write-TaskLog ('> {0} {1}' -f $Name, $line) 'CMD'
    $psi = [Diagnostics.ProcessStartInfo]::new($Exe, $line); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $p = [Diagnostics.Process]::Start($psi)
    $Sync.ChildPid = $p.Id; $Sync.ChildName = $Name.ToUpper()
    try {
        while ($null -ne ($l = $p.StandardOutput.ReadLine())) {
            $t = ($l -replace '[\u2580-\u259F\u2500-\u257F]', '').Trim()
            if ($OnLine -and $t) { & $OnLine $t }
            if ($t -and $t -notmatch '^[-\\|/]$' -and $t -notmatch '^\d+([.,]\d+)?\s*(KB|MB|GB|Ko|Mo|Go)\s*/' -and $t -notmatch '^Progress:') { Write-TaskLog $t 'OUT' }
        }
        $p.WaitForExit()
    } finally { $Sync.ChildPid = $null; $Sync.ChildName = $null }
    $p.ExitCode
}
# winget lancé dans le contexte de l'utilisateur de la session, sans élévation : obligatoire pour les logiciels installés
# dans le profil (winget refuse de les désinstaller en administrateur, 0x8A15007D, et leurs installeurs - Squirrel de
# Discord... - doivent tourner sous le compte propriétaire du dossier). Tâche planifiée à usage unique (principal
# interactif, RunLevel Limited, console masquée par conhost --headless), sortie lue en direct dans un fichier du dossier
# temporaire de l'utilisateur, code de retour écrit par le script. Tâche et fichiers supprimés à la fin.
function Invoke-SoftToolAsUser([string[]]$A, [string]$Name, [scriptblock]$OnLine) {
    Write-TaskLog ('> {0} {1}  (compte {2}, sans élévation)' -f $Name, ($A -join ' '), $Sync.UserName) 'CMD'
    $tn = 'Oliv_Maintenance-winget-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $dir = Join-Path $Sync.UserProfile ('AppData\Local\Temp\' + $tn)
    $out = Join-Path $dir 'out.txt'; $rcf = Join-Path $dir 'rc.txt'
    $rc = -1
    try {
        $q = @($A | ForEach-Object { '"' + ("$_" -replace '%', '%%' -replace '"', '') + '"' }) -join ' '
        $cmd = "@echo off`r`nwinget $q >`"$out`" 2>&1`r`n>`"$rcf.tmp`" echo %ERRORLEVEL%`r`nmove /y `"$rcf.tmp`" `"$rcf`" >nul`r`n"
        # page de code OEM (850 en France) : cmd lit les .cmd ainsi ; en ASCII un profil accentué (C:\Users\Frédéric) devenait « Fr?d?ric »
        # dossier et script créés par handle depuis le Temp de l'utilisateur (_OlivM.SafeFs.WriteFile : dossiers ouverts un à
        # un sans suivre de lien, fichier créé neuf). Avant : CreateDirectory puis WriteAllText par nom, en administrateur ;
        # une jonction posée entre les deux faisait écrire run.cmd ailleurs (dans un dossier système, à la place d'un fichier
        # du même nom). Temp de l'utilisateur lui-même atteint par une jonction : refusé, winget non lancé (message d'erreur)
        [_OlivM.SafeFs]::WriteFile((Join-Path $dir 'run.cmd'), (Split-Path $dir), [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetBytes($cmd))
        $act = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\conhost.exe" -Argument ('--headless "{0}\System32\cmd.exe" /d /c "{1}"' -f $env:SystemRoot, (Join-Path $dir 'run.cmd'))
        $pr = New-ScheduledTaskPrincipal -UserId $Sync.UserName -LogonType Interactive -RunLevel Limited
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2) -Hidden
        [void](Register-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -Action $act -Principal $pr -Settings $set -Force -ErrorAction Stop)
        Start-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -ErrorAction Stop
        $Sync.ChildName = $Name.ToUpper()
        $pos = 0L; $rest = ''; $t0 = [DateTime]::Now; $k = 0
        $read = {
            if (-not [IO.File]::Exists($out)) { return }
            $fs = [IO.FileStream]::new($out, 'Open', 'Read', 'ReadWrite, Delete')
            try {
                if ($fs.Length -le $pos) { return }
                [void]$fs.Seek($pos, 'Begin'); $buf = [byte[]]::new($fs.Length - $pos); $nb = $fs.Read($buf, 0, $buf.Length); $pos += $nb
                $txt = $rest + [Text.Encoding]::UTF8.GetString($buf, 0, $nb)
                $parts = $txt -split '[\r\n]'; $rest = $parts[-1]
                # sans fin de ligne, rien de complet (0..-1 vaudrait 0, -1 : fragment écrit deux fois)
                foreach ($l in $(if ($parts.Count -gt 1) { $parts[0..($parts.Count - 2)] })) {
                    $t = ($l -replace '[\u2580-\u259F\u2500-\u257F]', '').Trim()
                    if ($OnLine -and $t) { & $OnLine $t }
                    if ($t -and $t -notmatch '^[-\\|/]$' -and $t -notmatch '^\d+([.,]\d+)?\s*(KB|MB|GB|Ko|Mo|Go)\s*/' -and $t -notmatch '^Progress:') { Write-TaskLog $t 'OUT' }
                }
            } finally { $fs.Dispose() }
        }
        while (-not [IO.File]::Exists($rcf)) {
            if ($Sync.Cancel) { Stop-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -ErrorAction SilentlyContinue; break }
            # état de la tâche relu toutes les 2 s seulement (requête CIM), sortie lue toutes les 300 ms
            $k++; if ($k % 7) { . $read; Start-Sleep -Milliseconds 300; continue }
            $st = "$((Get-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -ErrorAction SilentlyContinue).State)"
            if ($st -ne 'Running' -and ([DateTime]::Now - $t0).TotalSeconds -gt 15 -and -not [IO.File]::Exists($rcf)) {
                Start-Sleep -Milliseconds 500
                if (-not [IO.File]::Exists($rcf)) { Write-TaskLog ('winget sans élévation : tâche terminée sans code de retour (état {0}, dernier résultat 0x{1:X8}). Session de {2} ouverte ?' -f $st, [int64]((Get-ScheduledTaskInfo -TaskName $tn -TaskPath '\Oliv_Maintenance\' -ErrorAction SilentlyContinue).LastTaskResult), $Sync.UserName) 'ERROR' }
                break
            }
            . $read; Start-Sleep -Milliseconds 300
        }
        . $read
        $t = ($rest -replace '[\u2580-\u259F\u2500-\u257F]', '').Trim()
        if ($t) { if ($OnLine) { & $OnLine $t }; Write-TaskLog $t 'OUT' }
        if ([IO.File]::Exists($rcf)) { $v = 0; if ([int]::TryParse(([IO.File]::ReadAllText($rcf)).Trim(), [ref]$v)) { $rc = $v } }
    } catch {
        Write-TaskLog ('winget sans élévation impossible : {0}' -f $_.Exception.Message) 'ERROR'
    } finally {
        $Sync.ChildName = $null
        try { Unregister-ScheduledTask -TaskName $tn -TaskPath '\Oliv_Maintenance\' -Confirm:$false -ErrorAction Stop } catch { Write-Ignored 'Suppression de la tâche winget' $_ }
        # dossier du Temp de l'utilisateur (modifiable sans élévation) : supprimé par handle, chemin réel contrôlé
        try { [void][_OlivM.SafeFs]::Remove($dir, (Split-Path $dir), $false) } catch { Write-Ignored 'Dossier temporaire winget' $_ }
    }
    $rc
}
# winget pour un logiciel : contexte de l'utilisateur si installé dans son profil (User), sinon administrateur
function Invoke-SoftWinget($X, [string]$Wg, [string[]]$A, [scriptblock]$OnLine) {
    if ($X.User) { Invoke-SoftToolAsUser $A 'winget' $OnLine } else { Invoke-SoftTool $Wg $A 'winget' $OnLine }
}
# État par logiciel publié pour la fenêtre Logiciels ($Sync.SoftRun.Items[Id]) :
# State = wait | run | ok | fail | skip ; Phase / Pct pendant l'installation ; Code = code de retour winget
function Set-SoftItem([string]$Id, [hashtable]$Values) { $it = $Sync.SoftRun.Items[$Id]; if ($it) {
    foreach ($k in $Values.Keys) { $it[$k] = $Values[$k] }
} }
# Applications du Microsoft Store : mise à jour demandée au Store pour chaque application, par son nom de famille de paquet
# (AppInstallManager.UpdateAppByPackageFamilyNameAsync). Le Store ne publie pas la version disponible sans lancer la mise à
# jour : résultat nul = déjà à jour, application inconnue du Store = hors Store, sinon installation suivie jusqu'à la fin
# puis version relue (Get-AppxPackage). Demandes envoyées ensemble (réponses en parallèle), état de chaque ligne en direct.
# Compte de l'utilisateur qui exécute l'application (le Store installe pour ce compte).
function Get-StoreAppVersion([string]$Pfn) {
    try {
        $nm = ($Pfn -split '_')[0]
        "$(@(Get-AppxPackage -Name $nm -ErrorAction Stop | Sort-Object Version -Descending)[0].Version)"
    } catch {
        Write-Ignored 'Version d''une application du Store' $_
        ''
    }
}
function Add-StoreHistory($X, [string]$Now) {
    try { $rec = @{ Date = (Get-Date).ToString('o'); Name = "$($X.Name)"; Id = "$($X.Pfn)"; From = "$($X.From)"; To = $Now; Ok = $true; Code = 0; User = "$env:USERNAME"; Computer = "$env:COMPUTERNAME" }
          [_OlivM.SharedFile]::AppendText((Join-Path $Sync.LogRoot '_etat\logiciels-historique.jsonl'), (ConvertTo-Json -Compress -InputObject $rec) + [Environment]::NewLine) } catch { Write-Ignored 'Historique des mises à jour de logiciels' $_ }
}
# code de « winget download » : ok, show (commande absente d'un ancien winget, ou téléchargement interdit par l'éditeur :
# contrôle de la source à la place), stop (hors ligne, paquet disparu, fichier différent de celui publié...)
function Get-ReinstallCheck([int64]$Code) {
    if ($Code -gt 2147483647) { $Code -= 4294967296 }
    if ($Code -eq 0) { 'ok' } elseif ($Code -in -1978335230, -1978335124, -1978335143) { 'show' } else { 'stop' }
}
# Réinstallation : paquet trouvé et téléchargé AVANT de désinstaller. Avant : source jamais vérifiée, logiciel perdu hors ligne.
# Ok faux = rien n'est désinstallé ; Dir = installeur gardé si la réinstallation échoue ensuite
function Get-ReinstallPackage($X, [string]$Wg, [scriptblock]$OnLine) {
    $r = @{ Ok = $false; Pkg = "$($X.Id)"; Src = @(); Dir = ''; Rc = -1; Why = 'il n''a pas pu être téléchargé (connexion Internet, ou logiciel plus disponible)' }
    $com = @('--accept-source-agreements', '--disable-interactivity')
    if ($X.Pfn) {
        $r.Pkg = ''; $r.Src = @('-s', 'msstore')
        try {
            $u = 'https://displaycatalog.mp.microsoft.com/v7.0/products/lookup?alternateId=PackageFamilyName&value={0}&market=FR&languages=fr-FR&fieldsTemplate=Details' -f [uri]::EscapeDataString("$($X.Pfn)")
            $r.Pkg = "$(@((Invoke-RestMethod -Uri $u -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop).Products)[0].ProductId)"
        } catch { Write-Ignored 'Microsoft Store (identifiant du produit)' $_ }
        $r.Why = 'elle est introuvable dans le Microsoft Store (connexion Internet, ou application retirée)'
        # applications du Store : téléchargement réservé aux comptes d'entreprise, présence dans le Store vérifiée
        if ($r.Pkg) { $r.Rc = Invoke-SoftTool $Wg (@('show', '-e', '--id', $r.Pkg) + $r.Src + $com) 'winget' $OnLine; $r.Ok = $r.Rc -eq 0 }
        return $r
    }
    $do = 'show'
    if ($Sync.AppDirSafe) {
        $r.Dir = Join-Path $env:ProgramData ('Oliv_Maintenance\Reinstallation\' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        [void][IO.Directory]::CreateDirectory($r.Dir)
        $r.Rc = Invoke-SoftTool $Wg (@('download', '-e', '--id', $r.Pkg, '-d', $r.Dir, '--accept-package-agreements') + $com) 'winget' $OnLine
        $do = Get-ReinstallCheck $r.Rc
    }
    if ($do -eq 'ok') { $r.Ok = $true; return $r }
    # installeur publié et joignable (en-tête du fichier lu)
    if ($do -eq 'show') { $r.Ok = (Get-WingetInstallerSize $r.Pkg $Wg) -gt 0 }
    $r
}
# Désinstallation (winget uninstall de l'identifiant installé : « ARP\... » = désinstalleur déclaré par l'éditeur,
# « MSIX\... » = paquet) ou réinstallation : désinstallation puis installation de la dernière version (paquet winget, ou
# application du Store retrouvée par le catalogue du Store) ; rien n'est désinstallé si le paquet n'est pas disponible.
function Invoke-SoftRemoveItem($X, $Wg) {
    $id = "$($X.Id)"; $re = $X.Mode -eq 'reinstall'; $lost = $false; $now = ''
    $common = @('--silent', '--accept-source-agreements', '--disable-interactivity')
    $run = {
        param([string[]]$A, [string]$Phase)
        Set-SoftItem $id @{ Phase = $Phase; Pct = -1 }
        Invoke-SoftWinget $X $Wg $A {
            param($t)
            $it = $Sync.SoftRun.Items[$id]
            if ($t -notmatch '^[-\\|/]$') { [void]$it.Out.Add($t); if ($it.Out.Count -gt 40) { $it.Out.RemoveAt(0) } }
        }
    }
    $src = $null; $stop = $false; $rc = 0
    if ($re) {
        Set-SoftItem $id @{ Phase = 'téléchargement avant réinstallation'; Pct = -1 }
        $src = Get-ReinstallPackage $X $Wg { param($t) if ($t -notmatch '^[-\\|/]$') { [void]$Sync.SoftRun.Items[$id].Out.Add($t) } }
        $stop = -not $src.Ok -or $Sync.Cancel; if ($stop) { $rc = $(if ($src.Rc) { $src.Rc } else { -1 }) }
        # programmes fermés seulement une fois la réinstallation assurée (avant : fermés même si rien n'était fait ensuite)
        elseif ($X.Lock) { $cl = @(Find-SoftLocker $X.Lock); if ($cl.Count) { Close-SoftProc $cl } }
    }
    if (-not $stop) {
    $rc = ConvertTo-SoftRc (& $run (@('uninstall', '-e', '--id', "$($X.LocalId)") + $common) 'désinstallation')
    # désinstalleur de l'éditeur qui refuse le mode silencieux (Battle.net : code de sortie 4...) : relancé en mode
    # interactif, sa fenêtre s'affiche pour que l'utilisateur confirme
    if ($rc -ne 0 -and -not $Sync.Cancel) {
        Write-TaskLog ('Désinstallation silencieuse refusée (code {0}, 0x{0:X8}) : désinstalleur de l''éditeur relancé en mode interactif, confirmer dans sa fenêtre.' -f $rc) 'WARN'
        $rc = ConvertTo-SoftRc (& $run @('uninstall', '-e', '--id', "$($X.LocalId)", '--interactive', '--accept-source-agreements') 'désinstallation (fenêtre de l''éditeur)')
    }
    # réinstallation impossible par désinstallation : dernière version installée par-dessus l'existante (install --force)
    $over = $false
    if ($rc -ne 0 -and $re -and "$($X.Src)" -eq 'winget' -and -not $Sync.Cancel) {
        Write-TaskLog 'Désinstallation en échec : dernière version installée par-dessus l''existante (winget install --force).' 'WARN'
        $rc = ConvertTo-SoftRc (& $run @('install', '-e', '--id', $id, '--force', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') 'installation par-dessus')
        $over = $rc -eq 0
    }
    }
    $note = ''; $state = 'ok'
    # installeur téléchargé avant la désinstallation, dit à l'utilisateur quand le logiciel n'est plus là
    $left = {
        $f = @($(if ($src.Dir) { Get-ChildItem -LiteralPath $src.Dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.exe', '.msi', '.msix', '.msixbundle', '.appx', '.appxbundle', '.zip' } | Select-Object -First 1 }))[0]
        $(if ($f) { "Installeur gardé, à lancer : $($f.FullName)" } else { 'Logiciel absent du PC : le réinstaller depuis le site de l''éditeur.' })
    }
    # réussite par-dessus : suite commune (état de la ligne et historique des logiciels, que le « return » d'avant sautait)
    if ($over) { $note = 'réinstallé (par-dessus)'; Write-TaskLog 'Réinstallé par-dessus l''installation existante.' 'OK' }
    elseif ($stop) {
        $state = 'fail'
        Write-TaskLog $(if ($Sync.Cancel) { 'Interrompu avant la désinstallation : logiciel laissé en place.' } else { "Non réinstallé, laissé en place : $($src.Why)." }) $(if ($Sync.Cancel) { 'WARN' } else { 'ERROR' })
    }
    elseif ($rc -ne 0) {
        $state = 'fail'
        # réinstallation arrêtée ou en échec pendant la désinstallation : logiciel peut-être déjà retiré
        if ($re -and (Test-SoftPresent "$($X.LocalId)") -eq $false) { $lost = $true; Write-TaskLog ('Désinstallé, mais pas réinstallé. {0}' -f (& $left)) 'ERROR' }
        elseif ($Sync.Cancel) { Write-TaskLog 'Interrompu pendant la désinstallation.' 'WARN' }
        else { Write-TaskLog ('Désinstallation en échec : code {0} (0x{0:X8}){1}.' -f $rc, $(if ($re) { ', logiciel non réinstallé' } else { '' })) 'ERROR' }
    } elseif (-not $re) {
        # contrôle : logiciel encore inventorié par winget (désinstalleur de l'éditeur ouvert à part, installation pour un
        # autre compte...) = signalé, ligne gardée ; absent = ligne retirée de la liste dès la fin de la tâche
        $still = [bool](Test-SoftPresent "$($X.LocalId)")
        if ($still) { $note = 'encore présent'; Write-TaskLog 'Désinstallation lancée (code 0), mais le logiciel est toujours inventorié : terminer son désinstalleur s''il est ouvert, ou le désinstaller depuis Paramètres > Applications.' 'WARN' }
        else { $note = 'désinstallé'; Set-SoftItem $id @{ Removed = $true }; Write-TaskLog 'Désinstallé (absent de l''inventaire).' 'OK' }
    } else {
        Write-TaskLog 'Désinstallé, réinstallation...'
        $pkg = $src.Pkg
        $rc = ConvertTo-SoftRc (& $run (@('install', '-e', '--id', $pkg) + $src.Src + @('--accept-package-agreements') + $common) 'réinstallation')
        if ($rc -eq 0) {
            $now = ''
            if (-not $X.Pfn) { try { Import-Module Microsoft.WinGet.Client -ErrorAction Stop; $now = "$(@(Get-WinGetPackage -Id $pkg -MatchOption Equals -ErrorAction Stop)[0].InstalledVersion)" } catch { Write-Ignored 'Version réinstallée' $_ } }
            $note = $(if ($now) { "réinstallé ($now)" } else { 'réinstallé' }); Write-TaskLog ('Réinstallé{0}.' -f $(if ($now) { " (version $now)" } else { '' })) 'OK'
        } else {
            $state = 'fail'; $lost = $true
            Write-TaskLog ('Désinstallé, mais réinstallation {0}. {1}' -f $(if ($Sync.Cancel) { 'interrompue' } else { 'en échec (code 0x{0:X8})' -f $rc }), (& $left)) 'ERROR'
        }
    }
    # installeur téléchargé avant : gardé seulement si le logiciel n'a pas pu être réinstallé
    if ($src -and $src.Dir -and -not $lost) { try { [_OlivM.SafeFs]::RemoveTree($src.Dir) } catch { Write-Ignored 'Installeur de réinstallation' $_ } }
    # version réinstallée (Now) reportée dans la liste ; désinstallé sans réinstallation : retiré de la liste (Removed)
    if ($state -eq 'ok') { $Sync.SoftRun.Ok++; Set-SoftItem $id @{ State = 'ok'; Note = $note; NoteBrush = $(if ($note -eq 'encore présent') { 'WarnFgBrush' } else { 'OkFgBrush' }); Phase = ''; Pct = 100; End = [DateTime]::Now; Now = "$now" } }
    else { $Sync.SoftRun.Fail++; Set-SoftItem $id @{ State = 'fail'; Code = $rc; End = [DateTime]::Now; Removed = [bool]$lost } }
    try {
        $rec = @{ Date = (Get-Date).ToString('o'); Name = "$($X.Name)"; Id = $id; From = "$($X.From)"; To = $(if ($note) { $note } elseif ($re) { 'réinstallation' } else { 'désinstallation' }); Ok = ($state -eq 'ok'); Code = [int64]$rc; User = "$env:USERNAME"; Computer = "$env:COMPUTERNAME" }
        if ($state -ne 'ok') { $rec.Out = @($Sync.SoftRun.Items[$id].Out) }
        [_OlivM.SharedFile]::AppendText((Join-Path $Sync.LogRoot '_etat\logiciels-historique.jsonl'), (ConvertTo-Json -Compress -InputObject $rec) + [Environment]::NewLine)
    } catch { Write-Ignored 'Historique des logiciels' $_ }
}
# programmes qui bloquent le logiciel, juste avant son installeur : processus du même nom que le logiciel, puis tout
# processus qui a un fichier du dossier d'installation ouvert ou chargé (exe, DLL) d'après le gestionnaire de redémarrage
# de Windows (400 fichiers au plus)
function Get-SoftBinary([string]$Dir) { Get-ChildItem -LiteralPath $Dir -Depth 1 -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.exe', '.dll' } | Select-Object -First 400 | ForEach-Object { $_.FullName } }
function Find-SoftLocker($Lock) {
    $it = $Sync.SoftRun.Items["$($Sync.SoftRun.Cur)"]; $it.Phase = 'recherche des programmes ouverts'
    $found = @{}; $base = "$($Lock.Base)"
    $dirs = @($Lock.Dirs | Where-Object { $_ } | ForEach-Object { "$_".TrimEnd('\') + '\' })
    # 1) processus du même nom que le logiciel, ou dont l'exécutable est dans son dossier d'installation (Git : git-bash,
    #    mintty, bash, git... aucun ne s'appelle « Git ») : chemin de l'image, rapide (pas d'ouverture des fichiers du dossier)
    $generic = 'java', 'javaw', 'python', 'pythonw', 'py', 'node', 'git', 'bash', 'cmd', 'powershell', 'pwsh', 'code', 'dotnet', 'ruby', 'perl', 'php', 'msedge', 'chrome', 'firefox', 'explorer', 'svchost', 'rundll32', 'dllhost', 'conhost', 'setup', 'update', 'updater', 'launcher', 'helper', 'service'
    foreach ($p in [Diagnostics.Process]::GetProcesses()) {
        try {
            if ($p.Id -eq $PID -or $p.Id -le 4) { continue }
            # nom seul : jamais un interpréteur ou un outil générique (Java, Python, Node, Git... : programmes d'autres logiciels)
            $hit = $base.Length -ge 3 -and $p.ProcessName -eq $base -and $generic -notcontains $base
            if (-not $hit -and $dirs.Count) { $img = $null; try { $img = $p.MainModule.FileName } catch { $null = $_ }; if ($img) { foreach ($d in $dirs) { if ($img.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)) { $hit = $true; break } } } }
            if ($hit) { $found[$p.Id] = @{ Pid = $p.Id; Name = "$($p.ProcessName).exe" } }
        } finally { $p.Dispose() }
    }
    # 2) DLL du logiciel chargées par un autre programme (extension de l'Explorateur, superposition injectée) : gestionnaire de
    #    redémarrage de Windows limité aux exe / dll des 2 premiers niveaux (400 fichiers au plus : au-delà il pouvait
    #    tourner plusieurs minutes sans rien fermer)
    if ($dirs.Count) {
        try {
            # -Include est sans effet avec -LiteralPath sous Windows PowerShell 5.1 : filtre sur l'extension (avant : les 400
            # fichiers étaient pris au hasard, documents et images compris, sans les DLL cherchées)
            $files = @(foreach ($d in $dirs) { Get-SoftBinary $d })
            if ($files.Count) {
                $dll = @{}
                foreach ($lp in @([_OlivM.FileLock]::Lockers([string[]]$files))) {
                    if ($lp -eq $PID -or $found.ContainsKey($lp)) { continue }
                    $pr = Get-Process -Id $lp -ErrorAction SilentlyContinue
                    if ($pr) { $dll[$lp] = @{ Pid = $lp; Name = "$($pr.ProcessName).exe" } }
                }
                # bibliothèque injectée dans toute la session (TeamViewer, superpositions de jeu, outils d'accessibilité) :
                # au-delà de 5 programmes étrangers au logiciel, aucun n'est fermé, l'installeur du logiciel gère le fichier
                # en cours d'utilisation. Avant : 36 programmes de l'utilisateur fermés de force pour TeamViewer.
                if ($dll.Count -gt 5) {
                    Write-TaskLog ('{0} programmes ont chargé une bibliothèque du logiciel (injection globale) : aucun fermé.' -f $dll.Count) 'WARN'
                } else { foreach ($k in $dll.Keys) { $found[$k] = $dll[$k] } }
            }
        } catch { Write-Ignored 'Programmes qui bloquent le dossier du logiciel' $_ }
    }
    # plus de 15 programmes : correspondance anormalement large, aucun fermé de force (l'installeur gère les fichiers ouverts)
    if ($found.Count -gt 15) { Write-TaskLog ('{0} programmes correspondent au logiciel : aucun fermé (limite de sécurité : 15).' -f $found.Count) 'WARN'; $found = @{} }
    $it.Phase = $(if ($found.Count) { 'fermeture de ' + ((@($found.Values | ForEach-Object { $_.Name }) | Select-Object -Unique) -join ', ') } else { '' })
    @($found.Values)
}
# processus du logiciel fermés avant son installeur : fermeture normale demandée (fenêtre), puis forcée au bout de 8 s
function Close-SoftProc($List) {
    $Sync.SoftRun.Items["$($Sync.SoftRun.Cur)"].Phase = 'fermeture du logiciel'
    # jamais de processus du système ou de la session Windows (fermés de force = déconnexion, écran noir ou arrêt du poste),
    # ni hors de la session de l'utilisateur
    $crit = 'System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'lsaiso', 'svchost', 'dwm', 'explorer', 'sihost', 'fontdrvhost', 'ctfmon', 'taskhostw', 'RuntimeBroker', 'StartMenuExperienceHost', 'ShellExperienceHost', 'SearchHost', 'TextInputHost', 'MsMpEng', 'NisSrv', 'SecurityHealthService', 'audiodg', 'spoolsv', 'conhost', 'powershell'
    $live = @(foreach ($c in $List) { if ($c) { Get-Process -Id $c.Pid -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID -and $crit -notcontains $_.ProcessName -and $_.SessionId -eq $Sync.UserSession } } })
    if (-not $live.Count) { return }
    $names = @($live | ForEach-Object { $_.ProcessName })
    foreach ($p in $live) { try { [void]$p.CloseMainWindow() } catch { Write-Ignored 'Fermeture du logiciel' $_ } }
    $t0 = [DateTime]::Now
    while (([DateTime]::Now - $t0).TotalSeconds -lt 8 -and @($live | Where-Object { -not $_.HasExited }).Count) { Start-Sleep -Milliseconds 300; foreach ($p in $live) { $p.Refresh() } }
    $left = @($live | Where-Object { -not $_.HasExited })
    foreach ($p in $left) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { Write-Ignored 'Fermeture forcée du logiciel' $_ } }
    # noms relevés avant la fermeture : un processus terminé n'a plus de nom (avant : liste vide « : . »)
    Write-TaskLog ('Fermés avant l''opération (bloquaient le dossier du logiciel) : {0}{1}.' -f ((@($names) | Select-Object -Unique) -join ', '), $(if ($left.Count) { " - $($left.Count) $(Get-Plural $left.Count 'fermé' 'fermés') de force" } else { '' }))
    Start-Sleep -Milliseconds 800
}
function Invoke-StoreUpdate($List, [double]$P0 = 0, [double]$P1 = 100) {
    [void][Reflection.Assembly]::LoadWithPartialName('System.Runtime.WindowsRuntime')
    $mt = $null; $itT = $null
    try {
        $mt = [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager, Windows.ApplicationModel.Store.Preview.InstallControl, ContentType = WindowsRuntime]
        $itT = [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem, Windows.ApplicationModel.Store.Preview.InstallControl, ContentType = WindowsRuntime]
    } catch { Write-Ignored 'Microsoft Store (types WinRT)' $_ }
    if (-not $mt -or -not $itT) {
        Write-TaskLog 'Microsoft Store : interface de mise à jour (AppInstallManager) indisponible sur ce poste.' 'ERROR'
        foreach ($x in $List) { Set-SoftItem "$($x.Id)" @{ State = 'fail'; Code = 0; End = [DateTime]::Now } }
        return
    }
    $asTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0].MakeGenericMethod($itT)
    $mgr = [Activator]::CreateInstance($mt)
    $req = @{}
    foreach ($x in $List) {
        Set-SoftItem "$($x.Id)" @{ State = 'run'; Phase = 'vérification'; Pct = -1 }
        try { $req["$($x.Id)"] = $asTask.Invoke($null, @($mgr.UpdateAppByPackageFamilyNameAsync("$($x.Pfn)"))) } catch { $req["$($x.Id)"] = $_.Exception }
    }
    $pending = @{}; $nUp = 0; $nOk = 0; $nNo = 0; $nKo = 0; $nWt = 0; $done = 0
    # réponses attendues 2 min en tout (pas 2 min par application) ; Task.Result après un délai dépassé bloquait sans fin
    $limit = [DateTime]::Now.AddMinutes(2)
    foreach ($x in $List) {
        $id = "$($x.Id)"; $t = $req[$id]; $item = $null; $err = $null
        if ($t -is [Exception]) { $err = $t }
        else {
            try {
                $ms = [int][math]::Max([double]0, ($limit - [DateTime]::Now).TotalMilliseconds)
                if ($t.Wait($ms)) { $item = $t.Result } else { $err = [TimeoutException]::new('pas de réponse du Store en 2 minutes') }
            }
            catch { $err = $_.Exception }
        }
        if ($err) { while ($err.InnerException) { $err = $err.InnerException } }
        $done++; $Sync.TaskPct = [int]($P0 + ($P1 - $P0) * 0.5 * $done / [math]::Max([double]1, $List.Count))
        if ($err -is [IO.FileNotFoundException]) {
            $nNo++
            Set-SoftItem $id @{ State = 'ok'; Note = 'hors Store'; NoteBrush = 'MutedBrush'; Phase = ''; End = [DateTime]::Now }
        }
        elseif ($err) {
            $nKo++
            Set-SoftItem $id @{ State = 'fail'; Code = $err.HResult; End = [DateTime]::Now }
            Write-TaskLog ('{0} : {1}' -f $x.Name, $err.Message) 'WARN'
        }
        elseif ($null -eq $item) {
            # rien à installer : version relue, la mise à jour a pu être posée entre-temps par Windows (mises à jour
            # automatiques du Store, déclenchées parfois dès la recherche)
            $now = Get-StoreAppVersion $x.Pfn
            if ($now -and $x.From -and $now -ne "$($x.From)") {
                $nUp++
                Set-SoftItem $id @{ State = 'ok'; Note = ('mis à jour ({0} > {1})' -f $x.From, $now); NoteBrush = 'OkFgBrush'; Phase = ''; Pct = 100; To = $now; End = [DateTime]::Now }
                Write-TaskLog ('{0} : mis à jour par le Store ({1} > {2}).' -f $x.Name, $x.From, $now) 'OK'
                Add-StoreHistory $x $now
            }
            else { $nOk++; Set-SoftItem $id @{ State = 'ok'; Clear = $true; Note = 'à jour'; NoteBrush = 'MutedBrush'; Phase = ''; End = [DateTime]::Now } }
        }
        else {
            $pending[$id] = @{ Item = $item; X = $x }
            Set-SoftItem $id @{ Phase = 'mise à jour trouvée' }
            Write-TaskLog ('{0} : mise à jour trouvée par le Store, installation...' -f $x.Name)
        }
    }
    # installations en cours : avancement réel de chacune (téléchargement / installation, pourcentage), 30 min au plus
    $t0 = [DateTime]::Now; $tot = $pending.Count
    while ($pending.Count -and ([DateTime]::Now - $t0).TotalMinutes -lt 30 -and -not $Sync.Cancel) {
        foreach ($id in @($pending.Keys)) {
            $a = $pending[$id]; $s = $null; try { $s = $a.Item.GetCurrentStatus() } catch { Write-Ignored 'Microsoft Store (état de l''installation)' $_ }
            if (-not $s) { continue }
            $st = "$($s.InstallState)"
            Set-SoftItem $id @{ Phase = $(switch ($st) { 'Downloading' { 'téléchargement' } 'Installing' { 'installation' } 'Pending' { 'en file d''attente' } 'Starting' { 'démarrage' } 'AcquiringLicense' { 'licence' } default { "Store : $st" } }); Pct = [int]$s.PercentComplete }
            if ($st -notin 'Completed', 'Canceled', 'Error') { continue }
            # annulée par le Store juste après la demande (plusieurs demandes simultanées, mise à jour automatique du Store
            # en cours) : version relue, puis une seule nouvelle demande. Avant : échec direct (0x80004004)
            if ($st -eq 'Canceled' -and -not $a.Retry) {
                $now = Get-StoreAppVersion $a.X.Pfn
                if (-not ($now -and $a.X.From -and $now -ne "$($a.X.From)")) {
                    $a.Retry = $true
                    try {
                        $t = $asTask.Invoke($null, @($mgr.UpdateAppByPackageFamilyNameAsync("$($a.X.Pfn)")))
                        if ($t.Wait(60000) -and $t.Result) { $a.Item = $t.Result; Write-TaskLog ('{0} : annulée par le Store, nouvelle demande.' -f $a.X.Name); continue }
                    } catch { Write-Ignored 'Microsoft Store (nouvelle demande)' $_ }
                }
            }
            # 0x80073D02 (paquet en cours d'utilisation) : application ouverte, ou lancée seule juste après son installation (HP
            # Support Assistant...) ; ses processus sont fermés puis une seule nouvelle demande est faite. Avant : échec direct
            if ($st -eq 'Error' -and -not $a.InUse) {
                $hr0 = 0; try { if ($s.ErrorCode) { $hr0 = [int]$s.ErrorCode.HResult } } catch { $null = $_ }
                if (('{0:X8}' -f $hr0) -eq '80073D02') {
                    $a.InUse = $true
                    $nk = Stop-PackageProcess $a.X.Pfn
                    Write-TaskLog ('{0} : application ouverte pendant la mise à jour, {1} {2}, nouvelle demande au Store.' -f $a.X.Name, $nk, (Get-Plural $nk 'processus fermé' 'processus fermés'))
                    try {
                        $t = $asTask.Invoke($null, @($mgr.UpdateAppByPackageFamilyNameAsync("$($a.X.Pfn)")))
                        if ($t.Wait(60000) -and $t.Result) { $a.Item = $t.Result; continue }
                    } catch { Write-Ignored 'Microsoft Store (nouvelle demande)' $_ }
                }
            }
            $pending.Remove($id)
            if ($st -eq 'Completed') {
                $now = Get-StoreAppVersion $a.X.Pfn
                # application ouverte : nouvelle version posée à côté, prise en compte à sa réouverture
                if ($now -and $now -eq "$($a.X.From)") {
                    $nWt++; Set-SoftItem $id @{ State = 'pend'; Phase = ''; Pct = 100; End = [DateTime]::Now }
                    Write-TaskLog ('{0} : installée par le Store, prise en compte à la réouverture de l''application (version encore {1}).' -f $a.X.Name, $now) 'WARN'
                    continue
                }
                $nUp++; Set-SoftItem $id @{ State = 'ok'; Note = $(if ($now) { 'mis à jour ({0} > {1})' -f $a.X.From, $now } else { 'mis à jour' }); NoteBrush = 'OkFgBrush'; Phase = ''; Pct = 100; To = $now; End = [DateTime]::Now }
                Write-TaskLog ('{0} : mis à jour{1}.' -f $a.X.Name, $(if ($now) { " ($($a.X.From) > $now)" } else { '' })) 'OK'
                Add-StoreHistory $a.X $now
            } else {
                $nKo++; $hr = 0; try {
                    if ($s.ErrorCode) { $hr = [int]$s.ErrorCode.HResult }
                } catch { Write-Ignored 'Microsoft Store (code d''erreur)' $_ }
                Set-SoftItem $id @{ State = 'fail'; Code = $hr; End = [DateTime]::Now }
                Write-TaskLog $(if (('{0:X8}' -f $hr) -eq '80073D02') { '{0} : mise à jour impossible, application encore ouverte (0x80073D02) : la fermer puis relancer la mise à jour.' -f $a.X.Name } else { '{0} : {1} (0x{2:X8}).' -f $a.X.Name, $st, $hr }) 'WARN'
            }
        }
        $Sync.TaskPct = [int]($P0 + ($P1 - $P0) * (0.5 + 0.5 * ($tot - $pending.Count) / [math]::Max([double]1, $tot)))
        Start-Sleep -Milliseconds 500
    }
    foreach ($id in @($pending.Keys)) { Set-SoftItem $id @{ State = 'skip'; Phase = $(if ($Sync.Cancel) { 'interrompu' } else { 'délai dépassé' }); End = [DateTime]::Now } }
    $Sync.SoftRun.Ok += $nUp + $nOk + $nNo + $nWt; $Sync.SoftRun.Fail += $nKo
    Write-TaskLog ('Microsoft Store : {0} {1}, {2} {3}, {4} à jour{5}{6}{7}.' -f $List.Count, (Get-Plural $List.Count 'application vérifiée' 'applications vérifiées'), $nUp, (Get-Plural $nUp 'mise à jour installée' 'mises à jour installées'), $nOk, $(if ($nWt) { ", $nWt à rouvrir pour finir" } else { '' }), $(if ($nNo) { ", $nNo hors Store" } else { '' }), $(if ($nKo) { ", $nKo en échec" } else { '' })) $(if ($nKo) { 'WARN' } else { 'OK' })
}
# processus d'une application du Store (tous les comptes) : ceux lancés depuis le dossier du paquet, fermés pour que le Store
# puisse le remplacer ; nombre de processus fermés
function Stop-PackageProcess([string]$Pfn) {
    $nm = ($Pfn -split '_')[0]; $n = 0
    $locs = @(Get-AppxPackage -AllUsers -Name $nm -ErrorAction SilentlyContinue | ForEach-Object { "$($_.InstallLocation)".TrimEnd('\') } | Where-Object { $_ } | Select-Object -Unique)
    if (-not $locs.Count) { return 0 }
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        $path = try { "$($p.Path)" } catch { '' }
        if (-not $path) { continue }
        foreach ($l in $locs) {
            if ($path.StartsWith($l + '\', [StringComparison]::OrdinalIgnoreCase)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop; $n++ } catch { Write-Ignored "Fermeture de $($p.ProcessName)" $_ }; break }
        }
    }
    if ($n) { Start-Sleep -Seconds 2 }
    $n
}
# codes winget de réussite à redémarrage (0x8A150109 : redémarrer pour terminer, 0x8A15010B : redémarrage lancé par
# l'installeur) ramenés à 0, pour une installation, une désinstallation ou une réinstallation (avant : désinstallation réussie
# relancée en interactif puis dite en échec)
function ConvertTo-SoftRc($Rc) {
    if ($Rc -notin -1978334967, -1978334965) { return $Rc }
    Write-TaskLog ('Terminé : redémarrage du poste nécessaire (code winget 0x{0:X8}).' -f $Rc) 'WARN'
    $Sync.SoftRun.Reboot = $true
    0
}
# logiciel encore inventorié par winget ; $null si l'inventaire est illisible
function Test-SoftPresent([string]$LocalId) {
    try { Import-Module Microsoft.WinGet.Client -ErrorAction Stop; @(Get-WinGetPackage -Id $LocalId -MatchOption Equals -ErrorAction Stop).Count -gt 0 } catch { Write-Ignored 'Contrôle après désinstallation' $_; $null }
}
# Installation d'applications du catalogue (onglet Applications) : même moteur que les mises à jour (winget install)
function Invoke-Task_AppInstall { Invoke-Task_SoftUpgrade }
# bilan de fin par sorte d'action : installations et mises à jour, réinstallations, désinstallations. Avant : « 0/1 logiciel
# mis à jour » après une désinstallation réussie, comptée comme une mise à jour manquée
function Get-SoftRunBalance($List, $Items) {
    foreach ($k in @(@('install', 'installé', 'installés'), @('up', 'mis à jour', 'mis à jour'), @('reinstall', 'réinstallé', 'réinstallés'), @('uninstall', 'désinstallé', 'désinstallés'))) {
        $l = @($List | Where-Object { $_ -and $(if ($_.Mode -eq 'reinstall') { 'reinstall' } elseif ($_.Mode) { 'uninstall' } elseif ($_.Install) { 'install' } else { 'up' }) -eq $k[0] }); if (-not $l.Count) { continue }
        $ok = @($l | Where-Object { $it = $Items["$($_.Id)"]; $it -and "$($it.State)" -in 'ok', 'pend' -and "$($it.Note)" -ne 'encore présent' }).Count
        # mise à jour prise en compte à la réouverture du logiciel : dite à part, avec les noms
        $wt = @($l | Where-Object { $it = $Items["$($_.Id)"]; $it -and "$($it.State)" -eq 'pend' } | ForEach-Object { "$($_.Name)" })
        if ($wt.Count -and $k[0] -eq 'up') { @{ Text = '{0} {1} à rouvrir pour finir la mise à jour : {2}.' -f $wt.Count, (Get-Plural $wt.Count 'logiciel' 'logiciels'), ($wt -join ', '); Level = 'WARN' }; $ok -= $wt.Count }
        @{ Text = '{0}/{1} {2} {3}.' -f $ok, $l.Count, (Get-Plural $l.Count 'logiciel' 'logiciels'), (Get-Plural $l.Count $k[1] $k[2]); Level = $(if ($ok -eq $l.Count) { 'OK' } else { 'WARN' }) }
    }
}
# installation MSI d'un autre programme en cours (Windows n'en accepte qu'une à la fois, erreur 1618) : attente de sa fin,
# $MaxSec secondes au plus. Vrai si la voie est libre
function Wait-MsiFree([int]$MaxSec, [string]$Name = 'Global\_MSIExecute') {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $free = $true; $m = $null
        try {
            $m = [Threading.Mutex]::OpenExisting($Name, [Security.AccessControl.MutexRights]::Synchronize)
            try { $free = $m.WaitOne(0) } catch [Threading.AbandonedMutexException] { $free = $true }
            if ($free) { $m.ReleaseMutex() }
        } catch [Threading.WaitHandleCannotBeOpenedException] { $free = $true }
        catch { $free = $false }
        finally { if ($m) { $m.Dispose() } }
        if ($free) { return $true }
        if ($Sync.Cancel -or $sw.Elapsed.TotalSeconds -ge $MaxSec) { return $false }
        Start-Sleep -Seconds 1
    }
}
function Invoke-Task_SoftUpgrade {
    $list = @($Sync.Params.Soft); $ok = 0; $i = 0
    $Sync.SoftSkip = [hashtable]::Synchronized(@{})
    $Sync.SoftRun = [hashtable]::Synchronized(@{ Count = $list.Count; Index = 0; Cur = ''; Ok = 0; Fail = 0; Items = [hashtable]::Synchronized(@{}) })
    foreach ($x in $list) { $Sync.SoftRun.Items["$($x.Id)"] = [hashtable]::Synchronized(@{ State = 'wait'; Phase = ''; Pct = -1; Code = 0; Name = "$($x.Name)"; From = "$($x.From)"; To = "$($x.To)"; End = $null; Out = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new()) }) }
    # winget d'abord (un logiciel après l'autre), puis les applications du Microsoft Store (demandes au Store en parallèle) ;
    # avancement global réparti au prorata du nombre de logiciels de chaque groupe
    # mises à jour Store par le Store ; désinstallations / réinstallations (Mode) toujours par winget
    $isStoreUp = { param($X) "$($X.Src)" -eq 'store' -and $X.Pfn -and -not $X.Mode }
    $stl = @($list | Where-Object { & $isStoreUp $_ }); $list = @($list | Where-Object { -not (& $isStoreUp $_) })
    $nAll = [math]::Max([double]1, $list.Count + $stl.Count); $Sync.SoftRun.Store = $stl.Count -gt 0
    $wg = $(if ($list.Count) { Find-Winget } else { $null })
    foreach ($x in $list) {
        if ($Sync.Cancel) {
            Write-TaskLog 'Interrompu : logiciels suivants non mis à jour.' 'WARN'
            foreach ($y in $list) { if ($Sync.SoftRun.Items["$($y.Id)"].State -eq 'wait') { Set-SoftItem "$($y.Id)" @{ State = 'skip' } } }
            break
        }
        $i++; $Sync.TaskPct = [int](100 * ($i - 1) / $nAll)
        # exclu des mises à jour pendant la tâche (fenêtre Logiciels) : non lancé. Avant : liste figée au lancement, logiciel
        # exclu en cours de tâche mis à jour quand même
        if (-not $x.Install -and $Sync.SoftSkip -and $Sync.SoftSkip["$($x.Id)"]) {
            Write-TaskLog ('{0} : exclu des mises à jour pendant la tâche, non mis à jour.' -f $x.Name) 'INFO'
            Set-SoftItem "$($x.Id)" @{ State = 'skip'; Phase = 'exclu'; End = [DateTime]::Now }
            continue
        }
        $Sync.SoftRun.Index = $i; $Sync.SoftRun.Cur = "$($x.Id)"; Set-SoftItem "$($x.Id)" @{ State = 'run'; Phase = 'préparation'; Pct = -1 }
        Write-TaskLog $(if ($x.Install) { 'Installation de {0} ({1})' -f $x.Name, $x.Id } else { '{0} ({1}) : {2} > {3}' -f $x.Name, $x.Src, $x.From, $x.To }) 'STEP'
        # winget testé avant toute fermeture de programme : sans lui, rien n'est installé et les programmes de l'utilisateur
        # (travail non enregistré) restent ouverts
        if (-not $wg) {
            Write-TaskLog 'winget introuvable : logiciel non mis à jour.' 'ERROR'
            $Sync.SoftRun.Fail++; Set-SoftItem "$($x.Id)" @{ State = 'fail'; Phase = 'winget introuvable'; Pct = -1; End = [DateTime]::Now }
            continue
        }
        if ($x.Lock -and $x.Mode -ne 'reinstall') { $cl = @(Find-SoftLocker $x.Lock); if ($cl.Count) { Close-SoftProc $cl } }
        if ($x.Mode) { Invoke-SoftRemoveItem $x $wg; continue }
        # rattaché par correspondance de nom : winget ne le connaît pas comme installé, « install » pose la nouvelle version par-dessus ;
        # version installée illisible (Battle.net...) : « upgrade » ne peut pas comparer, dernière version posée par-dessus (--force)
        $verb = $(if ($x.Match -or $x.Unknown) { 'install' } else { 'upgrade' })
        # taille de l'installeur (progression du téléchargement calculée par l'interface)
        $Sync.SoftRun.Items["$($x.Id)"].Total = Get-WingetInstallerSize "$($x.Id)" $wg
        $args2 = @($verb, '-e', '--id', $x.Id, '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
        if ($x.Unknown) { $args2 += '--force'; Write-TaskLog 'Version installée illisible : dernière version installée par-dessus l''existante (winget install --force).' }
        # catalogue d'applications : source imposée (msstore pour les applications du Microsoft Store)
        if ($x.Source) { $args2 += @('--source', "$($x.Source)") }
        # retour à une version précédente (Historique) : cette version posée par-dessus l'installée
        if ($x.Ver) { $args2 = @('install', '-e', '--id', $x.Id, '--version', $x.Ver, '--force', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity'); Write-TaskLog ('Retour à la version {0}.' -f $x.Ver) }
        # avancement réel lu dans la sortie de winget : étape + pourcentage du logiciel, report sur l'avancement global
        $id = "$($x.Id)"; $n = $nAll; $base = $i - 1
        $onLine = {
            param($t)
            $p = ConvertFrom-WingetLine $t; $it = $Sync.SoftRun.Items[$id]
            # sortie texte de winget gardée par logiciel (40 dernières lignes) : copiée avec l'erreur en cas d'échec
            if (-not $p) { if ($t -notmatch '^[-\\|/]$') { [void]$it.Out.Add($t); if ($it.Out.Count -gt 40) { $it.Out.RemoveAt(0) } }; return }
            if ($p.Phase) { $it.Phase = $p.Phase }
            $it.Pct = $p.Pct
            # téléchargement = 1re moitié du logiciel, installation = 2de moitié (durée inconnue : début de moitié)
            $frac = $(if ($it.Phase -eq 'téléchargement') { 0.5 * [math]::Max([double]0, $it.Pct) / 100 } elseif ($it.Phase -eq 'installation') { 0.5 + 0.5 * [math]::Max([double]0, $it.Pct) / 100 } elseif ($it.Phase -eq 'vérification') { 0.5 } else { 0 })
            $Sync.TaskPct = [int](100 * ($base + $frac) / $n)
        }
        $argsRun = $args2
        $rc = Invoke-SoftWinget $x $wg $argsRun $onLine   # $onLine appelé depuis Invoke-SoftTool : $id, $n et $base lus par portée dynamique (pas de GetNewClosure dans les runspaces)
        # 0x8A15002B « aucune mise à jour applicable » : manifeste winget incohérent avec l'installation (type d'installeur,
        # portée...) ; nouvelle version installée par-dessus l'existante (install --force), sans désinstallation
        if ($rc -eq -1978335189 -and -not $x.Ver -and -not $Sync.Cancel) {
            Write-TaskLog 'winget : aucune mise à jour applicable (0x8A15002B), installation de la nouvelle version par-dessus l''existante (--force).' 'WARN'
            $argsRun = @('install', '-e', '--id', $x.Id, '--force', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
            $rc = Invoke-SoftWinget $x $wg $argsRun $onLine
        }
        # Windows App Runtime (Microsoft.WindowsAppRuntime.x.y) : son installeur échoue (0x8A150006) quand des applications
        # utilisent le composant ; nouvel essai avec ses options documentées --quiet --force (ferme ces applications)
        if ($rc -eq -1978335226 -and "$($x.Id)" -like 'Microsoft.WindowsAppRuntime*' -and -not $Sync.Cancel) {
            Write-TaskLog 'Windows App Runtime : installeur en échec (0x8A150006, composant utilisé par des applications ouvertes) : nouvel essai en forçant la fermeture de ces applications (--quiet --force).' 'WARN'
            $rc = Invoke-SoftWinget $x $wg @('install', '-e', '--id', $x.Id, '--force', '--override', '--quiet --force', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') $onLine
        }
        # 0x8A15007D : paquet installé « pour l'utilisateur » (portable, Rufus...), refusé par winget depuis un contexte
        # administrateur : nouvel essai sous le compte de la session (même chemin que les applications connues pour s'installer
        # par compte, $AppUserScope)
        if ($rc -eq -1978335107 -and -not $x.User -and -not $Sync.Cancel) {
            Write-TaskLog 'Paquet installé pour l''utilisateur, refusé en administrateur (0x8A15007D) : nouvel essai sous le compte de la session.' 'WARN'
            $x.User = $true
            $rc = Invoke-SoftWinget $x $wg $args2 $onLine
        }
        # 0x8A150102 : installation d'un autre programme en cours (1618) : fin attendue (10 min au plus par logiciel), puis
        # nouvel essai, 3 au plus. Avant : échec immédiat, à relancer à la main
        $msiEnd = [DateTime]::Now.AddMinutes(10); $msiTry = 0
        while ($rc -eq -1978334974 -and $msiTry -lt 3 -and -not $Sync.Cancel) {
            $msiTry++
            Write-TaskLog 'Une autre installation est en cours sur ce poste : attente de sa fin, puis nouvel essai.' 'WARN'
            Set-SoftItem $id @{ Phase = 'attente d''une autre installation'; Pct = -1 }
            Start-Sleep -Seconds 5
            if (-not (Wait-MsiFree ([int][math]::Max([double]0, ($msiEnd - [DateTime]::Now).TotalSeconds)))) { break }
            $rc = Invoke-SoftWinget $x $wg $argsRun $onLine
        }
        # codes winget de réussite à redémarrage (0x8A150109 : redémarrer pour terminer, 0x8A15010B : redémarrage lancé par
        # l'installeur) et d'application déjà installée (0x8A150061, installation depuis le catalogue) : comptés en échec avant
        $rc = ConvertTo-SoftRc $rc
        if ($rc -eq -1978335135 -and $x.Install) { Write-TaskLog 'Déjà installé sur ce poste (0x8A150061) : rien à faire.' 'OK'; $rc = 0 }
        $good = $rc -eq 0
        # installeur terminé sans erreur : version réellement installée relue (certains logiciels, Discord, EA app...,
        # ne changent de version qu'au prochain lancement, ou s'installent pour un autre compte que celui de l'utilisateur)
        $now = $null
        if ($good -and -not $x.Match) {
            try {
                Import-Module Microsoft.WinGet.Client -ErrorAction Stop
                $now = "$(@(Get-WinGetPackage -Id $id -MatchOption Equals -ErrorAction Stop)[0].InstalledVersion)"
            } catch { Write-Ignored 'Vérification de la version installée' $_ }
        }
        if ($good -and $now -and $now -eq "$($x.From)") {
            $ok++
            $Sync.SoftRun.Ok++
            Set-SoftItem $id @{ State = 'pend'; Phase = ''; Pct = 100; End = [DateTime]::Now }
            Write-TaskLog ("Installeur terminé sans erreur, mais version toujours {0} : mise à jour finalisée au prochain lancement du logiciel, ou installée pour un autre compte que l'utilisateur." -f $now) 'WARN'
        }
        elseif ($good) {
            $ok++
            $Sync.SoftRun.Ok++
            Set-SoftItem $id @{ State = 'ok'; Phase = ''; Pct = 100; End = [DateTime]::Now; Now = "$now" }
            Write-TaskLog $(if ($now) { "Mis à jour (version installée : $now)." } else { 'Mis à jour.' }) 'OK'
            Add-PortableShortcut $x $id
        }
        elseif ($Sync.Cancel) {
            Set-SoftItem $id @{ State = 'skip'; Phase = 'interrompu'; End = [DateTime]::Now }
            Write-TaskLog 'Interrompu pendant l''installation.' 'WARN'
        }
        # 0x8A150114 : l'éditeur interdit la mise à jour par winget (Android Studio...) : ni échec ni nouvel essai forcé, logiciel
        # exclu des mises à jour à la fin de la tâche (Get-SoftEditorDone)
        elseif ($rc -eq -1978334956) {
            Set-SoftItem $id @{ State = 'skip'; Phase = 'editeur'; Pct = -1; End = [DateTime]::Now }
            Write-TaskLog ('{0} se met à jour uniquement depuis le logiciel lui-même (choix de son éditeur) : plus proposé ici.' -f $x.Name) 'WARN'
            continue
        }
        else {
            $Sync.SoftRun.Fail++
            Set-SoftItem $id @{ State = 'fail'; Code = $rc; End = [DateTime]::Now }
            Write-TaskLog ('Échec : code de retour {0} (0x{0:X8}).' -f $rc) 'ERROR'
        }
        # historique des mises à jour faites par l'application (une ligne JSON par logiciel), affiché dans la fenêtre Logiciels
        try {
            # échec : sortie de winget conservée (40 dernières lignes) pour « Copier l'erreur » depuis l'onglet Historique
            $rec = @{ Date = (Get-Date).ToString('o'); Name = "$($x.Name)"; Id = "$($x.Id)"; From = "$($x.From)"; To = "$($x.To)"; Ok = [bool]$good; Code = [int64]$rc; User = "$env:USERNAME"; Computer = "$env:COMPUTERNAME" }
            if (-not $good) { $rec.Out = @($Sync.SoftRun.Items["$($x.Id)"].Out) }
            $hl = ConvertTo-Json -Compress -InputObject $rec
            [_OlivM.SharedFile]::AppendText((Join-Path $Sync.LogRoot '_etat\logiciels-historique.jsonl'), $hl + [Environment]::NewLine)
        } catch { Write-Ignored 'Historique des mises à jour de logiciels' $_ }
    }
    foreach ($b in @(Get-SoftRunBalance $list $Sync.SoftRun.Items)) { Write-TaskLog $b.Text $b.Level }
    if ($stl.Count -and -not $Sync.Cancel) { $Sync.SoftRun.Cur = ''; Invoke-StoreUpdate $stl (100 * $list.Count / $nAll) 100 }
    elseif ($stl.Count) { foreach ($y in $stl) { Set-SoftItem "$($y.Id)" @{ State = 'skip' } } }
    $Sync.TaskPct = 100; $Sync.SoftRun.Cur = ''
    if ($Sync.SoftRun.Reboot) { Write-TaskLog 'Redémarrage du poste demandé par au moins un installeur.' 'WARN' }
    if ($ok) { Repair-BrokenShortcut }
}

# Paquet « portable » (exe sans installeur : Rufus, outils Sysinternals...) : winget le copie dans
# %LOCALAPPDATA%\Microsoft\WinGet\Packages et ajoute seulement un alias de ligne de commande, sans raccourci (rien dans le
# menu Démarrer). Raccourci ajouté dans le menu Démarrer du compte de la session, vers l'exe réel de l'alias.
function Add-PortableShortcut($X, [string]$Id) {
    try {
        $out = @($Sync.SoftRun.Items[$Id].Out) -join "`n"
        if ($out -notmatch '(?i)(alias de ligne de commande ajout|command line alias added)[^"]*"([^"]+)"') { return }
        $al = $Matches[2]; $prof = "$($Sync.UserProfile)"
        $lk = Join-Path $prof "AppData\Local\Microsoft\WinGet\Links\$al.exe"
        $exe = $null
        if (Test-Path -LiteralPath $lk) { $it = Get-Item -LiteralPath $lk -Force; $exe = $(if ($it.Target) { "$(@($it.Target)[0])" } else { $lk }) }
        if (-not $exe) { $exe = @(Get-ChildItem -LiteralPath (Join-Path $prof 'AppData\Local\Microsoft\WinGet\Packages') -Filter "$al*.exe" -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 | ForEach-Object { $_.FullName })[0] }
        if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { Write-TaskLog "Application portable (alias « $al ») : exe introuvable, pas de raccourci." 'INFO'; return }
        $nm = ("$($X.Name)" -replace '[\\/:*?"<>|]', '').Trim(); if (-not $nm) { $nm = $al }
        # raccourci préparé dans le dossier protégé de l'application puis copié par handle dans le profil (SafeFs.CopyFile :
        # jonction ou lien refusés sur tout le chemin). Avant : écrit par nom en administrateur, une jonction posée sur
        # « Programs » le plaçait dans le dossier Démarrage commun (lancé à l'ouverture de session de tous les comptes).
        # Raccourci homonyme existant conservé (jamais écrasé).
        $dir = Join-Path $prof 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'
        $f = Join-Path $dir "$nm.lnk"
        if ([IO.File]::Exists($f)) { Write-TaskLog "Application portable : raccourci « $nm » déjà présent dans le menu Démarrer, conservé." 'INFO'; return }
        $tmp = Join-Path $Sync.LogRoot ('_etat\raccourci-' + [guid]::NewGuid().ToString('N') + '.lnk')
        try {
            $ws = New-Object -ComObject WScript.Shell; $l = $ws.CreateShortcut($tmp); $l.TargetPath = $exe; $l.WorkingDirectory = Split-Path $exe; $l.IconLocation = "$exe,0"; $l.Save()
            [_OlivM.SafeFs]::CopyFile($tmp, $f, $prof)
        } finally { try { [IO.File]::Delete($tmp) } catch { $null = $_ } }
        Write-TaskLog "Application portable (sans installeur) : raccourci « $nm » ajouté au menu Démarrer ($exe). Commande « $al » aussi utilisable dans un terminal." 'OK'
    } catch { Write-TaskLog "Raccourci de l'application portable : $($_.Exception.Message)" 'WARN' }
}
# Raccourcis cassés par une mise à jour : certains installeurs déplacent l'exe (Epic Games Launcher : Program Files (x86) vers
# Program Files, Win32 vers Win64...) sans mettre à jour les raccourcis existants (« Problème de raccourci » au lancement).
# Bureaux et menus Démarrer (public et utilisateur) : cible absente remplacée par le même exe trouvé à l'emplacement
# équivalent ; aucun raccourci supprimé, aucune cible devinée hors de ces équivalences.
function Repair-BrokenShortcut {
    $pf = $env:ProgramFiles; $px = ${env:ProgramFiles(x86)}
    # Bureau et menu Démarrer de l'utilisateur de la session (avant : ceux du compte qui exécute l'application, autre compte
    # administrateur quand l'élévation se fait avec d'autres identifiants)
    $prof = "$($Sync.UserProfile)"; $usid = $null
    try { $usid = @(Get-ChildItem -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop | Where-Object { [Environment]::ExpandEnvironmentVariables("$($_.GetValue('ProfileImagePath'))") -eq $prof } | ForEach-Object { $_.PSChildName })[0] } catch { Write-Ignored 'Raccourcis (compte de la session)' $_ }
    $udesk = $(if ($prof -and $usid) { Get-BkFolderPath $usid $prof 'Desktop' } elseif ($prof) { Join-Path $prof 'Desktop' } else { [Environment]::GetFolderPath('Desktop') })
    $ustart = $(if ($prof) { Join-Path $prof 'AppData\Roaming\Microsoft\Windows\Start Menu' } else { [Environment]::GetFolderPath('StartMenu') })
    $dirs = @([Environment]::GetFolderPath('CommonDesktopDirectory'), $udesk, [Environment]::GetFolderPath('CommonStartMenu'), $ustart) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    try { $sh = New-Object -ComObject WScript.Shell } catch { Write-Ignored 'Raccourcis (WScript.Shell)' $_; return }
    $n = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $dirs -Recurse -Filter '*.lnk' -File -ErrorAction SilentlyContinue)) {
        try {
            $l = $sh.CreateShortcut($f.FullName); $t = "$($l.TargetPath)"
            if (-not $t -or $t -notmatch '\.exe$' -or (Test-Path -LiteralPath $t)) { continue }
            $c = [Collections.Generic.List[string]]::new()
            foreach ($v in @($t, ($t -replace '\\Win32\\', '\Win64\'), ($t -replace '\\Win64\\', '\Win32\'))) {
                $c.Add($v)
                if ($px -and $v.StartsWith($px + '\', 'OrdinalIgnoreCase')) { $c.Add($pf + $v.Substring($px.Length)) }
                elseif ($px -and $v.StartsWith($pf + '\', 'OrdinalIgnoreCase')) { $c.Add($px + $v.Substring($pf.Length)) }
            }
            $new = @($c | Where-Object { $_ -ne $t -and (Test-Path -LiteralPath $_) } | Select-Object -First 1)
            if (-not $new) { continue }
            $l.TargetPath = $new[0]
            if (-not $l.WorkingDirectory -or -not (Test-Path -LiteralPath $l.WorkingDirectory)) { $l.WorkingDirectory = Split-Path $new[0] }
            if ("$($l.IconLocation)" -like "$t*") { $l.IconLocation = "$($new[0]),0" }
            $l.Save(); $n++
            Write-TaskLog ('Raccourci réparé : {0} ({1} > {2}).' -f $f.Name, $t, $new[0]) 'OK'
        } catch { Write-Ignored ('Raccourci ' + $f.Name) $_ }
    }
    if ($n) { Write-TaskLog ('{0} {1} par une mise à jour.' -f $n, (Get-Plural $n 'raccourci réparé après avoir été cassé' 'raccourcis réparés après avoir été cassés')) 'OK' }
}
# Nom de paquet Appx accepté pour un retrait (revue 1.20.16, X-10) : $null si permis, sinon le motif. Get-AppxPackage -Name
# lit un motif générique : un nom vide, « * » ou « Microsoft.* » retirait les paquets de tous les comptes (Store, shell...).
# Nom exact uniquement (lettres, chiffres, point, tiret), jamais un composant de Windows (nom de famille protégé).
function Test-AppxName([string]$Name) {
    if (-not "$Name".Trim()) { return 'nom vide' }
    if ($Name -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-]{2,}$') { return "nom refusé (caractère générique ou invalide) : $Name" }
    $core = 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.Services.Store', 'Microsoft.DesktopAppInstaller', 'Microsoft.UI.Xaml', 'Microsoft.VCLibs', 'Microsoft.NET.', 'Microsoft.WindowsAppRuntime', 'Microsoft.SecHealthUI', 'Microsoft.AAD.', 'Microsoft.AccountsControl', 'Microsoft.LockApp', 'Microsoft.Win32WebViewHost', 'Microsoft.Windows.ShellExperienceHost', 'Microsoft.Windows.StartMenuExperienceHost', 'Microsoft.Windows.CloudExperienceHost', 'Microsoft.Windows.Search', 'Microsoft.Windows.SecHealthUI', 'MicrosoftWindows.', 'windows.', 'Microsoft.WebpImageExtension', 'Microsoft.HEIFImageExtension', 'Microsoft.VP9VideoExtensions'
    foreach ($c in $core) { if ($Name.StartsWith($c, [StringComparison]::OrdinalIgnoreCase)) { return "composant de Windows : $Name" } }
    $null
}
function Invoke-Task_AppxRemove {
    # paquets préinstallés lus une seule fois (requête lente, plusieurs secondes) au lieu d'une fois par application cochée
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
    foreach ($n in $Sync.Params.Appx) {
        Write-TaskLog "AppX : $n" 'STEP'
        $why = Test-AppxName "$n"
        if ($why) { Write-TaskLog "  non retiré : $why." 'WARN'; continue }
        $found = $false
        # nom exact (aucun motif) ; plus de 3 paquets distincts trouvés : anormal pour une application, rien n'est retiré
        $pk = @(Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $n -and -not $_.NonRemovable -and "$($_.SignatureKind)" -ne 'System' })
        if (@($pk | ForEach-Object { $_.PackageFamilyName } | Select-Object -Unique).Count -gt 3) { Write-TaskLog "  non retiré : $($pk.Count) paquets correspondent, nom trop large." 'WARN'; continue }
        foreach ($p in $pk) {
            $found = $true
            try {
                Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop
                Write-TaskLog "  supprimé : $($p.PackageFullName)" 'OK'
            }
            catch { Write-TaskLog "  échec : $($p.PackageFullName) - $($_.Exception.Message)" 'WARN' }
        }
        foreach ($p in @($prov | Where-Object { $_.DisplayName -eq $n })) {
            $found = $true
            try {
                Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null
                Write-TaskLog "  provisionnement retiré : $($p.PackageName)" 'OK'
            }
            catch { Write-TaskLog "  échec provisionnement : $($_.Exception.Message)" 'WARN' }
        }
        # revue 1.20.16, H-08 : aucun paquet trouvé (version classique homonyme, déjà retirée) : signalé dans le bilan
        if (-not $found) { Write-TaskLog '  non retiré : aucun paquet de ce nom installé (version classique du logiciel ou déjà retirée) ; une version classique se désinstalle depuis Mes applications.' 'WARN' }
    }
}

function Invoke-Task_Clean {
    $ids = @($Sync.Params.Clean)
    $total = [double]0
    # avancement réel lu par l'interface (Maintenance > Nettoyage, bilan sous la liste) : état de chaque élément, espace
    # libéré, part du travail faite. Poids d'un élément : moitié par élément, moitié selon sa taille mesurée avant le
    # nettoyage ; avancement aussi dossier par dossier dans un élément. Avant : aucun pourcentage, barre sans fin et rien
    # d'affiché sur ce qui était nettoyé
    $its = @(foreach ($id in $ids) { $CleanItems | Where-Object { $_.Id -eq $id } | Select-Object -First 1 })
    $sizes = @{}; $sum = [double]0
    foreach ($it in $its) {
        $s = [double]0
        if ($Sync.CleanSizes -and $Sync.CleanSizes.ContainsKey($it.Id)) { $s = [math]::Max([double]0, [double]$Sync.CleanSizes[$it.Id]) }
        $sizes[$it.Id] = $s; $sum += $s
    }
    $run = [hashtable]::Synchronized(@{ Order = [Collections.ArrayList]::Synchronized([Collections.ArrayList]::new()); Items = [hashtable]::Synchronized(@{}); Pct = [double]0; Cur = ''; Freed = [double]0; Done = $false; Start = [DateTime]::Now; End = $null })
    $nIt = [math]::Max(1, $its.Count)
    foreach ($it in $its) {
        $w = 0.5 / $nIt + $(if ($sum -gt 0) { 0.5 * $sizes[$it.Id] / $sum } else { 0.5 / $nIt })
        $run.Items[$it.Id] = [hashtable]::Synchronized(@{ Label = "$($it.Label)"; State = 'wait'; Freed = [double]0; Approx = $false; Left = 0; Msg = ''; W = $w })
        [void]$run.Order.Add($it.Id)
    }
    $Sync.CleanRun = $run
    $doneW = [double]0
    foreach ($it in $its) {
        $e = $run.Items[$it.Id]
        if ($Sync.Aborted) { $e.State = 'skip'; continue }
        $run.Cur = $it.Id; $e.State = 'run'; $run.Pct = 100 * $doneW; $Sync.TaskPct = $run.Pct
        Write-TaskLog ('--- {0} / {1}' -f $it.Group, $it.Label) 'STEP'
        try {
            if ($it.Pre) { & $it.Pre }
            if ($it.Clean) {
                # outil de Windows (points de restauration, pilotes, Windows.old...) : espace libéré mesuré sur le volume
                # $script:ClearLeft : éléments que Windows a refusé de supprimer, comptés par l'action (avant : « fait » quand même)
                $fb = Get-FreeSpace; $script:ClearLeft = 0
                & $it.Clean
                $e.Freed = [math]::Max([double]0, (Get-FreeSpace) - $fb); $e.Approx = $true; $e.Left = [int]$script:ClearLeft
            } else {
                $g = [double]0; $script:ClearLeft = 0; $script:ClearRecent = 0
                # Temp : fichiers de moins de 24 h gardés (installation en attente de redémarrage, pièce jointe ouverte...)
                $age = $(if ($it.Id -eq 'Temp') { 24 } else { 0 })
                $tg = @(Resolve-CleanTarget $it); $k = 0
                foreach ($t in $tg) {
                    if ($Sync.Aborted) { break }
                    if ($t.Kind -eq 'D') { $g += Clear-Folder $t.Path $age }
                    # fichier seul (miniatures...) : supprimé par handle, chemin réel contrôlé (Clear-Folder, 20a)
                    else { try { $r = [_OlivM.SafeFs]::Remove($t.Path, [IO.Path]::GetDirectoryName($t.Path), $false); if ($r[0]) { $g += $t.Len } else { $script:ClearLeft++ } } catch { $script:ClearLeft++ } }
                    $k++; $e.Freed = $g; $run.Pct = 100 * ($doneW + $e.W * $k / $tg.Count); $Sync.TaskPct = $run.Pct
                }
                Write-TaskLog $(if ($g -gt 0) { 'Libéré : {0}' -f (Format-Size $g) } else { 'Déjà vide : rien à libérer.' }) 'OK'
                if ($script:ClearLeft) { Write-TaskLog ('{0} {1} (fichier ouvert par une application ou accès refusé).' -f $script:ClearLeft, (Get-Plural $script:ClearLeft 'élément conservé' 'éléments conservés')) }
                if ($script:ClearRecent) { Write-TaskLog ('{0} {1} (moins de 24 h : peut-être encore utilisé).' -f $script:ClearRecent, (Get-Plural $script:ClearRecent 'fichier récent gardé' 'fichiers récents gardés')) }
                $total += $g; $e.Freed = $g; $e.Left = [int]$script:ClearLeft
            }
            $e.State = $(if ($Sync.Aborted) { 'stop' } elseif ($e.Left) { 'warn' } else { 'ok' })
        } catch { $e.State = 'fail'; $e.Msg = $_.Exception.Message; Write-TaskLog $_.Exception.Message 'ERROR' }
        finally { if ($it.Post) { try { & $it.Post } catch { Write-Ignored 'Remise en route après nettoyage' $_ } } }
        $run.Freed += $e.Freed; $doneW += $e.W; $run.Pct = 100 * $doneW; $Sync.TaskPct = $run.Pct
    }
    $run.Cur = ''; if (-not $Sync.Aborted) { $run.Pct = 100 }; $run.End = [DateTime]::Now; $run.Done = $true
    Write-TaskLog $(if ($total -gt 0) { 'Total libéré (hors composants Windows) : {0}' -f (Format-Size $total) } else { 'Total libéré (hors composants Windows) : rien, éléments déjà vides.' }) 'BILAN'
}

# ---------- Sauvegarde et restauration de la configuration (Maintenance > Installation propre de Windows), reprise de la
# sauvegarde du poste de la version professionnelle : éléments choisis dans la fenêtre, copies par robocopy (attributs et dates
# gardés, jonctions non suivies). Dossier : <destination>\Sauvegarde_<poste>_<date>, contenu décrit par sauvegarde.json
# (réglages, paramètres et liste des applications lus par l'interface, fichiers copiés ici).
$BkBrowsers = [ordered]@{
    Chrome  = @{ Dir = 'AppData\Local\Google\Chrome\User Data'; Proc = 'chrome' }
    Edge    = @{ Dir = 'AppData\Local\Microsoft\Edge\User Data'; Proc = 'msedge' }
    Brave   = @{ Dir = 'AppData\Local\BraveSoftware\Brave-Browser\User Data'; Proc = 'brave' }
    Opera   = @{ Dir = 'AppData\Roaming\Opera Software\Opera Stable'; Proc = 'opera' }
    Vivaldi = @{ Dir = 'AppData\Local\Vivaldi\User Data'; Proc = 'vivaldi' }
    Firefox = @{ Dir = 'AppData\Roaming\Mozilla\Firefox'; Proc = 'firefox' }
}
# fichiers d'un profil Chromium qui portent les données de l'utilisateur (pas les caches)
$BkChromiumFiles = 'Bookmarks', 'Bookmarks.bak', 'Login Data', 'Login Data For Account', 'Web Data', 'History', 'Favicons', 'Preferences', 'Secure Preferences', 'Shortcuts', 'Top Sites'
$BkAppData = 'AppData\Roaming\Microsoft\Credentials', 'AppData\Roaming\Microsoft\Vault', 'AppData\Roaming\Microsoft\Protect', 'AppData\Roaming\Microsoft\Signatures', 'AppData\Local\Microsoft\Credentials', 'AppData\Local\Microsoft\Vault'
# dossiers personnels : nom affiché, valeur de User Shell Folders (emplacement réel, déplacé vers OneDrive ou un autre disque)
$BkFolders = [ordered]@{
    Desktop   = @('Bureau', 'Desktop'); Documents = @('Documents', 'Personal'); Pictures = @('Images', 'My Pictures')
    Music     = @('Musique', 'My Music'); Videos = @('Vidéos', 'My Video'); Downloads = @('Téléchargements', '{374DE290-123F-4565-9164-39C4925E467B}')
}
function Get-BkFolderPath([string]$Sid, [string]$Prof, [string]$Key) {
    $v = (Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$Sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -Name $BkFolders[$Key][1] -ErrorAction SilentlyContinue).($BkFolders[$Key][1])
    $p = $(if ($v) { "$v" -replace '(?i)%USERPROFILE%', $Prof } else { Join-Path $Prof $Key })
    [Environment]::ExpandEnvironmentVariables($p)
}
# Emplacement de l'utilisateur lu ou écrit en administrateur (sauvegarde et restauration) : motif du refus, $null si sûr.
# User Shell Folders est modifiable par l'utilisateur lui-même : « Bureau » réglé sur C:\Windows\System32 faisait écrire la
# restauration dans System32, « Documents » sur le profil d'un autre utilisateur faisait copier ses fichiers dans la sauvegarde.
# Accepté : sous le profil, ou ailleurs (D:\Documents...) hors de Windows, Program Files, ProgramData et des autres profils ;
# jamais à travers une jonction ou un lien (chemin réel du plus proche dossier existant identique au chemin demandé).
function Get-BkPathRefusal([string]$Path, [string]$Prof) {
    try {
        $n = [_OlivM.SafeFs]::Norm($Path); $pn = [_OlivM.SafeFs]::Norm($Prof)
        if ($n.Length -le 3 -or $n.StartsWith('\\')) { return "emplacement refusé ($Path)" }
        if (-not [_OlivM.SafeFs]::Under($n, $pn)) {
            $deny = @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, (Split-Path $pn))
            foreach ($d in $deny) { if ($d -and [_OlivM.SafeFs]::Under($n, [_OlivM.SafeFs]::Norm($d))) { return "hors du profil de l'utilisateur ($Path)" } }
        }
        $e = $n; while ($e -and -not [IO.Directory]::Exists($e)) { $e = [IO.Path]::GetDirectoryName($e) }
        if ($e) { $r = [_OlivM.SafeFs]::Real($e); if (-not $r -or -not $r.Equals($e, [StringComparison]::OrdinalIgnoreCase)) { return "passe par une jonction ou un lien ($Path)" } }
    } catch { return "emplacement illisible ($Path) : $($_.Exception.Message)" }
    $null
}
function Test-BkStop { [bool]($Sync.Cancel -or $Sync.Aborted) }
# dernière copie : fichiers non copiés (chemins)
$BkCopy = @{ Miss = @() }
# chemins cités par les lignes d'erreur de robocopy (« ERREUR 32 (0x00000020) Copie du fichier C:\... »), sans doublon ;
# fichier copié au 2e essai (même taille à l'arrivée) : retiré
function Get-RoboMiss([string]$Text, [string]$Src, [string]$Dst) {
    $l = [Collections.Generic.List[string]]::new(); $s = $Src.TrimEnd('\')
    foreach ($m in [regex]::Matches($Text, '(?m)\(0x[0-9A-Fa-f]{8}\).*?((?:[A-Za-z]:\\|\\\\)[^\r\n]+)')) {
        $p = $m.Groups[1].Value.Trim(); if ($l.Contains($p)) { continue }
        if ($p.StartsWith("$s\", [StringComparison]::OrdinalIgnoreCase)) {
            $t = $Dst.TrimEnd('\') + $p.Substring($s.Length)
            try { if ([IO.File]::Exists($p) -and [IO.File]::Exists($t) -and [IO.FileInfo]::new($p).Length -eq [IO.FileInfo]::new($t).Length) { continue } } catch { $null = $_ }
        }
        $l.Add($p)
    }
    , $l.ToArray()
}
# élément incomplet de la sauvegarde, dit à l'utilisateur à la fin et avant la restauration
function Get-BkMissText([string]$Name, [string[]]$Files) {
    $n = @($Files | Where-Object { $_ })
    if (-not $n.Count) { return "$Name : copie incomplète" }
    $t = (@($n | Select-Object -First 3 | ForEach-Object { [IO.Path]::GetFileName($_.TrimEnd('\')) }) -join ', ') + $(if ($n.Count -gt 3) { '...' } else { '' })
    '{0} : {1} {2} ({3})' -f $Name, $n.Count, $(if ($n.Count -gt 1) { 'fichiers non copiés' } else { 'fichier non copié' }), $t
}
function Test-BkAny([string]$Dir) { try { [IO.Directory]::Exists($Dir) -and @([IO.Directory]::EnumerateFileSystemEntries($Dir) | Select-Object -First 1).Count -gt 0 } catch { $false } }
# fichiers de 4 Go et plus d'un dossier (refusés par une clé en FAT32), jonctions non suivies
function Get-BkBigFile([string]$Dir) {
    $l = [Collections.Generic.List[string]]::new(); $st = [Collections.Generic.Stack[string]]::new(); $st.Push($Dir)
    while ($st.Count) {
        try {
            foreach ($f in [IO.DirectoryInfo]::new($st.Pop()).EnumerateFileSystemInfos()) {
                if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($f -is [IO.DirectoryInfo]) { $st.Push($f.FullName) } elseif ($f.Length -ge 4GB) { $l.Add($f.FullName) }
            }
        } catch { $null = $_ }
    }
    , $l.ToArray()
}
# robocopy : $Files vide = dossier entier (/E) ; code < 8 = réussite (fichiers copiés ou déjà identiques)
function Copy-Robo([string]$Src, [string]$Dst, [string[]]$Files = @(), [string[]]$Exclude = @(), [string[]]$ExcludeDir = @(), [string[]]$Extra = @()) {
    $BkCopy.Miss = @()
    if (Test-BkStop) { return $false }
    $a = @("`"$($Src.TrimEnd('\'))`"", "`"$($Dst.TrimEnd('\'))`"") + @($Files | ForEach-Object { "`"$_`"" })
    if (-not $Files.Count) { $a += '/E' }
    if ($Exclude.Count) { $a += '/XF'; $a += @($Exclude | ForEach-Object { "`"$_`"" }) }
    if ($ExcludeDir.Count) { $a += '/XD'; $a += @($ExcludeDir | ForEach-Object { "`"$_`"" }) }
    $a += $Extra
    $a += '/COPY:DAT', '/DCOPY:DAT', '/XJ', '/R:1', '/W:1', '/NP', '/NFL', '/NDL', '/NJH', '/NJS'
    $psi = [Diagnostics.ProcessStartInfo]::new((Join-Path $env:windir 'System32\robocopy.exe'), ($a -join ' '))
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $p = [Diagnostics.Process]::Start($psi); $Sync.ChildPid = $p.Id; $Sync.ChildName = 'ROBOCOPY'
    try { $txt = $p.StandardOutput.ReadToEnd(); $p.WaitForExit() } finally { $Sync.ChildPid = $null; $Sync.ChildName = $null }
    # copie arrêtée par l'utilisateur : le code d'un processus tué (1) passait pour une réussite
    if (Test-BkStop) { return $false }
    if ($p.ExitCode -ge 8) {
        $BkCopy.Miss = Get-RoboMiss $txt $Src $Dst
        Write-TaskLog ('Copie incomplète (robocopy {0}) : {1}' -f $p.ExitCode, $Src) 'WARN'
        foreach ($f in @($BkCopy.Miss | Select-Object -First 20)) { Write-TaskLog "Non copié : $f" 'WARN' }
        return $false
    }
    $true
}
# navigateurs et Outlook de l'utilisateur fermés avant la copie (fichiers verrouillés sinon)
function Close-BkProc([string[]]$Names) {
    $l = @(Get-Process -Name $Names -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $Sync.UserSession })
    if (-not $l.Count) { return }
    foreach ($p in $l) { try { [void]$p.CloseMainWindow() } catch { $null = $_ } }
    Start-Sleep -Seconds 4
    foreach ($p in @(Get-Process -Name $Names -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $Sync.UserSession })) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { $null = $_ } }
    Write-TaskLog ('Fermés avant la copie : {0}.' -f ((@($l | ForEach-Object { $_.ProcessName }) | Select-Object -Unique) -join ', '))
}
# PST de l'utilisateur : rattachés à ses profils Outlook (PR_PST_PATH) + dossiers habituels du profil
function Get-BkPst([string]$Sid, [string]$Prof) {
    $l = [Collections.Generic.List[string]]::new()
    foreach ($v in '16.0', '15.0') {
        foreach ($k in @(Get-ChildItem -LiteralPath "Registry::HKEY_USERS\$Sid\Software\Microsoft\Office\$v\Outlook\Profiles" -Recurse -ErrorAction SilentlyContinue)) {
            foreach ($n in '001f6700', '001e6700') {
                $b = (Get-ItemProperty -LiteralPath $k.PSPath -Name $n -ErrorAction SilentlyContinue).$n
                if (-not ($b -is [byte[]])) { continue }
                $t = $(if ($n -eq '001f6700') { [Text.Encoding]::Unicode.GetString($b) } else { [Text.Encoding]::Default.GetString($b) }).Trim([char]0).Trim()
                if ($t -match '(?i)\.pst$' -and [IO.File]::Exists($t) -and -not $l.Contains($t)) { $l.Add($t) }
            }
        }
    }
    foreach ($d in 'Documents\Fichiers Outlook', 'Documents\Outlook Files', 'AppData\Local\Microsoft\Outlook') {
        $p = Join-Path $Prof $d
        if ([IO.Directory]::Exists($p)) { foreach ($f in [IO.Directory]::GetFiles($p, '*.pst')) { if (-not $l.Contains($f)) { $l.Add($f) } } }
    }
    @($l)
}
# taille d'un dossier (fichiers lisibles, jonctions non suivies) et plus gros fichier (limite FAT32 de 4 Go sur la clé)
function Get-BkSize([string]$Dir) {
    $s = [double]0; $big = [double]0
    if (-not [IO.Directory]::Exists($Dir)) { return @(0, 0) }
    if ('_OlivM.DirSize' -as [type]) { $m = [_OlivM.DirSize]::Measure($Dir, $true); return @([double]$m[0], [double]$m[1]) }
    $st = [Collections.Generic.Stack[string]]::new(); $st.Push($Dir)
    while ($st.Count) {
        $d = $st.Pop()
        try {
            foreach ($f in [IO.DirectoryInfo]::new($d).EnumerateFileSystemInfos()) {
                if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($f -is [IO.DirectoryInfo]) { $st.Push($f.FullName) } else { $s += $f.Length; if ($f.Length -gt $big) { $big = $f.Length } }
            }
        } catch { $null = $_ }
    }
    @($s, $big)
}
function Invoke-Task_CfgBackup {
    $q = $Sync.Params.Cfg; $prof = "$($Sync.UserProfile)"; $parts = @($q.Parts); $sid = "$($q.Sid)"; $Sync.CfgDone = $null; $Sync.CfgMiss = @(); $Sync.CfgStop = $false
    $miss = [Collections.Generic.List[string]]::new()
    # dossier donné tel quel (déploiement sur la clé) ou dossier daté créé dans la destination choisie
    $dst = $(if ($q.Exact) { $q.Dest } else { Join-Path $q.Dest ('Sauvegarde_{0}_{1:yyyyMMdd-HHmm}' -f $env:COMPUTERNAME, (Get-Date)) })
    [void][IO.Directory]::CreateDirectory($dst)
    Write-TaskLog "Sauvegarde de la configuration de $($Sync.UserName) ($prof) dans $dst"
    $man = [ordered]@{ Application = 'Oliv_Maintenance'; Type = 'Sauvegarde'; Version = "$($q.Version)"; Date = (Get-Date).ToString('o'); Poste = $env:COMPUTERNAME; Compte = "$($Sync.UserName)"; Profil = $prof
        Parties = $parts; Reglages = $q.Reglages; Interface = $q.Interface; OngletsMasques = @($q.OngletsMasques); CartesMasquees = @($q.CartesMasquees)
        Applications = @($q.Apps); AutresApplications = @($q.Others); Manuels = @(); Navigateurs = @(); Pst = @(); AppData = @(); Dossiers = @(); Wifi = 0; Manquants = @() }
    $files = @($parts | Where-Object { $_ -in 'Browsers', 'Wifi', 'Printers', 'Pst', 'AppData', 'Folders' })
    $steps = [math]::Max(1, $files.Count); $i = 0; $ko = 0
    # dossiers personnels : taille contrôlée avant la copie (espace libre de la destination, fichiers de plus de 4 Go en FAT32)
    $fsys = ''; try { $fsys = "$(([IO.DriveInfo]::new([IO.Path]::GetPathRoot($dst))).DriveFormat)" } catch { $null = $_ }
    if ($parts -contains 'Folders') {
        $tot = [double]0; $big = @()
        foreach ($k in @($q.Folders)) { $p = Get-BkFolderPath $sid $prof $k; if (Get-BkPathRefusal $p $prof) { continue }; $r = Get-BkSize $p; $tot += $r[0]; if ($r[1] -ge 4GB) { $big += $BkFolders[$k][0] } }
        $free = [double]0; try { $free = [double]([IO.DriveInfo]::new([IO.Path]::GetPathRoot($dst))).AvailableFreeSpace } catch { $null = $_ }
        Write-TaskLog ('Dossiers personnels : {0} à copier, {1} libres sur la destination.' -f (Format-Size $tot), (Format-Size $free))
        if ($free -and $tot -gt $free - 200MB) { Write-TaskLog 'Espace insuffisant sur la destination : dossiers personnels non copiés (choisir moins de dossiers ou une autre destination).' 'ERROR'; $parts = @($parts | Where-Object { $_ -ne 'Folders' }); $ko++; $miss.Add('Dossiers personnels : rien n''a été copié, pas assez de place') }
        if ($fsys -eq 'FAT32' -and $big.Count) { Write-TaskLog ('Destination en FAT32 (clé USB) : fichiers de plus de 4 Go non copiés dans {0}.' -f ($big -join ', ')) 'WARN' }
    }
    if ($parts -contains 'Browsers' -or $parts -contains 'Pst') { Close-BkProc (@($BkBrowsers.Values | ForEach-Object { $_.Proc }) + 'OUTLOOK') }
    foreach ($part in $files) {
        if (Test-BkStop) { break }
        if ($parts -notcontains $part) { continue }
        $i++; $Sync.TaskPct = [int](100 * ($i - 1) / $steps)
        switch ($part) {
            'Browsers' {
                Write-TaskLog '--- Navigateurs (favoris, mots de passe, historique)' 'STEP'
                $seen = 0
                foreach ($b in $BkBrowsers.Keys) {
                    $src = Join-Path $prof $BkBrowsers[$b].Dir
                    if (-not [IO.Directory]::Exists($src)) { continue }
                    $why = Get-BkPathRefusal $src $prof; if ($why) { Write-TaskLog "$b non sauvegardé : $why." 'WARN'; $ko++; $miss.Add("$b : non sauvegardé"); continue }
                    $to = Join-Path $dst "Navigateurs\$b"
                    if ($b -eq 'Firefox') { $ok = Copy-Robo $src $to @() @('parent.lock') @('cache2', 'startupCache', 'crashes', 'minidumps') }
                    else {
                        # Opera : profil à la racine (anciennes versions) ou dans Default comme les autres
                        $bad = @(); $ok = Copy-Robo $src $to (@('Local State') + $(if ($b -eq 'Opera') { $BkChromiumFiles } else { @() })); $bad += $BkCopy.Miss
                        foreach ($pd in @([IO.Directory]::GetDirectories($src) | Where-Object { [IO.Path]::GetFileName($_) -match '^(Default|Profile \d+)$' })) {
                            $ok = (Copy-Robo $pd (Join-Path $to ([IO.Path]::GetFileName($pd))) $BkChromiumFiles) -and $ok; $bad += $BkCopy.Miss
                        }
                        $BkCopy.Miss = $bad
                    }
                    $seen++
                    # copie partielle inscrite aussi (avant : un seul fichier verrouillé et rien n'était restauré), et signalée
                    if ($ok) { $man.Navigateurs += $b; Write-TaskLog "$b : sauvegardé." 'OK' }
                    else { $ko++; $miss.Add((Get-BkMissText $b $BkCopy.Miss)); if (Test-BkAny $to) { $man.Navigateurs += $b } }
                }
                if (-not $seen) { Write-TaskLog 'Aucun navigateur pris en charge (Chrome, Edge, Brave, Opera, Vivaldi, Firefox) dans ce profil.' }
            }
            'Wifi' {
                Write-TaskLog '--- Réseaux Wi-Fi enregistrés (avec leurs clés)' 'STEP'
                $to = Join-Path $dst 'Wifi'; [void][IO.Directory]::CreateDirectory($to)
                [void](Invoke-Native (Join-Path $env:windir 'System32\netsh.exe') @('wlan', 'export', 'profile', 'key=clear', "folder=`"$to`""))
                $man.Wifi = @([IO.Directory]::GetFiles($to, '*.xml')).Count
                Write-TaskLog ('Réseaux Wi-Fi sauvegardés : {0}.' -f $man.Wifi) $(if ($man.Wifi) { 'OK' } else { 'INFO' })
            }
            'Printers' {
                Write-TaskLog '--- Imprimantes' 'STEP'
                $to = Join-Path $dst 'Imprimantes'; [void][IO.Directory]::CreateDirectory($to)
                $con = @(Get-ChildItem -LiteralPath "Registry::HKEY_USERS\$sid\Printers\Connections" -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName -replace ',', '\' })
                ConvertTo-Json -InputObject @($con) | Set-Content -LiteralPath (Join-Path $to 'connexions.json') -Encoding UTF8
                @(Get-Printer -ErrorAction SilentlyContinue | Select-Object Name, DriverName, PortName, Shared, Type) | Export-Csv -LiteralPath (Join-Path $to 'imprimantes.csv') -NoTypeInformation -Encoding UTF8 -Delimiter ';'
                $brm = Join-Path $env:windir 'System32\spool\tools\PrintBrm.exe'
                if ([IO.File]::Exists($brm)) {
                    $rc = Invoke-Native $brm @('-B', '-F', "`"$(Join-Path $to 'imprimantes.printerExport')`"")
                    if ($rc -ne 0) { Write-TaskLog "PrintBrm : code $rc (files et pilotes locaux non sauvegardés)." 'WARN'; $ko++; $miss.Add('Imprimantes : pilotes et files d''attente non sauvegardés') } else { Write-TaskLog 'Imprimantes, pilotes et ports sauvegardés (PrintBrm).' 'OK' }
                } else { Write-TaskLog 'PrintBrm absent : files et pilotes locaux non sauvegardés.' 'WARN' }
            }
            'Pst' {
                Write-TaskLog '--- Fichiers PST d''Outlook' 'STEP'
                $n = 0
                foreach ($f in @(Get-BkPst $sid $prof)) {
                    $n++; $to = Join-Path $dst "PST\$n"
                    if ($fsys -eq 'FAT32' -and [IO.FileInfo]::new($f).Length -ge 4GB) { Write-TaskLog ('{0} : plus de 4 Go, impossible sur une clé FAT32.' -f $f) 'WARN'; $ko++; $miss.Add(('{0} : plus de 4 Go, impossible sur cette clé (FAT32)' -f [IO.Path]::GetFileName($f))); continue }
                    if (Copy-Robo ([IO.Path]::GetDirectoryName($f)) $to @([IO.Path]::GetFileName($f))) { $man.Pst += @{ N = $n; Chemin = $f }; Write-TaskLog ('{0} ({1:N0} Mo) : sauvegardé.' -f $f, ([IO.FileInfo]::new($f).Length / 1MB)) 'OK' } else { $ko++; $miss.Add(('{0} : non sauvegardé' -f [IO.Path]::GetFileName($f))) }
                }
                if (-not $n) { Write-TaskLog 'Aucun PST pour ce compte.' }
            }
            'AppData' {
                Write-TaskLog '--- Identifiants Windows, coffre, signatures Outlook' 'STEP'
                foreach ($r in $BkAppData) {
                    $src = Join-Path $prof $r; if (-not [IO.Directory]::Exists($src)) { continue }
                    $why = Get-BkPathRefusal $src $prof; if ($why) { Write-TaskLog "$r non sauvegardé : $why." 'WARN'; $ko++; $miss.Add("Identifiants et signatures ($(Split-Path $r -Leaf)) : non sauvegardés"); continue }
                    if (Copy-Robo $src (Join-Path $dst $r)) { $man.AppData += $r; Write-TaskLog "$r : sauvegardé." 'OK' }
                    else { $ko++; $miss.Add((Get-BkMissText "Identifiants et signatures ($(Split-Path $r -Leaf))" $BkCopy.Miss)); if (Test-BkAny (Join-Path $dst $r)) { $man.AppData += $r } }
                }
            }
            'Folders' {
                Write-TaskLog '--- Dossiers personnels' 'STEP'
                foreach ($k in @($q.Folders)) {
                    if (Test-BkStop) { break }
                    $src = Get-BkFolderPath $sid $prof $k
                    if (-not [IO.Directory]::Exists($src)) { Write-TaskLog "$($BkFolders[$k][0]) : dossier absent ($src)." 'INFO'; continue }
                    $why = Get-BkPathRefusal $src $prof; if ($why) { Write-TaskLog "$($BkFolders[$k][0]) non sauvegardé : $why." 'WARN'; $ko++; $miss.Add("$($BkFolders[$k][0]) : non sauvegardé"); continue }
                    # fichiers OneDrive non téléchargés (attribut hors connexion) : robocopy les télécharge ; signalé
                    if ($src -match '(?i)\\OneDrive') { Write-TaskLog "$($BkFolders[$k][0]) est dans OneDrive : les fichiers en ligne seulement sont téléchargés pendant la copie." 'INFO' }
                    # dossier de la sauvegarde lui-même exclu (destination rangée dans un dossier sauvegardé : copie sans fin)
                    $to = Join-Path $dst "Dossiers\$k"; $fat = $fsys -eq 'FAT32'
                    $bigs = $(if ($fat) { Get-BkBigFile $src } else { @() })
                    $ok = Copy-Robo $src $to @() @('desktop.ini', 'Thumbs.db') @($dst) $(if ($fat) { @('/MAX:4294967295') } else { @() })
                    $bad = @($BkCopy.Miss) + @($bigs)
                    foreach ($f in @($bigs)) { Write-TaskLog "Non copié (plus de 4 Go, impossible sur cette clé en FAT32) : $f" 'WARN' }
                    if ($ok -and -not @($bigs).Count) { $man.Dossiers += $k; Write-TaskLog ('{0} : sauvegardé ({1}).' -f $BkFolders[$k][0], $src) 'OK' }
                    # copie partielle inscrite au manifeste : ce qui est copié sera restauré, ce qui manque est nommé
                    else { $ko++; $miss.Add((Get-BkMissText $BkFolders[$k][0] $bad)); if ($ok -or (Test-BkAny $to)) { $man.Dossiers += $k } }
                }
            }
        }
    }
    # logiciels hors winget et Microsoft Store : installeur copié (Installeurs\<n>\) ou lien de téléchargement gardé
    $mi = 0
    foreach ($m in @($q.Manual)) {
        $mi++; $f = $(if (-not $m.Install) { '' } elseif ("$($m.Msi)") { "$($m.Msi)" } elseif ("$($m.File)") { "$($m.File)" } else { '' })
        $e = [ordered]@{ Name = "$($m.Name)"; Fichier = ''; Url = $(if ($m.Install) { "$($m.Url)" } else { '' }); Site = "$($m.Site)" }
        if ($f) {
            if (-not [IO.File]::Exists($f)) { Write-TaskLog "$($m.Name) : installeur introuvable ($f)." 'WARN'; $ko++; $miss.Add("$($m.Name) : installeur non joint"); $man.Manuels += $e; continue }
            # copie de C:\Windows\Installer : nom lisible (nom du logiciel), extension gardée
            $nm = $(if ("$($m.Msi)") { (("$($m.Name)" -replace '[\\/:*?"<>|]', '_').Trim() + '.msi') } else { [IO.Path]::GetFileName($f) })
            $rel = "Installeurs\$mi\$nm"; $to = Join-Path $dst $rel
            try { [void][IO.Directory]::CreateDirectory((Split-Path $to)); [IO.File]::Copy($f, $to, $true); $e.Fichier = $rel; Write-TaskLog ('{0} : installeur joint ({1}, {2}).' -f $m.Name, $nm, (Format-Size ([IO.FileInfo]::new($to).Length))) 'OK' }
            catch { Write-TaskLog "$($m.Name) : copie de l'installeur impossible ($($_.Exception.Message))." 'WARN'; $ko++; $miss.Add("$($m.Name) : installeur non joint") }
        } elseif ($e.Url) { Write-TaskLog "$($m.Name) : lien de téléchargement gardé ($($e.Url))." 'OK' }
        else { Write-TaskLog ("$($m.Name) : pas d'installeur, listé dans le fichier affiché après la restauration" + $(if ($e.Site) { " (site de l'éditeur : $($e.Site))" } else { '' }) + '.') 'INFO' }
        $man.Manuels += $e
    }
    # l'application elle-même (installée sur le PC restauré ; lance la restauration sur un PC déployé par la clé)
    if ($q.Exe -and [IO.File]::Exists("$($q.Exe)")) {
        try { [IO.File]::Copy("$($q.Exe)", (Join-Path $dst 'Oliv_Maintenance.exe'), $true); Write-TaskLog 'Oliv_Maintenance copiée avec la sauvegarde.' 'OK' } catch { Write-TaskLog "Copie de l'application : $($_.Exception.Message)" 'WARN'; $ko++ }
    }
    # parties réellement faites (dossiers personnels retirés faute de place) ; sauvegarde interrompue marquée
    $man.Parties = @($parts); if (Test-BkStop) { $man.Interrompue = $true; $Sync.CfgStop = $true }
    $man.Manquants = $miss.ToArray(); $Sync.CfgMiss = $miss.ToArray()
    ConvertTo-Json -InputObject $man -Depth 6 | Set-Content -LiteralPath (Join-Path $dst 'sauvegarde.json') -Encoding UTF8
    # liste lisible des applications (réinstallées automatiquement / à réinstaller à la main)
    $mn = @($man.Manuels | ForEach-Object { $_.Name })
    $txt = @('Applications réinstallées automatiquement (winget / Microsoft Store) :') + @($q.Apps | ForEach-Object { '  ' + $_.Name + '  (' + $_.Id + ')' }) + '' + 'Installées depuis leur installeur ou leur lien :' + @($man.Manuels | ForEach-Object { '  ' + $_.Name + '  (' + $(if ($_.Fichier) { $_.Fichier } else { $_.Url }) + ')' }) + '' + 'À réinstaller à la main :' + @($q.Others | Where-Object { $mn -notcontains $_ } | ForEach-Object { '  ' + $_ })
    [IO.File]::WriteAllLines((Join-Path $dst 'applications.txt'), [string[]]$txt, [Text.UTF8Encoding]::new($true))
    $Sync.TaskPct = 100
    $Sync.CfgDone = $dst
    Write-TaskLog ('Sauvegarde {0} : {1}. Elle contient des mots de passe (navigateurs, Wi-Fi, identifiants) : la garder en lieu sûr.' -f $(if (Test-BkStop) { 'interrompue' } elseif ($ko) { "terminée avec $ko $(Get-Plural $ko 'erreur' 'erreurs')" } else { 'terminée' }), $dst) $(if ($ko -or (Test-BkStop)) { 'WARN' } else { 'OK' })
}
# winget prêt sur un PC tout juste installé : App Installer s'enregistre quelques minutes après la première ouverture de
# session ; enregistrement demandé puis attente (10 min au plus)
function Wait-Winget {
    $wg = Find-Winget; if ($wg) { return $wg }
    Write-TaskLog 'winget pas encore disponible (PC tout juste installé) : enregistrement d''App Installer et attente, 10 min au plus.' 'INFO'
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch { Write-TaskLog "Enregistrement d'App Installer : $($_.Exception.Message)" 'INFO' }
    $lim = [DateTime]::Now.AddMinutes(10)
    while (-not (Test-BkStop) -and [DateTime]::Now -lt $lim) { $wg = Find-Winget; if ($wg) { Write-TaskLog 'winget disponible.' 'OK'; return $wg }; Start-Sleep -Seconds 10 }
    $null
}
# déploiement par la clé : marqué fait et sauvegarde retirée de C:\Oliv_Deploiement une fois tout remis en place sans erreur ;
# sinon gardée, restauration reproposée au lancement suivant
function Complete-CfgDeploy($Q, [int]$Ko) {
    if (-not $Q.Deploy) { return }
    $src = "$($Q.Src)"
    if ($Ko -or (Test-BkStop)) { Write-TaskLog "Restauration incomplète : la copie de la sauvegarde reste dans $src et sera reproposée au prochain lancement. Elle peut contenir des mots de passe : la supprimer si elle ne sert plus." 'WARN'; return }
    try {
        Set-CfgDeployState $src { param($J) $J.Etat = 'fait' }
        [_OlivM.SafeFs]::RemoveTree($src)
        Write-TaskLog "Copie de la sauvegarde retirée du PC ($src) : elle contenait des mots de passe. L'originale reste sur la clé USB." 'OK'
    } catch { Write-TaskLog "Copie de la sauvegarde non retirée ($src) : $($_.Exception.Message). La supprimer à la main." 'WARN' }
}
function Set-CfgDeployState([string]$Src, [scriptblock]$Change) {
    $df = Join-Path (Split-Path $Src) 'deploiement.json'; if (-not [IO.File]::Exists($df)) { return }
    $j = Get-Content -LiteralPath $df -Raw -Encoding UTF8 | ConvertFrom-Json; & $Change $j
    [IO.File]::WriteAllText($df, (ConvertTo-Json -InputObject $j -Depth 4), [Text.UTF8Encoding]::new($false))
}
# partie remise en place sans erreur : dossiers à mots de passe retirés, partie notée faite (plus reproposée)
function Remove-CfgSecretPart([string]$Src, [string]$Part) {
    $d = @{ Browsers = 'Navigateurs'; Wifi = 'Wifi'; AppData = 'AppData' }[$Part]; if (-not $d) { return }
    try {
        Set-CfgDeployState $Src { param($J) $J | Add-Member -NotePropertyName Faits -NotePropertyValue @(@($J.Faits | Where-Object { $_ }) + $Part | Select-Object -Unique) -Force }
        $p = Join-Path $Src $d; if ([IO.Directory]::Exists($p)) { [_OlivM.SafeFs]::RemoveTree($p) }
    } catch { Write-TaskLog "Copie de la sauvegarde non retirée ($d) : $($_.Exception.Message). La supprimer à la main." 'WARN' }
}
function Invoke-Task_CfgRestore {
    $q = $Sync.Params.Cfg; $prof = "$($Sync.UserProfile)"; $src = $q.Src; $parts = @($q.Parts)
    # en échec tant que la fin n'est pas atteinte : une erreur imprévue arrête la tâche ici, et CfgManual déclarait alors la
    # restauration faite puis supprimait la copie de la sauvegarde
    $Sync.CfgKo = 1
    $man = Get-Content -LiteralPath (Join-Path $src 'sauvegarde.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-TaskLog ('Restauration de la sauvegarde de {0} ({1}, {2:dd/MM/yyyy HH:mm}) pour {3}' -f $man.Compte, $man.Poste, [DateTime]$man.Date, $Sync.UserName)
    $files = @($parts | Where-Object { $_ -in 'Browsers', 'Wifi', 'Printers', 'Pst', 'AppData', 'Folders' })
    $steps = [math]::Max(1, $files.Count); $i = 0; $ko = 0
    if ($parts -contains 'Browsers' -or $parts -contains 'Pst') { Close-BkProc (@($BkBrowsers.Values | ForEach-Object { $_.Proc }) + 'OUTLOOK') }
    foreach ($part in $files) {
        if (Test-BkStop) { break }
        $ko0 = $ko; $i++; $Sync.TaskPct = [int](100 * ($i - 1) / $steps)
        switch ($part) {
            'Browsers' {
                Write-TaskLog '--- Navigateurs' 'STEP'
                foreach ($b in @($man.Navigateurs)) {
                    $from = Join-Path $src "Navigateurs\$b"; if (-not [IO.Directory]::Exists($from) -or -not $BkBrowsers.Contains("$b")) { continue }
                    $why = Get-BkPathRefusal (Join-Path $prof $BkBrowsers["$b"].Dir) $prof; if ($why) { Write-TaskLog "$b non restauré : $why." 'WARN'; $ko++; continue }
                    if (Copy-Robo $from (Join-Path $prof $BkBrowsers["$b"].Dir)) { Write-TaskLog "$b : restauré (navigateur à installer s'il ne l'est pas encore)." 'OK' } else { $ko++ }
                }
                Write-TaskLog 'Mots de passe Chrome / Edge / Brave : lisibles seulement avec les clés Protect du même compte (Identifiants Windows restaurés) ; sinon passer par la synchronisation du navigateur.' 'INFO'
            }
            'Wifi' {
                Write-TaskLog '--- Réseaux Wi-Fi' 'STEP'
                $n = 0
                foreach ($f in @(if ([IO.Directory]::Exists((Join-Path $src 'Wifi'))) { [IO.Directory]::GetFiles((Join-Path $src 'Wifi'), '*.xml') })) {
                    $rc = Invoke-Native (Join-Path $env:windir 'System32\netsh.exe') @('wlan', 'add', 'profile', "filename=`"$f`"", 'user=all')
                    if ($rc -eq 0) { $n++ } else { $ko++ }
                }
                Write-TaskLog ('Réseaux Wi-Fi ajoutés : {0}.' -f $n) 'OK'
            }
            'Printers' {
                Write-TaskLog '--- Imprimantes' 'STEP'
                $f = Join-Path $src 'Imprimantes\imprimantes.printerExport'; $brm = Join-Path $env:windir 'System32\spool\tools\PrintBrm.exe'
                if ([IO.File]::Exists($f) -and [IO.File]::Exists($brm)) { $rc = Invoke-Native $brm @('-R', '-F', "`"$f`"", '-O', 'FORCE'); if ($rc -ne 0) { $ko++ } }
                $cj = Join-Path $src 'Imprimantes\connexions.json'
                if ([IO.File]::Exists($cj)) {
                    # variable intermédiaire : @(... | ConvertFrom-Json) donne un seul élément en 5.1
                    $cl = Get-Content -LiteralPath $cj -Raw -Encoding UTF8 | ConvertFrom-Json
                    foreach ($c in @($cl)) {
                        if ("$c" -notmatch '^\\\\[^\\]+\\.+') { continue }
                        $rc = Invoke-Native (Join-Path $env:windir 'System32\rundll32.exe') @('printui.dll,PrintUIEntry', '/ga', '/n', "`"$c`"")
                        Write-TaskLog ('{0} : {1}' -f $c, $(if ($rc -eq 0) { 'ajoutée (active à la prochaine ouverture de session)' } else { "code $rc" })) $(if ($rc -eq 0) { 'OK' } else { 'WARN' })
                    }
                }
            }
            'Pst' {
                Write-TaskLog '--- Fichiers PST' 'STEP'
                foreach ($p in @($man.Pst)) {
                    # manifeste lu sur une clé ou un partage : nom .pst simple et destination toujours sous le profil
                    $old = "$($p.Chemin)"; $nm = [IO.Path]::GetFileName($old)
                    if ($nm -notmatch '(?i)^[^\\/:*?"<>|]+\.pst$' -or "$($p.N)" -notmatch '^\d{1,4}$') { Write-TaskLog "PST ignoré (entrée de sauvegarde invalide) : $old" 'WARN'; $ko++; continue }
                    $from = Join-Path $src "PST\$($p.N)"
                    $to = $(if ($old.StartsWith("$($man.Profil)\", [StringComparison]::OrdinalIgnoreCase)) { Join-Path $prof $old.Substring("$($man.Profil)".Length + 1) } else { Join-Path $prof "Documents\Fichiers Outlook\$nm" })
                    if (-not [_OlivM.SafeFs]::Under([_OlivM.SafeFs]::Norm($to), [_OlivM.SafeFs]::Norm($prof))) { Write-TaskLog "PST ignoré (hors du profil) : $old" 'WARN'; $ko++; continue }
                    # un PST déjà présent n'est jamais remplacé (il peut contenir des messages plus récents)
                    if ([IO.File]::Exists($to)) { Write-TaskLog "$to : déjà présent, conservé (celui de la sauvegarde : $(if ($q.Deploy) { "clé USB, dossier Sauvegarde\PST\$($p.N)" } else { $from }))." 'WARN'; continue }
                    if (Copy-Robo $from ([IO.Path]::GetDirectoryName($to)) @($nm)) { Write-TaskLog "$to : restauré (à rattacher dans Outlook : Fichier > Ouvrir > Fichier de données Outlook)." 'OK' } else { $ko++ }
                }
            }
            'AppData' {
                Write-TaskLog '--- Identifiants Windows, coffre, signatures Outlook' 'STEP'
                foreach ($r in @($man.AppData)) {
                    if ($BkAppData -notcontains "$r") { Write-TaskLog "Entrée de sauvegarde ignorée : $r" 'WARN'; $ko++; continue }
                    $from = Join-Path $src $r; if (-not [IO.Directory]::Exists($from)) { continue }
                    $why = Get-BkPathRefusal (Join-Path $prof $r) $prof; if ($why) { Write-TaskLog "$r non restauré : $why." 'WARN'; $ko++; continue }
                    $x = $(if ($r -like '*\Protect') { @('Preferred') } else { @() })
                    # /XO : un fichier du PC plus récent que celui de la sauvegarde est conservé
                    if (Copy-Robo $from (Join-Path $prof $r) @() $x @() @('/XO')) { Write-TaskLog "$r : restauré." 'OK' } else { $ko++ }
                }
            }
            'Folders' {
                Write-TaskLog '--- Dossiers personnels' 'STEP'
                foreach ($k in @($man.Dossiers)) {
                    if (Test-BkStop) { break }
                    $from = Join-Path $src "Dossiers\$k"; if (-not [IO.Directory]::Exists($from) -or -not $BkFolders.Contains("$k")) { continue }
                    $to = Get-BkFolderPath "$($q.Sid)" $prof "$k"
                    # emplacement du registre refusé : dossier par défaut du profil (s'il est sûr lui-même)
                    $why = Get-BkPathRefusal $to $prof
                    if ($why) { $to = Join-Path $prof "$k"; Write-TaskLog ('{0} : {1} ; restauré dans {2}.' -f $BkFolders["$k"][0], $why, $to) 'WARN'; if (Get-BkPathRefusal $to $prof) { $ko++; continue } }
                    # /XO : un document du PC plus récent que celui de la sauvegarde est conservé
                    if (Copy-Robo $from $to @() @() @() @('/XO')) { Write-TaskLog ('{0} : restauré dans {1} (fichiers plus récents du PC conservés).' -f $BkFolders["$k"][0], $to) 'OK' } else { $ko++ }
                }
            }
        }
        # déploiement : copie qui contient des mots de passe retirée du PC dès qu'elle est remise en place, sans attendre la
        # réussite du reste (avant : à la moindre erreur ailleurs, clés Wi-Fi en clair laissées dans C:\Oliv_Deploiement)
        if ($q.Deploy -and $ko -eq $ko0 -and -not (Test-BkStop)) { Remove-CfgSecretPart $src $part }
    }
    # applications installées ensuite par la tâche AppInstall (même file) : winget attendu ici sur un PC tout juste installé
    # sans application, Soft vaut $null et @($null) compte 1 : winget était attendu 10 min pour rien
    if (@($Sync.Params.Soft | Where-Object { $_ }).Count -and -not (Test-BkStop)) { if (-not (Wait-Winget)) { Write-TaskLog 'winget toujours indisponible : installer « App Installer » depuis le Microsoft Store puis relancer la restauration (applications seulement).' 'ERROR'; $ko++ } }
    # installeurs de la sauvegarde encore à lancer (tâche CfgManual, après les applications) : c'est elle qui termine le
    # déploiement (avant : sauvegarde supprimée ici, puis « ni installeur dans la sauvegarde » pour chaque logiciel)
    $Sync.CfgKo = $ko
    if ($Sync.Selected -notcontains 'CfgManual') { Complete-CfgDeploy $q $ko }
    $Sync.TaskPct = 100
    Write-TaskLog ('Restauration des fichiers {0}. Fermer puis rouvrir la session pour tout prendre en compte.' -f $(if (Test-BkStop) { 'interrompue' } elseif ($ko) { "terminée avec $ko $(Get-Plural $ko 'erreur' 'erreurs')" } else { 'terminée' })) $(if ($ko -or (Test-BkStop)) { 'WARN' } else { 'OK' })
}
# Logiciels hors winget et Microsoft Store (après les applications) : installeur de la sauvegarde, ou téléchargé depuis
# le lien gardé (https seulement) dans le dossier protégé de l'application. Signature Authenticode lue : altérée = refus ;
# absente = installeur ouvert normalement (fenêtres de l'installeur) ; valide : installation sans fenêtre si le type est
# reconnu (MSI, Inno Setup, NSIS, InstallShield, WiX Burn), sinon installeur ouvert normalement.
function Get-CfgSetupKind([string]$Path) {
    if ($Path -match '(?i)\.msi$') { return 'msi' }
    $b = [byte[]]::new([math]::Min([long]8MB, [IO.FileInfo]::new($Path).Length))
    $fs = [IO.File]::OpenRead($Path); try { [void]$fs.Read($b, 0, $b.Length) } finally { $fs.Dispose() }
    $t = [Text.Encoding]::ASCII.GetString($b)
    if ($t -match 'Inno Setup') { 'inno' } elseif ($t -match 'Nullsoft|NSIS') { 'nsis' } elseif ($t -match '\.wixburn|WixBundle') { 'burn' } elseif ($t -match 'InstallShield') { 'ishield' } else { '' }
}
function Invoke-Task_CfgManual {
    $q = $Sync.Params.Cfg; $ok = 0; $ko = 0; $i = 0; $all = @($q.Manual); $left = [Collections.Generic.List[object]]::new()
    $list = @($all | Where-Object { $_.Install -and ("$($_.Fichier)" -or "$($_.Url)") })
    foreach ($m in @($all | Where-Object { $list -notcontains $_ })) { $left.Add(@{ Name = "$($m.Name)"; Site = "$($m.Site)"; Why = 'pas d''installeur dans la sauvegarde' }) }
    foreach ($m in $list) {
        if (Test-BkStop) { break }
        $i++; $Sync.TaskPct = [int](100 * ($i - 1) / [math]::Max(1, $list.Count))
        Write-TaskLog "--- $($m.Name)" 'STEP'
        $f = $(if ("$($m.Fichier)") { Join-Path $q.Src "$($m.Fichier)" } else { '' })
        try {
            if (-not $f -or -not [IO.File]::Exists($f)) {
                if ("$($m.Url)" -notmatch '^https://') { throw 'ni installeur dans la sauvegarde ni lien https' }
                $dir = Join-Path $q.Tools 'Installeurs'; [void][IO.Directory]::CreateDirectory($dir)
                $nm = [IO.Path]::GetFileName(([uri]"$($m.Url)").AbsolutePath); if ($nm -notmatch '(?i)\.(exe|msi)$') { $nm = (("$($m.Name)" -replace '[^\w.-]', '_') + '.exe') }
                $f = Join-Path $dir $nm
                Write-TaskLog "Téléchargement : $($m.Url)"
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'Oliv_Maintenance'
                try { $wc.DownloadFile("$($m.Url)", $f) } finally { $wc.Dispose() }
                Write-TaskLog ('Téléchargé : {0} ({1}).' -f $nm, (Format-Size ([IO.FileInfo]::new($f).Length)))
            }
            $sig = Get-AuthenticodeSignature -LiteralPath $f
            $who = "$($sig.SignerCertificate.Subject)" -replace '^CN=("?)([^,"]+)\1.*$', '$2'
            if ("$($sig.Status)" -eq 'HashMismatch') { throw 'signature numérique altérée : installeur refusé' }
            $signed = "$($sig.Status)" -eq 'Valid'
            Write-TaskLog $(if ($signed) { "Signature valide : $who." } else { "Installeur non signé ($($sig.Status)) : ouvert normalement, à suivre à l'écran." }) $(if ($signed) { 'INFO' } else { 'WARN' })
            $k = $(if ($signed) { Get-CfgSetupKind $f } else { '' })
            $msi = $f -match '(?i)\.msi$'
            $a = switch ($k) { 'msi' { "/i `"$f`" /qn /norestart" } 'inno' { '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' } 'nsis' { '/S' } 'burn' { '/quiet /norestart' } 'ishield' { '/s /v"/qn /norestart"' } default { $(if ($msi) { "/i `"$f`"" } else { '' }) } }
            Write-TaskLog $(if ($k) { "Installation sans fenêtre ($k)." } else { 'Type d''installeur non reconnu : installeur ouvert, le suivre à l''écran.' })
            $exe = $(if ($msi) { Join-Path $env:windir 'System32\msiexec.exe' } else { $f })
            $p = $(if ($a) { Start-Process -FilePath $exe -ArgumentList $a -PassThru } else { Start-Process -FilePath $exe -PassThru })
            $Sync.ChildPid = $p.Id; $Sync.ChildName = [IO.Path]::GetFileName($f)
            try { while (-not $p.WaitForExit(1000)) { if (Test-BkStop) { break } } } finally { $Sync.ChildPid = $null; $Sync.ChildName = $null }
            $rc = $(if ($p.HasExited) { $p.ExitCode } else { -1 })
            if ($rc -in 0, 3010, 1641) { $ok++; Write-TaskLog ('{0} : installé{1}.' -f $m.Name, $(if ($rc -ne 0) { ' (redémarrage nécessaire)' } else { '' })) 'OK' }
            else { $ko++; $left.Add(@{ Name = "$($m.Name)"; Site = "$($m.Site)"; Why = "installation en échec (code $rc)" }); Write-TaskLog ('{0} : code de retour {1}.' -f $m.Name, $rc) 'WARN' }
        } catch { $ko++; $left.Add(@{ Name = "$($m.Name)"; Site = "$($m.Site)"; Why = "$($_.Exception.Message)" }); Write-TaskLog "$($m.Name) : $($_.Exception.Message)" 'ERROR' }
    }
    # reste à installer à la main : fichier texte sur le Bureau, ouvert tout de suite et à la prochaine ouverture de session
    if ($left.Count) {
        try {
            $desk = Get-BkFolderPath "$($q.Sid)" "$($Sync.UserProfile)" 'Desktop'; [void][IO.Directory]::CreateDirectory($desk)
            $tf = Join-Path $desk 'Logiciels à réinstaller.txt'
            $l = @("Logiciels à réinstaller à la main (restauration Oliv_Maintenance du $(Get-Date -Format 'dd/MM/yyyy HH:mm'))", '')
            foreach ($x in $left) { $l += '- ' + $x.Name + '  :  ' + $x.Why; if ($x.Site) { $l += '    Site de l''éditeur : ' + $x.Site } }
            [IO.File]::WriteAllLines($tf, [string[]]$l, [Text.UTF8Encoding]::new($true))
            $ro = "Registry::HKEY_USERS\$($q.Sid)\Software\Microsoft\Windows\CurrentVersion\RunOnce"; if (-not (Test-Path -LiteralPath $ro)) { [void](New-Item -Path $ro -Force) }
            Set-ItemProperty -LiteralPath $ro -Name 'Oliv_Maintenance_Logiciels' -Value ('"{0}" "{1}"' -f (Join-Path $env:windir 'System32\notepad.exe'), $tf) -ErrorAction Stop
            Start-Process -FilePath (Join-Path $env:windir 'System32\notepad.exe') -ArgumentList "`"$tf`""
            Write-TaskLog ('{0} {2} à réinstaller à la main : liste sur le Bureau ({1}), ouverte maintenant et à la prochaine ouverture de session.' -f $left.Count, $tf, (Get-Plural $left.Count 'logiciel' 'logiciels')) 'WARN'
        } catch { Write-TaskLog "Liste des logiciels à réinstaller : $($_.Exception.Message)" 'WARN' }
    }
    $Sync.TaskPct = 100
    Write-TaskLog ('Logiciels hors winget et Microsoft Store : {0} {2}, {1} en échec.' -f $ok, $ko, (Get-Plural $ok 'installé' 'installés')) $(if ($ko) { 'WARN' } else { 'OK' })
    # logiciels en échec : déjà listés sur le Bureau, ils n'empêchent pas de terminer le déploiement
    # sans tâche CfgRestore avant elle : pas d'erreur à reprendre
    Complete-CfgDeploy $q $(if (@($Sync.Selected) -contains 'CfgRestore') { [int]$Sync.CfgKo } else { 0 })
}

try {
    $Sync.FreeBefore = Get-FreeSpace
    $os = Get-CimInstance Win32_OperatingSystem
    Write-TaskLog ('Oliv_Maintenance {0} - {1} - {2} build {3} - PS {4}' -f $Sync.Version, $env:COMPUTERNAME, $os.Caption, $os.BuildNumber, $PSVersionTable.PSVersion)
    # espace libre avant / après : seulement pour les tâches qui libèrent ou consomment de l'espace disque
    $space = @($Sync.Selected | Where-Object { $_ -in 'Clean', 'WindowsOld', 'AppxRemove', 'DismRestore', 'WuInstall' }).Count -gt 0
    if ($space) { Write-TaskLog ('Espace libre {0} avant : {1}' -f $SysDrive, (Format-Size $Sync.FreeBefore)) }
    $n = $Sync.Selected.Count; $i = 0
    foreach ($id in $Sync.Selected) {
        if ($Sync.Cancel) { Write-TaskLog 'Arrêt demandé par l''utilisateur : tâches suivantes annulées.' 'WARN'; break }
        $i++
        $label = $Sync.Labels[$id]
        $Sync.Status = "[$i/$n] $label"
        $Sync.TaskIdx = $i; $Sync.TaskCount = $n; $Sync.TaskPct = -1; $Sync.TaskStart = [DateTime]::Now
        Write-TaskLog ''
        Write-TaskLog "===== [$i/$n] $label =====" 'STEP'
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $Sync.TaskRes = [hashtable]::Synchronized(@{ Id = $id; Label = $label; Start = [DateTime]::Now; Err = 0; Warn = 0; Last = ''; Dur = $null; Cancel = $false })
        try { [void](& "Invoke-Task_$id") } catch { Write-TaskLog $_.Exception.Message 'ERROR' }
        $Sync.TaskRes.Dur = $sw.Elapsed; $Sync.TaskRes.Cancel = [bool]$Sync.Cancel; [void]$Sync.TaskResults.Add($Sync.TaskRes); $Sync.TaskRes = $null
        Write-TaskLog ('Durée : {0:hh\:mm\:ss}' -f $sw.Elapsed) 'BILAN'
    }
    Write-TaskLog ''
    if ($space) {
        # écart mesuré sur le volume entier : peut différer du total libéré (autres programmes, fichier d'échange, mises à jour)
        $after = Get-FreeSpace; $g = $after - $Sync.FreeBefore; $Sync.SpaceGain = $g
        Write-TaskLog ('Espace libre {0} après : {1} ({2})' -f $SysDrive, (Format-Size $after), $(if ($g -gt 0) { 'gain : ' + (Format-Size $g) } elseif ($g -lt 0) { 'consommé : ' + (Format-Size (-$g)) } else { 'inchangé' })) 'BILAN'
    }
    Write-TaskLog "Journal : $($Sync.LogFile)"
    $Sync.Status = $(if ($Sync.Cancel) { 'Interrompu' } elseif (@($Sync.TaskResults | Where-Object { $_.Err }).Count) { 'Terminé avec des erreurs' } else { 'Terminé' })
} catch {
    Write-TaskLog "Erreur fatale : $($_.Exception.Message)" 'ERROR'
    $Sync.Status = 'Erreur'
} finally {
    $Sync.Done = $true
}
'@

