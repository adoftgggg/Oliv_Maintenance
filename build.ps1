<#
.SYNOPSIS
    Assemble les sources de Oliv_Maintenance en un seul fichier livrable dist\Oliv_Maintenance.cmd et le contrôle.

.DESCRIPTION
    1. Concatène src\*.ps1 dans l'ordre alphabétique (préfixe numérique = ordre de chargement).
    2. Inscrit la version (fichier VERSION ou -Version) et la date de compilation (heure de Paris).
       Compile native\*.cs en une DLL, écrite par le lanceur à côté du script et chargée depuis ce fichier (01-natif.ps1).
    3. Contrôles bloquants : version et date bien inscrites, syntaxe PowerShell du script principal et de chaque script
       embarqué (here-strings), fonctions définies deux fois dans un même script, XAML bien formé, caractères interdits
       (BMP > U+07FF, U+2010-U+201F), absence de BOM, mentions interdites dans tous les fichiers texte du projet,
       [math]::Min / Max avec un entier littéral en premier argument ; lancer.ps1 : syntaxe, BOM et caractères ;
       tools\*.ps1 : syntaxe. Analyse statique PSScriptAnalyzer (tools\PSScriptAnalyzerSettings.psd1) des sources, des
       scripts embarqués, de lancer.ps1 et de tools\*.ps1 si le module est installé.
    4. Exécute les tests unitaires (tests\Run-Tests.ps1).
    5. Compile le lanceur dist\Oliv_Maintenance_<version>.exe (launcher\Lanceur.cs et native\Droits.cs, script et DLL embarqués tels quels, manifeste
       requireAdministrator, icône, version). Windows PowerShell 5.1 uniquement : sous PowerShell 7, seule la syntaxe
       est contrôlée si le compilateur Mono (mcs) est présent.
    6. Écrit dist\Oliv_Maintenance.cmd en UTF-8 sans BOM, fins de ligne CRLF.

.PARAMETER SkipTests
    N'exécute pas tests\Run-Tests.ps1 avant l'écriture du livrable (déconseillé).

.PARAMETER SkipLint
    N'exécute pas l'analyse statique PSScriptAnalyzer (tools\PSScriptAnalyzerSettings.psd1).

.PARAMETER FullLint
    Refait toute l'analyse statique. Sans cette option, un script inchangé depuis une analyse sans constat (même contenu,
    mêmes règles, mêmes versions d'outils) n'est pas analysé de nouveau (dist\obj\analyse.txt). À utiliser avant de publier.

.PARAMETER Version
    Nouvelle version (x.y.z). Mise à jour du fichier VERSION avant l'assemblage.

.PARAMETER SignOnly
    Signe dist\Oliv_Maintenance_<version>.exe déjà construit (aucun assemblage, aucun test) : exe livré sans signature.

.PARAMETER CertThumbprint
    Empreinte du certificat de signature de code. Par défaut : certificat « Oliv » de signature de code le plus
    récent, avec clé privée, du magasin personnel de l'utilisateur (Cert:\CurrentUser\My) puis de l'ordinateur.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -SignOnly
    powershell -NoProfile -ExecutionPolicy Bypass -File .\build.ps1 -Version 1.19.0
#>
[CmdletBinding()]
param([string]$Version, [switch]$SkipTests, [switch]$SkipLint, [switch]$FullLint, [switch]$SignOnly, [string]$CertThumbprint)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$root = $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)

