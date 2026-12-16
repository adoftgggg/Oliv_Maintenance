<#
.SYNOPSIS
    Essais sur un poste jetable (Windows Sandbox, compte administrateur) : comportements de Windows dont dépendent les
    corrections (I-02, N2) et fonctions destructives exécutées pour de vrai sur des cibles piégées.

.DESCRIPTION
    À lancer par tools\Start-SandboxRun.ps1 (jamais sur un poste réel : comptes, certificats, fichiers et services de test
    créés puis détruits). Les fonctions de l'application sont chargées depuis src\ comme dans tests\Run-Tests.ps1.
    Résultat : une ligne par essai « OK / KO  nom : détail », et un résumé.
#>
param([string]$Only = '')
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrateur requis (Sandbox).' }
if ($env:USERNAME -ne 'WDAGUtilityAccount' -and -not $env:OLIVM_TEST_JETABLE) { throw 'Poste jetable requis (Windows Sandbox) : essais destructifs.' }

$code = (@(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1' | Sort-Object Name | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) }) -join "`n")
$asts = [Collections.Generic.List[object]]::new()
$main = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null); $asts.Add($main)
foreach ($h in $main.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -eq 'SingleQuotedHereString' }, $true)) {
    if (-not $h.Value.TrimStart().StartsWith('<')) { $asts.Add([System.Management.Automation.Language.Parser]::ParseInput($h.Value, [ref]$null, [ref]$null)) }
}
function Import-SrcFunction([string[]]$Name) {
    foreach ($n in $Name) {
        $f = $null
        foreach ($a in $asts) { $f = $a.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true); if ($f) { break } }
        if (-not $f) { throw "Fonction introuvable dans src : $n" }
        . ([scriptblock]::Create($f.Extent.Text))
        Set-Item -Path "function:global:$n" -Value (Get-Item "function:$n").ScriptBlock
    }
}
$dll = Join-Path $root 'dist\obj\olivm_natif.dll'
if (Test-Path -LiteralPath $dll) { [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($dll)) }

