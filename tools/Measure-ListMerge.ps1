<#
.SYNOPSIS
    Mesure la fusion d'une liste relue (Services, Tâches planifiées) dans les lignes déjà affichées : Merge-ListData.

.DESCRIPTION
    Charge Merge-ListData depuis src\33-listes.ps1 (arbre syntaxique, rien d'autre n'est exécuté), construit N lignes
    factices au format de la liste des services (objets lus depuis le cache JSON : PSCustomObject), puis chronomètre la
    fusion de données neuves de même composition (cas de chaque actualisation). Aucune fenêtre, aucune modification du
    poste. Windows PowerShell 5.1.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Measure-ListMerge.ps1 -Rows 280 -Runs 7
#>
[CmdletBinding()]
param([int]$Rows = 280, [int]$Runs = 7)
$ErrorActionPreference = 'Stop'
$src = Join-Path (Split-Path -Parent $PSScriptRoot) 'src\33-listes.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($src, [ref]$null, [ref]$null)
$f = $ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Merge-ListData' }, $true)
if (-not $f) { throw 'Merge-ListData introuvable dans src\33-listes.ps1.' }
. ([scriptblock]::Create($f.Extent.Text))

function New-SampleItem([int]$I, [string]$State) {
    # même composition qu'un service lu par $SvcReadScript, passé par le cache JSON (ConvertFrom-Json)
    '{{"Name":"svc{0}","Disp":"Service {0}","State":"{1}","Start":"Manual","Stop":true,"Co":"Éditeur","Ms":false,"User":false,"Desc":"Description du service {0}","File":"C:\\Windows\\System32\\svc{0}.dll"}}' -f $I, $State | ConvertFrom-Json
}
$res = foreach ($run in 1..$Runs) {
    $ListUI = @{ Rows = @{}; Data = @() }
    $ListUI.Data = @(foreach ($i in 1..$Rows) { New-SampleItem $i 'Stopped' })
    foreach ($o in $ListUI.Data) { $ListUI.Rows[$o.Name] = @{ Row = [pscustomobject]@{ DataContext = $o } } }
    $new = @(foreach ($i in 1..$Rows) { New-SampleItem $i 'Running' })
    $sw = [Diagnostics.Stopwatch]::StartNew()
    Merge-ListData $ListUI 'Name' $new { throw 'reconstruction inattendue' } { param($k) $null = $k }
    $ms = $sw.Elapsed.TotalMilliseconds
    # contrôle : valeurs neuves bien reportées dans les lignes affichées
    if (@($ListUI.Rows.Values | Where-Object { $_.Row.DataContext.State -ne 'Running' }).Count) { throw 'fusion incomplète' }
    [math]::Round($ms, 1)
}
$sorted = @($res | Sort-Object)
'Merge-ListData, {0} lignes : médiane {1} ms (min {2}, max {3}) sur {4} passages' -f $Rows, $sorted[[int][math]::Floor(($sorted.Count - 1) / 2)], $sorted[0], $sorted[-1], $Runs