# ---------- signature Authenticode de l'exe (certificat de signature de code Oliv, voir tools\New-CertificatSignature.ps1)
# Horodatage DigiCert : la signature reste valide après l'expiration du certificat. Contrôle : Status Valid attendu (racine
# du certificat présente dans les autorités de confiance du poste de construction).
function Invoke-ExeSigning([string]$Path) {
    if ($PSVersionTable.PSEdition -eq 'Core' -or -not (Get-Command Set-AuthenticodeSignature -ErrorAction SilentlyContinue)) {
        Write-Host 'Signature : non disponible ici (Windows PowerShell 5.1 requis) : lancer .\build.ps1 -SignOnly sous Windows.' -ForegroundColor Yellow; return
    }
    $cert = $null
    if ($CertThumbprint) { $cert = @(Get-ChildItem Cert:\CurrentUser\My, Cert:\LocalMachine\My | Where-Object { $_.Thumbprint -eq ($CertThumbprint -replace '\s', '') }) | Select-Object -First 1 }
    else {
        $cert = @(Get-ChildItem Cert:\CurrentUser\My, Cert:\LocalMachine\My -CodeSigningCert -ErrorAction SilentlyContinue |
            Where-Object { $_.Subject -like '*Oliv*' -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) } | Sort-Object NotAfter -Descending) | Select-Object -First 1
    }
    if (-not $cert) { Write-Host 'Signature : aucun certificat de signature de code Oliv trouvé, exe NON signé (voir tools\New-CertificatSignature.ps1).' -ForegroundColor Yellow; return }
    $r = Set-AuthenticodeSignature -FilePath $Path -Certificate $cert -HashAlgorithm SHA256 -TimestampServer 'http://timestamp.digicert.com' -ErrorAction Stop
    if ($r.Status -ne 'Valid') { $r = Set-AuthenticodeSignature -FilePath $Path -Certificate $cert -HashAlgorithm SHA256 -ErrorAction Stop; Write-Host 'Signature : horodatage DigiCert injoignable, signature sans horodatage (invalide à l''expiration du certificat).' -ForegroundColor Yellow }
    $v = Get-AuthenticodeSignature -FilePath $Path
    if ($v.Status -ne 'Valid') { throw "Signature de $Path : état $($v.Status) - $($v.StatusMessage)" }
    # éditeurs acceptés par la mise à jour de l'application (N2, $UpdSigners dans src\94-mise-a-jour.ps1) : certificat absent
    # de la liste = les versions suivantes signées par lui ne seront acceptées que par les postes dont l'exe stable l'est déjà
    if (-not ([IO.File]::ReadAllText((Join-Path $root 'src\94-mise-a-jour.ps1'), $utf8)).Contains($cert.Thumbprint)) {
        Write-Host ('Signature : empreinte {0} absente de $UpdSigners (src\94-mise-a-jour.ps1) : l''y inscrire avant la prochaine version.' -f $cert.Thumbprint) -ForegroundColor Yellow
    }
    Write-Host ('Signature : {0} signé par {1} (empreinte {2}, expire le {3:dd/MM/yyyy}){4}' -f (Split-Path $Path -Leaf), $cert.GetNameInfo('SimpleName', $false), $cert.Thumbprint, $cert.NotAfter, $(if ($v.TimeStamperCertificate) { ', horodaté' } else { '' })) -ForegroundColor Green
}
if ($SignOnly) {
    $exe = Join-Path (Join-Path $root 'dist') ('Oliv_Maintenance_{0}.exe' -f [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim())
    if (-not (Test-Path -LiteralPath $exe)) { throw "$exe introuvable : construire d'abord" }
    Invoke-ExeSigning $exe
    return
}

# ---------- version et date
$verFile = Join-Path $root 'VERSION'
if ($Version) {
    if ($Version -notmatch '^\d+\.\d+\.\d+(-beta\.\d+)?$') { throw "Version invalide : $Version (format attendu x.y.z ou x.y.z-beta.n)" }
    [IO.File]::WriteAllText($verFile, $Version + "`n", $utf8)
}
$ver = [IO.File]::ReadAllText($verFile, $utf8).Trim()
# bêta (x.y.z-beta.n) : version de fichier Windows numérique x.y.z.0, nom complet partout ailleurs
if ($ver -notmatch '^\d+\.\d+\.\d+(-beta\.\d+)?$') { throw "VERSION invalide : $ver (format attendu x.y.z ou x.y.z-beta.n)" }
$verNum = ($ver -split '-')[0]
try { $tz = [TimeZoneInfo]::FindSystemTimeZoneById('Romance Standard Time') } catch { $tz = [TimeZoneInfo]::FindSystemTimeZoneById('Europe/Paris') }
$stamp = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz).ToString('yyyy-MM-dd HH:mm')

