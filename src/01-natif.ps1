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
# Code natif (native\*.cs) : DLL compilée par build.ps1 et embarquée ici compressée (base64), chargée en mémoire au
# démarrage. Aucune compilation C# sur le poste (Add-Type : 0,5 à 1 s par bloc à la première ouverture après chaque mise à
# jour, l'application n'étant ouverte que quelques fois par an), aucun fichier DLL écrit ni relu sur le disque. Les types
# (_OlivM.*) sont visibles de tous les runspaces (même domaine d'application). Échec signalé par 02-journaux.ps1.
$NativeDll = '__NATIVE_DLL__'
function Import-NativeDll {
    if ($NativeDll.StartsWith('__')) { throw 'code natif absent : lancer la version construite par build.ps1' }
    $z = [IO.Compression.GZipStream]::new([IO.MemoryStream]::new([Convert]::FromBase64String($NativeDll)), [IO.Compression.CompressionMode]::Decompress)
    $ms = [IO.MemoryStream]::new()
    try { $z.CopyTo($ms) } finally { $z.Dispose() }
    [void][Reflection.Assembly]::Load($ms.ToArray())
}
$NativeErr = $null; try { Import-NativeDll } catch { $NativeErr = $_ }
# droits du dossier de l'application (00-entree.ps1) : mise en conformité par le code natif, donc après son chargement
$AppDirState = try { Protect-AppDir (Join-Path $env:ProgramData 'Oliv_Maintenance') } catch { "unsafe : $($_.Exception.Message)" }
$AppDirSafe  = $AppDirState -in 'ok', 'fixed'
# outils écrits par l'application (portables en préparation, configuration déployée) : droits d'écriture réservés aux
# administrateurs, hors du dossier vidé à chaque nouvelle version
$AppToolsDir = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils'
# AppUserModelID propre au processus, posé avant toute fenêtre : la barre des tâches ne regroupe plus l'outil
# avec PowerShell et affiche l'icône de la fenêtre (logo Oliv_Maintenance) au lieu de celle de powershell.exe
try { [void][_OlivM.Shell]::SetCurrentProcessExplicitAppUserModelID('Oliv.Maintenance') } catch {}

