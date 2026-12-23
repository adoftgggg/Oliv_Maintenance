$CleanLib = @'
$CleanProfiles = @(Get-ChildItem -LiteralPath "$env:SystemDrive\Users" -Directory -Force -ErrorAction SilentlyContinue |
                   Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object { $_.FullName })
# lecteurs fixes : lus à la première utilisation seulement (IsReady réveille un disque dur en veille : plusieurs secondes),
# donc dans les runspaces de mesure et de nettoyage, jamais pendant la préparation de la fenêtre
function Get-CleanDrive {
    if ($null -eq $script:CleanDrivesCache) { $script:CleanDrivesCache = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.Name.TrimEnd('\') }) }
    $script:CleanDrivesCache
}
function UP([string]$Kind, [string[]]$Rel) { foreach ($p in $CleanProfiles) { foreach ($r in $Rel) { '{0}:{1}\{2}' -f $Kind, $p, $r } } }
function Get-FastSize([string]$Path) {
    # code natif (10 à 20 fois plus rapide) ; boucle PowerShell en secours (code natif non chargé)
    if ('_OlivM.DirSize' -as [type]) { return [double]([_OlivM.DirSize]::Measure($Path, $false)[0]) }
    $total = [double]0
    $stack = [System.Collections.Stack]::new()
    $stack.Push($Path)
    while ($stack.Count) {
        $d = $stack.Pop()
        try {
            $di = [IO.DirectoryInfo]::new($d)
            foreach ($f in $di.EnumerateFiles()) { $total += $f.Length }
            foreach ($s in $di.EnumerateDirectories()) {
                if (-not ($s.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $stack.Push($s.FullName) }
            }
        } catch {}
    }
    $total
}
# pilotes tiers du magasin de pilotes (Get-WindowsDriver -Online : oem<N>.inf) dont une version plus récente du même pilote
# (même fichier .inf d'origine, même fournisseur, même classe) est présente : anciennes versions gardées par Windows après
# chaque mise à jour de pilote. Version la plus récente toujours conservée ; pilote en service refusé par pnputil (sans /force)
function Get-OldDriver {
    $all = @(Get-WindowsDriver -Online -ErrorAction Stop | Where-Object { "$($_.Driver)" -like 'oem*.inf' -and $_.OriginalFileName })
    $old = @()
    foreach ($g in @($all | Group-Object { '{0}|{1}|{2}' -f [IO.Path]::GetFileName("$($_.OriginalFileName)").ToLower(), $_.ProviderName, $_.ClassName })) {
        if ($g.Count -lt 2) { continue }
        $s = @($g.Group | Sort-Object @{ E = { try { [version]"$($_.Version)" } catch { [version]'0.0' } } }, @{ E = { $_.Date } } -Descending)
        $old += @($s | Select-Object -Skip 1)
    }
    $old
}
function Stop-ExplorerForClean {
    $v = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -Name AutoRestartShell -ErrorAction SilentlyContinue
    if ($v -and "$($v.AutoRestartShell)" -eq '0') { Write-TaskLog 'Relance automatique de l''Explorateur désactivée : Explorateur laissé ouvert, fichiers en cours d''utilisation conservés.' 'WARN'; return }
    # une seule fois par nettoyage (miniatures puis icônes : la barre des tâches disparaissait deux fois de suite), et dans la
    # session de l'utilisateur seulement (avant : Explorateur des autres sessions ouvertes fermé aussi ; leurs caches,
    # verrouillés, sont alors simplement gardés)
    if ($script:ExplorerStopAt -and ([DateTime]::Now - $script:ExplorerStopAt).TotalSeconds -lt 120) { return }
    $ses = $Sync.UserSession
    Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object { $null -eq $ses -or $_.SessionId -eq $ses } | Stop-Process -Force -ErrorAction SilentlyContinue
    $script:ExplorerStopAt = [DateTime]::Now
    Start-Sleep -Milliseconds 800
}
$CleanItems = @(
    [pscustomobject]@{ Id='Temp'; Group='Système'; Label='Fichiers temporaires'
        Tip='%LOCALAPPDATA%\Temp (tous profils), %windir%\Temp. Fichiers verrouillés et fichiers de moins de 24 h gardés.'
        Targets={ @(UP 'D' 'AppData\Local\Temp') + "D:$env:windir\Temp" } }
    [pscustomobject]@{ Id='WinUpdate'; Group='Système'; Label='Mises à jour Windows (téléchargements)'
        Tip='%windir%\SoftwareDistribution\Download. Arrêt / relance de wuauserv et BITS.'
        Targets={ "D:$env:windir\SoftwareDistribution\Download" }
        Pre={
            $Sync.WasRunning = @(Get-Service -Name wuauserv, bits -ErrorAction SilentlyContinue | Where-Object Status -EQ 'Running' | ForEach-Object Name)
            Stop-Service -Name wuauserv, bits -Force -ErrorAction SilentlyContinue
        }
        Post={ foreach ($s in @($Sync.WasRunning)) { Start-Service -Name $s -ErrorAction SilentlyContinue } } }
    [pscustomobject]@{ Id='DOCache'; Group='Système'; Label='Cache de partage des mises à jour'
        Tip='Delete-DeliveryOptimizationCache -Force.'
        Targets={ "D:$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache" }
        Clean={
            if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
                Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
                Write-TaskLog 'Cache vidé.' 'OK'
            } else { Write-TaskLog 'Delete-DeliveryOptimizationCache indisponible sur cette version.' 'WARN' }
        } }
    [pscustomobject]@{ Id='Logs'; Group='Système'; Label='Journaux'
        Tip='%windir%\Logs\CBS, DISM, WindowsUpdate, SoftwareDistribution\DataStore\Logs.'
        Targets={
            "D:$env:windir\Logs\CBS"
            "D:$env:windir\Logs\DISM"
            "D:$env:windir\Logs\WindowsUpdate"
            "D:$env:windir\SoftwareDistribution\DataStore\Logs"
        } }
    [pscustomobject]@{ Id='Dumps'; Group='Système'; Label='Fichiers de vidage mémoire'
        Tip='%windir%\MEMORY.DMP, Minidump, LiveKernelReports, %LOCALAPPDATA%\CrashDumps.'
        Targets={ @("F:$env:windir\MEMORY.DMP", "D:$env:windir\Minidump", "D:$env:windir\LiveKernelReports") + @(UP 'D' 'AppData\Local\CrashDumps') } }
    [pscustomobject]@{ Id='RecallData'; Group='Système'; Label='Captures de Recall'
        Tip='%LOCALAPPDATA%\CoreAIPlatform.00 (dont UKP) des profils : captures d''écran et index de Recall, à effacer après la désactivation de Recall (mots de passe et données affichés à l''écran peuvent y figurer). Dossier absent sans Recall.'
        Targets={ @(UP 'D' 'AppData\Local\CoreAIPlatform.00') } }
    [pscustomobject]@{ Id='WER'; Group='Système'; Label='Rapports d''erreurs'
        Tip='%ProgramData%\Microsoft\Windows\WER\ReportArchive, ReportQueue, Temp + WER des profils.'
        Targets={ @("D:$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "D:$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "D:$env:ProgramData\Microsoft\Windows\WER\Temp") + @(UP 'D' 'AppData\Local\Microsoft\Windows\WER') } }
    [pscustomobject]@{ Id='DirectX'; Group='Système'; Label='Cache DirectX'
        Tip='%LOCALAPPDATA%\D3DSCache (tous profils).'
        Targets={ UP 'D' 'AppData\Local\D3DSCache' } }
    # caches de l'Explorateur (miniatures, icônes) : ouverts par l'Explorateur, qui est arrêté le temps de la suppression
    # (relancé seul par Windows, AutoRestartShell ; jamais arrêté si la relance automatique est désactivée)
    [pscustomobject]@{ Id='Thumbs'; Group='Système'; Label='Cache des miniatures'
        Tip='%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db (tous profils). L''Explorateur (barre des tâches, fenêtres de dossiers) est fermé quelques secondes puis relancé par Windows : sans cela, ces fichiers restent ouverts et ne sont pas supprimés. Miniatures recréées à l''ouverture des dossiers.'
        Targets={ UP 'F' 'AppData\Local\Microsoft\Windows\Explorer\thumbcache_*.db' }
        Pre={ Stop-ExplorerForClean }; Post={ Start-Sleep -Milliseconds 500 } }
    [pscustomobject]@{ Id='IconCache'; Group='Système'; Label='Cache des icônes'
        Tip='%LOCALAPPDATA%\IconCache.db et %LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db (tous profils) : icônes blanches, mauvaises ou anciennes après une mise à jour de logiciel. L''Explorateur est fermé quelques secondes puis relancé par Windows ; icônes recréées à l''affichage.'
        Targets={ @(UP 'F' 'AppData\Local\IconCache.db') + @(UP 'F' 'AppData\Local\Microsoft\Windows\Explorer\iconcache_*.db') }
        Pre={ Stop-ExplorerForClean }; Post={ Start-Sleep -Milliseconds 500 } }
    [pscustomobject]@{ Id='FontCache'; Group='Système'; Label='Cache des polices'
        Tip='%windir%\ServiceProfiles\LocalService\AppData\Local\FontCache (*.dat) et %windir%\System32\FNTCACHE.DAT : polices mal affichées ou manquantes. Service « Cache de police Windows » arrêté pendant la suppression puis relancé ; cache recréé par Windows (FNTCACHE.DAT au prochain redémarrage).'
        Targets={ "F:$env:windir\ServiceProfiles\LocalService\AppData\Local\FontCache\*.dat"; "F:$env:windir\System32\FNTCACHE.DAT" }
        Pre={ $Sync.FontWas = @(Get-Service -Name FontCache, FontCache3.0.0.0 -ErrorAction SilentlyContinue | Where-Object Status -EQ 'Running' | ForEach-Object Name); Stop-Service -Name FontCache, FontCache3.0.0.0 -Force -ErrorAction SilentlyContinue }
        Post={ foreach ($n in @($Sync.FontWas)) { Start-Service -Name $n -ErrorAction SilentlyContinue } } }
    [pscustomobject]@{ Id='Prefetch'; Group='Système'; Label='Préchargement (Prefetch)'
        Tip='%windir%\Prefetch.'
        Targets={ "D:$env:windir\Prefetch" } }
    [pscustomobject]@{ Id='Recycle'; Group='Système'; Label='Corbeilles (tous les utilisateurs)'
        Tip='<lecteur>\$Recycle.Bin (disques fixes, tous SID).'
        Targets={ foreach ($d in (Get-CleanDrive)) { "D:$d\`$Recycle.Bin\*" } } }
    [pscustomobject]@{ Id='RestorePoints'; Present={
        try {
            $v = Get-SysVolumeId
            @(Get-CimInstance Win32_ShadowStorage -ErrorAction Stop | Where-Object { "$($_.Volume.DeviceID)" -eq $v }).Count -gt 0
        } catch { $true }
    }; Group='Composants Windows'; Label='Anciens points de restauration (le plus récent est conservé)'
        Tip='Points de restauration (Get-ComputerRestorePoint) sauf le plus récent, supprimés par la Restauration du système elle-même (SRRemoveRestorePoint, numéro du point) : seul le cliché de chaque point est retiré, autres clichés jamais touchés. Taille affichée : estimation de l''espace libérable (espace de tous les points, Win32_ShadowStorage.UsedSpace, réparti entre les points ; part du plus récent retirée) ; rien quand un seul point existe.'
        Targets={ }
        Size={ Get-RestoreFreeable }
        Clean={
            # points supprimés par l'API de la Restauration du système, avec leur numéro de séquence : Windows ne retire que
            # le cliché de ce point (avant : clichés Win32_ShadowCopy retrouvés par leur date, à 5 min près d'un point ; le
            # cliché d'un logiciel de sauvegarde créé à la même heure pouvait être supprimé). Liste des points illisible ou
            # incohérente (le plus récent n'a pas le plus grand numéro) : rien n'est supprimé
            $pts = @(Get-ComputerRestorePoint -ErrorAction Stop | ForEach-Object { [pscustomobject]@{ Seq = $_.SequenceNumber; Time = [Management.ManagementDateTimeConverter]::ToDateTime("$($_.CreationTime)") } })
            if ($pts.Count -le 1) { Write-TaskLog ('{0} point de restauration : rien à supprimer.' -f $pts.Count) 'OK'; return }
            $old = @(Select-OldRestorePoint $pts)
            if (-not $old.Count) { Write-TaskLog 'Points de restauration : dates et numéros des points incohérents, aucun point supprimé par précaution.' 'WARN'; return }
            $before = Get-RestoreUsed; $n = 0
            foreach ($q in $old) {
                $rc = [_OlivM.RestorePt]::Remove([uint32]$q)
                if ($rc -eq 0) { $n++ } else { Write-TaskLog ('Point de restauration n° {0} non supprimé : {1}' -f $q, ([ComponentModel.Win32Exception]::new($rc)).Message) 'WARN' }
            }
            $after = Get-RestoreUsed
            Write-TaskLog ('{0} {1}, le plus récent conservé. Libéré : {2}.' -f $n, (Get-Plural $n 'point supprimé' 'points supprimés'), (Format-Size ([math]::Max([double]0, $before - $after)) 'rien')) 'OK'
        } }

    [pscustomobject]@{ Id='OldDrivers'; Group='Composants Windows'; Label='Anciennes versions de pilotes'
        Tip='Pilotes tiers (oem*.inf) remplacés par une version plus récente du même pilote, gardés par Windows dans le magasin de pilotes (DriverStore). La version la plus récente est toujours conservée ; un pilote encore utilisé par un périphérique est refusé par Windows. pnputil /delete-driver, sans /force.'
        Targets={ }
        Size={ $t = [double]0; foreach ($d in @(Get-OldDriver)) { $t += Get-FastSize ([IO.Path]::GetDirectoryName("$($d.OriginalFileName)")) }; $t }
        Clean={
            $old = @(Get-OldDriver)
            if (-not $old.Count) { Write-TaskLog 'Aucune ancienne version de pilote.' 'OK'; return }
            $n = 0; $freed = [double]0
            foreach ($d in $old) {
                if ($Sync.Aborted) { break }
                $dir = [IO.Path]::GetDirectoryName("$($d.OriginalFileName)"); $sz = Get-FastSize $dir
                $rc = Invoke-Native "$env:windir\System32\pnputil.exe" @('/delete-driver', "$($d.Driver)")
                if ($rc -eq 0) { $n++; $freed += $sz; Write-TaskLog ('{0} ({1} {2}, {3}) supprimé.' -f $d.Driver, $d.ProviderName, $d.Version, $d.ClassName) 'OK' }
                else { Write-TaskLog ('{0} ({1} {2}) conservé : encore utilisé ou refusé par Windows (code {3}).' -f $d.Driver, $d.ProviderName, $d.Version, $rc) 'WARN' }
            }
            Write-TaskLog ('{0} / {1} anciennes versions de pilotes supprimées. Libéré : {2}.' -f $n, $old.Count, (Format-Size $freed 'rien')) 'OK'
        } }
    [pscustomobject]@{ Id='WindowsOld'; Present={ Test-Path -LiteralPath "$env:SystemDrive\Windows.old" }; Group='Composants Windows'; Label='Ancienne version de Windows (Windows.old)'
        Tip='cleanmgr /sagerun (Previous Installations). Rollback impossible ensuite.'
        Targets={ "D:$env:SystemDrive\Windows.old" }
        Clean={ Invoke-Task_WindowsOld } }
)
# Navigateurs : détection générique dans chaque profil (AppData classique + paquets MSIX\LocalCache)
#  - Chromium : <Local>\...\User Data contenant "Local State" (2 niveaux max) -> User Data\*\Cache, Code Cache, GPUCache
#  - Opera    : <Roaming>\Opera Software\<canal> contenant "Local State" -> cache dans Local et Roaming, profil racine et sous-profils
#  - Gecko    : <Roaming>\...\profiles.ini (2 niveaux max) -> <Local>\<même chemin>\Profiles\*\cache2 (clients mail exclus)
$BrowserNames = @{
    'C|Microsoft\Edge' = 'Microsoft Edge'; 'C|Microsoft\Edge Beta' = 'Microsoft Edge Beta'; 'C|Microsoft\Edge Dev' = 'Microsoft Edge Dev'; 'C|Microsoft\Edge SxS' = 'Microsoft Edge Canary'
    'C|Google\Chrome' = 'Google Chrome'; 'C|Google\Chrome Beta' = 'Google Chrome Beta'; 'C|Google\Chrome Dev' = 'Google Chrome Dev'; 'C|Google\Chrome SxS' = 'Google Chrome Canary'
    'C|BraveSoftware\Brave-Browser' = 'Brave'; 'C|BraveSoftware\Brave-Browser-Beta' = 'Brave Beta'; 'C|BraveSoftware\Brave-Browser-Nightly' = 'Brave Nightly'
    'C|Vivaldi' = 'Vivaldi'; 'C|Chromium' = 'Chromium'; 'C|Thorium' = 'Thorium'; 'C|Yandex\YandexBrowser' = 'Yandex Browser'; 'C|Arc' = 'Arc'
    'C|Comodo\Dragon' = 'Comodo Dragon'; 'C|CentBrowser' = 'Cent Browser'; 'C|Naver\Naver Whale' = 'Naver Whale'; 'C|Epic Privacy Browser' = 'Epic Privacy Browser'
    'C|Ecosia\EcosiaBrowser' = 'Ecosia'; 'C|Avast Software\Browser' = 'Avast Secure Browser'; 'C|AVG\Browser' = 'AVG Secure Browser'; 'C|CCleaner Browser' = 'CCleaner Browser'
    'O|Opera Stable' = 'Opera'; 'O|Opera GX Stable' = 'Opera GX'; 'O|Opera Air Stable' = 'Opera Air'; 'O|Opera Beta' = 'Opera Beta'; 'O|Opera Developer' = 'Opera Developer'
    'G|Mozilla\Firefox' = 'Mozilla Firefox'; 'G|Waterfox' = 'Waterfox'; 'G|librewolf' = 'LibreWolf'; 'G|Floorp' = 'Floorp'; 'G|zen' = 'Zen Browser'
    'G|Moonchild Productions\Pale Moon' = 'Pale Moon'; 'G|Mozilla\SeaMonkey' = 'SeaMonkey'; 'G|Mullvad\MullvadBrowser' = 'Mullvad Browser'
}
function Get-SubDirectory([string]$Path) { try { @([IO.Directory]::EnumerateDirectories($Path)) } catch { @() } }
function Get-BrowserItem {
    $found = [ordered]@{}
    $add = { param($Key, [string[]]$Paths)
        if (-not $found.Contains($Key)) { $found[$Key] = [System.Collections.ArrayList]::new() }
        foreach ($x in $Paths) { [void]$found[$Key].Add("D:$x") }
    }
    foreach ($p in $CleanProfiles) {
        $l0 = "$p\AppData\Local"; $r0 = "$p\AppData\Roaming"
        $roots = [System.Collections.ArrayList]::new(); [void]$roots.Add(@($l0, $r0))
        # paquets du Microsoft Store : seulement ceux qui ressemblent à un navigateur (plusieurs centaines de dossiers sinon)
        foreach ($pk in (Get-SubDirectory "$l0\Packages")) {
            if ([IO.Path]::GetFileName($pk) -match '(?i)browser|arc|firefox|mozilla|opera|vivaldi|brave|chrom|edge|waterfox|librewolf|floorp|zen|yandex|thorium' -and [IO.Directory]::Exists("$pk\LocalCache")) { [void]$roots.Add(@("$pk\LocalCache\Local", "$pk\LocalCache\Roaming")) }
        }
        foreach ($rt in $roots) {
            $l = $rt[0]; $r = $rt[1]
            # Chromium
            foreach ($base in @($l, $r)) {
                if (-not ([IO.Directory]::Exists($base))) { continue }
                $cands = [System.Collections.ArrayList]::new()
                foreach ($a in (Get-SubDirectory $base)) { [void]$cands.Add($a); foreach ($b in (Get-SubDirectory $a)) { [void]$cands.Add($b) } }
                foreach ($c in $cands) {
                    $ud = "$c\User Data"
                    if (-not ([IO.File]::Exists("$ud\Local State"))) { continue }
                    $rel = $c.Substring($base.Length + 1)
                    & $add "C|$rel" @("$ud\*\Cache", "$ud\*\Code Cache", "$ud\*\GPUCache")
                }
            }
            # Opera (profil à la racine du canal, sous-profils éventuels)
            foreach ($o in (Get-SubDirectory "$r\Opera Software")) {
                if (-not ([IO.File]::Exists("$o\Local State"))) { continue }
                $n = Split-Path $o -Leaf; $lo = "$l\Opera Software\$n"
                & $add "O|$n" @("$lo\Cache", "$lo\*\Cache", "$o\Cache", "$o\Code Cache", "$o\GPUCache", "$o\*\Cache", "$o\*\Code Cache", "$o\*\GPUCache")
            }
            # Gecko
            if ([IO.Directory]::Exists($r)) {
                $cands = [System.Collections.ArrayList]::new()
                foreach ($a in (Get-SubDirectory $r)) { [void]$cands.Add($a); foreach ($b in (Get-SubDirectory $a)) { [void]$cands.Add($b) } }
                foreach ($c in $cands) {
                    if (-not ([IO.File]::Exists("$c\profiles.ini"))) { continue }
                    $rel = $c.Substring($r.Length + 1)
                    if ($rel -match '(?i)thunderbird|betterbird|postbox|interlink') { continue }
                    & $add "G|$rel" @("$l\$rel\Profiles\*\cache2", "$c\Profiles\*\cache2")
                }
            }
        }
    }
    foreach ($k in $found.Keys) {
        $rel = $k.Substring(2)
        $label = $BrowserNames[$k]
        if (-not $label) { $label = ($rel -replace '\\', ' ') -replace '(?i)\s*(stable|user data)$', '' }
        $tip = switch ($k.Substring(0, 1)) { 'C' { 'User Data\*\Cache, Code Cache, GPUCache (tous profils).' } 'O' { 'Cache, Code Cache, GPUCache (profil principal et sous-profils).' } default { 'Profiles\*\cache2 (tous profils).' } }
        [pscustomobject]@{ Id = 'Br_' + ($k -replace '[^A-Za-z0-9]', '_'); Group = 'Cache des navigateurs'; Label = $label; Tip = $tip
            Paths = @($found[$k] | Select-Object -Unique); Targets = { } }
    }
}
# navigateurs : détection (parcours des dossiers AppData de chaque profil, jusqu'à près d'une seconde sur un poste chargé)
# faite dans le runspace de mesure des tailles, jamais au chargement de l'interface ($CleanSkipBrowsers) ; la liste trouvée
# est publiée dans $Sync.CleanBrowsers et les lignes ajoutées par Sync-CleanBrowser (71-nettoyage.ps1)
if (-not $CleanSkipBrowsers) { $CleanItems = @($CleanItems) + @(Get-BrowserItem) }
# éléments absents du poste (protection système désactivée, pas de Windows.old...) : test Present fait par la mesure des
# tailles en arrière-plan ($CleanScanScript), jamais au chargement (requête Win32_ShadowStorage = démarrage du service
# VSS, jusqu'à une dizaine de secondes), ligne masquée ensuite par Update-CleanSize
# ordre fixe des catégories
$CleanGroupOrder = 'Système', 'Cache des navigateurs', 'Composants Windows'
# numéros des points de restauration à supprimer : tous sauf le plus récent. En cas de doute, aucun : numéro ou date
# manquant, numéro en double, ou point le plus récent qui n'a pas le plus grand numéro
function Select-OldRestorePoint($Points) {
    $p = @($Points | Where-Object { $_ })
    if ($p.Count -le 1) { return }
    foreach ($x in $p) { if ("$($x.Seq)" -notmatch '^\d{1,9}$' -or -not ($x.Time -as [DateTime])) { return } }
    if (@($p | ForEach-Object { [uint32]$_.Seq } | Sort-Object -Unique).Count -ne $p.Count) { return }
    $s = @($p | Sort-Object { [DateTime]$_.Time }, { [uint32]$_.Seq })
    $last = [uint32]$s[-1].Seq
    if (@($p | Where-Object { [uint32]$_.Seq -gt $last }).Count) { return }
    foreach ($x in ($s | Select-Object -First ($s.Count - 1))) { [uint32]$x.Seq }
}
function Get-SysVolumeId { (Get-CimInstance Win32_Volume -Filter ("DriveLetter='{0}'" -f $env:SystemDrive) -ErrorAction Stop).DeviceID }
# taille « à nettoyer » des anciens points : rien avec un seul point (le plus récent est conservé), sinon part estimée des
# points supprimés dans l'espace occupé. Avant : tout l'espace des clichés, point conservé compris (3 Go affichés « à
# nettoyer » pour un seul point, que le nettoyage ne libère pas)
function Get-RestoreFreeableSize([double]$Used, [int]$Count) {
    if ($Count -le 1 -or $Used -le 0) { return [double]0 }
    [math]::Round($Used * ($Count - 1) / $Count)
}
function Get-RestoreFreeable {
    $n = -1; try { $n = @(Get-ComputerRestorePoint -ErrorAction Stop).Count } catch { $n = -1 }
    $used = Get-RestoreUsed
    if ($n -lt 0) { return $used }
    Get-RestoreFreeableSize $used $n
}
function Get-RestoreUsed {
    $vol = Get-SysVolumeId
    $st = @(Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue | Where-Object { "$($_.Volume.DeviceID)" -eq $vol })
    $u = [double]0; foreach ($x in $st) { $u += [double]$x.UsedSpace }; $u
}
# cible, ou l'un de ses dossiers parents, qui est un lien (jonction, lien symbolique) : refusée. Un utilisateur standard
# pouvait remplacer un dossier de son profil (AppData\Local\CrashDumps, Temp...) par une jonction vers un dossier qu'il ne
# peut pas modifier, vidé ensuite par le nettoyage avec les droits administrateur. Attributs illisibles : refusée aussi.
function Test-CleanLinkPath([string]$Path) {
    $p = $Path
    while ($p) {
        try { if (([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $true } } catch { return $true }
        $p = [IO.Path]::GetDirectoryName($p)
    }
    $false
}
# motif pour Get-Item -Path : partie fixe du chemin (avant le 1er dossier qui contient * ou ?) échappée. Avant, les crochets
# d'un nom de profil (C:\Users\Jean[1]) étaient lus comme des jokers : profil jamais nettoyé ni mesuré. Sans joker : $null
# (chemin pris tel quel, -LiteralPath)
function ConvertTo-CleanPattern([string]$Path) {
    $w = $Path.IndexOfAny([char[]]'*?'); if ($w -lt 0) { return $null }
    $cut = $Path.LastIndexOf('\', $w)
    if ($cut -lt 0) { return $Path }
    [WildcardPattern]::Escape($Path.Substring(0, $cut)) + $Path.Substring($cut)
}
function Resolve-CleanTarget($Item) {
    $src = $(if ($Item.Paths) { $Item.Paths } else { & $Item.Targets })
    foreach ($t in @($src)) {
        if (-not $t) { continue }
        $kind = $t.Substring(0, 1); $path = $t.Substring(2)
        $pat = ConvertTo-CleanPattern $path
        $found = $(if ($pat) { @(Get-Item -Path $pat -Force -ErrorAction SilentlyContinue) } else { @(Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue) })
        foreach ($o in $found) {
            if (Test-CleanLinkPath $o.FullName) { continue }
            if ($kind -eq 'D' -and $o.PSIsContainer) { [pscustomobject]@{ Kind = 'D'; Path = $o.FullName; Len = 0 } }
            elseif ($kind -eq 'F' -and -not $o.PSIsContainer) { [pscustomobject]@{ Kind = 'F'; Path = $o.FullName; Len = [double]$o.Length } }
        }
    }
}
'@

$CleanScanScript = @'
$ProgressPreference = 'SilentlyContinue'
# navigateurs trouvés publiés avant la mesure des tailles : lignes affichées tout de suite
$Sync.CleanBrowsers = @($CleanItems | Where-Object { $_.Group -eq 'Cache des navigateurs' } | ForEach-Object { @{ Id = $_.Id; Group = $_.Group; Label = $_.Label; Tip = $_.Tip; Paths = @($_.Paths) } })
# génération de la mesure : une mesure relancée (après un nettoyage) rend celle-ci caduque, plus rien n'est publié
$gen = $Sync.CleanGen
# dossiers simples d'abord (Temp, caches, navigateurs : quelques secondes), puis les éléments à requête lente (points de
# restauration = démarrage de VSS, anciens pilotes = DISM, Windows.old) : avant, les caches des navigateurs, ajoutés en fin
# de liste, restaient « ... » pendant toute la mesure des composants Windows
$order = @($CleanItems | Where-Object { -not $_.Size -and -not $_.Present }) + @($CleanItems | Where-Object { $_.Size -or $_.Present })
foreach ($it in $order) {
    if ($Sync.CleanScanStop -or $Sync.CleanGen -ne $gen) { break }
    if ($it.Present) {
        $here = $true
        try { $here = [bool](& $it.Present) } catch { Write-Ignored "Présence de « $($it.Label) »" $_ }
        if (-not $here) { $Sync.CleanAbsent[$it.Id] = $true; continue }
    }
    $s = [double]0
    # taille non mesurable : aucune valeur publiée (« taille inconnue » à l'écran, jamais « vide »)
    if ($it.Size) { try { $s = [double](& $it.Size) } catch { Write-Ignored "Taille de « $($it.Label) »" $_; continue } }
    else { foreach ($t in @(Resolve-CleanTarget $it)) { if ($t.Kind -eq 'D') { $s += Get-FastSize $t.Path } else { $s += $t.Len } } }
    if ($Sync.CleanGen -ne $gen) { break }
    $Sync.CleanSizes[$it.Id] = $s
}
if ($Sync.CleanGen -eq $gen) { $Sync.CleanScanDone = $true }
'@

$CleanSkipBrowsers = $true
. ([scriptblock]::Create($CleanLib))