# ---------- assemblage
$files = @(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1' -File | Sort-Object Name)
if (-not $files.Count) { throw 'Aucune source dans src\' }
$sb = [Text.StringBuilder]::new()
foreach ($f in $files) {
    $raw = [IO.File]::ReadAllBytes($f.FullName)
    if ($raw.Length -ge 3 -and $raw[0] -eq 0xEF -and $raw[1] -eq 0xBB -and $raw[2] -eq 0xBF) { throw "$($f.Name) : BOM interdit (UTF-8 sans BOM attendu)" }
    $t = $utf8.GetString($raw).Replace("`r`n", "`n")
    if (-not $t.EndsWith("`n")) { $t += "`n" }
    [void]$sb.Append($t)
}
$code = $sb.ToString().TrimEnd("`n")
$code = [regex]::Replace($code, "(?m)^\`$AppVersion = '[^']*'", "`$AppVersion = '$ver'")
$code = [regex]::Replace($code, "(?m)^\`$BuildDate  = '[^']*'", "`$BuildDate  = '$stamp'")
# motif qui ne correspond plus (alignement modifié dans les sources) : avant, aucune erreur et livrable à l'ancienne version
if (-not $code.Contains("`n`$AppVersion = '$ver'")) { throw "Version non inscrite : ligne `$AppVersion = '...' introuvable en début de ligne dans src\" }
if (-not $code.Contains("`n`$BuildDate  = '$stamp'")) { throw "Date non inscrite : ligne `$BuildDate  = '...' (deux espaces) introuvable en début de ligne dans src\" }

# ---------- code natif (native\*.cs) : une DLL compilée ici, livrée comme un fichier normal (ressource du lanceur, écrite dans
# le dossier protégé) et reconnue par son empreinte, inscrite dans le script ($NativeSha, 01-natif.ps1) : plus aucune compilation
# C# sur le poste (0,5 à 1 s par bloc à chaque première ouverture après une mise à jour). Éditeur et version inscrits dedans.
$obj = Join-Path (Join-Path $root 'dist') 'obj'
[void][IO.Directory]::CreateDirectory($obj)
$natSrc = @(Get-ChildItem -LiteralPath (Join-Path $root 'native') -Filter '*.cs' -File | Sort-Object Name)
if (-not $natSrc.Count) { throw 'Aucune source dans native\' }
$natDll = Join-Path $obj 'olivm_natif.dll'
if (Test-Path -LiteralPath $natDll) { Remove-Item -LiteralPath $natDll -Force }
if ($PSVersionTable.PSEdition -ne 'Core') {
    $cp = [CodeDom.Compiler.CompilerParameters]::new()
    $cp.GenerateExecutable = $false; $cp.GenerateInMemory = $false; $cp.OutputAssembly = $natDll
    foreach ($r in 'System.dll', 'System.Core.dll') { [void]$cp.ReferencedAssemblies.Add($r) }
    $cp.CompilerOptions = '/target:library /optimize+'
    $natInfo = 'using System.Reflection; [assembly: AssemblyTitle("Oliv_Maintenance")] [assembly: AssemblyDescription("Oliv_Maintenance - fonctions Windows")] [assembly: AssemblyCompany("Oliv")] [assembly: AssemblyProduct("Oliv_Maintenance")] [assembly: AssemblyCopyright("Oliv")] [assembly: AssemblyVersion("{0}.0")] [assembly: AssemblyFileVersion("{0}.0")] [assembly: AssemblyInformationalVersion("{1}")]' -f $verNum, $ver
    $res = [Microsoft.CSharp.CSharpCodeProvider]::new().CompileAssemblyFromSource($cp, [string[]](@($natInfo) + @($natSrc | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) })))
    $errs = @($res.Errors | Where-Object { -not $_.IsWarning })
    if ($errs.Count) { $errs | ForEach-Object { Write-Host "  Code natif ligne $($_.Line) : $($_.ErrorText)" -ForegroundColor Red }; throw 'Compilation du code natif en échec : livrable non produit.' }
} else {
    $mcs = Get-Command mcs -ErrorAction SilentlyContinue
    if (-not $mcs) { throw 'Code natif : compilateur C# introuvable (Windows PowerShell 5.1 ou Mono mcs requis)' }
    # assemblys de référence du .NET Framework 4.8 fournis avec Mono (4.8-api) : le mscorlib de Mono contient des méthodes
    # absentes du .NET Framework (ex. String.Split(Char, StringSplitOptions)) ; compilé contre lui, le code natif levait
    # MissingMethodException sur les postes (0.114.8, recherche globale). Compilation contre la surface réelle de Windows.
    $api = '/usr/lib/mono/4.8-api'
    $refs = $(if (Test-Path -LiteralPath (Join-Path $api 'mscorlib.dll')) { @('-nostdlib', "-r:$api/mscorlib.dll", "-r:$api/System.dll", "-r:$api/System.Core.dll") } else { throw "Code natif : assemblys de référence .NET Framework 4.8 introuvables ($api)" })
    $o = & $mcs.Source -nologo -langversion:5 -optimize+ -target:library -nowarn:169,649 ("-out:$natDll") @refs @($natSrc | ForEach-Object { $_.FullName }) 2>&1
    if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; throw 'Compilation du code natif en échec : livrable non produit.' }
}
$nb = [IO.File]::ReadAllBytes($natDll)
if (-not $code.Contains("'__NATIVE_SHA__'")) { throw 'Emplacement $NativeSha introuvable dans src\01-natif.ps1' }
$code = $code.Replace("'__NATIVE_SHA__'", "'" + (Get-FileHash -LiteralPath $natDll -Algorithm SHA256).Hash + "'")
$natKo = $nb.Length / 1KB

# ---------- contrôles
# fonction définie deux fois dans un même périmètre d'exécution : la seconde remplace la première sans erreur (1.20.6 :
# Get-UiText de 85-recherche remplaçait celle de 81-parametres, recherche des Paramètres hors service). Seules les fonctions
# de niveau script comptent : une fonction locale à une fonction ou à un bloc de script { } a sa propre portée. Noms
# renvoyés une fois chacun, casse ignorée (comme PowerShell).
function Get-DuplicateFunction([string]$Code) {
    $a = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$null, [ref]$null)
    $seen = @{}; $dup = [Collections.Generic.List[string]]::new()
    foreach ($f in $a.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
        $top = $true
        for ($p = $f.Parent; $p; $p = $p.Parent) {
            if ($p -is [Management.Automation.Language.FunctionDefinitionAst] -or $p -is [Management.Automation.Language.ScriptBlockExpressionAst]) { $top = $false; break }
        }
        if (-not $top) { continue }
        $k = $f.Name.ToLowerInvariant()
        if (-not $seen.ContainsKey($k)) { $seen[$k] = $true } elseif (-not $dup.Contains($f.Name)) { $dup.Add($f.Name) }
    }
    $dup
}
$errors = [Collections.Generic.List[string]]::new()
$tok = $null; $perr = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$tok, [ref]$perr)
foreach ($e in $perr) { $errors.Add("Syntaxe (script principal) ligne $($e.Extent.StartLineNumber) : $($e.Message)") }
foreach ($n in @(Get-DuplicateFunction $code)) { $errors.Add("Fonction définie deux fois dans le script principal : $n (la seconde remplace la première)") }
# scripts embarqués : here-strings entre apostrophes = code PowerShell (runspaces) ou XAML (commence par <)
$here = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -eq 'SingleQuotedHereString' }, $true)
$nPs = 0; $nXml = 0; $embFn = @{}; $libFn = @{}; $libVar = @{}
foreach ($m in [regex]::Matches($code, '(?im)^\s*\.\s*\(\s*\[scriptblock\]::Create\(\s*\$(\w+)\s*\)\s*\)')) { $libVar[$m.Groups[1].Value.ToLowerInvariant()] = 1 }
foreach ($h in $here) {
    $v = $h.Value
    if ($v.TrimStart().StartsWith('<')) {
        $nXml++
        try { [void][xml]$v } catch { $errors.Add("XAML ligne $($h.Extent.StartLineNumber) : $($_.Exception.Message)") }
    } else {
        $nPs++
        $e2 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($v, [ref]$null, [ref]$e2)
        foreach ($e in $e2) { $errors.Add("Syntaxe (script embarqué ligne $($h.Extent.StartLineNumber)) +$($e.Extent.StartLineNumber) : $($e.Message)") }
        # chaque script embarqué séparément : deux scripts différents peuvent définir la même fonction pour deux runspaces
        foreach ($n in @(Get-DuplicateFunction $v)) { $errors.Add("Fonction définie deux fois dans le script embarqué ligne $($h.Extent.StartLineNumber) : $n") }
        # bibliothèque aussi chargée dans le script principal ($PluralLib, $VerLib : . ([scriptblock]::Create($X))) : ses fonctions y sont définies
        $p = $h.Parent; while ($p -and $p -isnot [System.Management.Automation.Language.AssignmentStatementAst]) { $p = $p.Parent }
        $lib = $p -and $libVar.ContainsKey("$($p.Left)".TrimStart('$').ToLowerInvariant())
        foreach ($f in [System.Management.Automation.Language.Parser]::ParseInput($v, [ref]$null, [ref]$null).FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
            if ($lib) { $libFn[$f.Name.ToLowerInvariant()] = 1 } else { $embFn[$f.Name.ToLowerInvariant()] = $h.Extent.StartLineNumber }
        }
    }
}
# fonction d'un script embarqué (autre runspace) appelée depuis le script principal : introuvable à l'exécution
# (Compare-Ver, 2.0.3 : fin de la mise à jour des logiciels en échec, mise à jour toujours proposée dans la carte)
$mainFn = $libFn.Clone(); foreach ($f in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { $mainFn[$f.Name.ToLowerInvariant()] = 1 }
foreach ($c in $ast.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] }, $true)) {
    $n = $c.GetCommandName(); if (-not $n) { continue }; $k = $n.ToLowerInvariant()
    if ($embFn.ContainsKey($k) -and -not $mainFn.ContainsKey($k)) { $errors.Add("Script principal ligne $($c.Extent.StartLineNumber) : $n n'est défini que dans le script embarqué ligne $($embFn[$k]) (autre runspace, introuvable ici)") }
}
# caractères interdits : 3 octets en UTF-8 (lecture incertaine par Invoke-Expression selon la page de codes) et guillemets typographiques
function Get-BadChar([string]$Text) {
    $bad = @{}
    foreach ($ch in $Text.ToCharArray()) { $c = [int]$ch; if (($c -gt 0x7FF -and $c -lt 0xD800) -or ($c -ge 0xE000 -and $c -le 0xFFFF) -or ($c -ge 0x2010 -and $c -le 0x201F)) { $bad[('U+{0:X4}' -f $c)] = 1 } }
    @($bad.Keys | Sort-Object)
}
$bad = @(Get-BadChar $code)
if ($bad.Count) { $errors.Add('Caractères interdits : ' + ($bad -join ', ')) }
# scripts annexes : lancer.ps1 (exécuté chez l'utilisateur par irm | iex : mêmes contrôles que les sources, avant une
# erreur n'apparaissait qu'au lancement) et tools\*.ps1 (syntaxe et analyse statique seules : lancés par -File sous
# Windows PowerShell 5.1, ils gardent leur BOM pour la lecture des accents)
$lancer = Join-Path $root 'lancer.ps1'
$extra = @(@(Get-Item -LiteralPath $lancer) + @(Get-ChildItem -LiteralPath (Join-Path $root 'tools') -Filter '*.ps1' -File | Sort-Object Name))
foreach ($f in $extra) {
    $fb = [IO.File]::ReadAllBytes($f.FullName); $ft = $utf8.GetString($fb).TrimStart([char]0xFEFF)
    $e2 = $null; [void][System.Management.Automation.Language.Parser]::ParseInput($ft, [ref]$null, [ref]$e2)
    foreach ($e in $e2) { $errors.Add("Syntaxe ($($f.Name)) ligne $($e.Extent.StartLineNumber) : $($e.Message)") }
    if ($f.FullName -eq $lancer) {
        if ($fb.Length -ge 3 -and $fb[0] -eq 0xEF -and $fb[1] -eq 0xBB -and $fb[2] -eq 0xBF) { $errors.Add('lancer.ps1 : BOM interdit (UTF-8 sans BOM attendu)') }
        $bad = @(Get-BadChar $ft)
        if ($bad.Count) { $errors.Add('lancer.ps1 : caractères interdits : ' + ($bad -join ', ')) }
    }
}
# mots interdits dans ce qui est publié : liste privée, gardée hors du projet (..\_github\mots-interdits.txt, une expression
# régulière par ligne) pour ne pas être publiée elle-même. Absente (dépôt cloné ailleurs) : contrôle sans objet
$motsF = Join-Path (Split-Path -Parent $root) '_github\mots-interdits.txt'
$mots = $(if (Test-Path -LiteralPath $motsF) { '(?i)' + (@([IO.File]::ReadAllLines($motsF, $utf8) | Where-Object { $_.Trim() }) -join '|') } else { '(?!)' })
foreach ($chk in @(@('script', $code), @('lanceur', [IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8)))) {
    if ($chk[1] -match $mots) { $errors.Add("Mot interdit « $($Matches[0]) » dans le $($chk[0]).") }
}
# tous les fichiers de l'arborescence, quelle que soit leur extension, cachés compris (-Force : .gitignore, VERSION,
# .claude\..., futur *.yml, *.cmd, *.html...), sauf dist, .git, CLAUDE.md et AGENTS.md (consignes locales) ; fichiers binaires (octet nul) ignorés. Avant :
# liste d'extensions, fichiers sans extension et fichiers cachés jamais contrôlés
# .claude\settings.local.json exclu aussi : autorisations locales écrites par Claude Code (chemins complets du poste), jamais
# publié (.gitignore) ; ce fichier seulement, le reste de .claude est contrôlé
foreach ($f in @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/](dist|\.git)[\\/]' -and $_.FullName -notin (Join-Path $root 'CLAUDE.md'), (Join-Path $root 'AGENTS.md'), (Join-Path $root '.claude\settings.local.json') })) {
    $fb = [IO.File]::ReadAllBytes($f.FullName)
    if ([Array]::IndexOf($fb, [byte]0) -ge 0) { continue }
    if ($utf8.GetString($fb) -match $mots) { $errors.Add("Mot interdit « $($Matches[0]) » dans $($f.FullName.Substring($root.Length + 1)).") }
}
# [math]::Min / Max avec un entier littéral et une valeur décimale : PowerShell choisit la surcharge Int32 (3,7 -> 4,
# 0,3 -> 0, au-delà de 2 Go : exception). Littéral à typer ([double]0) sauf si l'autre argument est un entier explicite.
$ln = 0
foreach ($l in ($code -split "`n")) {
    $ln++
    foreach ($m in [regex]::Matches($l, '\[math\]::(Min|Max)\(\d+(?:KB|MB|GB)?, *([^;]{0,40})')) {
        if ($m.Groups[2].Value -notmatch '^(\[int\]|\[long\]|\$[\w.]+\.(Count|Length)\b|\[Environment\]::ProcessorCount|\$Steps\b)') { $errors.Add("Ligne $ln : $($m.Value.Trim()) - typer le littéral ([double]) pour éviter la surcharge Int32") }
    }
}

