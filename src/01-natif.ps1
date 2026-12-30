$AppClock = [Diagnostics.Stopwatch]::StartNew()
# lancement par une tâche planifiée en priorité basse (tâche d'ouverture de session enregistrée avant la 1.21.36) : processus
# remis en priorité normale (le processeur seulement ; la tâche est réenregistrée par Update-AutoStart)
& { try { $p = [Diagnostics.Process]::GetCurrentProcess(); if ($p.PriorityClass -in 'Idle', 'BelowNormal') { $p.PriorityClass = 'Normal' } } catch { $null = $_ } }
# Mesure des performances (tools\Measure-Performance.ps1) : repères horodatés (heure UTC, nom, détail) écrits seulement si
# la variable d'environnement _OLIVM_PERF vaut 1, dans le dossier d'état réservé aux administrateurs (jamais un chemin
# fourni de l'extérieur : l'application tourne en administrateur). Sans la variable : aucune écriture, coût nul.
$PerfLog = $(if ($env:_OLIVM_PERF -eq '1') { Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\_etat\perf.tsv' } else { '' })
function Write-PerfMark([string]$Name, [string]$Detail = '') {
    if (-not $PerfLog) { return }
    try { [IO.File]::AppendAllText($PerfLog, ('{0:o}{1}{2}{1}{3}{4}' -f [DateTime]::UtcNow, "`t", $Name, $Detail, [Environment]::NewLine), [Text.Encoding]::UTF8) } catch { $null = $_ }
}
# repère posé quand le fil d'interface a fini tout le travail en attente (priorité ApplicationIdle) : fin réelle d'un
# affichage (mise en page et rendu compris), et non fin de la fonction qui l'a demandé
function Write-PerfIdle([string]$Name, [string]$Detail = '') {
    if (-not $PerfLog) { return }
    $n = $Name; $d = $Detail
    [void][Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Action]{ Write-PerfMark $n $d }.GetNewClosure(), [Windows.Threading.DispatcherPriority]::ApplicationIdle)
}
Write-PerfMark 'script' ('{0:o}' -f ([Diagnostics.Process]::GetCurrentProcess().StartTime.ToUniversalTime()))
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# Code natif (native\*.cs) : DLL compilée par build.ps1, écrite par le lanceur à côté du script, dans le dossier réservé aux
# administrateurs, et chargée depuis ce fichier. Aucune compilation C# sur le poste (Add-Type : 0,5 à 1 s par bloc à la
# première ouverture après chaque mise à jour). Les types (_OlivM.*) sont visibles de tous les runspaces (même domaine
# d'application). Échec signalé par 02-journaux.ps1. Jusqu'à la 2.0.17, la DLL était compressée dans le script et chargée en
# mémoire : façon de faire des logiciels malveillants, le script était détecté par Microsoft Defender et Kaspersky.
$NativeSha = '__NATIVE_SHA__'; $NativePath = Join-Path $env:ProgramData ('Oliv_Maintenance\App\olivm_natif_{0}.dll' -f $NativeSha.Substring(0, 12))
function Import-NativeDll {
    if ($NativeSha.StartsWith('__')) { throw 'code natif absent : lancer la version construite par build.ps1' }
    # fichier gardé ouvert, fermé à l'écriture, du contrôle de l'empreinte au chargement : jamais remplacé entre les deux
    $f = [IO.File]::Open($NativePath, 'Open', 'Read', 'Read'); $h = [Security.Cryptography.SHA256]::Create()
    try {
        if ([BitConverter]::ToString($h.ComputeHash($f)).Replace('-', '') -ne $NativeSha) { throw "code natif modifié ($NativePath) : non chargé" }
        [void][Reflection.Assembly]::LoadFrom($NativePath)
    } finally { $h.Dispose(); $f.Dispose() }
}
# <cmd> (gardé par build.ps1 dans Oliv_Maintenance.cmd seulement, sans lanceur pour écrire la DLL) : dossier au nom imprévisible,
# créé d'un coup avec ses droits (Administrateurs et SYSTEM) ; dossiers des lancements précédents supprimés s'ils sont libres
$NativeB64 = '__NATIVE_B64__'; $NativeOld = @([IO.Directory]::GetDirectories($env:ProgramData, 'Oliv_Maintenance_natif_*'))
$NativeDir = Join-Path $env:ProgramData ('Oliv_Maintenance_natif_' + [guid]::NewGuid().ToString('N')); $NativePath = Join-Path $NativeDir 'olivm_natif.dll'
try {
    $sec = [Security.AccessControl.DirectorySecurity]::new(); $sec.SetSecurityDescriptorSddlForm('O:BAD:P(A;OICI;FA;;;BA)(A;OICI;FA;;;SY)')
    [void][IO.Directory]::CreateDirectory($NativeDir, $sec); [IO.File]::WriteAllBytes($NativePath, [Convert]::FromBase64String($NativeB64))
} catch { $null = $_ }
# </cmd>
$NativeErr = $null; try { Import-NativeDll } catch { $NativeErr = $_ }
# <cmd>
foreach ($d in $NativeOld) { try { [_OlivM.SafeFs]::RemoveTree($d) } catch { $null = $_ } }
# </cmd>
# droits du dossier de l'application (00-entree.ps1) : mise en conformité par le code natif, donc après son chargement
$AppDirState = try { Protect-AppDir (Join-Path $env:ProgramData 'Oliv_Maintenance') } catch { "unsafe : $($_.Exception.Message)" }
$AppDirSafe  = $AppDirState -in 'ok', 'fixed'
# outils écrits par l'application (portables en préparation, configuration déployée) : droits d'écriture réservés aux
# administrateurs, hors du dossier vidé à chaque nouvelle version
$AppToolsDir = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils'
# AppUserModelID propre au processus, posé avant toute fenêtre : la barre des tâches ne regroupe plus l'outil
# avec PowerShell et affiche l'icône de la fenêtre (logo Oliv_Maintenance) au lieu de celle de powershell.exe
try { [void][_OlivM.Shell]::SetCurrentProcessExplicitAppUserModelID('Oliv.Maintenance') } catch {}

