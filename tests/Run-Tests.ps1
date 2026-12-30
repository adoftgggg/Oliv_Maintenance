<#
.SYNOPSIS
    Tests unitaires des fonctions sans interface de Oliv_Maintenance (aucune dépendance : pas de Pester requis).

.DESCRIPTION
    Les fonctions testées sont lues directement dans src\ (y compris dans les scripts embarqués des runspaces),
    puis chargées seules : aucune fenêtre n'est ouverte, rien n'est modifié sur le poste.
    Code de sortie : 0 si tout passe, 1 sinon.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$utf8 = [Text.UTF8Encoding]::new($false)

# ---------- chargement des fonctions par leur nom (script principal + here-strings PowerShell)
$code = (@(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1' | Sort-Object Name | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) }) -join "`n")
$asts = [Collections.Generic.List[object]]::new()
$main = [System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$null); $asts.Add($main)
foreach ($h in $main.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -eq 'SingleQuotedHereString' }, $true)) {
    if (-not $h.Value.TrimStart().StartsWith('<')) { $asts.Add([System.Management.Automation.Language.Parser]::ParseInput($h.Value, [ref]$null, [ref]$null)) }
}
# index des fonctions et des variables, construit en un seul passage par script (avant : tout le code reparcouru à chacune
# des 400 recherches, l'essentiel de la durée des tests) ; comme avant, la première définition trouvée est gardée
$FnIndex = @{}; $FnMain = @{}; $VarMain = @{}; $VarIndex = @{}
foreach ($a in $asts) {
    foreach ($x in $a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -or $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        $isMain = [object]::ReferenceEquals($a, $main)
        if ($x -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
            if (-not $FnIndex.ContainsKey($x.Name)) { $FnIndex[$x.Name] = $x }
            if ($isMain -and -not $FnMain.ContainsKey($x.Name)) { $FnMain[$x.Name] = $x }
        } else {
            $k = "$($x.Left)"
            if (-not $VarIndex.ContainsKey($k)) { $VarIndex[$k] = $x }
            if ($isMain -and -not $VarMain.ContainsKey($k)) { $VarMain[$k] = $x }
        }
    }
}
# nombres et dates attendus en français, même sur un Windows dans une autre langue (construction automatique sur GitHub)
[Threading.Thread]::CurrentThread.CurrentCulture = 'fr-FR'; [Globalization.CultureInfo]::DefaultThreadCurrentCulture = 'fr-FR'
function Import-SrcFunction([string[]]$Name) {
    foreach ($n in $Name) {
        $f = $FnIndex[$n]
        if (-not $f) { throw "Fonction introuvable dans src : $n" }
        . ([scriptblock]::Create($f.Extent.Text))
        Set-Item -Path "function:global:$n" -Value (Get-Item "function:$n").ScriptBlock
    }
}
function Get-SrcValue([string]$Var) {
    $a = $VarMain["`$$Var"]
    if (-not $a) { throw "Variable introuvable dans src : `$$Var" }
    & ([scriptblock]::Create("$($a.Right)"))
}

# ---------- mini-moteur de tests
$script:Pass = 0; $script:Fail = [Collections.Generic.List[string]]::new()
function Test-Eq([string]$Name, $Actual, $Expected) {
    if ("$Actual" -ceq "$Expected") { $script:Pass++ } else { $script:Fail.Add("$Name : obtenu « $Actual », attendu « $Expected »") }
}
# groupes de tests sautés faute de prérequis (code natif non compilé, thread non STA) : comptés et affichés à la fin
# (avant : sautés en silence, par exemple en lançant Run-Tests.ps1 seul sans build préalable)
$script:Skip = [Collections.Generic.List[string]]::new()
function Test-Prereq([bool]$Ok, [string]$What) {
    if (-not $Ok) { $script:Skip.Add($What) }
    $Ok
}
function Test-NativeType([string]$Type, [string]$What) { Test-Prereq ([bool]("_OlivM.$Type" -as [type])) "$What (code natif _OlivM.$Type absent : lancer build.ps1)" }

# ---------- code natif : DLL compilée par build.ps1 (dist\obj), tous les types attendus par les sources présents
$natDll = Join-Path $root 'dist\obj\olivm_natif.dll'
if (Test-Prereq (Test-Path -LiteralPath $natDll) 'Code natif : types attendus (dist\obj\olivm_natif.dll absent : lancer build.ps1)') {
    [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($natDll))
    $used = @([regex]::Matches($code, '\[_OlivM\.(\w+)\]') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    foreach ($t in $used) { Test-Eq "Code natif : type _OlivM.$t" ([bool]("_OlivM.$t" -as [type])) $true }
}

# ---------- erreurs non bloquantes : une seule trace par sujet et par message (avant l'interface : mise en attente)
Import-SrcFunction Get-ErrText, Write-Ignored
$WarnOnce = @{}; $EarlyWarn = [Collections.Generic.List[string]]::new(); $Sync = $null
try { throw 'fichier verrouillé' } catch { Write-Ignored 'Enregistrement du zoom' $_; Write-Ignored 'Enregistrement du zoom' $_ }
Write-Ignored 'Enregistrement du zoom' 'autre motif'
Test-Eq 'Write-Ignored : doublon ignoré'      $EarlyWarn.Count 2
Test-Eq 'Write-Ignored : texte'               $EarlyWarn[0] 'Enregistrement du zoom : fichier verrouillé'
Test-Eq 'Get-ErrText : vide'                  (Get-ErrText $null) 'erreur inconnue'

# ---------- importance des mises à jour en attente (rapport d'intervention)
Import-SrcFunction Get-OemImportance
$ImportanceLabels = Get-SrcValue 'ImportanceLabels'
$o1 = Get-OemImportance @{ Title = 'Lenovo Ltd. Firmware Driver Update (1.15.0.0)'; Category = 'Firmware  ·  Lenovo Ltd.'; Severity = '' }
$o2 = Get-OemImportance @{ Title = 'Advanced Micro Devices Inc. SecurityDevices Driver Update (5.46.0.0)'; Category = 'OtherHardware  ·  Advanced Micro Devices Inc.'; Severity = '' }
$o3 = Get-OemImportance @{ Title = 'Advanced Micro Devices, Inc. SoftwareComponent Driver Update (32.2610.0.0)'; Category = 'OtherHardware  ·  Advanced Micro Devices, Inc.'; Severity = '' }
$o4 = Get-OemImportance @{ Title = 'BIOS Update'; Category = 'BIOS'; Severity = 'Critical' }
Test-Eq 'Importance : firmware estimé'        $o1.Label 'Importante'
Test-Eq 'Importance : sécurité estimée'       $o2.Label 'Importante'
Test-Eq 'Importance : composant logiciel'     $o3.Label 'Facultative'
Test-Eq 'Importance : gravité constructeur'   $o4.Label 'Critique'
Test-Eq 'Importance : origine constructeur'   $o4.Basis 'indiquée par le constructeur (Critical)'
Test-Eq 'Importance : origine estimée'        ($o3.Basis -like 'estimée*') $true

# ---------- comparaison de versions (logiciels)
Import-SrcFunction Compare-Ver
Test-Eq 'Compare-Ver 1.10 > 1.9'            (Compare-Ver '1.10' '1.9') 1
Test-Eq 'Compare-Ver 1.2 = 1.2.0.0'         (Compare-Ver '1.2' '1.2.0.0') 0
Test-Eq 'Compare-Ver 2.56.1 > 2.56.0.4'     (Compare-Ver '2.56.1' '2.56.0.4') 1
Test-Eq 'Compare-Ver 4.4.4 < 4.4.5'         (Compare-Ver '4.4.4' '4.4.5') -1
Test-Eq 'Compare-Ver 26288.2004 > 26276.513' (Compare-Ver '26288.2004.5269.3420' '26276.513.5241.9675') 1

# ---------- noms de logiciels (correspondance catalogue winget, boutons)
Import-SrcFunction Get-NormName, Get-BaseName, Get-SoftShortName
Test-Eq 'Get-NormName'                      (Get-NormName 'Notepad++ (x64)') 'notepadx64'
Test-Eq 'Get-BaseName 7-Zip'                (Get-BaseName '7-Zip 23.01 (x64)') '7-Zip'
Test-Eq 'Get-BaseName CMake'                (Get-BaseName 'CMake') 'CMake'
Test-Eq 'Get-SoftShortName VC++'            (Get-SoftShortName 'Microsoft Visual C++ v14 Redistributable (x86)') 'Microsoft Visual C++ Redistributable'
Test-Eq 'Get-SoftShortName version'         (Get-SoftShortName 'NVIDIA App 11.0.9.565') 'NVIDIA App'

# ---------- accords singulier / pluriel
Import-SrcFunction Get-Plural, Get-PluralOf
Test-Eq 'Get-Plural 0'                      (Get-Plural 0 'mise à jour' 'mises à jour') 'mise à jour'
Test-Eq 'Get-Plural 1'                      (Get-Plural 1 'mise à jour' 'mises à jour') 'mise à jour'
Test-Eq 'Get-Plural 2'                      (Get-Plural 2 'mise à jour' 'mises à jour') 'mises à jour'
Test-Eq 'Get-PluralOf 1,5 Go'               (Get-PluralOf '1,5 Go' 'libre' 'libres') 'libre'
Test-Eq 'Get-PluralOf 220,4 Go'             (Get-PluralOf '220,4 Go' 'libre' 'libres') 'libres'

# ---------- libellé des boutons d'installation (Windows Update, constructeur)
Import-SrcFunction Get-InstallLabel
Test-Eq 'Get-InstallLabel 1 élément'        (Get-InstallLabel 1 0) 'Installer tout (1)'
Test-Eq 'Get-InstallLabel 1 élément coché'  (Get-InstallLabel 1 1) 'Installer la sélection (1)'
Test-Eq 'Get-InstallLabel tout'             (Get-InstallLabel 6 0) 'Installer tout (6)'
Test-Eq 'Get-InstallLabel sélection'        (Get-InstallLabel 6 2) 'Installer la sélection (2)'

# ---------- journal : découpe des lignes, filtre des messages de l'application, niveaux, recherche
Import-SrcFunction Get-LogLinePart, Test-LogLine
$LogView = @{ Level = 'All'; Text = ''; App = $false }
Test-Eq 'LogView messages app par défaut'   (Get-SrcValue 'LogView').App $true
$x = Get-LogLinePart '10:42:07 [WARN ] Disque presque plein'
Test-Eq 'Get-LogLinePart heure'            $x.Time '10:42:07'
Test-Eq 'Get-LogLinePart niveau'           $x.Level 'WARN'
Test-Eq 'Get-LogLinePart message'          $x.Msg 'Disque presque plein'
Test-Eq 'Get-LogLinePart bilan'           (Get-LogLinePart '09:03:10 [BILAN] Durée : 00:00:07').Level 'BILAN'
Test-Eq 'Get-LogLinePart ligne libre'      ($null -eq (Get-LogLinePart '   sortie de commande')) $true
Test-Eq 'Test-LogLine APP masqué'           (Test-LogLine '10:42:07 [APP  ] Thème : sombre') $false
Test-Eq 'Test-LogLine action visible'       (Test-LogLine '10:42:07 [OK   ] SFC terminé') $true
Test-Eq 'Test-LogLine texte APP non masqué' (Test-LogLine '10:42:07 [INFO ] [APP  ] dans le message') $true
$LogView.App = $true
Test-Eq 'Test-LogLine APP affiché'          (Test-LogLine '10:42:07 [APP  ] Thème : sombre') $true
$LogView.Level = 'Warn'
Test-Eq 'Test-LogLine APP hors niveau'      (Test-LogLine '10:42:07 [APP  ] Thème : sombre') $false
Test-Eq 'Test-LogLine erreur dans Warn'     (Test-LogLine '10:42:07 [ERROR] Échec') $true
$LogView.Level = 'All'; $LogView.Text = 'sfc'
Test-Eq 'Test-LogLine recherche casse'      (Test-LogLine '10:42:07 [OK   ] SFC terminé') $true
Test-Eq 'Test-LogLine recherche absente'    (Test-LogLine '10:42:07 [OK   ] DISM terminé') $false
Import-SrcFunction Measure-LogLine
$LogView = @{ Level = 'All'; Text = ''; App = $false }
$c = Measure-LogLine @('10:00:00 [ERROR] a', '10:00:01 [WARN ] b', '10:00:02 [APP  ] c', '10:00:03 [OK   ] d', '')
Test-Eq 'Measure-LogLine erreurs'          $c.E 1
Test-Eq 'Measure-LogLine avertissements'   $c.W 1
Test-Eq 'Measure-LogLine application'      $c.A 1
Test-Eq 'Measure-LogLine affichées'        $c.Shown 4
Import-SrcFunction Get-LogZoomValue
Test-Eq 'Zoom journal + 10 %'               (Get-LogZoomValue 1.1) 1.1
Test-Eq 'Zoom journal - 10 %'               (Get-LogZoomValue 0.9) 0.9
Test-Eq 'Zoom journal minimum'              (Get-LogZoomValue 0.6) 0.7
Test-Eq 'Zoom journal maximum'              (Get-LogZoomValue 2.3) 2

# ---------- débits réseau (moniteur d'activité) : séparateur décimal de la culture courante
Import-SrcFunction Format-Rate
$d = [Globalization.CultureInfo]::CurrentCulture.NumberFormat.NumberDecimalSeparator
Test-Eq 'Format-Rate o/s'                   (Format-Rate 785) '785 o/s'
Test-Eq 'Format-Rate Ko/s'                  (Format-Rate 1536) "1${d}5 Ko/s"
Test-Eq 'Format-Rate Mo/s'                  (Format-Rate (5.3 * 1MB)) "5${d}3 Mo/s"

# ---------- largeur réelle d'une icône PNG (favicon générique 16 px écarté, même agrandi au décodage)
Import-SrcFunction Get-PngWidth
$png = [IO.Path]::Combine($env:TEMP, 'olivm-test-png.png')
Add-Type -AssemblyName System.Drawing
$bmp = [Drawing.Bitmap]::new(16, 16); $bmp.Save($png, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
Test-Eq 'Get-PngWidth 16 px'                (Get-PngWidth $png) 16
[IO.File]::WriteAllText($png, 'pas une image')
Test-Eq 'Get-PngWidth autre format'         (Get-PngWidth $png) 0
Remove-Item -LiteralPath $png -Force
Test-Eq 'Get-PngWidth absent'               (Get-PngWidth $png) 0

# ---------- avancement réel des recherches (étapes + fraction mesurée)
Import-SrcFunction Get-JobProgress
$global:Sync = [hashtable]::Synchronized(@{}); $global:BgJobs = @{}
Test-Eq 'Get-JobProgress sans étape'        (Get-JobProgress 'Wu' 'Wu').Text 'préparation'
$Sync.WuStep = @{ Step = 2; Steps = 4; Label = 'recherche sur Microsoft Update'; Sub = -1 }
Test-Eq 'Get-JobProgress début étape 2/4'   (Get-JobProgress 'Wu' 'Wu').Pct 25
$Sync.WuStep = @{ Step = 4; Steps = 4; Label = 'analyse'; Sub = 50 }
Test-Eq 'Get-JobProgress étape 4/4 à 50 %'  (Get-JobProgress 'Wu' 'Wu').Pct 87
$Sync.WuStep = @{ Step = 4; Steps = 4; Label = 'analyse'; Sub = 100 }
Test-Eq 'Get-JobProgress plafonné à 99 %'   (Get-JobProgress 'Wu' 'Wu').Pct 99

# ---------- historique Windows Update (Diagnostic rapide) : fusion historique + journal, échecs encore valables
Import-SrcFunction Get-KB, Get-Plural, ConvertFrom-WuHistory, Get-WuFamily, Get-WuHistorySummary
function New-R([string]$T, [bool]$Ok, [double]$DaysAgo, [int64]$Code = 0) { @{ Date = [DateTime]::Now.AddDays(-$DaysAgo); Kb = (Get-KB $T); Title = $T; Ok = $Ok; Code = $Code; Src = 'test' } }
$lcuNov = '2026-11 Cumulative Update for Windows 11 Version 26H2 for x64-based Systems (KB5132061)'
$lcuOct = '2026-10 Cumulative Update for Windows 11 Version 26H2 for x64-based Systems (KB5120001)'
$net    = '2026-11 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Windows 11 (KB5099999)'
$r = Get-WuHistorySummary @((New-R $lcuNov $true 3), (New-R $lcuNov $false 3.2 0x800F0922L), (New-R $net $false 5 0x80073712L), (New-R $net $false 6 0x80073712L))
Test-Eq 'Historique : dernière KB installée'                  $r.Ok[0].Kb 'KB5132061'
Test-Eq 'Historique : échec corrigé ensuite ignoré'           $r.Fail.Kb 'KB5099999'
Test-Eq 'Historique : 2 tentatives comptées'                  $r.Fail.Attempts 2
Test-Eq 'Historique : code conservé'                          ('0x{0:X8}' -f $r.Fail.Code) '0x80073712'
$r = Get-WuHistorySummary @((New-R $lcuNov $true 2), (New-R $lcuOct $false 30 0x800F0922L))
Test-Eq 'Historique : échec remplacé par une version plus récente' ($null -eq $r.Fail) $true
$r = Get-WuHistorySummary @((New-R $net $false 4 0x80073712L)) @('KB5099999')
Test-Eq 'Historique : KB présente dans les correctifs installés'   ($null -eq $r.Fail) $true
Test-Eq 'Get-WuFamily ignore date, KB et version'             (Get-WuFamily $lcuNov) (Get-WuFamily $lcuOct)
$h = @([pscustomobject]@{ Operation = 1; ResultCode = 4; HResult = -2146498270; Title = $lcuNov; Date = [DateTime]::UtcNow },
       [pscustomobject]@{ Operation = 1; ResultCode = 2; HResult = 0; Title = 'Security Intelligence Update - KB2267602 (Version 1.1)'; Date = [DateTime]::UtcNow })
$c = @(ConvertFrom-WuHistory $h)
Test-Eq 'ConvertFrom-WuHistory : Defender écarté'             $c.Count 1
Test-Eq 'ConvertFrom-WuHistory : HRESULT négatif converti'    ('0x{0:X8}' -f $c[0].Code) '0x800F0922'

# ---------- avancement de l'analyse d'espace disque
Import-SrcFunction Format-SizeUi, Get-TreeScanProgress
Test-Eq 'Format-SizeUi zéro'                  (Format-SizeUi 0) 'vide'
Test-Eq 'Format-SizeUi zéro personnalisé'     (Format-SizeUi 0 'plein') 'plein'
Test-Eq 'Espace disque : début de lecture'    (Get-TreeScanProgress 0 0 0 0).Text 'Lecture en cours'
Import-SrcFunction Format-Size
Test-Eq 'Format-Size zéro'                    (Format-Size 0) 'néant'
Test-Eq 'Format-Size sous 1 Ko'               (Format-Size 300) '300 o'
Test-Eq 'Format-Size 9,7 Mo'                  ((Format-Size 10171187) -replace '[.,]', ',') '9,7 Mo'
Test-Eq 'Espace disque : lecteur à 50 %'        (Get-TreeScanProgress 50GB 100GB 3 10).Pct 50
Test-Eq 'Espace disque : lecteur plafonné 99 %' (Get-TreeScanProgress 120GB 100GB 3 10).Pct 99
Test-Eq 'Espace disque : dossier 3 sur 12'      (Get-TreeScanProgress 1GB 0 3 12).Pct 25
Test-Eq 'Espace disque : libellé dossier'       (Get-TreeScanProgress 1GB 0 3 12).Text '3 dossiers sur 12'
Test-Eq 'Espace disque : dossier vide'          (Get-TreeScanProgress 0 0 0 0).Pct 0

# ---------- mise à jour des logiciels : lecture de la sortie de winget, état affiché
Import-SrcFunction ConvertFrom-WingetLine, Get-SoftItemText, Format-WingetCode, Get-SoftDownloadByte, Format-SizeUi
# recherche du fichier en cours de téléchargement (tâche de fond) : sans objet ici
function global:Start-BgJob { $null = $args }
Test-Eq 'winget : téléchargement MB'            (ConvertFrom-WingetLine '  ██████▒▒▒▒  12.0 MB / 48.0 MB').Pct 25
Test-Eq 'winget : téléchargement Mo (fr)'       (ConvertFrom-WingetLine '24,0 Mo / 48,0 Mo').Pct 50
Test-Eq 'winget : étape téléchargement'         (ConvertFrom-WingetLine '1.5 KB / 3 KB').Phase 'téléchargement'
Test-Eq 'winget : pourcentage seul'             (ConvertFrom-WingetLine '87%').Pct 87
Test-Eq 'winget : hachage vérifié'              (ConvertFrom-WingetLine 'Successfully verified installer hash').Phase 'vérification'
Test-Eq 'winget : installation (en)'            (ConvertFrom-WingetLine 'Starting package install...').Phase 'installation'
Test-Eq 'winget : installation (fr)'            (ConvertFrom-WingetLine 'Démarrage de l''installation du package...').Phase 'installation'
Test-Eq 'winget : installation accents perdus' (ConvertFrom-WingetLine 'DÃ©marrage de lâ€™installation du package...').Phase 'installation'
Test-Eq 'winget : installation terminée'        (ConvertFrom-WingetLine 'Successfully installed').Pct 100
Test-Eq 'winget : installé correctement (fr)'   (ConvertFrom-WingetLine 'Installé correctement').Pct 100
Test-Eq 'winget : barre MSIX 42 %'              (ConvertFrom-WingetLine '▒▒▒▒  42%').Pct 42
Test-Eq 'winget : ligne sans avancement'        ($null -eq (ConvertFrom-WingetLine 'Found Google Chrome [Google.Chrome] Version 157.0')) $true
Test-Eq 'État : téléchargement 42 %'            (Get-SoftItemText @{ State = 'run'; Phase = 'téléchargement'; Pct = 42 }).Text 'téléchargement 42 %'
Test-Eq 'État : échec code winget'              (Get-SoftItemText @{ State = 'fail'; Code = -1978335189 }).Text 'échec (0x8A15002B)'
Test-Eq 'État : installation 42 %'             (Get-SoftItemText @{ State = 'run'; Phase = 'installation'; Pct = 42 }).Text 'installation 42 %'
Test-Eq 'État : installation sans progression' (Get-SoftItemText @{ State = 'run'; Phase = 'installation'; Pct = -1 }).Text 'installation  0:00'
Test-Eq 'État : en attente'                     (Get-SoftItemText @{ State = 'wait' }).Text 'en attente'

Remove-Item function:global:Start-BgJob

# ---------- erreurs winget copiables, pourcentages non nuls
Import-SrcFunction Format-SoftError, Get-SoftErrorText, Format-Pct, Format-SoftHistLine, Format-SoftAppLine
$global:WingetErr = Get-SrcValue 'WingetErr'
Test-Eq 'Format-WingetCode négatif'            (Format-WingetCode -1978334975) '0x8A150101'
$Sync.SoftRun = @{ Items = @{ 'Notepad++.Notepad++' = @{ State = 'fail'; Code = -1978334975; Name = 'Notepad++'; From = '8.9.8.1'; To = '8.9.9.1'; End = [DateTime]'2026-11-16 14:02'; Out = @('Installer failed with exit code: 1') } } }
$et = Get-SoftErrorText 'Notepad++.Notepad++'
Test-Eq 'Erreur : code et signification'      ($et -match 'INSTALL_PACKAGE_IN_USE\) - le logiciel est ouvert') $true
Test-Eq 'Erreur : sortie winget incluse'       ($et -match 'Installer failed with exit code: 1') $true
Test-Eq 'Erreur : versions'                    ($et -match '8\.9\.8\.1 > 8\.9\.9\.1') $true
$hh = [pscustomobject]@{ Date = '2026-11-16T13:58:00'; Name = 'Microsoft Visual C++ v14 Redistributable (x64)'; Id = 'Microsoft.VCRedist.2015+.x64'; From = '14.50.35719.0'; To = '14.52.37029.0'; Ok = $false; Code = 1; User = 'utilisateur'; Computer = 'PC1'; Out = @('Installer failed with exit code: 1') }
Test-Eq 'Historique : erreur code installeur'  ((Format-SoftError $hh) -match '0x00000001 \(code de sortie de l''installeur') $true
Test-Eq 'Historique : ligne copiée'            (Format-SoftHistLine $hh) '16/11/2026 13:58  ·  Microsoft Visual C++ v14 Redistributable (x64) (Microsoft.VCRedist.2015+.x64)  ·  14.50.35719.0 > 14.52.37029.0  ·  échec (0x00000001)  ·  utilisateur'
Test-Eq 'Liste : ligne copiée'                 (Format-SoftAppLine @{ Name = 'Notepad++'; Id = 'Notepad++.Notepad++'; From = '8.9.8.1'; To = '8.9.9.1'; SrcLabel = 'winget' }) 'Notepad++ (Notepad++.Notepad++)  ·  installée 8.9.8.1  ·  disponible 8.9.9.1  ·  winget'
Test-Eq 'Format-Pct 0 masqué'                  (Format-Pct 0) ''
Test-Eq 'Format-Pct 42'                        (Format-Pct 42) '42 %  ·  '
Test-Eq 'État : téléchargement à 0 % masqué'   (Get-SoftItemText @{ State = 'run'; Phase = 'téléchargement'; Pct = 0 }).Text 'téléchargement...'

# ---------- installation des mises à jour constructeur : état affiché
Import-SrcFunction Get-OemItemText
Test-Eq 'Constructeur : installation 35 %'      (Get-OemItemText @{ State = 'run'; Phase = 'installation'; Pct = 35 }).Text 'installation 35 %'
Test-Eq 'Constructeur : outil Lenovo sans %'    (Get-OemItemText @{ State = 'run'; Phase = 'téléchargement et installation'; Pct = -1 }).Text 'téléchargement et installation...'
Test-Eq 'Constructeur : installé + redémarrage' (Get-OemItemText @{ State = 'ok'; Phase = 'redémarrage requis' }).Text 'installé, redémarrage requis'
Test-Eq 'Constructeur : échec HRESULT'          (Get-OemItemText @{ State = 'fail'; Code = 2149842967L }).Text 'échec (0x80240017)'
Test-Eq 'Constructeur : plus proposé'           (Get-OemItemText @{ State = 'skip'; Phase = 'plus proposé' }).Text 'déjà à jour (plus proposé)'

# ---------- journal filtrable
Import-SrcFunction Test-LogLine
$global:LogView = @{ Level = 'All'; Text = '' }
$le = '10:02:11 [ERROR] DISM : échec 0x800F081F'; $lw = '10:02:12 [WARN ] Redémarrage requis'; $li = '10:02:13 [INFO ] Analyse terminée'
Test-Eq 'Journal : tout'                       (@($le, $lw, $li | Where-Object { Test-LogLine $_ }).Count) 3
$LogView.Level = 'Warn'; Test-Eq 'Journal : avertissements + erreurs' (@($le, $lw, $li | Where-Object { Test-LogLine $_ }).Count) 2
$LogView.Level = 'Err';  Test-Eq 'Journal : erreurs seules'           (@($le, $lw, $li | Where-Object { Test-LogLine $_ }).Count) 1
$LogView.Level = 'All'; $LogView.Text = 'dism'; Test-Eq 'Journal : texte sans casse' (@($le, $lw, $li | Where-Object { Test-LogLine $_ }).Count) 1

# ---------- valeurs SMBIOS par défaut (n° de série, modèle)
$junk = Get-SrcValue 'SmbJunk'
foreach ($v in 'To be filled by O.E.M.', 'Default string', 'System Product Name', '0000000', '') { Test-Eq "SmbJunk « $v » écarté" ($v -match $junk) $true }
foreach ($v in '07C9123_N31E142228', 'MS-7C91', 'PF3ABCDE') { Test-Eq "SmbJunk « $v » conservé" ($v -match $junk) $false }

# ---------- droits du dossier C:\ProgramData\Oliv_Maintenance (Test-AclSafe : même règle que le lanceur)
foreach ($v in 'SidAdmins', 'SidSystem') { Set-Variable -Name $v -Value (Get-SrcValue $v) -Scope Global }
Import-SrcFunction 'Test-AclSafe'
function New-AclRule($Sid, $Rights, $Allow = $true) { @{ Sid = $Sid; Allow = $Allow; Rights = [int64]$Rights } }
$okRules = @((New-AclRule 'S-1-5-32-544' 0x1F01FF), (New-AclRule 'S-1-5-18' 0x1F01FF), (New-AclRule 'S-1-5-32-545' 0x1200A9))
Test-Eq 'ACL conforme'                                   (Test-AclSafe $true  'S-1-5-32-544' $okRules) $true
Test-Eq 'ACL héritée de ProgramData'                     (Test-AclSafe $false 'S-1-5-32-544' $okRules) $false
Test-Eq 'ACL propriétaire utilisateur'                   (Test-AclSafe $true  'S-1-5-21-1-2-3-1001' $okRules) $false
Test-Eq 'ACL Utilisateurs création de fichiers (WD,AD)'  (Test-AclSafe $true  'S-1-5-18' ($okRules + (New-AclRule 'S-1-5-32-545' 0x116))) $false
Test-Eq 'ACL CREATOR OWNER GENERIC_ALL'                  (Test-AclSafe $true  'S-1-5-32-544' ($okRules + (New-AclRule 'S-1-3-0' 0x10000000))) $false
Test-Eq 'ACL GENERIC_READ seul accepté'                  (Test-AclSafe $true  'S-1-5-32-544' ($okRules + (New-AclRule 'S-1-5-11' ([int64][int]-2147483648)))) $true
Test-Eq 'ACL refus en écriture accepté'                  (Test-AclSafe $true  'S-1-5-32-544' ($okRules + (New-AclRule 'S-1-1-0' 0x1F01FF $false))) $true

# ---------- fenêtre Logiciels : intitulé de la 4e colonne
Import-SrcFunction 'Get-SoftColTitle'
Test-Eq 'Colonne Logiciels : historique'      (Get-SoftColTitle $true $true) 'RÉSULTAT'
Test-Eq 'Colonne Logiciels : mise à jour'     (Get-SoftColTitle $false $true) 'ÉTAT'
Test-Eq 'Colonne Logiciels : inventaire'      (Get-SoftColTitle $false $false) 'SOURCE'

# ---------- analyseur d'espace disque : catégorie (couleur) d'un élément, éclaircissement des couleurs
Import-SrcFunction 'Get-TreeCategory', 'Get-LightHex'
Test-Eq 'Espace : Windows'                    (Get-TreeCategory @('Windows') $true $false) 'Sys'
Test-Eq 'Espace : sous-dossier de Windows'    (Get-TreeCategory @('System32', 'Windows') $true $false) 'Sys'
Test-Eq 'Espace : pagefile.sys'               (Get-TreeCategory @('pagefile.sys') $false $false) 'Sys'
Test-Eq 'Espace : Program Files (x86)'        (Get-TreeCategory @('Program Files (x86)') $true $false) 'Prog'
Test-Eq 'Espace : profil utilisateur'         (Get-TreeCategory @('jean', 'Users') $true $false) 'User'
Test-Eq 'Espace : Users\x\...\Windows'      (Get-TreeCategory @('Windows', 'Microsoft', 'Local', 'AppData', 'jean', 'Users') $true $false) 'User'
Test-Eq 'Espace : Temp du profil'             (Get-TreeCategory @('Temp', 'Local', 'AppData', 'jean', 'Users') $true $false) 'Recov'
Test-Eq 'Espace : dossier temp à la racine'   (Get-TreeCategory @('temp') $true $false) 'Recov'
Test-Eq 'Espace : autre dossier'              (Get-TreeCategory @('NTlite') $true $false) 'Data'
Test-Eq 'Espace : fichier'                    (Get-TreeCategory @('install.wim', 'NTlite') $false $false) 'File'
Test-Eq 'Espace : éléments regroupés'         (Get-TreeCategory @('12 autres éléments') $false $true) 'More'
Test-Eq 'Espace : non analysé'                (Get-TreeCategory @('Non analysé (fichiers système)') $false $true) 'Unk'
Test-Eq 'Couleur éclaircie 0 %'               (Get-LightHex '#5B6B82' 0) '#5B6B82'
Test-Eq 'Couleur éclaircie 100 %'             (Get-LightHex '#5B6B82' 1) '#FFFFFF'

# ---------- journal de session : tâches terminées seules, avec leur résultat, et espace libéré
Import-SrcFunction 'Get-RunEvent', 'Format-SizeUi'
$global:Sync = @{ Selected = @('DismRestore', 'Sfc', 'ChkBoot'); TaskIdx = 2; TaskPct = 37.6; TaskStart = [DateTime]::Today.AddHours(10); ChildName = 'SFC'; Cancel = $false; RunStart = [DateTime]::Today.AddHours(9)
    Labels = @{ DismRestore = 'Réparation DISM'; Sfc = 'Réparation SFC'; ChkBoot = 'CHKDSK' }
    TaskResults = @(@{ Id = 'DismRestore'; Label = 'Réparation DISM'; Start = [DateTime]::Today.AddHours(9); Err = 0; Warn = 0; Cancel = $false; Last = 'ok' }, @{ Id = 'Sfc'; Label = 'Réparation SFC'; Start = [DateTime]::Today.AddHours(10); Err = 2; Warn = 0; Cancel = $false; Last = '' }); WuInstalled = @(); SpaceGain = $null }
$re = @(Get-RunEvent)
Test-Eq 'Journal de session : tâches terminées seules' $re.Count 2
Test-Eq 'Journal de session : tâche réussie'     $re[0].Result 'terminé'
Test-Eq 'Journal de session : tâche en erreur'   ('{0}|{1}' -f $re[1].Result, $re[1].Level) '2 erreurs|error'
$global:Sync = $null

# ---------- liens (jonctions) : détectés et supprimés sans suivre leur cible (dossier de l'application, nettoyage)
Import-SrcFunction 'Test-PathLink', 'Remove-PathLink', 'Remove-DirLink', 'Test-CleanLinkPath'
$lk = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N'))
$lkT = Join-Path $lk 'cible'; $lkR = Join-Path $lk 'app'
[void][IO.Directory]::CreateDirectory((Join-Path $lkT 'sous')); [void][IO.Directory]::CreateDirectory((Join-Path $lkR 'reel'))
[IO.File]::WriteAllText((Join-Path $lkT 'garder.txt'), 'x')
& cmd.exe /d /c mklink /J (Join-Path $lkR 'lien') $lkT | Out-Null
& cmd.exe /d /c mklink /J (Join-Path $lkR 'reel\lien2') $lkT | Out-Null
try {
    Test-Eq 'Lien : jonction détectée'             (Test-PathLink (Join-Path $lkR 'lien')) $true
    Test-Eq 'Lien : dossier réel'                  (Test-PathLink (Join-Path $lkR 'reel')) $false
    Test-Eq 'Lien : chemin absent'                 (Test-PathLink (Join-Path $lkR 'absent')) $false
    Test-Eq 'Nettoyage : cible réelle acceptée'    (Test-CleanLinkPath (Join-Path $lkR 'reel')) $false
    Test-Eq 'Nettoyage : jonction refusée'         (Test-CleanLinkPath (Join-Path $lkR 'reel\lien2')) $true
    Test-Eq 'Nettoyage : dossier sous jonction'    (Test-CleanLinkPath (Join-Path $lkR 'lien\sous')) $true
    Test-Eq 'Liens : premier niveau seulement'     (Remove-DirLink $lkR) 1
    Test-Eq 'Liens : lien profond conservé'        (Test-PathLink (Join-Path $lkR 'reel\lien2')) $true
    Test-Eq 'Liens : toute profondeur'             (Remove-DirLink $lkR -Deep) 1
    Test-Eq 'Liens : cible intacte'                ([IO.File]::Exists((Join-Path $lkT 'garder.txt'))) $true
    & cmd.exe /d /c mklink /J (Join-Path $lk 'racine-lien') $lkT | Out-Null
    Remove-PathLink (Join-Path $lk 'racine-lien')
    Test-Eq 'Lien à la place du dossier : retiré'  ([IO.Directory]::Exists((Join-Path $lk 'racine-lien'))) $false
    Test-Eq 'Lien à la place du dossier : cible'   ([IO.File]::Exists((Join-Path $lkT 'garder.txt'))) $true
} finally { try { [void](Remove-DirLink $lk -Deep); [IO.Directory]::Delete($lk, $true) } catch { $null = $_ } }

# ---------- Wi-Fi : noms que netsh interprète (« * » = tous les profils) refusés
Import-SrcFunction 'Test-WifiNameSafe'
Test-Eq 'Wi-Fi : nom ordinaire'               (Test-WifiNameSafe 'Livebox-1234') $true
Test-Eq 'Wi-Fi : nom accentué et espaces'     (Test-WifiNameSafe 'Café de la gare') $true
Test-Eq 'Wi-Fi : étoile refusée'              (Test-WifiNameSafe '*') $false
Test-Eq 'Wi-Fi : guillemet refusé'            (Test-WifiNameSafe 'a"b') $false
Test-Eq 'Wi-Fi : nom vide refusé'             (Test-WifiNameSafe ' ') $false

# ---------- entrée de désinstallation : clé du profil (HKCU) signalée, sa commande n'est pas lancée en administrateur
Import-SrcFunction 'Get-SoftArpKey'
function global:Get-SoftLocalId($App) { $App.Id }
function global:Open-RegKey([string]$Path) { if ($Path -like '*\Uninstall\Foo') { [pscustomobject]@{ P = $Path } } else { $null } }
Test-Eq 'Désinstallation : entrée HKCU'       (Get-SoftArpKey @{ Id = 'ARP\User\X64\Foo'; Name = 'Foo' }).User $true
Test-Eq 'Désinstallation : entrée HKLM'       (Get-SoftArpKey @{ Id = 'ARP\Machine\X64\Foo'; Name = 'Foo' }).User $false
Remove-Item function:global:Get-SoftLocalId, function:global:Open-RegKey

# ---------- exe stable : copié seulement si son empreinte est celle calculée par le lanceur
Import-SrcFunction 'Get-FileSha256', 'Sync-StableExe'
function global:Write-FileLog([string]$Message, [string]$Level) { $null = $Message, $Level }
$sx = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($sx)
$StableExe = Join-Path $sx 'stable.exe'; $AppDirSafe = $true; $curExe = Join-Path $sx 'telecharge.exe'
$oldExe = $env:_OLIVM_EXE; $oldSha = $env:_OLIVM_EXE_SHA256
try {
    [IO.File]::WriteAllText($curExe, 'version lancée'); $env:_OLIVM_EXE = $curExe
    $env:_OLIVM_EXE_SHA256 = (Get-FileHash -LiteralPath $curExe -Algorithm SHA256).Hash
    Test-Eq 'Exe stable : copie conforme'          (Sync-StableExe) $true
    Test-Eq 'Exe stable : contenu copié'           ([IO.File]::ReadAllText($StableExe)) 'version lancée'
    [IO.File]::WriteAllText($curExe, 'remplacé après le lancement')
    [void](Sync-StableExe)
    Test-Eq 'Exe stable : exe remplacé refusé'     ([IO.File]::ReadAllText($StableExe)) 'version lancée'
    Test-Eq 'Exe stable : aucun fichier temporaire' @(Get-ChildItem -LiteralPath $sx -Filter '*.tmp').Count 0
    $env:_OLIVM_EXE_SHA256 = ''; [IO.File]::Delete($StableExe)
    Test-Eq 'Exe stable : empreinte absente'       (Sync-StableExe) $false
} finally {
    $env:_OLIVM_EXE = $oldExe; $env:_OLIVM_EXE_SHA256 = $oldSha
    try { [IO.Directory]::Delete($sx, $true) } catch { $null = $_ }
}

# ---------- écriture atomique et lecture des fichiers d'état (version précédente .bak, fichier illisible jamais écrasé)
Import-SrcFunction 'Write-FileAtomic', 'Read-JsonState', 'Read-LastRunState', 'Get-LastRun', 'Save-LastRun'
$wf = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($wf)
try {
    $af = Join-Path $wf 'etat.json'
    Write-FileAtomic $af 'un'
    Test-Eq 'Écriture atomique : création'         ([IO.File]::ReadAllText($af)) 'un'
    Write-FileAtomic $af 'deux'
    Test-Eq 'Écriture atomique : remplacement'     ([IO.File]::ReadAllText($af)) 'deux'
    Test-Eq 'Écriture atomique : version .bak'     ([IO.File]::ReadAllText("$af.bak")) 'un'
    Test-Eq 'Écriture atomique : pas de .tmp'      ([IO.File]::Exists("$af.tmp")) $false
    $nb = Join-Path $wf 'sans-bak.txt'; Write-FileAtomic $nb 'a' -NoBackup; Write-FileAtomic $nb 'b' -NoBackup
    Test-Eq 'Écriture atomique : -NoBackup'        ([IO.File]::Exists("$nb.bak")) $false
    Test-Eq 'Écriture atomique : encodage ANSI'    ([IO.File]::ReadAllText($nb, [Text.Encoding]::Default)) 'b'
    # lecture : absent, tableau JSON (piège 5.1 : un seul objet), fichier corrompu relu depuis .bak, aucun lisible
    $js = Join-Path $wf 'attente.json'
    $r0 = Read-JsonState $js 'test'
    Test-Eq 'État JSON : fichier absent (Ok)'      $r0.Ok $true
    Write-FileAtomic $js '[{"Key":"A"},{"Key":"B"}]'
    $r1 = Read-JsonState $js 'test'
    Test-Eq 'État JSON : tableau de 2 entrées'     @($r1.Data).Count 2
    Test-Eq 'État JSON : 2e entrée'                @($r1.Data)[1].Key 'B'
    Write-FileAtomic $js '[{"Key":"A"},{"Key":"B"},{"Key":"C"}]'
    [IO.File]::WriteAllText($js, '[{"Key":"A"},{"Ke')
    $r2 = Read-JsonState $js 'test'
    Test-Eq 'État JSON : corrompu, .bak relu'      ($r2.Ok -and @($r2.Data).Count -eq 2 -and $r2.From -like '*.bak') $true
    Test-Eq 'État JSON : copie .illisible'         ([IO.File]::Exists("$js.illisible")) $true
    [IO.File]::WriteAllText("$js.bak", '{oups')
    Test-Eq 'État JSON : rien de lisible'          (Read-JsonState $js 'test').Ok $false
    # dernières exécutions : fichier illisible jamais réécrit avec la seule nouvelle date
    $LastRunFile = Join-Path $wf 'dernieres-actions.json'
    Save-LastRun 'Optimize' 'ok'; Save-LastRun 'NetReset' 'ok'
    Test-Eq 'Derniers passages : 2 dates'          (Get-LastRun).Count 2
    [IO.File]::WriteAllText($LastRunFile, '{"Optimize":{"Ti'); [IO.File]::WriteAllText("$LastRunFile.bak", 'x')
    Save-LastRun 'TimeSync' 'ok'
    Test-Eq 'Derniers passages : illisible gardé'  ([IO.File]::ReadAllText($LastRunFile)) '{"Optimize":{"Ti'
} finally { try { [IO.Directory]::Delete($wf, $true) } catch { $null = $_ } }

# ---------- fichier hosts : lecture impossible = erreur, jamais un contenu vide (réécriture avec la seule nouvelle entrée)
Import-SrcFunction 'Read-HostsFile'
$HostsFile = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-hosts-' + [guid]::NewGuid().ToString('N'))
Test-Eq 'Hosts : fichier absent = vide'       (Read-HostsFile) ''
[IO.File]::WriteAllText($HostsFile, "127.0.0.1`tnas.maison")
$lockFs = [IO.File]::Open($HostsFile, 'Open', 'ReadWrite', 'None')
try { $hr = 'lu'; try { [void](Read-HostsFile) } catch { $hr = 'erreur' }; Test-Eq 'Hosts : fichier verrouillé = erreur' $hr 'erreur' }
finally { $lockFs.Dispose(); [IO.File]::Delete($HostsFile) }

# ---------- analyseur d'espace disque : fichiers de démarrage protégés sur tout lecteur
Import-SrcFunction 'Test-TreeProtected'
Test-Eq 'Protégé : C:\bootmgr'                (Test-TreeProtected "$env:SystemDrive\bootmgr") $true
Test-Eq 'Protégé : BOOTNXT'                   (Test-TreeProtected "$env:SystemDrive\BOOTNXT") $true
Test-Eq 'Protégé : D:\EFI'                    (Test-TreeProtected 'D:\EFI') $true
Test-Eq 'Protégé : $WinREAgent'               (Test-TreeProtected "$env:SystemDrive\`$WinREAgent") $true
Test-Eq 'Non protégé : dossier de données'    (Test-TreeProtected 'D:\Photos\EFI') $false

# ---------- inventaire des logiciels relu du fichier (PSCustomObject) : réenregistré après une modification (B1)
Import-SrcFunction 'ConvertTo-StateTable', 'Save-SoftInventory'
$si = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($si)
try {
    $SoftFile = Join-Path $si 'logiciels.json'
    $Sync = @{ WgResult = @{ Stamp = [DateTime]'2026-11-20 10:00'; Apps = @(@{ Id = 'A'; From = '1.0'; To = '2.0' }, @{ Id = 'B'; From = '3.0'; To = $null }) } }
    Save-SoftInventory
    Test-Eq 'Inventaire : enregistré (table)'      ([IO.File]::Exists($SoftFile)) $true
    # comme au démarrage (87c) : inventaire relu du fichier, puis logiciel A mis à jour et B désinstallé
    $Sync.WgResult = Get-Content -LiteralPath $SoftFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Test-Eq 'Inventaire relu : objet, pas une table' ($Sync.WgResult -is [hashtable]) $false
    foreach ($a in @($Sync.WgResult.Apps | Where-Object { $_.Id -eq 'A' })) { $a.From = '2.0'; $a.To = $null }
    $Sync.WgResult.Apps = @($Sync.WgResult.Apps | Where-Object { $_.Id -ne 'B' })
    Save-SoftInventory
    $back = Get-Content -LiteralPath $SoftFile -Raw -Encoding UTF8 | ConvertFrom-Json
    Test-Eq 'Inventaire relu : réenregistré'       (@($back.Apps).Count) 1
    Test-Eq 'Inventaire relu : version reportée'   (@($back.Apps)[0].From) '2.0'
    Test-Eq 'Inventaire relu : date conservée'     ([DateTime]$back.Stamp).ToString('yyyy-MM-dd HH:mm') '2026-11-20 10:00'
    Test-Eq 'Table d''état : copie d''une table'    (ConvertTo-StateTable @{ X = 1 }).X 1
    Test-Eq 'Table d''état : objet vide'            (ConvertTo-StateTable $null).Count 0
} finally { $Sync = $null; try { [IO.Directory]::Delete($si, $true) } catch { $null = $_ } }

# ---------- minuteur : tâches de fond relevées aussi quand la fenêtre est réduite (B2)
Import-SrcFunction 'Test-BgJobTick'
Test-Eq 'Minuteur au repos : tâches relevées'  @(1..8 | Where-Object { $_ % 4 -eq 0 } | Where-Object { Test-BgJobTick $_ $true }).Count 2
Test-Eq 'Minuteur actif : 1 passage sur 4'     @(1..8 | Where-Object { Test-BgJobTick $_ $false }).Count 2

# ---------- SMART ATA : 32 bits de poids faible (0xFFFFFFFF vaut -1 sous Windows PowerShell 5.1) (B6)
Import-SrcFunction 'Get-SmartLow'
Test-Eq 'SMART : octets hauts ignorés'         (Get-SmartLow ([uint64]0x123400000064)) 100
Test-Eq 'SMART : valeur simple'                (Get-SmartLow 5) 5
Test-Eq 'SMART : 32 bits pleins'               (Get-SmartLow ([uint64]4294967295)) 4294967295
Test-Eq 'SMART : absent'                       ($null -eq (Get-SmartLow $null)) $true

# ---------- libellé des boutons de copie : genre et nombre (B7)
Import-SrcFunction 'Get-CopyDone'
Test-Eq 'Copie : les lignes'                   (Get-CopyDone 'Copier les lignes') 'Lignes copiées'
Test-Eq 'Copie : les 3 erreurs'                (Get-CopyDone 'Copier les 3 erreurs') 'Erreurs copiées'
Test-Eq 'Copie : le nom'                       (Get-CopyDone 'Copier le nom') 'Nom copié'
Test-Eq 'Copie : la version'                   (Get-CopyDone 'Copier la version') 'Version copiée'
Test-Eq 'Copie : l''adresse'                   (Get-CopyDone 'Copier l''adresse') 'Adresse copiée'
Test-Eq 'Copie : les identifiants'             (Get-CopyDone 'Copier les identifiants') 'Identifiants copiés'

# ---------- modules chargés seulement depuis Windows et Program Files, Windows en premier (S15)
Import-SrcFunction 'Get-SafeModulePath'
$mpIn = "C:\Users\bob\Documents\WindowsPowerShell\Modules;%ProgramFiles%\WindowsPowerShell\Modules;$env:windir\system32\WindowsPowerShell\v1.0\Modules;D:\Outils\Modules;"
Test-Eq 'Modules : dossiers réservés, ordre'    (Get-SafeModulePath $mpIn) "$env:windir\system32\WindowsPowerShell\v1.0\Modules;$env:ProgramFiles\WindowsPowerShell\Modules"
Test-Eq 'Modules : profil seul -> vide'         (Get-SafeModulePath 'C:\Users\bob\Documents\WindowsPowerShell\Modules') ''

# ---------- dossier d'installation lu dans HKCU : retenu seulement dans le profil (S17)
Import-SrcFunction 'Test-SoftDirInProfile'
$UserProfilePath = 'C:\Users\bob'
Test-Eq 'Profil : dossier du profil'           (Test-SoftDirInProfile 'C:\Users\bob\AppData\Local\Discord') $true
Test-Eq 'Profil : Program Files refusé'        (Test-SoftDirInProfile 'C:\Program Files\Antivirus') $false
Test-Eq 'Profil : autre profil au nom proche'  (Test-SoftDirInProfile 'C:\Users\bobby\Outil') $false
$UserProfilePath = $null

# ---------- pages web : adresses https seulement (S18)
Import-SrcFunction 'Open-WebPage'
foreach ($bad in 'file:///C:/Windows/System32/calc.exe', 'http://exemple.com', 'https://a b') {
    $wr = 'ouverte'; try { Open-WebPage $bad } catch { $wr = 'refusée' }; Test-Eq "Page web : $bad refusée" $wr 'refusée'
}

# ---------- objets nommés de l'instance : droits réservés aux Administrateurs et à SYSTEM (S12)
Import-SrcFunction 'New-AppSyncObject'
$snm = 'Local\olivm-test-' + [guid]::NewGuid().ToString('N')
$smx = New-AppSyncObject $snm; $sev = New-AppSyncObject ($snm + '-ev') -Signal
try {
    $sids = { param($o) (@($o.GetAccessControl().GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) | ForEach-Object { $_.IdentityReference.Value } | Sort-Object) -join ',') }
    Test-Eq 'Verrou d''instance : droits'          (& $sids $smx) 'S-1-5-18,S-1-5-32-544'
    Test-Eq 'Événement : droits'                  (& $sids $sev) 'S-1-5-18,S-1-5-32-544'
    Test-Eq 'Événement : type'                    ($sev -is [Threading.EventWaitHandle]) $true
} finally { $smx.Dispose(); $sev.Dispose() }

# ---------- relance administrateur du .cmd : script exécuté seulement s'il n'a pas changé ; chemin avec apostrophe
# typographique, espace et $ (S13, B38)
Import-SrcFunction 'Get-RelaunchCommand'
$rl = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N') + '\l' + [char]0x2019 + 'outil $x')
[void][IO.Directory]::CreateDirectory($rl)
try {
    $rlOut = Join-Path $rl 'sortie.txt'; $rlScript = Join-Path $rl 'Oliv_Maintenance.cmd'
    [IO.File]::WriteAllText($rlScript, ("[IO.File]::WriteAllText('{0}', 'exécuté ' + `$global:_OlivMScriptPath.Length)" -f ($rlOut -replace ("['" + [char]0x2019 + ']'), '$0$0')), [Text.UTF8Encoding]::new($false))
    $rlp = Start-Process -FilePath "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList (Get-RelaunchCommand $rlScript) -WindowStyle Hidden -PassThru -Wait
    Test-Eq 'Relance : script inchangé exécuté'    $(if ([IO.File]::Exists($rlOut)) { [IO.File]::ReadAllText($rlOut) } else { "absent (code $($rlp.ExitCode))" }) ('exécuté ' + $rlScript.Length)
} finally { try { [IO.Directory]::Delete((Split-Path $rl), $true) } catch { $null = $_ } }

# ---------- taille d'un dossier en code natif (nettoyage, sauvegarde, détail d'une application) : sous-dossiers compris
if (Test-NativeType 'DirSize' 'Taille de dossier native') {
    $dz = Join-Path ([IO.Path]::GetTempPath()) ('olivm-dz-' + [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory("$dz\a\b")
        [IO.File]::WriteAllBytes("$dz\1.bin", [byte[]]::new(1000)); [IO.File]::WriteAllBytes("$dz\a\2.bin", [byte[]]::new(2500)); [IO.File]::WriteAllBytes("$dz\a\b\3.bin", [byte[]]::new(70))
        $m = [_OlivM.DirSize]::Measure($dz, $false)
        Test-Eq 'DirSize : octets, plus gros, nombre'   ('{0}|{1}|{2}' -f $m[0], $m[1], $m[2]) '3570|2500|3'
        Test-Eq 'DirSize : chemin avec \ final'         ([_OlivM.DirSize]::Measure("$dz\", $false)[0]) 3570
        Test-Eq 'DirSize : dossier absent = 0'          ([_OlivM.DirSize]::Measure("$dz\absent", $false)[0]) 0
    } finally { try { [IO.Directory]::Delete($dz, $true) } catch { $null = $_ } }
}

# ---------- suppressions et copies par handle dans un dossier modifiable (B-03, F-01, I-03) : code natif _OlivM.SafeFs
if (Test-NativeType 'SafeFs' 'Suppressions et copies par handle (B-03, F-01, I-03)') {
    Test-Eq 'SafeFs : dossier sous la racine'      ([_OlivM.SafeFs]::Under('C:\Users\Jean\AppData\Local\Temp\x', 'C:\Users\Jean\AppData\Local\Temp')) $true
    Test-Eq 'SafeFs : racine elle-même'            ([_OlivM.SafeFs]::Under('C:\Users\Jean\Temp', 'c:\users\jean\temp\')) $true
    Test-Eq 'SafeFs : préfixe de nom refusé'       ([_OlivM.SafeFs]::Under('C:\Users\Jean\Temp2\x', 'C:\Users\Jean\Temp')) $false
    Test-Eq 'SafeFs : chemin réel hors racine'     ([_OlivM.SafeFs]::Under('C:\Windows\System32\x.dll', 'C:\Users\Jean\Temp')) $false
    $pt = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N'))
    $ptA = Join-Path $pt 'ailleurs'; $ptP = Join-Path $pt 'profil'; $ptT = Join-Path $ptP 'Temp'
    foreach ($d in (Join-Path $pt 'prepare\app'), $ptA, (Join-Path $ptT 'sous\fond')) { [void][IO.Directory]::CreateDirectory($d) }
    [IO.File]::WriteAllText((Join-Path $pt 'prepare\app\outil.exe'), 'nouveau'); [IO.File]::WriteAllText((Join-Path $pt 'prepare\lisez.txt'), 'x')
    [IO.File]::WriteAllText((Join-Path $ptA 'garder.txt'), 'x')
    [IO.File]::WriteAllText((Join-Path $ptT 'a.tmp'), 'x'); [IO.File]::WriteAllText((Join-Path $ptT 'sous\fond\b.tmp'), 'x')
    [IO.File]::WriteAllText((Join-Path $ptT 'lecture-seule.tmp'), 'x'); [IO.File]::SetAttributes((Join-Path $ptT 'lecture-seule.tmp'), 'ReadOnly')
    & cmd.exe /d /c mklink /J (Join-Path $ptT 'lien') $ptA | Out-Null
    & cmd.exe /d /c mklink /J (Join-Path $ptP 'piege') $ptA | Out-Null
    try {
        Test-Eq 'SafeFs : chemin réel d''une jonction' ([_OlivM.SafeFs]::Real((Join-Path $ptT 'lien'))) ([_OlivM.SafeFs]::Norm((Join-Path $ptT 'lien')))
        $r = [_OlivM.SafeFs]::Remove($ptT, $ptT, $true)
        Test-Eq 'SafeFs : contenu vidé'                ('{0}|{1}|{2}' -f $r[0], $r[1], $r[2]) '6|0|0'
        Test-Eq 'SafeFs : dossier vidé gardé'          ('{0}|{1}' -f [IO.Directory]::Exists($ptT), @([IO.Directory]::GetFileSystemEntries($ptT)).Count) 'True|0'
        Test-Eq 'SafeFs : cible de la jonction intacte' ([IO.File]::Exists((Join-Path $ptA 'garder.txt'))) $true
        # élément atteint par une jonction posée sur un dossier parent : chemin réel hors de la racine, refusé
        $r = [_OlivM.SafeFs]::Remove((Join-Path $ptP 'piege\garder.txt'), $ptP, $false)
        Test-Eq 'SafeFs : jonction parente refusée'    ('{0}|{1}' -f $r[0], $r[2]) '0|1'
        Test-Eq 'SafeFs : fichier hors racine gardé'   ([IO.File]::Exists((Join-Path $ptA 'garder.txt'))) $true
        $rr = 'acceptée'; try { [void][_OlivM.SafeFs]::Remove((Join-Path $ptP 'piege'), (Join-Path $ptP 'piege'), $true) } catch { $rr = 'refusée' }
        Test-Eq 'SafeFs : racine jonction refusée'     $rr 'refusée'
        [_OlivM.SafeFs]::CopyTree((Join-Path $pt 'prepare'), (Join-Path $ptP 'Local\Oliv_Maintenance\Outil'), $ptP)
        Test-Eq 'SafeFs : copie dans le profil'        ([IO.File]::ReadAllText((Join-Path $ptP 'Local\Oliv_Maintenance\Outil\app\outil.exe'))) 'nouveau'
        $pr = 'copiée'; try { [_OlivM.SafeFs]::CopyTree((Join-Path $pt 'prepare'), (Join-Path $ptP 'piege\Outil'), $ptP) } catch { $pr = 'refusée' }
        Test-Eq 'SafeFs : copie par jonction refusée'  $pr 'refusée'
        Test-Eq 'SafeFs : rien écrit à travers'        @([IO.Directory]::GetFileSystemEntries($ptA)).Count 1
        $pr = 'copiée'; try { [_OlivM.SafeFs]::CopyTree((Join-Path $pt 'prepare'), (Join-Path $ptP 'Local\Oliv_Maintenance\Outil'), $ptP) } catch { $pr = 'refusée' }
        Test-Eq 'SafeFs : jamais d''écrasement'        $pr 'refusée'
        $ex = Join-Path $ptP 'Oliv_Maintenance.exe'; [IO.File]::WriteAllText($ex, 'ancien')
        [_OlivM.SafeFs]::CopyFile((Join-Path $pt 'prepare\app\outil.exe'), $ex, $ptP)
        Test-Eq 'SafeFs : fichier remplacé'            ([IO.File]::ReadAllText($ex)) 'nouveau'
        $r = [_OlivM.SafeFs]::Remove((Join-Path $ptP 'Local'), $ptP, $false)
        Test-Eq 'SafeFs : arborescence supprimée'      ('{0}|{1}' -f [IO.Directory]::Exists((Join-Path $ptP 'Local')), $r[1]) 'False|0'
    } finally { try { foreach ($j in (Join-Path $ptT 'lien'), (Join-Path $ptP 'piege')) { if ([IO.Directory]::Exists($j)) { [IO.Directory]::Delete($j, $false) } }; [IO.Directory]::Delete($pt, $true) } catch { $null = $_ } }
}
# appelants : plus aucune suppression ni copie par nom en administrateur dans ces dossiers
$wsrc = [IO.File]::ReadAllText((Join-Path $root 'src\20a-taches-worker.ps1'), $utf8) + [IO.File]::ReadAllText((Join-Path $root 'src\20c-taches-worker.ps1'), $utf8)
Test-Eq 'Nettoyage : suppression par handle'    ([regex]::Matches($wsrc, '\[_OlivM\.SafeFs\]::(Remove|Empty)\(').Count -ge 4) $true
Test-Eq 'Nettoyage : plus de suppression par nom' ($wsrc -match 'Remove-Item -LiteralPath \$t\.Path|\$e\.Delete\(\)|\$item\.Delete\(\)|Delete\(\$dir, \$true\)') $false
$asrc = [IO.File]::ReadAllText((Join-Path $root 'src\77-applications.ps1'), $utf8)
Test-Eq 'Portable : copie et suppression par handle' ($asrc -match '\[_OlivM\.SafeFs\]::CopyTree' -and $asrc -match '\[_OlivM\.SafeFs\]::Remove\(\$dir' -and $asrc -notmatch 'Delete\(\$dir, \$true\)|Copy-PortTree') $true
$usrc = [IO.File]::ReadAllText((Join-Path $root 'src\94-mise-a-jour.ps1'), $utf8)
Test-Eq 'Mise à jour : script sans dossier utilisateur' ($usrc -match '-Destination \$t\b|Remove-Item -LiteralPath \$o\b|Copy-Item -LiteralPath \$p\.Dest') $false
Test-Eq 'Mise à jour : copie utilisateur par handle' ($usrc -match '\[_OlivM\.SafeFs\]::CopyFile') $true

# ---------- stratégie locale : Registry.pol relu à l'identique ; sauvegardes jamais écrasées, origine jamais purgée (D8)
Import-SrcFunction 'Read-PolFile', 'ConvertTo-PolData', 'Write-PolFile', 'Backup-LocalPolicy'
$gp = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($gp)
function global:Get-LogPath([string]$Cat) { $null = $Cat; $gpLog }
$gpLog = $gp
try {
    $pol = Join-Path $gp 'Registry.pol'; $ini = Join-Path $gp 'gpt.ini'
    $l1 = [Collections.Generic.List[object]]::new(); $l1.Add([pscustomobject]@{ Key = 'Software\Policies\Test'; Name = 'Valeur'; Type = 4; Data = [BitConverter]::GetBytes([int]1) })
    Write-PolFile $pol $l1
    $l2 = [Collections.Generic.List[object]]::new(@($l1)); $l2.Add([pscustomobject]@{ Key = 'Software\Policies\Test'; Name = 'Texte'; Type = 1; Data = [Text.Encoding]::Unicode.GetBytes('abc' + [char]0) })
    Write-PolFile $pol $l2
    $rb = Read-PolFile $pol
    Test-Eq 'Registry.pol : relu après remplacement' $rb.Count 2
    Test-Eq 'Registry.pol : 2e valeur'             ([Text.Encoding]::Unicode.GetString($rb[1].Data).TrimEnd([char]0)) 'abc'
    Test-Eq 'Registry.pol : clé, nom, type'        ('{0}|{1}|{2}|{3}' -f $rb[0].Key, $rb[0].Name, $rb[0].Type, [BitConverter]::ToInt32($rb[0].Data, 0)) 'Software\Policies\Test|Valeur|4|1'
    # lecture stricte : fichier tronqué ou séparateur faux = erreur, jamais une liste partielle
    $polBytes = [IO.File]::ReadAllBytes($pol); $polBad = Join-Path $gp 'tronque.pol'
    [IO.File]::WriteAllBytes($polBad, $polBytes[0..($polBytes.Length - 4)])
    $err = ''; try { [void](Read-PolFile $polBad) } catch { $err = $_.Exception.Message }
    Test-Eq 'Registry.pol : fichier tronqué refusé' ($err -like 'fin de fichier inattendue*' -or $err -like 'séparateur*') $true
    $polBytes2 = [byte[]]$polBytes.Clone(); $polBytes2[8] = 0x41; [IO.File]::WriteAllBytes($polBad, $polBytes2)
    $err = ''; try { [void](Read-PolFile $polBad) } catch { $err = $_.Exception.Message }
    Test-Eq 'Registry.pol : séparateur faux refusé' ($err -like 'séparateur 0x5B attendu*') $true
    Remove-Item -LiteralPath $polBad -Force
    Test-Eq 'Registry.pol : pas de fichier temporaire' @(Get-ChildItem -LiteralPath $gp -Filter '*.tmp').Count 0
    [IO.File]::WriteAllText($ini, "[General]`r`nVersion=1`r`n")
    $orig = [Convert]::ToBase64String([IO.File]::ReadAllBytes($pol))
    [void](Backup-LocalPolicy $pol $ini)
    Write-PolFile $pol $l1
    [void](Backup-LocalPolicy $pol $ini)
    $bk = Join-Path $gp 'gpo-sauvegarde'
    Test-Eq 'Sauvegarde GPO : 2 copies datées'      @(Get-ChildItem -LiteralPath $bk -Filter 'Registry_2*.pol').Count 2
    Test-Eq 'Sauvegarde GPO : origine conservée'    ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $bk 'Registry_origine.pol')))) $orig
    for ($n = 0; $n -lt 23; $n++) { [void](Backup-LocalPolicy $pol $ini) }
    Test-Eq 'Sauvegarde GPO : 20 copies datées'     @(Get-ChildItem -LiteralPath $bk -Filter 'Registry_2*.pol').Count 20
    Test-Eq 'Sauvegarde GPO : origine jamais purgée' ([IO.File]::Exists((Join-Path $bk 'Registry_origine.pol')) -and [IO.File]::Exists((Join-Path $bk 'gpt_origine.ini'))) $true
} finally { Remove-Item function:global:Get-LogPath; try { [IO.Directory]::Delete($gp, $true) } catch { $null = $_ } }

# ---------- instantanés de réglages : 30 gardés par compte (D9)
Import-SrcFunction 'Get-SnapshotPurge'
$snaps = @(1..35 | ForEach-Object { [pscustomobject]@{ Name = ('2026{0:D4}.json' -f $_); Path = "a$_"; Sid = 'S-A' } }) + @(1..5 | ForEach-Object { [pscustomobject]@{ Name = ('2025{0:D4}.json' -f $_); Path = "b$_"; Sid = 'S-B' } }) + @([pscustomobject]@{ Name = '2020.json'; Path = 'x'; Sid = $null })
$purge = @(Get-SnapshotPurge $snaps 30)
Test-Eq 'Instantanés : 5 plus anciens de A'      $purge.Count 5
Test-Eq 'Instantanés : B et illisible gardés'    @($purge | Where-Object { $_.Sid -ne 'S-A' }).Count 0
Test-Eq 'Instantanés : plus ancien de A purgé'   (@($purge | Sort-Object Name)[0].Path) 'a1'

# ---------- fichier hosts : repère de fin absent, entrées personnelles qui suivent gardées (D10)
Import-SrcFunction 'Split-HostsContent'
$HostsMarkA = Get-SrcValue 'HostsMarkA'; $HostsMarkB = Get-SrcValue 'HostsMarkB'
$hx = @('# mon fichier', '192.168.1.5 imprimante', $HostsMarkA, '127.0.0.1 localhost', '0.0.0.0 pub1.exemple', '# section', '0.0.0.0 pub2.exemple', '', '# mon NAS', '192.168.1.20 nas.maison', '0.0.0.0 bloque-moi.fr') -join "`r`n"
$hs = Split-HostsContent $hx
Test-Eq 'Hosts sans repère de fin : bloc'        $hs.Block.Count 5
Test-Eq 'Hosts sans repère de fin : NAS gardé'   ($hs.Own -match 'nas\.maison' -and $hs.Own -match '# mon NAS' -and $hs.Own -match 'bloque-moi' -and $hs.Own -match 'imprimante') $true
$hs2 = Split-HostsContent (@('192.168.1.5 imprimante', $HostsMarkA, '0.0.0.0 a', $HostsMarkB, '10.0.0.1 nas') -join "`r`n")
Test-Eq 'Hosts avec repère de fin : bloc'        $hs2.Block.Count 3
Test-Eq 'Hosts avec repère de fin : entrées'     $hs2.Own "192.168.1.5 imprimante`r`n10.0.0.1 nas"

# ---------- variables d'environnement : liste seulement si chaque élément est un chemin (D12)
Import-SrcFunction 'Test-EnvList'
Test-Eq 'Variable : Path'                        (Test-EnvList @{ Name = 'Path'; Value = 'C:\Windows' }) $true
Test-Eq 'Variable : liste de dossiers'           (Test-EnvList @{ Name = 'LIB'; Value = 'C:\a;%ProgramFiles%\b;\\srv\c' }) $true
Test-Eq 'Variable : chaîne de connexion'         (Test-EnvList @{ Name = 'CNX'; Value = 'Server=x;Database=y' }) $false
Test-Eq 'Variable : « ; » final gardé'           (Test-EnvList @{ Name = 'LIB'; Value = 'C:\a;C:\b;' }) $false

# ---------- sauvegarde .reg d'une entrée de démarrage : tout type de valeur (D17)
Import-SrcFunction 'ConvertTo-RegExportLine'
Test-Eq '.reg : texte échappé'                   (ConvertTo-RegExportLine 'App' 'String' 'C:\x\"a"') '"App"="C:\\x\\\"a\""'
Test-Eq '.reg : DWORD'                           (ConvertTo-RegExportLine 'N' 'DWord' 255) '"N"=dword:000000ff'
Test-Eq '.reg : binaire (StartupApproved)'       (ConvertTo-RegExportLine 'App' 'Binary' ([byte[]](3, 0, 0x1f))) '"App"=hex:03,00,1f'
Test-Eq '.reg : texte extensible'                (ConvertTo-RegExportLine 'E' 'ExpandString' '%a%') '"E"=hex(2):25,00,61,00,25,00,00,00'
Test-Eq '.reg : multi-chaîne'                    (ConvertTo-RegExportLine 'M' 'MultiString' @('a', 'b')) '"M"=hex(7):61,00,00,00,62,00,00,00,00,00'

# ---------- anciens points de restauration : supprimés par leur numéro, le plus récent gardé, rien en cas de doute (D19, E-04)
Import-SrcFunction 'Select-OldRestorePoint'
$t0 = [DateTime]'2026-11-20 10:00'
$rp = @([pscustomobject]@{ Seq = 12; Time = $t0.AddDays(1) }, [pscustomobject]@{ Seq = 10; Time = $t0 }, [pscustomobject]@{ Seq = 11; Time = $t0.AddHours(3) })
Test-Eq 'Points : tous sauf le plus récent'      (@(Select-OldRestorePoint $rp) -join ',') '10,11'
Test-Eq 'Points : un seul point = rien'          @(Select-OldRestorePoint @($rp[0])).Count 0
Test-Eq 'Points : aucun point = rien'            @(Select-OldRestorePoint @()).Count 0
Test-Eq 'Points : plus récent sans plus grand n°' @(Select-OldRestorePoint @($rp[1], [pscustomobject]@{ Seq = 9; Time = $t0.AddDays(2) })).Count 0
Test-Eq 'Points : numéro en double = rien'       @(Select-OldRestorePoint @($rp[1], [pscustomobject]@{ Seq = 10; Time = $t0.AddDays(2) })).Count 0
Test-Eq 'Points : numéro manquant = rien'        @(Select-OldRestorePoint @($rp[0], [pscustomobject]@{ Seq = $null; Time = $t0 })).Count 0
Test-Eq 'Points : plus de suppression de cliché'  ($code -match 'Remove-CimInstance[^\r\n]*\$x' -or $code -match 'Select-RestoreShadow') $false

# ---------- filtres de recherche : texte tapé pris tel quel, sans motif (B8)
Import-SrcFunction 'Test-TextHas'
Test-Eq 'Filtre : crochet ouvrant'               (Test-TextHas 'Outil [x64]' '[x6') $true
Test-Eq 'Filtre : casse ignorée'                 (Test-TextHas 'Mozilla Firefox' 'FIRE') $true
Test-Eq 'Filtre : * non joker'                   (Test-TextHas 'Firefox' 'F*x') $false

# ---------- ligne de commande winget : arguments avec espace entre guillemets (B9)
Import-SrcFunction 'Join-ProcessArg'
Test-Eq 'Arguments : override entre guillemets'  (Join-ProcessArg @('install', '--override', '--quiet --force', '')) 'install --override "--quiet --force" ""'

# ---------- analyse de disque : chemin long d'un partage réseau (B12)
if (Test-NativeType 'DirScan' 'Analyse de disque : chemin long (B12)') {
    Test-Eq 'Chemin long : lecteur'              ([_OlivM.DirScan]::LongPath('C:\Dossier\')) '\\?\C:\Dossier\'
    Test-Eq 'Chemin long : partage réseau'       ([_OlivM.DirScan]::LongPath('\\serveur\partage\')) '\\?\UNC\serveur\partage\'
    Test-Eq 'Chemin long : déjà préfixé'         ([_OlivM.DirScan]::LongPath('\\?\D:\x\')) '\\?\D:\x\'
}

# ---------- réglages : valeur lue à l'avance utilisée seulement pendant la construction des lignes (B13) ; DNS inconnu (B15)
Import-SrcFunction 'Get-TweakState', 'Set-DnsProvider'
$Sync = @{ TwCache = [hashtable]::Synchronized(@{ X = $true }) }
$twx = [pscustomobject]@{ Id = 'X'; Get = { $false } }
$TwUseCache = $false
Test-Eq 'Réglage : relecture hors construction'  (Get-TweakState $twx) $false
$TwUseCache = $true
Test-Eq 'Réglage : valeur lue à l''avance'       (Get-TweakState $twx) $true
$TwUseCache = $false; $Sync = $null
$DnsProviders = [ordered]@{ AdGuard = @{ V4 = @('94.140.14.14') } }
$dr = 'accepté'; try { Set-DnsProvider 'Ancien' } catch { $dr = 'refusé' }
Test-Eq 'DNS : fournisseur inconnu refusé'       $dr 'refusé'

# ---------- antivirus : couleur sur les seuls antivirus actifs de date connue (B21, B22)
Import-SrcFunction 'Get-AvWorstAge'
$now = [DateTime]::Now
Test-Eq 'Antivirus : tiers sans date ignoré'     ([int](Get-AvWorstAge @(@{ Date = $null; Passive = $false }, @{ Date = $now.AddDays(-1); Passive = $false }))) 1
Test-Eq 'Antivirus : Defender passif ignoré'     ([int](Get-AvWorstAge @(@{ Date = $now.AddDays(-30); Passive = $true }, @{ Date = $now.AddHours(-2); Passive = $false }))) 0
Test-Eq 'Antivirus : aucune date connue'         ($null -eq (Get-AvWorstAge @(@{ Date = $null; Passive = $false }))) $true

# ---------- claviers : dernier clavier de la langue principale jamais proposé au retrait (B24)
Import-SrcFunction 'Test-KeyboardRemovable'
Test-Eq 'Clavier : dernier de la langue principale' (Test-KeyboardRemovable 0 1 2) $false
Test-Eq 'Clavier : 2e clavier de la principale'  (Test-KeyboardRemovable 0 2 2) $true
Test-Eq 'Clavier : clavier d''une autre langue'   (Test-KeyboardRemovable 1 1 2) $true
Test-Eq 'Clavier : seul clavier du poste'        (Test-KeyboardRemovable 1 1 1) $false

# ---------- licence : Windows activé retenu avant un complément non activé (B27)
Import-SrcFunction 'Select-WinLicense'
$lic = Select-WinLicense @([pscustomobject]@{ Name = 'ESU'; LicenseStatus = 0; LicenseIsAddon = $true }, [pscustomobject]@{ Name = 'Windows'; LicenseStatus = 1; LicenseIsAddon = $false })
Test-Eq 'Licence : Windows activé retenu'        $lic.Name 'Windows'
$lic2 = Select-WinLicense @([pscustomobject]@{ Name = 'Notif'; LicenseStatus = 5; LicenseIsAddon = $false }, [pscustomobject]@{ Name = 'Activé'; LicenseStatus = 1; LicenseIsAddon = $false })
Test-Eq 'Licence : activé avant notification'    $lic2.Name 'Activé'

# ---------- moniteur : arborescence et PID réutilisé (B28)
$ProcVital = Get-SrcValue 'ProcVital'
Import-SrcFunction 'Get-ProcTree', 'Test-MonSameProc'
$tree = @(@{ Id = 10; Parent = 1; Name = 'a.exe'; At = 100 }, @{ Id = 20; Parent = 10; Name = 'b.exe'; At = 110 }, @{ Id = 30; Parent = 20; Name = 'c.exe'; At = 120 }, @{ Id = 40; Parent = 1; Name = 'd.exe'; At = 130 }, @{ Id = 50; Parent = 10; Name = 'vieux.exe'; At = 50 }, @{ Id = 60; Parent = 50; Name = 'e.exe'; At = 60 }, @{ Id = 70; Parent = 10; Name = 'wininit.exe'; At = 200 })
Test-Eq 'Arborescence : descendants'             ((@(Get-ProcTree 10 $tree | ForEach-Object { $_.Id }) | Sort-Object) -join ',') '20,30'
$me = Get-Process -Id $PID
Test-Eq 'PID : même processus'                   (Test-MonSameProc $PID $me.StartTime.ToFileTime()) $true
Test-Eq 'PID : réutilisé (autre heure)'          (Test-MonSameProc $PID ($me.StartTime.AddMinutes(-5).ToFileTime())) $false
Test-Eq 'PID : heure inconnue, même nom'         (Test-MonSameProc $PID 0 "$($me.ProcessName).exe") $true
Test-Eq 'X-09 : heure inconnue, autre nom'       (Test-MonSameProc $PID 0 'notepad.exe') $false
Test-Eq 'X-09 : PID disparu'                     (Test-MonSameProc 999999 0 'x.exe') $false

# ---------- recherche globale : caractères hors du plan de base (emoji) sans erreur, positions conservées (B32)
Import-SrcFunction 'Get-FlatText'
$emo = 'Été ' + [char]::ConvertFromUtf32(0x1F600) + ' Démo'
$fl = 'erreur'; try { $fl = Get-FlatText $emo } catch { $fl = 'erreur' }
Test-Eq 'Recherche : emoji sans erreur'          ($fl.Length -eq $emo.Length -and $fl.StartsWith('ete ') -and $fl.EndsWith(' demo')) $true
Test-Eq 'Recherche : accents et casse retirés'   (Get-FlatText 'Écran Ça Œuvre') 'ecran ca œuvre'
Import-SrcFunction 'Get-PlainText'
Test-Eq 'Paramètres : texte sans accent'          (Get-PlainText 'Réduire À LA Fenêtre') 'reduire a la fenetre'

# ---------- détail SFC : lignes de l'exécution en cours seulement (B42)
Import-SrcFunction 'Select-SfcLine'
$cbs = @('2026-11-20 09:00:00, Info CSI 00000001 [SR] ancienne exécution', '2026-11-26 14:00:03, Info CSI 00000002 [SR] Verifying', 'ligne sans date [SR]', '2026-11-26 14:05:00, Info CSI 00000003 [SR] Repaired')
Test-Eq 'SFC : lignes depuis le lancement'       (@(Select-SfcLine $cbs ([DateTime]'2026-11-26 14:00:05')).Count) 2

# ---------- nettoyage : crochets d'un nom de profil pris tels quels (B43)
Import-SrcFunction 'ConvertTo-CleanPattern', 'Resolve-CleanTarget'
Test-Eq 'Motif : chemin sans joker'              ($null -eq (ConvertTo-CleanPattern 'C:\Users\Jean[1]\AppData\Local\Temp')) $true
Test-Eq 'Motif : partie fixe échappée'           (ConvertTo-CleanPattern 'C:\Users\Jean[1]\User Data\*\Cache') 'C:\Users\Jean`[1`]\User Data\*\Cache'
$cp = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N') + '\Jean[1]')
[void][IO.Directory]::CreateDirectory((Join-Path $cp 'Temp')); [void][IO.Directory]::CreateDirectory((Join-Path $cp 'Data\Profil 1\Cache'))
try {
    Test-Eq 'Nettoyage : profil à crochets'      @(Resolve-CleanTarget @{ Paths = @("D:$cp\Temp") }).Count 1
    Test-Eq 'Nettoyage : crochets et joker'      @(Resolve-CleanTarget @{ Paths = @("D:$cp\Data\*\Cache") }).Count 1
} finally { try { [IO.Directory]::Delete((Split-Path $cp), $true) } catch { $null = $_ } }

# ---------- historiques (JSON Lines) lus par paquets, ligne corrompue ignorée, ordre conservé ; cache des logiciels (P5, P6)
Import-SrcFunction 'Read-JsonLine', 'Get-SoftHistory'
$jl = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N') + '.jsonl')
try {
    $rows = @(1..1200 | ForEach-Object { '{"N":' + $_ + ',"Date":"2026-11-' + ('{0:D2}' -f (1 + $_ % 28)) + 'T10:00:00"}' })
    [IO.File]::WriteAllLines($jl, [string[]]($rows[0..599] + @('{"N":') + $rows[600..1199]), [Text.UTF8Encoding]::new($false))
    $rd = @(Read-JsonLine $jl 'test')
    Test-Eq 'JSON Lines : 1200 entrées lues'       $rd.Count 1200
    Test-Eq 'JSON Lines : ordre conservé'          ('{0},{1}' -f $rd[0].N, $rd[1199].N) '1,1200'
    $SoftHistFile = $jl; $SoftHistCache = @{ Stamp = ''; Rows = @() }
    Test-Eq 'Historique logiciels : lu'            @(Get-SoftHistory).Count 1200
    $stamp1 = $SoftHistCache.Stamp
    [void](Get-SoftHistory)
    Test-Eq 'Historique logiciels : cache réutilisé' $SoftHistCache.Stamp $stamp1
    [IO.File]::AppendAllText($jl, '{"N":1201,"Date":"2026-12-15T10:00:00"}' + "`r`n")
    Test-Eq 'Historique logiciels : relu si modifié' @(Get-SoftHistory).Count 1201
    Test-Eq 'Historique logiciels : plus récent en tête' @(Get-SoftHistory)[0].N 1201
} finally { try { [IO.File]::Delete($jl) } catch { $null = $_ } }

# ---------- imprimante par défaut : nom échappé dans la requête WQL (P10)
Import-SrcFunction 'ConvertTo-WqlString'
Test-Eq 'WQL : apostrophe et barre oblique'      (ConvertTo-WqlString "\\srv\HP d'accueil") "\\\\srv\\HP d\'accueil"

# ---------- attente sans figer la fenêtre : délai respecté (P4)
Add-Type -AssemblyName WindowsBase
Import-SrcFunction 'Wait-UiDelay'
$sw = [Diagnostics.Stopwatch]::StartNew(); Wait-UiDelay 200; $sw.Stop()
# borne haute large (10 s) : un poste ou une machine virtuelle chargés ne font pas échouer le test (avant : 2 s)
Test-Eq 'Attente : 200 ms au moins'              ($sw.ElapsedMilliseconds -ge 190 -and $sw.ElapsedMilliseconds -lt 10000) $true

# ---------- rangement des journaux : dossiers de l'arborescence actuelle jamais supprimés (P14)
Import-SrcFunction 'Get-LogPath', 'Move-OldLog'
$LogDir = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N'))
$LogCats = [ordered]@{ Restauration = 'Systeme\Point de restauration'; Demarrage = 'Systeme\Applications au demarrage'; Etat = '_etat'; Depannage = 'Maintenance\Depannage' }
foreach ($d in @($LogCats.Values) + @('Reglages\vide')) { [void][IO.Directory]::CreateDirectory((Join-Path $LogDir $d)) }
try {
    Move-OldLog
    Test-Eq 'Journaux : dossier actuel gardé'      ([IO.Directory]::Exists((Join-Path $LogDir 'Systeme\Point de restauration'))) $true
    Test-Eq 'Journaux : ancien dossier vide retiré' ([IO.Directory]::Exists((Join-Path $LogDir 'Reglages'))) $false
} finally { try { [IO.Directory]::Delete($LogDir, $true) } catch { $null = $_ } }

# ---------- groupes de réglages : chacun a son icône de carte (I5)
$GroupInfo = Get-SrcValue 'GroupInfo'
$grpSrc = [IO.File]::ReadAllText((Join-Path $root 'src\10-catalogue.ps1'), $utf8)
$grpMiss = @([regex]::Matches($grpSrc, "Group='([^']+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique | Where-Object { -not $GroupInfo.ContainsKey($_) })
Test-Eq 'Groupes de réglages : icône'            ($grpMiss -join ', ') ''

# ---------- 2.0.1 : alertes réduites, mises à jour de l'application et des logiciels toujours actives, sans option ;
# logiciels recherchés dès l'ouverture (avant : 30 s après)
$optSrc = (@(Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1') | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) }) -join "`n"
Test-Eq 'Options forcées : plus de choix ni de lecture' ($optSrc -cmatch 'Get-(Upd|Soft)Auto|Get-AlertOn|SetUI\.(AlertOn|UpdAuto|SoftAuto)|AlertesPoste|MajLogicielsAuLancement|MajAuLancement') $false
$updSrc = [IO.File]::ReadAllText((Join-Path $root 'src\94-mise-a-jour.ps1'), $utf8)
Test-Eq 'Defender arrêté : date des signatures lue dans le registre' ([IO.File]::ReadAllText((Join-Path $root 'src\50-collecte.ps1'), $utf8) -cmatch '(?s)if \(-not \$d\).*SignaturesLastUpdated.*FromFileTime') $true
Test-Eq 'Logiciels : recherche dès l''ouverture'  ($updSrc -cmatch 'BeginInvoke\(\[Action\]\{ Invoke-SoftAutoSearch \}' -and $updSrc -cnotmatch 'FromSeconds\(30\)') $true

# ---------- libellé court des mises à jour Windows
Import-SrcFunction 'Get-WuShortTitle'
Test-Eq 'WU : Defender'  (Get-WuShortTitle @{ Title = "Mise à jour de la sélection disjointe pour Microsoft Defender Antivirus $([char]0x2013) 2267602 Ko (version 1.441.123.0) $([char]0x2013) Canal actuel (large)"; Size = 0 }) 'Microsoft Defender Antivirus (définitions)  ·  version 1.441.123.0'
Test-Eq 'WU : cumulative' (Get-WuShortTitle @{ Title = 'Mise à jour cumulative 2026-11 pour Windows 11 Version 25H2 pour les systèmes x64 (KB5070773)'; Size = 1GB; Done = $true }) 'Mise à jour cumulative 2026-11 pour Windows 11 Version 25H2'

# ---------- winget lancé en administrateur : exécutable du paquet App Installer sous Program Files\WindowsApps seulement,
# jamais l'alias du profil ; copies identiques dans les deux scripts des runspaces (B-01, revue 1.20.6)
$wgDefs = @(foreach ($a in $asts) { $a.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in 'Find-Winget', 'Test-WingetPath' }, $true) })
Test-Eq 'winget : deux copies de Find-Winget'     @($wgDefs | Where-Object { $_.Name -eq 'Find-Winget' }).Count 2
Test-Eq 'winget : copies de Find-Winget identiques' @($wgDefs | Where-Object { $_.Name -eq 'Find-Winget' } | ForEach-Object { $_.Extent.Text } | Sort-Object -Unique).Count 1
Test-Eq 'winget : copies de Test-WingetPath identiques' @($wgDefs | Where-Object { $_.Name -eq 'Test-WingetPath' } | ForEach-Object { $_.Extent.Text } | Sort-Object -Unique).Count 1
Test-Eq 'winget : aucun chemin du profil'         @($wgDefs | Where-Object { $_.Extent.Text -match '(?i)LOCALAPPDATA|USERPROFILE|Get-Command|\$env:Path' }).Count 0
Import-SrcFunction 'Test-WingetPath'
$wgRoot = Join-Path $env:ProgramFiles 'WindowsApps'
Test-Eq 'winget : paquet App Installer accepté'   (Test-WingetPath "$wgRoot\Microsoft.DesktopAppInstaller_1.24.25200.0_x64__8wekyb3d8bbwe\winget.exe") $true
Test-Eq 'winget : alias du profil refusé'         (Test-WingetPath (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe')) $false
Test-Eq 'winget : sortie par .. refusée'          (Test-WingetPath "$wgRoot\Microsoft.DesktopAppInstaller_1.0_x64__8wekyb3d8bbwe\..\..\Temp\winget.exe") $false
Test-Eq 'winget : autre paquet refusé'            (Test-WingetPath "$wgRoot\Autre.Paquet_1.0_x64__abcdefghijklm\winget.exe") $false
Test-Eq 'winget : autre éditeur refusé'           (Test-WingetPath "$wgRoot\Microsoft.DesktopAppInstaller_1.0_x64__abcdefghijklm\winget.exe") $false
Test-Eq 'winget : chemin vide refusé'             (Test-WingetPath '') $false

# ---------- outils constructeur et clé USB : rien d'exécuté en administrateur depuis un emplacement modifiable (D-01 à E-01)
Import-SrcFunction 'Test-HpiaDataFile', 'Test-PackageHash'
Test-Eq 'HPIA : .config refusé'                   (Test-HpiaDataFile 'HPImageAssistant.exe.config') $false
Test-Eq 'HPIA : .manifest refusé'                 (Test-HpiaDataFile 'HPImageAssistant.exe.manifest') $false
Test-Eq 'HPIA : script refusé'                    (Test-HpiaDataFile 'outil.ps1') $false
Test-Eq 'HPIA : donnée acceptée'                  (Test-HpiaDataFile 'Reglages.JSON') $true
$ph = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N') + '.nupkg')
[IO.File]::WriteAllBytes($ph, [byte[]](1..200))
try {
    $sha = [Security.Cryptography.SHA512]::Create(); $phOk = [Convert]::ToBase64String($sha.ComputeHash([byte[]](1..200))); $sha.Dispose()
    Test-Eq 'Paquet Lenovo : empreinte conforme'      (Test-PackageHash $ph $phOk 'SHA512') $true
    Test-Eq 'Paquet Lenovo : empreinte différente'    (Test-PackageHash $ph ($phOk.Substring(1) + 'A') 'SHA512') $false
    Test-Eq 'Paquet Lenovo : empreinte absente'       (Test-PackageHash $ph '' 'SHA512') $false
    Test-Eq 'Paquet Lenovo : algorithme refusé'       (Test-PackageHash $ph $phOk 'MD5') $false
} finally { Remove-Item -LiteralPath $ph -Force -ErrorAction SilentlyContinue }
$oemDefs = @(foreach ($a in $asts) { $a.FindAll({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -in 'Get-SafeHpia', 'Install-LenovoModuleDirect' }, $true) })
Test-Eq 'Constructeur : dossier protégé exigé'    @($oemDefs | Where-Object { $_.Extent.Text -match '-not \$Sync\.AppDirSafe' }).Count 2
Test-Eq 'Clé USB : bootsect de l''ISO non lancé'  ([regex]::Matches($code, '&\s*\$bs\b').Count) 0
Test-Eq 'Batterie : rapport hors de %TEMP%'       ([regex]::Matches($code, '(?i)(env:TEMP|GetTempPath)[^\r\n]*batterie').Count) 0

# ---------- lot 2 : variables d'environnement sans valeur au Journal (F-14)
Import-SrcFunction 'Get-EnvLogDetail'
Test-Eq 'Variables : valeur modifiée masquée'     (Get-EnvLogDetail $false $false @('- avant : ghp_secret', '+ après : ghp_autre')) 'valeur modifiée (non reprise au journal)'
Test-Eq 'Variables : nouvelle valeur masquée'     (Get-EnvLogDetail $false $true @('+ OPENAI_API_KEY = sk-123')) 'nouvelle variable (valeur non reprise au journal)'
Test-Eq 'Variables : dossiers d''une liste'       (Get-EnvLogDetail $true $false @('+ ajouté : C:\Outil', '- retiré : C:\Vieux')) '+ ajouté : C:\Outil ; - retiré : C:\Vieux'
Test-Eq 'Variables : suppression sans valeur'     ([regex]::Matches([IO.File]::ReadAllText((Join-Path $root 'src\79f-outils-environnement.ps1'), $utf8), 'Write-UiLog[^\r\n]*\$Var\.Value').Count) 0

# ---------- hosts : lecture seule remise après l'écriture (F-06)
Import-SrcFunction 'Write-FileAtomic', 'Write-HostsFile', 'Write-HostsFileCore'
$hd = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($hd)
$HostsFile = Join-Path $hd 'hosts'; $HostsBakDir = Join-Path $hd 'versions'; $HostsBackup = Join-Path $hd 'hosts.sauvegarde'; $ToolsUI = @{}
function global:Update-HostsBackupButton { }
function global:Start-Process { }
try {
    [IO.File]::WriteAllText($HostsFile, "127.0.0.1 a`r`n"); [IO.File]::SetAttributes($HostsFile, 'ReadOnly')
    Write-HostsFile '127.0.0.1 b' @()
    Test-Eq 'Hosts : contenu écrit'                   ([IO.File]::ReadAllText($HostsFile).Trim()) '127.0.0.1 b'
    Test-Eq 'Hosts : lecture seule conservée'         ([IO.FileInfo]::new($HostsFile).IsReadOnly) $true
    [IO.File]::SetAttributes($HostsFile, 'Normal'); Write-HostsFile '127.0.0.1 c' @()
    Test-Eq 'Hosts : pas de lecture seule ajoutée'    ([IO.FileInfo]::new($HostsFile).IsReadOnly) $false
    # écriture déjà en attente (fichier occupé) : une 2e écriture (restauration) est refusée, rien d'écrasé (F-05)
    $ToolsUI.HostsWriting = $true; $hw = 'acceptée'; try { Write-HostsFile '127.0.0.1 d' @() } catch { $hw = 'refusée' }
    Test-Eq 'Hosts : écriture imbriquée refusée'      ('{0}|{1}' -f $hw, [IO.File]::ReadAllText($HostsFile).Trim()) 'refusée|127.0.0.1 c'
    $ToolsUI.HostsWriting = $false; Write-HostsFile '127.0.0.1 e' @()
    Test-Eq 'Hosts : drapeau d''attente libéré'       ('{0}|{1}' -f [bool]$ToolsUI.HostsWriting, [IO.File]::ReadAllText($HostsFile).Trim()) 'False|127.0.0.1 e'
    Test-Eq 'Hosts : plus de copie unique écrite'     ([IO.File]::Exists($HostsBackup)) $false
} finally {
    Remove-Item -Path 'Function:\Start-Process', 'Function:\Update-HostsBackupButton' -ErrorAction SilentlyContinue
    try { foreach ($x in [IO.Directory]::GetFiles($hd, '*', 'AllDirectories')) { [IO.File]::SetAttributes($x, 'Normal') }; [IO.Directory]::Delete($hd, $true) } catch { $null = $_ }
}

# ---------- script relu en UTF-8 seulement si ses octets sont ceux en cours d'exécution (B-08)
$b8If = $main.Find({ param($x) $x -is [System.Management.Automation.Language.IfStatementAst] -and $x.Clauses[0].Item1.Extent.Text -like "*'é'.Length*" }, $true)
$b8 = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($b8)
try {
    $b8Script = Join-Path $b8 'copie.ps1'; $b8Out = Join-Path $b8 'sortie.txt'
    $b8Text = @(
        '$SelfPath = if ($PSCommandPath) { $PSCommandPath } else { $global:_OlivMScriptPath }'
        'function New-Object { [pscustomobject]@{} | Add-Member -MemberType ScriptMethod -Name Popup -Value { 1 } -PassThru }'
        'if ($env:OLIVM_T_MODIF) { [IO.File]::AppendAllText($PSCommandPath, ''# ajout'') }'
        # fenêtre d'avertissement (objet COM créé sans cmdlet) remplacée par la fausse ci-dessus : sinon fenêtre modale cachée
        $b8If.Extent.Text.Replace("[Activator]::CreateInstance([type]::GetTypeFromProgID('WScript.Shell'))", '(New-Object)')
        '[IO.File]::WriteAllText($env:OLIVM_T_OUT, ''execute'' + ''é''.Length)'
    ) -join "`r`n"
    $ps51 = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
    Test-Eq 'Relecture UTF-8 : Start-Process d''origine' "$((Get-Command Start-Process).CommandType)" 'Cmdlet'
    foreach ($case in @(@('', 'execute1'), @('1', 'absent'))) {
        [IO.File]::WriteAllText($b8Script, $b8Text, [Text.UTF8Encoding]::new($false)); Remove-Item -LiteralPath $b8Out -ErrorAction SilentlyContinue
        $env:OLIVM_T_OUT = $b8Out; $env:OLIVM_T_MODIF = $case[0]
        $null = Start-Process -FilePath $ps51 -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$b8Script`"") -WindowStyle Hidden -PassThru -Wait
        Test-Eq ('Relecture UTF-8 : ' + $(if ($case[0]) { 'fichier modifié refusé' } else { 'fichier inchangé exécuté' })) $(if ([IO.File]::Exists($b8Out)) { [IO.File]::ReadAllText($b8Out) } else { 'absent' }) $case[1]
    }
} finally { Remove-Item -LiteralPath env:OLIVM_T_OUT, env:OLIVM_T_MODIF -ErrorAction SilentlyContinue; try { [IO.Directory]::Delete($b8, $true) } catch { $null = $_ } }

# ---------- secrets copiés hors de l'historique du presse-papiers (D-06), lanceur sans takeown /R ni icacls /T (I-01, I-02)
Test-Eq 'Presse-papiers : clés copiées en secret' ([regex]::Matches($code, 'Invoke-CopyButton[^\r\n]*-Secret\)').Count) 2
Test-Eq 'Presse-papiers : formats d''exclusion'    ([regex]::Matches($code, 'CanIncludeInClipboardHistory|CanUploadToCloudClipboard|ExcludeClipboardContentFromMonitorProcessing').Count -ge 3) $true
$lsrc = [IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8)
# lancement élevé sans cmdlet avant le contrôle d'empreinte (module détourné dans Documents\WindowsPowerShell\Modules),
# PSModulePath imposé, variables de l'exe lanceur jamais reprises de l'environnement de l'utilisateur
$hdr = [regex]::Match($code, '(?s)^<# :.*?#>').Value
$rlc = [regex]::Match($code, '(?ms)^function Get-RelaunchCommand\b.*?^\}').Value
Test-Eq 'Lancement : ni Invoke-Expression ni New-Object' ((@($hdr, $rlc, [regex]::Match($lsrc, 'psi\.Arguments = [^\r\n]*').Value) -join "`n") -notmatch 'Invoke-Expression|New-Object') $true
Test-Eq 'Lancement : PSModulePath imposé'         ($hdr -match 'set "PSModulePath=' -and $rlc -match 'env:PSModulePath=' -and $lsrc -match 'EnvironmentVariables\["PSModulePath"\]') $true
Test-Eq 'Lancement : variables de l''exe vidées'   ($rlc -match 'env:_OLIVM_EXE=\$null' -and $lsrc -match 'StartsWith\("_OLIVM_"' -and $code -match 'Oliv_Maintenance\\App\\Oliv_Maintenance\.ps1''\), \[StringComparison\]') $true
Test-Eq 'Lanceur : ni takeown ni icacls'          ($lsrc -match '(?i)"(takeown|icacls)\.exe"' -or $code -match '(?i)''(takeown|icacls)\.exe''') $false
Test-Eq 'Lanceur : droits par AppDir.Fix'         ($lsrc -match 'AppDir\.Fix\(root\)' -and $code -match '\[_OlivM\.AppDir\]::Fix\(') $true

# ---------- lot 3 : fichiers d'état vides ou illisibles, version précédente (.bak) relue et jamais écrasée (B-05, A-13, E-13, F-10, H-13)
Import-SrcFunction 'Write-FileAtomic', 'Read-JsonState', 'Read-TweakReference', 'Read-SvcSavedState', 'Get-SvcSavedStart', 'Save-SvcSavedStart', 'Read-SoftExcl'
$l3 = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($l3)
try {
    # B-05 : fichier vide (coupure après l'écriture) et .bak valide : .bak relu ; écriture suivante sans écraser ce .bak
    $e1 = Join-Path $l3 'etat.json'
    Write-FileAtomic $e1 '{"A":1}'; Write-FileAtomic $e1 '{"A":2}'; [IO.File]::WriteAllText($e1, '')
    $r = Read-JsonState $e1 'test'
    Test-Eq 'État vide : .bak relu'                  ('{0}|{1}' -f $r.Ok, $r.Data.A) 'True|1'
    Write-FileAtomic $e1 '{"A":3}'
    Test-Eq 'État vide : .bak gardé à l''écriture'    ([IO.File]::ReadAllText("$e1.bak")) '{"A":1}'
    [IO.File]::WriteAllBytes($e1, [byte[]]::new(16))
    Write-FileAtomic $e1 '{"A":4}'
    Test-Eq 'État rempli de zéros : .bak gardé'      ([IO.File]::ReadAllText("$e1.bak")) '{"A":1}'
    # fichier corrompu, .bak lu : fichier mis de côté, l'écriture suivante garde le bon .bak
    [IO.File]::WriteAllText($e1, '{"A":'); $r = Read-JsonState $e1 'test'
    Write-FileAtomic $e1 '{"A":5}'
    Test-Eq 'État corrompu : .bak gardé'             ('{0}|{1}|{2}' -f $r.Data.A, [IO.File]::ReadAllText("$e1.bak"), [IO.File]::Exists("$e1.illisible")) '1|{"A":1}|True'
    $e2 = Join-Path $l3 'seul.json'; [IO.File]::WriteAllText($e2, '')
    $r = Read-JsonState $e2 'test'
    Test-Eq 'État vide sans .bak : état vide'        ('{0}|{1}' -f $r.Ok, ($null -eq $r.Data)) 'True|True'
    Test-Eq 'Écriture atomique : vidage disque'      ($code -match 'function Write-FileAtomic[\s\S]{0,1200}Flush\(\$true\)') $true
    # A-13 : référence des réglages tronquée : version précédente relue
    $TweakRefFile = Join-Path $l3 'reglages-reference.json'
    Write-FileAtomic $TweakRefFile '{"Win":"a","Values":{"X":true}}'; Write-FileAtomic $TweakRefFile '{"Win":"b","Values":{"X":false}}'
    [IO.File]::WriteAllText($TweakRefFile, '{"Win":"b","Val')
    Test-Eq 'Référence des réglages : .bak relu'     (Read-TweakReference).Win 'a'
    $zsrc = [IO.File]::ReadAllText((Join-Path $root 'src\81z-surveillance-reglages.ps1'), $utf8)
    Test-Eq 'Référence des réglages : atomique'      ($zsrc -notmatch 'WriteAllText\(\$TweakRefFile' -and ([regex]::Matches($zsrc, 'Write-FileAtomic \$TweakRefFile').Count -eq 2)) $true
    # E-13 : positions des fenêtres
    $fsrc = [IO.File]::ReadAllText((Join-Path $root 'src\60-fenetres.ps1'), $utf8)
    Test-Eq 'Positions des fenêtres : atomique'      ($fsrc -match 'Write-FileAtomic \$WinFile' -and $fsrc -match 'Read-JsonState \$WinFile' -and $fsrc -notmatch 'Set-Content -LiteralPath \$WinFile') $true
    # F-10 : types de démarrage mémorisés des services
    $SvcStateFile = Join-Path $l3 'services-desactives.json'
    [void](Save-SvcSavedStart 'SvcA' 'auto'); [void](Save-SvcSavedStart 'SvcB' 'delayed-auto')
    Test-Eq 'Services : 2 types mémorisés'           ('{0}|{1}|{2}' -f (Get-SvcSavedStart 'SvcA'), (Get-SvcSavedStart 'SvcB'), (Get-SvcSavedStart 'SvcZ')) 'auto|delayed-auto|demand'
    [IO.File]::WriteAllText($SvcStateFile, '{"SvcA":"au')
    [void](Save-SvcSavedStart 'SvcC' 'auto')
    Test-Eq 'Services : fichier tronqué, .bak repris' ('{0}|{1}' -f (Get-SvcSavedStart 'SvcA'), (Get-SvcSavedStart 'SvcC')) 'auto|auto'
    [IO.File]::WriteAllText($SvcStateFile, '{"SvcA":"au'); [IO.File]::WriteAllText("$SvcStateFile.bak", '{oups')
    Test-Eq 'Services : illisible jamais réécrit'    ('{0}|{1}' -f (Save-SvcSavedStart 'SvcD' 'auto'), [IO.File]::ReadAllText($SvcStateFile)) 'False|{"SvcA":"au'
    # H-13 : exclusions des logiciels (0, 1, 2 entrées : piège ConvertFrom-Json d'un tableau sous 5.1), fichier illisible
    $sx = Join-Path $l3 'logiciels-exclus.json'
    foreach ($n in 0, 1, 2) {
        $keys = @(@('winget|A.B', 'winget|C.D') | Select-Object -First $n)
        Write-FileAtomic $sx (ConvertTo-Json -InputObject @($keys))
        $rx = Read-SoftExcl $sx
        Test-Eq "Logiciels exclus : $n entrée(s)"     ('{0}|{1}' -f $rx.Ok, (@($rx.Keys.Keys | Sort-Object) -join ',')) ('True|' + ($keys -join ','))
    }
    Write-FileAtomic $sx '["winget|A.B winget|C.D"]'
    Test-Eq 'Logiciels exclus : clés fusionnées'     (@((Read-SoftExcl $sx).Keys.Keys | Sort-Object) -join ',') 'winget|A.B,winget|C.D'
    [IO.File]::WriteAllText($sx, '["win'); [IO.File]::WriteAllText("$sx.bak", '["win')
    Test-Eq 'Logiciels exclus : illisible signalé'   (Read-SoftExcl $sx).Ok $false
    $ssrc = [IO.File]::ReadAllText((Join-Path $root 'src\87a-logiciels.ps1'), $utf8)
    Test-Eq 'Logiciels exclus : jamais réécrit'      ($ssrc -match 'if \(-not \$SoftExclState\.Ok\)[^\r\n]*return' -and $ssrc -match 'Write-FileAtomic \$SoftExclFile') $true
} finally { try { [IO.Directory]::Delete($l3, $true) } catch { $null = $_ } }

# ---------- lot 3 : réinitialisation, versions du fichier hosts conservées (G-03)
Import-SrcFunction 'Test-ResetKeep'
$HostsBakDir = 'C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\hosts-sauvegardes'
$ResetKeep = @('C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\services-desactives.json', $null)
Test-Eq 'Réinitialisation : versions hosts gardées' (Test-ResetKeep "$HostsBakDir\hosts_20261120-100000-000.txt") $true
Test-Eq 'Réinitialisation : fichier gardé'        (Test-ResetKeep 'C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\SERVICES-desactives.json') $true
Test-Eq 'Réinitialisation : son .bak gardé'       (Test-ResetKeep 'C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\services-desactives.json.bak') $true
Test-Eq 'Réinitialisation : journal supprimé'     (Test-ResetKeep 'C:\ProgramData\Oliv_Maintenance\Maintenance\Journal\x.log') $false
Test-Eq 'Réinitialisation : dossier voisin'       (Test-ResetKeep 'C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\hosts-sauvegardes2\x.txt') $false
$csrc = [IO.File]::ReadAllText((Join-Path $root 'src\91-fermeture.ps1'), $utf8)
Test-Eq 'Réinitialisation : sélection par Test-ResetKeep' ($csrc -match 'if \(Test-ResetKeep \$x\.FullName\) \{ continue \}' -and $csrc -match 'versions sauvegardées du fichier hosts') $true
# revue 1.20.16 (X-03) : sauvegardes qui servent à annuler un changement gardées par la réinitialisation
Import-SrcFunction 'Get-LogPath'
$LogDir = 'C:\ProgramData\Oliv_Maintenance\Maintenance'; $LogCats = @{ Etat = '_etat'; Demarrage = 'Systeme\Applications au demarrage'; TachesSuppr = 'Services et taches\Taches supprimees'; Journal = 'Journal' }
Test-Eq 'X-03 : stratégie locale d''origine gardée'     (Test-ResetKeep "$LogDir\_etat\gpo-sauvegarde\Registry_origine.pol") $true
Test-Eq 'X-03 : gpt.ini d''origine gardé'               (Test-ResetKeep "$LogDir\_etat\gpo-sauvegarde\gpt_origine.ini") $true
Test-Eq 'X-03 : copie datée de la stratégie supprimée'  (Test-ResetKeep "$LogDir\_etat\gpo-sauvegarde\Registry_20261120-100000-000.pol") $false
Test-Eq 'X-03 : entrée de démarrage retirée gardée'     (Test-ResetKeep "$LogDir\Systeme\Applications au demarrage\20261120-100000_Teams.reg") $true
Test-Eq 'X-03 : export d''entrée orpheline gardé'       (Test-ResetKeep "$LogDir\_etat\entrees-retirees\20261120-100000_X.reg") $true
Test-Eq 'X-03 : journal toujours supprimé'              (Test-ResetKeep "$LogDir\Journal\2026-12.log") $false
Test-Eq 'X-03 : copie de tâche supprimée gardée'        (Test-ResetKeep "$LogDir\Services et taches\Taches supprimees\20261219-100000-000_Maj.xml") $true
Test-Eq 'X-03 : dossier voisin de Demarrage supprimé'   (Test-ResetKeep "$LogDir\Systeme\Applications au demarrage2\x.reg") $false
Test-Eq 'X-03 : confirmation à jour'                    ($csrc -match 'stratégie locale d''origine, sauvegardes des applications retirées du démarrage') $true

# ---------- lot 3 : Recall jamais appliqué d'un coup, avertissement de suppression des captures (A-01)
$TweakDataLoss = Get-SrcValue 'TweakDataLoss'; $recV = Get-SrcValue 'TweakRecValue'; $recP = Get-SrcValue 'TweakRec'
Test-Eq 'Recall : hors des recommandations'      (@($TweakDataLoss.Keys | Where-Object { $recV.ContainsKey($_) -or $recP[$_] -eq 'V' }).Count) 0
Test-Eq 'Recall : pastille orange'               $recP['Recall'] 'O'
Import-SrcFunction 'Get-TweakDataLossLine'
$rl = [pscustomobject]@{ Tweak = [pscustomobject]@{ Id = 'Recall' } }; $ro = [pscustomobject]@{ Tweak = [pscustomobject]@{ Id = 'WebSearch' } }
Test-Eq 'Recall : avertissement à la désactivation' @(Get-TweakDataLossLine @(@{ R = $rl; V = $false }, @{ R = $ro; V = $false })).Count 1
Test-Eq 'Recall : rien à l''activation'           @(Get-TweakDataLossLine @(@{ R = $rl; V = $true })).Count 0
Test-Eq 'Recall : confirmations averties'        ([regex]::Matches($code, 'Get-TweakDataLossLine \$diff|Get-TweakDataLossLine @\(\$tw').Count) 4

# ---------- lot 6 : cohérence du catalogue des réglages (A-15), pastilles et valeurs conseillées (A-02, A-04, A-05, A-06, A-08, A-14)
$Build = 26100; $WinDisplayVer = '24H2'; $ADV = Get-SrcValue 'ADV'; $CDM = Get-SrcValue 'CDM'
$catTw = @(Get-SrcValue 'Tweaks'); $EffectInfo = Get-SrcValue 'EffectInfo'
$catIds = @($catTw | ForEach-Object { "$($_.Id)" })
Test-Eq 'Catalogue : identifiants uniques'       (@($catIds | Sort-Object -Unique).Count) $catIds.Count
Test-Eq 'Catalogue : pastille d''un réglage connu' (@($recP.Keys | Where-Object { $_ -notin $catIds }) -join ', ') ''
Test-Eq 'Catalogue : valeur d''un réglage connu'  (@($recV.Keys | Where-Object { $_ -notin $catIds }) -join ', ') ''
Test-Eq 'Catalogue : pastilles V, O ou R'        (@($recP.Keys | Where-Object { $recP[$_] -notin 'V', 'O', 'R' }) -join ', ') ''
Test-Eq 'Catalogue : valeur conseillée avec pastille' (@($recV.Keys | Where-Object { -not $recP.ContainsKey($_) }) -join ', ') ''
Test-Eq 'Catalogue : aucune perte de données en vert' (@($TweakDataLoss.Keys | Where-Object { $recP[$_] -eq 'V' -or $recV.ContainsKey($_) }) -join ', ') ''
# valeur conseillée : booléen pour un interrupteur, option visible pour un choix
$catBad = @(foreach ($tw in $catTw) {
    $id = "$($tw.Id)"; if (-not $recV.ContainsKey($id)) { continue }; $v = $recV[$id]
    if ($tw.Kind -eq 'Choice') { if (-not @($tw.Options | Where-Object { "$($_.V)" -eq "$v" -and -not $_.H }).Count) { $id } }
    elseif ($v -isnot [bool]) { $id }
})
Test-Eq 'Catalogue : valeur conseillée applicable' ($catBad -join ', ') ''
Test-Eq 'Catalogue : effet connu'                (@($catTw | Where-Object { -not $EffectInfo.ContainsKey("$($_.Effect)") } | ForEach-Object { $_.Id }) -join ', ') ''
# conditions connues de Test-Need (cas de ses deux switch)
$needFn = $main.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Test-Need' }, $true)
$needKnown = @([regex]::Matches($needFn.Extent.Text, "(?m)^\s*'(\w+)' \{") | ForEach-Object { $_.Groups[1].Value })
Test-Eq 'Catalogue : condition connue'           (@($catTw | Where-Object { $_.Need } | ForEach-Object { "$($_.Need)" -split '\|' } | Where-Object { $_ -notin $needKnown }) -join ', ') ''
Test-Eq 'Catalogue : condition Entreprise utilisée' (@($catTw | Where-Object { "$($_.Need)" -split '\|' -contains 'Entreprise' }).Id -join ', ') 'SettingsAgent'
# effet annoncé conforme à la description (réouverture / relance du logiciel : pas « Immédiatement »)
Test-Eq 'Catalogue : effet à la réouverture'     (@($catTw | Where-Object { "$($_.Desc)" -match 'réouverture|relance' -and $_.Effect -eq 'I' } | ForEach-Object { $_.Id }) -join ', ') ''
# description « à laisser actif » : jamais coupé par les recommandations
Test-Eq 'Catalogue : « à laisser actif » respecté' (@($catTw | Where-Object { "$($_.Desc)" -match 'à laisser actif' -and $recV.ContainsKey("$($_.Id)") -and $recV["$($_.Id)"] -eq $false } | ForEach-Object { $_.Id }) -join ', ') ''
Test-Eq 'Catalogue : préférences non conseillées' (@('TaskView', 'ClassicMenu', 'TrackDocs', 'ErrorReports') | Where-Object { $recV.ContainsKey($_) }).Count 0
Test-Eq 'Catalogue : ancien Copilot en orange'   $recP['WindowsCopilot'] 'O'
$wcTw = @($catTw | Where-Object { $_.Id -eq 'WindowsCopilot' })[0]
Test-Eq 'Catalogue : ancien Copilot lu dans HKCU' ($wcTw.Reg[0].P -like 'HKCU\*' -and @($wcTw.Reg | Where-Object { $_.P -like 'HKLM\*' }).Count -eq 1) $true
$catSrc = [IO.File]::ReadAllText((Join-Path $root 'src\10-catalogue.ps1'), $utf8)
Test-Eq 'Catalogue : LSA Windows 10 non conseillée' ($catSrc -match "if \(\`$Build -lt 22621\) \{ \`$TweakRec\['LsaPpl'\] = 'R'; \[void\]\`$TweakRecValue\.Remove\('LsaPpl'\) \}") $true
# N-05 (lot 7) : règles du pare-feu réglées en arrière-plan (Start-RdpFirewall, 40-reglages.ps1)
Test-Eq 'Catalogue : Bureau à distance et pare-feu' ($catSrc -match 'PostSet=\{ Start-RdpFirewall' -and $code -match "Enable-NetFirewallRule -Group '@FirewallAPI\.dll,-28752'" -and $code -match "Disable-NetFirewallRule -Group '@FirewallAPI\.dll,-28752'") $true

# ---------- lot 6 : veille prolongée lue de la même façon par les deux réglages (A-09)
Import-SrcFunction 'Test-HibernateOn'
Test-Eq 'Veille prolongée : valeur 1'            (Test-HibernateOn 1 $null) $true
Test-Eq 'Veille prolongée : valeur 0'            (Test-HibernateOn 0 1) $false
Test-Eq 'Veille prolongée : défaut seul actif'   (Test-HibernateOn $null 1) $true
Test-Eq 'Veille prolongée : défaut seul inactif' (Test-HibernateOn $null 0) $false
Test-Eq 'Veille prolongée : rien d''écrit'        (Test-HibernateOn $null $null) $true
Test-Eq 'Veille prolongée : getters communs'     ([regex]::Matches($catSrc, 'Test-HibernateOn \(Get-RegValue').Count) 2
$Build = $null

# ---------- lot 3 : variables d'environnement changées depuis l'affichage, rien n'est écrit (F-02)
Import-SrcFunction 'Test-EnvStale'
$ev = [pscustomobject]@{ Name = 'Path'; Value = 'C:\A;C:\B' }
Test-Eq 'Variables : inchangée'                  (Test-EnvStale $ev ([pscustomobject]@{ Name = 'Path'; Value = 'C:\A;C:\B' })) $false
Test-Eq 'Variables : changée entre-temps'        (Test-EnvStale $ev ([pscustomobject]@{ Name = 'Path'; Value = 'C:\A;C:\B;C:\Outil\bin' })) $true
Test-Eq 'Variables : supprimée entre-temps'      (Test-EnvStale $ev $null) $true
Test-Eq 'Variables : nouvelle apparue entre-temps' (Test-EnvStale $null $ev) $true
Test-Eq 'Variables : nouvelle toujours absente'  (Test-EnvStale $null $null) $false
$vsrc = [IO.File]::ReadAllText((Join-Path $root 'src\79f-outils-environnement.ps1'), $utf8)
Test-Eq 'Variables : relue avant chaque écriture' ([regex]::Matches($vsrc, 'if \(-not \(Confirm-EnvFresh ').Count) 3

# ---------- lot 3 : historiques lus et complétés en même temps (D-11), script winget écrit par handle (N-01)
if (Test-NativeType 'SharedFile' 'Historiques lus et complétés en même temps (D-11)') {
    $hf = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N') + '.jsonl')
    try {
        [_OlivM.SharedFile]::AppendText($hf, '{"N":1}' + "`r`n")
        # écrivain ouvert (AppendAllText d'une autre tâche : partage en lecture) pendant la lecture
        $wfs = [IO.FileStream]::new($hf, 'Append', 'Write', 'Read')
        try { $rl2 = @([_OlivM.SharedFile]::ReadLines($hf)) } finally { $wfs.Dispose() }
        Test-Eq 'Historique : lu pendant un ajout'     $rl2.Count 1
        # lecteur ouvert pendant l'ajout
        $rfs = [IO.FileStream]::new($hf, 'Open', 'Read', 'ReadWrite, Delete')
        try { [_OlivM.SharedFile]::AppendText($hf, '{"N":2}' + "`r`n") } finally { $rfs.Dispose() }
        Test-Eq 'Historique : ajout pendant la lecture' @([_OlivM.SharedFile]::ReadLines($hf)).Count 2
    } finally { Remove-Item -LiteralPath $hf -ErrorAction SilentlyContinue }
}
Test-Eq 'Historique : plus de ReadAllLines ni AppendAllText' ($code -match 'ReadAllLines\(\$(f|Path)\b|AppendAllText\(\$f, \(ConvertTo-Json|AppendAllText\(\(Join-Path \$Sync\.LogRoot') $false
if (Test-NativeType 'SafeFs' 'Script winget écrit par handle (N-01)') {
    $wt = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N'))
    $wtT = Join-Path $wt 'Temp'; $wtA = Join-Path $wt 'ailleurs'
    foreach ($d in $wtT, $wtA) { [void][IO.Directory]::CreateDirectory($d) }
    & cmd.exe /d /c mklink /J (Join-Path $wtT 'piege') $wtA | Out-Null
    try {
        [_OlivM.SafeFs]::WriteFile((Join-Path $wtT 'winget-1\run.cmd'), $wtT, [Text.Encoding]::ASCII.GetBytes('@echo off'))
        Test-Eq 'Script winget : dossier et fichier créés' ([IO.File]::ReadAllText((Join-Path $wtT 'winget-1\run.cmd'))) '@echo off'
        [_OlivM.SafeFs]::WriteFile((Join-Path $wtT 'winget-1\run.cmd'), $wtT, [Text.Encoding]::ASCII.GetBytes('@echo on'))
        Test-Eq 'Script winget : fichier remplacé'      ([IO.File]::ReadAllText((Join-Path $wtT 'winget-1\run.cmd'))) '@echo on'
        $pw = 'écrit'; try { [_OlivM.SafeFs]::WriteFile((Join-Path $wtT 'piege\run.cmd'), $wtT, [byte[]]@(65)) } catch { $pw = 'refusé' }
        Test-Eq 'Script winget : jonction refusée'      ('{0}|{1}' -f $pw, @([IO.Directory]::GetFileSystemEntries($wtA)).Count) 'refusé|0'
    } finally { try { $j = Join-Path $wtT 'piege'; if ([IO.Directory]::Exists($j)) { [IO.Directory]::Delete($j, $false) }; [IO.Directory]::Delete($wt, $true) } catch { $null = $_ } }
}
$gsrc = [IO.File]::ReadAllText((Join-Path $root 'src\20c-taches-worker.ps1'), $utf8)
Test-Eq 'Script winget : plus d''écriture par nom' ($gsrc -match '\[_OlivM\.SafeFs\]::WriteFile\(\(Join-Path \$dir ''run\.cmd''\)' -and $gsrc -notmatch 'WriteAllText\(\(Join-Path \$dir') $true

# ---------- lot 3 : Wi-Fi exportés hors de %TEMP% (N-02), hosts sans copie unique (F-07), .part retiré (I-08)
$wsrc2 = [IO.File]::ReadAllText((Join-Path $root 'src\79d-outils-wifi.ps1'), $utf8)
Test-Eq 'Wi-Fi : export dans un dossier protégé'  ($wsrc2 -match 'CreateDirectory\(\$dir, \$ds\)' -and $wsrc2 -match 'SetAccessRuleProtection\(\$true' -and $wsrc2 -notmatch 'Join-Path \$env:TEMP \(''olivm-wifi-') $true
$hsrc = [IO.File]::ReadAllText((Join-Path $root 'src\79b-outils-hosts.ps1'), $utf8)
Test-Eq 'Hosts : vidage DNS une seule fois'      ([regex]::Matches($hsrc, 'ipconfig\.exe').Count) 1
$lsrc2 = [IO.File]::ReadAllText((Join-Path $root 'lancer.ps1'), $utf8)
Test-Eq 'Lancement : .part retiré après échec'    ($lsrc2 -match '\} catch \{\s+#[^\r\n]*\s+if \(\$tmp\) \{ Remove-Item -LiteralPath \$tmp') $true

# ---------- lot 4 : fonctions définies deux fois (G-01), contrôle du build
$bAst = [System.Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText((Join-Path $root 'build.ps1'), $utf8), [ref]$null, [ref]$null)
$bFn = $bAst.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-DuplicateFunction' }, $true)
Test-Eq 'Build : contrôle des doublons présent'   ([bool]$bFn) $true
if ($bFn) {
    . ([scriptblock]::Create($bFn.Extent.Text))
    Test-Eq 'Doublons : deux définitions refusées'   (@(Get-DuplicateFunction "function Get-A { 1 }`nfunction Get-B { 2 }`nif (`$x) { function get-a { 3 } }") -join ',') 'get-a'
    Test-Eq 'Doublons : fonctions locales admises'   @(Get-DuplicateFunction "function Get-A { function Get-C { } }`nfunction Get-B { function Get-C { } }`n`$s = { function Get-A { } }").Count 0
    Test-Eq 'Doublons : aucun dans le script'        (@(Get-DuplicateFunction $code) -join ',') ''
    $dupH = @(foreach ($a in @($asts | Select-Object -Skip 1)) { Get-DuplicateFunction $a.Extent.Text })
    Test-Eq 'Doublons : aucun dans les scripts embarqués' ($dupH -join ',') ''
}
$bsrc = [IO.File]::ReadAllText((Join-Path $root 'build.ps1'), $utf8)
Test-Eq 'Build : doublons bloquants'             ([regex]::Matches($bsrc, '\$errors\.Add\("Fonction définie deux fois').Count) 2

# ---------- lot 4 : recherche dans les Paramètres (G-01)
Test-Eq 'Paramètres : recherche sans Get-UiText' ($code -match 'function Get-SettingsText\(\$El\)' -and $code -notmatch '\(Get-UiText \$(_|c)\)\.Contains') $true
if (Test-Prereq ([Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA') 'Recherche dans les Paramètres (G-01) : thread STA requis (WPF)') {
    Add-Type -AssemblyName PresentationFramework
    # dans l'ordre de l'application : la Get-UiText de la recherche globale chargée aussi
    Import-SrcFunction Get-PlainText, Get-SettingsText, Get-UiByUid, Set-SettingsFilter, Get-UiText
    function New-SetCard([string]$Title, [string]$Choice) {
        $p = [Windows.Controls.StackPanel]::new()
        $t = [Windows.Controls.TextBlock]::new(); $t.Text = $Title; [void]$p.Children.Add($t)
        if ($Choice) { $cb = [Windows.Controls.CheckBox]::new(); $cb.Content = $Choice; $cb.Uid = 'setchoice'; [void]$p.Children.Add($cb) }
        $p
    }
    $sc1 = New-SetCard 'Thème de l''interface' 'Mode sombre'; $sc2 = New-SetCard 'Zone de notification' 'Réduire au lieu de fermer'
    $SetUI = @{ SecList = @{ A = @($sc1, $sc2) }; SecFirst = @{ A = [Windows.Controls.Border]::new() }; SecBtns = @{ A = [Windows.Controls.Button]::new() }; FindHint = [Windows.Controls.TextBlock]::new(); FindNone = [Windows.Controls.TextBlock]::new() }
    Set-SettingsFilter 'theme'
    Test-Eq 'Paramètres : carte trouvée par son titre' ('{0}|{1}|{2}' -f $sc1.Visibility, $sc2.Visibility, $SetUI.FindNone.Visibility) 'Visible|Collapsed|Collapsed'
    Set-SettingsFilter 'Réduire'
    Test-Eq 'Paramètres : carte trouvée par un choix' ('{0}|{1}' -f $sc1.Visibility, $sc2.Visibility) 'Collapsed|Visible'
    Set-SettingsFilter 'introuvable'
    Test-Eq 'Paramètres : aucun réglage'             ('{0}|{1}' -f $sc1.Visibility, $SetUI.FindNone.Visibility) 'Collapsed|Visible'
    Set-SettingsFilter ''
    Test-Eq 'Paramètres : recherche effacée'         ('{0}|{1}' -f $sc1.Visibility, $sc2.Visibility) 'Visible|Visible'
}

# ---------- lot 4 : file d'attente, redémarrage reporté, lancements directs (H-01 à H-07)
Import-SrcFunction Test-QueueBlocked, Test-RebootDefer, Get-DeferredReboot, ConvertTo-RunKey, Get-RunSignature, Get-RunDuplicate, Get-DirectRunBlock, Get-RunJob, Test-RunBusy, Request-Run, Start-NextQueued, Get-QueueNote, Get-RestNote, Get-CloseWarning, Get-RunningTask
$qNow = [DateTime]'2026-12-01 10:00'
Test-Eq 'File : aucun redémarrage programmé'     (Test-QueueBlocked $null $qNow) $false
Test-Eq 'File : redémarrage programmé, bloquée'  (Test-QueueBlocked ([DateTime]'2026-12-01 17:30') $qNow) $true
Test-Eq 'File : redémarrage en cours, bloquée'   (Test-QueueBlocked ([DateTime]'2026-12-01 09:58') $qNow) $true
Test-Eq 'File : redémarrage ancien, débloquée'   (Test-QueueBlocked ([DateTime]'2026-12-01 09:50') $qNow) $false
Test-Eq 'Redémarrage : reporté si file'           ('{0}|{1}|{2}' -f (Test-RebootDefer 1 $false), (Test-RebootDefer 0 $true), (Test-RebootDefer 0 $false)) 'True|True|False'
$dr = Get-DeferredReboot @(@{ Intro = 'Mises à jour installées.'; Reason = 'pour finaliser les mises à jour' }, @{ Intro = 'Mises à jour installées.'; Reason = 'pour finaliser les mises à jour' }, @{ Intro = 'Constructeur installé.'; Reason = 'pour finaliser les mises à jour' })
Test-Eq 'Redémarrage : demandes regroupées'       ('{0}|{1}' -f ($dr.Intro -replace "`n", '/'), $dr.Reason) 'Mises à jour installées./Constructeur installé.|pour finaliser les mises à jour'
Test-Eq 'Redémarrage : raisons différentes'       (Get-DeferredReboot @(@{ Intro = 'A'; Reason = 'r1' }, @{ Intro = 'B'; Reason = 'r2' })).Reason 'pour finaliser les mises à jour et les modifications en attente'
$sg1 = Get-RunSignature @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = @('Temp', 'Cache'); Z = 1 }; Label = 'Nettoyage' }
$prm2 = @{}; $prm2.Z = 1; $prm2.Clean = @('Temp', 'Cache')
Test-Eq 'File : signature stable'                 ($sg1 -eq (Get-RunSignature @{ Kind = 'Worker'; Ids = @('Clean'); Params = $prm2; Label = 'autre libellé' })) $true
Test-Eq 'File : paramètres différents'            ($sg1 -eq (Get-RunSignature @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = @('Temp'); Z = 1 } })) $false
Test-Eq 'File : doublon en file / en cours'       ('{0}|{1}|{2}' -f (Get-RunDuplicate 'x' @('y', 'x') ''), (Get-RunDuplicate 'x' @() 'x'), (Get-RunDuplicate 'x' @('y') 'z')) 'queue|run|'
Test-Eq 'Lancement direct : constructeur'         ((Get-DirectRunBlock $false $true @()) -like 'Installation des mises à jour constructeur*') $true
Test-Eq 'Lancement direct : file non vide'        ((Get-DirectRunBlock $false $false @('Nettoyage')) -like '*file d''attente : Nettoyage.*') $true
Test-Eq 'Lancement direct : possible'             (Get-DirectRunBlock $false $false @()) ''
# Request-Run et Start-NextQueued avec $Sync simulé (fonctions d'interface remplacées)
$QLog = [Collections.Generic.List[string]]::new()
function global:Show-Toast([string]$Text, [bool]$Ok = $true) { $QLog.Add("toast:$Text") }
function global:Update-QueueInfo { }
function global:Write-UiLog { $null = $args }
function global:Start-RunItem([hashtable]$Item) { $QLog.Add("start:$($Item.Label)"); $true }
function global:Complete-RunChain { $QLog.Add('fin') }
$RunQueue = [Collections.Generic.List[object]]::new(); $BgJobs = @{}; $RunCur = @{ Sig = $null }
$Sync = @{ Running = $true; OemInstalling = $false; RebootAt = $null; OemRunning = $false; Selected = @('WuInstall'); TaskIdx = 1 }
$cl = @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = @('Temp') }; Label = 'Nettoyage' }
[void](Request-Run $cl); [void](Request-Run @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = @('Temp') }; Label = 'Nettoyage' })
Test-Eq 'File : doublon refusé'                   ('{0}|{1}' -f $RunQueue.Count, $QLog[-1]) '1|toast:Déjà en file d''attente : Nettoyage'
$RunCur.Sig = Get-RunSignature @{ Kind = 'Oem'; Ids = @('bios'); Label = 'Mises à jour constructeur' }
$Sync.Running = $false; $Sync.OemInstalling = $true
Test-Eq 'File : doublon de l''action en cours'    ('{0}|{1}' -f (Request-Run @{ Kind = 'Oem'; Ids = @('bios'); Label = 'Mises à jour constructeur' }), $QLog[-1]) 'False|toast:Déjà en cours : Mises à jour constructeur'
$Sync.OemInstalling = $false; $Sync.RebootAt = [DateTime]::Now.AddMinutes(2); $QLog.Clear()
Start-NextQueued
Test-Eq 'File : rien lancé, redémarrage programmé' ('{0}|{1}' -f $RunQueue.Count, $QLog.Count) '1|0'
$Sync.RebootAt = $null
Start-NextQueued
Test-Eq 'File : suite lancée, redémarrage annulé' ('{0}|{1}' -f $RunQueue.Count, ($QLog -join ',')) '0|start:Nettoyage'
Start-NextQueued
Test-Eq 'File : fin de chaîne'                    ($QLog -join ',') 'start:Nettoyage,fin'
# textes d'interruption et de fermeture avec une file non vide (H-03, H-04)
$RunQueue.Add(@{ Kind = 'Oem'; Ids = @('bios'); Label = 'Mises à jour constructeur' })
$Sync.Running = $true; $Sync.Selected = @('SoftUpgrade'); $Sync.TaskIdx = 1; $Sync.ChildName = $null
$TaskLabels = @{ SoftUpgrade = 'Mises à jour des logiciels' }; $TreeUI = @{ Job = $null; DelJob = $null }
Test-Eq 'Interruption : file mentionnée'          ((Get-RestNote) -replace "`n", '/') '//Actions en file d''attente non lancées : Mises à jour constructeur.'
Test-Eq 'Fermeture : file mentionnée'             ((Get-CloseWarning) -like '*Actions en file d''attente non lancées : Mises à jour constructeur.') $true
$Sync.Running = $false
Test-Eq 'Fermeture : file seule'                  ((Get-CloseWarning) -like 'Des actions attendent dans la file d''attente, *') $true
$qsrc = [IO.File]::ReadAllText((Join-Path $root 'src\83-execution.ps1'), $utf8)
Test-Eq 'Interruption : file vidée sur arrêt'     ($qsrc -match 'if \(\$Sync\.Cancel -or \$Sync\.Aborted\) \{ Clear-RunQueue') $true
Test-Eq 'Lancement direct : contrôlé'             ($qsrc -match 'if \(-not \$Queued\) \{\s+if \(-not \(Test-DirectRunAllowed\)\)') $true
$wsrc3 = [IO.File]::ReadAllText((Join-Path $root 'src\51-windows-update.ps1'), $utf8)
Test-Eq 'Redémarrage : reporté avant toute question' ($wsrc3 -match 'function Request-Reboot[^\n]*\n(\s*#[^\n]*\n)*\s*if \(Test-RebootDefer \$RunQueue\.Count \(Test-RunBusy\)\)') $true
$Sync = $null; $RunQueue = $null; $SetUI = $null

# ---------- lot 5 (revue 1.20.6) : bugs de gravité moyenne et basse
# B-04 : retéléchargement seulement pour les échecs dus aux fichiers de la mise à jour
Import-SrcFunction Test-WuRefetchCode
Test-Eq 'WU : 0x80246007 retéléchargée'           ('{0}|{1}|{2}' -f (Test-WuRefetchCode 0x80246007L), (Test-WuRefetchCode ([int64]-2145099769)), (Test-WuRefetchCode 0x8024200DL)) 'True|True|True'
Test-Eq 'WU : codes sans rapport écartés'         ('{0}|{1}|{2}|{3}' -f (Test-WuRefetchCode 0x80240022L), (Test-WuRefetchCode 0x8024200BL), (Test-WuRefetchCode 0x80242006L), (Test-WuRefetchCode 0x80246008L)) 'False|False|False|False'
$wsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\20b-taches-worker.ps1'), $utf8)
Test-Eq 'WU : interruption du téléchargement'     (([regex]::Matches($wsrc5, 'if \(& \$dlStop\) \{')).Count) 2
Test-Eq 'WU : rien retéléchargé, pas de 2e essai' ($wsrc5 -match '\$dlInfo\.Tot -eq 0') $true
Test-Eq 'Heure : code de retour de w32tm lu'      ($wsrc5 -match '\$srcErr = \$LASTEXITCODE -ne 0') $true
# A-03 : référence des réglages propre à chaque compte
Import-SrcFunction Get-TweakRefPath, Read-TweakReference, Read-JsonState, Write-FileAtomic
Test-Eq 'Référence : fichier par compte'          (Split-Path -Leaf (Get-TweakRefPath 'C:\x' 'S-1-5-21-11-22-33-1001')) 'reglages-reference-S-1-5-21-11-22-33-1001.json'
Test-Eq 'Référence : SID invalide'                (Split-Path -Leaf (Get-TweakRefPath 'C:\x' '..\autre')) 'reglages-reference-inconnu.json'
$l5 = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($l5)
try {
    $TweakRefSid = 'S-1-5-21-11-22-33-1001'; $TweakRefFile = Get-TweakRefPath $l5 $TweakRefSid
    Write-FileAtomic $TweakRefFile '{"Sid":"S-1-5-21-11-22-33-1002","Win":"a","Values":{"X":true}}'
    Test-Eq 'Référence : autre compte ignorée'      ($null -eq (Read-TweakReference)) $true
    Write-FileAtomic $TweakRefFile '{"Sid":"S-1-5-21-11-22-33-1001","Win":"b","Values":{"X":true}}'
    Test-Eq 'Référence : même compte lue'           (Read-TweakReference).Win 'b'
    # B-09 : deux lignes tronquées complémentaires ne forment plus une entrée
    $jl5 = Join-Path $l5 'h.jsonl'
    [IO.File]::WriteAllLines($jl5, [string[]]@('{"Name":"A","N":1}', '{"Name":"B"', '"N":2}', '{"Name":"C","N":3}'), [Text.UTF8Encoding]::new($false))
    $rd5 = @(Read-JsonLine $jl5 'test')
    Test-Eq 'JSON Lines : lignes tronquées non fusionnées' (($rd5 | ForEach-Object { $_.Name }) -join ',') 'A,C'
} finally { try { [IO.Directory]::Delete($l5, $true) } catch { $null = $_ } }
$TweakRefSid = $null; $TweakRefFile = $null
# G-04 : applications d'une configuration à installer
Import-SrcFunction Get-ConfigAppTodo
$inst5 = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase); [void]$inst5.Add('7zip.7zip')
$tiles5 = @{ '7zip.7zip' = 1; 'Google.Chrome' = 1 }
Test-Eq 'Configuration : déjà installée écartée'  ((Get-ConfigAppTodo @('7zip.7zip', 'Google.Chrome', 'Google.Chrome', 'Inconnu.App') $tiles5 $inst5) -join ',') 'Google.Chrome'
$psrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\81-parametres.ps1'), $utf8)
Test-Eq 'Configuration : inventaire exigé'        (([regex]::Matches($psrc5, 'Test-AppsInventoryReady\)\)')).Count) 2
Test-Eq 'Configuration : positions oubliées'      ($psrc5 -match '\$WinPos\.Enabled = \[bool\]\$P\.Positions; if \(-not \$WinPos\.Enabled\) \{ \$WinPos\.W = @\{\} \}') $true
# G-09 : ordre des cartes importé validé
Import-SrcFunction Test-CardOrderLine, ConvertFrom-CardOrderLine
Test-Eq 'Ordre des cartes : lignes invalides'     ('{0}|{1}|{2}|{3}' -f (Test-CardOrderLine 'Maint|Nettoyage|0|2'), (Test-CardOrderLine 'Maint|Nettoyage|x|2'), (Test-CardOrderLine 'Maint|Nettoyage|0|-1'), (Test-CardOrderLine 'Maint|0|2')) 'True|False|False|False'
$co5 = @(ConvertFrom-CardOrderLine @('Maint|Nettoyage|1|3', 'abîmée', 'Maint|Disque|x|0'))
Test-Eq 'Ordre des cartes : analyse'              ('{0}|{1}|{2}|{3}' -f $co5.Count, $co5[0].Key, $co5[0].Col, $co5[0].Pos) '1|Maint|Nettoyage|1|3'
# F-04 : hosts, première ligne gagnante et nom remplacé
Import-SrcFunction Get-HostsEntry, Get-HostsPair, Get-HostsMap, Remove-HostsName
$hm5 = Get-HostsMap ("0.0.0.0 site.com`r`n192.168.1.5 site.com")
Test-Eq 'Hosts : première ligne gagnante'         $hm5['site.com'] '0.0.0.0'
Test-Eq 'Hosts : nom retiré de sa ligne'          (Remove-HostsName ("# c`r`n0.0.0.0 site.com autre.com # pub`r`n0.0.0.0 SITE.com") 'site.com') ("# c`r`n0.0.0.0`tautre.com`t# pub")
Test-Eq 'Hosts : autre nom inchangé'              (Remove-HostsName ("0.0.0.0 a.com") 'b.com') '0.0.0.0 a.com'
# F-08 : relecture après activation par Select-WinLicense
Import-SrcFunction Select-WinLicense
$wl5 = Select-WinLicense @([pscustomobject]@{ Name = 'ESU'; LicenseIsAddon = $true; LicenseStatus = 1 }, [pscustomobject]@{ Name = 'Windows'; LicenseIsAddon = $false; LicenseStatus = 0 })
Test-Eq 'Licence : complément activé écarté'      $wl5.Name 'Windows'
$lsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\79c-outils-licence.ps1'), $utf8)
Test-Eq 'Licence : relecture par Select-WinLicense' (([regex]::Matches($lsrc5, '\$p = Select-WinLicense @\(Get-CimInstance')).Count) 2
# F-09 : services, délai maximal
$ssrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\79-services.ps1'), $utf8)
Test-Eq 'Services : délai maximal de 60 s'        ($ssrc5 -match 'WaitForStatus\(\$Status, \[TimeSpan\]::FromSeconds\(60\)\)' -and $ssrc5 -notmatch '(Stop|Start)-Service -Name \$a\.Name') $true
# H-08 : application préinstallée confirmée par le paquet Appx
$AppxCatalog = Get-SrcValue 'AppxCatalog'; $AppxNames = @{}; foreach ($a5 in $AppxCatalog) { $AppxNames["$($a5.N)"] = $a5 }
Import-SrcFunction Get-SoftAppx
$Sync = @{ WgResult = $null }
Test-Eq 'Bloatwares : MSI homonyme écarté'        ($null -eq (Get-SoftAppx @{ Id = 'Microsoft.PowerAutomateDesktop'; LocalId = 'Microsoft.PowerAutomateDesktop' } @('Microsoft.BingNews'))) $true
Test-Eq 'Bloatwares : paquet Appx présent'        (Get-SoftAppx @{ Id = 'Clipchamp.Clipchamp'; LocalId = 'Clipchamp.Clipchamp' } @('Clipchamp.Clipchamp')).N 'Clipchamp.Clipchamp'
Test-Eq 'Bloatwares : nom de famille exact'       (Get-SoftAppx @{ Id = 'MSIX\Microsoft.BingNews_4.1_x64__8wekyb3d8bbwe'; Pfn = 'Microsoft.BingNews_8wekyb3d8bbwe' } @()).N 'Microsoft.BingNews'
Test-Eq 'Bloatwares : liste inconnue, comme avant' (Get-SoftAppx @{ Id = 'Microsoft.PowerAutomateDesktop' }).N 'Microsoft.PowerAutomateDesktop'
$Sync = $null
# I-04 : exe stable jamais rétrogradé
Import-SrcFunction Test-StableReplace
Test-Eq 'Exe stable : plus ancien refusé'         ('{0}|{1}|{2}|{3}|{4}' -f (Test-StableReplace '1.20.6.0' '1.20.7.0'), (Test-StableReplace '1.20.10.0' '1.20.9.0'), (Test-StableReplace '1.20.7.0' '1.20.7.0'), (Test-StableReplace '1.20.7.0' ''), (Test-StableReplace '' '1.20.7.0')) 'False|True|True|True|False'
$zsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\93-zone-notification.ps1'), $utf8)
Test-Eq 'Exe stable : versions comparées'         ($zsrc5 -match 'if \(-not \(Test-StableReplace \$vc \$vs\)\)') $true
# I-05 : compte standard
Import-SrcFunction Test-AdminMember
$am5 = @(@{ Sid = 'S-1-5-21-1-500'; Group = $false }, @{ Sid = 'S-1-5-21-1-1000'; Group = $false })
Test-Eq 'Ouverture de session : administrateur'   (Test-AdminMember 'S-1-5-21-1-1000' $am5) 'True'
Test-Eq 'Ouverture de session : compte standard'  (Test-AdminMember 'S-1-5-21-1-1001' $am5) 'False'
Test-Eq 'Ouverture de session : groupe, inconnu'  ($null -eq (Test-AdminMember 'S-1-5-21-1-1001' (@($am5) + @(@{ Sid = 'S-1-5-21-9-512'; Group = $true })))) $true
# I-09 : seuls les liens sont sautés par l'analyse disque
if (Test-NativeType 'DirScan' 'Analyse disque : liens et cloud (I-09)') {
    Test-Eq 'Analyse disque : liens sautés, cloud parcouru' ('{0}|{1}|{2}|{3}' -f [_OlivM.DirScan]::IsLinkTag([uint32]2684354563), [_OlivM.DirScan]::IsLinkTag([uint32]2684354572), [_OlivM.DirScan]::IsLinkTag([uint32]2415919130), [_OlivM.DirScan]::IsLinkTag([uint32]2415943706)) 'True|True|False|False'
}
# F-03 : filtre des variables d'environnement échappé
Import-SrcFunction Test-TextHas, Test-EnvMatch
Test-Eq 'Variables : filtre avec crochet'         ('{0}|{1}|{2}' -f (Test-EnvMatch @{ Name = 'A[1]'; Value = '' } '['), (Test-EnvMatch @{ Name = 'PATH'; Value = 'C:\x' } '*'), (Test-EnvMatch @{ Name = 'Path'; Value = 'C:\Outil' } 'outil')) 'True|False|True'
# D-10 : historique, doublons entre les deux fichiers seulement
Import-SrcFunction Select-HistoryUnique
$hd5 = [DateTime]'2026-12-01 10:15:20'
$hu5 = @(Select-HistoryUnique @([pscustomobject]@{ D = $hd5; Title = 'Réglage X'; Result = 'activé'; Src = 'A' }, [pscustomobject]@{ D = $hd5.AddSeconds(20); Title = 'Réglage X'; Result = 'désactivé'; Src = 'A' }, [pscustomobject]@{ D = $hd5; Title = '7-Zip'; Result = 'réussi'; Src = 'A' }, [pscustomobject]@{ D = $hd5.AddSeconds(5); Title = '7-Zip'; Result = '24 > 25'; Src = 'L' }))
Test-Eq 'Historique : actions distinctes gardées' (@($hu5 | Where-Object { $_.Title -eq 'Réglage X' }).Count) 2
Test-Eq 'Historique : doublon entre fichiers'     (@($hu5 | Where-Object { $_.Title -eq '7-Zip' }).Count) 1
# E-16 : langue d'interface du fichier de réponses
Import-SrcFunction Set-UnattendUiLanguage
$ux5 = '<a><UILanguage>fr-FR</UILanguage></a><b><UILanguage>fr-FR</UILanguage></b>'
Test-Eq 'Clé USB : langue de l''image reprise'     (Set-UnattendUiLanguage $ux5 @('en-US')) '<a><UILanguage>en-US</UILanguage></a><b><UILanguage>en-US</UILanguage></b>'
Test-Eq 'Clé USB : langue du PC présente'         (Set-UnattendUiLanguage $ux5 @('en-US', 'fr-FR')) $ux5
Test-Eq 'Clé USB : image sans lang.ini'           (Set-UnattendUiLanguage $ux5 @()) $ux5
# D-08, D-09, G-02, D-17 : contrôles statiques
$bsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\49-arriere-plan.ps1'), $utf8)
Test-Eq 'Tâches de fond : erreurs au fichier journal' ($bsrc5 -match '"\$\(\$is\.State\)" -eq ''Failed''[^\n]*Write-FileLog' -and $bsrc5 -match 'Close-PsJob \$j \$Key') $true
$dsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\53-diagnostic.ps1'), $utf8)
Test-Eq 'Fenêtres modales hors du minuteur'       ($dsrc5 -notmatch '(?m)^\s*\[void\]\(Show-Dialog' -and $code -match 'Invoke-OutOfTick \{ param\(\$a\) Request-Reboot') $true
$tsrc5 = [IO.File]::ReadAllText((Join-Path $root 'src\82-espace-disque.ps1'), $utf8)
Test-Eq 'Espace disque : pas d''analyse pendant une suppression' ($tsrc5 -match 'function Start-TreeScan \{\s+if \(\$TreeUI\.Job -or \$TreeUI\.DelJob\)') $true
Test-Eq 'Windows Update : refus pendant le constructeur' ($code -match 'if \(\$Sync\.OemInstalling\) \{ Write-UiLog ''Recherche Windows Update non lancée') $true

# ---------- lot 7 : performance (travail lent hors du fil d'interface)
# texte d'une fonction de src (AST)
function Get-SrcFunctionText([string]$Name) {
    $f = $FnMain[$Name]
    if ($f) { $f.Extent.Text } else { '' }
}
# A-07 / I-13 : une seule notification de l'Explorateur par série de réglages, diffusée hors du fil d'interface
Add-Type -AssemblyName WindowsBase
Import-SrcFunction Request-ShellNotify
$ShellNotify = @{ Due = $false }; $sn7 = @{ N = 0 }
$fakeDisp7 = [pscustomobject]@{}; $fakeDisp7 | Add-Member -MemberType ScriptMethod -Name BeginInvoke -Value { $sn7.N++ }
$Window = [pscustomobject]@{ Dispatcher = $fakeDisp7 }
foreach ($i7 in 1..40) { Request-ShellNotify }
Test-Eq 'Réglages : une seule notification par série' $sn7.N 1
$ShellNotify.Due = $false; Request-ShellNotify
Test-Eq 'Réglages : nouvelle série, nouvelle notification' $sn7.N 2
$Window = $null
$ctc7 = Get-SrcFunctionText 'Complete-TweakChangeCore'
Test-Eq 'Réglages : pas de diffusion par réglage'  ($ctc7 -match 'Request-ShellNotify' -and $ctc7 -notmatch 'NotifySettingChange|NotifyShellRefresh') $true
Test-Eq 'Réglages : diffusion groupée hors du fil d''interface' ((Get-SrcFunctionText 'Send-ShellNotify') -match 'NotifyShellChangeAsync') $true
$sys7 = [IO.File]::ReadAllText((Join-Path $root 'native\Systeme.cs'), $utf8)
Test-Eq 'Réglages : diffusion dans le pool .NET, 300 ms' ($sys7 -match 'NotifyShellChangeAsync[\s\S]{0,400}ThreadPool\.QueueUserWorkItem[\s\S]{0,300}SendMessageTimeout\([\s\S]{0,80}?, 2, 300, out r\)') $true
# E-02 : aucune attente active sur le fil d'interface dans la construction différée des pages
foreach ($fn7 in 'Invoke-LazyStep', 'Invoke-LazyNext', 'New-DeferredPage', 'Show-PageContent', 'Update-SearchIndex', 'Test-TweakReference') {
    Test-Eq "Pages différées : pas de Start-Sleep dans $fn7" ((Get-SrcFunctionText $fn7) -match 'Start-Sleep') $false
}
Import-SrcFunction Test-LazyPreWait
$Sync = @{ TwPreSrc = @{ MpX = 'x' }; TwPreDone = $false }
Test-Eq 'Pages différées : lecture anticipée attendue'  (Test-LazyPreWait 5) $true
Test-Eq 'Pages différées : attente limitée à 30 s'      (Test-LazyPreWait 31) $false
$Sync.TwPreDone = $true
Test-Eq 'Pages différées : lecture arrivée'             (Test-LazyPreWait 5) $false
$Sync = @{ TwPreSrc = $null; TwPreDone = $false }
Test-Eq 'Pages différées : aucune lecture lente'        (Test-LazyPreWait 5) $false
$Sync = $null
Test-Eq 'Pages différées : page affichée pendant l''attente' ((Get-SrcFunctionText 'Show-PageContent') -match 'Show-LazyWait' -and (Get-SrcFunctionText 'Invoke-LazyStepCore') -match 'Hide-LazyWait') $true
# E-03 : points de restauration lus en arrière-plan
$rsrc7 = [IO.File]::ReadAllText((Join-Path $root 'src\76-restauration-langues.ps1'), $utf8)
Test-Eq 'Restauration : liste lue en arrière-plan' ((Get-SrcFunctionText 'Show-RestorePointMenu') -notmatch 'Get-ComputerRestorePoint' -and ([regex]::Matches($rsrc7, 'Get-ComputerRestorePoint -ErrorAction')).Count -eq 1 -and (Get-SrcFunctionText 'Start-RestorePointRead') -match 'IsEnabled = \$false[\s\S]*Start-BgJob ''RestPts''') $true
# E-10 : ports et connexions lus en arrière-plan, une seule requête
$nsrc7 = [IO.File]::ReadAllText((Join-Path $root 'src\75-installation-reseau.ps1'), $utf8)
Test-Eq 'Ports : une seule requête, en arrière-plan' (([regex]::Matches($nsrc7, 'Get-NetTCPConnection -')).Count -eq 1 -and (Get-SrcFunctionText 'Show-NetConnection') -notmatch 'Get-NetTCPConnection' -and (Get-SrcFunctionText 'Start-NetConnRead') -match 'Start-BgJob ''NetConn''') $true
Import-SrcFunction Get-ProcName, Get-NetPortLine
$KnownPorts = Get-SrcValue 'KnownPorts'
$ProcNames = @{ 1000 = 'svchost'; 2000 = 'monserveur'; 900 = 'lsass' }
$ls7 = @([pscustomobject]@{ LocalAddress = '0.0.0.0'; LocalPort = 445; OwningProcess = 4 }, [pscustomobject]@{ LocalAddress = '::'; LocalPort = 445; OwningProcess = 4 },
    [pscustomobject]@{ LocalAddress = '127.0.0.1'; LocalPort = 9000; OwningProcess = 2000 }, [pscustomobject]@{ LocalAddress = '0.0.0.0'; LocalPort = 8080; OwningProcess = 2000 },
    [pscustomobject]@{ LocalAddress = '0.0.0.0'; LocalPort = 49664; OwningProcess = 900 })
$pl7 = @(Get-NetPortLine $ls7)
Test-Eq 'Ports : lignes'                          $pl7.Count 3
Test-Eq 'Ports : port connu nommé'                ($pl7[0] -match '^Port 445 .*System .*partage de fichiers') $true
Test-Eq 'Ports : port non standard signalé'       ($pl7[1] -match '^Port 8080 .*monserveur .*non standard') $true
Test-Eq 'Ports : boucle locale écartée'           (@($pl7 | Where-Object { $_ -match '9000' }).Count) 0
Test-Eq 'Ports : ports système regroupés'         $pl7[2] '+ 1 ports système de Windows (RPC dynamiques)'
Test-Eq 'Ports : aucun'                           (@(Get-NetPortLine @()) -join '|') 'aucun'
# F-12 / I-12 : moniteur de ressources
Import-SrcFunction Group-MonProc, Get-MonSorted, Test-TextHas, Test-MonMatch
$mp7 = @(
    [pscustomobject]@{ Pid = 10; Name = 'brave'; Desc = 'Brave Browser'; Path = 'C:\B\brave.exe'; Kind = 1; Created = 300; Cpu = 1.5; Private = 100; Disk = 0; Net = 0 }
    [pscustomobject]@{ Pid = 11; Name = 'brave'; Desc = 'Brave enfant'; Path = 'C:\B\brave.exe'; Kind = 0; Created = 200; Cpu = 2.5; Private = 50; Disk = 1; Net = 2 }
    [pscustomobject]@{ Pid = 4; Name = 'System'; Desc = ''; Path = ''; Kind = 2; Created = 0; Cpu = 0.5; Private = 10; Disk = 0; Net = 0 }
    [pscustomobject]@{ Pid = 20; Name = 'outil'; Desc = 'Outil'; Path = 'C:\O\outil.exe'; Kind = 1; Created = 50; Cpu = 0; Private = 5; Disk = 0; Net = 0 })
$mg7 = Group-MonProc $mp7
Test-Eq 'Moniteur : groupes'                      (@($mg7.Keys | Sort-Object) -join ',') '0|brave,1|outil,2|System'
Test-Eq 'Moniteur : groupe en Applications'       $mg7['0|brave'].Procs.Count 2
Test-Eq 'Moniteur : nom du plus ancien processus' $mg7['0|brave'].Desc 'Brave enfant'
Test-Eq 'Moniteur : totaux du groupe'             ('{0}|{1}|{2}|{3}' -f $mg7['0|brave'].Cpu, $mg7['0|brave'].Mem, $mg7['0|brave'].Disk, $mg7['0|brave'].Net) '4|150|1|2'
Test-Eq 'Moniteur : nom de repli'                 $mg7['2|System'].Desc 'System'
Test-Eq 'Moniteur : filtre par PID et chemin'     ('{0}|{1}|{2}' -f (Test-MonMatch $mg7['0|brave'] '11'), (Test-MonMatch $mg7['1|outil'] 'C:\O'), (Test-MonMatch $mg7['1|outil'] 'brave')) 'True|True|False'
if (Test-NativeType 'ProcMon' 'Moniteur : tri des processus (lot 7)') {
    $ms7 = [Collections.Generic.List[object]]::new(); foreach ($x7 in @(@{ Desc = 'b'; Cpu = 1.0 }, @{ Desc = 'A'; Cpu = 3.0 }, @{ Desc = 'c'; Cpu = 1.0 }, @{ Desc = 'a2'; Cpu = 0.0 })) { $ms7.Add($x7) }
    Test-Eq 'Moniteur : tri par valeur décroissante puis nom' (((Get-MonSorted $ms7 'Cpu' 'Desc' $true) | ForEach-Object { $_.Desc }) -join ',') 'A,b,c,a2'
    Test-Eq 'Moniteur : tri par valeur croissante puis nom'   (((Get-MonSorted $ms7 'Cpu' 'Desc' $false) | ForEach-Object { $_.Desc }) -join ',') 'a2,b,c,A'
    Test-Eq 'Moniteur : tri par nom sans la casse'           (((Get-MonSorted $ms7 $null 'Desc' $false) | ForEach-Object { $_.Desc }) -join ',') 'A,a2,b,c'
    Test-Eq 'Moniteur : tri par nom décroissant'             (((Get-MonSorted $ms7 $null 'Desc' $true) | ForEach-Object { $_.Desc }) -join ',') 'c,b,a2,A'
    Test-Eq 'Moniteur : processus par PID'                   (((Get-MonSorted $mg7['0|brave'].Procs 'Pid' $null $false) | ForEach-Object { $_.Pid }) -join ',') '10,11'
    Test-Eq 'Moniteur : liste d''un élément'                 ((Get-MonSorted $mg7['1|outil'].Procs 'Cpu' $null $true).Count) 1
}
$mon7 = [IO.File]::ReadAllText((Join-Path $root 'src\79-moniteur.ps1'), $utf8)
Test-Eq 'Moniteur : plus de pipeline de tri à chaque relevé' ((Get-SrcFunctionText 'Update-MonList') -notmatch 'Sort-Object|Where-Object' -and (Get-SrcFunctionText 'Group-MonProc') -notmatch 'Sort-Object|Where-Object' -and $mon7 -match 'FindTimer\.Start\(\)') $true
$mcs7 = [IO.File]::ReadAllText((Join-Path $root 'native\Moniteur.cs'), $utf8)
Test-Eq 'Moniteur : collecte TCP désactivée à l''arrêt' ($mcs7 -match 'descs\.Clear\(\)' -and $mcs7 -match 'enabled\.Add\(key\)' -and $mcs7 -match 'byte\[\] rw = new byte\[\] \{ 0 \}') $true
# G-12 : styles lus une fois par reconstruction de l'index
Test-Eq 'Recherche : styles lus une fois'         ((Get-SrcFunctionText 'Add-SearchUnit') -notmatch 'TryFindResource' -and (Get-SrcFunctionText 'Update-SearchIndex') -match '\$SearchUI\.St = ') $true
# H-12 : résumé des logiciels recalculé seulement s'il a changé ou s'il est affiché
Import-SrcFunction Get-SoftCardSig, Test-SoftCardDue
$SoftUI = @{ CardSig = $null }
$sg7 = Get-SoftCardSig @{ Stamp = 'T1' } $false @{ 'winget|B' = $true; 'winget|A' = $true }
Test-Eq 'Logiciels : signature du résumé'         $sg7 'T1|False|winget|A,winget|B'
Test-Eq 'Logiciels : 1er calcul'                  (Test-SoftCardDue $sg7 $false) $true
Test-Eq 'Logiciels : inchangé et masqué'          (Test-SoftCardDue $sg7 $false) $false
Test-Eq 'Logiciels : inchangé mais affiché'       (Test-SoftCardDue $sg7 $true) $true
Test-Eq 'Logiciels : nouvel inventaire'           (Test-SoftCardDue (Get-SoftCardSig @{ Stamp = 'T2' } $false @{}) $false) $true
$SoftUI = $null
Test-Eq 'Logiciels : pas de relecture pendant toute tâche' ((Get-SrcFunctionText 'Update-SoftCard') -notmatch '\$SoftUI\.WasRunning -or \$Sync\.Running -or') $true
# D-07 : minuteurs de remasquage libérés
Test-Eq 'Secrets : minuteur de remasquage libéré' ((Get-SrcFunctionText 'Set-EyeState') -match '\$EyeTimers\.Remove\(\$k\)' -and (Get-SrcFunctionText 'Set-EyeState') -match '\$EyeTimers\.Remove\(\$tg\.Key\)') $true
# D-13 : menu des champs créé à la demande, Coller seul sur les mots de passe
$ib7 = [IO.File]::ReadAllText((Join-Path $root 'src\32-interface-base.ps1'), $utf8)
Test-Eq 'Champs : menu créé à l''ouverture'        ($ib7 -notmatch 'TextBoxBase\], \[Windows\.FrameworkElement\]::LoadedEvent' -and $ib7 -match 'RegisterClassHandler\(\$ty, \[Windows\.FrameworkElement\]::ContextMenuOpeningEvent' -and $ib7 -match '\[Windows\.Controls\.PasswordBox\]\) \{') $true
$em7 = Get-SrcFunctionText 'New-EditMenu'
Test-Eq 'Champs : mot de passe, Coller seul'      ([regex]::Match($em7, 'PasswordBox\]\) \{[\s\S]*?return \$cm').Value -match 'Paste' -and [regex]::Match($em7, 'PasswordBox\]\) \{[\s\S]*?return \$cm').Value -notmatch 'Copy|Cut') $true
# N-05 : pare-feu du Bureau à distance réglé en arrière-plan
Test-Eq 'Bureau à distance : pare-feu en arrière-plan' ((Get-SrcFunctionText 'Start-RdpFirewall') -match 'Start-BgJob ''RdpFw''' -and $catSrc -notmatch 'NetFirewallRule') $true

# ---------- lot 8 : interface et textes
$x8 = [IO.File]::ReadAllText((Join-Path $root 'src\30-interface-xaml.ps1'), $utf8)
# C-01 / C-02 : survol des boutons bleus, bouton « actif » grisé, brosse de survol dans les deux thèmes
$th8 = Get-SrcValue 'Themes'
Test-Eq 'Thèmes : mêmes brosses en clair et en sombre' ((@($th8.Dark.Keys | Sort-Object) -join ',')) ((@($th8.Light.Keys | Sort-Object) -join ','))
Test-Eq 'Thèmes : brosse de survol des boutons bleus' ([bool]($th8.Dark.AccentHoverBrush -and $th8.Light.AccentHoverBrush -and $x8 -match 'x:Key="AccentHoverBrush"')) $true
Test-Eq 'Boutons : survol du bouton bleu sans gris' ($x8 -match '(?s)x:Key="PrimaryBtn".*?IsMouseOver.*?AccentHoverBrush.*?</Style>' -and $x8 -match '(?s)<Condition Property="Tag" Value="on"/>\s*</MultiTrigger.Conditions>\s*<Setter TargetName="Bd" Property="Background" Value="\{DynamicResource AccentSoftBrush\}"/>') $true
Test-Eq 'Boutons : bouton grisé lisible (estompé, jamais vidé)' ($x8 -match '(?s)x:Key="NavBtn".*?<Trigger Property="IsEnabled" Value="False">\s*<Setter Property="Opacity" Value="0\.42"/>' -and $x8 -match '(?s)x:Key="PrimaryBtn".*?<Trigger Property="IsEnabled" Value="False">.*?<Setter Property="Foreground" Value="\{DynamicResource DisabledFgBrush\}"/>') $true
# C-03 : lignes Disques et Dépannage en deux colonnes (plus de marge fixe sous la date)
Test-Eq 'Disques et Dépannage : plus de marge fixe'  ([regex]::Matches($x8, 'Margin="0,0,(330|250),0"').Count) 0
# C-04 / C-10 : libellés
Test-Eq 'Libellés : filtres Tous / Toutes'          ($x8 -match 'x:Name="TskFAll"[^>]*Content="Toutes"' -and $x8 -match 'x:Name="SvcFAll"[^>]*Content="Tous"') $true
Test-Eq 'Libellés : journaux de plus de 30 jours'   ($x8 -notmatch 'Supprimer les plus de 30 jours' -and $x8 -notmatch 'Checkpoint-Computer') $true
# C-06 : pas d'espace réservé au raccourci absent
Test-Eq 'Menus : raccourci absent replié'           ($x8 -match '(?s)<Trigger Property="InputGestureText" Value="">\s*<Setter TargetName="Gest" Property="Visibility" Value="Collapsed"/>') $true
# C-08 : champ de recherche des applications comme les autres
Test-Eq 'Applications : champ de recherche uniforme' ($x8 -match '(?s)x:Name="AppsFindBox"[^>]*BorderThickness="1.5"[^>]*Cursor="IBeam".*?x:Name="AppsFind" Grid.Column="1".*?PART_ContentHost' -and $code -match '\$Ui\.AppsFindBox\.Add_MouseLeftButtonDown') $true
# C-09 : boutons-icônes nommés pour les lecteurs d'écran (nom = infobulle)
$ib8 = @(foreach ($f8 in Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1') { [regex]::Matches([IO.File]::ReadAllText($f8.FullName, $utf8), '<Button [^>]*Style="\{(?:Static|Dynamic)Resource (?:IconBtn|CloseBtn)\}"[^>]*>') | ForEach-Object { $_.Value } })
Test-Eq 'Accessibilité : boutons-icônes en XAML'     ($ib8.Count -gt 10) $true
Test-Eq 'Accessibilité : infobulle ou nom partout'  (@($ib8 | Where-Object { $_ -notmatch 'ToolTip="[^"]+"|AutomationProperties\.Name="[^"]+"' }) -join ' | ') ''
Test-Eq 'Accessibilité : nom = infobulle (style)'   ($x8 -match '(?s)x:Key="IconBtn".{0,200}<Setter Property="AutomationProperties.Name" Value="\{Binding ToolTip, RelativeSource=\{RelativeSource Self\}\}"/>') $true
# G-05 : colonnes selon la largeur utile (zoom compris)
Import-SrcFunction Get-ResponsiveLayout
# 2.0 : largeur utile = fenêtre / zoom - barre latérale (228 px dépliée, 60 px en icônes)
$l8 = Get-ResponsiveLayout 1400 1.0 228
Test-Eq 'Mise en page : 1400 px à 100 %'            ('{0}|{1}|{2}' -f $l8.Info3, $l8.Cols, $l8.Secu) 'True|two|2'
$l8 = Get-ResponsiveLayout 1400 1.3 60
Test-Eq 'Mise en page : 1400 px à 130 %'            ('{0}|{1}|{2}' -f $l8.Info3, $l8.Cols, $l8.Secu) 'True|two|2'
$l8 = Get-ResponsiveLayout 1000 1.0 60
Test-Eq 'Mise en page : 1000 px à 100 %, menu replié' ('{0}|{1}|{2}' -f $l8.Info3, $l8.Cols, $l8.Secu) 'False|two|2'
$l8 = Get-ResponsiveLayout 1600 1.0 228
Test-Eq 'Mise en page : 1600 px à 100 %'            $l8.Secu 3
Import-SrcFunction Get-TabMode
Test-Eq 'Barre latérale : selon la largeur'         ('{0}|{1}|{2}' -f (Get-TabMode 1300 1.0 '' 'full'), (Get-TabMode 900 1.0 '' 'full'), (Get-TabMode 1020 1.0 '' 'icon')) 'full|icon|icon'
Test-Eq 'Barre latérale : choix mémorisé'           ('{0}|{1}' -f (Get-TabMode 1600 1.0 'icon' 'full'), (Get-TabMode 700 1.0 'full' 'icon')) 'icon|full'
Test-Eq 'Mise en page : recalcul après le zoom'     ((Get-SrcFunctionText 'Set-UiZoom') -match 'Update-Responsive') $true
# E-06 / E-07 : boîtes de dialogue au zoom général, barre de titre au thème
Test-Eq 'Dialogues : zoom et barre de titre'        ((Get-SrcFunctionText 'Show-Dialog') -match 'Set-DialogLook' -and (Get-SrcFunctionText 'Show-UsbDialog') -match 'Set-DialogLook' -and (Get-SrcFunctionText 'Set-DialogLook') -match 'DarkTitle') $true
# E-08 : ni ligne ni code dans le message de la clé USB
Test-Eq 'Clé USB : message sans ligne de code'      ($nsrc7 -notmatch '\$st\.Msg = [^\n]*ScriptLineNumber' -and $code -match 'Write-FileLog "Clé USB Windows : détail') $true
# E-09 : Actualiser avec retour visuel
Test-Eq 'Actualiser : retour visuel'                ($code -match 'Request-CardRefresh \$s ''InfoPrn''' -and $code -match 'Request-CardRefresh \$s ''InfoDisk''' -and (Get-SrcFunctionText 'Complete-CardRefresh') -match 'Show-Toast') $true
# E-12 / F-13 : échec visible
Test-Eq 'Langues : échec du retrait affiché'         ((Get-SrcFunctionText 'Remove-UserLanguage') -match 'Show-Info "Retrait impossible') $true
Test-Eq 'Mode jeu retiré : échec du rétablissement affiché' ($code -match 'Show-Info "Mode jeu : rétablissement impossible') $true
# E-14 : découpe des lignes du Journal
Import-SrcFunction Split-LogText
Test-Eq 'Journal : texte vide, aucune ligne'        (Split-LogText '').Count 0
Test-Eq 'Journal : ligne finale vide retirée'       ((Split-LogText "a`n") -join '|') 'a'
Test-Eq 'Journal : plusieurs lignes'                ((Split-LogText "a`r`nb") -join '|') 'a|b'
# E-17 : pas de notification quand une fenêtre de l'application est au premier plan
Import-SrcFunction Test-AppForeground
$Window = [pscustomobject]@{ IsActive = $false; WindowState = 'Normal'; OwnedWindows = @() }; $TreeUI = @{}; $SoftUI = @{}; $EnvUI = @{}
$MonUI = @{ Win = [pscustomobject]@{ IsActive = $true; WindowState = 'Normal' } }
Test-Eq 'Notifications : moniteur au premier plan'  (Test-AppForeground) $true
$MonUI = @{ Win = [pscustomobject]@{ IsActive = $false; WindowState = 'Normal' } }
Test-Eq 'Notifications : aucune fenêtre active'     (Test-AppForeground) $false
$Window = $null; $TreeUI = $null; $SoftUI = $null; $EnvUI = $null; $MonUI = $null
# F-11 : tâche Importante, confirmation renforcée
Test-Eq 'Tâches : Importante, confirmation renforcée' ((Get-SrcFunctionText 'Invoke-TskAction') -match "Level\.L -eq 'Importante'[\s\S]*'Désactiver quand même'; V = \`$true; S = 'WarnBtn'") $true
# F-15 : PATH normalisé
Import-SrcFunction Get-EnvListItem
Test-Eq 'Variables : « ; » final ignoré'            ((Get-EnvListItem 'C:\a;C:\b;') -join ';') 'C:\a;C:\b'
Test-Eq 'Variables : espaces et vides ignorés'      ((Get-EnvListItem ' C:\a ; ;C:\b') -join ';') 'C:\a;C:\b'
Test-Eq 'Variables : valeur vide'                   (Get-EnvListItem '').Count 0
# F-16 et suivants : accords par Get-Plural
Test-Eq 'Accords : plus de « (s) » ni « (x) »'       (@(foreach ($n8 in '79d-outils-wifi.ps1', '79f-outils-environnement.ps1', '81z-surveillance-reglages.ps1', '83-execution.ps1', '87b-logiciels-vue.ps1') { if ([IO.File]::ReadAllText((Join-Path $root "src\$n8"), $utf8) -match '\w\((s|x)\)') { $n8 } }) -join ', ') ''
# D-14 : historique en français
Import-SrcFunction Format-HistoryLine
Test-Eq 'Historique : jour en français'             (@(Format-HistoryLine @([pscustomobject]@{ D = [DateTime]::new(2026, 12, 7, 10, 5, 0); Cat = 'Réglages'; Title = 'T'; Result = 'ok' }))[0]) 'Lundi 07 décembre 2026'
# D-15 : intertitre de l'outil du constructeur
Import-SrcFunction Get-OemToolTitle
Test-Eq 'Constructeur : intertitre HP'              (Get-OemToolTitle 'HP Image Assistant (/Operation:Analyze /Action:List)') 'HP Image Assistant'
Test-Eq 'Constructeur : intertitre Dell'            (Get-OemToolTitle 'Dell Command | Update (dcu-cli /scan)') 'Dell Command | Update'
Test-Eq 'Constructeur : intertitre Lenovo'          (Get-OemToolTitle 'Lenovo.Client.Update (Get-LnvUpdate)') 'Lenovo Client Update'
Test-Eq 'Constructeur : intertitre inconnu'         (Get-OemToolTitle '') 'Outil du constructeur'
# E-05 : taille libérable des anciens points de restauration
Import-SrcFunction Get-RestoreFreeableSize
Test-Eq 'Points de restauration : un seul point'    (Get-RestoreFreeableSize 3e9 1) 0
Test-Eq 'Points de restauration : part des anciens' (Get-RestoreFreeableSize 3e9 3) 2000000000
# G-06 / G-07 : cartes et onglets masqués, bandeaux fixes
Test-Eq 'Recherche : onglets masqués ignorés'       ((Get-SrcFunctionText 'Update-SearchIndex') -match 'HiddenTabs\.Contains' -and (Get-SrcFunctionText 'Add-SearchUnit') -match 'HiddenCards\.Contains') $true
Test-Eq 'Cartes : bandeau fixe non masquable'       ((Get-SrcFunctionText 'Hide-Card') -match 'if \(Test-CardFixed \$C\) \{ return \}') $true
# G-08 / G-10 : annulation visible, choix de zoom de 80 à 150 %
Test-Eq 'Espace disque : annulation visible'        ($tsrc5 -match '\$TreeUI\.Stop\.IsEnabled = \$false; \$TreeUI\.Status\.Text = ''Annulation en cours') $true
Test-Eq 'Paramètres : zoom de 80 à 150 %'           ($code -match "'0\.8' = '80 %'[^\n]*'1\.5' = '150 %'") $true
# H-11 : actions de ligne mises en file pendant une tâche
Import-SrcFunction Test-SoftActBusy
$Sync = @{ Running = $true; WgRunning = $false; WgListOnly = $false }
Test-Eq 'Logiciels : action en file pendant une tâche' ('{0}|{1}' -f (Test-SoftActBusy $true), (Test-SoftActBusy $false)) 'False|True'
$Sync = @{ Running = $false; WgRunning = $true; WgListOnly = $false }
Test-Eq 'Logiciels : recherche en cours, tout bloqué' ('{0}|{1}' -f (Test-SoftActBusy $true), (Test-SoftActBusy $false)) 'True|True'
$Sync = @{ Running = $false; WgRunning = $true; WgListOnly = $true }
Test-Eq 'Logiciels : relecture de la liste, rien bloqué' ('{0}|{1}' -f (Test-SoftActBusy $true), (Test-SoftActBusy $false)) 'False|False'
$Sync = $null
# I-06 : mise à jour non appliquée expliquée
Import-SrcFunction Get-UpdResultText
Test-Eq 'Mise à jour : appliquée, rien à dire'      ([string](Get-UpdResultText '1.20.15|ok' '1.20.15')) ''
Test-Eq 'Mise à jour : empreinte'                   ((Get-UpdResultText '1.20.15|empreinte' '1.20.14') -match 'empreinte différente') $true
Test-Eq 'Mise à jour : verrou'                      ((Get-UpdResultText '1.20.15|verrou' '1.20.14') -match 'verrouillé') $true
Test-Eq 'Mise à jour : ancienne version ouverte'    ((Get-UpdResultText '1.20.15|ok' '1.20.14') -match 'ancien fichier') $true
Test-Eq 'Mise à jour : résultat illisible'          ([string](Get-UpdResultText '' '1.20.14')) ''
Test-Eq 'Mise à jour : résultat écrit par le script' ($code -match '\[IO\.File\]::WriteAllText\(\$rf, "\$v\|\$res"\)') $true
# N-04 : valeur sans effet sur cette édition, ligne affichée pour la retirer
Import-SrcFunction Test-TweakLeftover
function global:Test-Need([string]$Need) { $Need -ne 'Entreprise' }
function global:Get-RegValue([string]$Path, [string]$Name) { $null = $Path; if ($Name -eq 'Pose') { 1 } else { $null } }
Test-Eq 'Réglages : valeur restante affichée'       (Test-TweakLeftover ([pscustomobject]@{ Leftover = $true; Need = 'Entreprise'; Reg = @(@{ P = 'HKLM\X'; N = 'Pose' }) })) $true
Test-Eq 'Réglages : rien d''écrit, ligne masquée'   (Test-TweakLeftover ([pscustomobject]@{ Leftover = $true; Need = 'Entreprise'; Reg = @(@{ P = 'HKLM\X'; N = 'Absente' }) })) $false
Test-Eq 'Réglages : condition remplie, pas de reste' (Test-TweakLeftover ([pscustomobject]@{ Leftover = $true; Need = 'Autre'; Reg = @(@{ P = 'HKLM\X'; N = 'Pose' }) })) $false
Remove-Item -Path 'function:global:Test-Need', 'function:global:Get-RegValue' -ErrorAction SilentlyContinue
Test-Eq 'Réglages : reste jamais recommandé'        ((Get-SrcFunctionText 'Get-RecTarget') -match '\$r\.Leftover\) \{ continue \}' -and $catSrc -match "Id='SettingsAgent'; Need='CopilotPlus\|Entreprise'; Leftover=\`$true") $true
# N-06 : UAC réactivé, redémarrage requis
Test-Eq 'UAC : réactivation, redémarrage requis'    ($catSrc -match "\`$TweakFx\.Effect = 'R'" -and (Get-SrcFunctionText 'Invoke-TweakChange') -match '\$R\.FxOnce = \$TweakFx\.Effect' -and (Get-SrcFunctionText 'Complete-TweakChangeCore') -match '\$R\.Pending = \$eff' -and (Get-SrcFunctionText 'Set-Badge') -match '\$R\.Pending') $true

# ---------- lot 9 : code mort, doublons, build et tests
# I-16 : notes de publication (empreinte, taille) lues par une seule fonction, même expression que lancer.ps1
Import-SrcFunction ConvertFrom-ReleaseNote, Get-UpdVersion
$hx9 = 'AB' * 32
$rn9 = ConvertFrom-ReleaseNote "Nouveautés...`r`nSHA-256 : $hx9`r`nTaille : 123456 octets"
Test-Eq 'Notes : empreinte en minuscules'           $rn9.Digest ('sha256:' + $hx9.ToLower())
Test-Eq 'Notes : taille'                            $rn9.Size 123456
Test-Eq 'Notes : « SHA256: » sans tiret'            (ConvertFrom-ReleaseNote "SHA256: $hx9").Digest ('sha256:' + $hx9.ToLower())
Test-Eq 'Notes : deux empreintes, la première'      (ConvertFrom-ReleaseNote "SHA-256 : $hx9`nSHA-256 : $('cd' * 32)").Digest ('sha256:' + $hx9.ToLower())
Test-Eq 'Notes : taille groupée, aucune taille'     ($null -eq (ConvertFrom-ReleaseNote 'taille : 1 234 octets').Size) $true
Test-Eq 'Notes : empreinte absente'                 ($null -eq (ConvertFrom-ReleaseNote 'SHA-256 : 1234').Digest) $true
Test-Eq 'Notes : empreinte incomplète refusée'($null -eq (ConvertFrom-ReleaseNote "SHA-256 : $('ab' * 31)").Digest) $true
$un9 = (Get-Item 'function:ConvertFrom-ReleaseNote').ScriptBlock.ToString()
$lsrc9 = [IO.File]::ReadAllText((Join-Path $root 'lancer.ps1'), $utf8)
Test-Eq 'Notes : lancer.ps1, même expression'       ($lsrc9.Contains("'(?i)SHA-?256\W+([0-9a-f]{64})'") -and $un9.Contains("'(?i)SHA-?256\W+([0-9a-f]{64})'")) $true
Test-Eq 'Notes : une seule lecture dans src'        ([regex]::Matches($code, [regex]::Escape('SHA-?256\W+')).Count) 1
Test-Eq 'Notes : bibliothèque des deux tâches'      ($code -match "Start-BgJob 'Upd' \(\`$UpdNoteLib \+" -and $code -match "Start-BgJob 'UpdDl' \(\`$UpdNoteLib \+") $true
Test-Eq 'Version publiée : préfixe v'               (Get-UpdVersion 'v1.20.15') '1.20.15'
Test-Eq 'Version publiée : illisible'               ($null -eq (Get-UpdVersion 'beta')) $true
# N2 : éditeur du nouvel exe contrôlé avant le remplacement élevé
Import-SrcFunction Test-UpdSigner
$th9 = 'A1B2C3D4E5F6A1B2C3D4E5F6A1B2C3D4E5F6A1B2'
Test-Eq 'N2 : aucun éditeur attendu, non signé accepté'  ($null -eq (Test-UpdSigner 'NotSigned' '' @())) $true
Test-Eq 'N2 : aucun éditeur attendu, signature altérée'  (Test-UpdSigner 'HashMismatch' $th9 @()) 'signature du fichier altérée'
Test-Eq 'N2 : éditeur attendu, non signé refusé'         ((Test-UpdSigner 'NotSigned' '' @($th9)) -match 'non signé') $true
Test-Eq 'N2 : éditeur attendu, autre certificat refusé'  ((Test-UpdSigner 'Valid' ('FF' * 20) @($th9)) -match 'éditeur inattendu') $true
Test-Eq 'N2 : éditeur attendu, signé valide'             ($null -eq (Test-UpdSigner 'Valid' $th9 @($th9))) $true
Test-Eq 'N2 : racine non approuvée, même éditeur'        ($null -eq (Test-UpdSigner 'UnknownError' $th9.ToLower() @(" $th9 "))) $true
Test-Eq 'N2 : signature altérée, éditeur attendu'        ((Test-UpdSigner 'HashMismatch' $th9 @($th9)) -match 'altérée') $true
Test-Eq 'N2 : format incompatible refusé'                ((Test-UpdSigner 'Incompatible' $th9 @($th9)) -match 'invalide') $true
Test-Eq 'N2 : liste avec entrées vides'                  ($null -eq (Test-UpdSigner 'NotSigned' '' @('', $null))) $true
Test-Eq 'N2 : contrôle dans le téléchargement'           ($code -match '(?s)\$st\.Sha = \$got\.ToUpper\(\).{0,500}Get-AuthenticodeSignature -LiteralPath \$part.{0,300}Test-UpdSigner' -and $code -match 'Signers = @\(Get-UpdSigner\)') $true
# D-12 : historique, conversion des lignes commune (une seule copie)
Import-SrcFunction ConvertTo-HistoryRow
$hr9 = ConvertTo-HistoryRow ([pscustomobject]@{ Date = '2026-11-30T10:05:00'; Cat = 'Réglages'; Title = 'Mode sombre'; Result = 'activé' }) $false
Test-Eq 'Historique : ligne d''action'              ('{0}|{1}|{2}|{3:HH:mm}' -f $hr9.Src, $hr9.Cat, $hr9.Result, $hr9.D) 'A|Réglages|activé|10:05'
Test-Eq 'Historique : logiciel mis à jour'          (ConvertTo-HistoryRow ([pscustomobject]@{ Date = '2026-11-30T10:05:00'; Name = '7-Zip'; Ok = $true; From = '24'; To = '25' }) $true).Result '24 > 25'
Test-Eq 'Historique : logiciel installé'            (ConvertTo-HistoryRow ([pscustomobject]@{ Date = '2026-11-30T10:05:00'; Name = '7-Zip'; Ok = $true; To = '25' }) $true).Result 'installé (25)'
Test-Eq 'Historique : logiciel en échec'            (ConvertTo-HistoryRow ([pscustomobject]@{ Date = '2026-11-30T10:05:00'; Name = '7-Zip'; Ok = $false; Code = 5 }) $true).Result 'échec (code 5)'
Test-Eq 'Historique : date illisible ignorée'       ($null -eq (ConvertTo-HistoryRow ([pscustomobject]@{ Date = 'hier'; Title = 'X' }) $false)) $true
Test-Eq 'Historique : plus de lecture en double'    ($code -notmatch 'function Get-HistoryRow' -and $code -match '\$row = ConvertTo-HistoryRow \$r \$soft') $true
# C-11 : palette XAML = palette sombre de $Themes, en-tête sans colonne vide
$x9 = [regex]::Match($code, "(?s)\[xml\]\`$Xaml = @'(.*?)'@").Groups[1].Value
$pal9 = @([regex]::Matches($x9, '<SolidColorBrush x:Key="(\w+)" Color="(#\w+)"/>') | Where-Object { $th8.Dark.Contains($_.Groups[1].Value) -and $th8.Dark[$_.Groups[1].Value] -ne $_.Groups[2].Value } | ForEach-Object { $_.Groups[1].Value })
Test-Eq 'Thèmes : palette XAML = palette sombre'    ($pal9 -join ',') ''
Test-Eq 'Thèmes : brosses XAML toutes comparées'    ([regex]::Matches($x9, '<SolidColorBrush x:Key="(\w+)" Color=').Count -ge 20) $true
$hb9 = [regex]::Match($x9, '(?s)x:Name="HeaderBar".*?</Grid.ColumnDefinitions>').Value
Test-Eq 'En-tête : trois colonnes, aucune vide'     ([regex]::Matches($hb9, '<ColumnDefinition ').Count) 3
Test-Eq 'En-tête : colonnes lues par le code'       ($code -notmatch 'HeaderBar\.ColumnDefinitions\[3\]|\$hb\.ColumnDefinitions\[3\]|SetColumnSpan\(\$Ui\.SearchBox, 4\)') $true
# I-15 : build, version inscrite contrôlée, lancer.ps1 et tools analysés, .cmd écrit après le lanceur
$bsrc9 = [IO.File]::ReadAllText((Join-Path $root 'build.ps1'), $utf8)
Test-Eq 'Build : version inscrite contrôlée'        ($bsrc9 -match 'Contains\("`n`\$AppVersion = ''\$ver''"\)' -and $bsrc9 -match 'Contains\("`n`\$BuildDate  = ''\$stamp''"\)') $true
Test-Eq 'Build : lancer.ps1 et tools contrôlés'     ($bsrc9 -match "\`$lancer = Join-Path \`$root 'lancer.ps1'" -and $bsrc9 -match 'foreach \(\$f in \$extra\) \{ \$units\.Add\(') $true
Test-Eq 'Build : .cmd écrit après le lanceur'       ($bsrc9.IndexOf('[IO.File]::WriteAllText($out,') -gt $bsrc9.IndexOf('CompileAssemblyFromSource($cp, [string[]]@($cs, $csDroitsText))')) $true
Test-Eq 'Build : motif de version présent'          ($code -match "(?m)^\`$AppVersion = '[^']*'" -and $code -match "(?m)^\`$BuildDate  = '[^']*'") $true
# I-16 : recherche globale (code natif Fuzzy), accents, expressions, fautes de frappe et synonymes
if (Test-NativeType 'Fuzzy' 'Recherche globale : moteur approché (I-16)') {
    [_OlivM.Fuzzy]::ResetSyn(); [_OlivM.Fuzzy]::Clear()
    Test-Eq 'Recherche : accents, casse, ponctuation'   ([_OlivM.Fuzzy]::Norm('Écran  Bleu !')) 'ecran bleu'
    foreach ($p in (Get-SrcValue 'SearchPhrases')) { [_OlivM.Fuzzy]::AddPhrase($p[0], $p[1]) }
    foreach ($g in (Get-SrcValue 'SearchSyn')) { [_OlivM.Fuzzy]::AddSyn($g) }
    Test-Eq 'Recherche : expression en un mot'          ([_OlivM.Fuzzy]::Norm('Mise à jour de Windows')) 'maj de windows'
    [_OlivM.Fuzzy]::Add(0, 'Mises à jour Windows', 'Rechercher et installer les correctifs')
    [_OlivM.Fuzzy]::Add(1, 'Imprimantes', 'Imprimante par défaut, file d''attente')
    [_OlivM.Fuzzy]::Add(2, 'Nettoyage du disque', 'Fichiers temporaires')
    Test-Eq 'Recherche : faute de frappe'               (@([_OlivM.Fuzzy]::Query('imprimnte', 5)) -join ',') '1'
    Test-Eq 'Recherche : synonyme'                      (@([_OlivM.Fuzzy]::Query('update', 5)) -join ',') '0'
    Test-Eq 'Recherche : synonyme (ménage)'             (@([_OlivM.Fuzzy]::Query('ménage', 5))[0]) 2
    Test-Eq 'Recherche : pluriel et début de mot'       (@([_OlivM.Fuzzy]::Query('nettoy disques', 5))[0]) 2
    Test-Eq 'Recherche : aucun résultat'                (@([_OlivM.Fuzzy]::Query('zzzz', 5)).Count) 0
    [_OlivM.Fuzzy]::ResetSyn(); [_OlivM.Fuzzy]::Clear()
}
# I-16 : droits du dossier de l'application, lanceur (IsSafe) et application (Test-AclSafe) : même verdict sur de vrais dossiers
$isSafe9 = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8), '(?s)static bool IsSafe\(string path\)\s*\{.*?\n        \}').Value
$mask9 = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8), 'const long WriteMask = (0x[0-9A-Fa-f]+);').Groups[1].Value
Test-Eq 'Lanceur : même masque d''écriture'         ($mask9 -and (Get-SrcFunctionText 'Test-AclSafe') -match ('-band ' + $mask9)) $true
if (Test-Prereq ([bool]$isSafe9) 'Lanceur : IsSafe introuvable dans launcher\Lanceur.cs') {
    if (-not ('OlivMTest.LanceurDroits' -as [type])) {
        Add-Type -TypeDefinition ("using System; using System.IO; using System.Security.AccessControl; using System.Security.Principal;`nnamespace OlivMTest { public static class LanceurDroits {`n" +
            "static readonly SecurityIdentifier Admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);`n" +
            "static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);`n" +
            "const long WriteMask = $mask9;`npublic " + $isSafe9.Trim() + "`n} }")
    }
    Import-SrcFunction Get-DirAclState
    $ad9 = Join-Path ([IO.Path]::GetTempPath()) ('olivm-test-' + [guid]::NewGuid().ToString('N'))
    try {
        $d9 = @(foreach ($n in 'herite', 'ferme', 'ouvert') { $p = Join-Path $ad9 $n; [void][IO.Directory]::CreateDirectory($p); $p })
        $me9 = [Security.Principal.WindowsIdentity]::GetCurrent().User
        foreach ($i in 1, 2) {
            $s = [Security.AccessControl.DirectorySecurity]::new(); $s.SetAccessRuleProtection($true, $false)
            foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') { $s.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid), 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')) }
            $s.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($me9, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
            if ($i -eq 2) { $s.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'), 'Write', 'ContainerInherit,ObjectInherit', 'None', 'Allow')) }
            [IO.Directory]::SetAccessControl($d9[$i], $s)
        }
        foreach ($p in $d9) { Test-Eq "Lanceur : même verdict que Test-AclSafe ($(Split-Path $p -Leaf))" ([OlivMTest.LanceurDroits]::IsSafe($p)) (Get-DirAclState $p) }
        Test-Eq 'Lanceur : dossier hérité refusé'          ([OlivMTest.LanceurDroits]::IsSafe($d9[0])) $false
        Test-Eq 'Lanceur : Utilisateurs en écriture refusé' ([OlivMTest.LanceurDroits]::IsSafe($d9[2])) $false
        Test-Eq 'Lanceur : dossier absent refusé'          ([OlivMTest.LanceurDroits]::IsSafe((Join-Path $ad9 'absent'))) $false
    } finally { try { [IO.Directory]::Delete($ad9, $true) } catch { $null = $_ } }
}

# ---------- revue 1.20.16, partie B : fonctions destructives, limites de sécurité (rien n'est supprimé sur le poste)
# limite commune SafeFs.Protected : emplacements jamais supprimés ni vidés
if (Test-NativeType 'SafeFs' 'Limite commune SafeFs.Protected') {
    $prof = "$env:USERPROFILE".TrimEnd('\'); $usersDir = Split-Path $prof -Parent
    $refus = [ordered]@{
        'chemin vide' = ''; 'espaces' = '   '; 'relatif' = 'Temp\x'; 'racine C:' = 'C:\'; 'racine D:' = 'D:\'; 'partage' = '\\srv\partage'
        'Windows' = $env:windir; 'System32' = "$env:windir\System32"; 'SysWOW64' = "$env:windir\SysWOW64"; 'Program Files' = $env:ProgramFiles
        'Program Files (x86)' = ${env:ProgramFiles(x86)}; 'ProgramData' = $env:ProgramData; 'dossier de l''application' = "$env:ProgramData\Oliv_Maintenance"
        'dossier des profils' = $usersDir; 'profil' = $prof; 'autre profil' = "$usersDir\AutreCompte"; 'Public' = $env:PUBLIC; 'Documents' = "$prof\Documents"; 'Bureau' = "$prof\Desktop"
        'Téléchargements' = "$prof\Downloads"; 'Images' = "$prof\Pictures"; 'AppData' = "$prof\AppData"; 'AppData\Local' = $env:LOCALAPPDATA; 'AppData\Roaming' = $env:APPDATA
        'AppData\LocalLow' = "$prof\AppData\LocalLow"; 'OneDrive' = "$prof\OneDrive - Entreprise"; 'Documents d''un autre profil' = "$usersDir\AutreCompte\Documents"
        'Program Files d''un autre lecteur' = 'D:\Program Files'; 'nom court' = 'C:\PROGRA~1'; 'barre finale' = "$env:windir\"
        'X-15 variable vide (\Temp)' = '\Temp'; 'X-15 variable vide (\Windows.old)' = '\Windows.old'; 'lecteur sans barre' = 'C:Temp'
    }
    foreach ($k in $refus.Keys) { Test-Eq "B : SafeFs.Protected refuse $k" ($null -ne [_OlivM.SafeFs]::Protected($refus[$k])) $true }
    $permis = [ordered]@{ 'Temp de l''utilisateur' = $env:TEMP; 'sous-dossier de Temp' = "$env:TEMP\olivm\x"; 'Temp de Windows' = "$env:windir\Temp"; 'cache dans AppData' = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"
        'dossier d''un éditeur' = "$env:ProgramFiles\Editeur\Appli"; 'fichier du Bureau' = "$prof\Desktop\a.lnk"; 'spool' = "$env:windir\System32\spool\PRINTERS"; 'dossier de données' = 'D:\Donnees\Projet' }
    foreach ($k in $permis.Keys) { Test-Eq "B : SafeFs.Protected permet $k" ([_OlivM.SafeFs]::Protected($permis[$k])) '' }
    Test-Eq 'B : SafeFs.Remove contrôle Protected avant tout' ([IO.File]::ReadAllText((Join-Path $root 'native\Fichiers.cs'), $utf8) -match '(?s)static int\[\] Remove\(string path, string root, bool keepTop, bool drive\) \{\s+int\[\] c = new int\[3\];\s+string why = Protected\(path\); if \(why != null\) throw') $true
    # appel réel refusé sur des emplacements protégés : exception, rien d'ouvert ni supprimé (dossier de test intact)
    $bt = Join-Path ([IO.Path]::GetTempPath()) ('olivm-b-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory("$bt\garde"); [IO.File]::WriteAllText("$bt\garde\f.txt", 'x')
    try {
        foreach ($x in @('', 'C:\', $env:windir, "$prof\Documents")) { $e = $null; try { [void][_OlivM.SafeFs]::Remove($x, $bt, $true) } catch { $e = $_.Exception.InnerException }; Test-Eq "B : SafeFs.Remove refusé ($x)" ($e -is [ArgumentException]) $true }
        Test-Eq 'B : dossier de test intact' (Test-Path "$bt\garde\f.txt") $true
        # X-01 : élément de l'analyseur dont un dossier parent est devenu une jonction depuis l'analyse
        Import-SrcFunction 'Test-TreeProtected', 'Get-TreeDeleteRefusal'
        [void][IO.Directory]::CreateDirectory("$bt\a\b"); [void][IO.Directory]::CreateDirectory("$bt\cible\b")
        Test-Eq 'X-01 : élément normal permis'          (Get-TreeDeleteRefusal @{ Path = "$bt\a\b"; Other = $false }) ''
        Test-Eq 'X-01 : « autres éléments » refusé'      ([bool](Get-TreeDeleteRefusal @{ Path = "$bt\a"; Other = $true })) $true
        Test-Eq 'X-01 : chemin vide refusé'              ([bool](Get-TreeDeleteRefusal @{ Path = ''; Other = $false })) $true
        Test-Eq 'X-01 : Documents refusé'                ([bool](Get-TreeDeleteRefusal @{ Path = "$prof\Documents"; Other = $false })) $true
        Test-Eq 'X-01 : dossier de l''application refusé' ([bool](Get-TreeDeleteRefusal @{ Path = "$env:ProgramData\Oliv_Maintenance"; Other = $false })) $true
        [IO.Directory]::Delete("$bt\a", $true); $null = & cmd.exe /c mklink /J "$bt\a" "$bt\cible" 2>&1
        if (Test-Path "$bt\a\b") { Test-Eq 'X-01 : parent remplacé par une jonction refusé' ((Get-TreeDeleteRefusal @{ Path = "$bt\a\b"; Other = $false }) -match 'mène désormais ailleurs') $true }
        Test-Eq 'X-01 : contrôle dans Start-TreeDelete' ($code -match '(?s)function Start-TreeDelete.{0,200}Get-TreeDeleteRefusal \$Item' -and $code -match '\[_OlivM\.SafeFs\]::Remove\(\$d\.Path, \$par, \$false\)') $true
    } finally { try { if (Test-Path "$bt\a") { [IO.Directory]::Delete("$bt\a", $false) } } catch { $null = $_ }; try { [IO.Directory]::Delete($bt, $true) } catch { $null = $_ } }
}
# X-05 : clés de registre
Import-SrcFunction 'Test-RegKeyDeletable'
foreach ($k in @('', 'HKLM', 'HKLM\SOFTWARE', 'HKLM\SOFTWARE\Microsoft', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM\SOFTWARE\*', 'XYZ\a\b\c', 'HKLM\SOFTWARE\\Microsoft\x')) {
    Test-Eq "X-05 : clé refusée « $k »" ([bool](Test-RegKeyDeletable $k)) $true
}
Test-Eq 'X-05 : entrée de désinstallation permise' (Test-RegKeyDeletable 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{A1B2}') ''
Test-Eq 'X-05 : clé du catalogue permise'          (Test-RegKeyDeletable 'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}') ''
Test-Eq 'X-05 : contrôle dans Remove-RegKey'        ($code -match '(?s)function Remove-RegKey\(\[string\]\$Path\) \{\s+\$why = Test-RegKeyDeletable \$Path\s+if \(\$why\) \{ throw') $true
# X-04 : processus enfants à la fermeture
Import-SrcFunction 'Get-ExitKillList', 'Get-ProcTree'
$pt = @(@{ Id = 100; Parent = 1; Name = 'powershell.exe' }, @{ Id = 200; Parent = 100; Name = 'conhost.exe' }, @{ Id = 300; Parent = 100; Name = 'cmd.exe' }, @{ Id = 301; Parent = 300; Name = 'msiexec.exe' },
    @{ Id = 400; Parent = 100; Name = 'diskpart.exe' }, @{ Id = 500; Parent = 100; Name = 'winget.exe' }, @{ Id = 600; Parent = 100; Name = 'notepad.exe' }, @{ Id = 700; Parent = 999; Name = 'explorer.exe' })
$kl = @(Get-ExitKillList 100 $pt @(600))
Test-Eq 'X-04 : enfants directs seulement'          (($kl | ForEach-Object { $_.Id }) -join ',') '200,300,400,500'
Test-Eq 'X-04 : arbre avec msiexec épargné'         ([bool]@($kl | Where-Object { $_.Id -eq 300 -and $_.Spared }).Count) $true
Test-Eq 'X-04 : diskpart épargné'                    ([bool]@($kl | Where-Object { $_.Id -eq 400 -and $_.Spared }).Count) $true
Test-Eq 'X-04 : console arrêtée'                     ([bool]@($kl | Where-Object { $_.Id -eq 200 -and -not $_.Spared }).Count) $true
Test-Eq 'X-04 : aucun enfant'                        (@(Get-ExitKillList 42 $pt @()).Count) 0
Test-Eq 'X-04 : boucle de PID sans blocage'          (@(Get-ExitKillList 1 @(@{ Id = 5; Parent = 1; Name = 'a.exe' }, @{ Id = 6; Parent = 5; Name = 'b.exe' }, @{ Id = 5; Parent = 6; Name = 'a.exe' }) @()).Count -ge 1) $true
# X-10 : retrait Appx
Import-SrcFunction 'Test-AppxName'
foreach ($n in @('', ' ', '*', 'Microsoft.*', 'Microsoft.Windows*', 'a', 'Microsoft.WindowsStore', 'Microsoft.UI.Xaml.2.8', 'Microsoft.VCLibs.140.00', 'windows.immersivecontrolpanel', 'MicrosoftWindows.Client.CBS', 'Nom avec espace')) {
    Test-Eq "X-10 : nom Appx refusé « $n »" ([bool](Test-AppxName $n)) $true
}
foreach ($n in @((Get-SrcValue 'AppxCatalog') | ForEach-Object { $_.N })) { Test-Eq "X-10 : catalogue permis $n" (Test-AppxName $n) '' }
Test-Eq 'X-10 : nom exact et plafond dans la tâche' ($code -match 'Where-Object \{ \$_\.Name -eq \$n -and -not \$_\.NonRemovable' -and $code -match 'Select-Object -Unique\)\.Count -gt 3\)') $true
# X-07 : dossier de la file d'impression
Import-SrcFunction 'Get-SpoolDir'
$sd = "$env:windir\System32\spool\PRINTERS"
Test-Eq 'X-07 : valeur vide = défaut'               (Get-SpoolDir '' $sd) $sd
Test-Eq 'X-07 : System32 refusé'                     (Get-SpoolDir "$env:windir\System32" $sd) $sd
Test-Eq 'X-07 : racine refusée'                      (Get-SpoolDir 'C:\' $sd) $sd
Test-Eq 'X-07 : relatif refusé'                      (Get-SpoolDir 'PRINTERS' $sd) $sd
Test-Eq 'X-07 : autre dossier PRINTERS permis'      (Get-SpoolDir 'D:\Spool\PRINTERS\' $sd) 'D:\Spool\PRINTERS'
Test-Eq 'X-07 : seuls .spl/.shd/.tmp par handle'    ($code -match "Where-Object \{ \`$_\.Extension -in '\.spl', '\.shd', '\.tmp' \}" -and $code -match '\[_OlivM\.SafeFs\]::Remove\(\$f\.FullName, \$dir, \$false\)') $true
# X-08 : services
Import-SrcFunction 'Test-SvcActionAllowed'
$crit = @(Get-SrcValue 'SvcCritical')
Test-Eq 'X-08 : service critique arrêt refusé'       ([bool](Test-SvcActionAllowed 'RpcSs' 'stop' @() $crit)) $true
Test-Eq 'X-08 : service critique désactivé refusé'   ([bool](Test-SvcActionAllowed 'Dnscache' 'disable' @() $crit)) $true
Test-Eq 'X-08 : dépendant critique refusé'           ((Test-SvcActionAllowed 'Tcpip' 'stop' @('Dhcp', 'Fax') $crit) -match 'Dhcp') $true
Test-Eq 'X-08 : nom vide refusé'                     ([bool](Test-SvcActionAllowed '' 'stop' @() $crit)) $true
Test-Eq 'X-08 : nom générique refusé'                ([bool](Test-SvcActionAllowed 'Win*' 'start' @() $crit)) $true
Test-Eq 'X-08 : service ordinaire permis'            (Test-SvcActionAllowed 'Fax' 'stop' @() $crit) ''
Test-Eq 'X-08 : démarrage d''un critique permis'     (Test-SvcActionAllowed 'RpcSs' 'start' @() $crit) ''
Test-Eq 'X-08 : contrôle repris dans la tâche'       ($code -match "Start-BgJob 'SvcAct' \(`"function Test-SvcActionAllowed" -and $code -match '\$why = Test-SvcActionAllowed \$a\.Name \$a\.Op') $true
# X-14 : comptes
Import-SrcFunction 'Test-AccActionAllowed'
Test-Eq 'X-14 : compte en cours refusé'              ([bool](Test-AccActionAllowed 'del' 'S-1-5-21-1-1001' $true $false $true 3)) $true
Test-Eq 'X-14 : dernier administrateur refusé'       ([bool](Test-AccActionAllowed 'off' 'S-1-5-21-1-1002' $false $true $true 1)) $true
Test-Eq 'X-14 : liste illisible refusée'             ([bool](Test-AccActionAllowed 'del' 'S-1-5-21-1-1002' $false $false $true -1)) $true
Test-Eq 'X-14 : compte intégré non supprimé'         ([bool](Test-AccActionAllowed 'del' 'S-1-5-21-1-501' $false $false $false 2)) $true
Test-Eq 'X-14 : SID vide refusé'                     ([bool](Test-AccActionAllowed 'del' '' $false $false $true 2)) $true
Test-Eq 'X-14 : autre compte permis'                 (Test-AccActionAllowed 'del' 'S-1-5-21-1-1003' $false $true $true 2) ''
Test-Eq 'X-14 : activation toujours permise'         (Test-AccActionAllowed 'on' 'S-1-5-21-1-1003' $true $true $false 0) ''
# X-06 : programmes fermés avant l'installeur
Import-SrcFunction 'Test-SoftDirSpecific'
$UserProfilePath = $env:USERPROFILE
Test-Eq 'X-06 : dossier à la racine d''un lecteur refusé' (Test-SoftDirSpecific 'D:\Jeux') $false
Test-Eq 'X-06 : racine refusée'                      (Test-SoftDirSpecific 'D:\') $false
Test-Eq 'X-06 : Program Files refusé'                (Test-SoftDirSpecific $env:ProgramFiles) $false
Test-Eq 'X-06 : dossier d''éditeur permis'           (Test-SoftDirSpecific "$env:ProgramFiles\Editeur\Appli") $true
Test-Eq 'X-06 : noms génériques et plafond de 15'    ($code -match "\`$generic -notcontains \`$base" -and $code -match 'if \(\$found\.Count -gt 15\)') $true
# correction 1.20.16, bibliothèque injectée : vrais processus qui chargent une DLL du dossier du logiciel ; jusqu'à 5 :
# retenus pour fermeture ; au-delà (injection dans toute la session) : aucun, avertissement. Rien n'est fermé ici.
$injDll = Join-Path $root 'dist\obj\olivm_natif.dll'
if (('_OlivM.FileLock' -as [type]) -and (Test-Path -LiteralPath $injDll)) {
    Import-SrcFunction 'Find-SoftLocker', 'Get-SoftBinary'
    $injSync = $Sync; $injLog = ${function:Write-TaskLog}
    $Sync = @{ SoftRun = @{ Cur = 'x'; Items = @{ x = @{} } } }
    $script:LockLog = [Collections.Generic.List[string]]::new(); function Write-TaskLog([string]$M, [string]$L = 'INFO') { $script:LockLog.Add("$L $M") }
    $ldir = Join-Path $env:TEMP ('olivm-inj-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); [void](New-Item -ItemType Directory $ldir)
    Copy-Item -LiteralPath $injDll -Destination "$ldir\lib.dll"
    # copie neuve analysée par l'antivirus : chargement tenté seulement quand le fichier s'ouvre sans partage (10 s au plus),
    # sinon les premiers programmes restaient bloqués sur le chargement (échec intermittent du test)
    $okAt = [DateTime]::Now.AddSeconds(10); do { try { [IO.File]::Open("$ldir\lib.dll", 'Open', 'Read', 'None').Dispose(); break } catch { Start-Sleep -Milliseconds 200 } } while ([DateTime]::Now -lt $okAt); Start-Sleep -Milliseconds 500
    $kids = [Collections.Generic.List[object]]::new()
    try {
        foreach ($n in 2, 6) {
            while ($kids.Count -lt $n) { $kids.Add((Start-Process powershell -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-Command', "for (`$i = 0; `$i -lt 60; `$i++) { try { [void][Reflection.Assembly]::LoadFrom('$ldir\lib.dll'); break } catch { Start-Sleep -Milliseconds 500 } }; Start-Sleep 60" -PassThru)) }
            # copie neuve de la DLL parfois bloquée quelques secondes par l'antivirus : chaque programme réessaie son chargement
            $deadline = [DateTime]::Now.AddSeconds(40)
            do { Start-Sleep -Milliseconds 500; $nl = @([_OlivM.FileLock]::Lockers([string[]]@("$ldir\lib.dll"))).Count } while ($nl -lt $n -and [DateTime]::Now -lt $deadline)
            $script:LockLog.Clear()
            $got = @(Find-SoftLocker @{ Base = 'logicieltest'; Dirs = @($ldir) })
            # autre lecteur passager possible (antivirus qui analyse la copie) : seuls les processus du test sont comptés
            $kidIds = @($kids | ForEach-Object { $_.Id })
            if ($n -le 5) { Test-Eq "Bibliothèque chargée par $n programmes : retenus" @($got | Where-Object { $_.Pid -in $kidIds }).Count $n }
            else { Test-Eq "Bibliothèque chargée par $n programmes (injection) : aucun retenu, avertissement" ('{0}|{1}' -f $got.Count, [bool]($script:LockLog | Where-Object { $_ -like 'WARN *injection globale*' })) '0|True' }
        }
    } finally {
        foreach ($k in $kids) { Stop-Process -Id $k.Id -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500; Remove-Item -LiteralPath $ldir -Recurse -Force -ErrorAction SilentlyContinue
        $Sync = $injSync
        if ($injLog) { Set-Item function:Write-TaskLog $injLog } else { Remove-Item function:Write-TaskLog -ErrorAction SilentlyContinue }
    }
}
# X-02 : clé USB
Import-SrcFunction 'Test-UsbLarge', 'Test-UsbIsoOnDisk'
Test-Eq 'X-02 : clé de 64 Go'                         (Test-UsbLarge 64GB) $false
Test-Eq 'X-02 : disque de 1 To'                       (Test-UsbLarge 1TB) $true
Test-Eq 'X-02 : ISO absente'                          (Test-UsbIsoOnDisk '' 3) $false
Test-Eq 'X-02 : ISO réseau'                           (Test-UsbIsoOnDisk '\\srv\iso\w.iso' 3) $false
Test-Eq 'X-02 : pas de présélection d''un gros disque' ($code -match 'Items\.Count -eq 1 -and -not \(Test-UsbLarge') $true
# X-12 : fichier hosts jamais réécrit sans sa sauvegarde
Test-Eq 'X-12 : échec de sauvegarde bloquant'         ($code -match '(?s)function Write-HostsFileCore.{0,600}catch \{ throw "sauvegarde du contenu actuel impossible') $true
# X-11 : raccourci de démarrage déplacé par handle
Test-Eq 'X-11 : plus de Move-Item par nom'           ($code -notmatch 'Move-Item -LiteralPath \$Entry\.File' -and $code -match '\[_OlivM\.SafeFs\]::Remove\(\$Entry\.File') $true

# ---------- revue 1.20.16, C-07 : zoom général appliqué aux menus (mesuré à 100 % dans la Sandbox avant correction)
$xsrc = [IO.File]::ReadAllText((Join-Path $root 'src\30-interface-xaml.ps1'), $utf8)
Test-Eq 'C-07 : menus, sous-menus et listes déroulantes suivent UiMenuZoom' ([regex]::Matches($xsrc, [regex]::Escape('Margin="0,0,12,12" LayoutTransform="{DynamicResource UiMenuZoom}"')).Count) 3
Test-Eq 'C-07 : ressource mise à jour par Set-UiZoom' ($code -match '(?s)function Set-UiZoom.{0,200}Set-MenuZoom \$Z') $true
Test-Eq 'C-07 : fenêtres à zoom propre, menus à 100 %' ($code.Contains('$W.Resources[''UiMenuZoom''] = [Windows.Media.Transform]::Identity')) $true
Test-Eq 'C-07 : liste de choix des réglages' ($code.Contains('SetResourceReference([Windows.FrameworkElement]::LayoutTransformProperty, ''UiMenuZoom'')')) $true

# ---------- revue 1.20.16, X-22 / X-23 : plus de Remove-Item -Recurse (Windows PowerShell 5.1 suit les jonctions)
Test-Eq 'X-22 : aucun Remove-Item -Recurse dans les sources' ($code -match 'Remove-Item[^\r\n]*-Recurse') $false
if (Test-NativeType 'SafeFs' 'X-22 : SafeFs.RemoveTree') {
    $rt = Join-Path ([IO.Path]::GetTempPath()) ('olivm-rt-' + [guid]::NewGuid().ToString('N')); $tm = "$rt-temoin"
    [void][IO.Directory]::CreateDirectory("$rt\d\e"); [IO.File]::WriteAllText("$rt\d\e\a.txt", 'x'); [void][IO.Directory]::CreateDirectory($tm); [IO.File]::WriteAllText("$tm\garder.txt", 'x')
    $null = & cmd.exe /c mklink /J "$rt\d\lien" $tm 2>&1
    try {
        [_OlivM.SafeFs]::RemoveTree("$rt\d")
        Test-Eq 'X-22 : arbre supprimé, cible de la jonction intacte' ((-not (Test-Path "$rt\d")) -and (Test-Path "$tm\garder.txt")) $true
        [_OlivM.SafeFs]::RemoveTree("$rt\absent")
        Test-Eq 'X-22 : dossier absent sans erreur' $true $true
        $e = $null; try { [_OlivM.SafeFs]::RemoveTree('C:\') } catch { $e = $_ }
        Test-Eq 'X-22 : racine refusée' ([bool]$e) $true
        $e = $null; try { [_OlivM.SafeFs]::RemoveTree($env:ProgramFiles) } catch { $e = $_ }
        Test-Eq 'X-22 : Program Files refusé' ([bool]$e -and (Test-Path $env:ProgramFiles)) $true
    } finally { foreach ($x in $rt, $tm) { try { if (Test-Path $x) { [IO.Directory]::Delete($x, $true) } } catch { $null = $_ } } }
}

# ---------- revue 1.20.16, X-13 / X-15 : dossiers « introuvables » des variables d'environnement
Import-SrcFunction 'Test-EnvDirCore'
$UserProfilePath = $env:USERPROFILE
Test-Eq 'X-13 : variable inconnue de la machine = jamais introuvable' (Test-EnvDirCore '%OLIVM_INCONNUE_X13%\bin') $true
Test-Eq 'X-13 : variable de l''utilisateur (OneDrive) non jugée'    (Test-EnvDirCore '%OneDrive%\Outils') $true
Test-Eq 'X-13 : dossier système absent détecté'                    (Test-EnvDirCore '%SystemRoot%\olivm-absent-x13') $false
Test-Eq 'X-13 : dossier système présent'                           (Test-EnvDirCore '%SystemRoot%\System32') $true
Test-Eq 'X-13 : profil remplacé par celui de l''utilisateur'       (Test-EnvDirCore '%USERPROFILE%') $true
Test-Eq 'X-13 : valeur précédente gardée avant écriture'           (([regex]::Matches($code, 'Save-EnvBackup \$Path \$Var\r?\n')).Count) 3

# ---------- revue 1.20.16, X-16 : redémarrage de l'Explorateur refusé sans relance automatique
Import-SrcFunction 'Test-ShellAutoRestart'
foreach ($c in @(@($null, $true), @(1, $true), @(0, $false), @('0', $false), @('x', $true))) {
    $script:ArsV = $c[0]; function Get-RegValue { $script:ArsV }
    Test-Eq "X-16 : AutoRestartShell « $($c[0]) »" (Test-ShellAutoRestart) $c[1]
}
Remove-Item function:Get-RegValue -ErrorAction SilentlyContinue
Test-Eq 'X-16 : contrôle sur les deux boutons' (([regex]::Matches($code, 'if \(-not \(Test-ShellAutoRestart\)\) \{ Show-Info')).Count) 2

# ---------- revue 1.20.16, P-21 : « ... » du nettoyage, animation sans fin sur une ligne masquée (fenêtre réduite : fil
# d'interface occupé en permanence)
Add-Type -AssemblyName PresentationFramework
Import-SrcFunction 'Set-CleanSizePending', 'Stop-CleanSizePending', 'Remove-AbsentCleanItem'
function Update-GroupState { param($G) $null = $G }
$ptb = [Windows.Controls.TextBlock]::new(); Set-CleanSizePending $ptb
Test-Eq 'P-21 : « ... » animé pendant le calcul' $ptb.HasAnimatedProperties $true
$CleanUI = @{ abs = @{ Size = $ptb; Check = [Windows.Controls.CheckBox]::new(); Row = [Windows.Controls.Border]::new(); Group = 'g' } }
$GroupUI = @{ g = @{ Items = [Collections.ArrayList]@('abs', 'autre') } }
$Sync = @{ CleanAbsent = @{ abs = 1 } }
Remove-AbsentCleanItem
Test-Eq 'P-21 : élément absent, animation arrêtée' ('{0}|{1}|{2}' -f $ptb.HasAnimatedProperties, $ptb.Opacity, $CleanUI.ContainsKey('abs')) 'False|1|False'
Test-Eq 'P-21 : plus d''animation sans fin'      ($code -notmatch 'RepeatBehavior\]::Forever') $true
Remove-Item function:Update-GroupState -ErrorAction SilentlyContinue
# H-10 (1.21.40) : animations toujours jouées (choix de l'auteur), plus de Test-Anim ni de chemin « sans animation »
Test-Eq 'H-10 : Test-Anim retiré'                      ($code -cmatch 'Test-Anim\b|\$Anim\.Mode') $false
Test-Eq 'H-10 : sortie de fenêtre toujours animée'     ((Get-SrcFunctionText 'Add-WindowAnim') -match '-CloseWindow \$s') $true

# P-21 (suite) : barre indéterminée masquée, animation du modèle Windows arrêtée (vraie fenêtre hors écran)
Import-SrcFunction 'Update-IdleBar', 'Register-IdleBar'
$IdleBarProp = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.ProgressBar]::IsIndeterminateProperty, [Windows.Controls.ProgressBar])
$IdleBarHandler = [EventHandler] { param($s, $e) Update-IdleBar $s }
function Get-BarAnimated($B) {
    $st = [Collections.Generic.Stack[object]]::new(); $st.Push($B); $a = $false
    while ($st.Count) { $o = $st.Pop(); if ($o -ne $B -and $o -is [Windows.UIElement] -and $o.HasAnimatedProperties) { $a = $true }; for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($o); $i++) { $st.Push([Windows.Media.VisualTreeHelper]::GetChild($o, $i)) } }
    $a
}
function Invoke-UiPump { $f = [Windows.Threading.DispatcherFrame]::new(); [void][Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Action]{ $f.Continue = $false }, [Windows.Threading.DispatcherPriority]::Background); [Windows.Threading.Dispatcher]::PushFrame($f) }
$bw = [Windows.Window]::new(); $bw.Left = -10000; $bw.Top = -10000; $bw.Width = 200; $bw.Height = 60; $bw.ShowInTaskbar = $false; $bw.ShowActivated = $false
$bars = @(1, 2 | ForEach-Object { $p = [Windows.Controls.ProgressBar]::new(); $p.Height = 4; $p.IsIndeterminate = $true; $p })
Register-IdleBar $bars[0]
$bsp = [Windows.Controls.StackPanel]::new(); foreach ($p in $bars) { [void]$bsp.Children.Add($p) }; $bw.Content = $bsp
try {
    $bw.Show(); Invoke-UiPump
    Test-Eq 'P-21 : barre indéterminée affichée, animée' ('{0}|{1}' -f (Get-BarAnimated $bars[0]), (Get-BarAnimated $bars[1])) 'True|True'
    foreach ($p in $bars) { $p.Visibility = 'Collapsed' }; Invoke-UiPump
    Test-Eq 'P-21 : barre masquée, animation arrêtée (témoin sans correction : animée)' ('{0}|{1}' -f (Get-BarAnimated $bars[0]), (Get-BarAnimated $bars[1])) 'False|True'
    $bars[0].IsIndeterminate = $false; $bars[0].IsIndeterminate = $true; Invoke-UiPump
    Test-Eq 'P-21 : repassée en indéterminé masquée, toujours arrêtée' (Get-BarAnimated $bars[0]) $false
    $bars[0].Visibility = 'Visible'; Invoke-UiPump
    Test-Eq 'P-21 : réaffichée, animée de nouveau' (Get-BarAnimated $bars[0]) $true
} finally { $bw.Close() }
Test-Eq 'P-21 : toutes les barres de progression enregistrées' (([regex]::Matches($code, 'ProgressBar\]::new\(\)')).Count -le ([regex]::Matches($code, 'ProgressBar\]::new\(\);? ?Register-IdleBar')).Count) $true

# ---------- revue 1.20.16, P-01 : fusion d'une liste relue (Services, Tâches) sans Add-Member par propriété
Import-SrcFunction 'Merge-ListData'
$mo = '{"Name":"a","State":"Stopped"}' | ConvertFrom-Json
$ml = @{ Data = @($mo); Rows = @{ a = @{ Row = [pscustomobject]@{ DataContext = $mo } } } }
$script:mLook = @(); $script:mRebuild = 0
Merge-ListData $ml 'Name' @([pscustomobject]@{ Name = 'a'; State = 'Running'; Co = 'Éditeur' }) { $script:mRebuild++ } { param($k) $script:mLook += $k }
Test-Eq 'P-01 : propriété existante mise à jour'   $mo.State 'Running'
Test-Eq 'P-01 : propriété nouvelle ajoutée'        $mo.Co 'Éditeur'
Test-Eq 'P-01 : ligne rafraîchie, pas reconstruite' ('{0}|{1}' -f ($script:mLook -join ','), $script:mRebuild) 'a|0'
Merge-ListData $ml 'Name' @([pscustomobject]@{ Name = 'b'; State = 'Running' }) { $script:mRebuild++ } { param($k) $null = $k }
Test-Eq 'P-01 : autre composition, liste reconstruite' ('{0}|{1}' -f $script:mRebuild, $ml.Data[0].Name) '1|b'

# ---------- revue 1.20.16, modèle de carte mère : même filtre des valeurs par défaut (Informations et constructeur)
$smbI = [regex]::Match($code, "\`$SmbJunk = '([^']+)'").Groups[1].Value
$smbO = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\52-constructeur.ps1'), $utf8), "\`$junk = '([^']+)'").Groups[1].Value
Test-Eq 'Carte mère : filtre identique dans Informations et constructeur' ($smbI -and $smbI -eq $smbO) $true
Test-Eq 'Carte mère : modèle de la carte filtré côté constructeur' ($code -match '\$bbMod -and \$bbMod -notmatch \$junk') $true
foreach ($c in @(@('Default string', $true), @('To be filled by O.E.M.', $true), @('PRIME B550-PLUS', $false), @('', $true))) {
    Test-Eq "Carte mère : « $($c[0]) » écarté" ($c[0] -match $smbI) $c[1]
}

# ---------- revue 1.20.16, P-05 : sélection des recommandations, compteurs recalculés une fois
$script:nApply = 0
function Update-ApplyButton { $script:nApply++ }
function Set-Badge { }
Import-SrcFunction 'Set-Staged'
$StageBatch = $true; foreach ($i in 1..20) { Set-Staged @{ Current = 0; Staged = $null } 1 }; $StageBatch = $false
Test-Eq 'P-05 : aucun recomptage pendant la sélection groupée' $script:nApply 0
Set-Staged @{ Current = 0; Staged = $null } 1
Test-Eq 'P-05 : recomptage pour un clic seul'            $script:nApply 1
Test-Eq 'P-05 : recomptage final dans Select-RecPage'   ($code -match 'finally \{ \$script:StageBatch = \$false; Update-ApplyButton \}') $true
Remove-Item function:Update-ApplyButton, function:Set-Badge -ErrorAction SilentlyContinue

# ---------- revue 1.20.16, P-08 : empreinte SHA-256 sans Get-FileHash au démarrage
Import-SrcFunction 'Get-FileSha256'
$hf = [IO.Path]::GetTempFileName(); [IO.File]::WriteAllBytes($hf, [byte[]](1..200))
Test-Eq 'P-08 : même empreinte que Get-FileHash' (Get-FileSha256 $hf) ((Get-FileHash -LiteralPath $hf -Algorithm SHA256).Hash)
Remove-Item -LiteralPath $hf -Force
Test-Eq 'P-08 : plus de Get-FileHash dans Sync-StableExe' ([regex]::Match($code, '(?s)function Sync-StableExe \{.*?\n\}').Value -match 'Get-FileSha256 \$StableExe' -and [regex]::Match($code, '(?s)function Sync-StableExe \{.*?\n\}').Value -notmatch 'Get-FileHash') $true

# ---------- revue 1.20.16, H-09 : applications préinstallées de l'utilisateur ciblé (autre compte administrateur)
Import-SrcFunction 'Get-SoftUserAppxRow'
$catH = @{ 'Clipchamp.Clipchamp' = 'Clipchamp'; 'Microsoft.BingNews' = 'Actualités'; 'Microsoft.GetHelp' = 'Obtenir de l''aide' }
$pkH = @(
    [pscustomobject]@{ Name = 'Clipchamp.Clipchamp'; PackageFullName = 'Clipchamp.Clipchamp_3.0.1_neutral__yxz26nhyzhsrt'; PackageFamilyName = 'Clipchamp.Clipchamp_yxz26nhyzhsrt'; Version = '3.0.1'; NonRemovable = $false; SignatureKind = 'Store' }
    [pscustomobject]@{ Name = 'Microsoft.BingNews'; PackageFullName = 'Microsoft.BingNews_4.1_x64__8wekyb3d8bbwe'; PackageFamilyName = 'Microsoft.BingNews_8wekyb3d8bbwe'; Version = '4.1'; NonRemovable = $false; SignatureKind = 'Store' }
    [pscustomobject]@{ Name = 'Microsoft.GetHelp'; PackageFullName = 'Microsoft.GetHelp_10_x64__8wekyb3d8bbwe'; PackageFamilyName = 'Microsoft.GetHelp_8wekyb3d8bbwe'; Version = '10'; NonRemovable = $true; SignatureKind = 'Store' }
    [pscustomobject]@{ Name = 'Microsoft.WindowsCalculator'; PackageFullName = 'Microsoft.WindowsCalculator_11_x64__8wekyb3d8bbwe'; PackageFamilyName = 'Microsoft.WindowsCalculator_8wekyb3d8bbwe'; Version = '11'; NonRemovable = $false; SignatureKind = 'Store' })
$appsH = @(@{ Id = 'MSIX\Microsoft.BingNews_4.1_x64__8wekyb3d8bbwe'; LocalId = 'MSIX\Microsoft.BingNews_4.1_x64__8wekyb3d8bbwe'; Pfn = 'Microsoft.BingNews_8wekyb3d8bbwe' })
$rowH = @(Get-SoftUserAppxRow $pkH $appsH $catH)
Test-Eq 'H-09 : seule l''application manquante ajoutée' (($rowH | ForEach-Object { $_.Pfn }) -join ',') 'Clipchamp.Clipchamp_yxz26nhyzhsrt'
Test-Eq 'H-09 : libellé du catalogue, source Store'    ('{0}|{1}|{2}' -f $rowH[0].Name, $rowH[0].Src, $rowH[0].ForUser) 'Clipchamp|store|True'
Test-Eq 'H-09 : aucune liste = aucune ligne'           (@(Get-SoftUserAppxRow @() $appsH $catH).Count) 0
Test-Eq 'H-09 : tout déjà listé = aucune ligne'        (@(Get-SoftUserAppxRow $pkH @(@{ Pfn = 'Clipchamp.Clipchamp_yxz26nhyzhsrt' }, $appsH[0]) $catH).Count) 0
Test-Eq 'H-09 : complété seulement pour un autre compte' ($code -match '\$Sync\.WgUser = @\{ Sid = \$UserSid; Name = \$UserName; Other = \(\$HkuSidOk -and \$UserSid -and \$UserSid -ne \$me\)') $true
Test-Eq 'H-08 : paquet absent signalé dans le bilan'  ($code -match "if \(-not \`$found\) \{ Write-TaskLog '  non retiré : aucun paquet de ce nom installé[^']*' 'WARN' \}") $true

# ---------- revue 1.20.16, I-02 : contrôle profond du dossier de l'application et empreinte du script du lanceur
if (Test-NativeType 'AppDir' 'I-02 : AppDir.Check') {
    $it = Join-Path ([IO.Path]::GetTempPath()) ('olivm-i02-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory("$it\a\b"); [IO.File]::WriteAllText("$it\a\b\f.txt", 'x')
    try {
        # dossier du compte de test (propriétaire = l'utilisateur, pas Administrateurs) : écart signalé avec son chemin
        $w = [_OlivM.AppDir]::Check($it, 100)
        Test-Eq 'I-02 : arborescence non conforme signalée' ([bool]$w) $true
        Test-Eq 'I-02 : motif lisible'                     ($w -match 'propriétaire|héritage|écriture permise') $true
        Test-Eq 'I-02 : plafond d''éléments'                ([_OlivM.AppDir]::Check($it, 0) -match 'plus de 0 ') $true
        Test-Eq 'I-02 : dossier absent signalé'            ([bool]([_OlivM.AppDir]::Check("$it\absent", 100))) $true
    } finally { try { [IO.Directory]::Delete($it, $true) } catch { $null = $_ } }
}
$esrc = [IO.File]::ReadAllText((Join-Path $root 'src\00-entree.ps1'), $utf8)
Test-Eq 'I-02 : contrôle profond avant « ok »'         ($esrc -match '(?s)Get-DirAclState \$Path \} catch \{ \$false \}\)\) \{\s+\$why = Test-AppDirTree \$Path\s+if \(-not \$why\) \{ return ''ok'' \}') $true
# 2.0.18 : rien de compressé ni chargé en mémoire (détecté par les antivirus) ; DLL modifiée jamais chargée
Test-Eq '2.0.18 : DLL jamais chargée en mémoire'       ($code -match 'Reflection\.Assembly\]::Load\(' -or (@(Get-ChildItem (Join-Path $root 'native'), (Join-Path $root 'launcher') -Filter '*.cs' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join '') -match 'Assembly\]?(::|\.)Load\(|GZipStream|-EncodedCommand') $false
& {
    $NativePath = Join-Path ([IO.Path]::GetTempPath()) ('olivm-natif-' + [guid]::NewGuid().ToString('N') + '.dll'); $NativeSha = '0' * 64
    Import-SrcFunction Import-NativeDll
    try { [IO.File]::WriteAllText($NativePath, 'x'); $er = ''; try { Import-NativeDll } catch { $er = "$_" } } finally { [IO.File]::Delete($NativePath) }
    Test-Eq '2.0.18 : DLL modifiée, refusée'           ($er -like 'code natif modifié*') $true
}
Test-Eq 'I-02 : recontrôle après mise en conformité'   ($esrc -match '\$after = Test-AppDirTree \$Path\s+if \(\$after\) \{ \$script:AppDirIssue = \$after; return ''unsafe'' \}') $true
$lsrcI = [IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8)
Test-Eq 'I-02 : lanceur, contrôle profond'             ($lsrcI -match 'if \(IsSafe\(root\) && DeepOk\(root\)\) return true;' -and $lsrcI -match 'return IsSafe\(root\) && !IsLink\(root\) && DeepOk\(root\);') $true
# commande réelle du lanceur exécutée : script conforme lancé, script remplacé refusé (code 3, rien d'exécuté)
$cmdI = [regex]::Match($lsrcI, 'psi\.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command \\"(.+?)\\"";').Groups[1].Value
if (Test-Prereq ([bool]$cmdI) 'I-02 : commande du lanceur introuvable') {
    $sf = Join-Path ([IO.Path]::GetTempPath()) ('olivm-i02-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $body = [Text.Encoding]::UTF8.GetBytes("'lance'`n")
    [IO.File]::WriteAllBytes($sf, $body)
    $sha = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($body)) -replace '-', ''
    $oldEnv = @($env:_OLIVM_SELF, $env:_OLIVM_SCRIPT_SHA256)
    try {
        $env:_OLIVM_SELF = $sf; $env:_OLIVM_SCRIPT_SHA256 = $sha
        $o1 = & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command $cmdI; $c1 = $LASTEXITCODE
        Test-Eq 'I-02 : script conforme exécuté'            ("$c1|$(@($o1) -join '')") '0|lance'
        [IO.File]::WriteAllBytes($sf, [Text.Encoding]::UTF8.GetBytes("'remplace'`n"))
        $o2 = & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -Command $cmdI; $c2 = $LASTEXITCODE
        Test-Eq 'I-02 : script remplacé jamais exécuté'     ("$c2|$(@($o2) -join '')") '3|'
    } finally { $env:_OLIVM_SELF = $oldEnv[0]; $env:_OLIVM_SCRIPT_SHA256 = $oldEnv[1]; Remove-Item -LiteralPath $sf -Force -ErrorAction SilentlyContinue }
}

# ---------- revue 1.21.34, lot 1.21.36
$natSon = [IO.File]::ReadAllText((Join-Path $root 'native\Son.cs'), $utf8)
$natCam = [IO.File]::ReadAllText((Join-Path $root 'native\Camera.cs'), $utf8)
$natDisk = [IO.File]::ReadAllText((Join-Path $root 'native\AnalyseDisque.cs'), $utf8)
$natScr = [IO.File]::ReadAllText((Join-Path $root 'native\Ecrans.cs'), $utf8)
# A-03 : PROPVARIANT de 24 octets (16 avant : GetValue et PropVariantClear écrivaient au-delà de la variable)
if (Test-NativeType 'Son' 'A-03 : taille de PROPVARIANT') { Test-Eq 'A-03 : PROPVARIANT 24 octets' ([Runtime.InteropServices.Marshal]::SizeOf([type]'_OlivM.Son+PropVar')) 24 }
# A-04 : test du micro, objets COM libérés à l'arrêt et en cas d'échec au démarrage
Test-Eq 'A-04 : MicStop libère le flux'                ($natSon -match '(?s)public static void MicStop\(\) \{.+?ReleaseComObject\(MicMe\).+?ReleaseComObject\(MicCl\)') $true
Test-Eq 'A-04 : échec du démarrage, flux libéré'       ([regex]::Matches($natSon, '\{ MicStop\(\); return rc; \}').Count -ge 3) $true
# A-05 / C-05 : webcam, numéro de génération propre à chaque fil (plus de drapeau Run partagé)
Test-Eq 'A-05 : drapeau partagé retiré'                ($natCam -match '\bRun\b') $false
Test-Eq 'A-05 : boucle liée à sa génération'           ($natCam -match 'while \(Alive\(g\)\)' -and $natCam -match 'if \(Alive\(g\)\) \{ [^\n]*Buf = o;') $true
# B-06 : moniteur, valeur de température et Run de noms distincts (casse ignorée par PowerShell)
Test-Eq 'B-06 : paramètre $V écrasé'                   ($code -match 'param\(\$Lab, \$V\)') $false
# B-01 : installateur PawnIO hors de %TEMP%, sous un nom unique, dossier protégé exigé ; module vérifié sur les octets renvoyés
$pawn = [regex]::Match($code, "(?s)Start-BgJob 'PawnSetup' @'.+?'@").Value
Test-Eq 'B-01 : installateur hors de %TEMP%'           ($pawn -match 'env:TEMP') $false
Test-Eq 'B-01 : dossier protégé, nom unique'           ($pawn -match 'AppDirSafe' -and $pawn -match "PawnIO_setup-' \+ \[guid\]::NewGuid\(\)" -and $pawn -match '\} finally \{ Remove-Item -LiteralPath \$f') $true
$pmod = ''
foreach ($a in $asts) { $f = $a.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-PawnModule' }, $true); if ($f) { $pmod = $f.Extent.Text; break } }
Test-Eq 'B-01 : module, une seule lecture vérifiée'    ($pmod -and $pmod -notmatch 'Get-FileHash' -and ([regex]::Matches($pmod, 'ReadAllBytes')).Count -eq 2) $true
# B-02 / C-14 : aucune boîte modale ouverte directement par la suite d'une tâche de fond (passage du minuteur)
$modal = @('Show-Info', 'Show-Dialog', 'Confirm-Action', 'Show-StressResult')
$inTick = [Collections.Generic.List[string]]::new()
foreach ($asg in $main.FindAll({ param($x) $x -is [System.Management.Automation.Language.AssignmentStatementAst] -and "$($x.Left)" -like '$BgJobDone`[*' }, $true)) {
    foreach ($c in $asg.Right.FindAll({ param($x) $x -is [System.Management.Automation.Language.CommandAst] -and $modal -contains $x.GetCommandName() }, $true)) {
        $ok = $false
        for ($p = $c.Parent; $p -and $p -ne $asg; $p = $p.Parent) { if ($p -is [System.Management.Automation.Language.CommandAst] -and $p.GetCommandName() -eq 'Invoke-OutOfTick') { $ok = $true; break } }
        if (-not $ok) { $inTick.Add(('{0} : {1}' -f $asg.Left, $c.GetCommandName())) }
    }
}
Test-Eq 'B-02 : test de charge, boîte hors du minuteur' ($code -match 'Invoke-OutOfTick \{ Show-StressResult \}' -and $code -notmatch ';\s*Show-StressResult \}') $true
Test-Eq 'C-14 : suites de tâches de fond sans boîte modale directe' (@($inTick | Where-Object { $_ -match "'(OffLang|WinLang|BtOp)'" }) -join ' ; ') ''
# C-10 : tout script passé à Start-BgJob par une variable $...Script est défini dans src
$bgVars = @([regex]::Matches($code, 'Start-BgJob ''[^'']+'' \$(\w+Script)\b') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$bgMiss = @($bgVars | Where-Object { $code -notmatch ('(?m)^\s*\${0}\s*=' -f [regex]::Escape($_)) })
Test-Eq 'C-10 : scripts de tâches de fond définis'     ($bgMiss -join ', ') ''
Test-Eq 'C-10 : propriétés du son sans tâche fantôme'  ($code -match 'SndPropsScript') $false
# C-08 : écrans, retour à l'instantané d'avant le changement (et non au mode opposé)
Test-Eq 'C-08 : instantané natif'                      ($natScr -match 'public static byte\[\]\[\] Save\(\)' -and $natScr -match 'public static int Restore\(byte\[\]\[\] s\)') $true
Test-Eq 'C-08 : mode non confirmé, instantané remis'   ((Get-SrcFunctionText 'Set-ScreenTopology') -match 'Restore-ScreenSnapshot \$snap' -and (Get-SrcFunctionText 'Invoke-ScreenAction') -match 'Restore-ScreenSnapshot \$snap') $true
# C-15 : outil de déploiement d'Office refusé si le dossier de l'application n'est pas protégé
Test-Eq 'C-15 : setup.exe d''Office, dossier protégé'  ([regex]::Match($code, '(?s)\$OfficeLangScript = @''.+?''@').Value -match 'if \(-not \$Sync\.AppDirSafe\) \{ throw') $true
# D-04 : corbeille, avertissement avant toute suppression définitive (FOF_WANTNUKEWARNING)
Test-Eq 'D-04 : FOF_WANTNUKEWARNING'                   ($natDisk -match 'recycle \? 0x0040 \| 0x4000 : 0') $true
# D-02 : fenêtre sans barre de zoom, pas d'erreur à l'ouverture
Import-SrcFunction Initialize-ChildZoom
$wz = [pscustomobject]@{ Uid = 'Essai' }; $wz | Add-Member -MemberType ScriptMethod -Name FindName -Value { param($n) $null = $n; $null }
$zErr = ''; try { Initialize-ChildZoom $wz } catch { $zErr = "$($_.Exception.Message)" }
Test-Eq 'D-02 : barre de zoom absente, sans erreur'    $zErr ''
# D-10 : services, contrôle avant le marquage « occupé »
$svcA = Get-SrcFunctionText 'Invoke-SvcAction'
Test-Eq 'D-10 : action refusée sans bloquer l''onglet' ($svcA.IndexOf('Test-SvcActionAllowed') -ge 0 -and $svcA.IndexOf('Test-SvcActionAllowed') -lt $svcA.IndexOf('$SvcUI.Busy = @{')) $true
# D-12 : message de Confirm-Action entre parenthèses quand il est concaténé (sinon arguments perdus dans $args)
Test-Eq 'D-12 : Confirm-Action concaténé'              ($code -match 'Confirm-Action "[^"]*"\s*\+') $false
# G-02 : tâche d'ouverture de session en priorité normale, ancienne tâche réenregistrée
Test-Eq 'G-02 : priorité de la tâche'                  ((Get-SrcFunctionText 'Set-AutoStart') -match '\$td\.Settings\.Priority = 4') $true
Test-Eq 'G-02 : tâche restée à 7 réenregistrée'        ((Get-SrcFunctionText 'Update-AutoStart') -match 'Settings\.Priority -gt 6') $true
# I-18 / I-19 : mise à jour de l'application
# I-18 : bandeau « Plus tard » retiré en 2.0.5 (mise à jour obligatoire) : une recherche demandée relance le même circuit
Test-Eq 'I-18 : recherche demandée, circuit automatique'  ($code -match '\$UpdUI\.Auto\.Start\(\); Invoke-UpdAuto' -and $code -notmatch 'UpdUI\.Dismissed') $true
Test-Eq 'I-19 : texte d''état inexistant retiré'       ($code -match 'SetUI\.UpdStatus') $false
# texte d'une fonction des scripts du worker (here-strings, hors de l'AST principal)
function Get-WorkerFunctionText([string]$Name) { $m = [regex]::Match($code, '(?ms)^function ' + [regex]::Escape($Name) + '\b.*?(?=^function |^''@)'); if ($m.Success) { $m.Value } else { '' } }

# Mise à jour constructeur : HP Image Assistant extrait dans Program Files\HP\HPIA (le paquet winget l'extrayait dans
# C:\SWSetup, copie refusée avant exécution et réinstallée au même endroit par le bouton) ; arguments vus par winget
Invoke-Expression ([regex]::Match($code, '(?ms)^function Get-OemToolArg\b.*?(?=^''@)').Value)
$oa = @(Get-OemToolArg 'HP.ImageAssistant'); $oj = $oa -join ' '
Test-Eq 'HPIA : réinstallation forcée'                    ($oa -contains '--force') $true
Test-Eq 'HPIA : extraction dans Program Files\HP\HPIA'    ($oj -match ([regex]::Escape('--override "/s /e /f \"' + (Join-Path $env:ProgramFiles 'HP\HPIA') + '\""') + '$')) $true
Test-Eq 'Dell : arguments winget sans override'           ((@(Get-OemToolArg 'Dell.CommandUpdate.Universal') -join ' ') -match '--override|--force') $false
$oemSrc = [IO.File]::ReadAllText((Join-Path (Join-Path $root 'src') '52-constructeur.ps1'), [Text.UTF8Encoding]::new($false))
Test-Eq 'Outil constructeur : un seul jeu d''arguments winget' ([regex]::Matches($oemSrc, "'install', '-e', '--id'").Count -eq 1 -and [regex]::Matches($oemSrc, 'Get-OemToolArg (\$Id|\$Sync\.OemToolId)').Count -eq 2) $true
# rapport 2.0.0 : Dell Command | Update inscrit comme installé mais dcu-cli.exe introuvable, winget 0x8A15002B à chaque essai
Test-Eq 'Outil constructeur 0x8A15002B : réinstallation forcée (auto et bouton)' ([regex]::Matches($oemSrc, "\`$rc -eq -1978335189 -and \`$a -notcontains '--force'").Count -eq 2 -and [regex]::Matches($oemSrc, "\(\`$a \+ '--force'\)").Count -eq 2) $true
$fdm = [regex]::Match($oemSrc, '(?ms)^\s*\$findDcu = (\{.*?^\s{16}\})')
Test-Eq 'Dell : recherche de dcu-cli extraite'            $fdm.Success $true
if ($fdm.Success) {
    $fdSb = & ([scriptblock]::Create($fdm.Groups[1].Value))
    $fdTmp = Join-Path ([IO.Path]::GetTempPath()) ('olivm-dcu-' + [guid]::NewGuid().ToString('N'))
    $fdPf = $env:ProgramFiles; $fdPf86 = ${env:ProgramFiles(x86)}
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $fdTmp 'pf\Dell\CommandUpdate'))
        $env:ProgramFiles = Join-Path $fdTmp 'pf'; ${env:ProgramFiles(x86)} = Join-Path $fdTmp 'pf86'
        Test-Eq 'Dell : dcu-cli absent = rien'                ([string](& $fdSb)) ''
        [IO.File]::WriteAllText((Join-Path $fdTmp 'pf\Dell\CommandUpdate\dcu-cli.exe'), '')
        Test-Eq 'Dell : dcu-cli trouvé dans Program Files'    ([string](& $fdSb)) (Join-Path $fdTmp 'pf\Dell\CommandUpdate\dcu-cli.exe')
    } finally { $env:ProgramFiles = $fdPf; ${env:ProgramFiles(x86)} = $fdPf86; Remove-Item -LiteralPath $fdTmp -Recurse -Force -ErrorAction SilentlyContinue }
}
Test-Eq 'Dell : dossier inscrit retenu sous Program Files seulement' ($fdm.Groups[1].Value -match 'GetFullPath' -and $fdm.Groups[1].Value -match '\$p\.StartsWith\(\$_, \[StringComparison\]::OrdinalIgnoreCase\)') $true
Test-Eq 'HPIA hors Program Files : installation tentée'   ($code -match 'if \(-not \$pfHp -and \(Install-OemTool ''HP\.ImageAssistant''') $true
Test-Eq 'HPIA 4096 (grand public) : pas une erreur'       ($code -match '(?s)elseif \(\$rc -in 4096, 16386\) \{.*?\$res\.Note = .*?\}\s*elseif \(\$rc -ne 0 -and \$rc -ne 4104\)') $true
Test-Eq 'Outil constructeur en échec : pilotes WU lus'    ($code -match '(?s)\$res\.Error = \$_\.Exception\.Message; Write-TaskLog "Mises à jour constructeur.*?Get-WuDriverItem 3 4') $true
Test-Eq 'Carte : pilotes WU listés sous l''erreur'        ($code -match 'if \(-not \$r\.WuDone\) \{ Add-OemAssistantLine \$p \$r; return \}') $true

# Assistant du constructeur des modèles grand public, installé s'il manque
# fonction seule (suivie dans le script de recherche par le bloc principal, à ne pas exécuter ici)
Invoke-Expression ([regex]::Match($code, '(?ms)^function Get-OemAssistant\b.*?^\}').Value)
$oaId = { param($v, $m, $c) $x = Get-OemAssistant $v $m $c; if ($x) { $x.Id } else { '' } }
Test-Eq 'Assistant : HP Pavilion'                         (& $oaId 'HP' 'HP Pavilion Laptop 15-eh1xxx' $false) 'HP.SupportAssistant'
Test-Eq 'Assistant : HP 15s (grand public)'               (& $oaId 'HP' 'HP 15s-fq2xxx' $false) 'HP.SupportAssistant'
Test-Eq 'Assistant : HP non suivi par HPIA (4096)'        (& $oaId 'HP' 'HP 470 G7 Notebook PC' $true) 'HP.SupportAssistant'
Test-Eq 'Assistant : HP EliteBook (professionnel)'        (& $oaId 'HP' 'HP EliteBook 840 G8 Notebook PC' $false) ''
Test-Eq 'Assistant : HP 250 G8 (professionnel)'           (& $oaId 'HP' 'HP 250 G8 Notebook PC' $false) ''
Test-Eq 'Assistant : Dell Inspiron'                       (& $oaId 'Dell Inc.' 'Inspiron 15 3520' $false) 'XPDCCXDN26VNBT'
Test-Eq 'Assistant : Dell G15'                            (& $oaId 'Dell Inc.' 'Dell G15 5530' $false) 'XPDCCXDN26VNBT'
Test-Eq 'Assistant : Dell Latitude (professionnel)'       (& $oaId 'Dell Inc.' 'Latitude 5440' $false) ''
Test-Eq 'Assistant : Lenovo IdeaPad'                      (& $oaId 'LENOVO' ('IdeaPad 5 15ALC05 ' + [char]0xB7 + ' 82LN') $false) '9WZDNCRFJ4MV'
Test-Eq 'Assistant : Lenovo ThinkPad (professionnel)'     (& $oaId 'LENOVO' ('ThinkPad T14 Gen 3 ' + [char]0xB7 + ' 21AH') $false) ''
Test-Eq 'Assistant : autre constructeur'                  (& $oaId 'ASUSTeK COMPUTER INC.' 'VivoBook' $false) ''
Test-Eq 'Assistant : Microsoft Store par winget'          ((@(Get-OemToolArg '9WZDNCRFJ4MV') -join ' ') -match '--source msstore$') $true
Test-Eq 'Assistant : HP Support Assistant (source winget)' ((@(Get-OemToolArg 'HP.SupportAssistant') -join ' ') -match 'msstore|--override') $false
Test-Eq 'Assistant : installé après la recherche'         ($code -match '(?s)\$as = Get-OemAssistant \$man \$res\.Model \(\[bool\]\$res\.HpConsumer\).*?Install-OemTool \$as\.Id \$as\.Name 5 5') $true
# Nettoyage : avancement réel élément par élément et bilan (avant : barre sans fin, rien sur ce qui était nettoyé)
Import-SrcFunction Format-SizeUi, Get-PluralOf, Format-CleanFreed, Get-CleanRunState
Test-Eq 'Nettoyage : 1,5 Go libéré (accord)'              (Format-CleanFreed (1.5GB)) '1,50 Go libéré'
Test-Eq 'Nettoyage : 300 Mo libérés'                      (Format-CleanFreed (300MB)) '300,00 Mo libérés'
Test-Eq 'Nettoyage : élément vidé'                        (Get-CleanRunState @{ State = 'ok'; Freed = 2.5GB; Approx = $false; Left = 0 }).T '2,50 Go libérés'
Test-Eq 'Nettoyage : élément déjà vide'                   (Get-CleanRunState @{ State = 'ok'; Freed = 0; Approx = $false; Left = 0 }).T 'déjà vide'
Test-Eq 'Nettoyage : outil Windows, espace approché'      (Get-CleanRunState @{ State = 'ok'; Freed = 3GB; Approx = $true; Left = 0 }).T 'environ 3,00 Go libérés'
Test-Eq 'Nettoyage : fichiers ouverts conservés'          (Get-CleanRunState @{ State = 'warn'; Freed = 10MB; Approx = $false; Left = 3 }).T '10,00 Mo libérés, 3 éléments conservés (fichiers ouverts)'
Test-Eq 'Nettoyage : échec en rouge'                      (Get-CleanRunState @{ State = 'fail'; Freed = 0; Msg = 'x' }).B 'ErrFgBrush'
Test-Eq 'Nettoyage : en attente'                          (Get-CleanRunState @{ State = 'wait'; Freed = 0 }).T 'en attente'
Test-Eq 'Nettoyage : cause de l''échec affichée'          (Get-CleanRunState @{ State = 'fail'; Freed = 0; Msg = 'accès refusé' }).T 'échec : accès refusé'
Test-Eq 'Nettoyage : bilan en fenêtre à la fin'           ($code -match 'Show-CleanReport \$Script:CleanReport' -and $code -notmatch 'CleanRunBox|Update-CleanRun\b') $true
Test-Eq 'Nettoyage : élément en cours dans la barre du bas' ($code -match '\$det = '' : \{0\} \(\{1\}/\{2\}\)''') $true
# file d'attente : rang de l'action dans la chaîne et barre du bas sur l'ensemble
Import-SrcFunction Get-ChainPos, Get-ChainPrefix, Get-ChainPct
$RunQueue = [Collections.Generic.List[object]]::new(); $ChainState = @{ Started = 1 }
Test-Eq 'File : action seule, pas de préfixe'             (Get-ChainPrefix) ''
$RunQueue.Add(@{}); $RunQueue.Add(@{}); $RunQueue.Add(@{})
Test-Eq 'File : 1re action sur 4'                         (Get-ChainPrefix) 'Action 1/4  ·  '
Test-Eq 'File : barre, 1re action à moitié'               (Get-ChainPct 50) ([double]12.5)
$ChainState.Started = 2; $RunQueue.RemoveAt(0)
Test-Eq 'File : 2e action sur 4'                          (Get-ChainPrefix) 'Action 2/4  ·  '
Test-Eq 'File : barre, 2e action terminée'                (Get-ChainPct 100) ([double]50)
Test-Eq 'File : compteur remis à zéro en fin de chaîne'   ((Get-SrcFunctionText 'Complete-RunChain') -match '\$ChainState\.Started = 0') $true
Test-Eq 'File : compteur avancé à chaque lancement'       ((Get-SrcFunctionText 'Start-RunItem') -match '\$ChainState\.Started\+\+') $true
Test-Eq 'File : « [1/1] » retiré du bas'                  ($code -match [regex]::Escape("-replace '^\[1/1\] ', ''")) $true
# webcam : imprimantes et scanners (classe Image) écartés ; aucune caméra = pas de fenêtre
Test-Eq 'Webcam : classe Image limitée aux webcams USB'   ((Get-SrcFunctionText 'Get-CamDevice') -match '\$_\.Class -eq ''Camera'' -or "\$\(\$_\.Service\)" -match ''\^\(usbvideo\|uvc\)''') $true
Test-Eq 'Webcam : aucune caméra, fenêtre non ouverte'     ((Get-SrcFunctionText 'Show-CamTest') -match '(?s)if \(-not \$names\.Count -and -not \$cams\.Count\).*?return.*?New-TestWindow') $true
Test-Eq 'Réglages caméra : imprimantes non comptées'      ([regex]::Matches($code, "PNPClass -eq 'Camera' -or `"\`$\(\`$_\.Service\)`" -match '\^\(usbvideo\|uvc\)'").Count) 2
Test-Eq 'Confidentialité et extensions retirées'          ($code -match 'New-PrivCard|Update-ExtCard|Get-BrowserExt') $false
# test du clavier : touches facultatives comptées seulement si appuyées, touche absente (clic droit) retirée du compte
Import-SrcFunction Get-KeyTestCount
$kk = @(0x41, 0x42, 0x5D, 0x67)
Test-Eq 'Clavier : Menu et pavé non comptés sans appui'   ((Get-KeyTestCount $kk @{ 0x41 = 1 } @{} @(0x5D, 0x67)).Tot) 2
Test-Eq 'Clavier : touche facultative appuyée comptée'    ((Get-KeyTestCount $kk @{ 0x41 = 1; 0x67 = 1 } @{} @(0x5D, 0x67)).Tot) 3
Test-Eq 'Clavier : touche absente retirée'                ('{0}/{1}' -f (Get-KeyTestCount $kk @{ 0x41 = 1 } @{ 0x42 = 1 } @(0x5D, 0x67)).Ok, (Get-KeyTestCount $kk @{ 0x41 = 1 } @{ 0x42 = 1 } @(0x5D, 0x67)).Tot) '1/1'
Test-Eq 'Clavier : Menu, Inser et pavé facultatifs'       ($code -match [regex]::Escape('$KeyOptional = @(0x2D, 0x5D) + @($KeyPad')) $true
Test-Eq 'Clavier : clic droit sur une touche'             ($code -match 'Add_MouseRightButtonUp\(\{ param\(\$s, \$e\) Switch-KeyAbsent') $true
# tests de périphériques : même message quand rien n'est branché
Test-Eq 'Tests : message commun sans périphérique'        ([regex]::Matches($code, "Show-NoDevice 'Aucun(e)? (manette|micro|webcam) branchée? sur ce poste\.'").Count) 3
Test-Eq 'Outils : clé du BIOS absente non affichée'       ((Get-SrcFunctionText 'Update-LicCard') -match "'Clé du BIOS' 'aucune'") $false
# HP grand public : HP Image Assistant ni installé ni lancé ; 16386 = modèle non suivi ; assistant enregistré pour la session
Test-Eq 'HP grand public : HPIA évité'                    ($code -match '(?s)if \(Get-OemAssistant \$man \$res\.Model \$false\) \{.*?\$res\.HpConsumer = \$true.*?break\s*\}\s*Set-JobStep ''Oem'' 1 4 ''outil HP Image Assistant''') $true
Test-Eq 'HPIA 16386 : modèle non suivi, pas une erreur'   ($code -match 'elseif \(\$rc -in 4096, 16386\)') $true
Test-Eq 'Assistant : PFN HP et Lenovo'                    ((& { $x = Get-OemAssistant 'HP' 'HP Laptop 14s-fq0xxx' $false; $x.Pfn }) + '|' + (& { $x = Get-OemAssistant 'LENOVO' 'IdeaPad 3' $false; $x.Pfn })) 'AD2F1837.HPSupportAssistant_v10z8vjag6ke6|E046963F.LenovoCompanion_k1h2ywk1493x8'
Test-Eq 'Assistant : enregistré pour la session'          ($code -match '(?s)function Register-OemAppForUser.*?-RunLevel Limited.*?Add-AppxPackage -RegisterByFamilyName') $true
Test-Eq 'Assistant : présence vérifiée après winget'      ($code -match '(?s)Install-OemTool \$as\.Id \$as\.Name 5 5\).*?if \(& \$as\.Test\) \{ \$res\.Assistant\.State = ''installed''') $true
# Store : 0x80073D02 (application ouverte) : processus du paquet fermés puis une nouvelle demande, message clair sinon
Test-Eq 'Store : application ouverte, nouvelle demande'   ($code -match '(?s)-eq ''80073D02''\) \{\s*\$a\.InUse = \$true\s*\$nk = Stop-PackageProcess \$a\.X\.Pfn.*?UpdateAppByPackageFamilyNameAsync') $true
Test-Eq 'Store : processus du dossier du paquet seuls'    ((Get-WorkerFunctionText 'Stop-PackageProcess') -match 'StartsWith\(\$l \+ ''\\'', \[StringComparison\]::OrdinalIgnoreCase\)') $true
Test-Eq 'Store : message si l''application reste ouverte' ($code -match 'application encore ouverte \(0x80073D02\) : la fermer puis relancer') $true
# Manette : schéma du modèle reconnu (fabricant USB, XInput), croix directionnelle POV, commandes à leur place
Import-SrcFunction Get-PadBit, Get-PadPovBit, Get-PadKind, Get-PadLayout, ConvertFrom-PadLine
Test-Eq 'Manette : POV haut / diagonale / droite / repos'  ('{0}|{1}|{2}|{3}' -f (Get-PadPovBit 0), (Get-PadPovBit 4500), (Get-PadPovBit 9000), (Get-PadPovBit 65535)) ('{0}|{1}|{2}|0' -f ([long]1 -shl 40), (([long]1 -shl 40) -bor ([long]1 -shl 41)), ([long]1 -shl 41))
Test-Eq 'Manette : modèles reconnus'                       ((Get-PadKind 'X' 0 0), (Get-PadKind 'J' 0x054C 0x09CC), (Get-PadKind 'J' 0x054C 0x0CE6), (Get-PadKind 'J' 0x057E 0x2009), (Get-PadKind 'J' 0x046D 0xC216), (Get-PadKind 'J' 0x054C 0x0268) -join ',') 'xbox,ps,ps,switch,generic,generic'
Test-Eq 'Manette : ligne winmm lue (DualShock 4, POV)'     (& { $x = ConvertFrom-PadLine 'J|0|Wireless Controller|1|50,50,50,50,0,0|14|1356|2508|0'; '{0}|{1}|{2}' -f $x.Kind, $x.Btn, $x.Nb }) ('ps|{0}|14' -f (1 -bor ([long]1 -shl 40)))
Test-Eq 'Manette : ancienne ligne sans fabricant'          (& { $x = ConvertFrom-PadLine 'J|1|Pad|3|50,50,50,50,50,50|10'; '{0}|{1}' -f $x.Kind, $x.Btn }) 'generic|3'
Test-Eq 'Manette : commandes du schéma'                    ('{0},{1},{2},{3}' -f @(Get-PadLayout 'xbox' 0).Count, @(Get-PadLayout 'ps' 0x09CC).Count, @(Get-PadLayout 'switch' 0x2009).Count, @(Get-PadLayout 'generic' 0).Count) '16,18,18,16'
Test-Eq 'Manette : Xbox, A en bas et Y en haut'            (& { $l = @(Get-PadLayout 'xbox' 0); $a = @($l | Where-Object { $_.L -eq 'A' })[0]; $y = @($l | Where-Object { $_.L -eq 'Y' })[0]; '{0}|{1}' -f ($a.Y -gt $y.Y), $a.M }) 'True|4096'
Test-Eq 'Manette : DualSense, bouton Create'               (@(Get-PadLayout 'ps' 0x0CE6 | Where-Object { $_.L -eq 'Create' }).Count) '1'
Test-Eq 'Manette : générique, boutons numérotés'           ((@(Get-PadLayout 'generic' 0 | Where-Object { $_.N } | Sort-Object { $_.N } | ForEach-Object { $_.L }) -join ',')) '1,2,3,4,5,6,7,8,9,10,11,12'
Test-Eq 'Manette : fabricant et POV lus en natif'          ((Get-Content -Raw -Encoding UTF8 (Join-Path $root 'native\Tests.cs')) -match '"\|" \+ c\.Mid \+ "\|" \+ c\.Pid \+ "\|" \+ \(j\.POV & 0xFFFF\)') $true

# Vue d'ensemble : nettoyage en un clic sans corbeilles / Windows.old..., optimisation, mode Simple
Import-SrcFunction Get-OvCleanId, Test-PageAllowed
$OvSimplePages = @('Info', 'Log', 'Settings')
Test-Eq 'Vue d''ensemble : nettoyage, éléments retenus'    ((Get-OvCleanId @('Temp', 'Recycle', 'WindowsOld', 'Logs', 'Thumbs', 'Prefetch', 'Inconnu') @{ Temp = 10; Recycle = 99; WindowsOld = 99; Logs = 0; Thumbs = 5; Prefetch = 3 } @('Recycle', 'WindowsOld', 'RestorePoints', 'RecallData', 'Prefetch')) -join ',') 'Temp,Thumbs'
Test-Eq 'Vue d''ensemble : réglages de l''optimisation'    ((Get-SrcFunctionText 'Get-OvPerfTarget') -match "Get-RecTarget @\('V'\) \|") $true
Test-Eq 'Mode Simple : onglets permis'                     ((Test-PageAllowed 'Info' 'Simple'), (Test-PageAllowed 'Log' 'Simple'), (Test-PageAllowed 'Perf' 'Simple'), (Test-PageAllowed 'Perf' 'Expert') -join ',') 'True,True,False,True'
Test-Eq 'Mode Simple : page demandée ouverte sans changer de mode' ((Get-SrcFunctionText 'Show-PageCore') -notmatch 'Set-AppMode') $true
Test-Eq 'Mode Simple : choix enregistré'                   ($code -match '\$k\.SetValue\(''Mode'', \$OvUI\.Mode\)') $true
Import-SrcFunction Test-AppModeChosen
Test-Eq 'Mode : question au 1er démarrage'               ((Test-AppModeChosen ''), (Test-AppModeChosen 'Simple'), (Test-AppModeChosen 'Expert'), (Test-AppModeChosen 'autre') -join ',') 'False,True,True,False'
Test-Eq 'Mode : question avec la façon d''en changer'     ($code -match '(?s)function Request-AppModeChoice.*?Pour changer plus tard : sélecteur « Simple \| Expert ».*?if \("\$r" -in ''Simple'', ''Expert''\) \{ Set-AppMode "\$r" \}') $true
Test-Eq 'Mode : question posée fenêtre affichée'          ($code -match '(?s)if \(\$OvUI\.AskMode\) \{ Invoke-TickStep ''mode d''''affichage \(question\)'' \{ Watch-AppModeChoice \} \}') $true
Test-Eq '2.0 : vue d''ensemble en tête de l''Accueil dans les deux modes' ($code -match '\$OvUI\.Root\.Visibility = ''Visible''' -and $code -match '\$Ui\.ActGrid\.Visibility = ''Visible''; \$Ui\.InfoGrid\.Visibility = \$\(if \(\$simple\) \{ ''Collapsed'' \}') $true
Test-Eq '2.0 : vue d''ensemble rafraîchie quand elle est affichée' ($code -match 'if \(-not \$OvUI\.Root -or \$OvUI\.Root\.Visibility -ne ''Visible''\) \{ return \}') $true
# Températures : plus de zone thermique ACPI ; Intel par PawnIO (module IntelMSR, empreinte), charge par cœur
$mon = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'src\79-moniteur.ps1')
Test-Eq 'Températures : plus de zone thermique ACPI'      ($mon -match 'ThermalZoneInformation|MSAcpi_ThermalZone|Zone thermique ACPI \(carte') $false
Test-Eq 'Températures : Intel par PawnIO (IntelMSR)'      ($mon -match "Get-PawnModule 'IntelMSR\.bin' '30A5A302283DE1E080DFEE99E686ECA91D7E53E911095CB91A320FB961F1CE12'") $true
Test-Eq 'Températures : charge par cœur affichée'          ($mon -match '(?s)foreach \(\$hh in ''Actuel'', ''Min'', ''Max'', ''Charge''\).*?Load = \$v\[3\]') $true
$cpuCs = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'native\CpuTemp.cs')
Test-Eq 'Températures : MSR Intel lus cœur par cœur'       ($cpuCs -match '(?s)CpuCores\.Pin\(c\).*?ReadMsr\(0x19C\)') $true
# 1.21.50 : rapport d'erreur anonymisé, envoyé par l'utilisateur (ticket GitHub prérempli) ; onglets simplifiés
Import-SrcFunction 'Protect-ReportText'
$rp = Protect-ReportText 'C:\Users\jdupont\AppData\x.log ; poste PC-COMPTA ; jdupont@exemple.fr ; jdupont2' @('jdupont', 'PC-COMPTA') @('C:\Users\jdupont')
Test-Eq 'Rapport : profil, utilisateur, poste et e-mail masqués' $rp '%USERPROFILE%\AppData\x.log ; poste <masqué> ; <adresse e-mail> ; jdupont2'
Test-Eq 'Rapport : envoi par le relais, sans compte'           ($code -match '(?s)Invoke-RestMethod -Uri \$Sync\.ReportRelay -Method Post.*?app = ''Oliv_Maintenance''' -and $code -notmatch 'issues/new\?title=') $true
Test-Eq 'Rapport : adresse du relais renseignée (https, /rapport)' ($code -match "\$ReportRelay = 'https://[a-z0-9.-]+\.workers\.dev/rapport'") $true
Test-Eq 'Rapport : bouton Signaler sur le bandeau d''erreur'     ((Get-SrcFunctionText 'Show-ErrorBanner') -match "Add-NoticeButton \`$nr 'Signaler' \{ Show-ErrorReport") $true
Test-Eq 'Rapport : aucun jeton GitHub dans l''application'       ($code -match 'Authorization.{0,20}(token|Bearer)') $false
Test-Eq 'Onglets : Outils réparti, Journal en icône'             ($code -match "\`$PageNames = 'Info', 'Maint', 'Perf', 'Secu', 'Perso', 'Hw', 'Apps', 'Svc', 'Net', 'Log'" -and $code -match 'x:Name="LogIconBtn"' -and $code -notmatch 'x:Name="NavTools"') $true
Import-SrcFunction 'Test-PageAllowed'; Import-SrcFunction 'Test-NavShown'
$OvSimplePages = @('Info', 'Log', 'Settings'); $NoTabPages = @('Log'); $HiddenTabs = [Collections.Generic.HashSet[string]]::new(); [void]$HiddenTabs.Add('Apps')
Test-Eq 'Onglets : mode, onglets masqués et Journal respectés'   ('{0}|{1}|{2}|{3}|{4}' -f (Test-NavShown 'Perf' 'Expert'), (Test-NavShown 'Apps' 'Expert'), (Test-NavShown 'Log' 'Expert'), (Test-NavShown 'Perf' 'Simple'), (Test-NavShown 'Info' 'Simple')) 'True|False|False|False|True'
Test-Eq 'Onglets : choix enregistrés des cartes déplacées repris' ($code -match "@\{ Old = 'Tools\|Comptes locaux'; New = 'Secu\|Comptes locaux' \}") $true
# 1.21.53 : processeur (puces nommées, charge et courbe de charge par cœur) ; Paramètres en 4 rubriques
$mon2 = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'src\79-moniteur.ps1')
Test-Eq 'Processeur : plus de « Cœurs 1 à 1 »'              ($mon2 -match "'Cœurs \{0\} à \{1\}'" -or $mon2 -notmatch "'Puce de cœurs \{0\} \(CCD\)'") $false
Test-Eq 'Processeur : charge des cœurs transmise et tracée'  ($mon2 -match 'T = \$x\.T; L = \$x\.L; Sub = \$true' -and $mon2 -match '\$x\.HL = \[bool\]\(\$x\.Sub -and \$null -ne \$x\.L\)') $true
$par = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'src\81-parametres.ps1')
Test-Eq 'Paramètres : 3 rubriques, Général regroupé'       ('{0}|{1}' -f ([regex]::Matches(([regex]::Match($par, '(?s)\$SettingsSections = \[ordered\]@\{.*?\n\}').Value), '(?m)^\s+\w+\s+= @\{ T = ')).Count, ($par -match "General = @\{ T = 'Général'.*Merge = \`$true")) '3|True'
Test-Eq 'Paramètres : carte À propos retirée'               ($par -match "New-Card 'À propos'") $false
# 1.21.54 : nouveautés d'une mise à jour (manifeste winget) et retour à la version précédente
Import-SrcFunction Get-WingetManifestUrl, Test-WingetRepoId, ConvertFrom-ManifestNote, Test-SoftRollback
Test-Eq 'Nouveautés : adresse du manifeste'          (Get-WingetManifestUrl 'Microsoft.DotNet.SDK.8' '8.0.404' 'Microsoft.DotNet.SDK.8.yaml') 'https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/m/Microsoft/DotNet/SDK/8/8.0.404/Microsoft.DotNet.SDK.8.yaml'
Test-Eq 'Nouveautés : identifiant douteux refusé'    ('{0}|{1}' -f (Get-WingetManifestUrl '../x' '1' 'a'), (Get-WingetManifestUrl 'A.B' '' 'a')) '|'
Test-Eq 'Nouveautés : Store et MSIX exclus'          ('{0}|{1}|{2}' -f (Test-WingetRepoId '9NBLGGH4NNS1'), (Test-WingetRepoId 'MSIX\Microsoft.X_1.0'), (Test-WingetRepoId 'Mozilla.Firefox')) 'False|False|True'
$mn = ConvertFrom-ManifestNote "PackageVersion: 2.0`nReleaseNotes: |-`n  - Correction A`n`n    détail`n  - Ajout B`nReleaseNotesUrl: https://exemple.org/notes`nManifestType: defaultLocale"
Test-Eq 'Nouveautés : bloc de notes lu'              ('{0}|{1}' -f ($mn.Notes -replace "`n", '/'), $mn.Url) '- Correction A//  détail/- Ajout B|https://exemple.org/notes'
$mn = ConvertFrom-ManifestNote "ReleaseNotes: 'Une ligne'`nReleaseNotesUrl: javascript:alert(1)"
Test-Eq 'Nouveautés : ligne simple, lien non web écarté' ('{0}|{1}' -f $mn.Notes, $mn.Url) 'Une ligne|'
Test-Eq 'Retour arrière : mise à jour réussie'       (Test-SoftRollback @{ Ok = $true; Id = 'Mozilla.Firefox'; From = '127.0'; To = '128.0' }) $true
Test-Eq 'Retour arrière : échec, Store, version inconnue' ('{0}|{1}|{2}' -f (Test-SoftRollback @{ Ok = $false; Id = 'A.B'; From = '1'; To = '2' }), (Test-SoftRollback @{ Ok = $true; Id = '9NBLGGH4NNS1'; From = '1'; To = '2' }), (Test-SoftRollback @{ Ok = $true; Id = 'A.B'; From = 'Unknown'; To = '2' })) 'False|False|False'
$wk = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'src\20c-taches-worker.ps1')
Test-Eq 'Retour arrière : winget install --version'  ($wk -match "if \(\`$x\.Ver\) \{ \`$args2 = @\('install', '-e', '--id', \`$x\.Id, '--version', \`$x\.Ver" -and $wk -match '-1978335189 -and -not \$x\.Ver') $true
# 2.0 : versions bêta (x.y.z-beta.n) avant la version finale
Import-SrcFunction Get-UpdVersion, Test-UpdNewer
Test-Eq 'Bêta : numéro sans suffixe'                 "$(Get-UpdVersion 'v2.0.0-beta.3')" '2.0.0'
Test-Eq 'Bêta : version finale proposée à une bêta'   ('{0}|{1}|{2}|{3}' -f (Test-UpdNewer 'v2.0.0' '2.0.0-beta.3'), (Test-UpdNewer 'v2.0.0' '2.0.0'), (Test-UpdNewer 'v1.21.54' '2.0.0-beta.1'), (Test-UpdNewer 'v2.0.1' '2.0.0')) 'True|False|False|True'
Test-Eq 'Bêta : 1.21.54 mise à jour vers 2.0.0'       (Test-UpdNewer 'v2.0.0' '1.21.54') $true
# 2.0.5 : décision de la mise à jour obligatoire (pure)
Import-SrcFunction Get-UpdAction
Test-Eq 'Get-UpdAction : pas de nouvelle version'            (Get-UpdAction $false $false $false $false $false $false) 'none'
Test-Eq 'Get-UpdAction : échec récent'                       (Get-UpdAction $true $true $false $false $false $false) 'none'
Test-Eq 'Get-UpdAction : à télécharger, même pendant une tâche' (Get-UpdAction $true $false $false $false $true $false) 'download'
Test-Eq 'Get-UpdAction : téléchargement en cours'            (Get-UpdAction $true $false $false $true $false $false) 'wait'
Test-Eq 'Get-UpdAction : tâche en cours'                     (Get-UpdAction $true $false $true $false $true $false) 'wait'
Test-Eq 'Get-UpdAction : boîte ouverte'                      (Get-UpdAction $true $false $true $false $false $true) 'wait'
Test-Eq 'Get-UpdAction : installation immédiate (2.0.6)'     (Get-UpdAction $true $false $true $false $false $false) 'install'
Test-Eq 'Maj forcée : plus d''attente d''inactivité (2.0.6)'   ($updSrc -notmatch 'LastInput' -and (Get-SrcFunctionText 'Get-UpdDecision') -notmatch 'Test-UpdShown') $true
# 2.0.6 : logiciel en cours dans le pied de page pendant la mise à jour des logiciels
Import-SrcFunction Get-SoftShortName, Get-SoftRunDetail, Get-Plural
$srRun = @{ Cur = 'Mozilla.Firefox'; Index = 2; Count = 5; Items = @{ 'Mozilla.Firefox' = @{ Name = 'Mozilla Firefox (x64 fr)'; Phase = 'téléchargement' } } }
Test-Eq 'Get-SoftRunDetail : nom, rang et étape'      (Get-SoftRunDetail $srRun) ' : Mozilla Firefox (2/5), téléchargement'
$srRun.Items['Mozilla.Firefox'].Phase = ''
Test-Eq 'Get-SoftRunDetail : sans étape'              (Get-SoftRunDetail $srRun) ' : Mozilla Firefox (2/5)'
$srRun.Cur = ''
Test-Eq 'Get-SoftRunDetail : aucun logiciel en cours' (Get-SoftRunDetail $srRun) ''
Test-Eq 'Get-SoftRunDetail : sans tâche'              (Get-SoftRunDetail $null) ''
# Microsoft Store : applications en parallèle, Cur vide
$srSt = @{ Cur = ''; Index = 3; Count = 6; Items = @{
    'w' = @{ Name = 'Mozilla Firefox'; State = 'ok'; Phase = '' }
    'a' = @{ Name = 'Photos'; State = 'run'; Phase = 'vérification' }
    'b' = @{ Name = 'Calculatrice'; State = 'run'; Phase = 'vérification' } } }
Test-Eq 'Get-SoftRunDetail : Store, vérification'      (Get-SoftRunDetail $srSt) ' : Microsoft Store, vérification de 2 applications'
$srSt.Items['b'].Phase = 'téléchargement'
Test-Eq 'Get-SoftRunDetail : Store, une application'   (Get-SoftRunDetail $srSt) ' : Calculatrice (Microsoft Store), téléchargement'
$srSt.Items['a'].Phase = 'installation'
Test-Eq 'Get-SoftRunDetail : Store, deux applications' (Get-SoftRunDetail $srSt) ' : Calculatrice et Photos (Microsoft Store)'
$srSt.Items['c'] = @{ Name = 'Xbox'; State = 'run'; Phase = 'mise à jour trouvée' }; $srSt.Items['d'] = @{ Name = 'Météo'; State = 'run'; Phase = 'installation' }
Test-Eq 'Get-SoftRunDetail : Store, plusieurs'         (Get-SoftRunDetail $srSt) ' : Calculatrice, Météo et 2 autres (Microsoft Store)'
$srSt.Items['a'].State = 'ok'; $srSt.Items['b'].State = 'ok'; $srSt.Items['c'].State = 'fail'; $srSt.Items['d'].State = 'ok'
Test-Eq 'Get-SoftRunDetail : Store terminé'            (Get-SoftRunDetail $srSt) ''
Test-Eq 'Get-SoftRunDetail : pied de page'            ((Get-SrcFunctionText 'Update-RunProgress') -match 'Get-SoftRunDetail \$Sync\.SoftRun') $true
# 2.0.5 : version en échec retentée seulement après un délai (pas de boucle fermeture / relance), relance cachée
Import-SrcFunction Test-UpdFailRecent, Get-UpdRelaunchMode, Get-UpdFailDelay, Get-UpdFailCount
$ufNow = [datetime]'2026-12-22 12:00'
Test-Eq 'Test-UpdFailRecent : aucun échec'             (Test-UpdFailRecent '2.0.6' $null $ufNow) $false
Test-Eq 'Test-UpdFailRecent : même version il y a 1 h' (Test-UpdFailRecent '2.0.6' ([pscustomobject]@{ Version = '2.0.6'; Date = '2026-12-22T11:00:00' }) $ufNow) $true
Test-Eq 'Test-UpdFailRecent : même version il y a 7 h' (Test-UpdFailRecent '2.0.6' ([pscustomobject]@{ Version = '2.0.6'; Date = '2026-12-22T05:00:00' }) $ufNow) $false
Test-Eq 'Test-UpdFailRecent : autre version'           (Test-UpdFailRecent '2.0.6' ([pscustomobject]@{ Version = '2.0.5'; Date = '2026-12-22T11:00:00' }) $ufNow) $false
Test-Eq 'Test-UpdFailRecent : date illisible'          (Test-UpdFailRecent '2.0.6' ([pscustomobject]@{ Version = '2.0.6'; Date = 'abc' }) $ufNow) $false
Test-Eq 'Test-UpdFailRecent : relu du fichier (JSON)'  (Test-UpdFailRecent '2.0.6' ('{"Version":"2.0.6","Date":"2026-12-22T10:30:00"}' | ConvertFrom-Json) $ufNow) $true
# échecs répétés de la même version : délai croissant (1er 6 h, 2e 24 h, 3e et plus 72 h), Essais absent = 1
$ufAt = { param($n, $h) $o = [pscustomobject]@{ Version = '2.0.6'; Date = $ufNow.AddHours(-$h).ToString('s') }; if ($null -ne $n) { $o | Add-Member -NotePropertyName Essais -NotePropertyValue $n }; Test-UpdFailRecent '2.0.6' $o $ufNow }
Test-Eq 'Test-UpdFailRecent : 1 essai, 5 h / 7 h'       ('{0}|{1}' -f (& $ufAt 1 5), (& $ufAt 1 7)) 'True|False'
Test-Eq 'Test-UpdFailRecent : 2 essais, 23 h / 25 h'    ('{0}|{1}' -f (& $ufAt 2 23), (& $ufAt 2 25)) 'True|False'
Test-Eq 'Test-UpdFailRecent : 3 essais, 71 h / 73 h'    ('{0}|{1}' -f (& $ufAt 3 71), (& $ufAt 3 73)) 'True|False'
Test-Eq 'Test-UpdFailRecent : 5 essais, plafond 72 h'   ('{0}|{1}' -f (& $ufAt 5 71), (& $ufAt 5 73)) 'True|False'
Test-Eq 'Test-UpdFailRecent : essais absents = 6 h'     ('{0}|{1}' -f (& $ufAt $null 5), (& $ufAt $null 7)) 'True|False'
Test-Eq 'Test-UpdFailRecent : relu du JSON, 2 essais'   (Test-UpdFailRecent '2.0.6' ('{"Version":"2.0.6","Date":"2026-12-22T00:00:00","Essais":2}' | ConvertFrom-Json) $ufNow) $true
Test-Eq 'Get-UpdFailDelay : 6, 24, 72, 72 h'            ('{0}|{1}|{2}|{3}|{4}' -f (Get-UpdFailDelay 0), (Get-UpdFailDelay 1), (Get-UpdFailDelay 2), (Get-UpdFailDelay 3), (Get-UpdFailDelay 9)) '6|6|24|72|72'
Test-Eq 'Get-UpdFailCount : même version, autre, aucun' ('{0}|{1}|{2}|{3}' -f (Get-UpdFailCount ([pscustomobject]@{ Version = '2.0.6'; Essais = 2 }) '2.0.6'), (Get-UpdFailCount ([pscustomobject]@{ Version = '2.0.6'; Essais = 2 }) '2.0.7'), (Get-UpdFailCount ([pscustomobject]@{ Version = '2.0.6' }) '2.0.6'), (Get-UpdFailCount $null '2.0.6')) '2|0|1|0'
# statistiques d'utilisation (2.0.5) : adresse /stat dérivée du relais des rapports, JSON de deux champs exactement
Import-SrcFunction Get-StatUrl, Get-StatBody
Test-Eq 'Get-StatUrl : /stat à partir du relais'       (Get-StatUrl 'https://oliv-rapports.exemple.workers.dev/rapport') 'https://oliv-rapports.exemple.workers.dev/stat'
Test-Eq 'Get-StatUrl : sans relais'                    (Get-StatUrl '') ''
Test-Eq 'Get-StatUrl : relais illisible'               (Get-StatUrl 'pas une adresse') ''
Test-Eq 'Get-StatUrl : http refusé'                    (Get-StatUrl 'http://exemple.workers.dev/rapport') ''
Test-Eq 'Get-StatBody : JSON exact, deux champs'       (Get-StatBody '2.0.5') '{"app":"Oliv_Maintenance","version":"2.0.5"}'
Test-Eq 'Get-StatBody : caractères spéciaux échappés'  ((Get-StatBody '2.0"\x') | ConvertFrom-Json).version '2.0"\x'
Test-Eq 'Maj : statistiques par le minuteur 6 h'       ([regex]::Matches($updSrc, '(?s)\$UpdUI\.Recheck\.Add_Tick\(\{.{0,80}Start-StatPing').Count) 1
# revue finale : envoi du démarrage 60 s après (hors des collectes de l'ouverture), un seul nouvel essai 10 min après un échec
Test-Eq 'Maj : statistiques 60 s après le démarrage'    ($updSrc -match 'FromSeconds\(60\)' -and $updSrc -notmatch 'BeginInvoke\(\[Action\]\{ try \{ Start-StatPing') $true
Test-Eq 'Maj : statistiques, nouvel essai 10 min'       ($updSrc -match 'FromMinutes\(10\)' -and $updSrc -match 'Start-StatPing \$true') $true
Import-SrcFunction Test-StatRetry
Test-Eq 'Test-StatRetry : échec, nouvel essai unique'   ('{0}|{1}|{2}' -f (Test-StatRetry 'délai dépassé' $false), (Test-StatRetry 'délai dépassé' $true), (Test-StatRetry '' $false)) 'True|False|False'
# relance dans le même état : cachée dans la zone de notification ('hidden'), réduite dans la barre des tâches ('min'),
# affichée ('') ; avant (Test-UpdRelaunchHidden) : réduite relancée affichée et activée, au premier plan
Test-Eq 'Get-UpdRelaunchMode : cachée'                 ('{0}|{1}' -f (Get-UpdRelaunchMode $false 'Normal'), (Get-UpdRelaunchMode $false 'Minimized')) 'hidden|hidden'
Test-Eq 'Get-UpdRelaunchMode : affichée'               ('{0}|{1}' -f (Get-UpdRelaunchMode $true 'Normal'), (Get-UpdRelaunchMode $true 'Maximized')) '|'
Test-Eq 'Get-UpdRelaunchMode : réduite'                (Get-UpdRelaunchMode $true 'Minimized') 'min'
Import-SrcFunction Read-UpdRelaunchMode
$rmDir = Join-Path $env:TEMP ('olivm-tests-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($rmDir)
$UpdRelaunchFile = Join-Path $rmDir 'relance-etat'; $UpdResultFile = Join-Path $rmDir 'resultat.txt'
try {
    [IO.File]::WriteAllText($UpdResultFile, '2.0.6|ok')
    $rmRes = @(foreach ($m in 'min', 'hidden', '2.0.6') { [IO.File]::WriteAllText($UpdRelaunchFile, $m); "$(Read-UpdRelaunchMode)" })
    Test-Eq 'Read-UpdRelaunchMode : réduite, cachée, illisible' ($rmRes -join '|') 'min|hidden|'
    Test-Eq 'Read-UpdRelaunchMode : témoin supprimé'         ([IO.File]::Exists($UpdRelaunchFile)) $false
    [IO.File]::Delete($UpdResultFile); [IO.File]::WriteAllText($UpdRelaunchFile, 'min')
    Test-Eq 'Read-UpdRelaunchMode : remplacement non lancé'  "$(Read-UpdRelaunchMode)" ''
} finally { Remove-Item -LiteralPath $rmDir -Recurse -Force -ErrorAction SilentlyContinue }
$smw = Get-SrcFunctionText 'Start-MainWindow'
Test-Eq 'Maj obligatoire : relance réduite sans activation' ($smw -match "WindowState = 'Minimized'" -and $smw -match 'ShowActivated = \$false' -and $smw.IndexOf('ShowActivated') -lt $smw.LastIndexOf('$Window.Show()')) $true
Test-Eq 'Fenêtres : position rendue sans afficher ni activer une fenêtre réduite' ((Get-SrcFunctionText 'Restore-WindowPlacement') -match "Minimized'\) \{ 7 \}") $true
if (Test-NativeType 'WinPlace' 'Position de fenêtre') {
    Test-Eq 'Fenêtres : WinPlace.Set avec état d''affichage' (@([_OlivM.WinPlace].GetMethods() | Where-Object { $_.Name -eq 'Set' -and $_.GetParameters().Count -eq 6 }).Count) 1
}
# 2.0.5 : câblage de la mise à jour obligatoire (aucun moyen de reporter, aucune boîte bloquante)
$uw = [IO.File]::ReadAllText((Join-Path $root 'src\94-mise-a-jour.ps1'), $utf8)
$ux = [IO.File]::ReadAllText((Join-Path $root 'src\30-interface-xaml.ps1'), $utf8)
Test-Eq 'Maj obligatoire : plus de bandeau ni de bouton'      ($ux -match 'x:Name="Upd(Bar|Go|Later|Notes|Text|Sub)"' -or $uw -match 'Ui\.Upd(Bar|Go|Later|Notes|Text|Sub)\b|Show-UpdBar|Show-UpdNote|Dismissed') $false
Test-Eq 'Maj obligatoire : sans confirmation'                 ($uw -match 'Confirm-Action') $false
Test-Eq 'Maj obligatoire : téléchargement non interrompable'  ((Get-SrcFunctionText 'Update-UpdDlActivity') -match '\$null\s*\}?\s*$' -and $uw -notmatch 'UpdDlCancel|Cancelled') $true
Test-Eq 'Maj obligatoire : aucune boîte au lancement'         ((Get-SrcFunctionText 'Start-UpdInstall') + (Get-SrcFunctionText 'Test-UpdResult') -match 'Show-Info') $false
Test-Eq 'Maj obligatoire : décision unique'                   ((Get-SrcFunctionText 'Get-UpdDecision') -match 'Get-UpdAction' -and (Get-SrcFunctionText 'Get-UpdDecision') -match 'Test-UpdFailRecent') $true
Test-Eq 'Maj obligatoire : échec mémorisé'                    ((Get-SrcFunctionText 'Test-UpdResult') -match 'Write-FileAtomic \$UpdFailFile') $true
Test-Eq 'Maj obligatoire : relance cachée au démarrage'       ((Get-SrcFunctionText 'Start-MainWindow') -match 'Read-UpdRelaunchMode') $true
Test-Eq 'Maj obligatoire : lancement par le .cmd conservé'    ($uw -match 'if \(-not \$p\.Old\) \{') $true
# 2.0.5 (revue) : seules les opérations lancées par l'utilisateur font attendre ; suivis passifs et recherches relancées
# à l'ouverture, non (BitLocker en pause restait affiché indéfiniment et bloquait la mise à jour)
Import-SrcFunction Test-UpdActBusy, Get-UpdFailState
Test-Eq 'Test-UpdActBusy : aucune activité'              (Test-UpdActBusy @()) $false
Test-Eq 'Test-UpdActBusy : suivis passifs et recherches' (Test-UpdActBusy @('UpdDl', 'BitLocker', 'WuSearch', 'OemSearch')) $false
Test-Eq 'Test-UpdActBusy : opérations de l''utilisateur'  ('{0}|{1}|{2}|{3}' -f (Test-UpdActBusy @('BitLocker', 'Dns')), (Test-UpdActBusy @('RdpFw')), (Test-UpdActBusy @('AvScan')), (Test-UpdActBusy @('Queue'))) 'True|True|True|True'
Test-Eq 'Test-UpdActBusy : activité inconnue = attente'  (Test-UpdActBusy @('Nouvelle')) $true
# toute activité du pied de page classée : une nouvelle clé de Set-BgActivity doit être ajoutée ici (attente ou non)
$actKeys = @([regex]::Matches($code, "Set-BgActivity '(\w+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
Test-Eq 'Test-UpdActBusy : activités du pied de page classées' ($actKeys -join ',') 'AvScan,BitLocker,Dns,NvTweak,OemSearch,OffLang,Queue,UpdDl,W11,WinLang,WuSearch'
# remplacement jamais lancé (script bloqué par l'antivirus) : échec mémorisé avant la fermeture, signalé au lancement suivant
Test-Eq 'Get-UpdFailState : remplacement jamais lancé'  (Get-UpdFailState '2.0.6' $true '2.0.5') 'blocked'
Test-Eq 'Get-UpdFailState : échec déjà signalé'         (Get-UpdFailState '2.0.6' $false '2.0.5') 'keep'
Test-Eq 'Get-UpdFailState : version installée'          ('{0}|{1}|{2}' -f (Get-UpdFailState '2.0.6' $true '2.0.6'), (Get-UpdFailState '2.0.5' $false '2.0.6'), (Get-UpdFailState '2.0.5' $true '2.0.6-beta.1')) 'stale|stale|stale'
# revue finale : bêta vers la version finale du même numéro (Test-UpdNewer) : échec gardé (avant : effacé comme « installé »)
Test-Eq 'Get-UpdFailState : bêta vers la finale'         ('{0}|{1}' -f (Get-UpdFailState '2.0.6' $true '2.0.6-beta.1'), (Get-UpdFailState '2.0.6' $false '2.0.6-beta.2')) 'blocked|keep'
Test-Eq 'Get-UpdFailState : version illisible'          (Get-UpdFailState 'abc' $true '2.0.5') 'stale'
$uci = Get-SrcFunctionText 'Complete-UpdInstall'
Test-Eq 'Maj obligatoire : échec mémorisé avant la fermeture' ($uci.IndexOf('Write-FileAtomic $UpdFailFile') -gt 0 -and $uci.IndexOf('Write-FileAtomic $UpdFailFile') -lt $uci.IndexOf('$Window.Close()')) $true
Test-Eq 'Maj obligatoire : décision revue avant la fermeture' ($uci -match "\(Get-UpdDecision\)\.Action -ne 'install'" -and (Get-SrcFunctionText 'Invoke-UpdAuto') -match 'Get-UpdDecision') $true
Test-Eq 'Maj obligatoire : relance cachée par le remplacement seul' ((Get-SrcFunctionText 'Read-UpdRelaunchMode') -match 'Exists\(\$UpdResultFile\)') $true
Test-Eq 'Maj obligatoire : attente par Test-UpdActBusy'     ((Get-SrcFunctionText 'Test-UpdBusy') -match 'Test-UpdActBusy' -and (Get-SrcFunctionText 'Test-UpdResult') -match 'Get-UpdFailState') $true
# revue finale : tâches de fond hors du pied de page (pilote PawnIO lancé seul, langue de Windows, suppression de doublons,
# commande du terminal...) : la mise à jour les attend aussi ; lectures, recherches, mise à jour et statistiques, non
Import-SrcFunction Get-UpdJobClass, Test-UpdJobBusy
Test-Eq 'Test-UpdJobBusy : aucune tâche'                 (Test-UpdJobBusy @()) $false
Test-Eq 'Test-UpdJobBusy : lectures, mise à jour, statistiques' (Test-UpdJobBusy @('Watchdog', 'Upd', 'UpdDl', 'Stat', 'Info', 'Wu', 'Soft', 'BlPoll', 'Temp')) $false
Test-Eq 'Test-UpdJobBusy : opérations sur le poste'      ('{0}|{1}|{2}|{3}|{4}|{5}' -f (Test-UpdJobBusy @('Info', 'PawnSetup')), (Test-UpdJobBusy @('WinLang')), (Test-UpdJobBusy @('DupDel')), (Test-UpdJobBusy @('Shell')), (Test-UpdJobBusy @('Rapport')), (Test-UpdJobBusy @('TreeDel'))) 'True|True|True|True|True|True'
Test-Eq 'Test-UpdJobBusy : tâche inconnue = attente'     ('{0}|{1}' -f (Test-UpdJobBusy @('Nouvelle')), (Get-UpdJobClass 'Nouvelle')) 'True|unknown'
# toute clé de tâche de fond classée : une nouvelle clé de Start-BgJob / Start-OemJob / $BgJobs['...'] doit être ajoutée
# à Get-UpdJobClass (attente ou non) ; clé variable : seulement Start-OemJob (clés relevées ci-dessus)
$jobKeys = @(@([regex]::Matches($code, "Start-(?:BgJob|OemJob) '(\w+)'")) + @([regex]::Matches($code, "\`$BgJobs\['(\w+)'\]\s*=")) | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
Test-Eq 'Test-UpdJobBusy : tâches de fond relevées'      ($jobKeys.Count -ge 60) $true
Test-Eq 'Test-UpdJobBusy : toutes les tâches de fond classées' (@($jobKeys | Where-Object { (Get-UpdJobClass $_) -eq 'unknown' }) -join ',') ''
Test-Eq 'Test-UpdJobBusy : seule clé variable, Start-OemJob' ([regex]::Matches($code, 'Start-BgJob \$').Count) 1
Test-Eq 'Maj obligatoire : attente par Test-UpdJobBusy'  ((Get-SrcFunctionText 'Test-UpdBusy') -match 'Test-UpdJobBusy @\(\$BgJobs\.Keys\)') $true
# revue finale : même texte « disponible » dans les Paramètres et après la recherche ; l'attente y est dite
Import-SrcFunction Get-UpdAvailText
Test-Eq 'Get-UpdAvailText : installation automatique'    (Get-UpdAvailText '2.0.6' $null $ufNow) 'Version 2.0.6 disponible : téléchargement et installation immédiats, puis redémarrage de l''application.'
Test-Eq 'Get-UpdAvailText : échec récent'                (Get-UpdAvailText '2.0.6' ([pscustomobject]@{ Version = '2.0.6'; Date = '2026-12-22T11:00:00' }) $ufNow) 'Version 2.0.6 disponible : installation non aboutie, nouvel essai automatique plus tard.'
Test-Eq 'Get-UpdAvailText : Paramètres et recherche'     ((Get-SrcFunctionText 'New-SettingsPage') -match 'Get-UpdAvailText' -and $updSrc -match "\`$BgJobDone\['Upd'\][\s\S]*Get-UpdAvailText" -and ([regex]::Matches($code, "'Version \{0\} disponible")).Count -eq 2) $true
# revue finale : incidents de la fermeture pour mise à jour notés au fichier journal
Test-Eq 'Maj : script de remplacement non lancé noté'    ((Get-SrcFunctionText 'Exit-App') -match 'Start-UpdHelper[^\r\n]*catch \{ Write-FileLog') $true
Test-Eq 'Maj : fermeture en erreur = fermeture annulée'  ((Get-SrcFunctionText 'Complete-UpdInstall') -match 'try \{ \$Window\.Close\(\) \} catch \{ Write-FileLog') $true
Test-Eq 'Maj obligatoire : essais comptés à chaque tentative' ($uci -match 'Essais = \(Get-UpdFailCount \$prevFail \$want\) \+ 1' -and (Get-SrcFunctionText 'Test-UpdResult') -match 'Get-UpdFailDelay' -and (Get-SrcFunctionText 'Test-UpdResult') -match 'Essais = ') $true
$e00 = Get-Content -Raw -Encoding UTF8 (Join-Path $root 'src\00-entree.ps1')
$AppVersion = '2.0.0-beta.2'; . ([scriptblock]::Create(([regex]::Match($e00, '(?m)^\$AppVersionLabel = .*$').Value)))
Test-Eq 'Bêta : libellé affiché'                     $AppVersionLabel '2.0.0 bêta 2'
# manette Xbox lue une seule fois : son double winmm (« Pilote de joystick PC Microsoft ») écarté
if (Test-Prereq ([bool]('_OlivM.Pads' -as [type])) 'Manettes : code natif non compilé') {
    $ids = [Collections.Generic.List[string]]::new(); $ids.Add('045E:02FF')
    Test-Eq 'Manettes : double XInput écarté, autres gardées' ('{0}|{1}|{2}|{3}' -f [_OlivM.Pads]::IsXInputJoy(0x045E, 0x02FF, 'Pilote de joystick PC Microsoft', $ids, $true), [_OlivM.Pads]::IsXInputJoy(0x046D, 0xC216, 'Pilote de joystick PC Microsoft', $ids, $true), [_OlivM.Pads]::IsXInputJoy(0x045E, 0x0B12, 'Pilote de joystick PC Microsoft', [Collections.Generic.List[string]]::new(), $true), [_OlivM.Pads]::IsXInputJoy(0x054C, 0x09CC, 'Wireless Controller', $ids, $true)) 'True|False|True|False'
}
if (Test-Prereq ([bool]('_OlivM.CpuCores' -as [type])) 'Charge par cœur : code natif non compilé') {
    $cn = @([_OlivM.CpuCores]::Names()); $ld = @([_OlivM.CpuCores]::Loads())
    Test-Eq 'Cœurs : un nom et une charge par cœur'        ('{0}|{1}|{2}' -f ($cn.Count -ge 1), ($cn.Count -eq $ld.Count), (@($ld | Where-Object { $_ -lt 0 -or $_ -gt 100 }).Count)) 'True|True|0'
}
# worker exécuté sur des éléments factices : états, octets libérés, pourcentage final et poids selon la taille
$wkClean = Get-WorkerFunctionText 'Invoke-Task_Clean'
Test-Eq 'Nettoyage : fonction du worker trouvée'          ($wkClean.Length -gt 500) $true
$ckSync = @{ Params = @{ Clean = @('A', 'B', 'C') }; CleanSizes = @{ A = [double]900; B = [double]100; C = [double]0 }; Aborted = $false; TaskPct = -1 }
$ckRes = & {
    $Sync = $ckSync; $script:ClearLeft = 0
    $CleanItems = @(
        [pscustomobject]@{ Id = 'A'; Group = 'G'; Label = 'Élément A'; Clean = $null; Pre = $null; Post = $null }
        [pscustomobject]@{ Id = 'B'; Group = 'G'; Label = 'Élément B'; Clean = $null; Pre = $null; Post = $null }
        [pscustomobject]@{ Id = 'C'; Group = 'G'; Label = 'Élément C'; Clean = { throw 'refusé' }; Pre = $null; Post = $null })
    function Write-TaskLog { }
    function Write-Ignored { }
    function Format-Size([double]$Bytes) { "$Bytes" }
    function Get-FreeSpace { [double]0 }
    function Resolve-CleanTarget($Item) { if ($Item.Id -eq 'A') { @{ Kind = 'D'; Path = 'a1' }, @{ Kind = 'D'; Path = 'a2' } } else { @{ Kind = 'D'; Path = 'b1' } } }
    function Clear-Folder([string]$Path) { if ($Path -eq 'b1') { $script:ClearLeft += 2 }; [double]400 }
    Invoke-Expression $wkClean
    Invoke-Task_Clean | Out-Null
    $Sync.CleanRun
}
Test-Eq 'Nettoyage : ordre de la sélection'               (@($ckRes.Order) -join ',') 'A,B,C'
Test-Eq 'Nettoyage : A vidé (2 dossiers)'                 ('{0}|{1}' -f $ckRes.Items.A.State, $ckRes.Items.A.Freed) 'ok|800'
Test-Eq 'Nettoyage : B avec fichiers conservés'           ('{0}|{1}' -f $ckRes.Items.B.State, $ckRes.Items.B.Left) 'warn|2'
Test-Eq 'Nettoyage : C en échec, message gardé'           ('{0}|{1}' -f $ckRes.Items.C.State, $ckRes.Items.C.Msg) 'fail|refusé'
Test-Eq 'Nettoyage : total libéré'                        ([double]$ckRes.Freed) ([double]1200)
Test-Eq 'Nettoyage : terminé à 100 %'                     ('{0}|{1}' -f $ckRes.Done, $ckRes.Pct) 'True|100'
Test-Eq 'Nettoyage : poids selon la taille (A > B > C)'   ($ckRes.Items.A.W -gt $ckRes.Items.B.W -and $ckRes.Items.B.W -gt $ckRes.Items.C.W -and [math]::Abs($ckRes.Items.A.W + $ckRes.Items.B.W + $ckRes.Items.C.W - 1) -lt 1e-9) $true
Test-Eq 'Nettoyage : barre globale sur l''avancement réel' ($code -match '\$Sync\.TaskRes\.Id -eq ''Clean''\) \{ \$pct = \[double\]\$cr\.Pct \}') $true
Test-Eq 'Nettoyage : bilan figé si la tâche est arrêtée'  ($code -match '(?s)\$cr -and -not \$cr\.Done\).*?elseif \(\$e\.State -eq ''wait''\) \{ \$e\.State = ''skip'' \}') $true
# I-12 (1.21.40) : Ctrl+1 à Ctrl+9 aux onglets (Ctrl+6 = Périphériques), Ctrl+0 au zoom, info-bulles sans raccourci inexistant
$zk = "$($main.Find({ param($x) $x -is [System.Management.Automation.Language.AssignmentStatementAst] -and "$($x.Left)" -eq '$ZoomKeys' }, $true).Right)"
Test-Eq 'I-12 : onglets, Ctrl+1 à Ctrl+9'              ($code -match [regex]::Escape("if (`$ctrl -and `$k -match '^(D|NumPad)([1-9])$') {")) $true
Test-Eq 'I-12 : Ctrl+6 hors des touches de zoom'       ($zk -match "'D6'") $false
Test-Eq 'I-12 : Ctrl+0 et pavé numérique au zoom'      (([regex]::Matches($zk, "'D0', 'NumPad0'").Count) -eq 3 -and ([regex]::Matches($zk, "'Subtract', 'OemMinus'").Count) -eq 3) $true
Test-Eq 'I-12 : info-bulles Ctrl+1 à Ctrl+9'           ((Get-SrcFunctionText 'Set-TabFormat') -match '\$ix -ge 1 -and \$ix -le 9\)') $true
Test-Eq 'I-12 : Périphériques en 6e onglet'            ([array]::IndexOf([string[]](Get-SrcValue 'PageNames'), 'Hw')) 5
# I-05 : cartes de l'onglet Réseau personnalisables
Test-Eq 'I-05 : onglet Réseau dans les cartes'         ((Get-SrcValue 'CardPages').Contains('Net')) $true
# H-02 : filtre des applications (Configuration) sans motif générique
Test-Eq 'H-02 : filtre sans -like'                     ($code -match '-like "\*\$t\*"') $false
# H-03 : déploiement proposé seulement par l'exe de C:\Oliv_Deploiement, dossier mis en conformité
$cfgDep = Get-SrcFunctionText 'Test-CfgDeploy'
Test-Eq 'H-03 : lancé par l''exe du déploiement'       ($cfgDep -match '"\$env:_OLIVM_EXE" -ieq \(Join-Path \$CfgDeployDir') $true
Test-Eq 'H-03 : droits du dossier contrôlés'           ($cfgDep -match '\[_OlivM\.AppDir\]::Fix\(\$CfgDeployDir\)' -and $cfgDep -match 'Get-DirAclState \$CfgDeployDir') $true
# E-07 : liste d'avant rétablie seulement pour la recherche en ligne qui l'a posée
Test-Eq 'E-07 : WuPrev effacé à chaque lancement'      ((Get-SrcFunctionText 'Start-WuSearch') -match '\$Sync\.WuPrev = \$null') $true
# E-13 : compteur des mises à jour cohérent avec « Installer tout »
Test-Eq 'E-13 : versions inconnues hors du compte'     ((Get-SrcFunctionText 'Update-SoftView') -match '\$upd = @\(\$apps \| Where-Object \{ \$_\.To -and \$_\.Src -and -not \$_\.Unknown') $true

# D-09 : fusion sur place quand la composition change (suffixe des services par utilisateur), sans reconstruction
Import-SrcFunction 'Merge-ListData'
$mA = '{"Name":"a","State":"Stopped"}' | ConvertFrom-Json; $mB = [pscustomobject]@{ Name = 'CDPUserSvc_1'; State = 'Running' }
$mPanel = [pscustomobject]@{ Children = [Collections.ArrayList]::new() }
$mRowA = [pscustomobject]@{ DataContext = $mA }; $mRowB = [pscustomobject]@{ DataContext = $mB }
[void]$mPanel.Children.Add($mRowA); [void]$mPanel.Children.Add($mRowB)
$ml = @{ Data = @($mA, $mB); Rows = @{ a = @{ Row = $mRowA }; CDPUserSvc_1 = @{ Row = $mRowB } } }
$script:mRebuild = 0; $script:mNew = @()
$mC = [pscustomobject]@{ Name = 'CDPUserSvc_2'; State = 'Running' }
Merge-ListData $ml 'Name' @([pscustomobject]@{ Name = 'a'; State = 'Running' }, $mC) { $script:mRebuild++ } { param($k) $null = $k } { param($s) $script:mNew += $s.Name; $r = [pscustomobject]@{ DataContext = $s }; $ml.Rows[$s.Name] = @{ Row = $r }; $r } $mPanel
Test-Eq 'D-09 : suffixe changé, pas de reconstruction' $script:mRebuild 0
Test-Eq 'D-09 : seule la nouvelle ligne construite'   ($script:mNew -join ',') 'CDPUserSvc_2'
Test-Eq 'D-09 : ligne disparue retirée'                ('{0}|{1}' -f ($mPanel.Children.Count), $ml.Rows.ContainsKey('CDPUserSvc_1')) '2|False'
Test-Eq 'D-09 : ligne existante mise à jour sur place' ('{0}|{1}' -f $mA.State, [object]::ReferenceEquals($ml.Data[0], $mA)) 'Running|True'
Test-Eq 'D-09 : ordre à remettre signalé'              ('{0}|{1}' -f $ml.Changed, (@($ml.Data | ForEach-Object { $_.Name }) -join ',')) 'True|a,CDPUserSvc_2'
$ml.Pending = [Collections.Generic.Queue[object]]::new(); $ml.Pending.Enqueue($mA)
Merge-ListData $ml 'Name' @($mA) { $script:mRebuild++ } { param($k) $null = $k } { param($s) $s } $mPanel
Test-Eq 'D-09 : construction par tranches en cours, reconstruction' $script:mRebuild 1
$svcL = Get-SrcFunctionText 'Update-SvcList'; $svcC = Get-SrcFunctionText 'Add-SvcRowChunk'
Test-Eq 'D-09 : services par tranches de 40'           ($svcL -match 'Add-SvcRowChunk \$SvcUI\.Gen' -and $svcL -notmatch 'foreach \(\$s in \$d\) \{ \[void\]\$Ui\.SvcList' -and $svcC -match '\$n -lt 40' -and $svcC -match 'DispatcherPriority\]::Background' -and $svcC -match '\$Gen -ne \$SvcUI\.Gen') $true
$tskL = Get-SrcFunctionText 'Update-TskList'; $tskC = Get-SrcFunctionText 'Add-TskRowChunk'
Test-Eq 'Tâches planifiées par tranches de 40'         ($tskL -match 'Add-TskRowChunk \$TskUI\.Gen' -and $tskL -notmatch 'New-TskRow' -and $tskC -match '\$n -lt 40' -and $tskC -match 'DispatcherPriority\]::Background' -and $tskC -match '\$Gen -ne \$TskUI\.Gen' -and $tskC -match 'Test-TskVisible') $true
. ([scriptblock]::Create((Get-SrcFunctionText 'Format-TskDate')))
Test-Eq 'Tâches : date par défaut 1999 = jamais'      (Format-TskDate '1999-11-30T00:00:00') 'jamais'
$tskSrc = [IO.File]::ReadAllText((Join-Path $root 'src\79-taches.ps1'), $utf8)
Test-Eq 'Tâches : seuil de date à l''an 2000'          ([regex]::Matches($tskSrc, '\.Year -ge 2000').Count -eq 6 -and $tskSrc -notmatch 'Year -gt 1900') $true
$tskAct = [regex]::Match($tskSrc, "(?s)\`$TskActScript = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
Test-Eq 'Tâches : copie écrite avant la suppression'   ($tskAct.IndexOf('WriteAllText($a.Bak') -gt 0 -and $tskAct.IndexOf('WriteAllText($a.Bak') -lt $tskAct.IndexOf('.DeleteTask(')) $true
Test-Eq 'Tâches : restauration sans écraser'          ($tskAct -match 'RegisterTaskDefinition\(\$a\.Name, \$def, 2,') $true
Test-Eq 'Tâches Microsoft jamais supprimées'          ((Get-SrcFunctionText 'Invoke-TskAction') -match "if \(\`$T\.Ms\) \{ return \}" -and (Get-SrcFunctionText 'New-TskRow') -match "if \(\`$T\.Ms\) \{ 'Hidden' \}") $true
Test-Eq 'Tâches : copies gardées à la réinitialisation' ((Get-SrcFunctionText 'Test-ResetKeep') -match "Get-LogPath 'TachesSuppr'") $true
Test-Eq 'Tâches : colonne des boutons alignée'         ($tskSrc -match "@\{ T = ''; W = 240 \}" -and $tskSrc -match 'TskColW = @\(-2, 110, 100, 130, 0, 240\)') $true
$rmW = Get-SrcFunctionText 'Watch-SoftRemoval'; $rmT = Get-SrcFunctionText 'Test-SoftRemovalDone'
Test-Eq 'Désinstallation : ligne retirée quand le désinstalleur finit' ($rmW -match 'names\.ContainsKey\(\$i\.Name\)' -and $rmT -match 'Update-SoftAfterChange' -and (Get-SrcFunctionText 'Update-SoftAfterChange') -match 'Update-SoftView' -and $rmT -match 'Save-SoftInventory' -and $code -match "Note\)`" -eq 'encore présent'\) \{ @\{ Id") $true
Test-Eq 'Mode Simple : bandeau des logiciels masqué'   ((Get-SrcFunctionText 'Update-SoftUpdBanner') -match "OvUI\.Mode\)`" -eq 'Simple'" -and (Get-SrcFunctionText 'Set-AppMode') -match 'Update-SoftUpdBanner') $true
# restes de logiciels : clés de nom, programme d'une ligne de commande, suppression sauvegardée, listes relues
$leftScan = [regex]::Match($code, "(?s)\`$LeftScanScript = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
$leftDel = [regex]::Match($code, "(?s)\`$LeftDelScript = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
foreach ($fn in 'ConvertTo-LeftKey', 'Get-LeftExePath', 'Test-LeftGone') {
    $m = [regex]::Match($leftScan, "(?ms)^function $fn\b.*?^\}"); if ($m.Success) { . ([scriptblock]::Create($m.Value)) }
}
Test-Eq 'Restes : clé de nom sans architecture ni version' (ConvertTo-LeftKey 'Foo App (x64) 2.3.1' $false) 'fooapp'
Test-Eq 'Restes : éditeur sans forme juridique'          (ConvertTo-LeftKey 'Acme Software Inc.' $true) 'acme'
Test-Eq 'Restes : programme entre guillemets'           (Get-LeftExePath '"C:\Program Files\Foo\foo.exe" -service') 'C:\Program Files\Foo\foo.exe'
Test-Eq 'Restes : programme sans guillemets'            (Get-LeftExePath 'C:\Program Files\Foo Bar\foo.exe /run') 'C:\Program Files\Foo Bar\foo.exe'
Test-Eq 'Restes : \SystemRoot développé'                (Get-LeftExePath '\SystemRoot\System32\drivers\x.sys') ("$env:windir\System32\drivers\x.sys")
Test-Eq 'Restes : fichier absent reconnu'               (Test-LeftGone "$env:TEMP\olivm-absent-$([guid]::NewGuid())\x.exe") $true
Test-Eq 'Restes : fichier présent reconnu'              (Test-LeftGone "$env:windir\System32\cmd.exe") $false
Test-Eq 'Restes : jonctions et liens écartés'           ($leftScan -match '-band 0x400' -and $leftScan -match "SafeFs\]::Real\(\`$D\) -ieq \[_OlivM\.SafeFs\]::Norm\(\`$D\)") $true
Test-Eq 'Restes : services en marche jamais proposés'   ($leftScan -match '-not \$running\.ContainsKey\(\$n\)') $true
Test-Eq 'Restes : dossiers revérifiés puis corbeille'   ($leftDel -match 'SafeFs\]::Protected\(\$it\.Path\)' -and $leftDel -match 'DirScan\]::Delete\(\$it\.Path, \$true\)') $true
Test-Eq 'Restes : sauvegarde .reg avant suppression'    ($leftDel.IndexOf('reg.exe" export (''HKLM\SYSTEM') -ge 0 -and $leftDel.IndexOf('reg.exe" export (''HKLM\SYSTEM') -lt $leftDel.IndexOf('sc.exe" delete') -and $leftDel.IndexOf('reg.exe" export $it.Path') -lt $leftDel.IndexOf('DeleteSubKeyTree')) $true
Test-Eq 'Restes : proposé après une désinstallation'    ($code -match 'if \(\$gone\.Count\) \{ try \{ Request-LeftAfterRemove \$gone \}' -and (Get-SrcFunctionText 'Test-SoftRemovalDone') -match 'Request-LeftAfterRemove') $true
Test-Eq 'Restes : services et tâches relus'             ((Get-SrcFunctionText 'Request-LeftAfterRemove') -match 'Reset-SvcTskList' -and (Get-SrcFunctionText 'Reset-SvcTskList') -match 'SvcUI\.Fresh = \$false') $true
# toute fenêtre secondaire à zoom propre (Initialize-ChildZoom) a ses racines de zoom déclarées
$zoomMiss = @(foreach ($m in [regex]::Matches($code, "(?s)Set-ChildWindow \`$w '(\w+)'(.{0,1500}?)Initialize-ChildZoom \`$w")) { $n = $m.Groups[1].Value; if ($code -notmatch "(WinZoomRoots = @\{[^\r\n]*\b$n = |WinZoomRoots\['$n'\] = )") { $n } })
Test-Eq 'Fenêtres : racines du zoom déclarées'           ($zoomMiss -join ', ') ''
# températures par cœur AMD : emplacement trouvé dans une table PM inconnue (table réelle d'un Ryzen AI 5 PRO 340)
if (Test-NativeType 'CpuTemp' 'Températures par cœur : table PM détectée') {
    $pmF = [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'donnees\table-pm-0x650007.txt'), $utf8)[1]
    $pmV = [float[]]@((($pmF -split ';')[2] -split ' ') | ForEach-Object { [float]::Parse($_, [Globalization.CultureInfo]::InvariantCulture) })
    $pmLen = 0; $pmIdx = [_OlivM.CpuTemp]::Find($pmV, 6, [double]69.125, [ref]$pmLen)
    Test-Eq 'Températures par cœur : table 0x650007 détectée' ('{0}/{1}' -f $pmIdx, $pmLen) '602/8'
    $pmLen = 0; Test-Eq 'Températures par cœur : nombre de cœurs différent refusé' ([_OlivM.CpuTemp]::Find($pmV, 8, [double]69.125, [ref]$pmLen)) -1
    $pmLen = 0; Test-Eq 'Températures par cœur : Tctl incohérent refusé' ([_OlivM.CpuTemp]::Find($pmV, 6, [double]30, [ref]$pmLen)) -1
}
Test-Eq 'Températures : Max et Charge toujours visibles' ((Get-SrcFunctionText 'New-TempGrid') -match "@\(0, 70\), @\(0, 50\), @\(0, 50\), @\(0, 64\)" -and (Get-SrcFunctionText 'New-TempGrid') -match "'Star'") $true
# 2.0 b30 : vues relues après chaque action (revue « liste pas à jour »)
$sac = Get-SrcFunctionText 'Update-SoftAfterChange'
Test-Eq 'Vues : bandeau des logiciels recalculé'          ($sac -match 'CardSig = \$null' -and $sac -match 'Update-SoftCard' -and $sac -match 'SearchUI\.Dirty = \$true') $true
Test-Eq 'Vues : badges « Installé » du catalogue retirés'  ($sac -match 'AppsUI\.Installed\.Remove' -and $sac -match 'Update-AppsInstalledFromInv') $true
Test-Eq 'Vues : désinstallation, mise à jour, entrée retirée' ((Get-SrcFunctionText 'Test-SoftRemovalDone') -match 'Update-SoftAfterChange' -and (Get-SrcFunctionText 'Remove-SoftOrphan') -match 'Update-SoftAfterChange' -and $code -match 'Update-SoftAfterChange \$gone') $true
Test-Eq 'Vues : retrait écarté 10 min seulement'           ($code -match 'SoftGone\[\$gk\]\)\.TotalMinutes -lt 10') $true
Test-Eq 'Vues : installation du catalogue relit la liste'  ($code -match "Selected -contains 'AppxRemove' -or \`$Sync\.Selected -contains 'AppInstall'") $true
Test-Eq 'Vues : version réellement installée transmise'    (([regex]::Matches($code, 'Now = "\$now"')).Count -ge 2 -and $code -match 'Removed = \[bool\]\$lost') $true
Test-Eq 'Vues : mise à jour en attente revérifiée'         ($code -match 'Watch-SoftVersion \$pend' -and (Get-SrcFunctionText 'Test-SoftRemovalDone') -match '\$w\.Ver') $true
Test-Eq 'Vues : bilan seulement s''il y avait des mises à jour' ($code -match "\`$SoftUI\.Done = \`$null\s+if \(@\(\`$Sync\.Params\.Soft \| Where-Object \{ \`$_ -and -not \`$_\.Mode \}\)\.Count\)") $true
Test-Eq 'Vues : désinstallation par Paramètres suivie'      ((Get-SrcFunctionText 'Invoke-SoftModify') -match 'Watch-SoftRemoval' -and (Get-SrcFunctionText 'Invoke-SoftRowRemove') -match 'Watch-SoftRemoval') $true
Test-Eq 'Vues : F5 dans Mes applications'                   ((Get-SrcFunctionText 'Invoke-PageRefresh') -match "'Apps'\s+\{ if \(\`$AppsUI\.Mode -in 'Mine', 'Upd'") $true
Test-Eq 'Vues : services liés relus après une action'       ($code.Contains("if (`$b.Op -in 'start', 'stop', 'disable') { Start-SvcRead }") -and $code.Contains('[regex]::Escape($b.Name)')) $true
Test-Eq 'Vues : réglage d''un service -> liste des services' ((Get-SrcFunctionText 'Complete-TweakChangeCore') -match 'SvcUI\.Fresh = \$false' -and (Get-SrcFunctionText 'Complete-TweakChangeCore') -match 'Request-RecSummary') $true
Test-Eq 'Vues : mode jeu rétabli, réglages et services relus' ($code -match 'Update-TweakReference \$GameTweakIds' -and $code -match 'Services après le mode jeu') $true
Test-Eq 'Vues : tâche lancée suivie jusqu''à sa fin'         ($code.Contains("if (`$r.State -eq 4 -and `$b.Op -in 'run', 'stop') { Watch-TskRun") -and (Get-SrcFunctionText 'Update-TskRunPoll') -match 'State -ne 4') $true
Test-Eq 'Vues : HDR relu après bascule'                     ($code -match 'SetHdr[\s\S]{0,900}ScreenUI\.Info\.Remove\(\$dev\)') $true
Test-Eq 'Vues : démarrage, menu, Wi-Fi relus'               ((Get-SrcFunctionText 'Request-SystemListRefresh') -match 'StartupDirty = \$true' -and (Get-SrcFunctionText 'Request-SystemListRefresh') -match 'PrnRequest = \$true' -and (Get-SrcFunctionText 'Show-PageContent') -match 'StartupDirty') $true
Test-Eq 'Vues : mise à jour Windows réaffichée relue'       ($code.Contains('if (-not $q.Hide) { $Sync.WuOnline = $false; if (-not (Start-WuSearch)) { $Sync.WuAgain')) $true
Test-Eq 'Vues : redémarrage, réglages en attente comptés'   ((Get-SrcFunctionText 'Get-RebootState') -match "Pending -eq 'R'" -and (Get-SrcFunctionText 'Update-PendingBar') -match 'RebootState = \$null') $true
Test-Eq 'Vues : diagnostic demandé pendant une analyse'     ((Get-SrcFunctionText 'Start-DiagCollector') -match 'DiagAgain = \$true' -and $code.Contains('Diag    = { $Sync.DiagRunning = $false; if ($Sync.DiagAgain)')) $true
Test-Eq 'Vues : constructeur, installés retirés'           ($code -match 'okIds -notcontains') $true
Test-Eq 'Vues : corbeille remesurée après suppression'      (@([regex]::Matches($code, "(?m)^\`$BgJobDone\['(TreeDel|DupDel|LeftDel)'\] = \{(\r?\n[^\r\n]*){1,3}\r?\n    Request-CleanRemeasure")).Count) 3
Test-Eq 'Vues : espace libre des volumes à jour'            ($code.Contains('|$([math]::Round([double]$_.Free / 1MB))')) $true
Test-Eq 'Vues : anciennetés recalculées chaque minute'      ($code -match "Invoke-TickStep 'anciennetés'") $true
Test-Eq 'Restes : sauvegardes gardées à la réinitialisation'((Get-SrcFunctionText 'Test-ResetKeep') -match 'restes-sauvegardes') $true
Test-Eq 'Tâches : « aucune tâche » masqué en construction'((Get-SrcFunctionText 'Update-TskFilter') -match '\$n -or \$TskUI\.Pending') $true
Test-Eq 'D-09 : fusion sur place appelée'              ($code -match 'Merge-ListData \$SvcUI .+New-SvcRow \$s \} \$Ui\.SvcList' -and $code -match 'Merge-ListData \$TskUI .+New-TskRow \$t \} \$Ui\.TskList') $true
# D-08 : doublons, groupes affichés par tranches
$dupS = Get-SrcFunctionText 'Show-DupGroup'; $dupC = Get-SrcFunctionText 'Add-DupGroupChunk'
Test-Eq 'D-08 : doublons par tranches de 40 groupes'   ($dupS -notmatch 'CheckBox' -and $dupC -match '\$n -lt 40' -and $dupC -match 'DispatcherPriority\]::Background' -and $dupC -match '\$Gen -ne \$DupUI\.Gen') $true
Test-Eq 'D-08 : corbeille après la construction'       ((Get-SrcFunctionText 'Update-DupStatus') -match 'Del\.IsEnabled = .+-not \$DupUI\.Pending') $true
# D-17 : extensions des navigateurs lues en tâche de fond
# D-19 : espace disque, catégorie mise en cache, légende hors du redessin, redimensionnement regroupé
Test-Eq 'D-19 : légende hors de Show-TreeMap'          ((Get-SrcFunctionText 'Show-TreeMap') -match 'Show-TreeLegend') $false
Test-Eq 'D-19 : redimensionnement regroupé'            ($code -match 'Map\.Add_SizeChanged\(\{ \$TreeUI\.SizeTimer\.Stop\(\); \$TreeUI\.SizeTimer\.Start\(\) \}\)') $true
if (Test-NativeType 'DirNode' 'D-19 : cache de catégorie') {
    Import-SrcFunction 'Get-TreeCatKey', 'Get-TreeName', 'Get-TreeCategory'
    $TreeUI = @{}
    $tn = [_OlivM.DirNode]::new(); $tn.Name = 'Windows'; $tn.IsDir = $true
    $tk1 = Get-TreeCatKey $tn; $tn.Name = 'NTlite'; $tk2 = Get-TreeCatKey $tn
    Test-Eq 'D-19 : catégorie calculée une fois'       ('{0}|{1}|{2}' -f $tk1, $tk2, $TreeUI.CatKey.Count) 'Sys|Sys|1'
    $to = [_OlivM.DirNode]::new(); $to.Name = '3 autres éléments'; $to.Other = $true; $to.Parent = $tn
    Test-Eq 'D-19 : tuile regroupée non mise en cache' ('{0}|{1}' -f (Get-TreeCatKey $to), $TreeUI.CatKey.Count) 'More|1'
}
# ---------- revue 1.21.34, lot 1.21.37 : démarrage et blocages de l'interface
# G-05 / B-14 : étape remise à vide même en erreur, dernière étape terminée gardée
Import-SrcFunction 'Invoke-TickStep'
$Sync = @{ UiStep = 'ancienne' }; $PerfLog = $null; $TickErrors = @{}
function Write-FileLog { param($m, $l) $null = $m, $l }
Invoke-TickStep 'essai' { throw 'échec voulu' }
Test-Eq 'G-05 : étape en échec remise à vide'          ('{0}|{1}' -f $Sync.UiStep, $Sync.UiLast) '|essai'
Remove-Item function:Write-FileLog; $Sync = $null
$tickNames = @([regex]::Matches($code, "Invoke-TickStep '([^']+)'") | ForEach-Object { $_.Groups[1].Value })
Test-Eq 'G-05 / B-13 : libellés Accueil et Windows Update distincts' (@($tickNames | Where-Object { $_ -in 'Accueil', 'Windows Update' }).Count) 0
Test-Eq 'G-05 : Show-Page remet l''étape à vide'        ((Get-SrcFunctionText 'Show-Page') -match 'finally \{ \$Sync\.UiLast = .+\$Sync\.UiStep = ''''') $true
Test-Eq 'G-05 : suite de tâche de fond nommée'          ((Get-SrcFunctionText 'Close-BgJob') -match 'fin de la tâche de fond \$k') $true
# G-04 / G-06 : chien de garde sur horloge monotone, contrôle de son propre retard, message enrichi
$wdS = [regex]::Match($code, "(?s)\`$WatchdogScript = @'.+?'@").Value; $wdF = Get-SrcFunctionText 'Watch-UiFreeze'
Test-Eq 'G-04 : horloge monotone'                       ($wdS -notmatch 'DateTime' -and $wdF -notmatch 'DateTime' -and $wdS -match 'UiWatch' -and $code -match '\$Sync\.UiWatch = \[Diagnostics\.Stopwatch\]::StartNew\(\)') $true
Test-Eq 'G-04 : retard du chien de garde ignoré'        ($wdS -match 'if \(\$gap -gt 1\.5\) \{ \$Sync\.UiPingEpoch' -and $wdS -match 'UiPingEpochSeen -ne') $true
Test-Eq 'G-06 : message avec onglet, fenêtre, dernière étape' ($wdF -match 'onglet \{2\} ; fenêtre \{3\} ; dernière étape terminée' -and $wdF -match "'ERROR'") $true
# G-03 : détections attendues 60 s, même règle à l'ouverture d'un onglet
Import-SrcFunction 'Test-LazyWait', 'Test-LazyPreWait'
$Sync = @{ TwPreSrc = $null; TwPreDone = $false }
function Get-LazyElapsed { $script:lzEl }
function Test-NeedPreReady { $script:lzReady }
$script:lzReady = $false; $script:lzEl = 20
Test-Eq 'G-03 : détections attendues au-delà de 8 s'    (Test-LazyWait) $true
$script:lzEl = 61
Test-Eq 'G-03 : attente limitée à 60 s'                 (Test-LazyWait) $false
$script:lzReady = $true; $script:lzEl = 5
Test-Eq 'G-03 : détections arrivées'                    (Test-LazyWait) $false
Remove-Item function:Get-LazyElapsed, function:Test-NeedPreReady; $Sync = $null
Test-Eq 'G-03 : même attente à l''ouverture d''un onglet' ((Get-SrcFunctionText 'Show-PageContent') -match 'Test-LazyWait\)\) \{ Show-LazyWait' -and (Get-SrcFunctionText 'Invoke-LazyNext') -match 'Test-LazyWait') $true
# G-07 / B-11 : préparation de la fenêtre allégée
Test-Eq 'G-07 : Microsoft.VisualBasic non chargé'       ($code -match 'AssemblyName Microsoft\.VisualBasic') $false
Test-Eq 'G-07 : lecture rapide de l''Accueil après l''affichage' ((Get-SrcFunctionText 'Initialize-InfoPage') -match '(?m)^\s*Update-InfoFast -Force\s*$') $false
Test-Eq 'G-07 : icône de notification après l''affichage' ((Get-SrcFunctionText 'Start-MainWindow') -match 'BeginInvoke\(\[Action\]\{ try \{ \[void\]\(Initialize-AppNotifier\)') $true
$infS = [regex]::Match($code, "(?s)\`$InfoScript = @'.+?'@").Value
Test-Eq 'B-11 : barrettes lues par la passe initiale'    ($code -notmatch 'RamModsScript' -and ([regex]::Matches($infS, 'Get-CimInstance Win32_PhysicalMemory\b')).Count -eq 1 -and ([regex]::Matches($infS, 'Get-CimInstance Win32_(SystemEnclosure|ComputerSystem)\b')).Count -eq 2) $true
Test-Eq 'G-07 : packs de langue en tâche de fond (C-02)' ((Get-SrcFunctionText 'Get-WinLangPack') -notmatch 'runspacefactory|\.Invoke\(\)' -and (Get-SrcFunctionText 'Get-WinLangPack') -match "Start-BgJob 'WinPacks'") $true
# G-08 : fenêtre masquée, Planificateur et volumes hors du fil d'interface, étapes au repos
Test-Eq 'G-08 : fenêtre masquée comme réduite'          ((Get-SrcFunctionText 'Update-Periodic') -match "\`$min = .+-or -not \`$Window\.IsVisible") $true
Test-Eq 'G-08 : stratégies de groupe au repos'          ((Get-SrcFunctionText 'Update-Periodic') -match 'if \(\$idle\) \{ 0 \} else \{ 1 \}') $true
$rbF = Get-SrcFunctionText 'Get-RebootState'
Test-Eq 'G-08 : Planificateur et volumes en tâche de fond' ($rbF -notmatch 'Schedule\.Service|VolDirty' -and [regex]::Match($code, "(?s)\`$RebootSchedScript = @'.+?'@").Value -match 'Schedule\.Service') $true
Test-Eq 'B-13 : collecte sans relecture forcée'         ((Get-SrcFunctionText 'Show-InfoSlow') -match 'Update-InfoFast -Force') $false
# C-11 / C-12 : noms des écrans gardés, caméras filtrées à la source
Test-Eq 'C-11 : WMI des écrans non relue à chaque lecture' ((Get-SrcFunctionText 'Read-ScreenState') -notmatch 'ScreenUI\.Wmi = \$null' -and (Get-SrcFunctionText 'Get-ScreenName') -match 'ScreenUI\.Names') $true
Test-Eq 'C-12 : caméras filtrées à la source'           ($code -match 'Get-PnpDevice -PresentOnly -Class Camera, Image') $true
# F-08 / F-09 : worker sans détection des navigateurs inutile, winget cherché une fois
Test-Eq 'F-08 : navigateurs pour le nettoyage seulement' ((Get-SrcFunctionText 'Start-Worker') -match "\`$Ids -contains 'Clean'" -and (Get-SrcFunctionText 'Start-Worker') -match 'New-PsJob \(\$pre \+') $true
Test-Eq 'F-09 : chemin de winget passé'                 ((Get-SrcFunctionText 'Get-WingetInstallerSize') -notmatch 'Find-Winget' -and $code -match 'Get-WingetInstallerSize "\$\(\$x\.Id\)" \$wg') $true
# B-03 / B-07 / B-04 / B-09 / B-10 : fil permanent des capteurs, relevés espacés, échecs mémorisés
$mtS = [regex]::Match($code, "(?s)\`$MonTempScript = @'.+?'@").Value
Test-Eq 'B-03 : fil permanent, session CIM réutilisée'  ($mtS -match 'TempWake\.WaitOne' -and $mtS -match 'New-CimSession' -and $code -notmatch "Start-BgJob 'MonTemp'") $true
Test-Eq 'B-07 : relevé jamais lancé en double'          ((Get-SrcFunctionText 'Request-TempReading') -match "if \(-not \`$BgJobs\.ContainsKey\('Temp'\)\)") $true
Test-Eq 'B-04 : disques relus toutes les 30 s'          ($mtS -match 'TempDiskAt\)\.TotalSeconds -lt 30') $true
Test-Eq 'B-09 : nvidia-smi après NVAPI, délai de 3 s'   ($mtS -match 'WaitForExit\(3000\)' -and $mtS.IndexOf('NvTemp]::Read()') -lt $mtS.IndexOf('nvidia-smi.exe')) $true
Test-Eq 'B-10 : échec du module PawnIO mémorisé'        ($mtS -match 'PawnModErrAt\)\.TotalMinutes -lt 10') $true
$natGpu = [IO.File]::ReadAllText((Join-Path $root 'native\Gpu.cs'), $utf8); $natCpuT = [IO.File]::ReadAllText((Join-Path $root 'native\CpuTemp.cs'), $utf8)
Test-Eq 'B-08 : plus de 32 adaptateurs graphiques'       ($natGpu -match 'n > 256' -and $natGpu -notmatch 'n > 32\)') $true
Test-Eq 'B-07 : lectures natives sous verrou'           ([regex]::Matches($natCpuT, 'lock \(L\)').Count -ge 3) $true
# E-01 à E-08 : Logiciels
Test-Eq 'E-01 : inventaire sérialisé en tâche de fond'  ($code -match '\$Sync\.WgJson = @\{ Ticks' -and (Get-SrcFunctionText 'Update-SoftCard') -match 'Save-SoftInventory -Arrived' -and (Get-SrcFunctionText 'Update-SoftCard') -match 'Invoke-OutOfTick \{ try \{ Update-SoftView \}') $true
Test-Eq 'E-02 : vue dessinée une seule fois'            ((Get-SrcFunctionText 'Set-SoftScope') -match 'Start-SoftSearch -ListOnly -NoView' -and (Get-SrcFunctionText 'Initialize-SoftView') -match 'vue dessinée par Set-SoftScope') $true
Test-Eq 'E-03 : tranches de lignes limitées en temps'   ((Get-SrcFunctionText 'Update-SoftView') -match 'Add-SoftRow \$todo \$avail 1000 35') $true
Test-Eq 'E-04 : boutons des lignes repris au changement d''état' ((Get-SrcFunctionText 'Update-SoftStatus') -match 'if \(\$SoftUI\.ActSig -ne \$bs\)') $true
Test-Eq 'E-06 : Store, attente annulable de 45 s, échec mémorisé' ($code -match 'while \(-not \$t\.Wait\(500\)\)' -and $code -match 'TotalSeconds -ge 45' -and $code -match 'StoreFailAt\)\.TotalHours -lt 6') $true
Test-Eq 'E-08 : liste Appx reprise moins d''1 h'        ($code -match "\`$Sync\.WgListOnly -and \`$pv -and" -and $code -notmatch 'if \(-not \(Get-Module -ListAvailable -Name Microsoft\.WinGet\.Client\)\)') $true
Test-Eq 'E-09 : tailles calculées en tâche de fond'     ((Get-SrcFunctionText 'Show-SoftAdvanced') -match "Start-BgJob 'SoftAdv'" -and (Get-SrcFunctionText 'Show-SoftAdvanced') -match 'Get-AppxPackage -Name \$pn') $true

# ---------- revue 1.21.34, lot 1.21.38 : bugs restants, accords, retours visuels
# B-15 : capteurs homonymes numérotés
Import-SrcFunction 'Set-UniqueSensorName'
$sl = Set-UniqueSensorName @(@{ N = 'RTX 3060' }, @{ N = 'RTX 3060' }, @{ N = 'iGPU' })
Test-Eq 'B-15 : capteurs homonymes distingués'         ((@($sl) | ForEach-Object { $_.N }) -join '|') 'RTX 3060 (1)|RTX 3060 (2)|iGPU'
# C-21 : libellé du choix pour le Journal
Import-SrcFunction 'Get-PickLabel'
Test-Eq 'C-21 : libellé du choix sans « par défaut »'   (Get-PickLabel @(@{ L = 'Rapide (par défaut)'; V = 3 }, @{ L = 'Lent'; V = 0 }) 3) 'rapide'
Test-Eq 'C-21 : valeur brute si inconnue'               (Get-PickLabel @(@{ L = 'Lent'; V = 0 }) 7) '7'
# C-07 : Bluetooth, même appareil par conteneur, sinon par nom exact (plus par début de nom)
Import-SrcFunction 'Test-BtSameDevice'
Test-Eq 'C-07 : même conteneur'                         (Test-BtSameDevice @{ Ct = 'c1'; Name = 'Jabra' } @{ Ct = @('c1'); Names = @('X') }) $true
Test-Eq 'C-07 : autre conteneur, même nom'              (Test-BtSameDevice @{ Ct = 'c2'; Name = 'Jabra' } @{ Ct = @('c1'); Names = @('Jabra') }) $false
Test-Eq 'C-07 : sans conteneur, nom exact'              (Test-BtSameDevice @{ Ct = ''; Name = 'Jabra Evolve2' } @{ Ct = @(); Names = @('Jabra Evolve2') }) $true
Test-Eq 'C-07 : début de nom seul refusé'               (Test-BtSameDevice @{ Ct = ''; Name = 'Jabra' } @{ Ct = @(); Names = @('Jabra Evolve2') }) $false
# I-01 / G-09 : entrée de la stratégie locale lue dans Registry.pol
Import-SrcFunction 'Get-LocalPolicyEntry', 'Format-PolEntryValue'
$polT = Join-Path ([IO.Path]::GetTempPath()) ('olivm-pol-' + [guid]::NewGuid().ToString('N') + '.pol')
try {
    $u16 = [Text.Encoding]::Unicode
    [IO.File]::WriteAllBytes($polT, (ConvertTo-PolData @(
        @{ Key = 'SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Type = 4; Data = [BitConverter]::GetBytes([int]1) },
        @{ Key = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = '**del.NoDriveTypeAutoRun'; Type = 1; Data = $u16.GetBytes(' ' + [char]0) },
        @{ Key = 'SOFTWARE\X'; Name = 'S'; Type = 1; Data = $u16.GetBytes('abc' + [char]0) })))
    Test-Eq 'I-01 : DWORD imposé par la stratégie'      (Format-PolEntryValue (Get-LocalPolicyEntry 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' $polT)) '1'
    Test-Eq 'I-01 : suppression imposée'                (Format-PolEntryValue (Get-LocalPolicyEntry 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun' $polT)) '(supprimée)'
    Test-Eq 'I-01 : chaîne'                             (Format-PolEntryValue (Get-LocalPolicyEntry 'SOFTWARE\X' 'S' $polT)) 'abc'
    Test-Eq 'I-01 : valeur absente de la stratégie'     ($null -eq (Get-LocalPolicyEntry 'SOFTWARE\X' 'Autre' $polT)) $true
} finally { Remove-Item -LiteralPath $polT -Force -ErrorAction SilentlyContinue }
# I-01 (1.21.40) : valeur de stratégie écrite directement, entrée de Registry.pol mise à jour à sa place (jamais créée)
Import-SrcFunction 'Test-PolicyKey', 'ConvertTo-PolValueData', 'Update-PolEntryList', 'Update-LocalPolicyVersion', 'Write-FileAtomic'
Test-Eq 'I-01 : clés de stratégie'                     ('{0}|{1}|{2}' -f (Test-PolicyKey 'SOFTWARE\Policies\Microsoft\Dsh'), (Test-PolicyKey 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'), (Test-PolicyKey 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers')) 'True|True|False'
$polU = Join-Path ([IO.Path]::GetTempPath()) ('olivm-pol-' + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory($polU); $polF = Join-Path $polU 'Registry.pol'
    $u16 = [Text.Encoding]::Unicode
    [IO.File]::WriteAllBytes($polF, (ConvertTo-PolData @(
        @{ Key = 'SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Type = 4; Data = [BitConverter]::GetBytes([int]1) },
        @{ Key = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Name = '**del.NoDriveTypeAutoRun'; Type = 1; Data = $u16.GetBytes(' ' + [char]0) },
        @{ Key = 'SOFTWARE\Policies\X'; Name = 'S'; Type = 1; Data = $u16.GetBytes('abc' + [char]0) },
        @{ Key = 'SOFTWARE\Policies\X'; Name = 'Q'; Type = 11; Data = [BitConverter]::GetBytes([long]7) })))
    $polB = [IO.File]::ReadAllBytes($polF); $polL = Read-PolFile $polF
    $nl = Update-PolEntryList $polL 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Test-Eq 'I-01 : DWORD mis à jour sur place'         ('{0}|{1}|{2}|{3}' -f $nl.Count, $nl[0].Name, $nl[0].Type, [BitConverter]::ToInt32($nl[0].Data, 0)) '4|AllowNewsAndInterests|4|0'
    $nb = ConvertTo-PolData $nl; $diff = @(for ($i = 0; $i -lt $nb.Length; $i++) { if ($nb[$i] -ne $polB[$i]) { $i } })
    Test-Eq 'I-01 : seul l''octet de la valeur change'  ('{0}|{1}' -f ($nb.Length -eq $polB.Length), $diff.Count) 'True|1'
    Test-Eq 'I-01 : autres entrées intactes (octets)'   ([Convert]::ToBase64String((ConvertTo-PolData @($nl[1], $nl[2], $nl[3])))) ([Convert]::ToBase64String((ConvertTo-PolData @($polL[1], $polL[2], $polL[3]))))
    Test-Eq 'I-01 : déjà à jour, rien à écrire'         ($null -eq (Update-PolEntryList $polL 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 1)) $true
    Test-Eq 'I-01 : entrée absente, rien de créé'       ($null -eq (Update-PolEntryList $polL 'SOFTWARE\Policies\Microsoft\Dsh' 'Autre' 0)) $true
    $nl = Update-PolEntryList $polL 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun' 255
    Test-Eq 'I-01 : suppression imposée remplacée'      ('{0}|{1}|{2}|{3}' -f $nl.Count, $nl[1].Name, $nl[1].Type, [BitConverter]::ToInt32($nl[1].Data, 0)) '4|NoDriveTypeAutoRun|4|255'
    $nl = Update-PolEntryList $polL 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' $null
    Test-Eq 'I-01 : valeur supprimée, **del.'           ('{0}|{1}' -f $nl[0].Name, $nl[0].Type) '**del.AllowNewsAndInterests|1'
    $nl = Update-PolEntryList $polL 'SOFTWARE\Policies\X' 'S' 'xyz' 'String'
    Test-Eq 'I-01 : chaîne, même type'                  ('{0}|{1}' -f $nl[2].Type, $u16.GetString($nl[2].Data).TrimEnd([char]0)) '1|xyz'
    $nl = Update-PolEntryList $polL 'SOFTWARE\Policies\X' 'Q' 9 'DWord'
    Test-Eq 'I-01 : QWORD gardé en QWORD'               ('{0}|{1}' -f $nl[3].Type, [BitConverter]::ToInt64($nl[3].Data, 0)) '11|9'
    $dup = [Collections.Generic.List[object]]::new(@($polL)); $dup.Add([pscustomobject]@{ Key = 'SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Type = 4; Data = [BitConverter]::GetBytes([int]1) })
    Test-Eq 'I-01 : doublon de la valeur retiré'        (Update-PolEntryList $dup 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0).Count 4
    Write-PolFile $polF (Update-PolEntryList $polL 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0)
    $rb = Read-PolFile $polF
    Test-Eq 'I-01 : fichier réécrit et relu'            ('{0}|{1}|{2}' -f $rb.Count, [BitConverter]::ToInt32($rb[0].Data, 0), @(Get-ChildItem -LiteralPath $polU -Filter '*.tmp').Count) '4|0|0'
    $iniU = Join-Path $polU 'gpt.ini'; [IO.File]::WriteAllText($iniU, "[General]`r`nVersion=131073`r`ndisplayName=Nouvel objet GPO`r`n")
    Update-LocalPolicyVersion $iniU
    $iniT = [IO.File]::ReadAllText($iniU)
    Test-Eq 'I-01 : gpt.ini, version machine + 1'       ('{0}|{1}|{2}' -f ($iniT -match '(?m)^Version=131074\r?$'), ($iniT -match 'displayName=Nouvel objet GPO'), ($iniT -match 'gPCMachineExtensionNames=\[\{35378EAC')) 'True|True|True'
} finally { try { [IO.Directory]::Delete($polU, $true) } catch { $null = $_ } }
$regF = Get-SrcFunctionText 'Set-RegValue'
Test-Eq 'I-01 : Set-RegValue aligne la stratégie'      ($regF -match 'if \(Test-PolicyKey \$key\)' -and $regF -match 'Sync-LocalPolicyEntry \$key \$Name \$Value \$Type') $true
Test-Eq 'I-01 : un seul lecteur de Registry.pol'       ([regex]::Matches($code, 'function Read-PolFile|ReadAllBytes\([^)]*[Pp]ol').Count) 1
$syncF = Get-SrcFunctionText 'Sync-LocalPolicyEntry'
Test-Eq 'I-01 : sauvegarde, écriture sûre, gpt.ini'    ($syncF -match 'Backup-LocalPolicy' -and $syncF -match 'Write-PolFile' -and $syncF -match 'Update-LocalPolicyVersion' -and $syncF -notmatch 'gpupdate') $true

# C-05 option 1 (1.21.40) : aperçu de la webcam dans un processus séparé ; protocole de la mémoire partagée, puis processus
# d'aperçu réel lancé avec une source de synthèse (aucune caméra nécessaire)
Test-Eq 'C-05 : aperçu hors du processus'              ($code -match '\[_OlivM\.Cam\]::(Start|Frame|Stop|Diag)') $false
Test-Eq 'C-05 : arrêt à la fermeture de l''application' ((Get-SrcFunctionText 'Start-CamPreview') -match 'CamProxy\]::Start\(\$Idx, \$NativePath\)' -and $code -match "try \{ \[_OlivM\.CamProxy\]::Stop\(500\) \}") $true
if (Test-NativeType 'CamProxy' 'C-05 : processus d''aperçu de la webcam') {
    $mmT = [IO.MemoryMappedFiles.MemoryMappedFile]::CreateNew([NullString]::Value, [_OlivM.CamShm]::Size); $vT = $mmT.CreateViewAccessor()
    try {
        [_OlivM.CamShm]::Init($vT)
        $pxT = [byte[]]@(1..32); $sqT = 0; $bufT = [byte[]]::new(0); $wT = 0; $hT = 0
        Test-Eq 'C-05 : mémoire partagée reconnue'      ([_OlivM.CamShm]::Valid($vT)) $true
        Test-Eq 'C-05 : aucune image au départ'         ($null -eq [_OlivM.CamShm]::ReadFrame($vT, [ref]$sqT, [ref]$bufT, [ref]$wT, [ref]$hT)) $true
        [void][_OlivM.CamShm]::WriteFrame($vT, $pxT, 4, 2)
        $rT = [_OlivM.CamShm]::ReadFrame($vT, [ref]$sqT, [ref]$bufT, [ref]$wT, [ref]$hT)
        Test-Eq 'C-05 : image relue à l''identique'     ('{0}|{1}x{2}|{3}' -f ([Convert]::ToBase64String($rT) -eq [Convert]::ToBase64String($pxT)), $wT, $hT, $sqT) 'True|4x2|2'
        Test-Eq 'C-05 : même image non relue'           ($null -eq [_OlivM.CamShm]::ReadFrame($vT, [ref]$sqT, [ref]$bufT, [ref]$wT, [ref]$hT)) $true
        [_OlivM.CamShm]::Set($vT, [_OlivM.CamShm]::OffSeq, 5)
        Test-Eq 'C-05 : image en cours d''écriture'     ($null -eq [_OlivM.CamShm]::ReadFrame($vT, [ref]$sqT, [ref]$bufT, [ref]$wT, [ref]$hT)) $true
        [_OlivM.CamShm]::Set($vT, [_OlivM.CamShm]::OffSeq, 8); [_OlivM.CamShm]::Set($vT, [_OlivM.CamShm]::OffW, 100000); [_OlivM.CamShm]::Set($vT, [_OlivM.CamShm]::OffH, 100000)
        Test-Eq 'C-05 : taille hors limites ignorée'    ($null -eq [_OlivM.CamShm]::ReadFrame($vT, [ref]$sqT, [ref]$bufT, [ref]$wT, [ref]$hT)) $true
        Test-Eq 'C-05 : image trop grande refusée'      ([_OlivM.CamShm]::WriteFrame($vT, [byte[]]::new(16), 5000, 5000)) $false
        [_OlivM.CamShm]::WriteDiag($vT, 'ouverture refusée 0xC00D3704')
        Test-Eq 'C-05 : diagnostic relu'                ([_OlivM.CamShm]::ReadDiag($vT)) 'ouverture refusée 0xC00D3704'
        [_OlivM.CamShm]::WriteDiag($vT, ('x' * 300))
        Test-Eq 'C-05 : diagnostic borné'               ([_OlivM.CamShm]::ReadDiag($vT)).Length 256
    } finally { $vT.Dispose(); $mmT.Dispose() }
    Test-Eq 'C-05 : DLL absente, dit sans lancer'   ([_OlivM.CamProxy]::Start(0, 'C:\absent.dll', 'motif', 0)) 'code natif indisponible'
    $waitCam = { param([scriptblock]$Cond, [int]$Ms) $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not (& $Cond) -and $sw.ElapsedMilliseconds -lt $Ms) { Start-Sleep -Milliseconds 100 }; [bool](& $Cond) }
    try {
        # images de synthèse transmises, puis arrêt demandé : processus terminé
        Test-Eq 'C-05 : processus d''aperçu lancé'      ([_OlivM.CamProxy]::Start(0, $natDll, 'motif', 0)) ''
        $script:camSq = 0; $script:camOk = $false
        $got = & $waitCam { $w = 0; $h = 0; $s = $script:camSq; $p = [_OlivM.CamProxy]::Frame([ref]$s, [ref]$w, [ref]$h); if ($p) { $script:camSq = $s; $script:camWh = "${w}x$h"; $script:camOk = $true }; $script:camOk } 30000
        Test-Eq 'C-05 : images reçues de l''enfant'     ('{0}|{1}|{2}' -f $got, $script:camWh, [_OlivM.CamProxy]::State()) 'True|320x240|1'
        $cid = [_OlivM.CamProxy]::ChildId(); [_OlivM.CamProxy]::Stop(5000)
        Test-Eq 'C-05 : enfant arrêté à la demande'     ($null -eq (Get-Process -Id $cid -ErrorAction SilentlyContinue)) $true
        Test-Eq 'C-05 : plus d''aperçu après l''arrêt'  ([_OlivM.CamProxy]::State()) 0
        # plantage simulé (code 0xC0000005) : constaté, ce processus-ci continue
        [void][_OlivM.CamProxy]::Start(0, $natDll, 'plantage', 0)
        $got = & $waitCam { [_OlivM.CamProxy]::State() -ge 2 } 30000
        Test-Eq 'C-05 : plantage de l''enfant constaté' ('{0}|{1}|{2:X8}' -f $got, [_OlivM.CamProxy]::State(), [_OlivM.CamProxy]::ExitCode()) 'True|3|C0000005'
        [_OlivM.CamProxy]::Stop(2000)
        # application disparue : l'enfant s'arrête seul (processus factice surveillé à la place de celui-ci)
        $fakeParent = Start-Process (Join-Path $env:windir 'System32\ping.exe') -ArgumentList '-n', '60', '127.0.0.1' -WindowStyle Hidden -PassThru
        try {
            [void][_OlivM.CamProxy]::Start(0, $natDll, 'diag', $fakeParent.Id)
            $got = & $waitCam { [_OlivM.CamProxy]::Diag() -eq 'caméra introuvable' } 30000
            Test-Eq 'C-05 : diagnostic de l''enfant reçu' $got $true
            Stop-Process -Id $fakeParent.Id -Force
            $got = & $waitCam { [_OlivM.CamProxy]::State() -eq 2 } 10000
            Test-Eq 'C-05 : enfant arrêté, parent disparu' $got $true
        } finally { Stop-Process -Id $fakeParent.Id -Force -ErrorAction SilentlyContinue }
    } finally { [_OlivM.CamProxy]::Stop(2000) }
}
# E-05 : tableau de « winget list », identifiant tronqué jamais utilisé
$ssrc2 = [IO.File]::ReadAllText((Join-Path $root 'src\87a-logiciels.ps1'), $utf8)
. ([scriptblock]::Create([regex]::Match($ssrc2, '(?ms)^function ConvertFrom-WgTable.*?^\}').Value))
$wgL = @('Nom                Id                       Version    Disponible Source', ('-' * 72),
    'Git                Git.Git                  2.45.1     2.47.0     winget',
    ('Calculatrice       MSIX\Microsoft.WindowsCa{0} 11.2       ' -f [char]0x2026),
    '1 mises à jour disponibles.')
$wgT = @(ConvertFrom-WgTable $wgL)
Test-Eq 'E-05 : lignes lues (en-tête français)'        $wgT.Count 2
Test-Eq 'E-05 : paquet du catalogue'                   ('{0}|{1}|{2}|{3}' -f $wgT[0].Id, $wgT[0].Source, $wgT[0].IsUpdateAvailable, $wgT[0].Truncated) 'Git.Git|winget|True|False'
Test-Eq 'E-05 : identifiant tronqué marqué, sans source' ('{0}|{1}' -f $wgT[1].Truncated, $wgT[1].Source) 'True|'
Test-Eq 'E-05 : jamais passé à winget'                 ((Get-SrcFunctionText 'Get-SoftLocalId') -match '-not \$App\.Truncated' -and $ssrc2 -match "LocalId = \`$\(if \(\`$pk\.Truncated\) \{ '' \}") $true
Test-Eq 'E-05 / E-12 : sortie lue en UTF-8, correspondance sautée en repli' ($ssrc2 -match 'StandardOutputEncoding' -and $ssrc2 -notmatch '\[Console\]::OutputEncoding = ' -and $ssrc2 -match 'Where-Object \{ -not \$cli -and') $true
# I-14 : réinitialisation, liens et jonctions jamais suivis
Import-SrcFunction 'Get-ResetEntry'
$rsT = Join-Path ([IO.Path]::GetTempPath()) ('olivm-reset-' + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory("$rsT\a\b"); [void][IO.Directory]::CreateDirectory("$rsT-cible")
    [IO.File]::WriteAllText("$rsT\a\b\f.txt", 'x'); [IO.File]::WriteAllText("$rsT-cible\garder.txt", 'x')
    $null = & cmd.exe /c mklink /J "$rsT\a\lien" "$rsT-cible" 2>&1
    $re = Get-ResetEntry $rsT
    Test-Eq 'I-14 : fichiers sous le dossier listés'    (@($re.Files | ForEach-Object { $_.Name }) -join ',') 'f.txt'
    Test-Eq 'I-14 : jonction ni listée ni suivie'       (@($re.Dirs | Where-Object { $_.Name -eq 'lien' }).Count) 0
} finally { try { [IO.Directory]::Delete("$rsT\a\lien") } catch { $null = $_ }; Remove-Item -LiteralPath $rsT, "$rsT-cible" -Recurse -Force -ErrorAction SilentlyContinue }
# contrôles statiques des corrections du lot
$dupS = [IO.File]::ReadAllText((Join-Path $root 'src\82b-doublons.ps1'), $utf8)
Test-Eq 'D-05 : fichier gardé revérifié avant suppression' ($dupS -match '\$q\.NoKeep \+= \$f\.P' -and (Get-SrcFunctionText 'Remove-DupSelection') -match 'K = @\(\$t\.G\.Files') $true
$dupN = [IO.File]::ReadAllText((Join-Path $root 'native\AnalyseDisque.cs'), $utf8)
Test-Eq 'D-07 : empreintes lues jusqu''au bout'         ($dupN -match 'got != len' -and $dupN -match 'lecture incomplète' -and $dupS -notmatch 'MD5') $true
Test-Eq 'D-06 : dossier illisible noté, parcours continué' ($dupN -match 'errs\["e" \+ e\]' -and $dupS -match '\[_OlivM\.DupFind\]::List\(\$q') $true
Test-Eq 'Doublons : libellé exact (plus « octet par octet »)' ($dupS -notmatch 'octet par octet' -and $dupS -match 'SHA-256') $true
# recherche réelle : copie identique trouvée ; lien physique, fin différente et milieu différent écartés
if (Test-NativeType 'DupFind' 'Fichiers en double natifs') {
    $dd = Join-Path ([IO.Path]::GetTempPath()) ('olivm-dup-' + [guid]::NewGuid().ToString('N'))
    try {
        [void][IO.Directory]::CreateDirectory("$dd\sous")
        $bytes = New-Object byte[] 200000; (New-Object Random 7).NextBytes($bytes)
        [IO.File]::WriteAllBytes("$dd\a.bin", $bytes); [IO.File]::WriteAllBytes("$dd\sous\b.bin", $bytes)
        $c = $bytes.Clone(); $c[100000] = [byte](($c[100000] + 1) % 256); [IO.File]::WriteAllBytes("$dd\c.bin", $c)
        $e = $bytes.Clone(); $e[199999] = [byte](($e[199999] + 1) % 256); [IO.File]::WriteAllBytes("$dd\e.bin", $e)
        $hl = $true; try { $null = New-Item -ItemType HardLink -Path "$dd\h.bin" -Value "$dd\a.bin" -ErrorAction Stop } catch { $hl = $false }
        $dsText = [regex]::Match($dupS, "(?s)\`$DupScanScript = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
        $dupSyncOld = $Sync; $Sync = @{ Dup = [hashtable]::Synchronized(@{ Root = $dd; Min = [long]1; Ext = $null; Phase = ''; Cancel = $false; Done = $false; Groups = @(); Files = 0; Errs = [hashtable]::Synchronized(@{}) }) }
        & ([scriptblock]::Create($dsText))
        $g = @($Sync.Dup.Groups)
        Test-Eq 'Doublons : un seul groupe de 2 fichiers'   ('{0}|{1}' -f $g.Count, $(if ($g.Count) { @($g[0].Files).Count })) '1|2'
        Test-Eq 'Doublons : fichiers parcourus'             $Sync.Dup.Files $(if ($hl) { 5 } else { 4 })
        Test-Eq 'Doublons : copie du sous-dossier trouvée'  (@($g[0].Files | Where-Object { $_.P -like '*\sous\b.bin' }).Count) 1
        if ($hl) { Test-Eq 'Doublons : lien physique non compté' ([_OlivM.DupFind]::FileId("$dd\a.bin") -eq [_OlivM.DupFind]::FileId("$dd\h.bin")) $true }
        Test-Eq 'Doublons : empreinte de plage'             ([_OlivM.DupFind]::Hash("$dd\a.bin", 0, 65536, $null) -eq [_OlivM.DupFind]::Hash("$dd\e.bin", 0, 65536, $null)) $true
        $tr = 'aucune'; try { [void][_OlivM.DupFind]::Hash("$dd\a.bin", 199990, 65536, $null) } catch { $tr = 'refusée' }
        Test-Eq 'Doublons : lecture incomplète refusée'     $tr 'refusée'
    } finally { $Sync = $dupSyncOld; try { [IO.Directory]::Delete($dd, $true) } catch { $null = $_ } }
}
Test-Eq 'D-03 : zoom des lignes ajoutées'               ((Get-SrcFunctionText 'Update-DupRowZoom') -match 'Update-WinTextZoom' -and $code -match 'Doublons = \{ @\(\$DupUI\.ListScroll') $true
Test-Eq 'D-13 : administrateurs lus par ADSI'           ((Get-SrcFunctionText 'Invoke-AccAction') -match 'Get-LocalAdminSid' -and (Get-SrcFunctionText 'Invoke-AccAction') -notmatch '(?m)^\s*[^#\s][^#]*Get-LocalGroupMember') $true
Test-Eq 'D-14 : valeur non reprise hors listes'         ((Get-SrcFunctionText 'Save-EnvBackup') -match 'if \(Test-EnvList \$Var\)') $true
Test-Eq 'D-25 / E-16 : caches écrits par fichier temporaire' ((Get-SrcFunctionText 'Save-ListCache') -match 'Write-FileAtomic' -and $code -match "constructeur\.json'; \`$ot = \`$of \+ '\.tmp'") $true
Test-Eq 'E-17 : TLS 1.2 ajouté, jamais imposé seul'     ($code -notmatch 'SecurityProtocol = \[Net\.SecurityProtocolType\]::Tls12') $true
# fonctions du worker : dans une chaîne ici-même, absentes de l'arbre du script principal (texte jusqu'à la fonction suivante)
Test-Eq 'F-07 : raccourci copié par handle'             ((Get-WorkerFunctionText 'Add-PortableShortcut') -match 'SafeFs\]::CopyFile' -and (Get-WorkerFunctionText 'Add-PortableShortcut') -notmatch 'CreateDirectory') $true
Test-Eq 'F-03 : événement du service demandé'           ((Get-WorkerFunctionText 'Get-ServiceFailText') -match '-match \$pat' -and (Get-WorkerFunctionText 'Get-ServiceFailText') -notmatch "'wuauserv\|Windows Update'") $true
Test-Eq 'H-05 : barre désabonnée au déchargement'       ((Get-SrcFunctionText 'Register-IdleBar') -match 'Add_Unloaded' -and (Get-SrcFunctionText 'Register-IdleBar') -match 'RemoveValueChanged') $true
Test-Eq 'H-07 : case décochée gardée'                   ((Get-SrcFunctionText 'Update-CfgManualRow') -match 'elseif \(-not \$was\)') $true
Test-Eq 'I-02 : écart non tranché, référence gardée'    ((Get-SrcFunctionText 'Save-TweakReference') -match '\$old\.ContainsKey\(\$id\)') $true
$tabL = Get-SrcValue 'TabLabels'; $navI = Get-SrcValue 'CardPages'
Test-Eq 'I-04 : noms d''onglets cohérents'              (@($navI.Keys | Where-Object { $tabL.Contains($_) -and $tabL[$_] -ne $navI[$_] }).Count) 0
Test-Eq 'I-10 : icône des résultats Périphériques'      ($code -match '\$glyph = @\{[^}]*Hw = 0xE772') $true
Test-Eq 'I-16 : suppression refusée signalée'           ((Get-SrcFunctionText 'Set-AutoStart') -match 'catch \{ if \(Get-AutoStartTask\) \{ throw \} \}') $true
Test-Eq 'A-07 : taille relue au changement de format'   ($natCam -match 'static bool Size\(' -and $natCam -match 'sf & 0x20') $true
Test-Eq 'C-03 : repli IChannelAudioVolume'              ($natSon -match 'IChannelAudioVolume' -and $natSon -match '1C158861-B533-4B30-B1CF-E853E51C59B8') $true
# A-18 / C-25 : code natif mort retiré (classe Bt, compteur HardLinks, lecture NoFx des effets audio)
$natAll = (@(Get-ChildItem -LiteralPath (Join-Path $root 'native') -Filter '*.cs' | ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) }) -join "`n")
Test-Eq 'A-18 : classe Bt, HardLinks et NoFx retirés'   ($natAll -cnotmatch 'class Bt\b|HardLinks|NoFx' -and $code -cnotmatch '\bNoFx\b') $true
Test-Eq 'A-18 : membres internes non publics'           ($natAll -cnotmatch 'public static (long ReadSmn|readonly int\[\] Scales|string Describe|string Long)\b') $true
Test-Eq 'B-23 / E-21 : champs jamais lus retirés'       ($code -cnotmatch 'InfoUI\.(DiskPanel|TempCard|DiagTitle|DiskSig|StorGroups|StorSel)\b|SoftUI\.(Stale|CardText|RunStop)\b|SoftUI\.Sel = |Stop-SoftUpgrade') $true
Test-Eq 'Inventaire K : copie de carte commune'         ($code -cnotmatch '\[Windows\.Clipboard\]::SetText\(\$sb' -and $code -cmatch 'Invoke-CopyButton \$s \$sb\.ToString\(\)\.Trim\(\)') $true
# 1.21.39 : composants communs (chevron de dépliant, textes d'information, cases, boutons radio, interrupteurs)
Import-SrcFunction Get-FoldGlyph
Test-Eq 'Chevron : replié vers la droite'               ([int][char](Get-FoldGlyph $false)) 0xE76C
Test-Eq 'Chevron : déplié vers le bas'                  ([int][char](Get-FoldGlyph $true)) 0xE70D
$codeNc = (@($code -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n")
Test-Eq 'Chevron : plus de triangles ni de flèches haut / bas faits main' ($codeNc -cnotmatch '0x25B8|\(\$Fold\.Open\) \{ 0xE70E|\(\$o\) \{ 0xE70E|\(\$open\) \{ 0xE70D \}') $true
$ckMade = @([regex]::Matches($codeNc, '\[Windows\.Controls\.(CheckBox|RadioButton|Expander)\]::new\(\)') | ForEach-Object { $_.Value })
Test-Eq 'Cases, radios, dépliants : créés par les helpers seulement' $ckMade.Count 4
Test-Eq 'Helpers : New-CheckBox, New-RadioButton, New-Toggle, New-HoverCheck' ((Get-SrcFunctionText 'New-CheckBox') -match 'TaskCheck' -and (Get-SrcFunctionText 'New-RadioButton') -match 'TaskRadio' -and $code -match 'x:Key="TaskRadio"') $true
Test-Eq 'Avertissements de carte : New-NoteText'        ($codeNc -cnotmatch '\$w\.SetResourceReference\(\[Windows\.Controls\.TextBlock\]::ForegroundProperty, ''WarnFgBrush''\)|\$warn\.SetResourceReference') $true
Test-Eq 'Texte muet : pas de taille 12 redondante'      ($codeNc -cnotmatch "'Muted'\)?; *\`$\w+(\.\w+)?\.FontSize = 12;") $true
# D-24 / E-20 / I-22 : composants communs définis dans les fichiers de base (0x à 3x), avant les onglets qui les utilisent
$baseFn = 'New-PickBox', 'Set-PickBoxValue', 'Show-PickMenu', 'Get-PickLabel', 'New-ToolRow', 'New-ToolIconButton', 'New-ToolButton', 'New-ToolBar', 'New-ToolTextBox', 'Select-Folder', 'Get-JobProgress', 'Add-StateLine', 'Get-InstallLabel', 'Show-CopyFeedback', 'Read-ListCache', 'Save-ListCache', 'Merge-ListData', 'Set-ListHeader', 'Set-ListOrder', 'New-SvcCol', 'Format-TskDate', 'Get-Plural'
$fnFile = @{}
foreach ($sf in Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter '*.ps1') { foreach ($mm in [regex]::Matches([IO.File]::ReadAllText($sf.FullName, $utf8), '(?m)^function ([\w-]+)')) { $fnFile[$mm.Groups[1].Value] = $sf.Name } }
Test-Eq 'D-24 : composants communs dans les fichiers de base' (@($baseFn | Where-Object { "$($fnFile[$_])" -notmatch '^[0-3]\d' }) -join ', ') ''
Test-Eq 'Couleurs : ligne « À appliquer » et texte sur accent en ressources' ($codeNc -cnotmatch "New-Brush '#2ED97706'|if \(\`$sel\) \{ \`$(n|pt)\.Foreground = \[Windows\.Media\.Brushes\]::White" -and (Get-SrcValue 'Themes').Dark.StagedRowBrush -eq (Get-SrcValue 'Themes').Light.StagedRowBrush) $true
Test-Eq 'Accords : Doublons, portable, processus arrêtés' ($codeNc -cnotmatch 'fichier\(s\) cochés|fichier\(s\) en double|fichier\(s\) à la corbeille|lancée\(s\)|processus arrêté\(s\)') $true

# ---- 2.0 bêta 2 : uniformisation des pages
$sx = @{}; foreach ($f in '40-reglages', '70-accueil', '87a-logiciels', '52-constructeur', '86-evenements', '87b-logiciels-vue') { $sx[$f] = [IO.File]::ReadAllText((Join-Path $root "src\$f.ps1"), $utf8) }
Test-Eq '2.0 : choix aux libellés longs réduits à la valeur en vigueur' ((Get-SrcFunctionText 'Set-RowDisplay') -match 'Measure-Object -Sum\)\.Sum -gt 30') $true
Test-Eq '2.0 : Accueil, courbe sous la valeur (plus de chevauchement avec le détail)' ($sx['70-accueil'] -match '\[void\]\$sp\.Children\.Add\(\$val\)\r?\n\s+\$cv = \[Windows\.Controls\.Canvas\]::new\(\)' -and $sx['70-accueil'] -notmatch 'SetColumn\(\$det, 4\)') $true
Test-Eq '2.0 : NuGet chargé dans la session (logiciels, constructeur)' ($sx['87a-logiciels'] -match 'Import-PackageProvider -Name NuGet' -and $sx['52-constructeur'] -match 'Import-PackageProvider -Name NuGet') $true
Test-Eq '2.0 : erreur technique de l''inventaire au fichier seulement' ($sx['87a-logiciels'] -match '\$r\.ErrorDetail = ' -and $sx['87a-logiciels'] -match 'Write-FileLog "Inventaire des logiciels, détail') $true
Test-Eq '2.0 : Échap efface toute recherche (gestionnaire commun)' ($sx['86-evenements'] -match 'RegisterClassHandler\(\[Windows\.Controls\.TextBox\]' -and (Get-SrcFunctionText 'Test-SearchField') -match "-ne 'GlobalSearch'") $true
Test-Eq '2.0 : en-tête Logiciels plus court que sa colonne' ($sx['87b-logiciels-vue'] -notmatch 'VERSION, ÉDITEUR, DATE') $true
Test-Eq '2.0 : Réseau, colonne de gauche proportionnelle' ($x8 -match '<ColumnDefinition Width="\*" MinWidth="380" MaxWidth="600"/>' -and $x8 -notmatch '<ColumnDefinition Width="400"/>') $true
Test-Eq '2.0 : boutons et champs à 32 px (plus de 30 / 34 / 36 dans le XAML principal)' (([regex]::Matches($x8, '<(Button|ComboBox)[^>]*\sHeight="(30|34|36)"')).Count -le 5) $true
# 2.0 bêta 3 : élément d'interface ajouté sans avoir été créé (Paramètres de la bêta 2 : ligne du libellé perdue, page
# inutilisable) ; toute variable passée à Children.Add doit être affectée dans la fonction (paramètre, boucle, affectation)
$unset = @()
foreach ($f in Get-ChildItem (Join-Path $root 'src\*.ps1')) {
    $ast = [Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
    foreach ($fn in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
        $set = @{}
        # un seul parcours de la fonction, éléments triés ensuite (avant : quatre parcours, 23 s)
        $el = @($fn.FindAll({ $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -or $args[0] -is [Management.Automation.Language.ForEachStatementAst] -or $args[0] -is [Management.Automation.Language.ParameterAst] -or $args[0] -is [Management.Automation.Language.InvokeMemberExpressionAst] }, $true))
        foreach ($a in $el) { if ($a -isnot [Management.Automation.Language.AssignmentStatementAst]) { continue }; foreach ($v in $a.Left.FindAll({ $args[0] -is [Management.Automation.Language.VariableExpressionAst] }, $true)) { $set[($v.VariablePath.UserPath -replace '^\w+:', '').ToLower()] = 1 } }
        foreach ($fe in $el) { if ($fe -isnot [Management.Automation.Language.ForEachStatementAst]) { continue }; $set[$fe.Variable.VariablePath.UserPath.ToLower()] = 1 }
        foreach ($p in $el) { if ($p -isnot [Management.Automation.Language.ParameterAst]) { continue }; $set[$p.Name.VariablePath.UserPath.ToLower()] = 1 }
        foreach ($m in $el) {
            if ($m -isnot [Management.Automation.Language.InvokeMemberExpressionAst] -or "$($m.Member)" -ne 'Add' -or "$($m.Expression)" -notmatch '\.Children$') { continue }
            foreach ($x in $m.Arguments) { if ($x -is [Management.Automation.Language.VariableExpressionAst]) { $n = ($x.VariablePath.UserPath -replace '^\w+:', '').ToLower(); if (-not $set[$n] -and $n -notin '_', 'this', 'args') { $unset += "$($fn.Name) `$$n" } } }
        }
    }
}
Test-Eq '2.0 : aucun élément d''interface ajouté sans avoir été créé' ($unset -join ', ') ''
Test-Eq '2.0 : Paramètres, libellé des rubriques créé' ((Get-SrcFunctionText 'Set-SettingsLayout') -match '\$tx = New-Text \$\(if \(\$sec\.N\)') $true

# 2.0.0-beta.4 : tableau de bord, légende des pastilles, nettoyage en un clic
Test-Eq '2.0 b11 : légende des pastilles dans le bilan, plus dans le pied' ($x8 -notmatch 'x:Name="RecLegend"' -and (Get-SrcFunctionText 'New-RecSummary') -match 'Selon l''''usage') $true
Test-Eq '2.0 : bouton Nettoyer de la carte Nettoyage' ($x8 -match 'x:Name="CleanQuick"' -and $code -match '\$Ui\.CleanQuick\.Add_Click\(\{ try \{ Invoke-OvClean') $true
Test-Eq '2.0 : « Immédiatement » omis sous le libellé' ((Get-SrcFunctionText 'Update-RowMeta') -match '\$R\.Effect -eq ''I''') $true
# 2.0.0-beta.5 : $null affecté à une propriété texte WPF = chaîne vide (SharedSizeGroup : plantage au démarrage)
Test-Eq '2.0 : jamais SharedSizeGroup = $null (ClearValue)' ($code -match '\.SharedSizeGroup = \$null') $false
Test-Eq '2.0 : version installée dans l''en-tête' ($x8 -match 'x:Name="HeadVersionText"' -and $code -match '\$Ui\.HeadVersionText\.Text = \$AppVersionLabel') $true
Test-Eq '2.0 : filtres Services et Tâches en sélecteur segmenté' (([regex]::Matches($x8, 'x:Name="(Svc|Tsk)F(All|Ms|Other)" Style="\{StaticResource SegBtn\}"')).Count) 6
# 2.0.0-beta.6 : fiche Ce PC, tuiles Matériel (lignes d'origine masquées gardées pour la copie)
Test-Eq '2.0 : fiche Ce PC et tuiles Matériel' ((Get-SrcFunctionText 'Initialize-InfoPage') -match 'New-PcHero' -and (Get-SrcFunctionText 'Initialize-InfoPage') -match 'New-SpecTile') $true
$accSrc = Get-SrcFunctionText 'Initialize-InfoPage'
Test-Eq 'Matériel : tuiles N° de série et BIOS, détail mémoire dans sa tuile' ($accSrc -match "@\('N° de série', 0x[0-9A-F]+\), @\('BIOS / UEFI'" -and $accSrc -match "\.Body\.Children\.Add\(\`$InfoUI\.RamPanel\)" -and $accSrc -notmatch 'UniformGrid') $true
Test-Eq 'Matériel : valeurs des tuiles copiables' ((Get-SrcFunctionText 'New-SpecTile') -match "\`$val = New-SelText" -and (Get-SrcFunctionText 'New-SpecTile') -match 'TextBox\]::TextProperty') $true
Test-Eq 'Antivirus : noms alignés (bloc à gauche)'  ((Get-SrcFunctionText 'Add-AvScanMenu') -match "\`$V\.Uid = 'block'" -and (Get-SrcFunctionText 'Set-TileInline') -match "'block'") $true
Test-Eq '2.0 : copie des lignes de données masquées' ((Get-SrcFunctionText 'Add-InfoLine') -match '-ne ''kvdata''') $true
# 2.0.0-beta.7 : tuiles d'état (Sécurité, Connexion, Imprimantes)
Test-Eq '2.0 : tuiles d''état dans Sécurité, Connexion, Imprimantes' ((Get-SrcFunctionText 'Show-DiagResult') -match 'Add-TileKV' -and (Get-SrcFunctionText 'Update-Printer') -match 'Add-TileKV') $true
Test-Eq '2.0 : copie d''une tuile (grille dans le DockPanel)' ((Get-SrcFunctionText 'Add-InfoLine') -match 'DockPanel') $true
# 2.0 bêta 8 : Accueil de la maquette
Import-SrcFunction Get-RingPath, Get-DiskBusy, Test-OvFixable
Test-Eq '2.0 b8 : anneau, demi-cercle'              (Get-RingPath 0.5 48 43.5) 'M 48,4.5 A 43.5,43.5 0 0 1 48,91.5'
Test-Eq '2.0 b8 : anneau, quart (sens horaire)'     (Get-RingPath 0.25 48 43.5) 'M 48,4.5 A 43.5,43.5 0 0 1 91.5,48'
Test-Eq '2.0 b8 : anneau, plus de la moitié'        ((Get-RingPath 0.75 48 43.5) -like '* 0 1 1 4.5,48') $true
Test-Eq '2.0 b8 : anneau, cercle complet en 2 arcs' ([regex]::Matches((Get-RingPath 1 48 43.5), ' A ').Count) 2
Test-Eq '2.0 b8 : anneau vide'                      (Get-RingPath 0 48 43.5) ''
Test-Eq '2.0 b8 : disque occupé à moitié'           (Get-DiskBusy @(0, 0, 0, 100, 1000) @(10, 20, 0, 150, 1100)) 50
Test-Eq '2.0 b8 : disque le plus occupé retenu'     (Get-DiskBusy @(0, 0, 0, 0, 0, 1, 0, 0) @(0, 0, 0, 90, 100, 1, 20, 100)) 80
Test-Eq '2.0 b8 : disque apparu ignoré'             (Get-DiskBusy @(0, 0, 0, 0, 0) @(0, 0, 1, 0, 100)) 0
Test-Eq '2.0 b8 : Tout corriger, besoin à traiter'  (Test-OvFixable 'Clean' @{ Lvl = 'warn'; On = $true; Btn = 'Nettoyer' }) $true
Test-Eq '2.0 b8 : Tout corriger, pas une recherche' (Test-OvFixable 'Wu' @{ Lvl = 'warn'; On = $true; Btn = 'Rechercher' }) $false
Test-Eq '2.0 b8 : Tout corriger, état du poste exclu' (Test-OvFixable 'State' @{ Lvl = 'warn'; On = $true; Btn = 'Nettoyer' }) $false
Test-Eq '2.0 b8 : Tout corriger, action indisponible' (Test-OvFixable 'Perf' @{ Lvl = 'warn'; On = $false; Btn = 'Optimiser' }) $false
Test-Eq '2.0 b8 : en-tête de l''Accueil hors cartes'  ($code -match 'Tag="nocard"' -and $code -match '"\$\(\$Root\.Tag\)" -eq ''nocard''\) \{ return \}' -and $code -match '\$root\.Tag = ''nocard''') $true
Test-Eq '2.0 b8 : carte Mises à jour reprise'       ($code -match '@\{ Old = ''Info\|Mises à jour Windows''; New = ''Info\|Mises à jour'' \}') $true
Test-Eq '2.0 b8 : relevé des disques hors du temps noyau' ($sx['70-accueil'] -match '\$dsk = \[_OlivM\.Perf\]::Disk\(\)' -and $sx['70-accueil'] -notmatch '\$dk = \[_OlivM\.Perf\]::Disk') $true
Import-SrcFunction Test-TileInline
Test-Eq '2.0 b9 : Sécurité, valeur à droite si la place suffit' (Test-TileInline 420 $true) $true
Test-Eq '2.0 b9 : Sécurité, valeur dessous si colonne étroite' (Test-TileInline 300 $true) $false
Test-Eq '2.0 b9 : Sécurité, sans bouton, seuil plus bas'     (Test-TileInline 300 $false) $true
Test-Eq '2.0 b8 : couleurs des courbes, 2 thèmes'   (@($th8.Dark.MemChartBrush, $th8.Light.MemChartBrush, $th8.Dark.DiskChartBrush, $th8.Light.DiskChartBrush) -notcontains $null) $true
# 2.0 b10 : page Maintenance selon la maquette (barres de taille, tuiles de réparation, dépannage en grille, pastilles de date)
Import-SrcFunction Get-CleanBarWidth, Get-FixColumn, Format-OvAge, Format-LastChip
Test-Eq '2.0 b10 : barre du plus gros élément pleine'          (Get-CleanBarWidth 400MB 400MB 80) ([double]80)
Test-Eq '2.0 b10 : barre d''un petit élément visible (3 %)'     (Get-CleanBarWidth 1KB 400MB 80) ([double]2.4)
Test-Eq '2.0 b10 : pas de barre pour un élément vide'           (Get-CleanBarWidth 0 400MB 80) ([double]0)
Test-Eq '2.0 b10 : dépannage, 1 colonne en fenêtre étroite'     (Get-FixColumn 400) 1
Test-Eq '2.0 b10 : dépannage, 3 colonnes à 1000 px'             (Get-FixColumn 1000) 3
Test-Eq '2.0 b10 : dépannage, 4 colonnes au plus'               (Get-FixColumn 3000) 4
Test-Eq '2.0 b10 : pastille « jamais lancé »'                   (Format-LastChip $null) 'jamais lancé'
Test-Eq '2.0 b10 : pastille « aucun rapport »'                  (Format-LastChip $null '' 'aucun rapport') 'aucun rapport'
Test-Eq '2.0 b10 : pastille avec état'                          (Format-LastChip ([DateTime]::Now.AddMinutes(-5)) 'interrompu') 'il y a 5 min · interrompu'
$mx = [regex]::Match($x8, '(?s)<Grid x:Name="PageMaint".*?<Grid x:Name="PagePerf"').Value
Test-Eq '2.0.9 : 8 cartes de dépannage (connexion réunie)'      ([regex]::Matches($mx, 'Style="\{StaticResource FixCard\}"').Count) 8
Test-Eq '2.0 b10 : chaque dépannage a état, bouton et date'     (@('WuReset','NetCheck','NetReset','StoreReset','GpuReset','SpoolReset','TimeSync','GpForce','AadReset') | Where-Object { $mx -notmatch "x:Name=""${_}Status""" -or $mx -notmatch "x:Name=""${_}Btn""" -or $mx -notmatch "x:Name=""${_}Last""" }).Count 0
Test-Eq '2.0 b10 : en-tête de page Maintenance hors cartes'     ($mx -match '<DockPanel x:Name="MaintHead" Margin="0,0,0,16" Tag="nocard">') $true
Test-Eq '2.0 b10 : titre Nettoyage avant les boutons (clé de carte)' ($mx -match '(?s)Text="Nettoyage" Style="\{StaticResource Section\}".*?x:Name="CleanScanText"') $true
Test-Eq '2.0 b10 : mise en page sur MaintGrid, lignes auto'     ((Get-SrcFunctionText 'Update-Responsive') -match 'Set-TwoCol \$Ui\.MaintGrid \$Ui\.MaintLeft \$Ui\.MaintRight 0 \$one \$false') $true
Test-Eq '2.0 b10 : Installation propre en bas de page'          ((Get-SrcFunctionText 'New-InstallCard') -match '\$Ui\.MaintFoot\.Children\.Add') $true
Test-Eq '2.0 b10 : cartes renommées reprises'                   ($code -match "Old = 'Maint\|Réparation'; New = 'Maint\|Réparation de Windows'" -and $code -match "Old = 'Maint\|Dépannage'; New = 'Maint\|Dépannage express'") $true
Test-Eq '2.0 b36 : Nettoyer la sélection, bouton du bas seul'   ($x8 -notmatch 'CleanSelBtn' -and $code -notmatch 'CleanSelBtn') $true
# 2.0 b11 : onglets de réglages selon la maquette (bilan, filtres, moment d'effet sous le libellé, point de restauration)
Import-SrcFunction Format-RecSummary, Test-RecRowShown
Test-Eq '2.0 b11 : bilan « 6 sur 9 »'                         (Format-RecSummary 6 9) '6 sur 9'
Test-Eq '2.0 b11 : bilan vide sans réglage lu'                  (Format-RecSummary 0 0) ''
$rw1 = @{ Staged = $null }; $rw2 = @{ Staged = $true }
Test-Eq '2.0 b11 : filtre Tous garde tout'                      (Test-RecRowShown $rw1 'Tous' @()) $true
Test-Eq '2.0 b36 : filtre À appliquer, ligne à appliquer'       (Test-RecRowShown $rw2 'À appliquer' @()) $true
Test-Eq '2.0 b36 : filtre À appliquer, ligne inchangée masquée' (Test-RecRowShown $rw1 'À appliquer' @()) $false
Test-Eq '2.0 b11 : filtre À revoir, ligne à changer'            (Test-RecRowShown $rw1 'À revoir' @(@{ Row = $rw1 })) $true
Test-Eq '2.0 b11 : filtre À revoir, ligne déjà conseillée'      (Test-RecRowShown $rw2 'À revoir' @(@{ Row = $rw1 })) $false
Test-Eq '2.0 b11 : en-têtes de page Système, Sécurité, Personnalisation' (@('Système', 'Sécurité', 'Personnalisation') | Where-Object { $x8 -notmatch ('<TextBlock Text="{0}" FontSize="24" FontWeight="SemiBold"/>' -f $_) }).Count 0
Test-Eq '2.0 b11 : bilans posés dans PerfTop, SecuTop, PersoTop' ($x8 -match 'x:Name="PerfTop" Tag="nocard"' -and $x8 -match 'x:Name="SecuTop" Tag="nocard"' -and $x8 -match 'x:Name="PersoTop" Tag="nocard"' -and (Get-SrcFunctionText 'New-RecSummary') -match '\$Ui\["\$\{Page\}Top"\]') $true
Test-Eq '2.0 b11 : moment d''effet sous le libellé, plus de colonne' ((Get-SrcFunctionText 'New-SettingRow') -match 'EffText = \$et' -and (Get-SrcFunctionText 'Add-EffectHeader') -notmatch 'New-Text ''Prend effet''') $true
Test-Eq '2.0 b11 : point de restauration en pastille'           ($x8 -match 'x:Name="RestorePill"' -and (Get-SrcFunctionText 'Update-RestoreLast') -match 'RestorePill') $true
Test-Eq '2.0 b11 : bilan recalculé avec le bouton Appliquer'    ((Get-SrcFunctionText 'Update-ApplyButton') -match 'Request-RecSummary' -and (Get-SrcFunctionText 'Request-RecSummary') -match 'Update-RecSummary') $true
# 2.0 b12 : Périphériques, Applications, Services et Réseau selon la maquette
Test-Eq '2.0 b12 : en-têtes des 4 pages'                       ($x8 -match 'Text="Périphériques" FontSize="24"' -and $x8 -match 'Text="Applications" FontSize="24"' -and $x8 -match 'Text="Services et tâches" FontSize="24"' -and $x8 -match 'Text="Réseau" FontSize="24"') $true
Test-Eq '2.0 b12 : Écrans pleine largeur (cadre hors colonnes)' ((Get-SrcFunctionText 'New-ScreenCard') -match '\$Ui\.HwWide\.Child = ' -and $x8 -match 'x:Name="HwWide"') $true
Test-Eq '2.0 b12 : Écrans en 2 colonnes, empilées si étroit'    ((Get-SrcFunctionText 'Set-ScreenSplit') -match 'SetRow' -and (Get-SrcFunctionText 'Update-ScreenCard') -match 'Set-ScreenSplit') $true
Test-Eq '2.0 b12 : tests de périphériques en tuiles'           ((Get-SrcFunctionText 'New-TestCard') -match 'UniformGrid' -and (Get-SrcFunctionText 'New-TestCard') -match 'Show-PadTest') $true
Test-Eq '2.0 b12 : onglets segmentés Applications et Services' ($x8 -match 'x:Name="AppsModeUpd" Style="\{StaticResource SegBtn\}"' -and $x8 -match 'x:Name="SvcModeSvc" Style="\{StaticResource SegBtn\}"' -and $x8 -match 'x:Name="ShellPs" Style="\{StaticResource SegBtn\}"') $true
Test-Eq '2.0 b12 : carte Connexion, outils réseau en tuiles'   ((Get-SrcFunctionText 'Move-NetRepairRow') -match "New-Card 'Connexion'" -and $code -match "New-NetCard 'Configuration et outils'" -and (Get-SrcFunctionText 'New-NetTile') -match 'Muted') $true
Test-Eq '2.0 b12 : renommages de cartes gardent leur état'     ($code -match "Old = 'Hw\|Tests'; New = 'Hw\|Tester un périphérique'" -and $code -match "Old = 'Net\|Dépannage de la connexion'; New = 'Net\|Connexion'") $true
Import-SrcFunction 'Get-ListHeadRight'
Test-Eq '2.0 b12 : en-tête des listes, zone vide : marge normale' (Get-ListHeadRight 1200 0) 10
Test-Eq '2.0 b12 : en-tête des listes, barre de défilement 17 px' (Get-ListHeadRight 1200 1183) 27
Test-Eq '2.0 b12 : en-tête des listes, marge plafonnée'          (Get-ListHeadRight 1200 300) 50
# 2.0 b13 : bandeaux du haut, doublon redémarrage, alerte BitLocker ignorable, aimant des écrans
Import-SrcFunction Format-ErrorText, Format-PendingTitle, Get-ScreenMagnet, Get-DiagIgnoreKey, Set-DiagIgnoreList
$HresultText = @{ '8024402C' = 'serveur de mises à jour injoignable (pas de connexion Internet ou proxy)' }
Test-Eq '2.0 b13 : erreur HRESULT traduite'         (Format-ErrorText 'Mises à jour constructeur : Exception from HRESULT: 0x8024402C') 'Mises à jour constructeur : serveur de mises à jour injoignable (pas de connexion Internet ou proxy) (code 0x8024402C)'
Test-Eq '2.0 b13 : erreur HRESULT inconnue'         (Format-ErrorText 'Lecture (Exception from HRESULT: 0x80001234)') 'Lecture : erreur Windows (code 0x80001234)'
Test-Eq '2.0 b13 : erreur sans code inchangée'      (Format-ErrorText 'Disque illisible') 'Disque illisible'
Test-Eq '2.0 b13 : titre redémarrage du poste'      (Format-PendingTitle 1 0 2) 'Redémarrage du poste nécessaire pour 3 réglages'
Test-Eq '2.0 b13 : titre Explorateur seul'          (Format-PendingTitle 1 0 0) 'Redémarrage de l''Explorateur nécessaire pour 1 réglage'
$mg = Get-ScreenMagnet 1925 14 1920 1080 @(@{ X = 0; Y = 0; W = 1920; H = 1080 }) 20
Test-Eq '2.0 b13 : aimant, bords alignés'           ('{0},{1},{2},{3}' -f $mg.X, $mg.Y, $mg.GX, $mg.GY) '1920,0,1920,0'
$mg = Get-ScreenMagnet 1960 300 1920 1080 @(@{ X = 0; Y = 0; W = 1920; H = 1080 }) 20
Test-Eq '2.0 b13 : aimant, trop loin : rien'        ('{0},{1},{2}' -f $mg.X, $mg.Y, [bool]($null -eq $mg.GX)) '1960,300,True'
$mg = Get-ScreenMagnet 1920 170 1280 720 @(@{ X = 0; Y = 0; W = 1920; H = 1080 }) 20
Test-Eq '2.0 b13 : aimant, milieux alignés'         $mg.Y 180
$di = @(@{ K = 'BitLocker (C:)'; V = 'désactivé'; B = 'WarnFgBrush'; X = 'off' }, @{ K = 'Pare-feu'; V = 'désactivé'; B = 'ErrFgBrush' })
Set-DiagIgnoreList $di @('BitLocker (C:)|off')
Test-Eq '2.0 b13 : BitLocker désactivé ignoré'      ('{0}|{1}|{2}' -f $di[0].B, $di[0].V, $di[1].B) 'MutedBrush|désactivé  ·  alerte ignorée|ErrFgBrush'
Set-DiagIgnoreList $di @()
Test-Eq '2.0 b13 : alerte rétablie'                 ('{0}|{1}' -f $di[0].B, $di[0].V) 'WarnFgBrush|désactivé'
Set-DiagIgnoreList $di @('BitLocker (C:)|suspended')
Test-Eq '2.0 b13 : autre état BitLocker : alerte'   $di[0].B 'WarnFgBrush'
Test-Eq '2.0 b13 : redémarrage hors cartes Accueil' ((Get-SrcFunctionText 'Get-OvState') -notmatch "'redémarrage en attente'" -and (Get-SrcFunctionText 'Get-OvState') -notmatch "Main = 'Redémarrage requis'") $true
Test-Eq '2.0 b13 : bandeaux sur un seul modèle'     ((Get-SrcFunctionText 'Show-ErrorBanner') -match 'New-NoticeRow' -and (Get-SrcFunctionText 'Update-SoftUpdBanner') -match 'New-NoticeRow' -and $x8 -match 'x:Name="PendingTitle"') $true
Import-SrcFunction Get-RecLabel, Format-RowMeta
$tw = @{ Kind = 'Toggle' }; $twc = @{ Kind = 'Choice'; Options = @(@{ V = 'Always'; L = 'Toujours avertir' }, @{ V = 'Def'; L = 'Par défaut' }) }
$fm = Format-RowMeta 'Après déconnexion' 'V' $true $false $true $tw
Test-Eq '2.0 b13 : ligne de réglage, conseil affiché'     (($fm | ForEach-Object { $_[0] }) -join ' | ') 'Après déconnexion | À revoir · conseillé : désactivé'
Test-Eq '2.0 b13 : conseil en orange'                     $fm[1][1] 'WarnFgBrush'
$z = Format-RowMeta '' 'V' $true $false $false $tw
Test-Eq '2.0 b32 : comme conseillé : conseil en gris, avant de cliquer' ('{0}|{1}' -f $z[0][0], $z[0][1]) 'Conseillé : désactivé|'
$z = Format-RowMeta '' 'O' $true 'Always' 'Def' $twc
Test-Eq '2.0.9 : orange, valeur à envisager'              $z[0][0] 'Selon l''usage · à envisager : toujours avertir'
$z = Format-RowMeta 'Après redémarrage' 'O' $false $null $true $tw
Test-Eq '2.0.9 : orange sans valeur : selon l''usage'      ('{0}|{1}' -f $z[1][0], $z[1][1]) 'Selon l''usage|'
$z = Format-RowMeta '' 'R' $false $null $true $tw
Test-Eq '2.0 b32 : pastille rouge : prévenu avant de cliquer' $z[0][0] 'À ne changer que pour un besoin précis'
$z = Format-RowMeta '' '' $false $null $true $tw
Test-Eq '2.0 b32 : sans niveau : rien'                    @($z).Count 0
Test-Eq '2.0 b13 : pied des réglages : état et Annuler'   ($x8 -match 'x:Name="SelHint"' -and $x8 -match 'x:Name="UndoSelBtn"' -and $code -match '\$Ui\.UndoSelBtn\.Add_Click\(\{ Clear-StagedSelection -SettingsOnly \}\)') $true
Test-Eq '2.0 b13 : Accueil, réglages répartis par onglet' ((Get-SrcFunctionText 'Get-OvState') -match 'Group-Object \{ "\$\(\$_\.Row\.Tweak\.Page\)" \}') $true
# 2.0 b14 : fenêtres secondaires (espace disque, doublons, moniteur)
Import-SrcFunction Get-DriveFill, Get-MonGraphPoint
Test-Eq '2.0 b14 : jauge de volume'                 (Get-DriveFill 100 25) 0.75
Test-Eq '2.0 b14 : jauge de volume vide / inconnu'  ('{0},{1}' -f (Get-DriveFill 0 0), (Get-DriveFill 100 150)) '0,0'
$gp = Get-MonGraphPoint @(0, 100) 118 32 60 $false
Test-Eq '2.0 b14 : courbe, 2 points à droite'        ('{0}|{1:N0},{2:N0}|{3:N0},{4:N0}' -f $gp.Count, $gp[0].X, $gp[0].Y, $gp[1].X, $gp[1].Y) '2|116,31|118,1'
$gp = Get-MonGraphPoint @(50) 100 30 60 $true
Test-Eq '2.0 b14 : courbe fermée pour le remplissage' $gp.Count 3
Test-Eq '2.0 b14 : en-têtes des fenêtres'            ((Get-SrcFunctionText 'Show-SpaceAnalyzer') -match 'Text="Espace disque" FontSize="20"' -and (Get-SrcFunctionText 'Show-DupFinder') -match 'Text="Fichiers en double" FontSize="20"' -and $code -match 'Text="Moniteur de ressources" FontSize="20"') $true
Test-Eq '2.0 b14 : volumes en tuiles'                ((Get-SrcFunctionText 'Update-TreeDrive') -match 'New-DriveTile' -and (Get-SrcFunctionText 'Show-DupFinder') -match 'New-DriveTile') $true
Test-Eq '2.0 b14 : choix segmentés (Tag = on)'       ((Get-SrcFunctionText 'Update-DupChoice') -notmatch 'PrimaryBtn' -and (Get-SrcFunctionText 'Set-MonRate') -match "'on'") $true
Test-Eq '2.0 b14 : clé USB en 3 étapes, version segmentée' ((Get-SrcFunctionText 'Show-UsbDialog') -match 'x:Name="VerSeg"' -and (Get-SrcFunctionText 'Show-UsbDialog') -match 'Après l''installation' -and (Get-SrcFunctionText 'Show-UsbDialog') -match 'WarnBgBrush') $true
Test-Eq '2.0 b14 : inventaire attendu sans « recommencer »' ((Get-SrcFunctionText 'Show-CfgDialog') -match 'Wait-AppsInventory' -and $code -notmatch 'recommencer dans un instant') $true
Test-Eq '2.0 b14 : moniteur, tuiles de performances'   ((Get-SrcFunctionText 'Show-ResourceMonitor') -match 'New-MonPerfStrip' -and (Get-SrcFunctionText 'Update-MonData') -match 'Update-MonPerf') $true
# 2.0 b15 : bandeau des mises à jour de logiciels masqué par « Voir les mises à jour », revient pour une nouvelle mise à jour
Import-SrcFunction Get-SoftUpdKey, Test-SoftUpdHidden
$k1 = Get-SoftUpdKey @(@{ Name = 'B'; To = '2' }, @{ Name = 'A'; To = '1' })
Test-Eq '2.0 b15 : clé des mises à jour triée'          $k1 'A=1|B=2'
Test-Eq '2.0 b15 : même liste = reste masqué'           (Test-SoftUpdHidden $k1 $k1) $true
Test-Eq '2.0 b15 : une mise à jour faite = reste masqué' (Test-SoftUpdHidden 'B=2' $k1) $true
Test-Eq '2.0 b15 : nouvelle version = réapparaît'       (Test-SoftUpdHidden 'A=1|B=3' $k1) $false
Test-Eq '2.0 b15 : rien de masqué = affiché'            (Test-SoftUpdHidden $k1 '') $false
Test-Eq '2.0 b15 : Voir les mises à jour masque le bandeau' ((Get-SrcFunctionText 'Update-SoftUpdBanner') -match "'Voir les mises à jour' \{ \`$UpdBanner\.Hidden = \`$UpdBanner\.Key") $true
Test-Eq '2.0 b15 : changement de mode = Accueil en haut' ((Get-SrcFunctionText 'Set-AppMode') -match 'InfoScroll\.ScrollToTop') $true

# 2.0 b16 : réglages, pastille d'état, bouton « Conseillé » par carte, cartes Licence et Mode jeu
Test-Eq '2.0 b32 : pastille pleine du niveau (sans coche)' ((Get-SrcFunctionText 'Set-RecDot') -notmatch '0xE73E' -and (Get-SrcFunctionText 'Set-RecDot') -match '\$RecInfo\[\$Level\]\.Color' -and (Get-SrcFunctionText 'New-SettingRow') -match 'Set-RecDot \$dot \$Rec') $true
Test-Eq '2.0 b16 : pastille posée par Update-RowMeta'    ((Get-SrcFunctionText 'Update-RowMeta') -match 'Set-RecDot \$R\.Dot \$lv' -and (Get-SrcFunctionText 'New-SettingRow') -notmatch 'Ellipse') $true
Test-Eq '2.0 b16 : bouton Conseillé par carte'          ($code -match 'Add-CardRecButton \$c \$cardRows' -and (Get-SrcFunctionText 'Update-RecSummary') -match 'Update-CardRecButton') $true
Test-Eq '2.0 b16 : licence illisible, message lisible'  ((Get-SrcFunctionText 'Update-LicCard') -match 'Write-FileLog' -and (Get-SrcFunctionText 'Update-LicCard') -match "'Relire'") $true
Test-Eq '2.0 b32 : mode jeu retiré (plus de carte)' ($code -notmatch 'function New-GameCard' -and $code -notmatch 'GameMode''') $true
Import-SrcFunction Test-CleanEmpty
Test-Eq '2.0 b16 : nettoyage, vide mesuré masqué'        ('{0},{1},{2}' -f (Test-CleanEmpty 'a' @{ a = 0 }), (Test-CleanEmpty 'a' @{ a = 10 }), (Test-CleanEmpty 'a' @{})) 'True,False,False'
Test-Eq '2.0 b17 : nettoyage, bouton Afficher tout commun'      ((Get-SrcFunctionText 'Initialize-CleanTree') -match 'New-ShowMoreButton' -and (Get-SrcFunctionText 'Update-CleanSize') -match 'Update-CleanEmpty') $true
Test-Eq '2.0 b17 : Windows Update, Suspendre dans l''en-tête' ($code -match "Add-UpdSection \`$c\.Body 'Windows Update' \`$false \`$wr" -and (Get-SrcFunctionText 'Update-WuButton') -match 'WuBtn\.Visibility') $true
# 2.0 b18 : tableau des mises à jour de logiciels
Import-SrcFunction Get-SoftBump
Test-Eq '2.0 b18 : version majeure'                ('{0},{1},{2},{3}' -f (Get-SoftBump '1.9.2' '2.0.0'), (Get-SoftBump '124.0.1' '124.0.7'), (Get-SoftBump '' '3'), (Get-SoftBump 'v10' '11.0')) 'major,minor,,major'
Test-Eq '2.0 b18 : bouton Mettre à jour par ligne'  ((Get-SrcFunctionText 'Get-SoftRowEntry') -match 'Mettre à jour cette application' -and (Get-SrcFunctionText 'Get-SoftRowEntry') -match 'Get-SoftLogo \$App 24') $true
Import-SrcFunction Get-AppTileWidth, Get-NetStepState
Test-Eq '2.0 b18 : vignettes, 3 colonnes étirées'   (Get-AppTileWidth 1000) 323
Test-Eq '2.0 b18 : vignettes, une colonne minimum'  (Get-AppTileWidth 200) 190
Test-Eq '2.0 b18 : étape réseau inconnue = pas testée' ('{0}|{1}|{2}' -f (Get-NetStepState 'fail'), (Get-NetStepState $null), (Get-NetStepState 'x')) 'fail||'
Test-Eq '2.0 b18 : test de connexion, étapes publiées' ($code -match '\$Sync\.NetSteps = \$st' -and $code -match "Show-NetChain \`$Sync\.NetSteps") $true
Test-Eq '2.0 b18 : cibles du diagnostic en puces'   ((Get-SrcFunctionText 'New-NetPage') -match 'Get-NetTargetPreset' -and (Get-SrcFunctionText 'Get-NetTargetPreset') -match 'GatewayAddresses') $true
Test-Eq '2.0 b19 : logo net dans Paramètres (PNG 96 px)' ($code -match '\$AppMark = Get-EmbeddedImage \$LogoMarkB64' -and (Get-SrcFunctionText 'New-SettingsHero') -match 'AppMark') $true
Test-Eq '2.0 b19 : services, panneau de détail au clic' ((Get-SrcFunctionText 'New-SvcRow') -match 'Switch-SvcDetail' -and (Get-SrcFunctionText 'New-SvcDetail') -match 'Invoke-CopyButton') $true
Import-SrcFunction Get-CfgFreeText, Format-Size
Test-Eq '2.0 b20 : destination réseau, pas d''espace libre' (Get-CfgFreeText '\\serveur\partage') ''
Test-Eq '2.0 b20 : destination locale, espace libre'        ((Get-CfgFreeText $env:SystemDrive\) -match 'libres sur') $true
Test-Eq '2.0 b20 : configuration, groupes et icônes'         ((Get-SrcFunctionText 'Show-CfgDialog') -match 'CfgPartGlyph' -and (Get-SrcFunctionText 'Show-CfgDialog') -match 'New-FindBox') $true
Test-Eq '2.0 b20 : destination vide jamais transmise'        ((Get-SrcFunctionText 'Get-CfgSelection') -match 'Dest\.Tag') $true
Test-Eq '2.0 b21 : configuration, icône centrée sur la case' ((Get-SrcFunctionText 'Show-CfgDialog') -match "VerticalAlignment = 'Center'; \`$gl\.SetResourceReference") $true
Test-Eq '2.0 b21 : variables, portées en boutons segmentés'  ($code -match 'x:Name="ScopeU" Style="\{DynamicResource SegBtn\}"') $true
Test-Eq '2.0 b21 : fenêtres de test, en-tête commun'         ((Get-SrcFunctionText 'New-TestWindow') -match 'New-WinHeader' -and (Get-SrcFunctionText 'Show-NightLightWindow') -match 'New-WinHeader') $true
Test-Eq '2.0 b21 : luminosité du portable, méthode de l''instance' ((Get-SrcFunctionText 'Set-ScreenBrightness') -match 'Invoke-CimMethod -InputObject \$x' -and (Get-SrcFunctionText 'Set-ScreenBrightness') -notmatch '-ClassName WmiMonitorBrightnessMethods -MethodName') $true
Test-Eq '2.0 b21 : luminosité appliquée en suivant le curseur'  ($code -match '\$sl\.Add_ValueChanged\(' -and $code -match "Show-Toast \('Luminosité : \{0\} %'") $true
Import-SrcFunction Get-OvVerdict, Get-TempCoreList, Test-PawnAutoDue
Test-Eq '2.0 b22 : Accueil, vérification avant les points à traiter' ('{0}|{1}|{2}' -f (Get-OvVerdict 0 2 1 1), (Get-OvVerdict 0 2 1 0), (Get-OvVerdict 0 0 1 0)) 'busy|warn|busy'
Test-Eq '2.0 b22 : cœurs listés sans température par cœur' ((@(Get-TempCoreList @{ Cores = @(); Loads = @(10, 20.4) } @('Cœur 1')) | ForEach-Object { '{0}={1}' -f $_.N, $_.L }) -join ',') 'Cœur 1=10,Cœur 2=20'
Test-Eq '2.0 b22 : cœurs lus gardés tels quels'           (@(Get-TempCoreList @{ Cores = @(@{ N = 'A'; T = 50 }); Loads = @(1) } @()).Count) 1
Test-Eq '2.0 b22 : PawnIO installé seul une fois'          ('{0}|{1}|{2}' -f (Test-PawnAutoDue $true $false $false), (Test-PawnAutoDue $true $true $false), (Test-PawnAutoDue $false $false $false)) 'True|False|False'
Test-Eq '2.0 b22 : Accueil, ordre Processeur Mémoire Disque Réseau' ($code -match "New-ActTile 'Mem'[^\n]*\n[^\n]*\n\s*New-ActTile 'Disk'[^\n]*\n\s*New-ActTile 'Net'") $true
Test-Eq '2.0 b22 : bandeau logiciels retiré à l''affichage de la liste' ((Get-SrcFunctionText 'Update-SoftUpdBanner') -match 'Test-SoftUpdViewShown' -and (Get-SrcFunctionText 'Set-AppsMode') -match 'Update-SoftUpdBanner') $true
Test-Eq '2.0 b22 : menu clic droit, entrées en retrait'   ((Get-SrcFunctionText 'Update-CtxCard') -match 'Row\.Margin = New-Thickness 52') $true
Test-Eq '2.0 b22 : éclairage nocturne, un seul titre'        ((Get-SrcFunctionText 'Update-NightLightWindow') -notmatch "New-Text 'Éclairage nocturne'") $true
Test-Eq '2.0 b22 : éclairage nocturne, aperçu et % en direct' ((Get-SrcFunctionText 'Update-NightLightWindow') -match 'Add_ValueChanged' -and (Get-SrcFunctionText 'Invoke-NlPreviewTick') -match 'Preview = \$true' -and (Get-SrcFunctionText 'Complete-NlPreview') -match 'Preview = \$false') $true
Test-Eq '2.0 b22 : un seul bouton Analyser / Rechercher'      ($code -notmatch 'IdleGo|HintGo') $true
Test-Eq '2.0 b23 : détail par cœur plié par défaut' ((Get-SrcFunctionText 'Update-TempCard') -notmatch 'TempCpuOpen = \$true') $true

# 2.0 b32 : mode jeu retiré, sortie propre ; menaces de Defender ; pastilles du niveau de conseil
Test-Eq '2.0 b32 : mode jeu, bandeau ou ménage au démarrage' ((Get-SrcFunctionText 'Initialize-GameRemoval') -match 'Remove-GameLeftover' -and $code -match 'try \{ Initialize-GameRemoval \}') $true
Test-Eq '2.0 b32 : mode jeu, ménage seulement une fois rétabli' ((Get-SrcFunctionText 'Remove-GameLeftover') -match '^function Remove-GameLeftover \{\s+if \(Get-GameModeOn\) \{ return \}') $true
Test-Eq '2.0 b32 : mode jeu, seuls nos raccourcis supprimés' ((Get-SrcFunctionText 'Get-GameShortcut') -match 'Join-Path \$AppToolsDir ''mode-jeu\.ps1''') $true
Test-Eq '2.0 b32 : dossier Outils hors du mode jeu'        ($main.Extent.Text -notmatch '\$GameDir' -and $main.Extent.Text -match '\$AppToolsDir = Join-Path') $true
Import-SrcFunction Get-AvThreatState, Format-AvResource, Group-AvDetection, Get-AvConfirmText
$AvStatus = Get-SrcValue 'AvStatus'
Test-Eq '2.0 b32 : menace active'                         (Get-AvThreatState @{ Active = $true; Allowed = $true; Status = 3 }).K 'Active'
Test-Eq '2.0 b32 : menace autorisée'                      (Get-AvThreatState @{ Active = $false; Allowed = $true; Status = 1 }).K 'Allowed'
Test-Eq '2.0 b32 : menace en quarantaine'                 ('{0}|{1}' -f (Get-AvThreatState @{ Status = 3 }).K, (Get-AvThreatState @{ Status = 3 }).L) 'Quarantine|En quarantaine'
Test-Eq '2.0 b32 : menace supprimée'                      (Get-AvThreatState @{ Status = 4 }).K 'Done'
Test-Eq '2.0 b32 : état inconnu'                          (Get-AvThreatState @{ Status = 999 }).L 'État inconnu'
Test-Eq '2.0 b32 : chemin d''une ressource'               ('{0}|{1}' -f (Format-AvResource 'file:_C:\x\a.exe'), (Format-AvResource 'containerfile:_C:\z.zip->a.js')) 'C:\x\a.exe|C:\z.zip'
$gd = @(Group-AvDetection @(@{ Id = 7; Status = 3; Time = [DateTime]'2026-12-19'; Files = @('file:_C:\a.exe') }, @{ Id = 7; Status = 1; Time = [DateTime]'2026-12-20'; Files = @('file:_C:\a.exe', 'file:_C:\b.exe') }, @{ Id = 9; Status = 4; Time = [DateTime]'2026-12-21'; Files = @() }) @(@{ Id = 7; Name = 'Trojan:X'; Sev = 5; Active = $true }) @(9))
Test-Eq '2.0 b32 : menaces regroupées, active en tête'   ('{0}|{1}|{2}|{3}|{4}' -f $gd.Count, $gd[0].Name, $gd[0].Count, $gd[0].Status, @($gd[0].Files).Count) '2|Trojan:X|2|1|2'
Test-Eq '2.0 b32 : menace sans nom, autorisée'           ('{0}|{1}' -f $gd[1].Name, $gd[1].Allowed) 'Menace 9|True'
Test-Eq '2.0 b32 : confirmation de suppression'          (Get-AvConfirmText 'Remove' $null 2) 'Supprimer 2 menaces actives ?'
Test-Eq '2.0 b32 : restauration avec autorisation'       ((Get-SrcValue 'AvActScript') -match "'Restore' \{\s+if \(-not \`$a\.WasAllowed\) \{ Add-MpPreference" -and (Get-SrcValue 'AvActScript') -match "ErrorActionPreference = 'Continue'") $true
Test-Eq '2.0 b32 : fenêtre ouverte après une analyse'    ((Get-SrcFunctionText 'Add-AvScanMenu') -match 'Show-AvThreat' -and $code -match 'Invoke-OutOfTick \{ Show-AvThreat \}') $true
Test-Eq '2.0 b32 : menaces comptées par le diagnostic'   ($code -match 'TN = \$tn; TA = \$ta' -and $code -match 'Add-AvScanMenu \$v "\$\(\$it\.X\)"\.Substring\(3\) \(\[int\]\$it\.TN\)') $true
# 2.0 b33 : redémarrage programmé : un seul message, une seule annulation, heure dans la fiche du PC
Import-SrcFunction Format-RebootFinalize, Get-RebootChipText
Test-Eq '2.0 b33 : redémarrage, ce qu''il finalise'      (Format-RebootFinalize 2 1) 'Finalise : 1 mise à jour Windows, 2 réglages. Enregistrer vos documents avant.'
Test-Eq '2.0 b33 : redémarrage sans rien à finaliser'   (Format-RebootFinalize 0 0) 'Enregistrer vos documents avant.'
Test-Eq '2.0 b33 : pastille, heure du redémarrage'      (Get-RebootChipText "Oui, programmé à 14:30`n- Mises à jour") 'Redémarrage programmé à 14:30'
Test-Eq '2.0 b33 : pastille, programmé par Windows'     (Get-RebootChipText 'Non, mais redémarrage programmé le 22/12 à 03:00 par Windows Update') 'Redémarrage programmé le 22/12 à 03:00 par Windows Update'
Test-Eq '2.0 b33 : pastille, rien de programmé'         (Get-RebootChipText 'Oui :') ''
Test-Eq '2.0 b33 : réglages au redémarrage dans le compte à rebours' ((Get-SrcFunctionText 'Update-PendingBar') -match 'if \(Test-RebootPlanned\) \{ \[void\]\$counts\.Remove\(''R''\) \}' -and (Get-SrcFunctionText 'Show-RebootCountdown') -match 'Update-PendingBar') $true
Test-Eq '2.0 b33 : une seule annulation du redémarrage' ($code -notmatch 'WuUnRebootBtn' -and ([regex]::Matches($code, 'New-Button ''Annuler le redémarrage''|Add-NoticeButton \$n ''Annuler le redémarrage''')).Count -eq 1) $true
# 2.0 b34 : opérations en arrière-plan dans le pied de page, avec l'avancement des tâches
Test-Eq '2.0 b34 : activités dans le pied de page'      ((Get-SrcFunctionText 'Set-BgActivity') -match '\$Ui\.FooterActs\.Children\.Add' -and (Get-SrcFunctionText 'Set-BgActivity') -notmatch 'BgList' -and (Get-SrcFunctionText 'Remove-BgActivity') -match 'Update-Footer' -and $x8 -match 'x:Name="FooterActs"') $true
Test-Eq '2.0 b34 : pied de page affiché pour une activité' ((Get-SrcFunctionText 'Update-Footer') -match '\$run -or \$sel -or \$rec -or \$act') $true
Test-Eq '2.0 b35 : carte Mises à jour sans l''heure du redémarrage' ((Get-SrcFunctionText 'Show-WuPending') -notmatch '''Redémarrage'' \(''programmé') $true

# 2.0 b36 : bugs et doublons
Import-SrcFunction 'Format-SelHint', 'Get-OvWuIssue'
Test-Eq '2.0 b36 : pied, réglages seuls'            ((Format-SelHint 3 0) -match '^3 changements à appliquer' -and (Format-SelHint 3 0) -notmatch 'nettoyage') $true
Test-Eq '2.0 b36 : pied, nettoyage nommé'           ((Format-SelHint 2 4) -match 'nettoyage') $true
Test-Eq '2.0 b36 : pied, onglets des réglages seuls' ((Get-SrcFunctionText 'Update-Footer') -match "CurPage -in 'Perf', 'Perso', 'Secu', 'Maint'") $true
Test-Eq '2.0.9 : recommandations, vertes seulement'  ((Get-SrcFunctionText 'Select-RecPage') -match "Get-RecTarget @\('V'\) -Page" -and $code -notmatch "Get-RecTarget @\('V', 'O'\)" -and (Get-SrcFunctionText 'Get-RecTarget') -match 'Tweak\.Page') $true
Test-Eq '2.0 b36 : plus de bouton Conseillé du pied' ($x8 -notmatch 'x:Name="RecBtn"' -and $code -notmatch 'Ui\.RecBtn') $true
Test-Eq '2.0 b36 : aucune valeur conseillée pour R' (@($recP.Keys | Where-Object { $recP[$_] -eq 'R' -and $recV.ContainsKey($_) }) -join ', ') ''
$wi = Get-OvWuIssue @(@{ K = 'Dernière mise à jour en échec'; V = '01/12/2026 - KB1 - 0x80070005'; B = 'ErrFgBrush' }) $null
Test-Eq '2.0 b36 : WU en échec récent = rouge'      ($wi.Lvl + '|' + $wi.Main) 'err|Mise à jour en échec'
$wi = Get-OvWuIssue @(@{ K = 'Dernière mise à jour en échec'; V = 'aucune'; B = 'OkFgBrush' }) ([DateTime]::Now.AddDays(5))
Test-Eq '2.0 b36 : WU suspendu = orange'            ($wi.Lvl + '|' + $wi.Main) 'warn|Mises à jour suspendues'
Test-Eq '2.0 b36 : WU sans souci'                   ($null -eq (Get-OvWuIssue @(@{ K = 'Dernière mise à jour installée'; V = 'x'; B = 'OkFgBrush' }) $null)) $true
Test-Eq '2.0 b36 : constructeur, paquets sans Id'   ((Get-SrcFunctionText 'Get-OvState') -match 'À installer avec') $true
Test-Eq '2.0 b36 : redémarrage WU, pas de bouton'   ((Get-SrcFunctionText 'Show-WuPending') -match '\(Get-RebootState\)\.WuAt') $true
Test-Eq '2.0 b36 : restauration refusée, autorisation retirée' ((Get-SrcValue 'AvActScript') -match 'if \(-not \$a\.WasAllowed\) \{ try \{ Remove-MpPreference') $true
Test-Eq '2.0 b36 : pas de Restaurer sans nom'      ((Get-SrcFunctionText 'Show-AvThreatList') -match 'if \(\$t\.HasName\) \{ \$acts \+= New-AvRowButton ''Restaurer''') $true
Test-Eq '2.0 b36 : fermeture, fenêtres et travaux' ($code -match 'foreach \(\$cw in @\(\$TreeUI\.Win, \$SoftUI\.Win, \$MonUI\.Win, \$DupUI\.Win, \$EnvUI\.Win, \$LeftUI\.Win, \$AvUI\.Win\)\)' -and (Get-SrcFunctionText 'Get-ActiveWork') -match "'AvAct'" -and (Get-SrcFunctionText 'Get-CloseWarning') -match "'LeftDel'") $true
Test-Eq '2.0 b36 : carte Mises à jour allégée'      ($code -notmatch 'AllSearchBtn|AllInstBtn|SoftMain|Start-AllUpdateInstall') $true
Test-Eq '2.0 b36 : bandeau logiciels hors Accueil' ((Get-SrcFunctionText 'Update-SoftUpdBanner') -match 'CurPage\)" -eq ''Info''') $true
Test-Eq '2.0 b36 : recherches dans le pied de page' ((Get-SrcFunctionText 'Update-WuProgress') -match "Set-BgActivity 'WuSearch'" -and (Get-SrcFunctionText 'Update-OemScanActivity') -match "Set-BgActivity 'OemSearch'" -and $code -notmatch 'WuCancelBtn|OemCancelBtn|Add-ProgressLine') $true
Test-Eq '2.0 b36 : téléchargement dans le pied'    ((Get-SrcFunctionText 'Update-UpdDlActivity') -match "Set-BgActivity 'UpdDl'" -and $code -notmatch "UpdLater\.Content = 'Annuler'") $true
Test-Eq '2.0 b36 : plus de panneau du Journal'     ($x8 -notmatch 'RunPanel|AbortBtn|RunBar' -and $code -notmatch 'Ui\.(RunPanel|AbortBtn|RunBar|RunTitle|RunPct|RunInfo)\b') $true
Test-Eq '2.0 b36 : erreur dite une fois'           ((Get-SrcFunctionText 'Receive-LogQueue') -match 'UiErrDialog\.Remove' -and (Get-SrcFunctionText 'Show-Info') -match 'Set-UiErrShown') $true
Test-Eq '2.0 b36 : bandeau des réglages modifiés' ((Get-SrcFunctionText 'Show-TweakDriftBanner') -match "New-NoticeRow 'Warn'" -and (Get-SrcFunctionText 'Close-TweakDriftBanner') -match 'Update-BgBarVisibility') $true
Test-Eq '2.0 b36 : file d''attente sans barre'       ((Get-SrcFunctionText 'Update-QueueInfo') -match 'Set-BgActivity ''Queue'' \$txt \(\[double\]::NaN\)' -and (Get-SrcFunctionText 'Set-BgActivity') -match 'IsNaN') $true
Test-Eq '2.0 b36 : MpCmdRun unique'                ($code -notmatch '\$MpCmdRun\b') $true
Test-Eq '2.0 b36 : pas de ligne Oliv_Maintenance au démarrage' ($code -notmatch 'AutoRowUI' -and (Get-SrcFunctionText 'Update-StartupList') -notmatch 'Switch-AutoStart') $true
# 2.0 b37 : matériel absent, textes, ménage
Test-Eq '2.0 b37 : carte Bluetooth masquée sans adaptateur' ((Get-SrcValue 'BtScript') -match '\$r\.Radio = ' -and (Get-SrcFunctionText 'Update-BtCard') -match "BtCard\.Visibility = 'Collapsed'" -and (Get-SrcFunctionText 'Update-BtCard') -notmatch "BtCard\.Visibility = .*'Visible'") $true
Test-Eq '2.0 b37 : carte Wi-Fi seulement avec une carte Wi-Fi' ((Get-SrcFunctionText 'New-ToolsPage') -match 'if \(Test-WifiAdapter\)' -and (Get-SrcFunctionText 'Start-WifiRead') -match '-not \$ToolsUI\.WifiBody') $true
Test-Eq '2.0 b37 : plus de « Instantanés »'          ($x8 -notmatch 'Paramètres &gt; Instantanés' -and $code -notmatch 'Paramètres > Instantanés') $true
Test-Eq '2.0 b37 : plus de « Démarrage et raccourcis »' ($code -notmatch 'Démarrage et raccourcis|Fenêtre et notifications') $true
Test-Eq '2.0 b37 : plus de « diagnostic rapide » affiché' ($code -notmatch "affichée ensuite dans le diagnostic rapide|la noter depuis le diagnostic rapide") $true
Test-Eq '2.0 b37 : barre UpdProg retirée'            ($x8 -notmatch 'UpdProg' -and $code -notmatch 'UpdProg') $true
# 2.0 b39 : Bluetooth, Wi-Fi, bandeau de mise à jour
Test-Eq '2.0 b39 : Bluetooth absent gardé masqué'      ((Get-SrcFunctionText 'Update-CardVisibility') -match "PeriUI\.BtNone -and \`$PeriUI\.BtCard\) \{ \`$PeriUI\.BtCard\.Visibility = 'Collapsed'") $true
Test-Eq '2.0 b39 : carte Wi-Fi ajoutée après coup'     ((Get-SrcFunctionText 'Add-WifiCardLate') -match 'Test-WifiAdapter' -and (Get-SrcFunctionText 'Add-WifiCardLate') -match "Update-CardVisibility 'Net'" -and (Get-SrcFunctionText 'Show-PageCore') -match 'Add-WifiCardLate') $true
Test-Eq '2.0 b39 : Plus tard sans Annuler'             ($code -notmatch 'UpdLater\.IsEnabled|UpdLater\.Content') $true
# 2.0.8 (rapport n° 7) : échec dû au magasin de composants, correctif déjà en place
Import-SrcFunction Test-WuStoreCode, Test-WuBuildReached, Get-WuRepairKind, Get-WuFailText
Test-Eq '2.0.8 : codes du magasin de composants'  ('{0}|{1}|{2}|{3}|{4}' -f (Test-WuStoreCode 0x800F081FL), (Test-WuStoreCode ([int64]-2146498529)), (Test-WuStoreCode 0x80073712L), (Test-WuStoreCode 0x80073701L), (Test-WuStoreCode 0x80246007L)) 'True|True|True|True|False'
$kb7 = '2026-12 Correctif de sécurité (KB5143579) (26300.10251)'
Test-Eq '2.0.8 : correctif déjà en place'         ('{0}|{1}|{2}|{3}|{4}' -f (Test-WuBuildReached $kb7 '26300.10251'), (Test-WuBuildReached $kb7 '26300.10300'), (Test-WuBuildReached $kb7 '26300.9457'), (Test-WuBuildReached $kb7 '26200.10251'), (Test-WuBuildReached $kb7 '')) 'True|True|False|False|False'
Test-Eq '2.0.8 : titre sans build, jamais en place' ('{0}|{1}' -f (Test-WuBuildReached '2026-12 .NET Framework Correctif de sécurité (KB5137299)' '26300.10251'), (Test-WuBuildReached 'Windows Security platform - KB5007651 (version 10.0.29628.1000)' '26300.10251')) 'False|False'
$ft = Get-WuFailText 4 0x800F081FL $true '26300.10251'
Test-Eq '2.0.8 : déjà en place = avertissement'   ('{0}|{1}' -f $ft.Level, ($ft.Text -match 'déjà en place' -and $ft.Text -match 'Mises à jour en échec > Réparer')) 'WARN|True'
$ft = Get-WuFailText 4 0x800F081FL $false '26300.9457'
Test-Eq '2.0.8 : magasin abîmé, conseil unique'     ('{0}|{1}|{2}' -f $ft.Level, ($ft.Text -match 'Mises à jour en échec > Réparer'), ($ft.Text -match 'Windows Update bloqué')) 'ERROR|True|False'
$ft = Get-WuFailText 4 0x80246007L $false '26300.9457'
# 2.0.9 lot sauvegarde
Import-SrcFunction Get-RoboMiss, Get-BkMissText, Test-BkAny, Get-BkBigFile, Get-CfgVerdict, Test-CfgPartDefault, Get-CfgDestIssue
$rm = "2026/12/23 10:31:03 ERREUR 32 (0x00000020) Copie du fichier D:\Src\sous é\verrouillé.txt`r`nLe processus ne peut pas accéder au fichier.`r`n2026/12/23 10:31:04 ERREUR 32 (0x00000020) Copie du fichier D:\Src\sous é\verrouillé.txt`r`n2026/12/23 10:31:05 ERROR 5 (0x00000005) Accessing Source Directory \\srv\part\x\`r`n"
$rl = Get-RoboMiss $rm 'D:\Src' 'E:\Dst'
Test-Eq '2.0.9 : fichiers non copiés nommés une fois' ('{0}|{1}|{2}' -f $rl.Count, $rl[0], $rl[1]) '2|D:\Src\sous é\verrouillé.txt|\\srv\part\x\'
Test-Eq '2.0.9 : manque, texte court'          (Get-BkMissText 'Documents' @('D:\a.txt', 'D:\b.txt', 'D:\c.txt', 'D:\d.txt')) 'Documents : 4 fichiers non copiés (a.txt, b.txt, c.txt...)'
Test-Eq '2.0.9 : manque sans détail'           (Get-BkMissText 'Images' @()) 'Images : copie incomplète'
$v1 = Get-CfgVerdict $true $false @() $false; $v2 = Get-CfgVerdict $true $false @('Documents : 1 fichier non copié (a.txt)') $false; $v3 = Get-CfgVerdict $true $true @() $false; $v4 = Get-CfgVerdict $false $false @() $false; $v5 = Get-CfgVerdict $true $false @('x') $true
Test-Eq '2.0.9 : verdict de la sauvegarde'     ('{0}|{1}|{2}|{3}|{4}' -f $v1.State, $v2.State, $v3.Short, $v4.State, $v5.State) 'ok|warn|interrompue|error|warn'
Test-Eq '2.0.9 : incomplète, manque nommé et mise en garde' ($v2.Text -match 'a\.txt' -and $v2.Text -match 'Ne pas réinstaller Windows' -and $v2.Text -notmatch 'terminée') $true
Test-Eq '2.0.9 : clé USB incomplète'           ($v5.Text -match '^Clé USB prête, mais') $true
Test-Eq '2.0.9 : dossiers personnels cochés'   ('{0}|{1}|{2}|{3}' -f (Test-CfgPartDefault 'Folders' 'Save'), (Test-CfgPartDefault 'Folders' 'Restore'), (Test-CfgPartDefault 'Folders' 'Deploy'), (Test-CfgPartDefault 'Wifi' 'Deploy')) 'True|True|False|True'
Test-Eq '2.0.9 : destination de la sauvegarde' ('{0}|{1}|{2}|{3}' -f (Get-CfgDestIssue 'C:\Users\a\Documents\Sauve' @('C:\Users\a\Documents') 'C:'), (Get-CfgDestIssue 'C:\Users\a\Documents2' @('C:\Users\a\Documents') 'C:'), (Get-CfgDestIssue 'E:\' @('C:\Users\a\Documents') 'C:'), (Get-CfgDestIssue '\\srv\p' @('C:\Users\a\Documents') 'C:')) 'inside|system||'
Test-Eq '2.0.9 : mêmes dossiers des deux côtés' ((@((Get-SrcValue 'CfgFolders').GetEnumerator() | ForEach-Object { '{0}={1}/{2}' -f $_.Key, $_.Value[0], $_.Value[2] }) -join ';')) 'Desktop=Bureau/Desktop;Documents=Documents/Personal;Pictures=Images/My Pictures;Music=Musique/My Music;Videos=Vidéos/My Video;Downloads=Téléchargements/{374DE290-123F-4565-9164-39C4925E467B}'
Test-Eq '2.0.9 : installeur au nom approchant pas coché d''avance' ((Get-SrcFunctionText 'Update-CfgManualRow') -match "IsChecked = \`$M\.How -ne 'nom approchant") $true
# sauvegarde puis restauration réelles dans un dossier temporaire : fichier verrouillé, déploiement avec installeur
if (Test-NativeType 'SafeFs' 'Sauvegarde et restauration') {
    & {
        Import-SrcFunction Get-BkFolderPath, Get-BkPathRefusal, Test-BkStop, Copy-Robo, Get-BkSize, Invoke-Task_CfgBackup, Invoke-Task_CfgRestore, Complete-CfgDeploy, Set-CfgDeployState, Remove-CfgSecretPart, Format-Size
        # tables du script des tâches (Get-SrcValue ne lit que le script principal)
        foreach ($n in 'BkFolders', 'BkBrowsers', 'BkAppData', 'BkChromiumFiles', 'BkCopy') {
            Set-Variable -Name $n -Scope Global -Value (& ([scriptblock]::Create("$($VarIndex["`$$n"].Right)")))
        }
        function global:Write-TaskLog([string]$T, [string]$L) { $global:BkLog += "$L $T`n" }
        $keep = $global:Sync; $global:BkLog = ''
        $tr = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('Temp\olivm_sauve_' + [guid]::NewGuid().ToString('N')); $lock = $null
        try {
            $pa = Join-Path $tr 'a'; $pb = Join-Path $tr 'b'; $ds = Join-Path $tr 'dest'
            foreach ($d in "$pa\Documents", "$pa\Desktop", $pb, $ds) { [void][IO.Directory]::CreateDirectory($d) }
            [IO.File]::WriteAllText("$pa\Documents\bon.txt", 'bon'); [IO.File]::WriteAllText("$pa\Documents\pris.txt", 'pris'); [IO.File]::WriteAllText("$pa\Desktop\b.txt", 'b')
            $lock = [IO.File]::Open("$pa\Documents\pris.txt", 'Open', 'ReadWrite', 'None')
            $global:Sync = @{ UserProfile = $pa; UserName = 'test'; Params = @{ Cfg = @{ Dest = $ds; Exact = $true; Parts = @('Folders'); Folders = @('Desktop', 'Documents'); Sid = 'S-1-0-0'; Version = '0' } }; Selected = @('CfgBackup') }
            Invoke-Task_CfgBackup
            $mj = [IO.File]::ReadAllText("$ds\sauvegarde.json") | ConvertFrom-Json
            Test-Eq '2.0.9 : dossier partiel gardé au manifeste' (@($mj.Dossiers) -join ',') 'Desktop,Documents'
            Test-Eq '2.0.9 : fichier verrouillé nommé'           ('{0}|{1}' -f (@($mj.Manquants) -join ';'), (@($Sync.CfgMiss) -join ';')) 'Documents : 1 fichier non copié (pris.txt)|Documents : 1 fichier non copié (pris.txt)'
            # déploiement : installeurs encore à lancer = sauvegarde gardée, retirée à la fin de la tâche suivante
            [IO.File]::WriteAllText("$tr\deploiement.json", '{"Etat":"a faire","Parts":["Folders"]}'); [void][IO.Directory]::CreateDirectory("$ds\Wifi")
            $global:Sync = @{ UserProfile = $pb; UserName = 'test'; Params = @{ Cfg = @{ Src = $ds; Parts = @('Folders'); Sid = 'S-1-0-0'; Deploy = $true } }; Selected = @('CfgRestore', 'CfgManual') }
            Invoke-Task_CfgRestore
            Test-Eq '2.0.9 : dossier partiel restauré'           ('{0}|{1}' -f [IO.File]::Exists("$pb\Documents\bon.txt"), [IO.File]::Exists("$pb\Desktop\b.txt")) 'True|True'
            Test-Eq '2.0.9 : installeurs gardés avant CfgManual' ([IO.File]::Exists("$ds\sauvegarde.json")) $true
            Remove-CfgSecretPart $ds 'Wifi'
            Test-Eq '2.0.9 : clés Wi-Fi retirées, partie notée'  ('{0}|{1}' -f [IO.Directory]::Exists("$ds\Wifi"), (@(([IO.File]::ReadAllText("$tr\deploiement.json") | ConvertFrom-Json).Faits) -join ',')) 'False|Wifi'
            Complete-CfgDeploy $Sync.Params.Cfg 1
            Test-Eq '2.0.9 : erreur, sauvegarde gardée'          ('{0}|{1}' -f [IO.Directory]::Exists($ds), ($BkLog -match 'reproposée au prochain lancement')) 'True|True'
            Complete-CfgDeploy $Sync.Params.Cfg 0
            Test-Eq '2.0.9 : déploiement terminé'                ('{0}|{1}' -f [IO.Directory]::Exists($ds), ([IO.File]::ReadAllText("$tr\deploiement.json") | ConvertFrom-Json).Etat) 'False|fait'
        } finally { if ($lock) { $lock.Dispose() }; $global:Sync = $keep; if ([IO.Directory]::Exists($tr)) { [IO.Directory]::Delete($tr, $true) } }
    }
}
# 2.0.9 lot mise à jour
Import-SrcFunction Test-UpdSignature, Get-UpdRetryDelay, Get-UpdErrorText, Get-UpdHelperText
$sgOk = 'Fp4P60GNPyzBj6KQk2wPlJi8ztRn20sD9teXeqBgz9nDqcmf+KD/nXT+i6BKCC1O0cFiYDzs/PABwgUU63kSVg8tNhPFwjx3+/xqQYi8o11G4WpaE8DhnynEU+JNQNW2/F5N7wUznrNM7NO7tOHoZ4pCknDJd6/z3PGWDewa+GWmfGQJLJVlmWjpiSyz4NNzkN+hhNaM2chrM94VfEDtd4WGiflfYv6FiaCvdpeDz8pZobkTTZV90jXRPpb5xMcXG+Z4tOttzhcLY+qmEWWE21AcwzooDNcqq4F/gBD2JH1dSejTKiUDg8+rocKsAaBbzGZo729BTK44OR9GrlVQAjrakxez2DtnbRqn6S75tK+epYb9Xc97vP/9ymRmKkwRlZuD2jbomMUVuoysAti884Kcnz0GchdyZtG00zWviAGbOx/8DYPGSQoNLs98HeTo+vSszJ2Gi4Ub65dsGcwqCQjt4iQJt9mJ78DPi1X6MJXOkYU/V5v75jiXDa9lv1FM'; $sgH = 'ab' * 32; $sgK = Get-SrcValue 'UpdKeys'
Test-Eq '2.0.9 : signature de publication acceptée'  ([string](Test-UpdSignature '9.9.9' $sgH $sgOk $sgK)) ''
Test-Eq '2.0.9 : autre version, autre empreinte, absente : refus' ('{0}|{1}|{2}|{3}' -f (Test-UpdSignature '9.9.8' $sgH $sgOk $sgK), (Test-UpdSignature '9.9.9' ('cd' * 32) $sgOk $sgK), (Test-UpdSignature '9.9.9' $sgH '' $sgK), (Test-UpdSignature '9.9.9' $sgH 'xx' $sgK)) 'signature de la version non reconnue|signature de la version non reconnue|version publiée sans signature|signature de la version non reconnue'
Test-Eq '2.0.9 : clé publique seule dans les sources' (@($sgK | Where-Object { $_ -match '<(P|Q|D|DP|DQ|InverseQ)>' }).Count) 0
Test-Eq '2.0.9 : signature lue dans les notes'       ((ConvertFrom-ReleaseNote "Notes`nSHA-256 : $sgH`nSignature : $sgOk`nTéléchargement : https://x").Sig -ceq $sgOk) $true
Test-Eq '2.0.9 : recherche en échec, essais rapprochés' ((1..5 | ForEach-Object { Get-UpdRetryDelay $_ }) -join ',') '2,10,30,0,0'
Test-Eq '2.0.9 : échec de recherche en clair'        ('{0}|{1}' -f (Get-UpdErrorText 'Le nom distant n''a pas pu être résolu: ''api.github.com''' 2), (Get-UpdErrorText 'Le serveur distant a retourné une erreur : (403) Interdit.' 0)) 'Recherche de mise à jour impossible : pas de connexion à Internet, ou GitHub est bloqué sur ce réseau. Nouvel essai dans 2 min.|Recherche de mise à jour impossible : trop de demandes, GitHub fait patienter. Nouvel essai automatique plus tard.'
Test-Eq '2.0.9 : retour en arrière expliqué'         ((Get-UpdResultText '2.0.10|plantage' '2.0.9') -match 'ne s''ouvrait pas.+2\.0\.9 a été remise') $true
# remplacement exécuté pour de vrai, faux programmes (.cmd) : nouvelle version qui s'ouvre, puis qui ne s'ouvre pas
& {
    $d = Join-Path ([IO.Path]::GetTempPath()) ('olivm_maj_' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($d)
    try {
        $v = @{ n = "$d\n.new"; s = "$d\app.cmd"; v = '9.9.9'; rf = "$d\res.txt"; pv = "$d\prev.exe"; okf = "$d\ouverte.txt"; tf = "$d\essai.txt"; cl = "$d\crash.log" }
        foreach ($case in @(@('ouverte', "@echo 9.9.9>`"$d\ouverte.txt`"", '9.9.9|ok', 'ouverte'), @('en panne', '@rem en panne', '9.9.9|plantage', 'ancienne'))) {
            Remove-Item -LiteralPath $v.rf, $v.okf, "$d\ancienne.txt" -Force -ErrorAction SilentlyContinue
            [IO.File]::WriteAllText($v.s, "@echo ancienne>`"$d\ancienne.txt`""); [IO.File]::WriteAllText($v.n, $case[1]); $v.h = (Get-FileHash -LiteralPath $v.n -Algorithm SHA256).Hash
            # aucun processus réel visé pendant le test ; fenêtres des faux programmes cachées
            $t = (Get-UpdHelperText $v 3).Replace('*_OlivMScriptPath=$env:_OLIVM_SELF*', 'aucun').Replace('Start-Process -FilePath $s', 'Start-Process -FilePath $s -WindowStyle Hidden')
            & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -EncodedCommand ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ProgressPreference = 'SilentlyContinue'; " + $t))) | Out-Null
            $lim = [DateTime]::Now.AddSeconds(5); while (-not [IO.File]::Exists("$d\$($case[3]).txt") -and [DateTime]::Now -lt $lim) { Start-Sleep -Milliseconds 100 }
            Test-Eq "2.0.9 : nouvelle version $($case[0]), résultat" ([IO.File]::ReadAllText($v.rf)) $case[2]
            Test-Eq "2.0.9 : nouvelle version $($case[0]), programme en place" ('{0}|{1}' -f ([IO.File]::ReadAllText($v.s) -match 'ancienne'), [IO.File]::Exists("$d\$($case[3]).txt")) ('{0}|True' -f ($case[3] -eq 'ancienne'))
        }
        [IO.File]::WriteAllText($v.n, 'x'); $v.h = 'AB' * 32; [IO.File]::WriteAllText($v.s, '@rem intact')
        & ([scriptblock]::Create((Get-UpdHelperText $v 1).Replace('Start-Process -FilePath $s', '$null = 1')))
        Test-Eq '2.0.9 : fichier altéré, rien de remplacé' ('{0}|{1}' -f [IO.File]::ReadAllText($v.rf), [IO.File]::ReadAllText($v.s)) '9.9.9|empreinte|@rem intact'
    } finally { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
}
# rapports d'erreur : nom suivi d'un soulignement et identifiants de compte masqués
Test-Eq '2.0.9 : rapport, nom suivi de « _ » masqué' (Protect-ReportText 'D:\Sauvegarde_PC-COMPTA_20261223 PC-COMPTABLE pc-compta' @('PC-COMPTA') @()) 'D:\Sauvegarde_<masqué>_20261223 PC-COMPTABLE <masqué>'
Test-Eq '2.0.9 : rapport, SID masqués'               (Protect-ReportText 'HKU\S-1-5-21-111-222-333-1001\X S-1-12-1-4-5-6-7 S-1-5-18' @() @()) 'HKU\<identifiant>\X <identifiant> S-1-5-18'
# 2.0.9 lot réglages : réglages liés, écriture de la référence en fin de série, recommandations vertes seulement
$lkBad = @(foreach ($tw in $catTw) { foreach ($l in @($tw.Linked | Where-Object { $_ })) { $o = @($catTw | Where-Object { $_.Id -eq $l })[0]; if (-not $o -or $o.Linked -notcontains $tw.Id) { "$($tw.Id) > $l" } } })
Test-Eq '2.0.9 : réglages liés dans les deux sens'   ($lkBad -join ', ') ''
Test-Eq '2.0.9 : démarrage rapide lié à la veille'   (@($catTw | Where-Object { $_.Linked } | ForEach-Object { $_.Id }) -join ',') 'FastStartup,Hibernate'
# même valeur du registre écrite par deux réglages : couple à déclarer dans Linked
$regUse = @{}; foreach ($tw in $catTw) { foreach ($g in @($tw.Reg | Where-Object { $_ -and $_.N })) { $k = "$($g.P)\$($g.N)".ToLower(); $regUse[$k] = @(@($regUse[$k]) + $tw.Id | Where-Object { $_ } | Select-Object -Unique) } }
Test-Eq '2.0.9 : aucune valeur partagée non déclarée' (@($regUse.Keys | Where-Object { @($regUse[$_]).Count -gt 1 }) -join ', ') ''
Test-Eq '2.0.9 : PsLog en besoin précis'             ('{0}|{1}' -f $recP['PsLog'], $recV.ContainsKey('PsLog')) 'R|False'
Test-Eq '2.0.9 : « Conseillé : » réservé aux verts'  (@($catTw | Where-Object { "$($_.Desc)" -cmatch 'Conseillé :' -and $recP["$($_.Id)"] -eq 'O' } | ForEach-Object { $_.Id }) -join ', ') ''
Test-Eq '2.0.9 : AutoRun, fenêtre d''insertion dite' (@($catTw | Where-Object { $_.Id -eq 'AutoRun' })[0].Desc -match 'insertion d''une clé USB ou d''un DVD') $true
& {
    Import-SrcFunction Save-TweakBatchReference, Invoke-TweakBatch, Update-LinkedRow, Complete-TweakChange, Get-RecTarget
    $TweakBatch = @{ Depth = 0; Vals = @{} }; $lkW = @{ Refs = @(); Calls = @() }
    $lkSt = @{ Hib = $true; Boot = 1 }
    $rf = @{ Tweak = [pscustomobject]@{ Id = 'FastStartup'; Linked = @('Hibernate') }; Current = $true; Enabled = $true }
    $rh = @{ Tweak = [pscustomobject]@{ Id = 'Hibernate'; Linked = @('FastStartup') }; Current = $true; Enabled = $true }
    $rw = @{ Tweak = [pscustomobject]@{ Id = 'WebSearch' }; Current = $true; Enabled = $true }; $rl2 = @{ Tweak = [pscustomobject]@{ Id = 'Location' }; Current = $true; Enabled = $true }
    $TweakRows = @($rf, $rh, $rw, $rl2)
    function Get-TweakValue($Tw) { switch ($Tw.Id) { 'Hibernate' { $lkSt.Hib } 'FastStartup' { $lkSt.Hib -and $lkSt.Boot -eq 1 } default { $false } } }
    function Update-TweakReference($Ids, $Values) { $lkW.Refs += , (@($Ids | Sort-Object | ForEach-Object { "$_=$($Values[$_])" }) -join ',') }
    function Set-RowDisplay { } ; function Set-Badge { }
    function Complete-TweakChangeCore($R, $Want, $Now) { $R.Current = $Now; $R.LastResult = 'ok'; $TweakBatch.Vals["$($R.Tweak.Id)"] = $Now; Update-LinkedRow $R }
    function Invoke-TweakChange($R, $Want) {
        $lkW.Calls += "$($R.Tweak.Id)=$Want"
        switch ($R.Tweak.Id) { 'Hibernate' { $lkSt.Hib = $Want } 'FastStartup' { $lkSt.Boot = [int]$Want; if ($Want) { $lkSt.Hib = $true } } }
        $R.Staged = $null; Complete-TweakChange $R $Want (Get-TweakValue $R.Tweak)
    }
    Invoke-TweakBatch @(@{ R = $rh; V = $false }, @{ R = $rw; V = $false })
    Test-Eq '2.0.9 : veille coupée, démarrage rapide relu'   ('{0}|{1}' -f $rh.Current, $rf.Current) 'False|False'
    Test-Eq '2.0.9 : référence écrite une fois, liés compris' ($lkW.Refs -join ' / ') 'FastStartup=False,Hibernate=False,WebSearch=False'
    $lkW.Refs = @(); $lkW.Calls = @(); $rh.Staged = $true
    Invoke-TweakBatch @(@{ R = $rf; V = $true }, @{ R = $rh; V = $rh.Staged })
    Test-Eq '2.0.9 : liés dans l''autre sens, pas réappliqués' ('{0}|{1}|{2}|{3}' -f $rh.Current, $rf.Current, ($lkW.Calls -join ','), ($null -eq $rh.Staged)) 'True|True|FastStartup=True|True'
    $lkW.Refs = @(); Invoke-TweakBatch @(@{ R = $rh; V = $false }) -NoReference
    Test-Eq '2.0.9 : référence laissée à l''appelant'         ('{0}|{1}' -f $lkW.Refs.Count, $TweakBatch.Vals.Count) '0|0'
    $TweakRec = @{ WebSearch = 'V'; Location = 'O' }; $TweakRecValue = @{ WebSearch = $false; Location = $false }; $rw.Current = $true
    Test-Eq '2.0.9 : recommandation, orange jamais prise'     (@(Get-RecTarget @('V')) | ForEach-Object { $_.Row.Tweak.Id }) 'WebSearch'
}
# 2.0.9 lot réglages : terminal, journal sans argument, fin de sortie toujours affichée
Import-SrcFunction Get-ShellLogName, Skip-ShellBacklog, Receive-ShellOutput, Complete-ShellOutput, Test-ShellBusy
$ShellBuiltins = Get-SrcValue 'ShellBuiltins'
$shBad = @(foreach ($x in @(
    @('net use Z: \\srv\p /user:x Secret1', 'CMD', 'net'), @('ping -n 4 8.8.8.8', 'CMD', 'ping'), @('"C:\Windows\System32\cmd.exe" /c echo Secret1', 'CMD', 'cmd.exe'),
    @('& "C:\Windows\System32\cmd.exe" /c echo Secret1', 'PS', 'cmd.exe'), @('"Secret1" | ConvertTo-SecureString', 'PS', 'commande'), @('$pw = "Secret1"', 'PS', 'commande'),
    @('$env:TOKEN=''Secret1''; git push', 'PS', 'commande'), @('Secret1', 'PS', 'commande'), @('Secret-Azerty', 'PS', 'commande'), @('PW=Secret1', 'CMD', 'commande'), @('set PW=Secret1', 'CMD', 'set'),
    @('ConvertTo-SecureString Secret1 -AsPlainText', 'PS', 'ConvertTo-SecureString'), @('C:\absent\Secret1.exe x', 'CMD', 'commande'), @('(Get-Item x).Length', 'PS', 'commande'), @('"non fermé Secret1', 'CMD', 'commande'))) {
        $r = Get-ShellLogName $x[0] $x[1] 'C:\'; if ($r -cne $x[2]) { "$($x[0]) -> $r" } })
Test-Eq '2.0.9 : terminal, programme seul au journal' ($shBad -join ' | ') ''
Test-Eq '2.0.9 : terminal, ligne jamais au journal'  ((Get-SrcFunctionText 'Invoke-ShellCommand') -notmatch 'Write-FileLog[^\n]*, \$t\)') $true
& {
    $BgJobs = @{}; $Sync = @{ ShellQ = [Collections.Concurrent.ConcurrentQueue[string]]::new(); ShellRc = 0 }
    $shT = [pscustomobject]@{ On = $true } | Add-Member ScriptMethod Stop { $this.On = $false } -PassThru; $ShellUI = @{ End = $true; Timer = $shT }
    $shO = [pscustomobject]@{ Text = '' } | Add-Member ScriptMethod AppendText { param($s) $this.Text += $s } -PassThru | Add-Member ScriptMethod ScrollToEnd { } -PassThru; $Ui = @{ ShellOut = $shO }
    function Add-ShellText { }; function Update-ShellState { }
    foreach ($i in 1..5000) { $Sync.ShellQ.Enqueue("ligne $i") }
    Receive-ShellOutput; Complete-ShellOutput
    Test-Eq '2.0.9 : terminal, minuteur gardé tant qu''il reste du texte' ('{0}|{1}' -f $shT.On, (Test-ShellBusy)) 'True|True'
    foreach ($i in 1..2) { Receive-ShellOutput; Complete-ShellOutput }
    Test-Eq '2.0.9 : terminal, dernière ligne affichée puis arrêt' ('{0}|{1}|{2}' -f $shT.On, (Test-ShellBusy), ($shO.Text -match 'ligne 5000\r?\n$')) 'False|False|True'
    foreach ($i in 1..30) { $Sync.ShellQ.Enqueue("l$i") }
    Test-Eq '2.0.9 : terminal, retard passé'             ('{0}|{1}' -f (Skip-ShellBacklog $Sync.ShellQ 10 1000), $Sync.ShellQ.Count) '20|10'
}
# 2.0.9 lot réglages : restes de logiciels et doublons, rien de personnel ou d'un logiciel coché d'avance
Import-SrcFunction Get-LeftOrphanExe, Test-LeftGone, Test-LeftUserData, Get-DupPlace, Test-DupAppFolder, Test-DupPreCheck
& {
    $UserProfilePath = 'C:\Users\Test'
    Test-Eq '2.0.9 : restes, dossiers de données décochés' ((@(@('Dir', 'C:\Users\Test\AppData\Local\Foo'), @('Dir', "$env:ProgramData\Foo"), @('Dir', 'C:\Program Files\Foo'), @('Dir', 'D:\Jeux\Foo'), @('Svc', 'Foo'), @('Reg', 'HKLM\SOFTWARE\Foo')) | ForEach-Object { Test-LeftUserData $_[0] $_[1] }) -join ',') 'True,True,False,False,False,False'
}
$noDrv = @(66..90 | ForEach-Object { [string][char]$_ } | Where-Object { -not [IO.Directory]::Exists("$($_):\") -and "$([IO.DriveInfo]::new($_).DriveType)" -eq 'NoRootDirectory' })[0]
Test-Eq '2.0.9 : restes, lecteur débranché pas absent' ('{0}|{1}' -f (Test-LeftGone "$($noDrv):\App\x.exe"), (Test-LeftGone '\\serveur-absent\p\x.exe')) 'False|False'
$absE = "$env:windir\olivm-absent.exe"
Test-Eq '2.0.9 : restes, toutes les actions absentes'  ('{0}|{1}|{2}|{3}' -f ((Get-LeftOrphanExe @($absE, $absE)) -eq $absE), (Get-LeftOrphanExe @($absE, "$env:windir\explorer.exe")), (Get-LeftOrphanExe @($absE, '')), (Get-LeftOrphanExe @())) 'True|||'
$dpT = Join-Path ([IO.Path]::GetTempPath()) ('olivm-place-' + [guid]::NewGuid().ToString('N'))
try {
    foreach ($x in 'Documents\Vacances', 'Documents\Jeu\donnees', 'Documents\Code\src', 'Documents\Code\.git', 'OneDrive\Documents', 'Ailleurs') { [void][IO.Directory]::CreateDirectory("$dpT\$x") }
    [IO.File]::WriteAllText("$dpT\Documents\Jeu\jeu.exe", ''); [IO.File]::WriteAllText("$dpT\Documents\setup.exe", '')
    $dpS = @{}; $dpP = @("$dpT\Documents\", "$dpT\OneDrive\Documents\"); $dpC = @("$dpT\OneDrive\")
    $dpR = @{}; foreach ($x in 'Documents\a.jpg', 'Documents\Vacances\a.jpg', 'Documents\Jeu\donnees\a.jpg', 'Documents\Code\src\a.jpg', 'OneDrive\Documents\a.jpg', 'Ailleurs\a.jpg') { $dpR[$x] = Get-DupPlace "$dpT\$x" $dpP $dpC $dpS }
    Test-Eq '2.0.9 : doublons, emplacement'          (('Documents\a.jpg', 'Documents\Vacances\a.jpg', 'Documents\Jeu\donnees\a.jpg', 'Documents\Code\src\a.jpg', 'OneDrive\Documents\a.jpg', 'Ailleurs\a.jpg' | ForEach-Object { $dpR[$_] }) -join ',') ',,app,app,cloud,other'
    Test-Eq '2.0.9 : doublons, cochés d''avance'     ('{0}|{1}|{2}|{3}' -f (Test-DupPreCheck $dpR 'Documents\a.jpg' 'Documents\Vacances\a.jpg'), (Test-DupPreCheck $dpR 'Documents\a.jpg' 'Ailleurs\a.jpg'), (Test-DupPreCheck $dpR 'OneDrive\Documents\a.jpg' 'Documents\a.jpg'), (Test-DupPreCheck $null 'a' 'b')) 'True|False|False|False'
} finally { try { [IO.Directory]::Delete($dpT, $true) } catch { $null = $_ } }
# 2.0.9 lot réglages : clé USB, image ISO contrôlée avant tout effacement
$usbS = @([regex]::Matches([IO.File]::ReadAllText((Join-Path $root 'src\75-installation-reseau.ps1'), $utf8), "(?s)\`$(?:IsoLib|UsbScript) = [^\r\n]*@'\r?\n(.*?)\r?\n'@") | ForEach-Object { $_.Groups[1].Value }) -join "`n"
. ([scriptblock]::Create([regex]::Match($usbS, '(?ms)^function Get-UsbIsoError\b.*?^\}').Value))
$uiT = Join-Path ([IO.Path]::GetTempPath()) ('olivm-iso-' + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory("$uiT\sources"); $wimH = [Text.Encoding]::ASCII.GetBytes("MSWIM`0`0`0")
    $uiR = @(Get-UsbIsoError $uiT 8GB)
    [IO.File]::WriteAllBytes("$uiT\sources\install.esd", $wimH); $uiR += Get-UsbIsoError $uiT 8GB
    [IO.File]::WriteAllBytes("$uiT\sources\boot.wim", $wimH); $uiR += Get-UsbIsoError $uiT 8GB
    [IO.File]::WriteAllText("$uiT\bootmgr", 'x')
    Test-Eq '2.0.9 : ISO complète acceptée'           "$(Get-UsbIsoError $uiT 8GB)" ''
    Test-Eq '2.0.9 : ISO sans Windows refusée'        (($uiR[0] -match 'pas une image') -and ($uiR[1] -match 'boot\.wim') -and ($uiR[2] -match 'démarrage')) $true
    Test-Eq '2.0.9 : ISO trop grande refusée'         ((Get-UsbIsoError $uiT 100MB) -match 'trop grande') $true
    [IO.File]::WriteAllText("$uiT\sources\install.esd", 'abîmé'); Test-Eq '2.0.9 : ISO abîmée refusée' ((Get-UsbIsoError $uiT 8GB) -match 'abîmée') $true
} finally { try { [IO.Directory]::Delete($uiT, $true) } catch { $null = $_ } }
Test-Eq '2.0.9 : ISO contrôlée avant diskpart'        ($usbS.IndexOf('$bad = Get-UsbIsoError') -gt 0 -and $usbS.IndexOf('$bad = Get-UsbIsoError') -lt $usbS.IndexOf('Set-Disk -Number') -and $usbS.IndexOf('Mount-DiskImage -ImagePath') -lt $usbS.IndexOf('diskpart.exe') -and $usbS -match '(?s)finally \{[^}]*if \(\$own\).*?Dismount-DiskImage') $true
# 2.0.9 lot réglages : services et tâches, protections et conseils cohérents
Import-SrcFunction Get-SvcOptionalText, Get-SvcLevel, Get-TskLevel
$SvcCritical = @(Get-SrcValue 'SvcCritical'); $SvcOptional = Get-SrcValue 'SvcOptional'; $TskImportant = @(Get-SrcValue 'TskImportant'); $TskOptional = Get-SrcValue 'TskOptional'
Test-Eq '2.0.9 : services protégés'               (@('NgcSvc', 'NgcCtnrSvc', 'TextInputManagementService', 'wuauserv', 'UsoSvc', 'BITS', 'hidserv' | Where-Object { -not (Test-SvcActionAllowed $_ 'disable' @() $SvcCritical) }).Count) 0
Test-Eq '2.0.9 : SysMain laissé tel quel'         (Get-SvcLevel ([pscustomobject]@{ Name = 'SysMain'; Ms = $true; Co = 'Microsoft Corporation' })).L 'Windows'
Test-Eq '2.0.9 : service, télémétrie'             (Get-SvcOptionalText 'DiagTrack') 'Désactivable (télémétrie envoyée à Microsoft).'
Test-Eq '2.0.9 : service, Edge à garder'          (Get-SvcOptionalText 'edgeupdate') 'À garder : Edge ne serait plus mis à jour.'
Test-Eq '2.0.9 : service, condition'              (Get-SvcOptionalText 'Fax') 'Désactivable si aucun fax n''est utilisé.'
Test-Eq '2.0.9 : aucun conseil contradictoire'    (@($SvcOptional.Keys | Where-Object { (Get-SvcOptionalText $_) -match 'jamais|: désactivable|si toujours' -or $_ -in $SvcCritical }).Count) 0
Test-Eq '2.0.9 : diagnostic des disques'          ('{0}|{1}' -f (Get-TskLevel ([pscustomobject]@{ Key = '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver'; Ms = $true })).L, (Get-TskLevel ([pscustomobject]@{ Key = '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'; Ms = $true })).L) 'À garder|Désactivable'
# 2.0.9 lot réglages : débit réseau, luminosité, source des températures
$sbS = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\76b-ecrans.ps1'), $utf8), "(?s)\`$ScrBrightScript = @'\r?\n(.*?)\r?\n'@").Groups[1].Value
foreach ($fn in 'Get-MonitorKey', 'Select-MonitorBrightness') { . ([scriptblock]::Create([regex]::Match($sbS, "(?ms)^function $fn\b.*?^\}").Value)) }
$sbI = [pscustomobject]@{ InstanceName = 'DISPLAY\LGD05E5\4&1a2b&0&UID265988_0'; CurrentBrightness = 40 }
Test-Eq '2.0.9 : luminosité, écran intégré reconnu'  (Select-MonitorBrightness @($sbI) '\\?\DISPLAY#LGD05E5#4&1A2B&0&UID265988#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}' 2).CurrentBrightness 40
Test-Eq '2.0.9 : luminosité, écran externe écarté'   "$(Select-MonitorBrightness @($sbI) '\\?\DISPLAY#DEL40F1#5&77&0&UID4352#{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}' 2)" ''
Test-Eq '2.0.9 : luminosité, écran unique sans identifiant' (Select-MonitorBrightness @($sbI) '' 1).CurrentBrightness 40
Import-SrcFunction Get-TempSourceText
Test-Eq '2.0.9 : température, source réelle'         ('{0}|{1}' -f ((Get-TempSourceText 'Gpu' 'Radeon' 'KMT') -match 'NVIDIA'), ((Get-TempSourceText 'Gpu' 'GeForce' 'NVAPI') -match 'pilote NVIDIA')) 'False|True'
if (Test-NativeType 'NetIf' 'Cartes réseau natives') {
    Test-Eq '2.0.9 : réseau, cartes comptées'        ((@(@(6, 1), @(71, 5), @(6, 0), @(53, 0), @(6, 3), @(24, 1), @(131, 1)) | ForEach-Object { [_OlivM.NetIf]::Counted([int]$_[0], [byte]$_[1]) }) -join ',') 'True,True,False,False,False,False,False'
    $ni = [_OlivM.NetIf]::Physical()
    Test-Eq '2.0.9 : réseau, relevé lisible'         ($null -eq $ni -or ($ni.Count -eq 3 -and $ni[0] -ge 0 -and $ni[1] -ge 0 -and $ni[2] -lt 1e13)) $true
}
# 2.0.9 lot réglages : entrées de démarrage restaurables, applications du Store, DNS précédents
Import-SrcFunction Read-StartupReg, Get-StartupBackup, Get-StartupDeleted, Format-StoreStartup, ConvertTo-RegExportLine, Test-DnsCustom, Merge-DnsMemory
$srR = Read-StartupReg @('Windows Registry Editor Version 5.00', '', '[HKEY_USERS\S-1-5-21-1-2-3-1001\Software\Microsoft\Windows\CurrentVersion\Run]', (ConvertTo-RegExportLine 'Mon "outil" \ x' 'String' '"C:\a b\x.exe" /s'), '', '[HKEY_USERS\S-1-5-21-1-2-3-1001\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run]', '"x"=hex:03', '')
Test-Eq '2.0.9 : démarrage, sauvegarde relue'       ('{0}|{1}' -f $srR.Key, $srR.Name) 'HKU\S-1-5-21-1-2-3-1001\Software\Microsoft\Windows\CurrentVersion\Run|Mon "outil" \ x'
Test-Eq '2.0.9 : démarrage, autre clé refusée'      ("$(Read-StartupReg @('[HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run]', '"a"="b"', '[HKEY_LOCAL_MACHINE\SOFTWARE\Classes]', '"c"="d"'))$(Read-StartupReg @('[-HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run]', '"a"="b"'))") ''
& {
    $UserProfilePath = 'C:\Users\Test'; $sbT = Join-Path ([IO.Path]::GetTempPath()) ('olivm-dem-' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($sbT)
    function Get-LogPath { $sbT }
    try {
        Set-Content -LiteralPath "$sbT\20260102-030405-678_Foo.reg" -Encoding Unicode -Value @('Windows Registry Editor Version 5.00', '', '[HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Run]', '"Foo"="C:\\foo.exe"', '')
        Set-Content -LiteralPath "$sbT\20260103-030405_Bar.lnk" -Value 'x'
        Set-Content -LiteralPath "$sbT\20260103-030405_Bar.lnk.etat.reg" -Encoding Unicode -Value @('Windows Registry Editor Version 5.00', '', '[HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder]', '"Bar.lnk"=hex:03', '')
        Set-Content -LiteralPath "$sbT\20260101-030405-001_Baz.lnk" -Value 'x'
        Set-Content -LiteralPath "$sbT\autre.reg" -Encoding Unicode -Value @('Windows Registry Editor Version 5.00', '', '[HKEY_LOCAL_MACHINE\SOFTWARE\Autre]', '"a"="b"')
        Test-Eq '2.0.9 : démarrage, anciennes copies listées' ((@(Get-StartupDeleted) | ForEach-Object { "$($_.Name):$($_.Scope)" }) -join '|') 'Bar:Dossier Démarrage commun|Foo:Tous les utilisateurs|Baz:Dossier Démarrage'
    } finally { try { [IO.Directory]::Delete($sbT, $true) } catch { $null = $_ } }
}
Test-Eq '2.0.9 : Store au démarrage'                (Format-StoreStartup @([pscustomobject]@{ Name = 'A'; On = $true }, [pscustomobject]@{ Name = 'B'; On = $false }, [pscustomobject]@{ Name = 'C'; On = $false })) 'Activée : A  ·  Désactivées : B, C'
& {
    $DnsProviders = [ordered]@{ Cloudflare = @{ V4 = @('1.1.1.1', '1.0.0.1'); V6 = @('2606:4700:4700::1111') } }
    $m = Merge-DnsMemory @{} @{ '{A}' = @{ V4 = @('192.168.1.5'); V6 = @() }; '{B}' = @{ V4 = @('1.1.1.1', '1.0.0.1'); V6 = @() } }
    $m = Merge-DnsMemory $m @{ '{A}' = @{ V4 = @('1.1.1.1', '1.0.0.1'); V6 = @('2606:4700:4700::1111') } }
    Test-Eq '2.0.9 : DNS personnels gardés après deux changements' ('{0}|{1}' -f $m.Count, ($m['{A}'].V4 -join ',')) '1|192.168.1.5'
}
Test-Eq '2.0.9 : DNS précédents gardés à la réinitialisation' ([IO.File]::ReadAllText((Join-Path $root 'src\91-fermeture.ps1'), $utf8) -match '\$ResetKeep = @\([^)]*\$DnsPrevFile') $true
# 2.0.9 lot accueil : antivirus tiers lu par le Centre de sécurité (A8)
Import-SrcFunction ConvertFrom-AvState, Get-AvLevel, Format-AvLine
$avs1 = ConvertFrom-AvState 0x61100; $avs2 = ConvertFrom-AvState 0x61110; $avs3 = ConvertFrom-AvState 0x60100
Test-Eq '2.0.9 : productState décodé'               ('{0},{1}|{2},{3}|{4}' -f $avs1.Active, $avs1.Fresh, $avs2.Active, $avs2.Fresh, $avs3.Active) 'True,True|True,False|False'
$dfP = @{ Name = 'Windows Defender'; Date = $now.AddDays(-30); Passive = $true; Active = $false; Fresh = $false; Rt = $true }
$t3 = { param($a, $f) @{ Name = 'Tiers'; Date = $null; Passive = $false; Active = $a; Fresh = $f } }
Test-Eq '2.0.9 : tiers actif à jour, Defender passif' (Get-AvLevel @((& $t3 $true $true), $dfP)) 'OkFgBrush'
Test-Eq '2.0.9 : tiers actif périmé'                 (Get-AvLevel @((& $t3 $true $false), $dfP)) 'WarnFgBrush'
Test-Eq '2.0.9 : tiers inactif, Defender passif'     (Get-AvLevel @((& $t3 $false $true), $dfP)) 'ErrFgBrush'
Test-Eq '2.0.9 : Centre de sécurité illisible'       (Get-AvLevel @($dfP) $false) 'WarnFgBrush'
Test-Eq '2.0.9 : Defender actif, signatures d''hier' (Get-AvLevel @(@{ Date = $now.AddDays(-1); Active = $true; Passive = $false; Fresh = $true })) 'OkFgBrush'
Test-Eq '2.0.9 : Sophos, date lue et ancienne'       (Get-AvLevel @(@{ Date = $now.AddDays(-9); Active = $true; Passive = $false; Fresh = $true })) 'ErrFgBrush'
Test-Eq '2.0.9 : texte sans date inventée'           ('{0}|{1}|{2}' -f (Format-AvLine (& $t3 $true $true)), (Format-AvLine (& $t3 $true $false)), (Format-AvLine (& $t3 $false $true))) 'Tiers (actif, à jour)|Tiers (actif, signatures à mettre à jour)|Tiers (désactivé)'
Test-Eq '2.0.9 : texte Defender passif'              (Format-AvLine @{ Name = 'Windows Defender'; Passive = $true; Date = [DateTime]'2026-01-02 03:04' }) ('Windows Defender (passif, maj le : {0:dd/MM/yyyy HH:mm})' -f [DateTime]'2026-01-02 03:04')
# 2.0.9 lot accueil : santé des disques (A7) et volumes presque pleins (D7)
Import-SrcFunction Get-DiskHealthItem, Test-DiskHealthKnown, Test-VolumeLow, Test-VolumeWatched, Get-VolumeItem, Get-OvPoint, Get-DiagIgnoreNext
$dk = @(Get-DiskHealthItem @(@{ Id = '0'; Name = 'A'; Health = 'Healthy' }, @{ Id = '1'; Name = 'B'; Health = 'Unhealthy' }, @{ Id = '2'; Name = 'C'; Health = 'Healthy'; Predict = $true }, @{ Id = '3'; Name = 'D'; Health = 'Warning' }, @{ Id = '4'; Name = 'E'; Health = $null }, @{ Id = '5'; Name = 'F'; Health = 'Healthy'; Wear = 85 }))
Test-Eq '2.0.9 : disques, alertes'                   (($dk | ForEach-Object { '{0}={1}={2}' -f $_.K, $_.B, [bool]$_.Strong }) -join '|') 'Disque 1 (B)=ErrFgBrush=True|Disque 2 (C)=ErrFgBrush=True|Disque 3 (D)=WarnFgBrush=False|Usure du disque 5=WarnFgBrush=False'
Test-Eq '2.0.9 : disque défaillant, sauvegarde conseillée' ($dk[0].V -match 'sauvegarder les fichiers maintenant') $true
Test-Eq '2.0.9 : santé inconnue pas annoncée vérifiée' ('{0}|{1}|{2}' -f (Test-DiskHealthKnown $null), (Test-DiskHealthKnown @(@{ Health = 'Healthy' }, @{ Health = $null })), (Test-DiskHealthKnown @(@{ Health = 'Healthy' }))) 'False|False|True'
Test-Eq '2.0.9 : volume presque plein'               ('{0}|{1}|{2}|{3}|{4}' -f (Test-VolumeLow 300GB 4TB $false), (Test-VolumeLow 40GB 1TB $false), (Test-VolumeLow 20GB 100GB $false), (Test-VolumeLow 9GB 64GB $true), (Test-VolumeLow 9GB 64GB $false)) 'False|True|False|True|False'
$vl = @(@{ Name = 'C:\'; Total = 237GB; Free = 5GB }, @{ Name = 'D:\'; Total = 1TB; Free = 30GB }, @{ Name = 'E:\'; Total = 64GB; Free = 1GB; Rem = $true }, @{ Name = 'R:\'; Label = 'Récupération'; Total = 20GB; Free = 1GB }, @{ Name = 'S:\'; Total = 500MB; Free = 10MB }, @{ Name = 'U:\'; Total = 1TB; Free = 1GB })
$vi = @(Get-VolumeItem $vl @(@{ Id = '0'; Bus = 'NVMe' }, @{ Id = '7'; Bus = 'USB' }) @{ 'C:' = @('0'); 'D:' = @('0'); 'U:' = @('7') } 'C:')
Test-Eq '2.0.9 : volumes fixes seulement, action du volume' (($vi | ForEach-Object { '{0}={1}={2}={3}' -f $_.K, $_.Act, $_.Path, $_.S }) -join '|') 'Espace libre sur C:=clean=C:\=moins de 5 %|Espace libre sur D:=space=D:\=moins de 5 %'
# 2.0.9 lot accueil : toute alerte ignorable (D1), clés d'avant encore lues
Test-Eq '2.0.9 : clé d''alerte'                       ('{0}|{1}|{2}' -f (Get-DiagIgnoreKey @{ K = 'BitLocker (C:)'; X = 'off'; V = 'désactivé' }), (Get-DiagIgnoreKey @{ K = 'E'; S = '2026'; V = '3' }), (Get-DiagIgnoreKey @{ K = 'W'; V = "a;b`nc" })) 'BitLocker (C:)|off|E|2026|W|a,b,c'
Test-Eq '2.0.9 : un seul état ignoré par alerte'     ((Get-DiagIgnoreNext @('BitLocker (C:)|off', 'E|2025') 'E|2026' $true) -join ';') 'BitLocker (C:)|off;E|2026'
Test-Eq '2.0.9 : alerte rétablie'                    ((Get-DiagIgnoreNext @('BitLocker (C:)|off', 'E|2025') 'E|2025' $false) -join ';') 'BitLocker (C:)|off'
Set-DiagIgnoreList $dk @('Disque 1 (B)|defaillant', 'Disque 2 (C)|avertissement')
$op = Get-OvPoint $dk
Test-Eq '2.0.9 : disque défaillant ignoré encore dit' ('{0}|{1}|{2}' -f $op.Lvl, $op.Bad.Count, ($op.Kept -join ',')) 'err|3|Disque 1 (B)'
Test-Eq '2.0.9 : nouvel écran bleu, alerte de retour' (& { $e = @(@{ K = 'Écrans bleus'; V = '2'; B = 'ErrFgBrush'; S = '202612010800' }); Set-DiagIgnoreList $e @('Écrans bleus|202611010800'); $e[0].B }) 'ErrFgBrush'
Test-Eq '2.0.9 : notifications, mêmes points et alertes ignorées exclues' ((Get-SrcFunctionText 'Watch-PcAlert') -match '(?s)Get-PcPoint.*?if \(-not \$p -or \$p\.OB\) \{ continue \}') $true
# 2.0.9 lot accueil : D2, D3, D4
Test-Eq '2.0.9 : points à vérifier, bouton Voir'     ((Get-SrcFunctionText 'Get-OvState') -match "'points à vérifier'.*?Btn = 'Voir'" -and (Get-SrcFunctionText 'Invoke-OvAction') -match "if \(\`$s\.Btn -eq 'Voir'\) \{ Show-OvDetail 'State' \}") $true
Test-Eq '2.0.9 : détail sans changer de mode'        ((Get-SrcFunctionText 'Show-OvDetail') -notmatch 'Set-AppMode') $true
Import-SrcFunction Test-OemFirmware, Get-InstallHead, Format-RunTip
Test-Eq '2.0.9 : BIOS ou firmware reconnu'           ('{0}|{1}|{2}' -f (Test-OemFirmware @{ Title = 'BIOS Update'; Category = '' }), (Test-OemFirmware @{ Title = 'X'; Category = 'Firmware  ·  Y' }), (Test-OemFirmware @{ Title = 'Audio Driver'; Category = 'Audio' })) 'True|True|False'
Test-Eq '2.0.9 : question d''installation'           (Get-InstallHead 1 3) "Installer cette mise à jour ?`n`n2 autres mises à jour restent disponibles."
Test-Eq '2.0.9 : Tout corriger, une seule fenêtre'   (([regex]::Matches((Get-SrcFunctionText 'Invoke-OvFixAll'), 'Show-Dialog|Confirm-').Count -eq 1) -and (Get-SrcFunctionText 'Get-OvFixPlan') -match 'On = -not \$p\.Warn' -and (Get-SrcFunctionText 'Get-OvFixPlan') -match 'On = -not \$p\.Bios' -and (Get-SrcFunctionText 'Get-OvFixPlan') -notmatch 'Confirm-|Invoke-Ov') $true
# 2.0.9 lot accueil : clé BitLocker (D6)
Import-SrcFunction Format-BitLockerKeyFile, Test-KeyFileUseless
$kf = Format-BitLockerKeyFile 'PC' 'C:' @(@{ Id = '{AB-1}'; Key = '111111-222222' }) ([DateTime]'2026-01-02 03:04')
Test-Eq '2.0.9 : fichier de la clé'                  ($kf -match 'Identificateur : AB-1\r\nClé de récupération : 111111-222222' -and $kf -match 'Ordinateur : PC') $true
Test-Eq '2.0.9 : clé sur le disque chiffré'          ('{0}|{1}' -f (Test-KeyFileUseless 'C:\Users\x\cle.txt' 'C:'), (Test-KeyFileUseless 'E:\cle.txt' 'C:')) 'True|False'
Test-Eq '2.0.9 : clé jamais dans le Journal'         ($code -match 'Write-(UiLog|FileLog|Ignored)[^\n]*(\$k\.Key|RecoveryPassword\b|\.Keys\b)') $false
# 2.0.9 lot accueil : clavier (D11), F5, zoom et Ctrl+Entrée (D12)
Import-SrcFunction Get-MenuStep, Get-SpecTip
Test-Eq '2.0.9 : flèches d''un menu'                 ('{0}|{1}|{2}|{3}|{4}|{5}' -f (Get-MenuStep 'Down' 2 3), (Get-MenuStep 'Up' 0 3), (Get-MenuStep 'Down' -1 3), (Get-MenuStep 'End' 0 3), ($null -eq (Get-MenuStep 'A' 0 3)), ($null -eq (Get-MenuStep 'Down' 0 0))) '0|2|0|2|True|True'
Test-Eq '2.0.9 : menus, tri et dépliants au clavier' ((Get-SrcFunctionText 'Show-PickMenu') -match 'Enable-MenuKey' -and (Get-SrcFunctionText 'Show-ChoiceMenu') -match 'Enable-MenuKey' -and (Get-SrcFunctionText 'Set-ListHeader') -match 'New-PlainButton' -and (Get-SrcFunctionText 'New-FoldHeader') -match 'New-PlainButton' -and $x8 -match 'RadioButton x:Name="ModeSimple"') $true
Test-Eq '2.0.9 : nom des cases et interrupteurs'     (@('New-CheckBox', 'New-Toggle', 'New-HoverCheck', 'New-RadioButton' | Where-Object { (Get-SrcFunctionText $_) -notmatch 'Add_Loaded\(\$AutoNameLoaded\)' }).Count) 0
Test-Eq '2.0.9 : info-bulle Matériel'                ('{0}|{1}|{2}' -f (Get-SpecTip 'ABC' 'Source : BIOS' $null), (Get-SpecTip 'ABC' $null 'ABC'), ($null -eq (Get-SpecTip '' $null $null))) "ABC`nSource : BIOS|ABC|True"
Test-Eq '2.0.9 : Ctrl+Entrée gardé dans l''info-bulle' ((@((Format-RunTip @() 0 $false), (Format-RunTip @('Système : 1 réglage') 1 $false), (Format-RunTip @() 2 $true)) | Where-Object { $_ -like 'Appliquer la sélection (Ctrl+Entrée)*' }).Count) 3
Test-Eq '2.0.9 : Ctrl+chiffre, onglet affiché seulement' ($code -match 'if \(\$ix -lt \$PageNames\.Count -and \(Test-NavShown \$PageNames\[\$ix\] \$OvUI\.Mode\)\)') $true
Import-SrcFunction Test-PageRefreshBusy, Watch-PageRefresh, Invoke-PageRefresh
$syncBak = $Sync; $toasts = [Collections.Generic.List[string]]::new()
function Show-Toast($T, $Ok) { $toasts.Add("$T") }
function Start-CleanScan { $Sync.CleanScanDone = $false }
function Write-FileLog { }
$Sync = @{ CurPage = 'Maint'; CleanScanDone = $true }; $BgJobs = @{}; $PageRefresh = @{ Page = ''; Start = $null }
Invoke-PageRefresh; Watch-PageRefresh; $n1 = $toasts.Count; $Sync.CleanScanDone = $true; Watch-PageRefresh; Watch-PageRefresh
Test-Eq '2.0.9 : F5, fin annoncée à la vraie fin'    ('{0}|{1}' -f $n1, ($toasts -join '|')) '1|Actualisation en cours...|Page actualisée'
Remove-Item function:Show-Toast, function:Start-CleanScan, function:Write-FileLog; $Sync = $syncBak
Test-Eq '2.0.8 : autre échec, conseil inchangé'   ('{0}|{1}|{2}' -f $ft.Level, ($ft.Text -match 'Mises à jour en échec > Réparer'), ($ft.Text -match '0x80246007 : fichiers de la mise à jour')) 'ERROR|True|True'
# 2.0.9 lot taches : bilan par sorte d'action, retour de version, lecteur débranché, recherche Windows Update annulée
Import-SrcFunction Get-SoftRunBalance, Get-SoftRollbackDone, Test-DriveAway, Get-SoftBinary, Get-Plural
$bItems = @{ a = @{ State = 'ok'; Note = 'désinstallé' }; b = @{ State = 'ok' }; c = @{ State = 'fail' }; d = @{ State = 'ok'; Note = 'encore présent' } }
Test-Eq '2.0.9 taches : désinstallation seule, pas « mis à jour »' ((Get-SoftRunBalance @(@{ Id = 'a'; Mode = 'uninstall' }) $bItems).Text) '1/1 logiciel désinstallé.'
$bb = @(Get-SoftRunBalance @(@{ Id = 'a'; Mode = 'uninstall' }, @{ Id = 'd'; Mode = 'uninstall' }, @{ Id = 'b' }, @{ Id = 'c' }) $bItems)
Test-Eq '2.0.9 taches : bilan mélangé'             (($bb | ForEach-Object { "$($_.Level) $($_.Text)" }) -join '|') 'WARN 1/2 logiciels mis à jour.|WARN 1/2 logiciels désinstallés.'
Test-Eq '2.0.9 taches : installation du catalogue' ((Get-SoftRunBalance @(@{ Id = 'b'; Install = $true }) $bItems).Text) '1/1 logiciel installé.'
$rb = @(@{ Id = 'b'; Name = 'B'; Src = 'winget'; Rollback = $true }, @{ Id = 'c'; Name = 'C'; Src = 'winget'; Rollback = $true }, @{ Id = 'a'; Name = 'A'; Src = 'winget' })
Test-Eq '2.0.9 taches : retour raté, pas d''exclusion' ((Get-SoftRollbackDone $rb $bItems | ForEach-Object { $_.Id }) -join ',') 'b'
Test-Eq '2.0.9 taches : exclusion plus posée d''avance' ((Get-SrcFunctionText 'Invoke-SoftRollback') -match 'Set-SoftExcluded') $false
$noDrv = @('Q', 'X', 'Y', 'B' | Where-Object { -not (Test-Path -LiteralPath "${_}:\") })[0]
Test-Eq '2.0.9 taches : lecteur débranché'         (Test-DriveAway @('', "${noDrv}:\Jeux\app.exe")) $true
Test-Eq '2.0.9 taches : lecteur présent'           (Test-DriveAway @("$env:SystemDrive\absent\app.exe", '')) $false
$binDir = Join-Path ([IO.Path]::GetTempPath()) ('olivm-bin-' + [guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory((Join-Path $binDir 'sous'))
    foreach ($f in 'a.exe', 'b.txt', 'sous\c.dll', 'd.png') { [IO.File]::WriteAllText((Join-Path $binDir $f), '') }
    Test-Eq '2.0.9 taches : exe et dll seulement'  ((@(Get-SoftBinary $binDir | ForEach-Object { Split-Path $_ -Leaf }) | Sort-Object) -join ',') 'a.exe,c.dll'
} finally { Remove-Item -LiteralPath $binDir -Recurse -Force -ErrorAction SilentlyContinue }
$gpu = Get-WorkerFunctionText 'Get-PendingUpdate'
Test-Eq '2.0.9 taches : arrêt propre à chaque appel' ($gpu -notmatch '\$Sync\.WuCancel' -and $gpu -match 'BrowseOnly=0" \$CancelKey' -and (Get-WorkerFunctionText 'Invoke-Task_WuInstall') -match "Get-PendingUpdate .+ 'Cancel'") $true
Test-Eq '2.0.9 taches : usure d''un SSD SATA signalée' ([regex]::Matches((Get-WorkerFunctionText 'Invoke-Task_Smart'), 'r\.Wear -ge 80').Count) 2
Test-Eq '2.0.9 taches : catégorie vide puis remplie rouverte' ((Get-SrcFunctionText 'Update-CleanEmpty') -match '\$shown -and -not \$g\.Closed') $true
# 2.0.9 lot taches : verdicts réels (C8) et « Réparer et réessayer » (D9)
Import-SrcFunction Get-DismVerdict, Get-SfcVerdict, Get-NetResetVerdict, Get-TaskState, Get-WuRepairTarget, Get-WuRepairRun, Select-WuFail, Get-WuRunResult, ConvertFrom-WuFailLine
Test-Eq '2.0.9 taches : DISM, analyses'           (('Healthy', 'Repairable', 'NonRepairable', '' | ForEach-Object { (Get-DismVerdict 0 $false $_).Level }) -join ',') 'OK,WARN,ERROR,INFO'
Test-Eq '2.0.9 taches : DISM, réparation'         ((0, 3010, -2146498529, 87 | ForEach-Object { (Get-DismVerdict $_ $true '').Level }) -join ',') 'OK,OK,ERROR,ERROR'
Test-Eq '2.0.9 taches : DISM sans fichiers sains' ((Get-DismVerdict -2146498529 $true '').Text -match '0x800F081F.*connexion Internet') $true
$srBad = '2026-12-01 10:00:00, Info CSI 0001 [SR] Cannot repair member file [l:9]"a.dll" of X', '2026-12-01 10:00:01, Info CSI 0002 [SR] Cannot repair member file [l:9]"a.dll" of X'
$srFix = '2026-12-01 10:00:00, Info CSI 0001 [SR] Repairing corrupted file [ml:48]"b.dll" from store', '2026-12-01 10:00:01, Info CSI 0002 [SR] Repair complete'
$srOk  = , '2026-12-01 10:00:00, Info CSI 0001 [SR] Verify complete'
Test-Eq '2.0.9 taches : SFC, fichier abîmé'       ('{0} {1}' -f (Get-SfcVerdict 0 $false $srBad).Level, (Get-SfcVerdict 0 $false $srBad).Text) 'WARN 1 fichier système abîmé : lancer Image de Windows et Fichiers de Windows > Réparer.'
Test-Eq '2.0.9 taches : SFC, non réparé'          (Get-SfcVerdict 0 $true $srBad).Level 'ERROR'
Test-Eq '2.0.9 taches : SFC, réparé'              ('{0} {1}' -f (Get-SfcVerdict 0 $true $srFix).Level, (Get-SfcVerdict 0 $true $srFix).Short) 'OK fichiers réparés'
Test-Eq '2.0.9 taches : SFC, sain, bloqué, douteux, illisible' ('{0},{1},{2},{3}' -f (Get-SfcVerdict 0 $true $srOk).Level, (Get-SfcVerdict 1 $true @()).Level, (Get-SfcVerdict 1 $true $srOk).Level, (Get-SfcVerdict 0 $true $null).Level) 'OK,ERROR,WARN,INFO'
Test-Eq '2.0.9 taches : réseau, codes lus'        ('{0},{1},{2}' -f (Get-NetResetVerdict 0 0).Level, (Get-NetResetVerdict 1 0).Level, (Get-NetResetVerdict 0 1).Level) 'OK,OK,ERROR'
$tr = @(@{ Id = 'DismRestore'; Err = 1 }, @{ Id = 'Sfc'; Err = 0 })
Test-Eq '2.0.9 taches : état réel par tâche'      ('{0},{1},{2},{3},{4}' -f (Get-TaskState $tr 'DismRestore' 'Terminé avec des erreurs'), (Get-TaskState $tr 'Sfc' 'Terminé avec des erreurs'), (Get-TaskState $tr @('DismRestore', 'Sfc') 'Terminé'), (Get-TaskState @() 'Sfc' 'Interrompu'), (Get-TaskState @(@{ Id = 'Sfc'; Cancel = $true }) 'Sfc' 'Interrompu')) 'Échec,Terminé,Échec,Interrompu,Interrompu'
Test-Eq '2.0.9 taches : choix de la réparation'   ((@(0x800F081FL, $false, @()), @(0, $true, @()), @(0x80246007L, $false, @()), @(0x80246007L, $false, @('Reset')), @(0x800F081FL, $false, @('Image')), @(-2147024784, $false, @()), @(0x80242016L, $false, @('Image')) | ForEach-Object { (Get-WuRepairKind $_[0] $_[1] $_[2]).Kind }) -join ',') 'Image,Image,Reset,Image,Final,None,None'
$wi = @(@{ Id = 'u1'; KB = 'KB5000001'; Title = 'A (KB5000001) (26100.900)' }, @{ Id = 'u2'; KB = 'KB5000002'; Title = 'B (KB5000002)' })
Test-Eq '2.0.9 taches : cible, dernier échec'     (Get-WuRepairTarget @{ Id = 'x' } $wi '26100.1000' $null).Id 'x'
Test-Eq '2.0.9 taches : cible, déjà en place'     (Get-WuRepairTarget $null $wi '26100.1000' $null).Id 'u1'
$wh = ConvertFrom-WuFailLine '12/12/2026 - KB5000002 - 0x800F081F' "B (KB5000002)`n2 tentatives"
Test-Eq '2.0.9 taches : cible, historique'        ('{0}|{1:X8}|{2}' -f (Get-WuRepairTarget $null $wi '26100.1' $wh).Id, (Get-WuRepairTarget $null $wi '26100.1' $wh).Code, $wh.Title) 'u2|800F081F|B (KB5000002)'
Test-Eq '2.0.9 taches : aucun échec, pas de cible' ("$(ConvertFrom-WuFailLine 'aucune' '')|$(Get-WuRepairTarget $null $wi '26100.1' $null)") '|'
Test-Eq '2.0.9 taches : sans cible, rien d''installé' ((Get-WuRepairRun 'Reset' $null).Ids -join ',') 'WuReset'
Test-Eq '2.0.9 taches : avec cible, un seul essai' ('{0}|{1}|{2}' -f ((Get-WuRepairRun 'Image' $wi[0]).Ids -join ','), ((Get-WuRepairRun 'Image' $wi[0]).Sel -join ','), (Get-WuRepairRun 'Image' $wi[0]).Kb) 'DismRestore,WuInstall|u1|KB5000001'
$wl = @{ Id = 'u1'; Kb = 'KB1' }; $wok = @{ Id = 'u1'; Kb = 'KB1'; Ok = $true }; $wko = @{ Id = 'u1'; Kb = 'KB1'; Ok = $false }
$wr1 = Get-WuRunResult @($wok) @(@{ Id = 'WuReset' }, @{ Id = 'WuInstall' }) 'Reset' $wl
$wr2 = Get-WuRunResult @($wko) @(@{ Id = 'WuReset' }, @{ Id = 'WuInstall'; Err = 1 }) 'Reset' $wl
$wr3 = Get-WuRunResult @() @(@{ Id = 'DismRestore'; Err = 1 }, @{ Id = 'WuInstall' }) 'Image' $wl
$wr4 = Get-WuRunResult @() @(@{ Id = 'WuReset' }, @{ Id = 'WuInstall'; Err = 1 }) 'Reset' $wl
$wr5 = Get-WuRunResult @(@{ Id = 'u9'; Ok = $true }) @(@{ Id = 'WuInstall' }) '' $wl
Test-Eq '2.0.9 taches : suite d''une réparation'  (($wr1, $wr2, $wr3, $wr4, $wr5 | ForEach-Object { '{0}/{1}/{2}' -f $_.Tried, $_.Done, $_.Fail.Id }) -join ' ') 'Reset/True/ Reset/False/u1 /False/u1 /False/u1 /False/u1'
Test-Eq '2.0.9 taches : ancien nom de carte retiré' ($code -match 'Windows Update bloqué') $false
$wiT = Get-SrcFunctionText 'Invoke-Task_WuInstall'; if (-not $wiT) { $wiT = Get-WorkerFunctionText 'Invoke-Task_WuInstall' }
Test-Eq '2.0.9 taches : jamais tout installer après réparation' ($wiT -match 'if \(\$want\.Count -or \$rep\)' -and $wiT -match 'not \$Sync\.Params\.WuKb\)' -and $wiT -match '(?s)WuReboot = \$false.*Get-PendingUpdate') $true
Test-Eq '2.0.9 taches : un seul bandeau'          ((Get-SrcFunctionText 'Receive-LogQueue') -match 'WuErrOwn\.Contains\(\$m\)') $true
# 2.0.9 lot taches : réinstallation, source vérifiée avant la désinstallation (C4)
Import-SrcFunction Get-ReinstallCheck
Test-Eq '2.0.9 taches : téléchargement, suite'    ((0, -1978335230, 2316632172, -1978335224, -1978335212 | ForEach-Object { Get-ReinstallCheck $_ }) -join ',') 'ok,show,show,stop,stop'
$rm = Get-WorkerFunctionText 'Invoke-SoftRemoveItem'
Test-Eq '2.0.9 taches : téléchargé avant de désinstaller' ($rm.IndexOf('Get-ReinstallPackage') -gt 0 -and $rm.IndexOf('Get-ReinstallPackage') -lt $rm.IndexOf("'uninstall'") -and $rm.IndexOf('if (-not $stop)') -lt $rm.IndexOf("'uninstall'")) $true
# 2.0.9 lot taches : installation Dell et HP (D5), codes de retour et numéro de paquet
Import-SrcFunction Get-DcuInstallResult, Get-HpiaInstallResult, Get-HpSoftPaq
Test-Eq '2.0.9 taches : Dell, codes'              ((0, 1, 5, 500, 1002, 77 | ForEach-Object { $r = Get-DcuInstallResult $_; "$($r.State)$([int]$r.Reboot)" }) -join ',') 'ok0,ok1,fail0,skip0,fail0,fail0'
Test-Eq '2.0.9 taches : HP, codes'                ((0, 3010, 256, 257, 3011, 3020, 4098, 8192 | ForEach-Object { $r = Get-HpiaInstallResult $_; "$($r.State)$([int]$r.Reboot)" }) -join ',') 'ok0,ok1,skip0,skip0,fail0,fail0,fail0,fail0'
Test-Eq '2.0.9 taches : HP, numéro de paquet'     ('{0}|{1}|{2}' -f (Get-HpSoftPaq ([pscustomobject]@{ Name = 'sp99999'; SoftPaqId = 'SP151234' })), (Get-HpSoftPaq ([pscustomobject]@{ ReleaseNotesUrl = 'https://ftp.hp.com/pub/sp140501-141000/sp140999.html' })), (Get-HpSoftPaq ([pscustomobject]@{ Name = 'BIOS' }))) '151234|140999|'
Test-Eq '2.0.9 taches : constructeur, pas de redémarrage forcé' ($code -match "'/applyUpdates', '-silent', '-reboot=disable', '-autoSuspendBitLocker=enable'") $true
# 2.0.9 lot taches : cartes de Maintenance (D8)
$xm = [IO.File]::ReadAllText((Join-Path $root 'src\30-interface-xaml.ps1'), [Text.UTF8Encoding]::new($false))
Test-Eq '2.0.9 taches : jargon retiré de Maintenance' ($xm -match 'catroot2|DataStore|Winsock|"GPO |TRIM sur|\(SMART\)') $false
Test-Eq '2.0.9 taches : carte d''entreprise masquée au départ' ($xm -match 'x:Name="GpForceCard" Visibility="Collapsed"' -and $code -match 'InfoSlow\.InDomain -and [^\n]*?\) \{ \$Ui\.GpForceCard\.Visibility = ''Visible''') $true
Test-Eq '2.0.9 taches : une seule carte de connexion'  ([regex]::Match($xm, '(?s)x:Name="NetCheckBtn".*?x:Name="NetResetBtn"').Value -match 'FixCard') $false

# 2.0.9, B5 : ouverture automatique, variables qui font charger une bibliothèque par tout programme .NET retirées avant l'exe
# (posées par un programme sans droits dans l'environnement du compte, elles s'exécutaient en administrateur)
Import-SrcFunction Get-AutoStartAction, Test-AutoStartAction, Save-AutoStartCommand, Write-FileAtomic
$DotNetEnv = Get-SrcValue 'DotNetEnv'
$as = Get-AutoStartAction 'C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe'
Test-Eq '2.0.9 B5 : passe par un programme non .NET de Windows' ($as.Path -eq (Join-Path ([Environment]::SystemDirectory) 'conhost.exe')) $true
Test-Eq '2.0.9 B5 : tâche à jour reconnue'    (Test-AutoStartAction $as.Path $as.Args 'C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe') $true
Test-Eq '2.0.9 B5 : ancienne tâche refaite'   (Test-AutoStartAction 'C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe' '' 'C:\ProgramData\Oliv_Maintenance\Oliv_Maintenance.exe') $false
$b5 = Join-Path $env:TEMP ('olivm b5 ' + [guid]::NewGuid().ToString('N').Substring(0, 8)); [void][IO.Directory]::CreateDirectory($b5)
try {
    $b5x = Join-Path $b5 'temoin.exe'; $b5o = Join-Path $b5 'vu.txt'
    $b5p = [CodeDom.Compiler.CompilerParameters]::new(); $b5p.GenerateExecutable = $true; $b5p.OutputAssembly = $b5x; $b5p.CompilerOptions = '/target:winexe'
    $b5r = [Microsoft.CSharp.CSharpCodeProvider]::new().CompileAssemblyFromSource($b5p, [string[]]@('using System; class P { static void Main() { string s = ""; foreach (string k in Environment.GetEnvironmentVariables().Keys) { string u = k.ToUpper(); if (u.StartsWith("COR_") || u.StartsWith("COMPLUS_") || u.StartsWith("APPDOMAIN_MANAGER")) s += u + ";"; } string f = System.IO.Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "vu"); System.IO.File.WriteAllText(f + ".tmp", "vu:" + s); System.IO.File.Move(f + ".tmp", f + ".txt"); } }'))
    Test-Eq '2.0.9 B5 : témoin compilé' $b5r.Errors.Count 0
    $b5v = @{ COR_ENABLE_PROFILING = '1'; COR_PROFILER = '{00000000-0000-0000-0000-000000000001}'; COR_PROFILER_PATH = 'C:\absent.dll'; COMPLUS_Version = 'v4.0.30319'; APPDOMAIN_MANAGER_ASM = '' }
    $b5a = Get-AutoStartAction $b5x; Save-AutoStartCommand $b5a
    # sortie jamais redirigée, comme par le Planificateur : redirigée, conhost --headless rend 0 sans rien ouvrir (24 fois sur 24)
    $b5s = [Diagnostics.ProcessStartInfo]::new($b5a.Path, $b5a.Args); $b5s.UseShellExecute = $false; $b5s.CreateNoWindow = $true
    foreach ($k in $b5v.Keys) { $b5s.EnvironmentVariables[$k] = $b5v[$k] }
    [void][Diagnostics.Process]::Start($b5s)
    for ($k = 0; $k -lt 300 -and -not [IO.File]::Exists($b5o); $k++) { Start-Sleep -Milliseconds 100 }
    Test-Eq '2.0.9 B5 : programme ouvert sans ces variables' $(if ([IO.File]::Exists($b5o)) { [IO.File]::ReadAllText($b5o) } else { 'pas ouvert' }) 'vu:'
} finally { Start-Sleep -Milliseconds 200; Remove-Item -LiteralPath $b5 -Recurse -Force -ErrorAction SilentlyContinue }
# 2.0.10 : mise à jour, témoin d'ouverture et copie pour l'utilisateur
Import-SrcFunction Complete-UpdOpen
& {
    $d = Join-Path ([IO.Path]::GetTempPath()) ('olivm_ouv_' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($d)
    try {
        $UpdDlDir = $d; $UpdOkFile = "$d\ouverte.txt"; $UpdTryFile = "$d\essai.txt"; $UpdCopyFile = "$d\copie.json"; $StableExe = "$d\stable.exe"; $AppVersion = '9.9.9'
        [IO.File]::WriteAllText($StableExe, 'x'); [IO.File]::WriteAllText($UpdTryFile, '9.9.9|1'); $vu = @{ T = '' }
        function Copy-UpdUserExe($New, $Target, $Old, $Sha) { $vu.T = "$New|$Target|$Old|$Sha" }; function Get-FileSha256 { 'AB' }; function Write-FileLog { }
        $UpdUI = @{}
        [AppDomain]::CurrentDomain.SetData('OlivMFatal', $true)
        try { Complete-UpdOpen } finally { [AppDomain]::CurrentDomain.SetData('OlivMFatal', $null) }
        Test-Eq '2.0.10 : erreur fatale, pas de témoin'          ([IO.File]::Exists($UpdOkFile)) $false
        [IO.File]::WriteAllText($UpdCopyFile, '{"V":"9.9.9","T":"C:\\T\\Oliv.exe","O":"C:\\T\\Oliv_1.exe"}')
        Complete-UpdOpen
        Test-Eq '2.0.10 : application ouverte, témoin et suivi'  ('{0}|{1}|{2}' -f [IO.File]::ReadAllText($UpdOkFile), [IO.File]::Exists($UpdTryFile), [IO.File]::Exists($UpdCopyFile)) '9.9.9|False|False'
        Test-Eq '2.0.10 : copie pour l''utilisateur une fois ouverte' $vu.T "$StableExe|C:\T\Oliv.exe|C:\T\Oliv_1.exe|AB"
        $vu.T = ''; $UpdUI = @{}; [IO.File]::WriteAllText($UpdCopyFile, '{"V":"9.9.10","T":"C:\\T\\Oliv.exe","O":""}'); Complete-UpdOpen
        Test-Eq '2.0.10 : retour en arrière, fichier de l''utilisateur intact' ('{0}|{1}' -f $vu.T, [IO.File]::Exists($UpdCopyFile)) '|False'
    } finally { [IO.Directory]::Delete($d, $true) }
}
$uh = Get-UpdHelperText @{ n = 'n'; s = 's'; h = 'h'; v = 'v'; rf = 'r'; pv = 'p'; okf = 'o'; tf = 't'; cl = 'c' } 180
Test-Eq '2.0.10 : remplacement, même session, un seul à la fois' ($uh -match 'SessionId -eq \$ses' -and $uh -match 'Oliv_Maintenance_Remplacement' -and $uh -notmatch 'TotalSeconds') $true
Test-Eq '2.0.10 : témoin en fin de démarrage'            ($code -match '(?s)Start-MainWindow.*BeginInvoke\(\[Action\]\{ Complete-UpdOpen \}.*Dispatcher\]::Run\(\)') $true
& {
    # version déjà installée par une autre session : rien de refait, version précédente intacte
    $d = Join-Path ([IO.Path]::GetTempPath()) ('olivm_maj2_' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($d)
    try {
        $v = @{ n = "$d\n.new"; s = "$d\app.cmd"; v = '9.9.9'; rf = "$d\res.txt"; pv = "$d\prev.exe"; okf = "$d\ouverte.txt"; tf = "$d\essai.txt"; cl = "$d\crash.log" }
        [IO.File]::WriteAllText($v.s, 'nouveau'); [IO.File]::WriteAllText($v.n, 'nouveau'); [IO.File]::WriteAllText($v.pv, 'ancien'); $v.h = (Get-FileHash -LiteralPath $v.s -Algorithm SHA256).Hash
        & ([scriptblock]::Create((Get-UpdHelperText $v 1).Replace('Start-Process -FilePath $s', '$null = 1')))
        Test-Eq '2.0.10 : déjà installée par une autre session' ('{0}|{1}|{2}' -f [IO.File]::ReadAllText($v.rf), [IO.File]::ReadAllText($v.pv), [IO.File]::Exists($v.tf)) '9.9.9|ok|ancien|False'
    } finally { [IO.Directory]::Delete($d, $true) }
}
# lanceur : version précédente remise quand la nouvelle n'a jamais été vue ouverte (PC redémarré pendant la surveillance)
$rpT = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'launcher\Lanceur.cs'), $utf8), '(?s)static string RestorePrevious\(string root, string self\)\s*\{.*?\n        \}').Value
if (Test-Prereq ([bool]$rpT) 'Lanceur : RestorePrevious introuvable dans launcher\Lanceur.cs') {
    if (-not ('OlivMTest.LanceurRetour' -as [type])) { Add-Type -TypeDefinition ("using System; using System.IO;`nnamespace OlivMTest { public static class LanceurRetour { public " + $rpT.Replace('__VERSION__', '9.9.9') + ' } }') }
    $rpD = Join-Path ([IO.Path]::GetTempPath()) ('olivm_ret_' + [guid]::NewGuid().ToString('N')); $rpM = "$rpD\MiseAJour"; [void][IO.Directory]::CreateDirectory($rpM)
    try {
        $rpRun = { param([string]$Mark, [bool]$Open)
            [IO.File]::WriteAllText("$rpD\Oliv_Maintenance.exe", 'neuf'); [IO.File]::WriteAllText("$rpM\precedent.exe", 'ancien'); [IO.File]::WriteAllText("$rpM\essai.txt", $Mark)
            [IO.File]::Delete("$rpM\resultat.txt"); [IO.File]::Delete("$rpM\ouverte.txt"); if ($Open) { [IO.File]::WriteAllText("$rpM\ouverte.txt", '9.9.9') }
            $r = [OlivMTest.LanceurRetour]::RestorePrevious($rpD, 'x')
            '{0}|{1}|{2}' -f [bool]$r, [IO.File]::ReadAllText("$rpD\Oliv_Maintenance.exe"), $(if ([IO.File]::Exists("$rpM\resultat.txt")) { [IO.File]::ReadAllText("$rpM\resultat.txt") -replace '\|', ' ' }) }
        $old = [DateTime]::UtcNow.AddHours(-1).Ticks; $now = [DateTime]::UtcNow.Ticks
        Test-Eq '2.0.10 : lanceur, jamais ouverte : précédente remise' (& $rpRun "9.9.9|$old" $false) 'True|ancien|9.9.9 plantage'
        Test-Eq '2.0.10 : lanceur, déjà ouverte, trop tôt, autre version, illisible' (((& $rpRun "9.9.9|$old" $true), (& $rpRun "9.9.9|$now" $false), (& $rpRun "9.9.8|$old" $false), (& $rpRun 'abc' $false)) -join ' ') 'False|neuf| False|neuf| False|neuf| False|neuf|'
    } finally { [IO.Directory]::Delete($rpD, $true) }
}
# 2.0.10 : fichier seul à la racine d'un lecteur, dossier toujours refusé
$rfD = Join-Path ([IO.Path]::GetTempPath()) ('olivm_rf_' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory("$rfD\sous")
try {
    [IO.File]::WriteAllText("$rfD\a.exe", 'x'); [void][_OlivM.SafeFs]::RemoveFile("$rfD\a.exe", $rfD)
    $rfR = 'accepté'; try { [void][_OlivM.SafeFs]::RemoveFile("$rfD\sous", $rfD) } catch { $rfR = 'refusé' }
    $rfT = 'accepté'; try { [_OlivM.SafeFs]::RemoveTree("$env:SystemDrive\olivm-absent") } catch { $rfT = 'refusé' }
    Test-Eq '2.0.10 : RemoveFile, fichier oui, dossier non' ('{0}|{1}|{2}' -f [IO.File]::Exists("$rfD\a.exe"), $rfR, $rfT) 'False|refusé|refusé'
    $rfM = [_OlivM.SafeFs].GetMethod('CheckRoot', [Reflection.BindingFlags]'NonPublic, Static', $null, [type[]]@([string], [bool]), $null)
    $rfN = 'accepté'; try { [void]$rfM.Invoke($null, @("$env:SystemDrive\", $false)) } catch { $rfN = 'refusé' }
    Test-Eq '2.0.10 : racine de lecteur, fichier seul'      ('{0}|{1}' -f $rfM.Invoke($null, @("$env:SystemDrive\", $true)), $rfN) "$env:SystemDrive|refusé"
} finally { [IO.Directory]::Delete($rfD, $true) }
# 2.0.10 : restauration, en échec tant qu'elle n'est pas finie
$crT = Get-WorkerFunctionText 'Invoke-Task_CfgRestore'
Test-Eq '2.0.10 : restauration, échec par défaut'        ([regex]::Matches($crT, '\$Sync\.CfgKo = ')[0].Index -eq $crT.IndexOf('$Sync.CfgKo = 1') -and $crT.IndexOf('$Sync.CfgKo = 1') -lt $crT.IndexOf('Get-Content') -and $crT -notmatch '\$Sync\.CfgKo = 0') $true
Test-Eq '2.0.10 : restauration reproposée, dossier contrôlé' ($cfgDep.IndexOf('$CfgDeployMark') -gt 0 -and $cfgDep -match '-not \$first -and \(\(Test-PathLink \$CfgDeployDir\) -or -not \(Get-DirAclState \$CfgDeployDir\)\)') $true
# 2.0.10 : rapport d'erreur, noms masqués
Import-SrcFunction Get-ReportName
Test-Eq '2.0.10 : rapport, noms masqués'                 ((Get-ReportName @('adm', 'DOM\paul') @('C:\Users\paul.d') @('PC-COMPTA', 'DOM')) -join ',') 'adm,DOM\paul,DOM,paul,paul.d,PC-COMPTA'
# 2.0.10 : Windows Update
Test-Eq '2.0.10 : réseau, redémarrage, question : pas de réparation' ((0x80072EE7L, 0x80072EFDL, 0x80072EE2L, 0x8024401CL, 0x8024402CL, 0x80240016L, 0x80070BC9L, 0x80242016L, 0x80240020L, 0x80070422L | ForEach-Object { (Get-WuRepairKind $_ $false @()).Kind }) -join ',') 'None,None,None,None,None,None,None,None,None,Reset'
$wt = @(@{ Id = 'WuReset' }, @{ Id = 'WuInstall' })
$wa = Get-WuRunResult @() $wt 'Reset' $wl; $wb = Get-WuRunResult @() $wt 'Reset' $wl $true; $wc = Get-WuRunResult @() @(@{ Id = 'WuReset' }) 'Reset' $null
Test-Eq '2.0.10 : ni installée ni retirée, pas réparée'  (($wa, $wb, $wc | ForEach-Object { '{0}/{1}/{2}' -f $_.Tried, $_.Done, $_.Fail.Id }) -join ' ') 'Reset/False/u1 Reset/True/ Reset/True/'
$wf = (Get-WuRunResult @(@{ Id = 'a'; Code = 0x80246007L; Ok = $false }, @{ Id = 'b'; Code = 0x80070070L; Ok = $false }) @(@{ Id = 'WuInstall'; Err = 1 }) '' $null).Fail
Test-Eq '2.0.10 : 2 échecs, le réparable montré'         ('{0}|{1}' -f $wf.Id, $wf.N) 'a|2'
Test-Eq '2.0.10 : réparations oubliées après réussite'   ((Get-SrcFunctionText 'Complete-WuRun') -match '\$WuTried\.Remove') $true
Test-Eq '2.0.10 : service désactivé réactivé'            ((Get-WorkerFunctionText 'Invoke-Task_WuReset') -match "-eq 'Disabled'\)") $true
Test-Eq '2.0.10 : question à l''écran = échec dit'       ($wiT -match '(?s)CanRequestUserInput\) \{\s+Add-WuFail') $true
Test-Eq '2.0.10 : Windows.old interrompu, pas un échec'  ((Get-WorkerFunctionText 'Invoke-Task_WindowsOld') -match '(?s)Start-CleanMgr.*Aborted\) \{ return \}.*throw') $true
$srDir = 'x [SR] Repairing corrupted file [ml:4]"\??\C:\Windows\System32"\[l:5]"a.dll" from store', 'x [SR] Repairing corrupted file [ml:4]"\??\C:\Windows\System32"\[l:5]"b.dll" from store'
Test-Eq '2.0.10 : SFC, fichiers comptés un par un'       ((Get-SfcVerdict 0 $true $srDir).Text -match '^2 fichiers') $true
Test-Eq '2.0.10 : Dell, codes expliqués'                 ((3, 4, 3000, 3001, 3002, 3003 | Where-Object { (Get-DcuInstallResult $_).Text -match 'Dell|administrateur' }).Count) 6
# 2.0.10 : logiciels
Import-SrcFunction ConvertTo-SoftRc
& {
    $Sync = @{ SoftRun = @{} }; function Write-TaskLog { }
    Test-Eq '2.0.10 : redémarrage demandé = réussite'    ('{0}|{1}|{2}|{3}' -f (ConvertTo-SoftRc 5), [bool]$Sync.SoftRun.Reboot, (ConvertTo-SoftRc -1978334967), $Sync.SoftRun.Reboot) '5|False|0|True'
}
$rm10 = Get-WorkerFunctionText 'Invoke-SoftRemoveItem'
Test-Eq '2.0.10 : programmes fermés après le téléchargement' ($rm10.IndexOf('Get-ReinstallPackage') -lt $rm10.IndexOf('Find-SoftLocker') -and (Get-WorkerFunctionText 'Invoke-Task_SoftUpgrade') -match "\`$x\.Mode -ne 'reinstall'\)") $true
Test-Eq '2.0.10 : tous les codes winget lus pareil'      ([regex]::Matches($rm10, '\$rc = & \$run').Count) 0
Import-SrcFunction Get-AppsNormName
Test-Eq '2.0.10 : Python, une version = un logiciel'     (('Python 3.13', 'Python 3.13.1 (64-bit)', 'Python 3.10.4 (64-bit)', 'Mozilla Firefox (x64 fr)', 'Notepad++ 8.6.2' | ForEach-Object { Get-AppsNormName $_ }) -join ',') 'python3.13,python3.13,python3.10,mozillafirefox,notepad'
# 2.0.10 : disques
Test-Eq '2.0.10 : disque pas encore lu, volume non signalé' ('{0}|{1}' -f @(Get-VolumeItem @(@{ Name = 'E:\'; Total = 100GB; Free = 1GB }) $null $null 'C:').Count, @(Get-VolumeItem @(@{ Name = 'C:\'; Total = 100GB; Free = 1GB }) $null $null 'C:').Count) '0|1'
Test-Eq '2.0.10 : micrologiciels reconnus partout'       (('Intel ME Firmware', 'Intel(R) Management Engine', 'Thunderbolt Driver', 'TPM Update', 'Intel ME 16', 'Audio pour me servir' | ForEach-Object { [int](Test-OemFirmware @{ Title = $_ }) }) -join '') '111110'
$dkS = Get-SrcValue 'InfoDiskScript'
if (Test-Prereq ([bool]$dkS) 'InfoDiskScript introuvable') {
    & {
        $pub = [Collections.ArrayList]::new(); function Publish-InfoSlow($Part) { $c = @{}; foreach ($k in $Part.Keys) { $c[$k] = $Part[$k] }; if ($c.Disks) { $c.Txt = ($c.Disks | ForEach-Object { '{0}/{1}/{2}' -f $_.Wear, $_.Temp, [bool]$_.Predict }) -join ' ' }; [void]$pub.Add($c) }
        $mode = @{ Ko = $false }
        function Get-CimInstance { param($ClassName, $Namespace, $Filter, $ErrorAction)
            if ($ClassName -eq 'MSFT_PhysicalDisk') { if ($mode.Ko) { throw 'illisible' }; [pscustomobject]@{ DeviceId = '0'; FriendlyName = 'D'; MediaType = 4; BusType = 11; Size = 1; HealthStatus = 0 } }
            elseif ($ClassName -eq 'Win32_DiskDrive') { [pscustomobject]@{ PNPDeviceID = 'P0'; Index = 0 } }
            elseif ($ClassName -eq 'MSStorageDriver_FailurePredictStatus') { [pscustomobject]@{ InstanceName = 'P0_0'; PredictFailure = $false } } }
        function Get-StorageReliabilityCounter { param($PhysicalDisk, $ErrorAction) [pscustomobject]@{ Wear = 0; Temperature = 41 } }
        $Sync = @{ InfoSlow = @{ Disks = @(@{ Id = '0'; Name = 'D'; Wear = 85; Temp = 39; Predict = $true }) } }
        & ([scriptblock]::Create($dkS))
        Test-Eq '2.0.10 : disques, valeurs gardées puis relues' (($pub | ForEach-Object { $_.Txt }) -join ' > ') '85/39/True > 85/41/False'
        $pub.Clear(); $mode.Ko = $true; & ([scriptblock]::Create($dkS))
        Test-Eq '2.0.10 : disques illisibles, liste gardée'  ('{0}|{1}|{2}' -f $pub.Count, $pub[0].ContainsKey('Disks'), $pub[0].ContainsKey('DiskAt')) '1|False|True'
    }
}
# 2.0.10 : Bluetooth, une même adresse 2 fois = un appareil complété ; batterie du service mains libres
$btS = Get-SrcValue 'BtScript'
if (Test-Prereq ([bool]$btS) 'BtScript introuvable') {
    & {
        $Sync = @{}
        function Get-PnpDevice { param($ErrorAction) foreach ($i in 'BTHENUM\DEV_AABBCCDDEEFF\1', 'BTHLE\DEV_AABBCCDDEEFF\2', 'BTHENUM\DEV_112233445566\3', 'BTHENUM\{0000111E-0000}\4&112233445566_C0') { [pscustomobject]@{ InstanceId = $i; Class = 'Bluetooth'; Present = $true; FriendlyName = 'X'; Status = 'OK' } } }
        function Get-PnpDeviceProperty { param($InstanceId, $KeyName, $ErrorAction)
            [pscustomobject]@{ Data = $(if ($KeyName -match '^\{104EA') { if ($InstanceId -like 'BTHLE*') { 70 } elseif ($InstanceId -like '*111E*') { 55 } } elseif ($KeyName -match '^\{83DA') { $true } else { 'c' }) } }
        & ([scriptblock]::Create($btS))
        Test-Eq '2.0.10 : Bluetooth, batteries'          (($Sync.Bt.Items | ForEach-Object { '{0}:{1}' -f $_.Mac, $_.Bat }) -join ' ') 'AABBCCDDEEFF:70 112233445566:55'
    }
}
Test-Eq '2.0.10 : mots de passe, casse comparée'         ((Get-SrcFunctionText 'Read-AccPassword') -match 'Password -cne') $true
Test-Eq '2.0.10 : tri jamais sur une propriété de table' ($code -match 'Sort-Object At -Descending') $false
# 2.0.10 : débit réseau par processus, jamais lu quand la collecte est inactive ; tailles au-delà de 260 caractères
[_OlivM.NetMon]::Reset(); [void][_OlivM.NetMon]::RateByPid(); Start-Sleep -Milliseconds 300; [void][_OlivM.NetMon]::RateByPid(); Start-Sleep -Milliseconds 300; $nmR = [_OlivM.NetMon]::RateByPid(); [_OlivM.NetMon]::Reset()
Test-Eq '2.0.10 : débits plausibles'                     (@($nmR.Values | Where-Object { $_ -gt 50e9 }).Count) 0
$lpD = Join-Path ([IO.Path]::GetTempPath()) ('olivm_long_' + [guid]::NewGuid().ToString('N')); $lpF = $lpD + ('\' + 'a' * 100) * 3
try {
    & "$env:windir\System32\cmd.exe" /d /c "mkdir `"\\?\$lpF`" & echo 12345678>`"\\?\$lpF\f.txt`"" | Out-Null
    $lpM = [_OlivM.DirSize]::Measure($lpD, $false)
    Test-Eq '2.0.10 : taille, chemin très long compté'   ('{0}|{1}' -f $lpM[2], ($lpM[0] -gt 0)) '1|True'
} finally { & "$env:windir\System32\cmd.exe" /d /c "rmdir /s /q `"\\?\$lpD`"" | Out-Null }
Import-SrcFunction Set-SoftBarWidth
& {
    function New-Thickness($A, $B, $C, $D) { "$A,$B,$C,$D" }
    $SoftUI = @{ ViewBar = @{ Width = 0; Margin = '' } }; Set-SoftBarWidth 538; $a = '{0}/{1}' -f $SoftUI.ViewBar.Width, $SoftUI.ViewBar.Margin
    Set-SoftBarWidth 1100
    Test-Eq '2.0.10 : applications, tri sur sa ligne si étroit' ('{0} {1}/{2}' -f $a, [double]::IsNaN($SoftUI.ViewBar.Width), $SoftUI.ViewBar.Margin) '538/0,0,0,8 True/0,0,10,0'
}
Test-Eq '2.0.10 : barres d''en-tête, chaque nom existe'  (@([regex]::Matches([regex]::Match($code, '(?s)\$HeadBar = @\{.*?\n\s*function').Value, '(\w+) = @\{ Min') | Where-Object { $code -notmatch ('<DockPanel x:Name="{0}"' -f $_.Groups[1].Value) }).Count) 0
# 2.0.11 : logiciel ouvert pendant sa mise à jour (« Redémarrez l'application pour terminer ») : dit « installé » mais encore
# proposé, et relancer l'installation ne changeait rien
Import-SrcFunction Test-SoftWait, Set-SoftWait, Get-SoftUpdate, Complete-SoftWait, Update-SoftWaitState, Get-SoftRunSummary, Get-SoftItemText, Get-SoftRunBalance, Get-SoftKey, Start-SoftSearch, Stop-SoftSearch, Get-Plural
& {
    $h = @{ Id = 'Microsoft.Teams'; Src = 'winget'; From = '1.0'; To = '2.0' }; $o = '{"Id":"X.Y","Src":"winget","From":"1.0","To":"2.0"}' | ConvertFrom-Json
    Set-SoftWait $h; Set-SoftWait $o
    Test-Eq '2.0.11 : repère posé sur une table et un objet relu' ('{0}|{1}' -f (Test-SoftWait $h 9999), (Test-SoftWait $o 9999)) 'True|True'
    Test-Eq '2.0.11 : version plus récente, reproposée'  (Test-SoftWait @{ To = '3.0'; Wait = '2.0'; WaitAt = $h.WaitAt } 9999) $false
    $at = [DateTime]::Now.AddMinutes(-10).ToString('o')
    Test-Eq '2.0.11 : PC redémarré depuis, reproposée'    ('{0}|{1}' -f (Test-SoftWait @{ To = '2.0'; Wait = '2.0'; WaitAt = $at } 300), (Test-SoftWait @{ To = '2.0'; Wait = '2.0'; WaitAt = $at } 900)) 'False|True'
    Test-Eq '2.0.11 : après 24 h, reproposée'             (Test-SoftWait @{ To = '2.0'; Wait = '2.0'; WaitAt = [DateTime]::Now.AddHours(-25).ToString('o') } 1e7) $false
    $h.WaitAt = [DateTime]::Now.ToString('o')
    $Sync = @{ WgResult = @{ Apps = @($h, @{ Id = 'A'; Src = 'winget'; From = '1'; To = '2' }) } }
    Test-Eq '2.0.11 : « Installer tout » sans les logiciels à rouvrir' ((@(Get-SoftUpdate) | ForEach-Object { $_.Id }) -join ',') 'A'
    # bilan honnête, puis logiciel rouvert
    $it = @{ 'Microsoft.Teams' = @{ State = 'pend'; Name = 'Teams'; From = '1.0' }; A = @{ State = 'ok'; Name = 'A' } }
    $Sync.SoftRun = @{ Items = $it }; $SoftUI = @{ Done = @{ Ok = 1; Wait = 1; Fail = 0; Skip = 0 }; RmWatch = @{ 'Microsoft.Teams' = @{} } }
    Test-Eq '2.0.11 : résumé et état de la ligne'         ('{0}|{1}' -f (Get-SoftRunSummary $false), (Get-SoftItemText $it['Microsoft.Teams']).Text) 'Dernière mise à jour : 1 mis à jour, 1 à rouvrir pour finir|à rouvrir pour finir'
    Test-Eq '2.0.11 : bilan du journal'                   ((@(Get-SoftRunBalance @(@{ Id = 'Microsoft.Teams'; Name = 'Teams' }, @{ Id = 'A'; Name = 'A' }) $it) | ForEach-Object { $_.Text }) -join ' / ') '1 logiciel à rouvrir pour finir la mise à jour : Teams. / 1/2 logiciels mis à jour.'
    Update-SoftWaitState @($h); $a = "$($SoftUI.Done.Wait)$($it['Microsoft.Teams'].State)"
    Update-SoftWaitState @(@{ Id = 'Microsoft.Teams'; From = '2.0' }); Complete-SoftWait 'Microsoft.Teams'
    Test-Eq '2.0.11 : liste relue, logiciel rouvert compté une fois' ('{0} {1}{2} {3} {4}' -f $a, $SoftUI.Done.Wait, $it['Microsoft.Teams'].State, $SoftUI.Done.Ok, $SoftUI.RmWatch.Count) '1pend 0ok 2 0'
}
# 2.0.11 : clic sur Rechercher jamais perdu pendant une lecture de la liste
& {
    function Close-BgJob { }; function Update-SoftStatus { }; function Write-UiLog { }; function Add-SessionEvent { }; function Update-SoftView { }
    $BgJobs = @{ Soft = @{ PS = $null } }; $SoftUI = @{ Done = @{ Ok = 1 } }; $Sync = @{ WgRunning = $true; WgListOnly = $true }
    Start-SoftSearch -ListOnly; $a = [bool]$SoftUI.SearchAfter; Start-SoftSearch
    Test-Eq '2.0.11 : recherche demandée pendant une lecture, gardée' ('{0}|{1}' -f $a, [bool]$SoftUI.SearchAfter) 'False|True'
    $SoftUI.SearchAfter = $false; $Sync.WgListOnly = $false; Start-SoftSearch
    Test-Eq '2.0.11 : recherche complète déjà en cours, pas doublée' ([bool]$SoftUI.SearchAfter) $false
    $SoftUI.SearchAfter = $true; Stop-SoftSearch
    Test-Eq '2.0.11 : annuler oublie la demande'          ([bool]$SoftUI.SearchAfter) $false
}
$bjd = [regex]::Match($code, '(?m)^    Soft    = \{.*$').Value
Test-Eq '2.0.11 : demande gardée lancée en premier'      ($bjd.IndexOf('SearchAfter') -gt 0 -and $bjd.IndexOf('SearchAfter') -lt $bjd.IndexOf('RelistAfter')) $true
Test-Eq '2.0.11 : liste relue après une mise à jour'     ($code -match '(?s)Update-SoftAfterChange \$gone.{0,400}if \(\$SoftUI\.Done\) \{.{0,200}Start-SoftSearch -ListOnly') $true
Test-Eq '2.0.11 : bilan gardé pendant la relecture'      ((Get-SrcFunctionText 'Start-SoftSearch') -match 'if \(-not \$ListOnly\) \{ \$SoftUI\.Done = \$null') $true
Test-Eq '2.0.11 : réponse de winget fait foi'            ($code -match '\(\$n\.Match -or "\$\(\$n\.Src\)" -ne ''winget''\)') $true
Test-Eq '2.0.11 : suivi en tâche de fond sans effet sur la mise à jour' ($code -match "'SoftNotes', 'SoftVer'") $true
Test-Eq '2.0.11 : lecture ratée, liste précédente gardée' ($code -match '(?s)if \(\$Sync\.WgListOnly -and \$r\.Error -and \$Sync\.WgPrev -and -not \$Sync\.WgPrev\.Error\) \{ Write-Ignored [^\n]+\}\s+else \{ \$Sync\.WgResult = \$r \}') $true
# ---------- 2.0.12 : rapports d'erreur n° 8 à 14
# n° 12 : installation MSI d'un autre programme en cours (1618), attendue puis mise à jour relancée
Invoke-Expression (Get-WorkerFunctionText 'Wait-MsiFree')
& {
    $Sync = @{ Cancel = $false }; $mn = 'Local\olivm-test-' + [guid]::NewGuid().ToString('N')
    Test-Eq '2.0.12 : aucune installation en cours'       (Wait-MsiFree 5 $mn) $true
    $mj = Start-Job -ArgumentList $mn { param($n) $m = [Threading.Mutex]::new($true, $n); 'pris'; Start-Sleep -Seconds 60; $m.ReleaseMutex() }
    try {
        $t0 = [DateTime]::Now; while (-not @(Receive-Job $mj -Keep).Count -and ([DateTime]::Now - $t0).TotalSeconds -lt 30) { Start-Sleep -Milliseconds 200 }
        Test-Eq '2.0.12 : autre installation, délai dépassé'   (Wait-MsiFree 1 $mn) $false
        $Sync.Cancel = $true; Test-Eq '2.0.12 : attente interrompue' (Wait-MsiFree 60 $mn) $false; $Sync.Cancel = $false
        Stop-Job $mj
        Test-Eq '2.0.12 : installation finie, reprise'         (Wait-MsiFree 30 $mn) $true
    } finally { Remove-Job $mj -Force }
}
$su12 = Get-WorkerFunctionText 'Invoke-Task_SoftUpgrade'
Test-Eq '2.0.12 : 1618 relancé avec les mêmes arguments'  ($su12 -match '(?s)while \(\$rc -eq -1978334974 .*?Wait-MsiFree.*?Invoke-SoftWinget \$x \$wg \$argsRun \$onLine') $true
# n° 14 : mise à jour refusée par l'éditeur (0x8A150114), ni échec ni reproposée
Import-SrcFunction 'Get-SoftEditorDone'
& {
    $l = @(@{ Id = 'a'; Name = 'A'; Src = 'winget' }, @{ Id = 'b'; Name = 'B'; Src = 'winget' })
    $r = @(Get-SoftEditorDone $l @{ a = @{ State = 'skip'; Phase = 'editeur' }; b = @{ State = 'skip'; Phase = 'interrompu' } })
    Test-Eq '2.0.12 : refus de l''éditeur, seul exclu'       ('{0}|{1}|{2}' -f $r.Count, $r[0].Id, $r[0].Src) '1|a|winget'
}
Test-Eq '2.0.12 : état lisible du refus'                  (Get-SoftItemText @{ State = 'skip'; Phase = 'editeur' }).Text 'à mettre à jour depuis le logiciel'
Test-Eq '2.0.12 : refus de l''éditeur, pas une erreur'      ($su12 -match '(?s)\$rc -eq -1978334956\) \{.{0,400}''WARN''') $true
Test-Eq '2.0.12 : exclu à la fin de la tâche'             ((Get-SrcFunctionText 'Complete-Run') -match 'Get-SoftEditorDone \$Sync\.Params\.Soft \$Sync\.SoftRun\.Items') $true
# n° 8 à 10 : winget sans catalogue (0x8A15000F) ou refusé : catalogue remis en place, puis HP Image Assistant pris chez HP
Test-Eq '2.0.12 : catalogue winget réparé (auto et bouton)' ([regex]::Matches($oemSrc, '\$rc -eq -1978335217 -and \(Repair-WingetSource \$wg\)').Count) 2
Test-Eq '2.0.12 : HPIA direct en secours (auto et bouton)' ([regex]::Matches($oemSrc, 'Install-HpiaDirect\b').Count) 4
Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^function Get-HpiaUrl\b.*?^\}').Value)
Test-Eq '2.0.12 : HPIA, version la plus récente'          (Get-HpiaUrl 'a href="https://hpia.hpcloud.hp.com/downloads/hpia/hp-hpia-5.3.7.exe" b "https://hpia.hpcloud.hp.com/downloads/hpia/hp-hpia-5.3.10.exe"') 'https://hpia.hpcloud.hp.com/downloads/hpia/hp-hpia-5.3.10.exe'
Test-Eq '2.0.12 : HPIA, autre site refusé'                (Get-HpiaUrl '"https://exemple.com/hp-hpia-9.0.0.exe" "http://hpia.hpcloud.hp.com/hp-hpia-9.0.0.exe" "https://faux-hp.com/hp-hpia-9.0.0.exe"') ''
Test-Eq '2.0.12 : HPIA, signature HP exigée avant exécution' ($oemSrc -match '(?s)function Install-HpiaDirect.*?AppDirSafe.*?Get-AuthenticodeSignature.*?O="\?HP Inc.*?throw.*?Invoke-Native \$f') $true
# n° 11 : Defender arrêté (0x800106BA), réglage non modifié sans erreur ni nouvelle proposition
Import-SrcFunction 'Test-DefenderOff'
Test-Eq '2.0.12 : Defender arrêté reconnu'                (Test-DefenderOff "L'opération a échoué avec l'erreur suivante : 0x800106ba. Opération : Set-MpPreference.") $true
Test-Eq '2.0.12 : autre erreur Defender'                  (Test-DefenderOff 'Accès refusé (0x80070005)') $false
Test-Eq '2.0.12 : Defender arrêté, avertissement'         ((Get-SrcFunctionText 'Invoke-TweakChange') -match '(?s)Test-DefenderOff.*?\$R\.Enabled = \$false.*?''WARN''') $true
Test-Eq '2.0.12 : bilan exact de l''optimisation'          ((Get-SrcFunctionText 'Start-OvOptimize') -match 'Write-TweakBatchResult \$df ''Optimisation''') $true
# n° 13 : pilote installé sans erreur mais toujours proposé par Windows Update : plus reproposé
Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^function Get-WuDriverDone\b.*?^\}').Value); Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^function Add-WuDriverDone\b.*?^\}').Value)
& {
    $td = Join-Path ([IO.Path]::GetTempPath()) ('olivm-pil-' + [guid]::NewGuid().ToString('N')); $Sync = @{ LogRoot = $td }
    try {
        Test-Eq '2.0.12 : aucun pilote mémorisé'              @(Get-WuDriverDone).Count 0
        Add-WuDriverDone 'wu:aaa'; Add-WuDriverDone 'wu:bbb'; Add-WuDriverDone 'wu:aaa'
        Test-Eq '2.0.12 : pilotes mémorisés une fois'         ((@(Get-WuDriverDone) | Sort-Object) -join ',') 'wu:aaa,wu:bbb'
    } finally { if (Test-Path -LiteralPath $td) { Remove-Item -LiteralPath $td -Recurse -Force } }
}
Test-Eq '2.0.12 : pilote déjà installé écarté'            ($oemSrc -match '(?s)function Get-WuDriverItem.*?\$done -contains "wu:\$\(\$u\.Identity\.UpdateID\)"' -and $oemSrc -match 'if \(\[int\]\$ur\.ResultCode -eq 2\) \{ Add-WuDriverDone \$k \}') $true
# pilotes graphiques NVIDIA et AMD
foreach ($n in 'ConvertTo-NvVersion', 'Get-NvProduct', 'Get-AmdState', 'Test-GpuUrl', 'Get-GpuInstallResult') { Invoke-Expression ([regex]::Match($oemSrc, "(?ms)^function $n\b.*?^\}").Value) }
Test-Eq 'GPU : version NVIDIA'                            ((@('32.0.16.2147', '32.0.15.9649', '31.0.15.0123', '27.21.14.5671', 'x') | ForEach-Object { ConvertTo-NvVersion $_ }) -join ',') '621.47,596.49,501.23,456.71,'
& {
    $pr = "<LookupValue ParentID=`"101`"><Name>GeForce GTX 1050</Name><Value>826</Value></LookupValue><LookupValue ParentID=`"102`">`r<Name>GeForce GTX 1050</Name>`r<Value>837</Value></LookupValue><LookupValue ParentID=`"119`"><Name>RTX A2000</Name><Value>1058</Value></LookupValue><LookupValue ParentID=`"122`"><Name>NVIDIA RTX A2000</Name><Value>967</Value></LookupValue><LookupValue ParentID=`"123`"><Name>GeForce RTX 3060 Laptop GPU</Name><Value>940</Value></LookupValue><LookupValue ParentID=`"120`"><Name>GeForce RTX 3060</Name><Value>942</Value></LookupValue>"
    $se = '<LookupValue RequiresProduct="True" ParentID="1" IsSelectLess="False"><Name>GeForce 10 Series</Name><Value>101</Value></LookupValue><LookupValue RequiresProduct="True" ParentID="1"><Name>GeForce 10 Series (Notebooks)</Name><Value>102</Value></LookupValue>'
    $g = { param($n, $l) $x = Get-NvProduct $n $pr $se $l; if ($x) { "$($x.Psid)/$($x.Pfid)" } else { 'absent' } }
    Test-Eq 'GPU : carte de bureau'                       (& $g 'NVIDIA GeForce GTX 1050' $false) '101/826'
    Test-Eq 'GPU : même nom sur un portable'              (& $g 'NVIDIA GeForce GTX 1050' $true) '102/837'
    Test-Eq 'GPU : carte Laptop GPU'                      (& $g 'NVIDIA GeForce RTX 3060 Laptop GPU' $true) '123/940'
    Test-Eq 'GPU : portable sans variante'                (& $g 'NVIDIA GeForce RTX 3060' $true) '120/942'
    Test-Eq 'GPU : nom exact d''abord'                     (& $g 'NVIDIA RTX A2000' $false) '122/967'
    Test-Eq 'GPU : carte inconnue'                        (& $g 'NVIDIA GeForce RTX 9999' $false) 'absent'
}
Test-Eq 'GPU : AMD, version plus récente'                 (Get-AmdState '26.10.1' '26.10.01.02-261001a-1C-AMD-Software-Adrenalin-Edition' '26.20' '26.12.1') 'new'
Test-Eq 'GPU : AMD à jour'                                (Get-AmdState '26.12.1' '26.20.01.02-261214a-1C-AMD-Software-Adrenalin-Edition' '26.20' '26.12.1') 'same'
Test-Eq 'GPU : AMD du fabricant du PC laissé'             (Get-AmdState '26.10.44.03' '26.10.44.03-261118a-206215C-Lenovo' '26.20' '26.12.1') 'oem'
Test-Eq 'GPU : AMD, branche comparée'                     (Get-AmdState '26.10.44.03' '26.10.44.03-261118a-206215C' '26.20' '26.12.1') 'new'
Test-Eq 'GPU : AMD sans version'                          (Get-AmdState '' '' '26.20' '26.12.1') 'same'
Test-Eq 'GPU : adresses acceptées'                        ((@(@('nvidia', 'https://us.download.nvidia.com/Windows/621.47/a.exe'), @('nvidia', 'https://download.nvidia.com.faux.com/a.exe'), @('nvidia', 'http://us.download.nvidia.com/a.exe'), @('amd', 'https://drivers.amd.com/drivers/a.exe'), @('amd', 'https://faux.com/https://drivers.amd.com/a.exe')) | ForEach-Object { Test-GpuUrl $_[0] $_[1] }) -join ',') 'True,False,False,True,False'
Test-Eq 'GPU : bilans d''installation'                     ((@(@('nvidia', 0, $true), @('nvidia', 1, $true), @('nvidia', 0, $false), @('nvidia', 1, $false), @('nvidia', 0, $false, $true), @('nvidia', -436207360, $false), @('nvidia', 5, $false), @('amd', 0, $false), @('amd', 0, $true), @('amd', 173, $false), @('amd', 3010, $true), @('amd', 0, $false, $true)) | ForEach-Object { $r = Get-GpuInstallResult $_[0] $_[1] $_[2] ([bool]$_[3]); '{0}{1}' -f $r.State, $(if ($r.Reboot) { '+R' } else { '' }) }) -join ',') 'ok,ok+R,fail,ok+R,ok,fail,fail,fail,ok,fail,ok+R,ok'
Test-Eq 'GPU : signature exigée avant exécution'          ($oemSrc -match '(?s)foreach \(\$k in \$gpuIds\).*?AppDirSafe.*?Test-GpuUrl.*?Save-GpuFile.*?Get-AuthenticodeSignature.*?NVIDIA Corporation.*?Advanced Micro Devices.*?throw.*?Invoke-Native \$run') $true
Test-Eq 'GPU : pas pris pour un paquet Lenovo'            ($oemSrc -match "-notmatch '\^\(wu\|dell\|hp\|gpu\):'") $true
# ---------- 2.0.13 : ouverture de session par défaut, bandeau des logiciels, Windows 11 forcé, statistiques désactivables
Import-SrcFunction Get-AutoStartDefault, Read-SessionMark, Test-W11Offer, Test-W11PublicEdition, Clear-W11Image, Test-SoftUpdBusy
Test-Eq '2.0.13 : ouverture de session, par défaut'    ((@(@($null, $false, $false), @($null, $false, $true), @(0, $false, $false), @(1, $false, $false), @($null, $true, $false)) | ForEach-Object { Get-AutoStartDefault $_[0] $_[1] $_[2] }) -join ',') 'set,keep,none,none,none'
& {
    $d = Join-Path ([IO.Path]::GetTempPath()) ('olivm_13_' + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($d)
    try {
        $f = "$d\ouverture.txt"; $r = @(Read-SessionMark $f ([DateTime]::Now))
        [IO.File]::WriteAllText($f, '1'); $r += Read-SessionMark $f ([DateTime]::Now); $r += [IO.File]::Exists($f)
        [IO.File]::WriteAllText($f, '1'); $r += Read-SessionMark $f ([DateTime]::Now.AddHours(1))
        Test-Eq '2.0.13 : témoin d''ouverture de session' ($r -join ',') 'False,True,False,False'
        # vraie commande de la tâche : témoin écrit à côté de l'exe
        $c = "$d\ouverture.cmd"; [IO.File]::WriteAllText($c, ((Get-AutoStartAction "$d\absent.exe").Text -replace '(?m)^start .*$', ''), [Text.Encoding]::ASCII)
        & "$env:windir\System32\cmd.exe" /d /c "`"$c`"" | Out-Null
        Test-Eq '2.0.13 : témoin écrit par la commande'  ([IO.File]::Exists($f)) $true
        foreach ($n in 'a.iso', 'b.iso', 'c.part') { [IO.File]::WriteAllText("$d\$n", 'x') }; [IO.File]::Delete($f); [IO.File]::Delete($c)
        [IO.File]::SetLastWriteTime("$d\b.iso", [DateTime]::Now.AddDays(-8)); Clear-W11Image $d 19045 ([DateTime]::Now)
        $l = (Get-ChildItem -LiteralPath $d -File | ForEach-Object Name) -join ','; Clear-W11Image $d 26100 ([DateTime]::Now)
        Test-Eq '2.0.13 : image de Windows 11 nettoyée' ('{0}|{1}' -f $l, @(Get-ChildItem -LiteralPath $d -File).Count) 'a.iso|0'
    } finally { [IO.Directory]::Delete($d, $true) }
}
Test-Eq '2.0.13 : ouverture de session réduite'        ((Get-SrcFunctionText 'Start-MainWindow') -match '\$startMin = \(\$Tray\.StartMin -or \$session -or') $true
& {
    $Sync = @{ Running = $false; Selected = @() }; $RunCur = @{ Upd = $false }; $RunQueue = [Collections.Generic.List[object]]::new(); $r = @(Test-SoftUpdBusy)
    $RunQueue.Add(@{ Ids = @('SoftUpgrade') }); $r += Test-SoftUpdBusy
    $RunQueue.Add(@{ Ids = @('SoftUpgrade'); Upd = $true }); $r += Test-SoftUpdBusy; $RunQueue.Clear()
    $Sync.Running = $true; $Sync.Selected = @('SoftUpgrade'); $RunCur.Upd = $true; $r += Test-SoftUpdBusy
    Test-Eq '2.0.13 : mises à jour en cours ou en file' ($r -join ',') 'False,False,True,True'
}
Test-Eq '2.0.13 : bandeau retiré au lancement'         ((Get-SrcFunctionText 'Update-SoftUpdBanner') -match 'Test-SoftUpdBusy' -and (Get-SrcFunctionText 'Start-SoftUpgrade') -match 'Upd = \$true' -and (Get-SrcFunctionText 'Start-SoftUpgrade') -match 'Update-SoftUpdBanner') $true
Test-Eq '2.0.13 : Windows 11, postes concernés'        ((@(@(19045, 'AMD64', 'Client'), @(26100, 'AMD64', 'Client'), @(19045, 'x86', 'Client'), @(17763, 'AMD64', 'Server')) | ForEach-Object { Test-W11Offer $_[0] $_[1] $_[2] }) -join ',') 'True,False,False,False'
Test-Eq '2.0.13 : Windows 11, éditions'                (('Core', 'Professional', 'Education', 'Enterprise', 'EnterpriseS', 'IoTEnterpriseS' | ForEach-Object { Test-W11PublicEdition $_ }) -join ',') 'True,True,True,False,False,False'
$w11S = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\75-installation-reseau.ps1'), $utf8), "(?s)\`$W11Script = [^\r\n]*@'\r?\n(.*?)\r?\n'@").Groups[1].Value
foreach ($n in 'Set-W11Bypass', 'Test-W11Language') { . ([scriptblock]::Create([regex]::Match($w11S, "(?ms)^function $n\b.*?\}\r?`$(?=\r?\n(#|try))").Value)) }
Test-Eq '2.0.13 : Windows 11, langue de l''image'      ('{0},{1},{2},{3}' -f (Test-W11Language 'fr-FR' @('fr-fr')), (Test-W11Language 'fr-FR' @('en-US')), (Test-W11Language 'fr-FR' @()), (Test-W11Language '' @('en-US'))) 'True,False,True,True'
& {
    # écrit dans une clé d'essai du compte, jamais dans HKLM
    $n = 'Software\OlivMTest_' + [guid]::NewGuid().ToString('N'); $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($n)
    try {
        $ac = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags'; $k.CreateSubKey("$ac\CompatMarkers\x").Close(); $k.CreateSubKey("$ac\Layers").Close()
        Set-W11Bypass $k; Set-W11Bypass $k
        $o = { param($p) $x = $k.OpenSubKey($p); if ($x) { $x.Close(); $true } else { $false } }
        $h = $k.OpenSubKey("$ac\HwReqChk"); $v = @($h.GetValue('HwReqChkVars')) -join ','; $h.Close(); $h = $k.OpenSubKey('SYSTEM\Setup\MoSetup'); $a = $h.GetValue('AllowUpgradesWithUnsupportedTPMOrCPU'); $h.Close()
        Test-Eq '2.0.13 : Windows 11, contrôles levés' ('{0}|{1}|{2}|{3}' -f (& $o "$ac\CompatMarkers"), (& $o "$ac\Layers"), $v, $a) 'False|True|SQ_SecureBootCapable=TRUE,SQ_SecureBootEnabled=TRUE,SQ_TpmVersion=2,SQ_RamMB=8192|1'
    } finally { $k.Close(); [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($n, $false) }
}
Test-Eq '2.0.13 : Windows 11, contrôles avant ouverture' ($w11S -match '(?s)Get-WindowsImage.*Test-W11Language.*Get-AuthenticodeSignature.*O=Microsoft Corporation.*Set-W11Bypass\s.*Start-Process -FilePath \$exe') $true
Test-Eq '2.0.13 : statistiques désactivables'          ((Get-SrcFunctionText 'Start-StatPing') -match '^[^\n]*\n\s*if \(-not \$Tray\.Stats' -and (Get-SrcFunctionText 'Read-TraySetting') -match "GetValue\('Statistiques', 1\)" -and $par -match 'SetUI\.Stats = Add-SettingsChoice') $true
# ---------- 2.0.14 : une seule progression en bas, actions longues dans la file, plus de ligne « journal »
Import-SrcFunction Select-FooterActivity, Test-JobPending, Get-RunJob, Test-RunBusy, Get-RunSignature, ConvertTo-RunKey, Get-RunDuplicate, Test-QueueBlocked, Clear-RunQueue, Edit-RunQueue
. ([scriptblock]::Create(((Get-SrcFunctionText 'Start-RunItem') -replace 'function Start-RunItem', 'function Start-RunItem14')))
. ([scriptblock]::Create(((Get-SrcFunctionText 'Request-Run') -replace 'function Request-Run', 'function Request-Run14' -replace 'Start-RunItem ', 'Start-RunItem14 ')))
Test-Eq '2.0.14 : une seule activité affichée'     ((@(@(@('WuSearch', 'OemSearch', 'BitLocker'), $false, ''), @(@('WuSearch', 'BitLocker'), $true, ''), @(@('WuSearch', 'AvScan'), $false, 'AvScan'), @(@('BitLocker', 'WuSearch'), $false, ''), @(@('WuSearch', 'Queue'), $false, ''), @(@(), $false, ''), @(@('Nouvelle'), $false, '')) | ForEach-Object { '[' + (Select-FooterActivity $_[0] $_[1] $_[2]) + ']' }) -join '') '[WuSearch][][AvScan][WuSearch][Queue][][Nouvelle]'
& {
    $BgJobs = @{}; $RunQueue = [Collections.Generic.List[object]]::new(); $RunCur = @{ Sig = $null; Upd = $false; Job = ''; Label = '' }; $ChainState = @{ Started = 0 }
    $Sync = @{ Running = $false; OemInstalling = $false; OemRunning = $false; RebootAt = $null }; $l = [Collections.Generic.List[string]]::new()
    function Update-QueueInfo { }; function Update-QueueWindow { }; function Write-UiLog { }; function Show-Toast { }
    function Go14($A) { $l.Add("go:$A"); $BgJobs["$A"] = 1 }; function Drop14 { $l.Add('drop') }
    $it = { param($k) @{ Kind = 'Job'; Key = $k; Ids = @($k); Go = 'Go14'; Arg = $k; Drop = 'Drop14'; Label = $k } }
    $r = @(Request-Run14 (& $it 'AvScan')); $r += Request-Run14 (& $it 'W11'); $r += Request-Run14 (& $it 'Dns'); $r += Request-Run14 (& $it 'W11'); $r += Request-Run14 (& $it 'AvScan')
    Test-Eq '2.0.14 : actions l''une après l''autre' ('{0}|{1}|{2}|{3}' -f ($l -join ','), $RunQueue.Count, ($r -join ','), (Get-RunJob)) 'go:AvScan|2|True,True,True,False,False|AvScan'
    Test-Eq '2.0.14 : en cours ou en file'          ('{0},{1},{2}' -f (Test-JobPending 'AvScan'), (Test-JobPending 'W11'), (Test-JobPending 'WinLang')) 'True,True,False'
    Edit-RunQueue 0 0; Clear-RunQueue 'essai'
    Test-Eq '2.0.14 : retirée de la file, remise en état' (($l | Select-Object -Skip 1) -join ',') 'drop,drop'
    $BgJobs.Clear(); Test-Eq '2.0.14 : file libre à la fin' ('{0}|{1}' -f (Test-RunBusy), (Get-RunJob)) 'False|'
}
$long = 'AvScan', 'BitLocker', 'Dns', 'OemTool', 'OffLang', 'W11', 'WinLang'
Test-Eq '2.0.14 : opérations longues par la file'  (@($long | Where-Object { $code -notmatch "Request-Run @\{ Kind = 'Job'; Key = '$_'" }) -join ',') ''
# fonction de lancement et de retrait nommées dans la file : toutes définies
$jf = @([regex]::Matches($code, "(?:Go|Drop) = '([\w-]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
Test-Eq '2.0.14 : fonctions de la file définies'   ('{0}|{1}' -f ($jf.Count -ge 7), (@($jf | Where-Object { $code -notmatch "(?m)^function $_\b" }) -join ',')) 'True|'
# problème signalé : bandeau retiré, sauf autre erreur arrivée entre-temps
Import-SrcFunction Close-ReportedBanner
& {
    function Close-ErrorBanner { $ErrBanner.Row = $null }; function Hide-WuFailBanner { $WuFailUI.Row = $null }
    $r = @(foreach ($c in @(@('A', 'A', 'W'), @('A', 'B', 'W'), @('W', 'B', 'W'), @('', '', ''))) {
        $ErrBanner = @{ Row = 1; Last = $c[1] }; $WuFailUI = @{ Row = 1; Msg = $c[2] }; Close-ReportedBanner $c[0]; '{0}{1}' -f [int][bool]$ErrBanner.Row, [int][bool]$WuFailUI.Row })
    Test-Eq '2.0.14 : bandeau retiré une fois signalé' ($r -join ',') '01,11,10,11'
    $rs = [IO.File]::ReadAllText((Join-Path $root 'src\95b-rapport-erreur.ps1'), $utf8)
    Test-Eq '2.0.14 : bandeau retiré, envoi réussi seulement' ($rs -match '(?s)if \(\$r -and \$r\.Ok\) \{(?:(?!\} else \{).)*Close-ReportedBanner') $true
}
# Sort-Object 5.1 : ordre d'origine gardé à égalité
$k0 = @(1..6 | ForEach-Object { [pscustomobject]@{ N = $_ } })
Test-Eq '2.0.14 : cartes fondues, ordre gardé'     ('{0}|{1}' -f (@($k0 | Sort-Object { $false }, { 0 }, { [array]::IndexOf($k0, $_) } | ForEach-Object { $_.N }) -join ''), ($par -match 'GetRow\(\$_\) \}, \{ \[array\]::IndexOf\(\$k0, \$_\) \}')) '123456|True'
Test-Eq '2.0.14 : plus de ligne journal en bas'    ($code -match 'Set-RunInfoLog|FooterKeep|FooterClose|ChainLogs' -or $code -match "StatusText[^\r\n]*journal : ") $false
# ---------- 2.0.15 : nom complet de Windows, suivi d'une réparation, pilotes graphiques à part
$GpuPref = @{}
Import-SrcFunction Format-OsName, Get-RepairStep, Test-GpuScanDue, Get-GpuOvState, Get-GpuLevel, Test-GpuIdOnly
Test-Eq '2.0.15 : nom complet de Windows'          ((@('Microsoft Windows 11 Professionnel', 'Windows 11 Pro', 'Windows 11 Pro  ·  64 bits', 'Windows 10 Home', 'Windows 11 Enterprise', 'Microsoft Windows 11 Famille', 'Windows 11 Pro for Workstations') | ForEach-Object { Format-OsName $_ }) -join '|') 'Windows 11 Professionnel|Windows 11 Professionnel|Windows 11 Professionnel · 64 bits|Windows 10 Famille|Windows 11 Entreprise|Windows 11 Famille|Windows 11 Professionnel pour les stations de travail'
& {
    $lb = @{ DismRestore = 'Image'; Sfc = 'Fichiers' }; $rs = @(@{ Id = 'DismRestore'; Err = 0; Warn = 0; Cancel = $false; Verdict = 'image réparée' })
    $f = { param($r) @($r | ForEach-Object { '{0}={1}/{2}' -f $_.Label, $_.State, $_.Text }) -join ',' }
    Test-Eq '2.0.15 : réparation, étapes'          (& $f (Get-RepairStep @('DismRestore', 'Sfc') 2 $rs $lb $true)) 'Image=ok/image réparée,Fichiers=run/en cours'
    Test-Eq '2.0.15 : réparation, début'           (& $f (Get-RepairStep @('DismRestore', 'Sfc') 1 @() $lb $true)) 'Image=run/en cours,Fichiers=wait/en attente'
    Test-Eq '2.0.15 : réparation, interrompue'     (& $f (Get-RepairStep @('DismRestore', 'Sfc') 1 @(@{ Id = 'DismRestore'; Err = 1; Warn = 0; Cancel = $true; Verdict = '' }) $lb $false)) 'Image=stop/interrompu,Fichiers=stop/interrompu'
}
$oemSrc = [IO.File]::ReadAllText((Join-Path $root 'src\52-constructeur.ps1'), $utf8)
$NvFolder = @{ Audio = 'HDAudio'; PhysX = 'PhysX'; Pcf = 'NVPCF'; Usbc = 'PPC' }
Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^function Get-NvExtract\b.*?^\}').Value)
& {
    # contenu réel du paquet 621.47 (extrait de sa liste)
    $l = 'Display.Driver/DisplayDriver.nvi', 'Display.Driver/nv_dispi.inf', 'EULA.txt', 'FrameViewSDK/FrameViewSdk.nvi', 'HDAudio/HDAudio.nvi', 'ListDevices.txt', 'NVI2/NVI2.dll', 'NVPCF/NVPCF.nvi', 'NvApp/FunctionalConsent_fr-FR.txt', 'NvApp/NvApp.nvi', 'NvApp/PrivacyPolicy/PrivacyPolicy_fr-FR.htm', 'NvApp/Unified_EULA/EULA_DD_NvApp_fr-FR.html', 'NvTelemetry/NvTelemetry.nvi', 'PPC/USBC.nvi', 'PhysX/PhysX.nvi', 'setup.cfg', 'setup.exe', ''
    $m = @(Get-NvExtract $l @('Audio'))
    Test-Eq '2.0.15 : NVIDIA, composants choisis'  ((@($m | Sort-Object) -join ',')) 'Display.Driver,EULA.txt,HDAudio,ListDevices.txt,NvApp/FunctionalConsent_fr-FR.txt,NvApp/PrivacyPolicy,NvApp/Unified_EULA,NVI2,setup.cfg,setup.exe'
    $a = @(Get-NvExtract $l @('App', 'PhysX'))
    Test-Eq '2.0.15 : NVIDIA App, reste décoché'   ('{0}|{1}|{2}' -f ($a -contains 'NvApp'), ($a -contains 'NvTelemetry'), @($a | Where-Object { $_ -in 'HDAudio', 'PPC', 'NVPCF' }).Count) 'True|True|0'
    Test-Eq '2.0.15 : NVIDIA, paquet illisible'    @(Get-NvExtract @('') @('Audio')).Count 0
}
Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^function Get-NvSetupArg\b.*?^\}').Value)
Test-Eq '2.0.15 : NVIDIA, télémétrie coupée'       ('{0}|{1}|{2}' -f ((Get-NvSetupArg $null) -join ' '), ((Get-NvSetupArg @{ Clean = $true; Telemetry = $false }) -join ' '), ((Get-NvSetupArg @{ Clean = $false; Telemetry = $true }) -join ' ')) '-s -noreboot -enableTelemetry:false|-s -noreboot -enableTelemetry:false -clean|-s -noreboot'
foreach ($n in 'Set-NvTweakReg', 'Get-NvTweakReg') { Invoke-Expression ([regex]::Match($oemSrc, "(?ms)^function $n\b.*?^\}").Value) }
& {
    # clé d'essai du compte, jamais HKLM : valeur d'avant remise, valeur ajoutée retirée
    $n = 'Software\OlivMTest_' + [guid]::NewGuid().ToString('N'); $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($n)
    try {
        $k.CreateSubKey('A').SetValue('B', [byte[]](4, 0, 0, 0), 'Binary'); $bk = @{}
        $t = @(@{ P = 'A'; N = 'B'; V = [byte[]](0, 0, 0, 0); K = 'Binary' }, @{ P = 'C'; N = 'D'; V = 5; K = 'DWord' }); $s = { '{0}/{1}' -f (@($k.OpenSubKey('A').GetValue('B')) -join '.'), $k.OpenSubKey('C').GetValue('D') }
        foreach ($i in 1, 2) { foreach ($x in $t) { Set-NvTweakReg $k $x $true $bk } }; $r = @(& $s)
        # sauvegarde relue comme depuis le fichier
        $j = @{}; foreach ($p in ((ConvertTo-Json -InputObject $bk -Depth 4) | ConvertFrom-Json).PSObject.Properties) { $j[$p.Name] = $p.Value }
        foreach ($x in $t) { Set-NvTweakReg $k $x $false $j }; $r += & $s
        Test-Eq '2.0.15 : réglages NVIDIA, aller et retour' ('{0}|{1}' -f ($r -join '|'), $j.Count) '0.0.0.0/5|4.0.0.0/|0'
    } finally { $k.Close(); [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($n, $false) }
}
Test-Eq '2.0.15 : pilote seul reconnu'             ((@(@('gpu:nvidia:1'), @('gpu:nvidia:1', 'wu:1'), @(), $null) | ForEach-Object { Test-GpuIdOnly $_ }) -join ',') 'True,False,False,False'
Test-Eq '2.0.15 : recherche graphique du jour'     ('{0},{1},{2}' -f (Test-GpuScanDue $null ([DateTime]::Now)), (Test-GpuScanDue @{ Time = [DateTime]::Now.AddHours(-2).ToString('o') } ([DateTime]::Now)), (Test-GpuScanDue @{ Time = [DateTime]::Now.AddHours(-30).ToString('o') } ([DateTime]::Now))) 'True,False,True'
& {
    $n = @{ State = 'new'; Name = 'RTX'; New = '621.47'; Cur = '596.49' }; $o = @{ State = 'oem'; Name = 'Radeon'; Item = $null }; $k = @{ State = 'ok'; Name = 'RTX'; Item = @{ Id = 'x' } }; $e = @{ State = 'err'; Name = 'RTX'; Msg = 'hors ligne' }
    Test-Eq '2.0.15 : tuile du pilote graphique'   ((@(@(@($o, $n), $false, $false), @(@($k), $false, $false), @(@($o), $false, $false), @(@($e), $false, $false), @(@($n), $true, $false), @(@($n), $false, $true), @(@(), $false, $false)) | ForEach-Object { $s = Get-GpuOvState $_[0] $_[1] $_[2] ''; if ($s) { '{0}:{1}' -f $s.Lvl, $s.Btn } else { 'masquée' } }) -join ',') 'warn:Installer,ok:Personnaliser,ok:Rechercher,idle:Rechercher,busy:Installer,busy:Rechercher,masquée'
}
Test-Eq '2.0.15 : pilote réduit, signature relue'  ($oemSrc -match '(?s)function Expand-NvPackage.*?Get-NvExtract.*?Get-AuthenticodeSignature -LiteralPath \$exe.*?NVIDIA Corporation.*?throw') $true
# ---------- 2.0.16 : AMD sans fenêtre, choix de la version, retrait des composants, grille de l'Accueil
foreach ($n in 'Test-InfHw', 'New-GpuItem', 'ConvertTo-GpuSize', 'Get-NvList', 'Get-AmdPage', 'Get-AmdList', 'Get-AmdMaker', 'Get-AmdExtract', 'Get-AmdResultCode', 'Get-GpuRemoveCmd') { Invoke-Expression ([regex]::Match($oemSrc, "(?ms)^function $n\b.*?^\}|^function $n\b[^\r\n]*\}\r?$").Value) }
Import-SrcFunction Get-GpuChoice, Get-GpuDrop, Get-GpuLevel, Get-GpuSkip, Format-GpuItem, Get-GpuVersion, Get-OvPlace
& {
    $c = @{ Vendor = 'nvidia'; Name = 'RTX' }; $a = @{ Vendor = 'amd'; Name = 'Radeon' }; $b = 'https://us.download.nvidia.com/Windows/'
    $j = @{ IDS = @(@{ downloadInfo = @{ Version = '621.47'; ReleaseDateTime = 'Tue Dec 01, 2026'; DownloadURLFileSize = '1.04 GB'; DownloadURL = "${b}621.47-dch-whql.exe" } }, @{ downloadInfo = @{ Version = '621.40'; ReleaseDateTime = 'x'; DownloadURLFileSize = ''; DownloadURL = "${b}621.40-international-nsd-dch-whql.exe" } }, @{ downloadInfo = @{ Version = '1.2'; DownloadURL = 'https://faux.com/a.exe' } }) }
    Test-Eq '2.0.16 : versions NVIDIA, gammes et adresses'  ((@(Get-NvList $j $c) | ForEach-Object { '{0}/{1}/{2}/{3}' -f $_.Id, $_.Kind, $_.Date, $_.Size }) -join ',') 'gpu:nvidia:621.47/Game Ready/2026-12-01/1116691497,gpu:nvidia:621.40:studio/Studio//'
    $u = 'https://www.amd.com/en/support/downloads/drivers.html/'
    $h = "x=`"[{&#34;url&#34;:&#34;${u}g/rx-7800-xt.html&#34;,&#34;title&#34;:&#34;AMD Radeon$([char]0x2122) RX 7800 XT&#34;,&#34;s&#34;:1},{&#34;url&#34;:&#34;${u}p/ai-340.html&#34;,&#34;title&#34;:&#34;AMD Ryzen$([char]0x2122) AI 5 PRO 340&#34;},{&#34;url&#34;:&#34;${u}g/rx-580.html&#34;,&#34;title&#34;:&#34;Radeon$([char]0x2122) RX 580&#34;}]`""
    Test-Eq '2.0.16 : page AMD de la carte ou du processeur' ((@(@('AMD Radeon RX 7800 XT', ''), @('AMD Radeon(TM) 840M Graphics', 'AMD Ryzen AI 5 PRO 340 w/ Radeon 840M           '), @('Radeon (TM) RX 580 Series', ''), @('AMD Radeon RX 9999', 'Intel Core')) | ForEach-Object { "$(Get-AmdPage $h $_)" -replace '^.*/', '' }) -join ',') 'rx-7800-xt.html,ai-340.html,rx-580.html,'
    $d = 'https://drivers.amd.com/drivers/'
    $p = "<h2>Windows 11 - 64-Bit Edition</h2><a href=`"${d}installer/26.20/whql/amd-software-adrenalin-edition-26.12.1-minimalsetup-1_web.exe`"></a><b>Adrenalin 26.12.1 WHQL (Recommended)</b><i>983 MB</i><i>2026-12-16</i><a href=`"${d}whql-26.12.1-win11-b.exe`"></a><b>Adrenalin 26.11.1 (Optional)</b><i>1.6 GB</i><i>2026-11-12</i><a href=`"${d}26.11.1-win11-b.exe`"></a><h2>Windows 10 - 64-Bit Edition</h2><b>Adrenalin 26.9.1 (WHQL Recommended)</b><i>10 MB</i><i>2026-09-03</i><a href=`"${d}26.9.1-c.exe`"></a>"
    Test-Eq '2.0.16 : versions AMD du bon Windows'          ((@('11', '10', '7') | ForEach-Object { (@(Get-AmdList $p $_ $a) | ForEach-Object { '{0}/{1}/{2}/{3}/{4}' -f $_.Version, $_.Kind, $_.Date, $_.Size, ($_.Url -replace '^.*/', '') }) -join '+' }) -join ',') '26.12.1//2026-12-16/1030750208/whql-26.12.1-win11-b.exe+26.11.1/Optionnelle/2026-11-12/1717986918/26.11.1-win11-b.exe,26.9.1//2026-09-03/10485760/26.9.1-c.exe,'
    Test-Eq '2.0.16 : pilote adapté reconnu'                ('{0}|{1}' -f (Get-AmdMaker '26.10.44.03-261118a-206215C-Lenovo'), (Get-AmdMaker '26.20.31.05-261209a-206916C-AMD-Software-Adrenalin-Edition')) 'Lenovo|'
    $i = "[ATI]`r`n`"%A%`" = x, PCI\VEN_1002&DEV_1114&REV_D3`r`n`"%B%`" = x, PCI\VEN_1002&DEV_747E ; note`r`n"
    Test-Eq '2.0.16 : pilote contrôlé avant installation'   ((@(@('PCI\VEN_1002&DEV_1114&SUBSYS_1&REV_D3', 'PCI\VEN_1002&DEV_1114&REV_D3'), @('PCI\VEN_1002&DEV_1114'), @('PCI\VEN_1002&DEV_747E'), @('PCI\VEN_1002&CC_0380')) | ForEach-Object { Test-InfHw $i $_ }) -join ',') 'True,False,True,False'
}
& {
    $l = 'Setup.exe', 'Packages/Apps/AUEP64/AUEP64.msi', 'Packages/Drivers/Display/WT6A_INF/u1.inf', 'Packages/Drivers/Audio/hdmi/WT64A/AtihdWT6.inf'
    Test-Eq '2.0.16 : AMD, extrait du paquet'               ((@(@{ Parts = @() }, @{ Parts = @('Audio') }, @{ Parts = @('App') }, @{ Parts = @('App'); Telemetry = $true }) | ForEach-Object { Get-AmdExtract $l $_ }) -join '|') '"Packages/Drivers/Display"|"Packages/Drivers/Display" "Packages/Drivers/Audio/hdmi"|--exclude "Packages/Apps/AUEP64"|*'
    Test-Eq '2.0.16 : AMD, paquet illisible'                "$(Get-AmdExtract @('') @{ Parts = @('App') })" ''
    Test-Eq '2.0.16 : AMD, résultat lu au compte rendu'     ('{0},{1},{2}' -f (Get-AmdResultCode "[ResponseResult]`r`nResultCode =173"), (Get-AmdResultCode ([Text.Encoding]::UTF8.GetString([Text.Encoding]::Unicode.GetBytes('ResultCode = 0')))), (Get-AmdResultCode '')) '173,0,-1'
    $nv = '"C:\Windows\SysWOW64\RunDll32.EXE" "' + $env:ProgramFiles + '\NVIDIA Corporation\Installer2\InstallerCore\NVI2.DLL",UninstallPackage Display.NvApp'
    $r = Get-GpuRemoveCmd 'nvidia' @{ Name = 'Display.NvApp'; Cmd = $nv }
    Test-Eq '2.0.16 : NVIDIA, retrait silencieux'           ($r.Exe -match 'SysWOW64\\rundll32\.exe$' -and $r.Arg -match 'NVI2\.DLL",UninstallPackage Display\.NvApp -silent -n$') $true
    Test-Eq '2.0.16 : programme étranger refusé'            ((@('"C:\Temp\NVIDIA Corporation\Installer2\InstallerCore\NVI2.DLL"', 'cmd.exe', '') | ForEach-Object { $null -eq (Get-GpuRemoveCmd 'nvidia' @{ Name = 'x'; Cmd = $_ }) }) -join ',') 'True,True,True'
    Test-Eq '2.0.16 : AMD, retrait par Windows'             ((Get-GpuRemoveCmd 'amd' @{ Id = '{A}' }).Arg) '/x {A} /qn /norestart'
}
& {
    $NvPart = @(@('Audio', 'a', '', $true), @('Pcf', 'p', '', $true), @('App', 'n', '', $false)); $GpuPart = @{ nvidia = $NvPart; amd = @(@('Audio', 'a', '', $true), @('App', 'n', '', $true)) }
    $c = @{ Vendor = 'nvidia'; Laptop = $false; State = 'new'; Cur = '596.49'; New = '621.47'; Has = @('App', 'Audio'); Item = @{ Version = '621.47' } }
    $f = { param($x) '{0}:{1}' -f ($x.Parts -join '+'), ($x.Drop -join '+') }
    Test-Eq '2.0.16 : 1er choix, rien n''est retiré'         (& $f (Get-GpuChoice $c $null)) 'Audio+App:'
    Test-Eq '2.0.16 : décoché et installé = retiré'         (& $f (Get-GpuChoice $c @{ Parts = @('Audio') })) 'Audio:App'
    Test-Eq '2.0.16 : AMD, statistiques retirées'           ('{0}|{1}' -f (@(Get-GpuDrop @{ Vendor = 'amd'; Has = @('App', 'Uep') } @('App') $false) -join '+'), (@(Get-GpuDrop @{ Vendor = 'amd'; Has = @('App', 'Uep') } @('App') $true) -join '+')) 'Uep|'
    Test-Eq '2.0.16 : version ancienne choisie, plus relancée' ('{0},{1},{2}' -f (Get-GpuLevel $c $null), (Get-GpuLevel $c @{ Skip = (Get-GpuSkip $c @{ Version = '596.49' }) }), (Get-GpuLevel $c @{ Skip = (Get-GpuSkip $c @{ Version = '621.47' }) })) 'new,kept,new'
    $c.List = @(@{ Version = '621.47'; Kind = 'Game Ready'; Date = '2026-12-01' }, @{ Version = '621.40'; Kind = 'Studio' }, @{ Version = '596.49'; Kind = 'Game Ready' }, @{ Version = '566.36'; Kind = 'Windows'; Inf = 'x' })
    Test-Eq '2.0.16 : liste des versions'                   ((@(Get-GpuVersion $c 'Game Ready') | ForEach-Object { (Format-GpuItem $_ $c) -replace '  ·  ', '/' }) -join ',') '621.47/1 déc. 2026/conseillée,596.49/installée,566.36/déjà sur ce PC'
}
Test-Eq '2.0.16 : dernière ligne de tuiles remplie'         ((@(@(7, 3), @(6, 3), @(7, 2), @(5, 3), @(2, 1)) | ForEach-Object { @(Get-OvPlace $_[0] $_[1])[-1] }) -join ',') '2/0/6,1/4/2,3/0/6,1/3/3,1/0/6'
Test-Eq '2.0.16 : pilote imposé, code natif'                (@([_OlivM.PiloteInf].GetMethod('Install').GetParameters()).Count) 2
# ---------- 2.0.17 : NVIDIA App retirée avec ce qu'elle amène
Invoke-Expression ([regex]::Match($oemSrc, '(?ms)^\$NvAppRest = .*?^\$NvShared = [^\r\n]*').Value)
foreach ($n in 'Test-NvOther', 'Get-NvRest', 'Test-NvAppTask') { Invoke-Expression ([regex]::Match($oemSrc, "(?ms)^function $n\b[^\r\n]*\}\r?$|^function $n\b.*?^\}").Value) }
Import-SrcFunction Get-NvAppButton
& {
    $drv = 'Display.Driver', 'HDAudio.Driver', 'Display.PhysX', 'MSVCRuntime2019'; $sat = 'NvContainer', 'NvTelemetry', 'ShadowPlay', 'NvContainer.LocalSystem'
    Test-Eq '2.0.17 : pilote seul, rien à retirer'          @(Get-NvRest $drv).Count 0
    Test-Eq '2.0.17 : restes, dépendants d''abord'           ((Get-NvRest ($drv + $sat)) -join ',') 'ShadowPlay,NvTelemetry,NvContainer.LocalSystem,NvContainer'
    Test-Eq '2.0.17 : autre programme NVIDIA, commun gardé' ((Get-NvRest ($drv + $sat + 'NVIDIA.Broadcast')) -join ',') 'ShadowPlay'
    Test-Eq '2.0.17 : jamais un paquet du pilote'           @($NvAppRest | Where-Object { $_ -in 'Display.Driver', 'HDAudio.Driver', 'Display.PhysX', 'NVPCF', 'USBC' }).Count 0
    Test-Eq '2.0.17 : tâches de NVIDIA App seulement'       ((@('NVIDIA App SelfUpdate_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}', 'NvDriverUpdateCheckDaily_{B2FE}', 'FvSDKRLATask', 'NvProfileUpdaterDaily_{B2FE}', 'NVIDIA App SelfUpdateX', 'Autre') | ForEach-Object { Test-NvAppTask $_ }) -join ',') 'True,True,True,False,False,False'
    Test-Eq '2.0.17 : bouton selon l''état'                  ((@(@{ Vendor = 'nvidia'; Has = @('App') }, @{ Vendor = 'nvidia'; Has = @('Audio', 'Rest') }, @{ Vendor = 'nvidia'; Has = @('Audio') }, @{ Vendor = 'amd'; Has = @('App') }) | ForEach-Object { Get-NvAppButton $_ }) -join '|') 'Supprimer NVIDIA App|Supprimer les restes de NVIDIA App||'
}
$wuSrc17 = [IO.File]::ReadAllText((Join-Path $root 'src\51-windows-update.ps1'), $utf8)
# ---------- 2.0.17 bêta 2 : mise à jour masquée aussi dans Windows Update, réédition de nouveau proposée
Invoke-Expression ([regex]::Match($wuSrc17, '(?m)^function Test-WuIssue\b[^\r\n]*').Value)
Import-SrcFunction Get-WuHiddenNext, Get-WuAdopt
& {
    $e = @{ Id = 'a'; Rev = 200; Kb = 'KB5143899'; T = 'x' }
    Test-Eq '2.0.17 : exemplaire masqué, pas sa réédition'  ((@(@('a', 200), @('a', 100), @('a', 201), @('b', 200), @('', 1)) | ForEach-Object { Test-WuIssue $_[0] $_[1] $e }) -join ',') 'True,True,False,False,False'
    $l = @(Get-WuHiddenNext @() $e $true); $l = @(Get-WuHiddenNext $l @{ Id = 'b'; Rev = 1; Kb = ''; T = 'pilote' } $true); $l = @(Get-WuHiddenNext $l @{ Id = 'a'; Rev = 201; Kb = 'KB5143899' } $true)
    Test-Eq '2.0.17 : liste des masquées, sans doublon'     ((@($l) | ForEach-Object { "$($_.Id)$($_.Rev)" }) -join ',') 'b1,a201'
    Test-Eq '2.0.17 : réaffichée, retirée de la liste'      ((@(Get-WuHiddenNext $l @{ Id = 'z'; Kb = 'KB5143899' } $false) | ForEach-Object { $_.Id }) -join ',') 'b'
    Test-Eq '2.0.17 : alerte déjà ignorée reprise'          ('{0}|{1}' -f (@(Get-WuAdopt @('BitLocker (C:)|off', 'Dernière mise à jour en échec|18/12/2026 - KB5143899 - 0x80240034') @()) -join ','), (@(Get-WuAdopt @('Dernière mise à jour en échec|18/12/2026 - KB5143899 - 0x80240034') @($e)) -join ',')) 'KB5143899|'
    $x = @(@{ K = 'Dernière mise à jour en échec'; V = '18/12/2026 - KB5143899 - 0x80240034'; B = 'ErrFgBrush' }); Set-DiagIgnoreList $x @('Dernière mise à jour en échec|18/12/2026 - KB5143899 - 0x80240034')
    Test-Eq '2.0.17 : ligne d''échec dite masquée'           ('{0}|{1}' -f $x[0].B, ($x[0].V -replace '^.*  ·  ', '')) 'MutedBrush|masquée'
}
& {
    # faux Windows Update : mises à jour en mémoire, recherches par identifiant et par état masqué
    $wu = @{ List = [Collections.ArrayList]::new(); Hist = @(); Forget = $false; Detect = 0 }
    $mk = { param($Id, $Rev, $Title, $Hidden) $u = [pscustomobject]@{ Identity = [pscustomobject]@{ UpdateID = $Id; RevisionNumber = $Rev }; Title = $Title; H = $Hidden; RebootRequired = $false }; $u | Add-Member ScriptProperty IsHidden { $this.H } { param($v) if (-not $wu.Forget) { $this.H = [bool]$v } }; $u }
    function New-Object([string]$ComObject) {
        if ($ComObject -match 'ServiceManager') { return [pscustomobject]@{ Services = @() } }
        if ($ComObject -match 'AutoUpdate') { $a = [pscustomobject]@{}; $a | Add-Member ScriptMethod DetectNow { $wu.Detect++ }; return $a }
        $s = [pscustomobject]@{ ClientApplicationID = '' }
        $s | Add-Member ScriptMethod CreateUpdateSearcher {
            $q = [pscustomobject]@{ Online = $false; ServerSelection = 0; ServiceID = '' }
            $q | Add-Member ScriptMethod Search { param($c) $id = [regex]::Match($c, "UpdateID='([^']+)'").Groups[1].Value; $h0 = $c -match 'IsHidden=0'; $h1 = $c -match 'IsHidden=1'; [pscustomobject]@{ Updates = @($wu.List | Where-Object { (-not $id -or $_.Identity.UpdateID -eq $id) -and (($h0 -and -not $_.H) -or ($h1 -and $_.H)) }) } }
            $q | Add-Member ScriptMethod GetTotalHistoryCount { @($wu.Hist).Count }
            $q | Add-Member ScriptMethod QueryHistory { param($a, $b) $wu.Hist }
            $q
        }
        $s
    }
    function Get-WinEvent { throw 'aucun' }
    function Invoke-WuSearch($Q, $C, $K) { $Q.Search($C) }
    function Set-JobStep { }
    function Get-KB([string]$Title) { if ($Title -match '(KB\d{6,8})') { $Matches[1] } else { '' } }
    $Sync = @{ WuHidden = @() }
    foreach ($n in 'Get-WuCacheSearcher', 'Find-WuFailed', 'Set-WuHidden', 'Get-PendingUpdate') { Invoke-Expression ([regex]::Match($wuSrc17, "(?ms)^function $n\b.*?^\}").Value) }
    $a = '11111111-1111-1111-1111-111111111111'; $b = '22222222-2222-2222-2222-222222222222'; $see = { (@((Get-PendingUpdate $true).Updates | ForEach-Object { "$($_.Identity.UpdateID)".Substring(0, 1) + $_.Identity.RevisionNumber } | Sort-Object) -join '+') }
    [void]$wu.List.Add((& $mk $a 200 'Cumulative (KB5143899)' $false)); [void]$wu.List.Add((& $mk $b 1 'Autre (KB5000001)' $false))
    $ev = { param($Id, $Rev, $Rc, $D) [pscustomobject]@{ Operation = 1; ResultCode = $Rc; Title = 'Cumulative (KB5143899)'; Date = [DateTime]$D; UpdateIdentity = [pscustomobject]@{ UpdateID = $Id; RevisionNumber = $Rev } } }
    $wu.Hist = @((& $ev $a 200 4 '2026-12-18'), (& $ev $b 1 2 '2026-12-20'))
    $f = Find-WuFailed 'KB5143899'; Test-Eq '2.0.17 : exemplaire en échec retrouvé'     "$($f.Id)/$($f.Rev)" "$a/200"
    $r = Set-WuHidden $f $true; $Sync.WuHidden = @($r.Entry)
    Test-Eq '2.0.17 : masquée dans Windows, les autres non'  ('{0}|{1}|{2}|{3}' -f $r.State, $wu.List[0].H, (& $see), $wu.Detect) 'done|True|21|1'
    $wu.List[0].H = $false
    Test-Eq '2.0.17 : oubliée par Windows, remasquée'        ('{0}|{1}' -f (& $see), $wu.List[0].H) '21|True'
    $wu.List[0].Identity.RevisionNumber = 201
    Test-Eq '2.0.17 : révision suivante, de nouveau proposée' ('{0}|{1}' -f (& $see), $wu.List[0].H) '1201+21|False'
    $wu.List[0] = & $mk '33333333-3333-3333-3333-333333333333' 1 'Cumulative (KB5143899)' $false
    Test-Eq '2.0.17 : même KB rééditée, proposée'            ('{0}|{1}' -f (& $see), (Set-WuHidden $f $true).State) '21+31|new'
    $wu.List.RemoveAt(0); Test-Eq '2.0.17 : plus proposée, masquée au retour' (Set-WuHidden $f $true).State 'later'
    [void]$wu.List.Add((& $mk $a 200 'Cumulative (KB5143899)' $true)); $r = Set-WuHidden $f $false; $Sync.WuHidden = @()
    Test-Eq '2.0.17 : réaffichée dans Windows'               ('{0}|{1}' -f $r.State, (& $see)) 'done|1200+21'
    $wu.Forget = $true; $er = ''; try { [void](Set-WuHidden $f $true) } catch { $er = "$_" }
    Test-Eq '2.0.17 : refus de Windows signalé'              $er 'Windows Update n''a pas gardé le changement'
    function Get-WuCacheSearcher { $q = [pscustomobject]@{}; $q | Add-Member ScriptMethod Search { throw 'panne' }; $q }
    $er = ''; try { [void](Set-WuHidden $f $true) } catch { $er = "$_" }
    Test-Eq '2.0.17 : Windows Update muet, pas un succès'    ($er -like 'Windows Update ne répond pas*') $true
}
foreach ($n in 'Add-GpuBoot', 'Get-NvTweakSig', 'Get-NvReal', 'Get-NvTelState', 'Set-NvTel', 'Test-MpoRead') { Invoke-Expression ([regex]::Match($oemSrc, "(?ms)^function $n\b.*?^\}").Value) }
$gpuSrc17 = [IO.File]::ReadAllText((Join-Path $root 'src\52b-pilote-graphique.ps1'), $utf8)
Import-SrcFunction Test-GpuBootValid, Get-GpuBootName, Get-GpuBootWhy
& {
    Invoke-Expression ([regex]::Match($gpuSrc17, '(?ms)^\$GpuBootText = @\{.*?^\}').Value)
    $Sync = @{ GpuBoot = @{} }; $GpuVendor = @{ nvidia = 'NVIDIA'; amd = 'AMD' }; $GpuPart = @{ nvidia = @(, @('App', 'NVIDIA App', '', $false)); amd = @() }; $NvTweak = @(@('Hdcp', 'Désactiver HDCP', ''), @('Mpo', 'MPO', ''))
    Add-GpuBoot 'nvidia:THdcp' 'x=' 'x='; $r = @($Sync.GpuBoot.Count)
    Add-GpuBoot 'nvidia:THdcp' 'x=' 'x=1'; $r += $Sync.GpuBoot.Count; Add-GpuBoot 'nvidia:THdcp' 'x=1' 'x='; $r += $Sync.GpuBoot.Count
    Test-Eq '2.0.17 : redémarrage dit seulement si nécessaire' ($r -join ',') '0,1,0'
    Add-GpuBoot 'nvidia:THdcp' 'x=' 'x=1'; Add-GpuBoot 'nvidia:App' 'en place' 'retiré'
    Test-Eq '2.0.17 : redémarrage, lignes en clair'         "$(Get-GpuBootWhy)" 'retrait de NVIDIA App, désactivation de HDCP (pilote NVIDIA)'
    $Sync.GpuBoot = @{ 'nvidia:THdcp' = 'x=1'; 'nvidia:TMpo' = 'OverlayTestMode=' }
    Test-Eq '2.0.17 : au redémarrage, sens du changement'   "$(Get-GpuBootWhy)" 'réactivation de HDCP, désactivation des plans superposés MPO (pilote NVIDIA)'
    $b = [DateTime]'2026-12-29 08:00'
    Test-Eq '2.0.17 : rappel gardé jusqu''au redémarrage'    ((@(@('2026-12-29T10:00:00', $b), @('2026-12-28T10:00:00', $b), @('', $b), @('2026-12-29T10:00:00', [DateTime]::MinValue)) | ForEach-Object { Test-GpuBootValid @{ T = $_[0] } $_[1] }) -join ',') 'True,False,False,False'
    Test-Eq '2.0.17 : redémarré, horloge fausse'            ('{0},{1}' -f (Test-GpuBootValid @{ T = '2026-12-29T10:00:00'; Tick = 5000 } ([DateTime]'2026-12-15 08:00') 4000), (Test-GpuBootValid @{ T = '2026-12-29T10:00:00'; Tick = 5000 } $b 6000)) 'False,True'
    Test-Eq '2.0.17 : Ansel et DLSS sans redémarrage'       ([regex]::Match($oemSrc, '(?m)^\$NvBootTweak = (.*)$').Groups[1].Value.Trim()) "@('Mpo', 'Audio', 'Msi', 'Hdcp')"
}
& {
    # réglage posé par un autre outil, puis décoché : valeur d'origine, pas « rien »
    $n = 'Software\OlivMTest_' + [guid]::NewGuid().ToString('N'); $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($n)
    try {
        $k.CreateSubKey('A').SetValue('X', 5, 'DWord'); $k.CreateSubKey('A').SetValue('Y', 1, 'DWord'); $k.CreateSubKey('A').SetValue('Z', 7, 'DWord')
        foreach ($r in @{ P = 'A'; N = 'X'; V = 5; K = 'DWord'; D = $null }, @{ P = 'A'; N = 'Y'; V = 1; K = 'DWord'; D = 2 }, @{ P = 'A'; N = 'Z'; V = 1; K = 'DWord'; D = 2 }) { Set-NvTweakReg $k $r $false @{} }
        $k.CreateSubKey('B').SetValue('X', 5, 'DWord'); $r = @{ P = 'B'; N = 'X'; V = 5; K = 'DWord'; D = $null }; $bk = @{}; Set-NvTweakReg $k $r $true $bk; $r1 = $bk.Count; Set-NvTweakReg $k $r $false $bk
        Test-Eq '2.0.17 : déjà posé, appliqué puis décoché'    ('{0}|{1}' -f $r1, (Get-NvTweakSig $k @(@{ P = 'B'; N = 'X' }))) '0|X='
        Test-Eq '2.0.17 : réglage d''un autre outil, décoché'  (Get-NvTweakSig $k @(@{ P = 'A'; N = 'X' }, @{ P = 'A'; N = 'Y' }, @{ P = 'A'; N = 'Z' })) 'X=;Y=2;Z=7'
    } finally { $k.Close(); [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($n, $false) }
}
Test-Eq '2.0.17 : télémétrie, interrupteur et relecture'    ('{0}|{1}' -f (@(Get-NvTweakReg 'Tel')[0].N + @(Get-NvTweakReg 'Tel')[0].V), ($oemSrc -match '(?s)function Set-NvTel\b.*?Restart-Service.*?Get-NvTelState\) -eq ''on''\) \{ throw')) 'DisableLoad1|True'
Test-Eq '2.0.17 : MPO, lu par ce Windows ou non proposé'    ((Test-MpoRead) -is [bool]) $true
Import-SrcFunction Get-DialogSize, Test-NvMsiMine, Get-FidoLanguage, Get-GpuFailName
Import-SrcFunction Format-UpShort
Test-Eq '2.0.17 : allumé depuis, en clair'                  ((@(25, 252, 3180) | ForEach-Object { Format-UpShort ([TimeSpan]::FromMinutes($_)) }) -join ',') '25 min,4 h 12 min,2 j 05 h'
Test-Eq '2.0.17 : durée de fonctionnement, compteur'        ([math]::Abs([_OlivM.Duree]::Allume() - ([Diagnostics.Stopwatch]::GetTimestamp() / ([Diagnostics.Stopwatch]::Frequency / 1000))) -lt 86400000 -and $code -notmatch 'Name wininit') $true
Test-Eq '2.0.17 : langue demandée pour Windows 11'          ((@('fr-FR', 'en-US', 'en-GB', 'pt-BR', '') | ForEach-Object { Get-FidoLanguage $_ }) -join ',') 'French,English,English International,Brazilian Portuguese,'
Test-Eq '2.0.17 : exe stable, bêtas comparées'              ((@(@('2.0.17-beta.6', '2.0.17-beta.7'), @('2.0.17-beta.10', '2.0.17-beta.9'), @('2.0.17', '2.0.17-beta.9'), @('2.0.17-beta.9', '2.0.17')) | ForEach-Object { Test-StableReplace $_[0] $_[1] }) -join ',') 'False,True,True,False'
Test-Eq '2.0.17 : wininit jamais pris pour un enfant'       (@(Get-ExitKillList 900 @(@{ Id = 900; Parent = 1; Name = 'powershell.exe'; At = 500 }, @{ Id = 1524; Parent = 900; Name = 'wininit.exe'; At = 10 }, @{ Id = 1600; Parent = 900; Name = 'vieux.exe'; At = 20 }, @{ Id = 2000; Parent = 900; Name = 'ping.exe'; At = 600 }) @() | ForEach-Object { $_.Name }) -join ',') 'ping.exe'
Import-SrcFunction Remove-DiagIgnoreKb
& {
    $CardRegKey = 'X'; $Sync = @{}; $rg = @{ V = 'BitLocker (C:)|off;Dernière mise à jour en échec|18/12/2026 - KB5143899 - 0x80240034' }
    function Get-DiagIgnore { @($rg.V -split ';') }; function Set-RegValue($P, $N, $V, $T) { $rg.V = $V }; function Request-OvUpdate { }
    Remove-DiagIgnoreKb 'KB5000001'; $a = $rg.V.Length; Remove-DiagIgnoreKb 'KB5143899'
    Test-Eq '2.0.17 : réaffichée, plus jamais remasquée'    ('{0}|{1}' -f ($a -gt 60), $rg.V) 'True|BitLocker (C:)|off'
}
# faux positifs : seuls les éditeurs qui détectent, une fois chacun
& {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\New-FauxPositif.ps1'), [ref]$null, [ref]$null)
    . ([scriptblock]::Create($ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-FpTarget' }, $true).Extent.Text))
    $r = ConvertFrom-Json '{"AVG":{"category":"malicious","result":"A"},"Avast":{"category":"malicious","result":"A"},"Kaspersky":{"category":"undetected","result":null},"Autre":{"category":"suspicious","result":null},"Lent":{"category":"timeout","result":null}}'
    $o = Get-FpTarget $r @(@('Avast et AVG', 'https://a', '', 'Avast|AVG'), @('Kaspersky', 'https://k', '', 'Kaspersky'))
    Test-Eq 'faux positifs : éditeurs concernés seulement' ('{0}/{1}|{2}|{3}|{4}' -f $o.Hits, $o.Total, (@($o.Found | ForEach-Object { $_.Nom }) -join ','), $o.Found[0].Detection, ($o.Other -join ',')) '3/4|Avast et AVG|A|Autre (suspicious)'
}
# accords : plus de « (s) » ni « (e) » dans les textes, le nombre décide (Get-Plural)
Test-Eq '2.0.17 : aucun « (s) » dans les textes'            (@(foreach ($f in Get-ChildItem (Join-Path $root 'src') -Filter '*.ps1') { $i = 0; foreach ($l in [IO.File]::ReadAllLines($f.FullName, $utf8)) { $i++; if ($l -notmatch '^\s*#' -and $l -cmatch '[a-zéè]{3,}\((s|e|es)\)(?=[ ,.;:)''"]|$)' -and $l -cnotmatch '\w+\((s|e|es)\)\s*[;{=>]') { "$($f.Name):$i" } } }) -join ', ') ''
Test-Eq '2.0.17 : taille de la fenêtre gardée, ramenée à l''écran' ((@('900;1000;0', '3000;2000;1', '', 'x;1;0', '90;1000;0') | ForEach-Object { $z = Get-DialogSize $_ 1920 1040; if ($z) { '{0}x{1}/{2}' -f $z.W, $z.H, $z.Max } else { '-' } }) -join ',') '900x1000/False,1920x1040/True,-,-,-'
& {
    # chaque ligne de la fenêtre a son explication
    foreach ($n in 'NvPart', 'AmdPart', 'NvTweak') { Invoke-Expression ([regex]::Match($gpuSrc17, "(?ms)^\`$$n = @\(.*?\)\)\r?$").Value) }
    Invoke-Expression ([regex]::Match($gpuSrc17, '(?ms)^\$GpuHelp = @\{.*?^\}').Value)
    $need = @('Driver', 'NoTel', 'Clean' | ForEach-Object { "nvidia:$_" }) + @('Driver', 'NoTel' | ForEach-Object { "amd:$_" }) + @($NvPart | ForEach-Object { "nvidia:$($_[0])" }) + @($AmdPart | ForEach-Object { "amd:$($_[0])" }) + @($NvTweak | ForEach-Object { "nvidia:T$($_[0])" })
    Test-Eq '2.0.17 : une explication par ligne'            ('{0}|{1}' -f (@($need | Where-Object { @($GpuHelp[$_]).Count -lt 2 }) -join ','), ($need.Count -ge 19)) '|True'
}
Test-Eq '2.0.17 : MSI d''origine, ligne non affichée'       ((@('{"a|MSISupported":{"Has":true,"V":1}}', '{"a|MSISupported":{"Has":true,"V":0}}', '{"a|MSISupported":{"Has":false}}', '{"b|X":{"Has":true,"V":0}}') | ForEach-Object { Test-NvMsiMine ($_ | ConvertFrom-Json) }) -join ',') 'False,True,True,False'
Import-SrcFunction ConvertTo-GpuCard, Get-GpuInstText, Get-GpuPartNote
Test-Eq '2.0.17 : bouton d''installation clair'             ((@(@{ Version = '621.40' }, @{ Version = '621.47' }, @{ Version = '596.49'; Inf = 'x' }) | ForEach-Object { Get-GpuInstText $_ '621.47' }) -join '|') 'Télécharger et installer 621.40|Télécharger et réinstaller 621.47|Remettre la version 596.49'
Test-Eq '2.0.17 : ajout et retrait annoncés'                ((@(@('nvidia', 'Audio', $true), @('nvidia', 'PhysX', $false), @('nvidia', 'PhysX', $true), @('nvidia', 'Usbc', $false), @('nvidia', 'Clean', $true), @('nvidia', 'NoTel', $true), @('amd', 'Audio', $true)) | ForEach-Object { Get-GpuPartNote $_[0] $_[1] $_[2] @('PhysX') }) -join '|') 'Sera ajouté avec « Télécharger et installer »|Sera retiré|||Seulement avec « Télécharger et installer »||'
& {
    # fiche enregistrée par une bêta précédente, relue du fichier : état écrit sans erreur
    $c = ConvertTo-GpuCard ('{"Vendor":"nvidia","Name":"RTX","Has":["App"],"List":[{"Version":"1"}],"Item":{"Id":"x"}}' | ConvertFrom-Json)
    $c.Tel = 'off'; $c.Real = @('Mpo'); $c['Mpo'] = $true
    Test-Eq '2.0.17 : fiche d''une version précédente'       ('{0}|{1}|{2}|{3}' -f $c.Tel, ($c.Real -join ','), $c.Item.Id, @($c.List).Count) 'off|Mpo|x|1'
}
Test-Eq '2.0.17 : réglages au démarrage, même liste'        ([regex]::Match($gpuSrc17, '(?m)^\$NvBootUi = (.*)$').Groups[1].Value.Trim()) ([regex]::Match($oemSrc, '(?m)^\$NvBootTweak = (.*)$').Groups[1].Value.Trim())
Test-Eq '2.0.17 : fenêtre gardée ouverte'                   ((Get-SrcFunctionText 'Show-Dialog') -match 'if \(\$s\.Tag\.Go\) \{ & \$s\.Tag\.Go; return \}' -and (Get-SrcFunctionText 'Add-NvAppRemove') -notmatch '\.Close\(\)') $true
Import-SrcFunction Get-WindowFit
Test-Eq '2.0.15 : fenêtre entière à l''écran'       ((@(@(500, 600), @(-80, 600), @(100, 600), @(50, 1200)) | ForEach-Object { $f = Get-WindowFit $_[0] 100 680 $_[1] 0 0 1000 1500; '{0}/{1}' -f $f.Top, $f.Cut }) -join ',') '400/0,0/0,100/0,0/200'
Test-Eq '2.0.15 : ajout d''imprimante'              ((Get-SrcFunctionText 'Start-PrinterAdd') -match 'PrintUIEntry /il' -and (Get-SrcFunctionText 'Start-PrinterAdd') -match 'PrnRequest = \$true') $true
Test-Eq '2.0.15 : clic sur l''avancement'           ($code -match "elseif \(Test-RepairRun\) \{ try \{ Show-RepairWindow \}") $true
$total =$script:Pass + $script:Fail.Count
if ($script:Skip.Count) {
    Write-Host ("{0} groupe(s) de tests ignoré(s) :" -f $script:Skip.Count) -ForegroundColor Yellow
    $script:Skip | ForEach-Object { Write-Host "  IGNORÉ  $_" -ForegroundColor Yellow }
}
if ($script:Fail.Count) {
    $script:Fail | ForEach-Object { Write-Host "  ÉCHEC  $_" -ForegroundColor Red }
    Write-Host ("{0}/{1} tests réussis" -f $script:Pass, $total) -ForegroundColor Red
    exit 1
}
Write-Host ("{0}/{0} tests réussis" -f $total) -ForegroundColor Green
exit 0