# analyse statique (PSScriptAnalyzer, règles et exclusions justifiées dans tools\PSScriptAnalyzerSettings.psd1) : verbes
# approuvés, noms au singulier, casse des commandes, alias, comparaisons à $null, chaînes constantes... Bloquante si le
# module est présent ; sinon signalée (Install-Module PSScriptAnalyzer -Scope CurrentUser pour l'activer).
if (-not $SkipLint) {
    if (Get-Module -ListAvailable -Name PSScriptAnalyzer) {
        # contenu passé lu en UTF-8 (-ScriptDefinition) : avec -Path, Windows PowerShell 5.1 lit les sources sans BOM en
        # ANSI (« à » final devenait « Ã » + espace insécable : fausse alerte d'espace en fin de ligne)
        $set = Join-Path (Join-Path $root 'tools') 'PSScriptAnalyzerSettings.psd1'
        # scripts à analyser. Ok : règles admises dans ce script ; Base : ligne du fichier où commence un script embarqué
        $units = [Collections.Generic.List[object]]::new()
        foreach ($f in $files) {
            $tx = [IO.File]::ReadAllText($f.FullName, $utf8)
            $units.Add(@{ Name = $f.Name; Base = 0; Note = ''; Code = $tx; Ok = @($(if ($f.Name -eq '00-entree.ps1') { 'PSAvoidUsingWriteHost', 'PSAvoidGlobalVars', 'PSAvoidUsingInvokeExpression' })) })
            # scripts embarqués (here-strings de code exécutés dans les runspaces) : mêmes règles
            $fa = [Management.Automation.Language.Parser]::ParseInput($tx, [ref]$null, [ref]$null)
            foreach ($h in $fa.FindAll({ param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and "$($n.StringConstantType)" -eq 'SingleQuotedHereString' }, $true)) {
                if ($h.Value.TrimStart().StartsWith('<')) { continue }
                $units.Add(@{ Name = $f.Name; Base = $h.Extent.StartLineNumber; Note = ' (script embarqué)'; Code = $h.Value; Ok = @() })
            }
        }
        # scripts annexes : mêmes règles ; Write-Host est leur seule sortie (console), comme le bloc de démarrage
        foreach ($f in $extra) { $units.Add(@{ Name = $f.Name; Base = 0; Note = ''; Code = [IO.File]::ReadAllText($f.FullName, $utf8).TrimStart([char]0xFEFF); Ok = @('PSAvoidUsingWriteHost') }) }

        # analyse d'un lot de scripts, dans un processus séparé
        $lintJob = {
            param($Set, $Batch)
            $ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
            Import-Module PSScriptAnalyzer
            # PSScriptAnalyzer lève au hasard une NullReferenceException interne (cache des commandes, 1.25.0 : 7 fichiers sur 80
            # au premier essai, deux échecs de suite constatés) : jusqu'à 5 essais, puis échec signalé comme plantage de l'outil
            $lintOnce = {
                param($Code)
                for ($k = 1; ; $k++) {
                    try { return @(Invoke-ScriptAnalyzer -ScriptDefinition $Code -Settings $Set -ErrorAction Stop) }
                    catch { if ($k -ge 5) { throw "PSScriptAnalyzer : plantage de l'outil après $k essais ($($_.Exception.Message)) - relancer le build" } }
                }
            }
            # même cache défaillant : PSUseCmdletCorrectly signale parfois à tort une commande standard (Split-Path « paramètres
            # obligatoires manquants » dans 10 fichiers non modifiés, constaté le 15/12/2026) : ces constats sont recontrôlés par
            # 3 analyses de plus et seuls ceux présents à chaque fois sont gardés (un vrai défaut l'est toujours)
            $lintRun = {
                param($Code)
                $r = @(& $lintOnce $Code)
                if (-not @($r | Where-Object { $_.RuleName -eq 'PSUseCmdletCorrectly' }).Count) { return $r }
                $key = { param($x) '{0}|{1}|{2}' -f $x.Line, $x.RuleName, $x.Message }
                $keep = @{}; foreach ($x in $r) { $keep[(& $key $x)] = 1 }
                for ($k = 0; $k -lt 3; $k++) {
                    $seen = @{}; foreach ($x in @(& $lintOnce $Code)) { $seen[(& $key $x)] = 1 }
                    foreach ($kk in @($keep.Keys)) { if (-not $seen.ContainsKey($kk)) { $keep.Remove($kk) } }
                }
                @($r | Where-Object { $_.RuleName -ne 'PSUseCmdletCorrectly' -or $keep.ContainsKey((& $key $_)) })
            }
            foreach ($u in $Batch) {
                $bad = @(& $lintRun $u.Code | ForEach-Object { @{ Line = [int]$_.Line; Rule = "$($_.RuleName)"; Msg = "$($_.Message)" } })
                @{ N = $u.N; Bad = $bad }
            }
        }
        # empreinte d'un script : son contenu et tout ce qui peut changer le résultat (règles, versions, méthode d'analyse,
        # règles admises). Seules les analyses sans constat sont retenues : un défaut est signalé à chaque build
        $sha = [Security.Cryptography.SHA256]::Create()
        $ctx = (@([IO.File]::ReadAllText($set, $utf8), "$lintJob", "$($PSVersionTable.PSVersion)") + @(Get-Module -ListAvailable -Name PSScriptAnalyzer | ForEach-Object { "$($_.Version)" })) -join "`n"
        for ($n = 0; $n -lt $units.Count; $n++) {
            $u = $units[$n]; $u.N = $n
            $u.Key = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes(($ctx, ($u.Ok -join ','), $u.Code) -join "`0"))).Replace('-', '')
        }
        $lintFile = Join-Path $obj 'analyse.txt'; $clean = @{}
        if (-not $FullLint -and [IO.File]::Exists($lintFile)) { foreach ($l in [IO.File]::ReadAllLines($lintFile)) { if ($l -match '^[0-9A-F]{64}$') { $clean[$l] = 1 } } }
        $todo = @($units | Where-Object { -not $clean.ContainsKey($_.Key) } | Sort-Object { $_.Code.Length } -Descending)
        if ($todo.Count) {
            # processus en parallèle selon la mémoire libre (0,7 Go chacun) et les cœurs, 4 au plus
            $free = 1; try { $free = [double](Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB } catch { Write-Host '  Mémoire libre inconnue : analyse statique dans un seul processus.' }
            $np = [int][math]::Max([double]1, [math]::Min([double][math]::Min([double]4, [double]$todo.Count), [math]::Min([math]::Floor($free / 0.7), [math]::Floor([Environment]::ProcessorCount / 2))))
            $lots = @(for ($p = 0; $p -lt $np; $p++) { , [Collections.Generic.List[object]]::new() })
            for ($n = 0; $n -lt $todo.Count; $n++) { $lots[$n % $np].Add(@{ N = $todo[$n].N; Code = $todo[$n].Code }) }
            $jobs = @(foreach ($lot in $lots) { Start-Job -ScriptBlock $lintJob -ArgumentList $set, $lot.ToArray() })
            try { $res = @($jobs | Wait-Job | Receive-Job -ErrorAction Stop) } finally { $jobs | Remove-Job -Force }
            $seen = @{}
            foreach ($x in $res) {
                $u = $units[[int]$x.N]; $seen[[int]$x.N] = 1
                $bad = @($x.Bad | Where-Object { $_ -and $_.Rule -notin $u.Ok })
                foreach ($l in $bad) { $errors.Add(('Analyse statique {0}:{1}{2} [{3}] {4}' -f $u.Name, ($u.Base + $l.Line), $u.Note, $l.Rule, $l.Msg)) }
                if (-not $bad.Count) { $clean[$u.Key] = 1 }
            }
            # script sans réponse : jamais tenu pour bon
            foreach ($u in $todo) { if (-not $seen.ContainsKey([int]$u.N)) { $errors.Add("Analyse statique $($u.Name) : aucun résultat, relancer le build.") } }
        }
        [IO.File]::WriteAllLines($lintFile, [string[]]@($units | ForEach-Object { $_.Key } | Where-Object { $clean.ContainsKey($_) } | Select-Object -Unique))
        Write-Host ('  Analyse statique : {0} scripts, {1} analysés, {2} inchangés depuis une analyse sans constat.' -f $units.Count, $todo.Count, ($units.Count - $todo.Count))
    } else { Write-Host '  Analyse statique ignorée : module PSScriptAnalyzer absent.' -ForegroundColor Yellow }
    # verbes approuvés seulement depuis PowerShell 6 (Build, Deploy) : refusés par l'analyse sous Windows PowerShell 5.1
    foreach ($m in [regex]::Matches($code, '(?im)^\s*function\s+((Build|Deploy)-[\w-]+)')) { $errors.Add("Verbe non approuvé sous Windows PowerShell 5.1 : $($m.Groups[1].Value)") }
}