$script:Res = [Collections.Generic.List[string]]::new()
function Write-Result([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $l = '{0}  {1}{2}' -f $(if ($Ok) { 'OK' } else { 'KO' }), $Name, $(if ($Detail) { " : $Detail" } else { '' })
    $script:Res.Add($l); Write-Output $l
    # résultat écrit aussitôt (sortie console mise en tampon : un essai bloqué ne perd plus les précédents)
    if (Test-Path 'C:\sbx\out') { try { [IO.File]::AppendAllText('C:\sbx\out\resultats.txt', $l + [Environment]::NewLine) } catch { $null = $_ } }
}
function Test-Group([string]$Key) { -not $Only -or ($Only -split ',') -contains $Key }

# compte standard de test (« attaquant ») : processus lancé sous ce compte, sans droits administrateur
$Pw = 'Olivm-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '!aA1'
$Cred = $null
function Initialize-TestUser {
    if ($script:Cred) { return }
    $sec = [Security.SecureString]::new(); foreach ($ch in $Pw.ToCharArray()) { $sec.AppendChar($ch) }; $sec.MakeReadOnly()
    if (-not (Get-LocalUser -Name 'olivmtest' -ErrorAction SilentlyContinue)) { New-LocalUser -Name 'olivmtest' -Password $sec -AccountNeverExpires | Out-Null; try { Add-LocalGroupMember -SID 'S-1-5-32-545' -Member 'olivmtest' -ErrorAction Stop } catch { $null = $_ } }
    $script:Cred = [pscredential]::new("$env:COMPUTERNAME\olivmtest", $sec)
}
# script exécuté sous le compte standard ; renvoie sa sortie
function Invoke-AsUser([string]$Script, [int]$WaitS = 30, [switch]$NoWait) {
    Initialize-TestUser
    $f = Join-Path $env:PUBLIC ('olivm-' + [guid]::NewGuid().ToString('N') + '.ps1'); $o = $f + '.out'
    [IO.File]::WriteAllText($f, $Script, [Text.UTF8Encoding]::new($true))
    $p = Start-Process powershell.exe -Credential $Cred -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& '$f' *> '$o'" -WorkingDirectory $env:PUBLIC -WindowStyle Hidden -PassThru
    if ($NoWait) { return $p }
    [void]$p.WaitForExit($WaitS * 1000)
    if (Test-Path $o) { Get-Content $o -Raw } else { '' }
}

# ============ I-02 : handle ouvert avant la mise en conformité du dossier de l'application ============
if (Test-Group 'I02') {
    $r = Join-Path $env:ProgramData 'OlivmI02'
    if (Test-Path $r) { cmd /c rmdir /s /q $r }
    # dossier préparé par le compte standard (création libre dans ProgramData), sous-dossier gardé ouvert avec WRITE_DAC
    $sig = Join-Path $env:PUBLIC 'i02.sig'; Remove-Item $sig -ErrorAction SilentlyContinue
    $atk = Invoke-AsUser -NoWait @"
`$ErrorActionPreference = 'Stop'
`$r = '$r'
New-Item -ItemType Directory -Path "`$r\Maintenance\_etat" -Force | Out-Null
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
public static class H {
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern SafeFileHandle CreateFileW(string n, uint a, uint s, IntPtr sa, uint c, uint f, IntPtr t);
}
'@
# WRITE_DAC | READ_CONTROL | SYNCHRONIZE, sans accès aux données : invisible pour les modes de partage
`$h = [H]::CreateFileW("`$r\Maintenance\_etat", 0x00040000 -bor 0x00020000 -bor 0x00100000, 7, [IntPtr]::Zero, 3, 0x02000000, [IntPtr]::Zero)
"handle valide : `$(-not `$h.IsInvalid)" | Out-File '$sig'
# attente de la mise en conformité (fichier signal), puis droits du sous-dossier réécrits par le handle gardé
while (-not (Test-Path '$sig.fix')) { Start-Sleep -Milliseconds 200 }
`$sd = [Security.AccessControl.DirectorySecurity]::new()
`$sd.SetAccessRuleProtection(`$true, `$false)
`$me = [Security.Principal.WindowsIdentity]::GetCurrent().User
`$sd.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(`$me, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
`$b = `$sd.GetSecurityDescriptorBinaryForm()
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
public static class S { [DllImport("advapi32.dll", SetLastError=true)] public static extern bool SetKernelObjectSecurity(SafeFileHandle h, uint info, byte[] sd); }
'@
`$ok = [S]::SetKernelObjectSecurity(`$h, 4, `$b)
"droits réécrits après mise en conformité : `$ok (erreur `$([Runtime.InteropServices.Marshal]::GetLastWin32Error()))" | Out-File -Append '$sig'
try { New-Item -ItemType Junction -Path "`$r\Maintenance\_etat\piege" -Target 'C:\Windows\System32\drivers\etc' | Out-Null; 'jonction créée : True' | Out-File -Append '$sig' } catch { "jonction créée : False (`$(`$_.Exception.Message))" | Out-File -Append '$sig' }
'done' | Out-File '$sig.done'
Start-Sleep -Seconds 60
"@
    $lim = (Get-Date).AddSeconds(60); while (-not (Test-Path $sig) -and (Get-Date) -lt $lim) { Start-Sleep -Milliseconds 200 }
    Write-Result 'I-02 essai : handle WRITE_DAC du compte standard ouvert' ((Get-Content $sig -Raw) -match 'True') (Get-Content $sig -Raw).Trim()
    # renommage de la racine pendant que le compte standard garde un handle sur un sous-dossier
    $ren = $r + '.essai'
    try { [IO.Directory]::Move($r, $ren); [IO.Directory]::Move($ren, $r); $renOk = $true; $renErr = '' } catch { $renOk = $false; $renErr = $_.Exception.InnerException.Message }
    Write-Result 'I-02 essai : renommage de la racine refusé tant qu''un handle est ouvert dessous' (-not $renOk) $(if ($renOk) { 'renommage accepté' } else { $renErr })
    # mise en conformité (code natif de l'application), puis le compte standard réutilise son handle
    $bad = [_OlivM.AppDir]::Fix($r)
    'go' | Out-File "$sig.fix"
    $lim = (Get-Date).AddSeconds(30); while (-not (Test-Path "$sig.done") -and (Get-Date) -lt $lim) { Start-Sleep -Milliseconds 200 }
    $txt = (Get-Content $sig -Raw).Trim()
    Write-Result 'I-02 essai : droits réécrits par le handle gardé après Fix (faille résiduelle)' ($txt -match 'réécrits après mise en conformité : True') $txt
    $acl = Get-Acl "$r\Maintenance\_etat"
    Write-Result 'I-02 essai : sous-dossier redevenu modifiable par le compte standard' ($acl.Owner -ne 'BUILTIN\Administrators' -or ($acl.Access | Where-Object { "$($_.IdentityReference)" -like '*olivmtest*' })) ("propriétaire $($acl.Owner)")
    # contrôle profond (correction I-02) : sous-dossier non conforme détecté sans renommer la racine
    $deep = [_OlivM.AppDir]::Check($r, 20000)
    Write-Result 'I-02 correction : arborescence non conforme détectée au lancement suivant' ([bool]$deep) "$deep"
    # nouvelle mise en conformité pendant que le handle est encore ouvert : écart corrigé, puis signalé de nouveau s'il est
    # réécrit (l'application passe alors en « non sûr »)
    $bad2 = [_OlivM.AppDir]::Fix($r); $deep2 = [_OlivM.AppDir]::Check($r, 20000)
    Write-Result 'I-02 correction : Fix refait, arborescence conforme' (-not $deep2) "non traités $bad2 ; $deep2"
    Write-Result 'I-02 correction : jonction retirée par Fix, cible intacte' ((-not (Test-Path "$r\Maintenance\_etat\piege")) -and (Test-Path "$env:windir\System32\drivers\etc\hosts")) ''
    Write-Result 'I-02 essai : Fix mesuré (100 dossiers, 1000 fichiers)' $true $(
        $big = Join-Path $env:ProgramData 'OlivmI02big'; foreach ($k in 1..100) { $dd = "$big\d$k"; [void][IO.Directory]::CreateDirectory($dd); foreach ($j in 1..10) { [IO.File]::WriteAllText("$dd\f$j.txt", 'x') } }
        $t1 = [Diagnostics.Stopwatch]::StartNew(); [void][_OlivM.AppDir]::Fix($big); $t1.Stop()
        $t2 = [Diagnostics.Stopwatch]::StartNew(); $ck = [_OlivM.AppDir]::Check($big, 20000); $t2.Stop()
        cmd /c rmdir /s /q $big
        'Fix {0} ms, Check {1} ms, écart : {2}' -f $t1.ElapsedMilliseconds, $t2.ElapsedMilliseconds, $(if ($ck) { $ck } else { 'aucun' }))
    try { $atk.Kill() } catch { $null = $_ }
    Start-Sleep -Seconds 1
    cmd /c rmdir /s /q $r 2>$null
}

# ============ N2 : signature Authenticode d'un exe renommé (.part / .new) et racine non approuvée ============
if (Test-Group 'N2') {
    Import-SrcFunction Test-UpdSigner
    $d = Join-Path $env:TEMP ('olivm-n2-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $d | Out-Null
    $exe = Get-ChildItem (Join-Path $root 'exe') -Filter '*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { $exe = Get-Item "$env:windir\System32\where.exe" }
    $c1 = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Oliv test N2' -CertStoreLocation Cert:\CurrentUser\My -KeyAlgorithm RSA -KeyLength 2048
    $c2 = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=Autre editeur' -CertStoreLocation Cert:\CurrentUser\My -KeyAlgorithm RSA -KeyLength 2048
    try {
        $a = Join-Path $d 'a.exe'; Copy-Item $exe.FullName $a
        $u0 = Join-Path $d 'nonsigne.exe.part'; Copy-Item $exe.FullName $u0
        [void](Set-AuthenticodeSignature -FilePath $a -Certificate $c1 -HashAlgorithm SHA256)
        $b = Join-Path $d 'b.exe'; Copy-Item $exe.FullName $b; [void](Set-AuthenticodeSignature -FilePath $b -Certificate $c2 -HashAlgorithm SHA256)
        $part = Join-Path $d 'Oliv_Maintenance.exe.new.part'; Copy-Item $a $part
        $s = Get-AuthenticodeSignature -LiteralPath $part
        Write-Result 'N2 : signature lue sur un fichier .part' ($s.SignerCertificate -and $s.SignerCertificate.Thumbprint -eq $c1.Thumbprint) ("état $($s.Status) ; $($s.StatusMessage)")
        Write-Result 'N2 : racine non approuvée = accepté si éditeur attendu' ($null -eq (Test-UpdSigner "$($s.Status)" $s.SignerCertificate.Thumbprint @($c1.Thumbprint))) "état $($s.Status)"
        $s2 = Get-AuthenticodeSignature -LiteralPath $b
        Write-Result 'N2 : autre éditeur refusé' ($null -ne (Test-UpdSigner "$($s2.Status)" $s2.SignerCertificate.Thumbprint @($c1.Thumbprint))) (Test-UpdSigner "$($s2.Status)" $s2.SignerCertificate.Thumbprint @($c1.Thumbprint))
        $s3 = Get-AuthenticodeSignature -LiteralPath $u0
        Write-Result 'N2 : non signé refusé si éditeur attendu' ($null -ne (Test-UpdSigner "$($s3.Status)" '' @($c1.Thumbprint))) "état $($s3.Status)"
        # fichier signé puis modifié (1 octet en fin de fichier, hors signature : contrôlé ? ; puis dans le code)
        $m = Join-Path $d 'modifie.exe.part'; $bytes = [IO.File]::ReadAllBytes($a); $bytes[1024] = $bytes[1024] -bxor 0xFF; [IO.File]::WriteAllBytes($m, $bytes)
        $s4 = Get-AuthenticodeSignature -LiteralPath $m
        Write-Result 'N2 : fichier signé puis modifié refusé' ($null -ne (Test-UpdSigner "$($s4.Status)" "$(if ($s4.SignerCertificate) { $s4.SignerCertificate.Thumbprint })" @($c1.Thumbprint))) "état $($s4.Status)"
    } finally {
        foreach ($c in $c1, $c2) { Remove-Item "Cert:\CurrentUser\My\$($c.Thumbprint)" -ErrorAction SilentlyContinue }
        Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ============ I-12 : collecte TCP du moniteur, activée puis coupée seulement sur ses connexions ============
if (Test-Group 'I12') {
    $l = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port
    $c1 = [Net.Sockets.TcpClient]::new('127.0.0.1', $port); $s1 = $l.AcceptTcpClient()
    $c2 = [Net.Sockets.TcpClient]::new('127.0.0.1', $port); $s2 = $l.AcceptTcpClient()
    try {
        $t = [type]'_OlivM.NetMon'; $bf = [Reflection.BindingFlags]'NonPublic,Static'
        $isOn = $t.GetMethod('IsCollecting', $bf); $set = $t.GetMethod('SetPerTcpConnectionEStats', $bf)
        # MIB_TCPROW d'une connexion locale (état, adresse locale, port local, adresse distante, port distant ; ports en ordre réseau)
        $row = { param($cl) $b = [byte[]]::new(20); [BitConverter]::GetBytes(5).CopyTo($b, 0); [byte[]](127, 0, 0, 1) | ForEach-Object -Begin { $i = 4 } -Process { $b[$i++] = $_ }
            $lp = $cl.Client.LocalEndPoint.Port; $rp = $cl.Client.RemoteEndPoint.Port
            $b[8] = [byte]($lp -shr 8); $b[9] = [byte]($lp -band 255); [byte[]](127, 0, 0, 1) | ForEach-Object -Begin { $i = 12 } -Process { $b[$i++] = $_ }; $b[16] = [byte]($rp -shr 8); $b[17] = [byte]($rp -band 255); , $b }
        $r1 = & $row $c1; $r2 = & $row $c2
        # connexion 2 : collecte activée « par un autre outil » avant le moniteur
        [void]$set.Invoke($null, @($r2, 1, [byte[]](1), 0, 1, 0))
        # connexion 1 : collecte forcée à l'arrêt avant le moniteur (Windows peut l'avoir activée lui-même : constaté)
        [void]$set.Invoke($null, @($r1, 1, [byte[]](0), 0, 1, 0))
        [_OlivM.NetMon]::Reset(); [void][_OlivM.NetMon]::RateByPid(); [void][_OlivM.NetMon]::RateByPid()
        Write-Result 'I-12 : collecte activée par le moniteur' ([bool]$isOn.Invoke($null, @(2, $r1))) ''
        [_OlivM.NetMon]::Reset()
        Write-Result 'I-12 : collecte du moniteur coupée par Reset' (-not [bool]$isOn.Invoke($null, @(2, $r1))) ''
        Write-Result 'I-12 : collecte d''un autre outil gardée' ([bool]$isOn.Invoke($null, @(2, $r2))) ''
        # diagnostic : clés mémorisées par le moniteur, désactivation directe et relecture
        $en = $t.GetField('enabled', $bf).GetValue($null)
        [void][_OlivM.NetMon]::RateByPid(); [void][_OlivM.NetMon]::RateByPid()
        $k1 = '2:' + [Convert]::ToBase64String($r1)
        $keys = @($en | ForEach-Object { $_ })
        Write-Result 'I-12 diag : connexion connue du moniteur' ($keys -contains $k1) ('{0} clés ; cherchée {1} ; état {2}' -f $keys.Count, $k1, [bool]$isOn.Invoke($null, @(2, $r1)))
        $rc0 = $set.Invoke($null, @($r1, 1, [byte[]](0), 0, 1, 0))
        Write-Result 'I-12 diag : désactivation directe' (-not [bool]$isOn.Invoke($null, @(2, $r1))) ('code {0}' -f $rc0)
    } catch { Write-Result 'I-12 : essai' $false $_.Exception.Message } finally { foreach ($x in $c1, $c2, $s1, $s2) { try { $x.Close() } catch { $null = $_ } }; $l.Stop() }
}

# ============ Application réelle : lancement par l'exe, dossier conforme au contrôle profond (aucun faux écart) ============
if (Test-Group 'App') {
    $exe = Get-ChildItem (Join-Path $root 'exe') -Filter 'Oliv_Maintenance_*.exe' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if ($exe) {
        $base = Join-Path $env:ProgramData 'Oliv_Maintenance'
        Start-Process $exe.FullName
        $lim = (Get-Date).AddSeconds(90); $app = $null
        while (-not $app -and (Get-Date) -lt $lim) { Start-Sleep -Seconds 2; $app = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { "$($_.CommandLine)" -match '_OLIVM_SCRIPT_SHA256|_OLIVM_SELF' } | Select-Object -First 1 }
        Write-Result 'I-02 lanceur : application lancée (empreinte du script vérifiée)' ([bool]$app) $(if ($app) { "PID $($app.ProcessId)" } else { 'aucun processus en 90 s' })
        Start-Sleep -Seconds 25
        $alive = [bool](Get-Process -Id $app.ProcessId -ErrorAction SilentlyContinue)
        Write-Result 'I-02 lanceur : application toujours ouverte après 25 s' $alive ''
        $ck = [_OlivM.AppDir]::Check($base, 20000)
        Write-Result 'I-02 : dossier de l''application conforme au contrôle profond (aucun faux écart)' (-not $ck) "$ck"
        $log = Get-ChildItem (Join-Path $base 'Maintenance') -Recurse -Filter '*.log' -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_.FullName -Raw -ErrorAction SilentlyContinue }
        Write-Result 'I-02 : aucun avertissement de droits au Journal' (-not ("$log" -match 'non conformes')) ''
        if ($app) { try { Stop-Process -Id $app.ProcessId -Force } catch { $null = $_ } }
        Start-Sleep -Seconds 2
    } else { Write-Result 'App : exe absent de C:\sbx\in\exe' $false '' }
}

# ============ Partie A, groupe 2 : mise à niveau depuis 1.20.16 (paramètres et historique gardés), ancien exe relancé ============
if (Test-Group 'A2') {
    $exes = @(Get-ChildItem (Join-Path $root 'exe') -Filter 'Oliv_Maintenance_*.exe' | Sort-Object { [version]($_.BaseName -replace '^Oliv_Maintenance_', '') })
    if ($exes.Count -ge 2) {
        $old = $exes[0]; $new = $exes[-1]
        $base = Join-Path $env:ProgramData 'Oliv_Maintenance'; $stable = Join-Path $base 'Oliv_Maintenance.exe'
        function Get-AppProc { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { "$($_.CommandLine)" -match '_OLIVM_SELF' }) }
        function Start-AppWait([string]$Exe) {
            Start-Process $Exe; $lim = (Get-Date).AddSeconds(120)
            while ((Get-Date) -lt $lim) { Start-Sleep -Seconds 2; if (Test-Path (Join-Path $base 'Maintenance\_etat\version.txt')) { if (@(Get-AppProc).Count) { break } } }
            Start-Sleep -Seconds 20
        }
        function Stop-AppAll { foreach ($p in Get-AppProc) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }; Start-Sleep -Seconds 2 }
        Stop-AppAll
        Start-AppWait $old.FullName
        # réglages et historique de l'utilisateur simulés : zoom, entrée d'historique de session, sauvegarde hosts
        $etat = Join-Path $base 'Maintenance\_etat'
        [IO.File]::WriteAllText((Join-Path $etat 'zoom.txt'), '1.2')
        [void][IO.Directory]::CreateDirectory((Join-Path $etat 'hosts-sauvegardes')); [IO.File]::WriteAllText((Join-Path $etat 'hosts-sauvegardes\hosts_20261101-100000-000.txt'), '# test')
        Stop-AppAll
        $before = @(Get-ChildItem (Join-Path $base 'Maintenance') -Recurse -File | Where-Object { $_.FullName -notmatch '\\(Journal|Erreurs)\\|perf\.tsv$|\.tmp$|\.bak$' } | ForEach-Object { $_.FullName.Substring($base.Length) })
        Start-AppWait $new.FullName
        $after = @(Get-ChildItem (Join-Path $base 'Maintenance') -Recurse -File | ForEach-Object { $_.FullName.Substring($base.Length) })
        $lost = @($before | Where-Object { $after -notcontains $_ })
        Write-Result 'A2 : mise à niveau 1.20.16 -> actuelle, fichiers de paramètres et d''historique gardés' (-not $lost.Count) ('{0} fichiers avant, perdus : {1}' -f $before.Count, ($lost -join ', '))
        Write-Result 'A2 : zoom gardé' ((Get-Content (Join-Path $etat 'zoom.txt') -Raw).Trim() -eq '1.2') ''
        $vNew = [Diagnostics.FileVersionInfo]::GetVersionInfo($stable).FileVersion
        Write-Result 'A2 : exe stable mis à jour par la nouvelle version' ($vNew -eq [Diagnostics.FileVersionInfo]::GetVersionInfo($new.FullName).FileVersion) "version $vNew"
        # ancien exe relancé (resté dans Téléchargements) : exe stable jamais rétrogradé
        Start-AppWait $old.FullName
        $vAfter = [Diagnostics.FileVersionInfo]::GetVersionInfo($stable).FileVersion
        Write-Result 'A2 : ancien exe relancé, exe stable non rétrogradé' ($vAfter -eq $vNew) "version $vAfter"
        Stop-AppAll
        Remove-Item (Join-Path $etat 'zoom.txt') -ErrorAction SilentlyContinue
    } else { Write-Result 'A2 : deux exe nécessaires (ancien et actuel)' $false '' }
}

# ============ C-05 / C-07 : taille et position réelles des menus selon le zoom (UI Automation) ============
if (Test-Group 'Ui') {
    $exe = Get-ChildItem (Join-Path $root 'exe') -Filter 'Oliv_Maintenance_*.exe' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    $uo = Join-Path $env:TEMP 'olivm-ui.txt'
    $up = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Test-SandboxUi.ps1'), '-Exe', $exe.FullName -RedirectStandardOutput $uo -WindowStyle Hidden -PassThru
    if (-not $up.WaitForExit(300000)) { try { $up.Kill() } catch { $null = $_ }; Write-Result 'Ui : mesure interrompue après 5 min' $false '' }
    $out = @(Get-Content $uo -ErrorAction SilentlyContinue)
    foreach ($l in $out) { Write-Output "  $l" }
    $ratio = @($out | Where-Object { "$_" -match 'ligne de menu ([\d,.]+)' } | ForEach-Object { [double]($Matches[1] -replace ',', '.') })
    Write-Result 'C-07 : zoom de 150 % appliqué aux menus' ($ratio.Count -and $ratio[0] -gt 1.4) "rapport $ratio"
}

if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Test-SandboxDestructif.ps1')) { . (Join-Path $PSScriptRoot 'Test-SandboxDestructif.ps1') }

try { Remove-LocalUser -Name 'olivmtest' -ErrorAction SilentlyContinue } catch { $null = $_ }
$ko = @($script:Res | Where-Object { $_ -like 'KO*' }).Count
Write-Output ('{0} essais, {1} KO' -f $script:Res.Count, $ko)
