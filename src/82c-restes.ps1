# ---------- Restes de logiciels (Maintenance, et proposé après une désinstallation) : ce qu'un logiciel désinstallé laisse
# derrière lui. Dossiers (Program Files, ProgramData, AppData du profil), services et tâches planifiées dont le programme
# n'existe plus, et après la désinstallation d'un logiciel précis, ses clés du registre.
# « En usage » (jamais proposé) : dossier lié à un logiciel installé (entrée de désinstallation, service, tâche planifiée,
# raccourci du menu Démarrer, programme lancé au démarrage ou ouvert, App Paths), ou dont le nom rappelle un logiciel ou un
# éditeur installé. Recherche générale : en plus, dossier inchangé depuis 30 jours et sans programme (.exe) dedans.
# Suppression : dossiers à la corbeille ; services, tâches et clés sauvegardés avant (.reg, ou copie restaurable des tâches).
$LeftUI = @{}
# zoom propre à la fenêtre (Set-WindowZoom) : liste et message d'attente
$WinZoomRoots['Restes'] = { @($LeftUI.ListScroll, $LeftUI.Hint) }
$LeftScanScript = @'
$q = $Sync.Left
$prof = "$($q.Prof)".TrimEnd('\'); $win = "$env:windir".TrimEnd('\').ToLowerInvariant() + '\'
$res = [Collections.Generic.List[object]]::new()
# clé de comparaison d'un nom : minuscules, sans architecture, version ni ponctuation ; éditeur : sans forme juridique
function ConvertTo-LeftKey([string]$S, [bool]$Pub) {
    $s = "$S".ToLowerInvariant()
    $s = $s -replace '\((x64|x86|64[- ]?bits?|32[- ]?bits?|amd64|arm64)[^)]*\)', '' -replace '\s+v?\d+([._]\d+)+\S*', '' -replace '\b(x64|x86|amd64|arm64)\b', ''
    if ($Pub) { $s = $s -replace '\b(inc|incorporated|ltd|limited|llc|gmbh|corp|corporation|co|company|sas|sa|srl|bv|ag|ab|software|technologies|technology|systems|group)\b\.?', '' }
    $s -replace '[^\p{L}\p{N}]', ''
}
# programme désigné par une ligne de commande (guillemets, arguments, variables, \SystemRoot, \??\)
function Get-LeftExePath([string]$Cmd) {
    $c = [Environment]::ExpandEnvironmentVariables("$Cmd").Trim() -replace '^\\\?\?\\', ''
    if (-not $c) { return '' }
    if ($c -match '^(?i)\\SystemRoot\\') { $c = $env:windir + $c.Substring(11) }
    if ($c.StartsWith('"')) { $i = $c.IndexOf('"', 1); return $(if ($i -gt 1) { $c.Substring(1, $i - 1) } else { '' }) }
    if ($c -match '^(.+?\.(exe|com|bat|cmd|dll|sys))(\s|,|$)') { return $Matches[1] }
    ($c -split '\s')[0]
}
# fichier absent pour de bon : « introuvable » seulement (accès refusé = présent : programme d'un agent aux droits
# restreints, lu « absent » à tort par File.Exists)
# lecteur débranché, amovible ou réseau (partage injoignable, lecteur connecté dans la session seulement) : rien ne prouve que le
# programme n'existe plus, jamais « absent »
function Test-LeftGone([string]$P) {
    try { $r = [IO.Path]::GetPathRoot($P); if (-not $r -or $r.StartsWith('\\')) { return $false }; $dv = [IO.DriveInfo]::new($r); if ("$($dv.DriveType)" -ne 'Fixed' -or -not $dv.IsReady) { return $false } } catch { return $false }
    try { [void][IO.File]::GetAttributes($P); $false } catch [IO.FileNotFoundException], [IO.DirectoryNotFoundException] { $true } catch { $false }
}
# programmes lancés par les actions d'une tâche ('' : action en usage ou impossible à juger) : le premier si tous sont absents,
# sinon '' (avant : une seule action au programme absent suffisait à proposer la tâche entière)
function Get-LeftOrphanExe($Exes) {
    foreach ($e in @($Exes)) { if (-not $e -or -not (Test-LeftGone $e)) { return '' } }
    "$(@($Exes)[0])"
}
$skipName = '^(?i)(microsoft.*|windows.*|common files|internet explorer|modifiablewindowsapps|windowsapps|reference assemblies|msbuild|dotnet|uninstall information|package cache|packages|packagemanagement|temp|tmp|programs|comms|connecteddevicesplatform|d3dscache|crashdumps|peerdistrepub|publishers|regid\..*|usoprivate|usoshared|ssh|softwaredistribution|oliv_maintenance|application data|desktop|documents|start menu|templates|favorites|virtualstore|history|placeholdertilelogofolder|temporary internet files|diagnostics|nuget|npm|npm-cache|pip|yarn|node-gyp|chocolatey|scoop|intel|amd|ati|nvidia.*|realtek|synaptics|elan|dolby|dts|waves|conexant|qualcomm|broadcom|killer.*|rivet.*|dell|hp|hewlett-packard|lenovo|asus|acer|msi|huawei|thunderbolt.*|wsl|docker|sysinternals|identities|ms-playwright|common|shared|\..*)$'
# programmes de Microsoft (Defender, Office, Edge, OneDrive, Teams...) : un programme absent y est remplacé par une version neuve
$msPath = '(?i)\\(Microsoft[^\\]*|Windows Defender[^\\]*|Windows Kits)\\'
$roots = @(
    @{ P = $env:ProgramFiles; L = 'Program Files'; Pf = $true }, @{ P = ${env:ProgramFiles(x86)}; L = 'Program Files (x86)'; Pf = $true }, @{ P = $env:ProgramData; L = 'ProgramData'; Pf = $true },
    @{ P = "$prof\AppData\Roaming"; L = 'AppData\Roaming'; Pf = $false }, @{ P = "$prof\AppData\Local"; L = 'AppData\Local'; Pf = $false },
    @{ P = "$prof\AppData\LocalLow"; L = 'AppData\LocalLow'; Pf = $false }, @{ P = "$prof\AppData\Local\Programs"; L = 'AppData\Local\Programs'; Pf = $false }) | Where-Object { $_.P }
$rootSet = @{}; foreach ($r in $roots) { $rootSet[$r.P.TrimEnd('\').ToLowerInvariant() + '\'] = 1 }
foreach ($x in "$env:ProgramFiles\Common Files", "${env:ProgramFiles(x86)}\Common Files", "$prof\AppData", $prof, "$env:SystemDrive\") { $rootSet[$x.TrimEnd('\').ToLowerInvariant() + '\'] = 1 }
# logiciels désinstallés visés (après une désinstallation) : leurs noms ne comptent pas comme « installés »
$tgt = @($q.Targets | Where-Object { $_ }); $tgtNames = @{}; foreach ($t in $tgt) { foreach ($n in @($t.Names)) { $k = ConvertTo-LeftKey $n $false; if ($k) { $tgtNames[$k] = 1 } } }
# ---- ce qui est en usage
$q.Phase = 'Logiciels installés'
$paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$prodTok = [Collections.Generic.HashSet[string]]::new(); $pubTok = [Collections.Generic.HashSet[string]]::new()
$addP = { param([string]$P, [bool]$File)
    if (-not $P) { return }
    try {
        $d = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($P.Trim().Trim('"')))
        if ($File) { $d = [IO.Path]::GetDirectoryName($d) }
        $d = $d.TrimEnd('\').ToLowerInvariant() + '\'
        if ($d.Length -gt 4 -and -not $rootSet.ContainsKey($d) -and -not $d.StartsWith($win)) { [void]$paths.Add($d) }
    } catch { $null = $_ }
}
$hklm = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64'); $hku = [Microsoft.Win32.RegistryKey]::OpenBaseKey('Users', 'Registry64')
foreach ($ar in @(@($hklm, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'), @($hklm, 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'), @($hku, "$($q.Sid)\Software\Microsoft\Windows\CurrentVersion\Uninstall"))) {
    $k = $ar[0].OpenSubKey($ar[1]); if (-not $k) { continue }
    try {
        foreach ($n in $k.GetSubKeyNames()) {
            $sk = $k.OpenSubKey($n); if (-not $sk) { continue }
            try {
                $dn = "$($sk.GetValue('DisplayName'))"; if (-not $dn) { continue }
                $nk = ConvertTo-LeftKey $dn $false; if ($tgtNames.ContainsKey($nk)) { continue }
                if ($nk.Length -ge 3) { [void]$prodTok.Add($nk) }
                $pk = ConvertTo-LeftKey "$($sk.GetValue('Publisher'))" $true; if ($pk.Length -ge 3) { [void]$pubTok.Add($pk) }
                & $addP "$($sk.GetValue('InstallLocation'))" $false
                foreach ($v in 'UninstallString', 'DisplayIcon') { $e = Get-LeftExePath (("$($sk.GetValue($v))") -replace ',\s*-?\d+$', ''); if ($e -and $e -notmatch '(?i)msiexec') { & $addP $e $true } }
            } finally { $sk.Close() }
        }
    } finally { $k.Close() }
}
# services : programme présent = en usage ; absent (hors Windows, pilotes exclus) = service orphelin
$q.Phase = 'Services'
$orphSvc = [Collections.Generic.List[object]]::new()
$running = @{}; try { foreach ($s in @(Get-CimInstance Win32_Service -Property Name, State -ErrorAction Stop)) { if ("$($s.State)" -ne 'Stopped') { $running["$($s.Name)"] = 1 } } } catch { Write-Ignored 'Restes de logiciels (état des services)' $_ }
# après une désinstallation : service resté dans le dossier d'installation du logiciel visé (programme encore là)
$tgtDirs = @(foreach ($t in $tgt) { foreach ($d in @($t.Dirs)) { if ("$d".Trim()) { "$d".TrimEnd('\') + '\' } } })
$sk0 = $hklm.OpenSubKey('SYSTEM\CurrentControlSet\Services')
if ($sk0) { try {
    foreach ($n in $sk0.GetSubKeyNames()) {
        $s = $sk0.OpenSubKey($n); if (-not $s) { continue }
        try {
            $ty = [int]("0$($s.GetValue('Type'))"); $ip = "$($s.GetValue('ImagePath', '', 'DoNotExpandEnvironmentNames'))"
            if (-not $ip -or -not ($ty -band 0x30)) { continue }
            $e = Get-LeftExePath $ip; if (-not $e -or -not [IO.Path]::IsPathRooted($e)) { continue }
            $inTgt = $false; foreach ($d in $tgtDirs) { if ($e.StartsWith($d, [StringComparison]::OrdinalIgnoreCase)) { $inTgt = $true } }
            if ($inTgt -and -not $e.ToLowerInvariant().StartsWith($win)) {
                $orphSvc.Add(@{ Name = $n; Disp = "$($s.GetValue('DisplayName'))"; Exe = $e; Left = $true })
            } elseif (-not (Test-LeftGone $e)) {
                & $addP $e $true
                if (-not $e.ToLowerInvariant().StartsWith($win)) { $dk = ConvertTo-LeftKey "$($s.GetValue('DisplayName'))" $false; if ($dk.Length -ge 3 -and -not $tgtNames.ContainsKey($dk)) { [void]$prodTok.Add($dk) } }
            } elseif (-not $running.ContainsKey($n) -and -not $e.ToLowerInvariant().StartsWith($win) -and $e -notmatch $msPath) {
                $orphSvc.Add(@{ Name = $n; Disp = "$($s.GetValue('DisplayName'))"; Exe = $e })
            }
        } finally { $s.Close() }
    }
} finally { $sk0.Close() } }
# tâches planifiées (hors \Microsoft) : programme présent = en usage ; absent = tâche orpheline
$q.Phase = 'Tâches planifiées'
$orphTask = [Collections.Generic.List[object]]::new()
try {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    $st = [Collections.Stack]::new(); $st.Push($svc.GetFolder('\'))
    while ($st.Count -and -not $q.Cancel) {
        $f = $st.Pop()
        foreach ($sf in @($f.GetFolders(0))) { if ("$($sf.Path)" -notlike '\Microsoft*') { $st.Push($sf) } }
        foreach ($t in @($f.GetTasks(1))) {
            try {
                $ex = @(foreach ($a in @($t.Definition.Actions)) {
                    if ([int]$a.Type -ne 0) { ''; continue }
                    $raw = "$($a.Path)".Trim('"') -replace '(?i)%USERPROFILE%', $prof -replace '(?i)%LOCALAPPDATA%', "$prof\AppData\Local" -replace '(?i)%APPDATA%', "$prof\AppData\Roaming"
                    $e = [Environment]::ExpandEnvironmentVariables($raw)
                    if (-not $e -or -not [IO.Path]::IsPathRooted($e)) { ''; continue }
                    if (-not (Test-LeftGone $e)) { & $addP $e $true; '' }
                    elseif ($e.ToLowerInvariant().StartsWith($win) -or $e -match $msPath) { '' } else { $e }
                })
                $oe = Get-LeftOrphanExe $ex; if ($oe) { $orphTask.Add(@{ Folder = "$($f.Path)"; Name = "$($t.Name)"; Exe = $oe }) }
            } catch { $null = $_ }
        }
    }
} catch { Write-Ignored 'Restes de logiciels (tâches planifiées)' $_ }
# programmes ouverts, lancés au démarrage, raccourcis du menu Démarrer, App Paths
$q.Phase = 'Programmes utilisés'
try { foreach ($p in @(Get-CimInstance Win32_Process -Property ExecutablePath -ErrorAction Stop)) { & $addP "$($p.ExecutablePath)" $true } } catch { Write-Ignored 'Restes de logiciels (programmes ouverts)' $_ }
foreach ($rk in @(@($hklm, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'), @($hklm, 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'), @($hku, "$($q.Sid)\Software\Microsoft\Windows\CurrentVersion\Run"))) {
    $k = $rk[0].OpenSubKey($rk[1]); if (-not $k) { continue }
    try { foreach ($v in $k.GetValueNames()) { & $addP (Get-LeftExePath "$($k.GetValue($v))") $true } } finally { $k.Close() }
}
$k = $hklm.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths')
if ($k) { try { foreach ($n in $k.GetSubKeyNames()) { $s = $k.OpenSubKey($n); if ($s) { try { & $addP (Get-LeftExePath "$($s.GetValue(''))") $true } finally { $s.Close() } } } } finally { $k.Close() } }
try {
    $ws = New-Object -ComObject WScript.Shell
    foreach ($sm in "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$prof\AppData\Roaming\Microsoft\Windows\Start Menu\Programs") {
        if (-not [IO.Directory]::Exists($sm)) { continue }
        foreach ($l in [IO.Directory]::EnumerateFiles($sm, '*.lnk', 'AllDirectories')) { try { $tp = "$($ws.CreateShortcut($l).TargetPath)"; if ($tp -and [IO.File]::Exists($tp)) { & $addP $tp $true } } catch { $null = $_ } }
    }
} catch { Write-Ignored 'Restes de logiciels (menu Démarrer)' $_ }
# matériel : fabricants, fournisseurs de pilotes et modèles des périphériques et imprimantes (dossiers laissés par un pilote,
# sans entrée de désinstallation : Xerox, Jabra...)
$q.Phase = 'Matériel'
try {
    foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver -Property Manufacturer, DriverProviderName, DeviceName -ErrorAction Stop)) {
        foreach ($v in "$($d.Manufacturer)", "$($d.DriverProviderName)") { $k = ConvertTo-LeftKey $v $true; if ($k.Length -ge 3) { [void]$pubTok.Add($k) } }
        $k = ConvertTo-LeftKey "$($d.DeviceName)" $false; if ($k.Length -ge 4) { [void]$prodTok.Add($k) }
    }
} catch { Write-Ignored 'Restes de logiciels (pilotes)' $_ }
try { foreach ($p in @(Get-CimInstance Win32_Printer -Property DriverName -ErrorAction Stop)) { $k = ConvertTo-LeftKey "$($p.DriverName)" $false; if ($k.Length -ge 4) { [void]$prodTok.Add($k) } } } catch { Write-Ignored 'Restes de logiciels (imprimantes)' $_ }
$prodList = @($prodTok); $pubList = @($pubTok)
# nom rappelant un logiciel (P) ou un éditeur (E) installé ; '' sinon. Nom trop court pour juger : gardé
$nameUse = { param([string]$K)
    if ($K.Length -lt 3) { return 'P' }
    foreach ($set in @(@('P', $prodList), @('E', $pubList))) {
        foreach ($t in $set[1]) { if ($t -eq $K -or ($K.Length -ge 4 -and $t.Contains($K)) -or ($t.Length -ge 4 -and $K.Contains($t))) { return $set[0] } }
    }
    ''
}
$pathUse = { param([string]$D) $d = $D.TrimEnd('\').ToLowerInvariant() + '\'; foreach ($p in $paths) { if ($p.StartsWith($d) -or $d.StartsWith($p)) { return $true } }; $false }
# correspondance avec un logiciel visé : nom (contenu dans un sens ou l'autre, 4 caractères au moins) ou éditeur exact
$tgtMatch = { param([string]$K)
    foreach ($t in $tgt) {
        foreach ($n in @($t.Match)) { if ($n -and ($n -eq $K -or ($K.Length -ge 4 -and $n.Contains($K)) -or ($n.Length -ge 4 -and $K.Contains($n)))) { return $t } }
        if ($t.Pub -and $K -eq $t.Pub -and -not $pubTok.Contains($t.Pub)) { return $t }
    }
    $null
}
# ---- dossiers
$q.Phase = 'Dossiers'
$now = [DateTime]::Now; $seen = @{}
$addDir = { param([string]$D, [string]$Where, [string]$Why, [bool]$Strict)
    if ($seen.ContainsKey($D.ToLowerInvariant())) { return }; $seen[$D.ToLowerInvariant()] = 1
    try { $at = [int][IO.File]::GetAttributes($D); if (($at -band 0x400) -or (($at -band 6) -eq 6)) { return } } catch { return }
    try { if ([_OlivM.SafeFs]::Protected($D) -or -not ([_OlivM.SafeFs]::Real($D) -ieq [_OlivM.SafeFs]::Norm($D))) { return } } catch { return }
    $m = [_OlivM.DirSize]::Measure($D, $true)
    $age = $(if ($m[3] -gt 0) { [DateTime]::FromFileTime($m[3]) } else { [IO.Directory]::GetLastWriteTime($D) })
    if ($Strict -and (($now - $age).TotalDays -lt 30 -or $m[4] -gt 0)) { return }
    $res.Add(@{ Kind = 'Dir'; Path = $D; Label = [IO.Path]::GetFileName($D); Where = $Where; Size = [double]$m[0]; Files = [long]$m[2]; Age = $age; Why = $Why })
}
foreach ($r in $roots) {
    if ($q.Cancel) { break }
    if (-not [IO.Directory]::Exists($r.P)) { continue }
    $lv1 = @(); try { $lv1 = [IO.Directory]::GetDirectories($r.P) } catch { continue }
    foreach ($d in $lv1) {
        if ($q.Cancel) { break }
        $nm = [IO.Path]::GetFileName($d); if ($nm -match $skipName -or $rootSet.ContainsKey($d.ToLowerInvariant() + '\')) { continue }
        # jonction (noms traduits de Windows : Bureau, Menu Démarrer, Fichiers communs...) ou dossier caché et système : écarté
        $at = [int][IO.File]::GetAttributes($d); if (($at -band 0x400) -or (($at -band 6) -eq 6)) { continue }
        $k = ConvertTo-LeftKey $nm $false; $byPath = & $pathUse $d; $use = & $nameUse $k
        $sub = @()
        if ($tgt.Count) {
            $hit = & $tgtMatch $k
            if ($hit -and -not $byPath -and -not $use) { & $addDir $d $r.L ('Reste de {0}' -f $hit.Name) $false; continue }
            # dossier d'éditeur (Program Files, ProgramData, AppData) : produits rangés dessous examinés aussi
            if (-not $byPath -or $use -eq 'E' -or $hit) { $sub = @(try { [IO.Directory]::GetDirectories($d) } catch { @() }) }
            foreach ($s in $sub) {
                $sk = ConvertTo-LeftKey ([IO.Path]::GetFileName($s)) $false; $h2 = & $tgtMatch $sk
                if ($h2 -and -not (& $pathUse $s) -and -not (& $nameUse $sk)) { & $addDir $s ('{0}\{1}' -f $r.L, $nm) ('Reste de {0}' -f $h2.Name) $false }
            }
            continue
        }
        if ($byPath) { continue }
        if (-not $use) { & $addDir $d $r.L 'Aucun logiciel installé ne correspond' $true; continue }
        # dossier d'un éditeur encore présent (Program Files seulement) : ses produits désinstallés
        if ($use -eq 'E' -and $r.Pf -and $r.L -ne 'ProgramData') {
            foreach ($s in @(try { [IO.Directory]::GetDirectories($d) } catch { @() })) {
                $sk = ConvertTo-LeftKey ([IO.Path]::GetFileName($s)) $false
                if (-not (& $pathUse $s) -and (& $nameUse $sk) -ne 'P') { & $addDir $s ('{0}\{1}' -f $r.L, $nm) 'Produit de cet éditeur plus installé' $true }
            }
        }
    }
}
# dossiers d'installation des logiciels visés encore présents (InstallLocation relevé avant la désinstallation)
foreach ($t in $tgt) { foreach ($d in @($t.Dirs)) { $d = "$d".TrimEnd('\'); if ($d -and [IO.Directory]::Exists($d) -and -not (& $pathUse $d)) { & $addDir $d 'dossier d''installation' ('Reste de {0}' -f $t.Name) $false } } }
# ---- services et tâches dont le programme n'existe plus (après une désinstallation : ceux du logiciel visé seulement)
foreach ($s in $orphSvc) {
    $hit = $(if ($tgt.Count) { & $tgtMatch (ConvertTo-LeftKey ('{0}' -f $(if ($s.Disp) { $s.Disp } else { $s.Name })) $false) } else { $null })
    if ($tgt.Count -and -not $hit) { $hit = & $tgtMatch (ConvertTo-LeftKey $s.Name $false) }
    if ($tgt.Count -and -not $hit -and -not $s.Left) { continue }
    $res.Add(@{ Kind = 'Svc'; Path = $s.Name; Label = $(if ($s.Disp -and $s.Disp -notlike '@*') { $s.Disp } else { $s.Name }); Where = 'service ' + $s.Name; Size = [double]0; Why = $(if ($s.Left) { 'Laissé dans le dossier du logiciel désinstallé : ' } else { 'Programme absent : ' }) + $s.Exe })
}
foreach ($t in $orphTask) {
    if ($tgt.Count -and -not (& $tgtMatch (ConvertTo-LeftKey $t.Name $false)) -and -not (@($tgt | Where-Object { @($_.Dirs) | Where-Object { $_ -and $t.Exe.StartsWith("$_".TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) } })).Count) { continue }
    $res.Add(@{ Kind = 'Task'; Path = ('{0}\{1}' -f $t.Folder.TrimEnd('\'), $t.Name); Folder = $t.Folder; Name = $t.Name; Label = $t.Name; Where = 'tâche ' + $t.Folder; Size = [double]0; Why = 'Programme absent : ' + $t.Exe })
}
# ---- clés du registre (après une désinstallation seulement) : Software\<logiciel> et Software\<éditeur>\<logiciel>
if ($tgt.Count) {
    $q.Phase = 'Registre'
    $skipKey = '^(?i)(microsoft|classes|clients|policies|registeredapplications|wow6432node|odbc|intel|windows|partner|defaultuserenvironment|khronos|appdatalow|wow6432node|oem|description|hardware|setup)$'
    foreach ($h in @(@($hklm, 'SOFTWARE', 'HKLM\SOFTWARE'), @($hklm, 'SOFTWARE\WOW6432Node', 'HKLM\SOFTWARE\WOW6432Node'), @($hku, "$($q.Sid)\Software", "HKU\$($q.Sid)\Software"))) {
        $k = $h[0].OpenSubKey($h[1]); if (-not $k) { continue }
        try {
            foreach ($n in $k.GetSubKeyNames()) {
                if ($n -match $skipKey) { continue }
                $nk = ConvertTo-LeftKey $n $false; $hit = & $tgtMatch $nk; $use = & $nameUse $nk
                if ($hit -and -not $use) { $res.Add(@{ Kind = 'Reg'; Path = ('{0}\{1}' -f $h[2], $n); Label = $n; Where = $h[2]; Size = [double]0; Why = 'Reste de ' + $hit.Name }); continue }
                if ($use -eq 'P') { continue }
                $s = $k.OpenSubKey($n); if (-not $s) { continue }
                try { foreach ($c in $s.GetSubKeyNames()) { $ck = ConvertTo-LeftKey $c $false; $h2 = & $tgtMatch $ck; if ($h2 -and -not (& $nameUse $ck)) { $res.Add(@{ Kind = 'Reg'; Path = ('{0}\{1}\{2}' -f $h[2], $n, $c); Label = $c; Where = ('{0}\{1}' -f $h[2], $n); Size = [double]0; Why = 'Reste de ' + $h2.Name }) } } } finally { $s.Close() }
            }
        } finally { $k.Close() }
    }
}
$q.Items = $res.ToArray()
$q.Done = $true
'@
$LeftDelScript = @'
$q = $Sync.LeftDel; $q.Ok = 0; $q.Freed = [double]0; $q.Fail = [Collections.Generic.List[string]]::new()
[void][IO.Directory]::CreateDirectory($q.Bak)
$stamp = '{0:yyyyMMdd-HHmmss-fff}' -f (Get-Date)
$ErrorActionPreference = 'Continue'
foreach ($it in $q.Items) {
    try {
        $safe = ("$($it.Label)" -replace '[^\w\-]+', '_').Trim('_')
        switch ($it.Kind) {
            'Dir' {
                # déjà absent : compté comme fait ; chemin réel revérifié juste avant (jonction posée depuis l'analyse : refus)
                if ([IO.Directory]::Exists($it.Path)) {
                    if ([_OlivM.SafeFs]::Protected($it.Path) -or -not ([_OlivM.SafeFs]::Real($it.Path) -ieq [_OlivM.SafeFs]::Norm($it.Path))) { throw 'emplacement protégé ou passant par un lien' }
                    $rc = [_OlivM.DirScan]::Delete($it.Path, $true)
                    if ($rc -ne 0 -or [IO.Directory]::Exists($it.Path)) { throw ('corbeille refusée (code {0} : fichier ouvert ?)' -f $rc) }
                    $q.Freed += [double]$it.Size
                }
            }
            'Svc' {
                $out = & "$env:windir\System32\reg.exe" export ('HKLM\SYSTEM\CurrentControlSet\Services\{0}' -f $it.Path) (Join-Path $q.Bak ('{0}_service_{1}.reg' -f $stamp, $safe)) /y 2>&1
                if ($LASTEXITCODE -ne 0) { throw "sauvegarde impossible : $((@($out) -join ' ').Trim())" }
                $null = & "$env:windir\System32\sc.exe" stop $it.Path 2>&1
                $out = & "$env:windir\System32\sc.exe" delete $it.Path 2>&1
                if ($LASTEXITCODE -notin 0, 1072) { throw "suppression refusée (code $LASTEXITCODE)" }
            }
            'Task' {
                $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
                $t = $svc.GetFolder($it.Folder).GetTask($it.Name)
                # copie au format des « Tâches supprimées » (onglet Services et tâches) : restaurable depuis là
                $x = Join-Path $q.TaskBak ('{0}_{1}.xml' -f $stamp, ($it.Name -replace '[\\/:*?"<>|]', '_'))
                [void][IO.Directory]::CreateDirectory($q.TaskBak)
                [IO.File]::WriteAllText($x, $t.Xml, [Text.Encoding]::Unicode)
                [IO.File]::WriteAllText([IO.Path]::ChangeExtension($x, '.json'), (ConvertTo-Json -InputObject @{ Folder = $it.Folder; Name = $it.Name; Date = (Get-Date).ToString('o') }), [Text.UTF8Encoding]::new($false))
                $svc.GetFolder($it.Folder).DeleteTask($it.Name, 0)
            }
            'Reg' {
                $out = & "$env:windir\System32\reg.exe" export $it.Path (Join-Path $q.Bak ('{0}_registre_{1}.reg' -f $stamp, $safe)) /y 2>&1
                if ($LASTEXITCODE -ne 0) { throw "sauvegarde impossible : $((@($out) -join ' ').Trim())" }
                $hv = $(if ($it.Path -like 'HKLM\*') { 'LocalMachine' } else { 'Users' })
                $sub = $it.Path.Substring($it.Path.IndexOf('\') + 1)
                $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hv, 'Registry64')
                try { $base.DeleteSubKeyTree($sub, $false) } finally { $base.Close() }
            }
        }
        $q.Ok++
    } catch { $q.Fail.Add(('{0} : {1}' -f $it.Label, $_.Exception.Message)) }
}
'@
# dossier d'un profil (AppData compris) ou de ProgramData : réglages, sauvegardes de jeu, bases, documents du logiciel ; jamais
# coché d'avance, « peut contenir vos données » écrit à côté du nom (avant : tout coché, profils et données compris)
function Test-LeftUserData([string]$Kind, [string]$Path) {
    if ($Kind -ne 'Dir') { return $false }
    $p = $Path.TrimEnd('\') + '\'
    foreach ($r in "$UserProfilePath", $env:ProgramData, "$env:SystemDrive\Users") { if ($r -and $p.StartsWith($r.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    $p -match '(?i)\\AppData\\'
}
$LeftKinds = [ordered]@{ Dir = 'Dossiers'; Svc = 'Services'; Task = 'Tâches planifiées'; Reg = 'Registre' }
# fenêtre ; $Targets : logiciels qui viennent d'être désinstallés (recherche ciblée lancée tout de suite), sinon recherche générale
function Show-LeftFinder($Targets) {
    if ($LeftUI.Win -and $LeftUI.Win.IsVisible) { $LeftUI.Win.Activate(); if ($Targets) { $LeftUI.Targets = @($Targets); Start-LeftScan }; return }
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Oliv_Maintenance - Restes de logiciels" Width="980" Height="720" MinWidth="680" MinHeight="440" WindowStartupLocation="Manual"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}" FontFamily="Segoe UI" FontSize="13">
  <Grid Margin="16,14,16,12">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <DockPanel Margin="0,0,0,12">
      <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="Stop" Content="Annuler" Style="{DynamicResource WarnBtn}" MinWidth="100" Margin="6,0,0,0" Visibility="Collapsed"/>
        <Button x:Name="Go" Content="Rechercher" Style="{DynamicResource PrimaryBtn}" MinWidth="110" Margin="6,0,0,0"/>
      </StackPanel>
      <StackPanel>
        <TextBlock x:Name="Title" Text="Restes de logiciels" FontSize="20" FontWeight="SemiBold"/>
        <TextBlock x:Name="Sub" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" Margin="0,2,0,0" Text="Dossiers, services et tâches planifiées laissés par des logiciels désinstallés. Rien de ce qui sert à un logiciel installé n'est proposé."/>
      </StackPanel>
    </DockPanel>
    <Border Grid.Row="1" Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" CornerRadius="8" Padding="6">
      <Grid>
        <ScrollViewer x:Name="ListScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List" Margin="4"/></ScrollViewer>
        <StackPanel x:Name="Hint" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="500">
          <Border Width="56" Height="56" CornerRadius="28" Background="{DynamicResource AccentSoftBrush}" HorizontalAlignment="Center">
            <TextBlock Text="&#xE74D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" Foreground="{DynamicResource HeadBrush}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="HintTitle" FontSize="16" FontWeight="SemiBold" HorizontalAlignment="Center" Margin="0,12,0,0" Text="Ce que les logiciels désinstallés ont laissé"/>
          <TextBlock x:Name="HintText" Foreground="{DynamicResource MutedBrush}" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" Text="Dossiers sans programme, inchangés depuis 30 jours et liés à aucun logiciel installé ; services et tâches planifiées dont le programme n'existe plus. Dossiers à la corbeille, services et tâches sauvegardés avant suppression."/>
        </StackPanel>
      </Grid>
    </Border>
    <DockPanel Grid.Row="2" Margin="0,10,0,0">
      <ProgressBar x:Name="Prog" DockPanel.Dock="Bottom" Height="4" Margin="0,6,0,0" IsIndeterminate="True" Visibility="Collapsed" Foreground="{DynamicResource AccentBrush}" Background="Transparent" BorderThickness="0"/>
      <!-- zoom propre à la fenêtre (Initialize-ChildZoom) -->
      <Border DockPanel.Dock="Left" Height="32" Padding="2,0" Margin="0,0,12,0" CornerRadius="6" Background="{DynamicResource BgBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Center">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="ZoomOut" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE71F;" ToolTip="Réduire le texte"/>
          <TextBlock x:Name="ZoomTxt" Foreground="{DynamicResource MutedBrush}" FontSize="12" Width="44" TextAlignment="Center" VerticalAlignment="Center" Cursor="Hand" Text="100 %"/>
          <Button x:Name="ZoomIn" Style="{DynamicResource IconBtn}" Width="28" Height="26" FontSize="12" Content="&#xE8A3;" ToolTip="Agrandir le texte"/>
        </StackPanel>
      </Border>
      <Button x:Name="Del" DockPanel.Dock="Right" Content="Supprimer la sélection" Style="{DynamicResource WarnBtn}" Padding="12,0" IsEnabled="False"/>
      <TextBlock x:Name="Status" Foreground="{DynamicResource MutedBrush}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,10,0"/>
    </DockPanel>
  </Grid>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($x))
    $w.Resources.MergedDictionaries.Add($Window.Resources)
    Set-ChildWindow $w 'Restes'
    if ($AppIcon) { $w.Icon = $AppIcon }
    $LeftUI.Clear(); $LeftUI.Win = $w; $LeftUI.Targets = @($Targets | Where-Object { $_ })
    foreach ($n in 'Stop', 'Go', 'Title', 'Sub', 'List', 'ListScroll', 'Hint', 'HintTitle', 'HintText', 'Prog', 'Status', 'Del') { $LeftUI[$n] = $w.FindName($n) }
    Initialize-ChildZoom $w
    Register-IdleBar $LeftUI.Prog
    $LeftUI.Sel = @{}
    $LeftUI.Go.Add_Click({ $LeftUI.Targets = @(); Start-LeftScan })
    $LeftUI.Stop.Add_Click({ if ($Sync.Left) { $Sync.Left.Cancel = $true }; $LeftUI.Stop.IsEnabled = $false; $LeftUI.Status.Text = 'Annulation en cours...' })
    $LeftUI.Del.Add_Click({ Remove-LeftSelection })
    $LeftUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $LeftUI.Timer.Interval = [TimeSpan]::FromMilliseconds(400)
    $LeftUI.Timer.Add_Tick({ Update-LeftScan })
    $w.Add_Closed({
        $LeftUI.Timer.Stop(); if ($Sync.Left) { $Sync.Left.Cancel = $true }
        if ($LeftUI.Job) { $BgOrphans.Add($LeftUI.Job); $LeftUI.Job = $null }
        if ($LeftUI.List) { $LeftUI.List.Children.Clear() }
        $LeftUI.Items = $null; $LeftUI.Sel = @{}; $Sync.Left = $null; $LeftUI.Win = $null
    })
    $w.Show()
    if ($LeftUI.Targets.Count) { Start-LeftScan }
}
function Start-LeftScan {
    if ($LeftUI.Job) { return }
    $tg = @(foreach ($t in @($LeftUI.Targets)) { @{ Name = "$($t.Name)"; Names = @($t.Names); Pub = "$($t.Pub)"; Dirs = @($t.Dirs) } })
    # clés de comparaison calculées ici (même règle que la recherche : ConvertTo-LeftKey est propre à la tâche de fond)
    foreach ($t in $tg) {
        $t.Match = @($(foreach ($n in $t.Names) { ("$n".ToLowerInvariant() -replace '\((x64|x86|64[- ]?bits?|32[- ]?bits?|amd64|arm64)[^)]*\)', '' -replace '\s+v?\d+([._]\d+)+\S*', '' -replace '\b(x64|x86|amd64|arm64)\b', '') -replace '[^\p{L}\p{N}]', '' }) | Where-Object { $_.Length -ge 3 } | Select-Object -Unique)
        $t.Pub = ("$($t.Pub)".ToLowerInvariant() -replace '\b(inc|incorporated|ltd|limited|llc|gmbh|corp|corporation|co|company|sas|sa|srl|bv|ag|ab|software|technologies|technology|systems|group)\b\.?', '') -replace '[^\p{L}\p{N}]', ''
        if ($t.Pub.Length -lt 3) { $t.Pub = '' }
    }
    $Sync.Left = [hashtable]::Synchronized(@{ Prof = $UserProfilePath; Sid = $UserSid; Targets = $tg; Phase = 'Préparation'; Cancel = $false; Done = $false; Items = @() })
    $LeftUI.List.Children.Clear(); $LeftUI.Sel = @{}; $LeftUI.Hint.Visibility = 'Collapsed'; $LeftUI.Del.IsEnabled = $false
    $LeftUI.Go.Visibility = 'Collapsed'; $LeftUI.Stop.Visibility = 'Visible'; $LeftUI.Stop.IsEnabled = $true; $LeftUI.Prog.Visibility = 'Visible'
    $names = @($tg | ForEach-Object { $_.Name })
    $LeftUI.Title.Text = $(if ($names.Count) { 'Restes de ' + ($names -join ', ') } else { 'Restes de logiciels' })
    $LeftUI.T0 = [DateTime]::Now
    $LeftUI.Job = New-PsJob $LeftScanScript
    Write-UiLog $(if ($names.Count) { 'Restes de logiciels : recherche après la désinstallation de {0}.' -f ($names -join ', ') } else { 'Restes de logiciels : recherche générale.' }) 'APP'
    $LeftUI.Timer.Start()
}
function Update-LeftScan {
    $q = $Sync.Left; if (-not $q) { return }
    $j = $LeftUI.Job
    if ($j -and -not $j.Handle.IsCompleted) { $LeftUI.Status.Text = '{0}...  ·  {1}' -f $q.Phase, (Format-Elapsed ([DateTime]::Now - $LeftUI.T0)); return }
    $LeftUI.Timer.Stop()
    if ($j) { try { [void]$j.PS.EndInvoke($j.Handle) } catch { Write-Ignored 'Restes de logiciels' $_ }; try { $j.PS.Dispose() } catch { $null = $_ }; $LeftUI.Job = $null }
    $LeftUI.Go.Visibility = 'Visible'; $LeftUI.Stop.Visibility = 'Collapsed'; $LeftUI.Prog.Visibility = 'Collapsed'
    $LeftUI.Items = @($q.Items | Where-Object { $_ })
    $sz = [double]0; foreach ($i in $LeftUI.Items) { $sz += [double]$i.Size }
    $n = $LeftUI.Items.Count
    Write-UiLog ('Restes de logiciels : {0}{1}.' -f $(if ($n) { '{0} {1} ({2})' -f $n, (Get-Plural $n 'élément trouvé' 'éléments trouvés'), (Format-SizeUi $sz) } else { 'rien trouvé' }), $(if ($q.Cancel) { ', recherche annulée' } else { '' })) 'OK'
    Show-LeftItem
}
function Show-LeftItem {
    $l = $LeftUI.List; $l.Children.Clear(); $LeftUI.Sel = @{}
    $items = @($LeftUI.Items)
    if (-not $items.Count) {
        $LeftUI.HintTitle.Text = 'Aucun reste trouvé'
        $LeftUI.HintText.Text = $(if (@($LeftUI.Targets).Count) { 'Le désinstalleur a tout retiré : aucun dossier, service, tâche ni clé du registre restant.' } else { 'Aucun dossier, service ni tâche planifiée laissé par un logiciel désinstallé.' })
        $LeftUI.Hint.Visibility = 'Visible'; Update-LeftStatus; return
    }
    foreach ($k in $LeftKinds.Keys) {
        $grp = @($items | Where-Object { $_.Kind -eq $k } | Sort-Object { -[double]$_.Size }, { $_.Label }); if (-not $grp.Count) { continue }
        $h = New-Text ('{0} ({1})' -f $LeftKinds[$k], $grp.Count); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 4 10 4 4; [void]$l.Children.Add($h)
        foreach ($i in $grp) {
            $row = [Windows.Controls.Border]::new(); $row.Style = $Window.FindResource('SvcRow'); $row.Padding = New-Thickness 8 4 6 4; $row.Margin = New-Thickness 4 1 4 1
            $dp = [Windows.Controls.DockPanel]::new(); $row.Child = $dp
            if ($i.Kind -eq 'Dir') {
                $ob = [Windows.Controls.Button]::new(); $ob.Style = $Window.FindResource('IconBtn'); $ob.Content = [string][char]0xE838; $ob.Width = 28; $ob.Height = 24; $ob.ToolTip = 'Ouvrir le dossier'; $ob.Tag = $i.Path
                $ob.Add_Click({ param($s, $e) Start-Process explorer.exe -ArgumentList ('"{0}"' -f $s.Tag) })
                [Windows.Controls.DockPanel]::SetDock($ob, 'Right'); [void]$dp.Children.Add($ob)
                $st = New-Text ('{0}  ·  {1:dd/MM/yyyy}' -f (Format-SizeUi $i.Size), $i.Age) 'Muted'; $st.VerticalAlignment = 'Center'; $st.Margin = New-Thickness 10 0 6 0
                $st.ToolTip = 'Taille  ·  dernière modification'
                [Windows.Controls.DockPanel]::SetDock($st, 'Right'); [void]$dp.Children.Add($st)
            }
            $sp = [Windows.Controls.StackPanel]::new()
            $t1 = New-Text $i.Label; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'
            $t2 = New-Text ('{0}  ·  {1}' -f $(if ($i.Kind -eq 'Dir' -or $i.Kind -eq 'Reg') { $i.Path } else { $i.Where }), $i.Why) 'Muted'; $t2.FontSize = 11; $t2.TextTrimming = 'CharacterEllipsis'; $t2.ToolTip = $t2.Text
            [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2)
            $data = Test-LeftUserData $i.Kind $i.Path
            if ($data) { $rn = [Windows.Documents.Run]::new('  ·  peut contenir vos données'); $rn.FontWeight = [Windows.FontWeights]::Normal; $rn.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'WarnFgBrush'); $t1.Inlines.Add($rn) }
            $cb = New-CheckBox $sp (-not $data) $null $i
            if (-not $data) { $LeftUI.Sel[$i.Path] = $i }
            $cb.Add_Click({ param($s, $e) if ($s.IsChecked) { $LeftUI.Sel[$s.Tag.Path] = $s.Tag } else { $LeftUI.Sel.Remove($s.Tag.Path) }; Update-LeftStatus })
            [void]$dp.Children.Add($cb); [void]$l.Children.Add($row)
        }
    }
    # zoom de la fenêtre sur les lignes ajoutées (texte de taille héritée de la liste : déjà agrandi, laissé)
    foreach ($c in $l.Children) {
        if ($c -is [Windows.Controls.TextBlock] -and "$([Windows.DependencyPropertyHelper]::GetValueSource($c, [Windows.Controls.TextBlock]::FontSizeProperty).BaseValueSource)" -in 'Inherited', 'Default') { continue }
        Update-WinTextZoom $LeftUI.Win $c
    }
    Update-LeftStatus
}
function Update-LeftStatus {
    $s = [double]0; foreach ($v in $LeftUI.Sel.Values) { $s += [double]$v.Size }
    $n = @($LeftUI.Items).Count
    if (-not $n) { $LeftUI.Status.Text = $(if ($null -eq $LeftUI.Items) { '' } else { 'Recherche terminée : aucun reste' }); $LeftUI.Del.IsEnabled = $false; return }
    $LeftUI.Status.Text = '{0} {1}  ·  {2} {3}  ·  {4}' -f $n, (Get-Plural $n 'élément' 'éléments'), $LeftUI.Sel.Count, (Get-Plural $LeftUI.Sel.Count 'coché' 'cochés'), (Format-SizeUi $s)
    $LeftUI.Del.IsEnabled = $LeftUI.Sel.Count -gt 0 -and -not $LeftUI.Job -and -not $BgJobs.ContainsKey('LeftDel')
}
function Remove-LeftSelection {
    if (-not $LeftUI.Sel.Count -or $BgJobs.ContainsKey('LeftDel')) { return }
    $items = @($LeftUI.Sel.Values)
    $lines = @($items | ForEach-Object { '{0}  ·  {1}' -f $LeftKinds[$_.Kind], $(if ($_.Kind -eq 'Dir' -or $_.Kind -eq 'Reg') { $_.Path } else { $_.Label }) + $(if (Test-LeftUserData $_.Kind $_.Path) { '  ·  peut contenir vos données' } else { '' }) })
    $bak = Join-Path (Get-LogPath 'Etat') 'restes-sauvegardes'
    $foot = 'Dossiers mis à la corbeille (espace rendu une fois la corbeille vidée). Services et clés du registre sauvegardés avant (.reg dans {0}) ; tâches planifiées restaurables depuis Services et tâches > Tâches supprimées.' -f $bak
    if (-not (Confirm-List ('Supprimer {0} {1} ?' -f $items.Count, (Get-Plural $items.Count 'reste' 'restes')) $lines $foot 'Supprimer' 'WarnBtn')) { return }
    $Sync.LeftDel = [hashtable]::Synchronized(@{ Items = $items; Bak = $bak; TaskBak = (Get-LogPath 'TachesSuppr') })
    $LeftUI.Del.IsEnabled = $false; $LeftUI.Status.Text = 'Suppression en cours...'; $LeftUI.Prog.Visibility = 'Visible'
    Start-BgJob 'LeftDel' $LeftDelScript
}
$BgJobDone['LeftDel'] = {
    $q = $Sync.LeftDel; if (-not $q) { return }
    Request-CleanRemeasure
    $nf = @($q.Fail).Count
    Write-UiLog ('Restes de logiciels : {0} {1}{2}{3}.' -f $q.Ok, (Get-Plural $q.Ok 'supprimé' 'supprimés'), $(if ($q.Freed) { ' ({0})' -f (Format-FreedText $q.Freed $true) } else { '' }), $(if ($nf) { ", $nf refusés : " + (@($q.Fail) -join ' ; ') } else { '' })) $(if ($nf) { 'WARN' } else { 'OK' })
    Add-SessionEvent 'Logiciels' 'Restes de logiciels' ('{0} {1}, {2}' -f $q.Ok, (Get-Plural $q.Ok 'élément supprimé' 'éléments supprimés'), (Format-SizeUi $q.Freed)) 'ok'
    Show-Toast $(if ($q.Freed) { 'Restes supprimés : {0}' -f (Format-FreedText $q.Freed $true) } else { '{0} {1}' -f $q.Ok, (Get-Plural $q.Ok 'reste supprimé' 'restes supprimés') }) (-not $nf)
    if ($nf) { Show-Info ("Certains restes n'ont pas pu être supprimés :`n`n" + (@($q.Fail) -join "`n")) 'Warn' }
    try { Update-TskRestoreButton; Reset-SvcTskList } catch { Write-Ignored 'Services et tâches après les restes' $_ }
    if ($LeftUI.Win) {
        $LeftUI.Prog.Visibility = 'Collapsed'
        $done = @{}; foreach ($i in $q.Items) { if ($i.Kind -ne 'Dir' -or -not [IO.Directory]::Exists($i.Path)) { if (-not (@($q.Fail) | Where-Object { $_ -like "$($i.Label) : *" })) { $done[$i.Path] = 1 } } }
        $LeftUI.Items = @($LeftUI.Items | Where-Object { -not $done.ContainsKey($_.Path) })
        Show-LeftItem
    }
}
# listes des services et des tâches à relire (désinstallation, restes supprimés) : tout de suite si l'onglet est affiché,
# sinon à sa prochaine ouverture
function Reset-SvcTskList {
    $SvcUI.Fresh = $false; $TskUI.Fresh = $false
    if ("$($Sync.CurPage)" -ne 'Svc') { return }
    if ($SvcUI.Mode -eq 'Tsk') { Start-TskRead } else { Start-SvcRead }
}
# après une désinstallation : recherche des restes proposée (logiciels retirés de la liste, informations relevées avant)
function Request-LeftAfterRemove([string[]]$Ids) {
    try { Reset-SvcTskList } catch { Write-Ignored 'Services après désinstallation' $_ }
    $tg = @(foreach ($id in $Ids) { $h = $SoftUI.RemoveHints[$id]; if ($h) { $h } })
    if (-not $tg.Count) { return }
    Invoke-OutOfTick { param($a)
        $nm = @($a.T | ForEach-Object { $_.Name }) -join ', '
        $v = Show-Dialog ("$nm désinstallé.`n`nRechercher ce qu'il a laissé (dossiers, services, tâches planifiées, clés du registre) ?") 'Question' @(@{ T = 'Plus tard'; V = $false; C = $true }, @{ T = 'Rechercher les restes'; V = $true; S = 'PrimaryBtn'; D = $true })
        if ($v -eq $true) { try { Show-LeftFinder $a.T } catch { Write-UiLog "Restes de logiciels : $($_.Exception.Message)" 'ERROR' } }
    } @{ T = $tg }
}