if ($errors.Count) {
    $errors | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    throw "$($errors.Count) erreur(s) : livrable non produit."
}

# ---------- tests unitaires (processus séparé : les fonctions chargées n'interfèrent pas avec l'assemblage)
if (-not $SkipTests) {
    $exe = (Get-Process -Id $PID).Path
    & $exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Join-Path $root 'tests') 'Run-Tests.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Tests en échec : livrable non produit.' }
}

$dist = Join-Path $root 'dist'
[void][IO.Directory]::CreateDirectory($dist)

# ---------- lanceur Oliv_Maintenance.exe (launcher\Lanceur.cs)
# Compilateur C# du .NET Framework 4.x (CodeDom) : disponible uniquement sous Windows PowerShell 5.1. Ailleurs, l'exe n'est
# pas produit ; si le compilateur Mono (mcs) est présent, la syntaxe du lanceur est tout de même contrôlée.
$cs = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'launcher') 'Lanceur.cs'), $utf8).Replace('__VERSION4__', "$verNum.0").Replace('__VERSION__', $ver)
# droits du dossier de l'application : même code natif que l'application (native\Droits.cs), compilé avec le lanceur
$csDroits = Join-Path (Join-Path $root 'native') 'Droits.cs'
$csDroitsText = [IO.File]::ReadAllText($csDroits, $utf8)
# script de l'exe : sans les parties réservées au .cmd (<cmd> ... </cmd>, 01-natif.ps1), non compressé (2.0.18 : compressé, l'exe
# était détecté par Microsoft Defender et Kaspersky, qui ne pouvaient pas le lire). Nom de fichier = nom de la ressource
$cmdPart = '(?ms)^# <cmd>.*?^# </cmd>\n'
if ([regex]::Matches($code, $cmdPart).Count -ne 2 -or -not $code.Contains("'__NATIVE_B64__'")) { throw 'Parties <cmd> introuvables dans src\01-natif.ps1' }
$ps1 = Join-Path $obj 'app.ps1'
[IO.File]::WriteAllText($ps1, [regex]::Replace($code, $cmdPart, '').Replace("`n", "`r`n") + "`r`n", $utf8)

