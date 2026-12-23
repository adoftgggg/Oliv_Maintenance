# Tâches exécutées en arrière-plan (runspace du worker), partie 1 : outils communs, nettoyage, journal des tâches
$WorkerScript = @'
$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'
$SysDrive  = $env:SystemDrive
$SysLetter = $SysDrive.TrimEnd(':')

function Write-TaskLog {
    param([string]$Message, [string]$Level = 'INFO')
    if ([string]::IsNullOrEmpty($Message)) { $line = '' }
    else { $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message }
    # bilan par tâche pour le rapport d'intervention : erreurs, avertissements, dernier message de résultat
    if ($Sync.TaskRes) {
        if ($Level -eq 'ERROR') { $Sync.TaskRes.Err++ } elseif ($Level -eq 'WARN') { $Sync.TaskRes.Warn++ }
        if ($Level -in 'OK', 'BILAN', 'WARN', 'ERROR' -and $Message) { $Sync.TaskRes.Last = $Message }
    }
    # « Réparer et réessayer » (Windows Update) : un seul bandeau pour toute la réparation (Show-WuFailBanner)
    if ($Level -eq 'ERROR' -and $Sync.Params.WuRepair) { [void]$Sync.WuErrOwn.Add($Message) }
    $Sync.Queue.Enqueue($line)
    try { [IO.File]::AppendAllText($Sync.LogFile, $line + [Environment]::NewLine, [Text.Encoding]::UTF8) }
    catch {
        if (-not $Sync.LogFileErr) {
            $Sync.LogFileErr = $true
            $Sync.Queue.Enqueue(('{0} [WARN ] Écriture du journal de la tâche impossible ({1}) : {2}' -f (Get-Date -Format 'HH:mm:ss'), $Sync.LogFile, $_.Exception.Message))
        }
    }
}
function V($x) { if ($null -eq $x -or "$x" -eq '') { 'n/d' } else { $x } }
# valeur brute d'un attribut SMART ATA : 32 bits de poids faible (certains disques rangent d'autres données dans les octets
# hauts : heures de fonctionnement Seagate...). 0xFFFFFFFFL : 0xFFFFFFFF vaut [int]-1 sous Windows PowerShell 5.1 et ne
# masquait rien
function Get-SmartLow($Raw) { if ($null -eq $Raw) { return $null }; [uint64]$Raw -band 0xFFFFFFFFL }
# espace libre en octets (pas d'arrondi en Go : un gain de quelques Mo doit rester visible)
function Get-FreeSpace { try { [double]([IO.DriveInfo]::new($SysLetter).AvailableFreeSpace) } catch { [double]0 } }
# temps écoulé « mm:ss », « h:mm:ss » au-delà d'une heure (même fonction que dans l'interface)
function Format-Elapsed($T) { $s = [TimeSpan]$T; if ($s.TotalHours -ge 1) { '{0}:{1:mm\:ss}' -f [int][math]::Floor($s.TotalHours), $s } else { '{0:mm\:ss}' -f $s } }
# jamais « 0 Ko » : $Zero pour une taille nulle, octets sous 1 Ko
function Format-Size {
    param([double]$Bytes, [string]$Zero = 'néant')
    if ($Bytes -le 0) { return $Zero }
    if ($Bytes -lt 1KB) { return '{0:N0} o' -f $Bytes }
    if ($Bytes -ge 1GB) { '{0:N2} Go' -f ($Bytes / 1GB) } elseif ($Bytes -ge 1MB) { '{0:N1} Mo' -f ($Bytes / 1MB) } else { '{0:N0} Ko' -f ($Bytes / 1KB) }
}
function Get-DirSize { param([string]$Path) Get-FastSize $Path }
# Suppressions en administrateur dans des dossiers modifiables par un utilisateur standard (profils, Temp, cache du Store,
# Windows\Temp...) : par handle, code natif _OlivM.SafeFs (native\Fichiers.cs). Chaque élément est ouvert sans suivre de lien,
# son chemin réel doit rester sous le dossier nettoyé, puis il est supprimé par ce même handle. Avant : attributs lus puis
# suppression par nom, une jonction posée entre les deux (dossier parent remplacé) faisait supprimer un fichier système.
# Lien rencontré : le lien seul est supprimé, jamais sa cible. Erreurs ignorées (élément gardé).
function Remove-TreeSafe([string]$Dir) {
    try { [void][_OlivM.SafeFs]::Remove($Dir, [IO.Path]::GetDirectoryName($Dir), $false) } catch { $null = $_ }
}
function Clear-Folder {
    param([string]$Path, [int]$MinAgeHours = 0)
    if (-not (Test-Path -LiteralPath $Path)) { return [double]0 }
    # dossier atteint par un lien (jonction posée dans un profil) : jamais vidé, sa cible peut être un dossier protégé
    if (Test-CleanLinkPath $Path) { Write-TaskLog "Dossier ignoré : $Path passe par une jonction ou un lien (jamais suivi par le nettoyage)." 'WARN'; return [double]0 }
    # espace libéré = tailles des fichiers supprimés, lues sur leur handle (avant : dossier mesuré avant puis après, soit
    # 3 parcours complets d'un Temp de 100 000 fichiers)
    try { $r = [_OlivM.SafeFs]::Empty($Path, $MinAgeHours) }
    catch { $x = $_.Exception; if ($x.InnerException) { $x = $x.InnerException }; Write-TaskLog "Dossier ignoré : $Path ($($x.Message))." 'WARN'; return [double]0 }
    $script:ClearRecent += [int]$r[3]
    # éléments dont le chemin réel sortait du dossier (jonction posée pendant le nettoyage) : jamais supprimés
    if ($r[2]) { Write-TaskLog ('{0} : {1} {2} (jonction ou lien posé pendant le nettoyage).' -f $Path, $r[2], (Get-Plural $r[2] 'élément ignoré' 'éléments ignorés')) 'WARN' }
    # éléments restants (fichiers ouverts par une application, droits) : nombre exact rendu par SafeFs.Remove (avant : 1er
    # niveau recompté, un dossier gardé avec 300 fichiers verrouillés comptait pour 1)
    $script:ClearLeft += [int]$r[1]
    [double]$r[4]
}
function Invoke-Native {
    param([string]$FilePath, [string[]]$ArgumentList, [switch]$Utf16, [switch]$Console)
    if ($Sync.Aborted) { return -1 }
    Write-TaskLog ('> {0} {1}' -f $FilePath, ($ArgumentList -join ' ')) 'CMD'
    $Sync.TaskPct = -1
    $hCon = [IntPtr]::Zero
    if ($Console) {
        try {
            $hCon = Open-ConOut
            if ($hCon -eq [IntPtr]::Zero -or $hCon -eq [IntPtr]::new(-1)) { throw 'console inaccessible' }
            if (-not (Get-ConInfo $hCon)) { [void][_OlivM.Con2]::CloseHandle($hCon); throw 'informations de console illisibles' }
        } catch {
            Write-TaskLog "Lecture de la console impossible ($($_.Exception.Message)) : sortie texte sans pourcentage." 'WARN'
            $hCon = [IntPtr]::Zero
        }
    }
    $useCon = $hCon -ne [IntPtr]::Zero
    $psi = [Diagnostics.ProcessStartInfo]::new($FilePath, ($ArgumentList -join ' '))
    $psi.UseShellExecute = $false
    if ($useCon) {
        try { [Console]::Clear() } catch {}
        [void][_OlivM.Con2]::CloseHandle($hCon)
        $psi.CreateNoWindow = $false
    } else {
        $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
        if ($Utf16) { $psi.StandardOutputEncoding = [Text.Encoding]::Unicode }
    }
    $p = [Diagnostics.Process]::Start($psi)
    $Sync.ChildPid = $p.Id
    $Sync.ChildName = [IO.Path]::GetFileNameWithoutExtension($FilePath).ToUpper()
    try {
        if ($useCon) {
            # lecture de l'écran de la console : lignes nouvelles vers le journal, pourcentage dans les 12 dernières lignes
            $logged = 0; $done = $false
            while (-not $done) {
                $done = $p.HasExited
                $h = Open-ConOut
                try {
                    $ci = Get-ConInfo $h
                    if ($ci) {
                        $top = [int]$ci.Y; $width = [int]$ci.Width
                        if ($top -lt $logged) { $logged = 0 }
                        $end = if ($done) { $top + 1 } else { $top }
                        while ($logged -lt $end) { Write-ConLine (Read-ConRow $h $logged $width); $logged++ }
                        for ($r = $top; $r -ge [math]::Max([double]0, $top - 12); $r--) {
                            if (Update-PctFromText (Read-ConRow $h $r $width)) { break }
                        }
                    }
                } finally { [void][_OlivM.Con2]::CloseHandle($h) }
                if (-not $done) { Start-Sleep -Milliseconds 250 }
            }
        } else {
            if ($Utf16) { while ($null -ne ($line = $p.StandardOutput.ReadLine())) { Write-ConLine ($line -replace "`0", '') } }
            else { Read-NativeLine $p.StandardOutput.BaseStream { param($l) Write-ConLine $l } }
        }
        $p.WaitForExit()
        $code = $p.ExitCode
    } finally { $Sync.ChildPid = $null; $Sync.ChildName = $null }
    if ($Sync.Aborted) { Write-TaskLog 'Interrompu par l''utilisateur.' 'WARN' }
    else {
        if ($code -eq 0 -and $Sync.TaskPct -ge 0) { $Sync.TaskPct = 100 }
        Write-TaskLog "Code retour : $code" $(if ($code -eq 0) { 'OK' } else { 'WARN' })
    }
    return $code
}
function Open-ConOut { [_OlivM.Con2]::CreateFileW('CONOUT$', [uint32]3221225472, [uint32]3, [IntPtr]::Zero, [uint32]3, [uint32]0, [IntPtr]::Zero) }
function Get-ConInfo([IntPtr]$Handle) {
    $b = [byte[]]::new(22)
    if (-not [_OlivM.Con2]::GetConsoleScreenBufferInfo($Handle, $b)) { return $null }
    @{ Width = [BitConverter]::ToInt16($b, 0); Height = [BitConverter]::ToInt16($b, 2); X = [BitConverter]::ToInt16($b, 4); Y = [BitConverter]::ToInt16($b, 6) }
}
function Read-ConRow([IntPtr]$Handle, [int]$Row, [int]$Width) {
    $buf = [char[]]::new($Width); $n = [uint32]0
    if ([_OlivM.Con2]::ReadConsoleOutputCharacterW($Handle, $buf, [uint32]$Width, [uint32]($Row -shl 16), [ref]$n)) { return ([string]::new($buf, 0, [int]$n)).TrimEnd() }
    $null
}
function Update-PctFromText([string]$Text) {
    $m = [regex]::Match("$Text", '(\d{1,3}(?:[.,]\d+)?)\s?%')
    if (-not $m.Success) { return $false }
    $v = [double]::Parse(($m.Groups[1].Value -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture)
    if ($v -ge 0 -and $v -le 100) { $Sync.TaskPct = $v }
    $true
}
# Sorties de commandes : chaque ligne décodée en UTF-8 si valide, sinon dans la page OEM de la console (850 en français),
# pour que les accents soient corrects dans le journal quel que soit l'outil (UTF-8 ou OEM)
$Utf8Strict = [Text.UTF8Encoding]::new($false, $true)
$OemEnc = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
$AnsiEnc = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)
function ConvertFrom-NativeOutput([byte[]]$B) {
    # UTF-8 valide d'abord ; sinon OEM (850) ou ANSI (1252) : celui qui donne le plus de caractères français (lettres
    # accentuées, espace insécable). Avant : ANSI choisi dès qu'aucun octet n'était dans 0x80-0x9F, alors qu'en OEM l'espace
    # insécable (0xFF, « ÿ ») et les majuscules accentuées (« PARAMÔTRES ») sont au-delà de 0xC0
    $t = try { $Utf8Strict.GetString($B) } catch {
        $o = $OemEnc.GetString($B); $a = $AnsiEnc.GetString($B)
        $score = { param($s) ([regex]::Matches($s, '[éèêëàâäùûüôöîïçÉÈÊËÀÂÙÛÔÎÏÇœŒ«»\u00A0\u202F\u2019]')).Count }
        $(if ((& $score $a) -gt (& $score $o)) { $a } else { $o })
    }
    $t.TrimEnd("`r").Replace("`0", '').Replace([string][char]0x200E, '').Replace([string][char]0x200F, '')
}
function Read-NativeLine($Stream, [scriptblock]$OnLine) {
    $buf = New-Object byte[] 8192; $pend = [Collections.Generic.List[byte]]::new()
    while (($n = $Stream.Read($buf, 0, $buf.Length)) -gt 0) {
        $start = 0
        while ($start -lt $n) {
            $i = [Array]::IndexOf($buf, [byte]10, $start, $n - $start)
            if ($i -lt 0) { $pend.AddRange([ArraySegment[byte]]::new($buf, $start, $n - $start)); break }
            $pend.AddRange([ArraySegment[byte]]::new($buf, $start, $i - $start)); & $OnLine (ConvertFrom-NativeOutput $pend.ToArray()); $pend.Clear()
            $start = $i + 1
        }
    }
    if ($pend.Count) { & $OnLine (ConvertFrom-NativeOutput $pend.ToArray()) }
}
function Invoke-Capture([string]$FilePath, [string]$Arguments) {
    $psi = [Diagnostics.ProcessStartInfo]::new($FilePath, $Arguments); $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
    $p = [Diagnostics.Process]::Start($psi); $out = [Collections.Generic.List[string]]::new()
    Read-NativeLine $p.StandardOutput.BaseStream { param($l) $out.Add($l) }
    $p.WaitForExit(); , $out.ToArray()
}
function Write-ConLine([string]$Line) {
    $t = "$Line".Trim()
    if (-not $t) { return }
    if ($t -match '^\[[=\s\d.,%]*\]$') { [void](Update-PctFromText $t); return }
    if ((Update-PctFromText $t) -and $t.Length -lt 70) { return }
    Write-TaskLog $t 'OUT'
}
function Start-CleanMgr {
    param([int]$Id, [string[]]$Include, [string[]]$Exclude)
    $root  = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    $value = 'StateFlags{0:D4}' -f $Id
    $base  = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($root)
    foreach ($n in $base.GetSubKeyNames()) {
        $on = if ($Include) { $Include -contains $n } else { -not ($Exclude -contains $n) }
        try {
            [Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$root\$n", $value, [int]$(if ($on) { 2 } else { 0 }), [Microsoft.Win32.RegistryValueKind]::DWord)
            if ($on) { Write-TaskLog "  + $n" }
        } catch { Write-TaskLog "  ! $n : $($_.Exception.Message)" 'WARN' }
    }
    $base.Close()
    Write-TaskLog "> cleanmgr.exe /sagerun:$Id" 'CMD'
    $p = Start-Process -FilePath "$env:windir\System32\cleanmgr.exe" -ArgumentList "/sagerun:$Id" -PassThru
    $Sync.ChildPid = $p.Id; $Sync.ChildName = 'CLEANMGR'; $Sync.TaskPct = -1
    $p.WaitForExit()
    $Sync.ChildPid = $null; $Sync.ChildName = $null
    # cleanmgr relance un processus enfant : attente des seuls processus apparus après le lancement (avant : tout cleanmgr,
    # y compris un Nettoyage de disque ouvert par l'utilisateur, bloquait la tâche sans fin), 2 h au plus, interruption possible
    $t0 = $p.StartTime; $lim = [DateTime]::Now.AddHours(2)
    while (-not $Sync.Aborted -and [DateTime]::Now -lt $lim -and @(Get-Process -Name cleanmgr -ErrorAction SilentlyContinue | Where-Object { try { $_.StartTime -ge $t0 } catch { $false } }).Count) { Start-Sleep -Seconds 2 }
    Write-TaskLog "cleanmgr terminé (code $($p.ExitCode))."
}
# Verdicts en une phrase, avec la suite à donner ; Short : même verdict dans la carte Réparation de Windows. Avant : code de
# retour de DISM et de SFC ignoré, « Terminé » dans tous les cas
# $State : état de l'image lu après l'analyse (Healthy, Repairable, NonRepairable ; vide si illisible)
function Get-DismVerdict([int64]$Code, [bool]$Fix, [string]$State) {
    if ($Code -lt 0) { $Code += 4294967296 }
    $hex = '0x{0:X8}' -f $Code
    if ($Code -notin 0, 3010) {
        if (-not $Fix) { return @{ Level = 'ERROR'; Short = 'analyse impossible'; Text = "Analyse de l'image Windows impossible (code $hex) : redémarrer le PC, puis relancer l'analyse." } }
        $why = $(if ($hex -in '0x800F081F', '0x800F0906', '0x800F0907') { "les fichiers sains n'ont pas pu être téléchargés. Vérifier la connexion Internet, puis réessayer" } elseif ($hex -eq '0x80070070') { 'espace disque insuffisant. Libérer de la place, puis réessayer' } else { 'redémarrer le PC, puis réessayer' })
        return @{ Level = 'ERROR'; Short = 'image non réparée'; Text = "Image Windows non réparée (code $hex) : $why." }
    }
    if ($Fix) { return @{ Level = 'OK'; Short = 'image réparée'; Text = "Image Windows saine ou réparée. Suite conseillée : Fichiers de Windows > Réparer$(if ($Code -eq 3010) { ', après un redémarrage du PC' })." } }
    switch ($State) {
        'Healthy' { return @{ Level = 'OK'; Short = 'image saine'; Text = 'Image Windows saine : rien à réparer.' } }
        'Repairable' { return @{ Level = 'WARN'; Short = 'image abîmée, à réparer'; Text = 'Image Windows abîmée mais réparable : lancer Image de Windows > Réparer.' } }
        'NonRepairable' { return @{ Level = 'ERROR'; Short = 'image non réparable'; Text = 'Image Windows trop abîmée pour être réparée : réinstaller Windows en gardant fichiers et logiciels.' } }
    }
    @{ Level = 'INFO'; Short = ''; Text = "Analyse de l'image Windows terminée, état non communiqué par Windows : résultat dans les lignes ci-dessus." }
}
# $Lines : lignes [SR] de CBS.log de cette exécution (toujours en anglais) ; $null si le journal est illisible. Fichier : dernier
# texte entre guillemets, sans son dossier (certaines lignes donnent d'abord le dossier : un seul fichier compté pour tous)
function Get-SfcVerdict([int64]$Code, [bool]$Fix, $Lines) {
    $file = { param($Re) @(@($Lines) | ForEach-Object { if ("$_" -match $Re) { $qt = [regex]::Matches("$_", '"([^"]+)"'); if ($qt.Count) { ($qt[$qt.Count - 1].Groups[1].Value -split '\\')[-1] } else { "$_" -replace '^.*?\[SR\]\s*', '' } } } | Select-Object -Unique) }
    $bad = @(& $file 'Cannot repair member file'); $fixed = @(@(& $file 'Repairing (corrupted )?file|Repaired file') | Where-Object { $bad -notcontains $_ })
    if ($bad.Count -and -not $Fix) { return @{ Level = 'WARN'; Short = 'fichiers abîmés, à réparer'; Text = '{0} : lancer Image de Windows et Fichiers de Windows > Réparer.' -f (Get-Plural $bad.Count '1 fichier système abîmé' "$($bad.Count) fichiers système abîmés") } }
    if ($bad.Count) { return @{ Level = 'ERROR'; Short = 'fichiers non réparés'; Text = '{0} : lancer Image de Windows > Réparer, puis de nouveau Fichiers de Windows > Réparer.' -f (Get-Plural $bad.Count '1 fichier système non réparé' "$($bad.Count) fichiers système non réparés") } }
    if ($Fix -and $fixed.Count) { return @{ Level = 'OK'; Short = 'fichiers réparés'; Text = '{0} : redémarrer le PC pour terminer.' -f (Get-Plural $fixed.Count '1 fichier système réparé' "$($fixed.Count) fichiers système réparés") } }
    # aucune ligne de contrôle : SFC n'a pas travaillé (réparation en attente d'un redémarrage, service arrêté)
    if ($Code -ne 0 -and -not @($Lines | Where-Object { $_ }).Count) { return @{ Level = 'ERROR'; Short = 'contrôle impossible'; Text = "Contrôle des fichiers système impossible (code $Code) : redémarrer le PC, puis réessayer." } }
    if ($Code -ne 0) { return @{ Level = 'WARN'; Short = 'résultat incertain'; Text = "SFC a signalé un problème (code $Code) sans nommer de fichier : lancer Image de Windows > Réparer, puis réessayer." } }
    if ($null -eq $Lines) { return @{ Level = 'INFO'; Short = ''; Text = 'Contrôle des fichiers système terminé : résultat dans les lignes ci-dessus.' } }
    @{ Level = 'OK'; Short = 'fichiers sains'; Text = 'Aucun fichier système abîmé.' }
}
function Write-RepairVerdict($V) {
    if ($Sync.Aborted) { return }
    Write-TaskLog $V.Text $V.Level
    if ($Sync.TaskRes) { $Sync.TaskRes.Verdict = $V.Short }
}
# lignes [SR] de CBS.log datées du lancement de SFC ou après (format « yyyy-MM-dd HH:mm:ss, ... » ; 5 s de marge) : avant,
# le détail mêlait les lignes de toutes les exécutions précédentes
function Select-SfcLine($Lines, [DateTime]$Since) {
    foreach ($l in @($Lines)) {
        $t = [DateTime]::MinValue
        if ("$l".Length -ge 19 -and [DateTime]::TryParseExact("$l".Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$t) -and $t -ge $Since.AddSeconds(-5)) { $l }
    }
}
function Invoke-SfcRun {
    param([string]$Switch)
    $t0 = [DateTime]::Now
    $rc = Invoke-Native "$env:windir\System32\sfc.exe" @($Switch) -Utf16 -Console
    $sr = $null
    try {
        $out = Join-Path (Split-Path $Sync.LogFile) ('{0}_{1:yyyyMMdd-HHmmss}_sfc-detail.txt' -f $env:COMPUTERNAME, (Get-Date))
        $sr = @(Select-SfcLine @(Select-String -LiteralPath "$env:windir\Logs\CBS\CBS.log" -Pattern '\[SR\]' -ErrorAction Stop | ForEach-Object { $_.Line }) $t0)
        $sr | Set-Content -LiteralPath $out -Encoding UTF8
        Write-TaskLog "Détail SFC ([SR] de CBS.log) : $out"
    } catch { Write-TaskLog "Extraction CBS.log impossible : $($_.Exception.Message)" 'WARN' }
    Write-RepairVerdict (Get-SfcVerdict $rc ($Switch -eq '/scannow') $sr)
}

function Invoke-Task_RestorePoint {
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = (Get-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
    try {
        Set-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord -ErrorAction Stop
        Checkpoint-Computer -Description ('Oliv_Maintenance {0:yyyy-MM-dd HH:mm}' -f (Get-Date)) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-TaskLog 'Point de restauration créé.' 'OK'
        try {
            $rp = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber)
            if ($rp.Count) { $Sync.RestoreLast = @{ Time = [Management.ManagementDateTimeConverter]::ToDateTime($rp[-1].CreationTime); Desc = "$($rp[-1].Description)" } }
        } catch { Write-Ignored 'Lecture des points de restauration' $_ }
    } catch {
        Write-TaskLog "Point de restauration impossible : $($_.Exception.Message) - protection système active sur $SysDrive ?" 'ERROR'
    } finally {
        if ($null -eq $old) { Remove-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
        else { Set-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -Value $old -Type DWord -ErrorAction SilentlyContinue }
    }
}
function Get-AtaAttribute([byte[]]$V) {
    $h = @{}
    for ($i = 2; $i + 12 -le 362 -and $i + 12 -le $V.Length; $i += 12) {
        $id = [int]$V[$i]; if ($id -eq 0) { continue }
        $raw = [uint64]0; for ($k = 5; $k -ge 0; $k--) { $raw = $raw * 256 + $V[$i + 5 + $k] }
        $h[$id] = @{ Value = [int]$V[$i + 3]; Worst = [int]$V[$i + 4]; Raw = $raw }
    }
    $h
}
function Invoke-Task_Smart {
    $dir = $Sync.DisksDir
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir ('{0}_SMART_{1:yyyyMMdd-HHmmss}.txt' -f $env:COMPUTERNAME, (Get-Date))
    $sb = [System.Text.StringBuilder]::new()
    $l = { param($k, $v) if ($null -ne $v -and "$v" -ne '') { [void]$sb.AppendLine(('  {0,-44}: {1}' -f $k, $v)) } }
    [void]$sb.AppendLine('RAPPORT D''ÉTAT DE SANTÉ DES DISQUES (SMART) - Oliv_Maintenance ' + $Sync.Version)
    [void]$sb.AppendLine(('Poste : {0}    Date : {1:dd/MM/yyyy HH:mm:ss}' -f $env:COMPUTERNAME, (Get-Date)))
    [void]$sb.AppendLine(('Système : {0}' -f (Get-CimInstance Win32_OperatingSystem).Caption))
    [void]$sb.AppendLine('')
    $ata = @{}; $predict = @{}
    $dd = @(Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue)
    $diskOf = { param($inst) foreach ($x in $dd) { if ($x.PNPDeviceID -and $inst -like ($x.PNPDeviceID + '*')) { return "$($x.Index)" } } }
    try {
        foreach ($x in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSStorageDriver_FailurePredictData -ErrorAction Stop)) {
            $n = & $diskOf $x.InstanceName
            if ($n) { $ata[$n] = Get-AtaAttribute ([byte[]]$x.VendorSpecific) }
        }
    } catch {}
    try {
        foreach ($x in @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop)) {
            $n = & $diskOf $x.InstanceName
            if ($n) { $predict[$n] = $x }
        }
    } catch {}

    $disks = @(Get-PhysicalDisk | Sort-Object { [int]$_.DeviceId })
    foreach ($d in $disks) {
        $num = "$($d.DeviceId)"
        $r = $null
        try { $r = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
        $nv = $null
        if ("$($d.BusType)" -eq 'NVMe') { try { $nv = [_OlivM.Nvme]::HealthLog([int]$num) } catch {} }
        $at = $ata[$num]
        $alerts = @()
        if ("$($d.HealthStatus)" -ne 'Healthy') { $alerts += "état de santé signalé par Windows : $($d.HealthStatus)" }
        if ("$($d.OperationalStatus)" -notmatch 'OK') { $alerts += "état opérationnel : $($d.OperationalStatus -join ', ')" }
        if ($predict[$num] -and $predict[$num].PredictFailure) { $alerts += "panne prévue par le firmware (SMART, code $($predict[$num].Reason))" }

        [void]$sb.AppendLine(('===== Disque {0} : {1} =====' -f $num, $d.FriendlyName))
        $body = $sb.Length
        & $l 'Numéro de série' "$($d.SerialNumber)".Trim().TrimEnd('.')
        & $l 'Micrologiciel (firmware)' $d.FirmwareVersion
        & $l 'Type / bus' ('{0} / {1}' -f $d.MediaType, $d.BusType)
        & $l 'Capacité' ('{0:N1} Go' -f ($d.Size / 1GB))
        & $l 'Santé (Windows)' $(switch ("$($d.HealthStatus)") { 'Healthy' { 'Sain' } 'Warning' { 'Avertissement' } 'Unhealthy' { 'Défaillant' } default { "$($d.HealthStatus)" } })
        & $l 'État opérationnel' ($d.OperationalStatus -join ', ')
        $src = @()
        if ($nv) {
            $src += 'journal SMART/Health NVMe'
            $u = { param($o) [BitConverter]::ToUInt64($nv, $o) }
            $cw = [int]$nv[0]
            $cwTxt = @(); $bits = @{ 0 = 'réserve sous le seuil'; 1 = 'température hors limites'; 2 = 'fiabilité dégradée'; 3 = 'support en lecture seule'; 4 = 'sauvegarde mémoire volatile en échec' }
            foreach ($b in 0..4) { if ($cw -band (1 -shl $b)) { $cwTxt += $bits[$b] } }
            $temp = [int]([BitConverter]::ToUInt16($nv, 1)) - 273
            $spare = [int]$nv[3]; $spareThr = [int]$nv[4]; $used = [int]$nv[5]
            $media = & $u 160
            & $l 'Avertissement critique (NVMe)' $(if ($cw) { $cwTxt -join ', ' } else { 'aucun' })
            if ($temp -gt -273) { & $l 'Température actuelle (°C)' $temp }
            if ($r -and $r.TemperatureMax) { & $l 'Température maximale (°C)' $r.TemperatureMax }
            & $l 'Usure (% de l''endurance prévue)' $used
            & $l 'Réserve disponible (%)' ('{0} (seuil d''alerte : {1})' -f $spare, $spareThr)
            & $l 'Heures de fonctionnement' ('{0:N0} h' -f (& $u 128))
            & $l 'Cycles d''alimentation' ('{0:N0}' -f (& $u 112))
            & $l 'Arrêts non sécurisés (coupures)' ('{0:N0}' -f (& $u 144))
            & $l 'Données lues' (Format-Size ((& $u 32) * 512000))
            & $l 'Données écrites' (Format-Size ((& $u 48) * 512000))
            & $l 'Erreurs média / intégrité des données' ('{0:N0}' -f $media)
            & $l 'Entrées du journal d''erreurs' ('{0:N0}' -f (& $u 176))
            & $l 'Temps au-dessus du seuil d''avertissement' ('{0:N0} min' -f [BitConverter]::ToUInt32($nv, 192))
            & $l 'Temps au-dessus du seuil critique' ('{0:N0} min' -f [BitConverter]::ToUInt32($nv, 196))
            if ($cw) { $alerts += "avertissement critique NVMe : $($cwTxt -join ', ')" }
            if ($media -gt 0) { $alerts += "erreurs média / intégrité : $media" }
            if ($spare -lt $spareThr) { $alerts += "réserve disponible sous le seuil : $spare %" }
            if ($used -ge 80) { $alerts += "usure élevée : $used %" }
            if ($temp -ge 70) { $alerts += "température élevée : $temp °C" }
        }
        elseif ($at -and $at.Count) {
            $src += 'attributs SMART ATA'
            $a = { param($id) if ($at.ContainsKey($id)) { $at[$id].Raw } }
            $t194 = & $a 194; if ($null -ne $t194) { & $l 'Température actuelle (°C)' ([int]($t194 -band 0xFF)) }
            if ($r -and $r.TemperatureMax) { & $l 'Température maximale (°C)' $r.TemperatureMax }
            # usure d'un SSD SATA : même seuil que NVMe (avant : affichée sans alerte, verdict OK pour un SSD en fin de vie)
            if ($r -and $null -ne $r.Wear) { & $l 'Usure (%)' $r.Wear; if ($r.Wear -ge 80) { $alerts += "usure élevée : $($r.Wear) %" } }
            $h9 = & $a 9; if ($null -ne $h9) { & $l 'Heures de fonctionnement' ('{0:N0} h' -f (Get-SmartLow $h9)) }
            foreach ($p in @(@(12, 'Cycles d''alimentation'), @(5, 'Secteurs réalloués (05)'), @(197, 'Secteurs en attente de réallocation (C5)'),
                             @(198, 'Secteurs non corrigeables (C6)'), @(187, 'Erreurs non corrigées signalées (BB)'), @(199, 'Erreurs CRC interface (C7)'),
                             @(192, 'Arrêts non sécurisés (C0)'))) {
                $v = & $a $p[0]; if ($null -ne $v) { & $l $p[1] ('{0:N0}' -f (Get-SmartLow $v)) }
            }
            foreach ($id in 5, 197, 198, 187) {
                $v = Get-SmartLow (& $a $id)
                if ($v -gt 0) { $alerts += ('attribut SMART {0:X2} = {1}' -f $id, $v) }
            }
            $t = & $a 194; if ($null -ne $t -and ($t -band 0xFF) -ge 60) { $alerts += "température élevée : $($t -band 0xFF) °C" }
        }
        if ($r) {
            $src += 'compteurs de fiabilité Windows'
            if (-not $nv -and -not ($at -and $at.Count)) {
                & $l 'Température actuelle (°C)' $r.Temperature
                & $l 'Température maximale (°C)' $r.TemperatureMax
                & $l 'Usure (%)' $r.Wear
                if ($r.PowerOnHours) { & $l 'Heures de fonctionnement' ('{0:N0} h' -f $r.PowerOnHours) }
                & $l 'Cycles démarrage / arrêt' $r.StartStopCycleCount
                if ($r.Temperature -ge 70) { $alerts += "température élevée : $($r.Temperature) °C" }
                if ($r.Wear -ge 80) { $alerts += "usure élevée : $($r.Wear) %" }
            }
            & $l 'Erreurs de lecture non corrigées' $r.ReadErrorsUncorrected
            & $l 'Erreurs d''écriture non corrigées' $r.WriteErrorsUncorrected
            & $l 'Latence de lecture max (ms)' $r.ReadLatencyMax
            & $l 'Latence d''écriture max (ms)' $r.WriteLatencyMax
            & $l 'Latence de vidage max (ms)' $r.FlushLatencyMax
            if ($r.ReadErrorsUncorrected -gt 0) { $alerts += "erreurs de lecture non corrigées : $($r.ReadErrorsUncorrected)" }
            if ($r.WriteErrorsUncorrected -gt 0) { $alerts += "erreurs d'écriture non corrigées : $($r.WriteErrorsUncorrected)" }
        }
        if ($predict.ContainsKey($num)) { & $l 'Prédiction de panne (firmware)' $(if ($predict[$num].PredictFailure) { 'PANNE PRÉVUE' } else { 'aucune' }) }
        if (-not $src) { [void]$sb.AppendLine('  Aucune donnée SMART exposée par le contrôleur (RAID, USB, disque virtuel...).') }
        $verdict = if ($alerts) { 'ATTENTION' } else { 'OK' }
        [void]$sb.Insert($body, ('  VERDICT : {0}{1}' -f $verdict, [Environment]::NewLine))
        & $l 'Sources' ($src -join ', ')
        [void]$sb.AppendLine(('  Alertes : {0}' -f $(if ($alerts) { $alerts -join ' ; ' } else { 'aucune' })))
        [void]$sb.AppendLine('')
        Write-TaskLog ('{0} : {1}{2}' -f $d.FriendlyName, $verdict, $(if ($alerts) { ' - ' + ($alerts -join ' ; ') } else { '' })) $(if ($alerts) { 'WARN' } else { 'OK' })
    }
    Set-Content -LiteralPath $file -Value $sb.ToString() -Encoding UTF8
    $Sync.SmartReport = $file
    Write-TaskLog "Rapport SMART : $file" 'OK'
}
function Invoke-Task_Battery {
    $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    if ($bat.Count -eq 0) {
        Write-TaskLog 'Aucune batterie détectée sur ce poste : rapport non généré.' 'WARN'
        return
    }
    $dir = $Sync.DisksDir
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir ('{0}_batterie_{1:yyyyMMdd-HHmmss}.html' -f $env:COMPUTERNAME, (Get-Date))
    [void](Invoke-Native "$env:windir\System32\powercfg.exe" @('/batteryreport', '/output', "`"$file`""))
    try {
        $des  = [double](@(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryStaticData -ErrorAction Stop)[0].DesignedCapacity)
        $full = [double](@(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryFullChargedCapacity -ErrorAction Stop)[0].FullChargedCapacity)
        if ($des -gt 0) {
            $pct = 100 * $full / $des
            Write-TaskLog ('Capacité de pleine charge : {0:N0} mWh sur {1:N0} mWh d''origine ({2:N1} %)' -f $full, $des, $pct) $(if ($pct -lt 60) { 'WARN' } else { 'OK' })
        }
    } catch { Write-Ignored 'Capacité de la batterie' $_ }
    if (Test-Path -LiteralPath $file) {
        $Sync.BatteryReport = $file
        Write-TaskLog "Rapport de batterie : $file" 'OK'
    } else { Write-TaskLog 'Le rapport de batterie n''a pas été créé.' 'WARN' }
}
function Invoke-Task_DismScan {
    $rc = Invoke-Native "$env:windir\System32\dism.exe" @('/Online', '/Cleanup-Image', '/ScanHealth') -Console
    # état noté par l'analyse, lu sans dépendre de la langue de DISM (code 0 que l'image soit saine ou abîmée)
    $st = ''; if ($rc -eq 0 -and -not $Sync.Aborted) { try { $st = "$((Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState)" } catch { Write-Ignored 'État de l''image Windows' $_ } }
    Write-RepairVerdict (Get-DismVerdict $rc $false $st)
}
function Invoke-Task_DismRestore { Write-RepairVerdict (Get-DismVerdict (Invoke-Native "$env:windir\System32\dism.exe" @('/Online', '/Cleanup-Image', '/RestoreHealth') -Console) $true '') }
'@
