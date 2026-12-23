# -Throw : erreur d'ouverture (accès refusé) transmise à l'appelant au lieu de $null (clé absente : $null dans tous les cas)
function Open-RegKey([string]$Path, [bool]$Write = $false, [bool]$Create = $false, [switch]$Throw) {
    if ($Path -like 'HKCU\*') {
        if ($HkuSidOk) { $root = [Microsoft.Win32.Registry]::Users; $sub = "$UserSid\" + $Path.Substring(5) }
        else { $root = [Microsoft.Win32.Registry]::CurrentUser; $sub = $Path.Substring(5) }
    }
    elseif ($Path -like 'HKLM\*') { $root = [Microsoft.Win32.Registry]::LocalMachine; $sub = $Path.Substring(5) }
    elseif ($Path -like 'HKU\*')  { $root = [Microsoft.Win32.Registry]::Users; $sub = $Path.Substring(4) }
    else { return $null }
    if ($Create) { return $root.CreateSubKey($sub) }
    if ($Throw) { return $root.OpenSubKey($sub, $Write) }
    try { $root.OpenSubKey($sub, $Write) } catch { $null }
}
function Get-RegValue([string]$Path, [string]$Name) {
    $k = Open-RegKey $Path
    if (-not $k) { return $null }
    try { $v = $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() }
    # tableau (REG_MULTI_SZ) renvoyé tel quel : appeler avec @((Get-RegValue ...)) ou passer par une variable, @(Get-RegValue ...)
    # donnerait un tableau dans un tableau
    if ($v -is [array]) { return ,$v }
    $v
}
function Set-RegValueDirect([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord') {
    if ($null -eq $Value) {
        # clé protégée (UCPD, ACL, Policies) : refus transmis (avant : avalé, suppression annoncée sans avoir eu lieu et repli
        # par la stratégie locale jamais tenté)
        $k = Open-RegKey $Path $true -Throw
        if ($k) { try { $k.DeleteValue($Name, $false) } finally { $k.Close() } }
        return
    }
    $k = Open-RegKey $Path $true $true
    try {
        switch ($Type) {
            'DWord'  { $k.SetValue($Name, [int]$Value, [Microsoft.Win32.RegistryValueKind]::DWord) }
            'QWord'  { $k.SetValue($Name, [long]$Value, [Microsoft.Win32.RegistryValueKind]::QWord) }
            'Binary' { $k.SetValue($Name, [byte[]]$Value, [Microsoft.Win32.RegistryValueKind]::Binary) }
            default  { $k.SetValue($Name, [string]$Value, [Microsoft.Win32.RegistryValueKind]::String) }
        }
    } finally { $k.Close() }
}
# Écriture refusée sous HKLM\SOFTWARE\Policies (pilote UCPD ou ACL) : la valeur passe par la stratégie de groupe locale
# (Registry.pol + gpupdate), appliquée par le service Stratégie de groupe et non par PowerShell.
# Suppression ($Value = $null) refusée : même repli (Set-LocalPolicyValue écrit alors « **del.<nom> »).
function Set-RegValue([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord') {
    try { Set-RegValueDirect $Path $Name $Value $Type }
    catch {
        $inner = $_.Exception; while ($inner.InnerException) { $inner = $inner.InnerException }
        if ($Path -like 'HKLM\SOFTWARE\Policies\*' -and $Type -eq 'DWord' -and ($inner -is [UnauthorizedAccessException] -or $inner -is [Security.SecurityException])) {
            Write-UiLog ("$(if ($null -eq $Value) { 'Suppression' } else { 'Écriture' }) directe refusée ($Path\$Name) : application par stratégie de groupe locale.") 'WARN'
            Set-LocalPolicyValue $Path.Substring(5) $Name $Value
            return
        } else { throw }
    }
    # valeur HKLM aussi définie par la stratégie de groupe locale avec une autre valeur : Windows remettrait celle de la
    # stratégie à sa prochaine actualisation (réglage « modifié hors de l'application » au lancement suivant, AutoRun et
    # Widgets qui alternaient : I-01). Sous une clé de stratégie, l'entrée de Registry.pol est mise à jour à la nouvelle
    # valeur (Sync-LocalPolicyEntry) ; elle n'est jamais retirée (le service Stratégie de groupe supprimerait alors la
    # valeur qu'il avait posée, c'est-à-dire celle que l'on vient d'écrire). Mise à jour impossible : signalé au Journal.
    if ($Path -like 'HKLM\*') {
        $key = $Path.Substring(5)
        if (Test-PolicyKey $key) {
            try { if (Sync-LocalPolicyEntry $key $Name $Value $Type) { Write-UiLog "$Path\$Name : stratégie de groupe locale mise à jour (Windows ne remettra plus l'ancienne valeur)." 'OK'; return } }
            catch { Write-Ignored 'Stratégie locale (mise à jour de Registry.pol)' $_ }
        }
        try {
            $e = Get-LocalPolicyEntry $Path.Substring(5) $Name
            if ($e) {
                $pv = Format-PolEntryValue $e; $nv = $(if ($null -eq $Value) { '(supprimée)' } else { "$Value" })
                if ("$pv" -ne $nv) { Write-UiLog ("$Path\$Name : la stratégie de groupe locale impose « $pv » (valeur écrite : $nv) ; Windows la remettra à la prochaine actualisation, à changer dans gpedit.msc.") 'WARN' }
            }
        } catch { Write-Ignored 'Stratégie locale' $_ }
    }
}
# entrée de la stratégie de groupe locale de l'ordinateur (Registry.pol) pour une valeur HKLM (clé sans « HKLM\ ») ;
# $null si absente ou fichier illisible
function Get-LocalPolicyEntry([string]$Key, [string]$Name, [string]$File = (Join-Path $env:windir 'System32\GroupPolicy\Machine\Registry.pol')) {
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    # liste gardée tant que le fichier n'a pas changé (taille, date) : consultée à chaque valeur HKLM écrite, relue seulement
    # après une modification (par l'application ou la stratégie de groupe)
    $list = $null
    try {
        $fi = [IO.FileInfo]::new($File); $sig = '{0}|{1}|{2}' -f $File, $fi.Length, $fi.LastWriteTimeUtc.Ticks
        if ($script:PolCache -and $script:PolCache.Sig -eq $sig) { $list = $script:PolCache.List }
        else { $list = Read-PolFile $File; $script:PolCache = @{ Sig = $sig; List = $list } }
    } catch { return $null }
    foreach ($e in $list) { if ($e.Key -eq $Key -and ($e.Name -eq $Name -or $e.Name -eq "**del.$Name")) { return $e } }
    $null
}
# valeur d'une entrée de Registry.pol en texte (« (supprimée) » pour une suppression imposée)
function Format-PolEntryValue($E) {
    if ("$($E.Name)" -like '[*][*]del.*') { return '(supprimée)' }
    switch ([int]$E.Type) {
        4 { if ($E.Data.Length -ge 4) { "$([BitConverter]::ToInt32($E.Data, 0))" } else { '' } }
        11 { if ($E.Data.Length -ge 8) { "$([BitConverter]::ToInt64($E.Data, 0))" } else { '' } }
        { $_ -in 1, 2 } { [Text.Encoding]::Unicode.GetString($E.Data).TrimEnd([char]0) }
        default { "type $($E.Type)" }
    }
}
# Registry.pol (format PReg) : en-tête « PReg » + version 1, puis entrées [clé;valeur;type;taille;données] en UTF-16LE.
# Lecture stricte : tout écart de format arrête la lecture avec une erreur (jamais de réécriture d'un fichier lu partiellement).
function Read-PolFile([string]$File) {
    $list = [Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $File)) { return ,$list }
    $b = [IO.File]::ReadAllBytes($File)
    if ($b.Length -eq 0) { return ,$list }
    if ($b.Length -lt 8 -or [BitConverter]::ToUInt32($b, 0) -ne 0x67655250 -or [BitConverter]::ToUInt32($b, 4) -ne 1) { throw "en-tête PReg invalide ($File)" }
    # boucles directes (avant : un bloc de script appelé pour chaque champ et chaque caractère, 0,2 s par lecture d'un fichier
    # de 100 entrées, lecture refaite à chaque valeur HKLM écrite) ; mêmes contrôles stricts, mêmes messages
    $u = [Text.Encoding]::Unicode; $i = 8; $len = $b.Length
    while ($i -lt $len) {
        $f = @(0, 0, 0, 0)
        for ($part = 0; $part -lt 2; $part++) {
            if ($i + 2 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
            $code = $(if ($part -eq 0) { 0x5B } else { 0x3B })
            if ([BitConverter]::ToUInt16($b, $i) -ne $code) { throw ("séparateur 0x{0:X2} attendu à l'octet {1} ($File)" -f $code, $i) }
            $i += 2; $st = $i
            while ($true) { if ($i + 2 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }; if ($b[$i] -eq 0 -and $b[$i + 1] -eq 0) { break }; $i += 2 }
            $f[$part] = $u.GetString($b, $st, $i - $st); $i += 2
        }
        for ($part = 2; $part -lt 4; $part++) {
            if ($i + 2 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
            if ([BitConverter]::ToUInt16($b, $i) -ne 0x3B) { throw ("séparateur 0x{0:X2} attendu à l'octet {1} ($File)" -f 0x3B, $i) }
            $i += 2
            if ($i + 4 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
            $f[$part] = [BitConverter]::ToUInt32($b, $i); $i += 4
        }
        if ($i + 2 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
        if ([BitConverter]::ToUInt16($b, $i) -ne 0x3B) { throw ("séparateur 0x{0:X2} attendu à l'octet {1} ($File)" -f 0x3B, $i) }
        $i += 2; $sz = [long]$f[3]
        if ($i + $sz -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
        $d = [byte[]]::new($sz); [Array]::Copy($b, $i, $d, 0, $sz); $i += $sz
        if ($i + 2 -gt $len) { throw "fin de fichier inattendue à l'octet $i ($File)" }
        if ([BitConverter]::ToUInt16($b, $i) -ne 0x5D) { throw ("séparateur 0x{0:X2} attendu à l'octet {1} ($File)" -f 0x5D, $i) }
        $i += 2
        $list.Add([pscustomobject]@{ Key = $f[0]; Name = $f[1]; Type = $f[2]; Data = $d })
    }
    ,$list
}
function ConvertTo-PolData($List) {
    $ms = [IO.MemoryStream]::new(); $u = [Text.Encoding]::Unicode
    $w = { param([byte[]]$x) $ms.Write($x, 0, $x.Length) }
    & $w ([byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0))
    foreach ($e in $List) {
        & $w $u.GetBytes('['); & $w $u.GetBytes($e.Key + [char]0); & $w $u.GetBytes(';'); & $w $u.GetBytes($e.Name + [char]0); & $w $u.GetBytes(';')
        & $w ([BitConverter]::GetBytes([uint32]$e.Type)); & $w $u.GetBytes(';'); & $w ([BitConverter]::GetBytes([uint32]$e.Data.Length)); & $w $u.GetBytes(';')
        & $w $e.Data; & $w $u.GetBytes(']')
    }
    ,$ms.ToArray()
}
# Écriture sûre : fichier temporaire, relecture et comparaison entrée par entrée, puis remplacement de l'original
function Write-PolFile([string]$File, $List) {
    $ErrorActionPreference = 'Stop'
    $bytes = ConvertTo-PolData $List
    $tmp = "$File.olivm.tmp"
    [IO.File]::WriteAllBytes($tmp, $bytes)
    try {
        $chk = Read-PolFile $tmp
        if ($chk.Count -ne $List.Count) { throw "vérification : $($chk.Count) entrée(s) relue(s) sur $($List.Count)" }
        for ($x = 0; $x -lt $chk.Count; $x++) {
            $a = $chk[$x]; $e = $List[$x]
            if ($a.Key -ne $e.Key -or $a.Name -ne $e.Name -or $a.Type -ne $e.Type -or [Convert]::ToBase64String($a.Data) -ne [Convert]::ToBase64String([byte[]]$e.Data)) {
                throw "vérification : entrée $($x + 1) différente après écriture"
            }
        }
        # substitution d'un coup (File.Replace, droits du fichier conservés) : une coupure ne laisse jamais un Registry.pol tronqué
        if ([IO.File]::Exists($File)) { [IO.File]::Replace($tmp, $File, [NullString]::Value) } else { [IO.File]::Move($tmp, $File) }
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
}
# Sauvegarde de Registry.pol et gpt.ini avant toute modification :
# - 1re sauvegarde gardée une fois pour toutes (Registry_origine.pol, gpt_origine.ini : état avant la 1re modification
#   depuis la version 1.19.5, avant toute modification sur un poste neuf), jamais purgée ni écrasée ;
# - copies datées à la milliseconde, jamais écrasées (deux écritures dans la même seconde écrasaient l'original par le
#   fichier déjà modifié), 20 dernières conservées.
function Backup-LocalPolicy([string]$Pol, [string]$Ini) {
    $ErrorActionPreference = 'Stop'
    $bk = Join-Path (Get-LogPath 'Etat') 'gpo-sauvegarde'
    [void][IO.Directory]::CreateDirectory($bk)
    $stamp = '{0:yyyyMMdd-HHmmss-fff}' -f (Get-Date)
    $saved = @()
    foreach ($s in @(@($Pol, 'Registry', '.pol'), @($Ini, 'gpt', '.ini'))) {
        if (-not (Test-Path -LiteralPath $s[0])) { continue }
        $o = Join-Path $bk ($s[1] + '_origine' + $s[2])
        if (-not (Test-Path -LiteralPath $o)) { [IO.File]::Copy($s[0], $o, $false); $saved += $o }
        $d = Join-Path $bk ($s[1] + '_' + $stamp + $s[2]); $n = 1
        while (Test-Path -LiteralPath $d) { $d = Join-Path $bk ('{0}_{1}-{2}{3}' -f $s[1], $stamp, $n, $s[2]); $n++ }
        [IO.File]::Copy($s[0], $d, $false)
        $saved += $d
    }
    # purge des seules copies datées (nom commençant par un chiffre après le préfixe), l'origine n'est jamais retirée
    foreach ($f in 'Registry', 'gpt') {
        Get-ChildItem -LiteralPath $bk -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match ('^' + $f + '_\d') } | Sort-Object Name -Descending | Select-Object -Skip 20 | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    $saved
}
# Une seule sauvegarde datée par changement de réglage ($GpState.Batch posé par Invoke-TweakChange) : un choix qui écrit
# plusieurs valeurs (Mises à jour de Windows : 5 retirées, 4 écrites) faisait jusqu'à 9 copies, et 2 ou 3 changements
# chassaient des 20 copies gardées celles des modifications précédentes. Hors d'un changement de réglage : une par écriture.
function Backup-LocalPolicyOnce([string]$Pol, [string]$Ini) {
    if ($GpState -and $GpState.Batch) {
        if ($GpState.Backed -eq $GpState.Batch) { return @() }
        $GpState.Backed = $GpState.Batch
    }
    Backup-LocalPolicy $Pol $Ini
}
function Set-LocalPolicyValue([string]$Key, [string]$Name, $Value) {
    # toute erreur interrompt la procédure (pas de gpt.ini ni de gpupdate si Registry.pol n'a pas été écrit)
    $ErrorActionPreference = 'Stop'
    $root = Join-Path $env:windir 'System32\GroupPolicy'
    $dir = Join-Path $root 'Machine'; [void][IO.Directory]::CreateDirectory($dir)
    $pol = Join-Path $dir 'Registry.pol'
    $ini = Join-Path $root 'gpt.ini'
    # lecture stricte AVANT toute écriture : un fichier non conforme n'est jamais modifié
    try { $list = Read-PolFile $pol }
    catch { Write-UiLog ('Stratégie locale non modifiée : Registry.pol illisible ({0}).' -f $_.Exception.Message) 'ERROR'; throw }
    $saved = Backup-LocalPolicyOnce $pol $ini
    if ($saved) { Write-FileLog ('Sauvegarde de la stratégie locale : ' + ($saved -join ', ')) }
    $keep = [Collections.Generic.List[object]]::new()
    foreach ($e in $list) { if (-not ($e.Key -eq $Key -and ($e.Name -eq $Name -or $e.Name -eq "**del.$Name"))) { $keep.Add($e) } }
    if ($null -eq $Value) { $keep.Add([pscustomobject]@{ Key = $Key; Name = "**del.$Name"; Type = 1; Data = [Text.Encoding]::Unicode.GetBytes(' ' + [char]0) }) }
    else { $keep.Add([pscustomobject]@{ Key = $Key; Name = $Name; Type = 4; Data = [BitConverter]::GetBytes([int]$Value) }) }
    Write-PolFile $pol $keep
    Update-LocalPolicyVersion $ini
    Write-UiLog ("Stratégie locale écrite : HKLM\$Key\$Name = " + $(if ($null -eq $Value) { '(supprimée)' } else { $Value }) + ' (visible dans gpedit.msc), application par gpupdate en cours.') 'OK'
    Start-Process -FilePath "$env:windir\System32\gpupdate.exe" -ArgumentList '/target:computer', '/wait:0' -WindowStyle Hidden
    $GpState.Started = $true
}
# gpt.ini : version de la partie ordinateur incrémentée (16 bits de poids faible) et extension « Registre » déclarée, valeurs
# modifiées sur place dans la section [General] (les autres sections et lignes sont conservées)
function Update-LocalPolicyVersion([string]$Ini) {
    $ErrorActionPreference = 'Stop'
    $lines = [Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $ini) { foreach ($l in @(Get-Content -LiteralPath $ini -Encoding Default)) { $lines.Add($l) } }
    $gen = -1; for ($x = 0; $x -lt $lines.Count; $x++) { if ($lines[$x] -match '^\s*\[General\]\s*$') { $gen = $x; break } }
    if ($gen -lt 0) { $lines.Insert(0, '[General]'); $gen = 0 }
    $end = $lines.Count; for ($x = $gen + 1; $x -lt $lines.Count; $x++) { if ($lines[$x] -match '^\s*\[') { $end = $x; break } }
    $cse = '[{35378EAC-683F-11D2-A89A-00C04FBBCFA2}{D02B1F72-3407-48AE-BA88-E8213C6761F1}]'
    $vi = -1; $ei = -1
    for ($x = $gen + 1; $x -lt $end; $x++) {
        if ($lines[$x] -match '^\s*Version\s*=') { $vi = $x } elseif ($lines[$x] -match '^\s*gPCMachineExtensionNames\s*=') { $ei = $x }
    }
    $ver = [uint32]0; if ($vi -ge 0 -and $lines[$vi] -match '=\s*(\d+)') { $ver = [uint32]$Matches[1] }
    $mach = ($ver -band 0xFFFF) + 1; $ver = ($ver -band 0xFFFF0000) -bor ($mach -band 0xFFFF)
    if ($ei -ge 0) {
        $ext = ($lines[$ei] -split '=', 2)[1].Trim()
        if ($ext -notmatch '35378EAC-683F-11D2-A89A-00C04FBBCFA2') { $lines[$ei] = "gPCMachineExtensionNames=$cse$ext" }
    }
    else { $lines.Insert($end, "gPCMachineExtensionNames=$cse"); $end++ }
    if ($vi -ge 0) { $lines[$vi] = "Version=$ver" } else { $lines.Insert($end, "Version=$ver") }
    Write-FileAtomic $ini (($lines -join "`r`n") + "`r`n") ([Text.Encoding]::Default) -NoBackup
}
# clé (sans « HKLM\ ») gérée par la stratégie de groupe : seules ces valeurs sont alignées sur Registry.pol
function Test-PolicyKey([string]$Key) { $Key -like 'SOFTWARE\Policies\*' -or $Key -like 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\*' }
# données PReg d'une valeur dans le type donné (4 DWORD, 11 QWORD, 1 / 2 chaîne, 3 binaire) ; $null si type non pris en charge
function ConvertTo-PolValueData([int]$Type, $Value) {
    switch ($Type) {
        4 { return ,[BitConverter]::GetBytes([int]$Value) }
        11 { return ,[BitConverter]::GetBytes([long]$Value) }
        { $_ -in 1, 2 } { return ,[Text.Encoding]::Unicode.GetBytes("$Value" + [char]0) }
        3 { if ($Value -is [byte[]]) { return ,[byte[]]$Value } }
    }
    $null
}
# Registry.pol en mémoire : la 1re entrée de la valeur (ou de sa suppression imposée « **del.<nom> ») prend la nouvelle
# valeur à sa place, dans le type de l'entrée (une suppression imposée remplacée par une valeur prend le type écrit) ;
# valeur supprimée : entrée « **del.<nom> » comme Set-LocalPolicyValue ; doublons de la même valeur retirés ; autres entrées
# inchangées (même ordre, mêmes octets). Nouvelle liste, ou $null si rien à changer (entrée absente : rien n'est créé ;
# déjà à jour ; type non pris en charge).
function Update-PolEntryList($List, [string]$Key, [string]$Name, $Value, [string]$Type = 'DWord') {
    $out = [Collections.Generic.List[object]]::new(); $found = $false; $chg = $false
    foreach ($e in $List) {
        if (-not ($e.Key -eq $Key -and ($e.Name -eq $Name -or $e.Name -eq "**del.$Name"))) { $out.Add($e); continue }
        if ($found) { $chg = $true; continue }
        $found = $true; $del = "$($e.Name)" -like '[*][*]del.*'
        if ($null -eq $Value) { $n = [pscustomobject]@{ Key = $e.Key; Name = $(if ($del) { $e.Name } else { "**del.$($e.Name)" }); Type = 1; Data = [Text.Encoding]::Unicode.GetBytes(' ' + [char]0) } }
        else {
            $t = $(if ($del) { switch ($Type) { 'DWord' { 4 } 'QWord' { 11 } 'Binary' { 3 } default { 1 } } } else { [int]$e.Type })
            $d = ConvertTo-PolValueData $t $Value
            if ($null -eq $d) { return $null }
            $n = [pscustomobject]@{ Key = $e.Key; Name = $(if ($del) { $Name } else { $e.Name }); Type = $t; Data = $d }
        }
        if ($n.Name -cne $e.Name -or $n.Type -ne $e.Type -or [Convert]::ToBase64String([byte[]]$n.Data) -ne [Convert]::ToBase64String([byte[]]$e.Data)) { $out.Add($n); $chg = $true }
        else { $out.Add($e) }
    }
    if (-not $chg) { return $null }
    ,$out
}
# Valeur de stratégie écrite directement (I-01, choix d'Olivier en 1.21.40) : entrée de Registry.pol pour la même clé et
# valeur mise à jour, au lieu de laisser la stratégie remettre l'ancienne valeur. Lecture stricte, sauvegarde, écriture
# sûre et version de gpt.ini comme Set-LocalPolicyValue, sans gpupdate (valeur déjà en place). $true si Registry.pol a
# été modifié, $false sinon (pas de fichier, pas d'entrée, entrée déjà à jour) ; erreur transmise à l'appelant.
function Sync-LocalPolicyEntry([string]$Key, [string]$Name, $Value, [string]$Type = 'DWord') {
    $ErrorActionPreference = 'Stop'
    $root = Join-Path $env:windir 'System32\GroupPolicy'
    $pol = Join-Path $root 'Machine\Registry.pol'; $ini = Join-Path $root 'gpt.ini'
    if (-not (Test-Path -LiteralPath $pol)) { return $false }
    $new = Update-PolEntryList (Read-PolFile $pol) $Key $Name $Value $Type
    if ($null -eq $new) { return $false }
    $saved = Backup-LocalPolicyOnce $pol $ini
    if ($saved) { Write-FileLog ('Sauvegarde de la stratégie locale : ' + ($saved -join ', ')) }
    Write-PolFile $pol $new
    Update-LocalPolicyVersion $ini
    Write-FileLog ("Stratégie locale mise à jour : entrée HKLM\$Key\$Name de Registry.pol alignée sur la valeur écrite (" + $(if ($null -eq $Value) { '(supprimée)' } else { "$Value" }) + '), version de gpt.ini incrémentée.')
    $true
}
function Test-RegKey([string]$Path) { $k = Open-RegKey $Path; if ($k) { $k.Close(); return $true }; $false }
# Clé supprimable (revue 1.20.16, X-05) : $null si permis, sinon le motif. Refus : chemin vide, nom final vide (« ...\ » :
# DeleteSubKeyTree('') supprimait la clé parente elle-même, toute la clé Uninstall par exemple), caractères génériques,
# moins de 4 niveaux (ruche + 3 : HKLM\SOFTWARE\Microsoft est refusé, HKCU\Software\Classes\CLSID\{...} accepté), ruche
# inconnue, clés racines du système (Windows, CurrentVersion, Uninstall, Run, Policies, Services...).
function Test-RegKeyDeletable([string]$Path) {
    if (-not "$Path".Trim()) { return 'chemin vide' }
    if ($Path.EndsWith('\') -or $Path.Contains('\\')) { return "nom de clé vide : $Path" }
    if ($Path.IndexOfAny([char[]]'*?') -ge 0) { return "caractère générique : $Path" }
    $seg = @($Path -split '\\')
    if ($seg[0] -notin 'HKLM', 'HKCU', 'HKU', 'HKCR', 'HKEY_LOCAL_MACHINE', 'HKEY_CURRENT_USER', 'HKEY_USERS', 'HKEY_CLASSES_ROOT') { return "ruche inconnue : $Path" }
    if ($seg.Count -lt 4) { return "clé trop haute dans le registre : $Path" }
    if ($seg[-1] -in 'Uninstall', 'Run', 'RunOnce', 'Policies', 'Services', 'CurrentVersion', 'Windows', 'Microsoft', 'Classes', 'CLSID', 'Software', 'Control', 'CurrentControlSet', 'ControlSet001', 'Explorer', 'Winlogon', 'Shell Folders', 'User Shell Folders', 'Environment') { return "clé système : $Path" }
    $null
}
function Remove-RegKey([string]$Path) {
    $why = Test-RegKeyDeletable $Path
    if ($why) { throw "suppression de clé refusée ($why)" }
    $i = $Path.LastIndexOf('\')
    $pk = Open-RegKey $Path.Substring(0, $i) $true
    if ($pk) { try { $pk.DeleteSubKeyTree($Path.Substring($i + 1), $false) } finally { $pk.Close() } }
}