$m = [regex]::Match($code, "(?m)^\`$LogoIcoB64\s*=\s*'([A-Za-z0-9+/=]+)'")
if (-not $m.Success) { throw 'Icône $LogoIcoB64 introuvable dans les sources' }
$ico = Join-Path $obj 'olivm.ico'
[IO.File]::WriteAllBytes($ico, [Convert]::FromBase64String($m.Groups[1].Value))
$manifest = Join-Path $obj 'app.manifest'
[IO.File]::WriteAllText($manifest, @"
<?xml version="1.0" encoding="utf-8" standalone="yes"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="$verNum.0" name="Oliv_Maintenance.Maintenance" type="win32"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="requireAdministrator" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/>
    </application>
  </compatibility>
</assembly>
"@, $utf8)
# nom versionné (Oliv_Maintenance_x.y.z.exe) : versions précédentes du lanceur retirées de dist
$exeOut = Join-Path $dist "Oliv_Maintenance_$ver.exe"
Get-ChildItem -LiteralPath $dist -Filter 'Oliv_Maintenance*.exe' -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $exeOut } | Remove-Item -Force -ErrorAction SilentlyContinue
if ($PSVersionTable.PSEdition -ne 'Core') {
    $cp = [CodeDom.Compiler.CompilerParameters]::new()
    $cp.GenerateExecutable = $true
    $cp.GenerateInMemory = $false
    $cp.OutputAssembly = $exeOut
    $cp.TreatWarningsAsErrors = $false
    [void]$cp.ReferencedAssemblies.Add('System.dll')
    foreach ($x in $ps1, $natDll) { [void]$cp.EmbeddedResources.Add($x) }
    $cp.CompilerOptions = '/target:winexe /platform:anycpu /optimize+ /win32icon:"{0}" /win32manifest:"{1}"' -f $ico, $manifest
    $res = [Microsoft.CSharp.CSharpCodeProvider]::new().CompileAssemblyFromSource($cp, [string[]]@($cs, $csDroitsText))
    $errs = @($res.Errors | Where-Object { -not $_.IsWarning })
    if ($errs.Count) { $errs | ForEach-Object { Write-Host "  Lanceur ligne $($_.Line) : $($_.ErrorText)" -ForegroundColor Red }; throw 'Compilation du lanceur en échec : Oliv_Maintenance.exe non produit.' }
    Write-Host ('Lanceur {0} : {1:N0} Ko -> {2}' -f $ver, ((Get-Item -LiteralPath $exeOut).Length / 1KB), $exeOut) -ForegroundColor Green
    Invoke-ExeSigning $exeOut
} else {
    if (Test-Path -LiteralPath $exeOut) { Remove-Item -LiteralPath $exeOut -Force }
    $mcs = Get-Command mcs -ErrorAction SilentlyContinue
    $windres = Get-Command x86_64-w64-mingw32-windres -ErrorAction SilentlyContinue
    if ($mcs -and $windres) {
        # hors Windows (Mono + binutils MinGW) : icône, manifeste et version en ressource Win32 compilée par windres
        $v = ($verNum + '.0').Replace('.', ',')
        [IO.File]::WriteAllText((Join-Path $obj 'app.rc'), @"
1 ICON "olivm.ico"
1 24 "app.manifest"
1 VERSIONINFO
FILEVERSION $v
PRODUCTVERSION $v
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040C04B0"
    BEGIN
      VALUE "CompanyName", "Oliv"
      VALUE "FileDescription", "Oliv_Maintenance"
      VALUE "FileVersion", "$ver"
      VALUE "InternalName", "Oliv_Maintenance"
      VALUE "LegalCopyright", "Oliv"
      VALUE "OriginalFilename", "Oliv_Maintenance_$ver.exe"
      VALUE "ProductName", "Oliv_Maintenance"
      VALUE "ProductVersion", "$ver"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x040C, 1200
  END
END
"@, [Text.UTF8Encoding]::new($false))
        Push-Location $obj
        try {
            $o = & $windres.Source -O res -i app.rc -o app.res 2>&1
            if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; throw 'Lanceur : ressources Win32 en échec.' }
            $src = Join-Path $obj 'Lanceur.cs'; [IO.File]::WriteAllText($src, $cs, $utf8)
            $api = '/usr/lib/mono/4.8-api'
            $o = & $mcs.Source -nologo -langversion:5 -optimize+ -platform:anycpu -target:winexe ("-out:$exeOut") ("-resource:$ps1,app.ps1") ("-resource:$natDll,olivm_natif.dll") -win32res:app.res -nostdlib "-r:$api/mscorlib.dll" "-r:$api/System.dll" $src $csDroits 2>&1
            if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; throw 'Compilation du lanceur en échec : Oliv_Maintenance.exe non produit.' }
        } finally { Pop-Location }
        Write-Host ('Lanceur {0} (Mono) : {1:N0} Ko -> {2} (à signer sous Windows : .\build.ps1 -SignOnly)' -f $ver, ((Get-Item -LiteralPath $exeOut).Length / 1KB), $exeOut) -ForegroundColor Green
    } elseif ($mcs) {
        $src = Join-Path $obj 'Lanceur.cs'; [IO.File]::WriteAllText($src, $cs, $utf8)
        $o = & $mcs.Source -nologo -langversion:5 -target:winexe -out:(Join-Path $obj 'controle.exe') ("-resource:$ps1,app.ps1") ("-resource:$natDll,olivm_natif.dll") ("-win32icon:$ico") -r:System.dll $src $csDroits 2>&1
        if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }; throw 'Lanceur : erreurs de syntaxe C#.' }
        Write-Host 'Lanceur : syntaxe C# 5 contrôlée (mcs). Oliv_Maintenance.exe à produire sous Windows PowerShell 5.1.' -ForegroundColor Yellow
    } else {
        Write-Host 'Oliv_Maintenance.exe non produit : construire sous Windows PowerShell 5.1.' -ForegroundColor Yellow
    }
}

# ---------- écriture du .cmd, après le lanceur : une compilation du lanceur en échec ne laisse plus dans dist un .cmd de la
# nouvelle version sans son exe
$out = Join-Path $dist 'Oliv_Maintenance.cmd'
[IO.File]::WriteAllText($out, $code.Replace("'__NATIVE_B64__'", "'" + [Convert]::ToBase64String($nb) + "'").Replace("`n", "`r`n") + "`r`n", $utf8)
$size = (Get-Item -LiteralPath $out).Length
Write-Host ('Oliv_Maintenance {0} ({1}) : {2} sources, {3} scripts embarqués, {4} XAML, code natif {5} fichiers C# ({6:N0} Ko), {7:N0} Ko -> {8}' -f $ver, $stamp, $files.Count, $nPs, $nXml, $natSrc.Count, $natKo, ($size / 1KB), $out) -ForegroundColor Green
