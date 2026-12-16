<#
.SYNOPSIS
    Lance un script de test dans Windows Sandbox (environnement jetable) et attend son résultat.

.DESCRIPTION
    Prépare un dossier d'entrée (copie des sources, des tests, des outils, de la DLL native et des exe demandés), monté en
    lecture seule dans la Sandbox sous C:\sbx\in, et un dossier de sortie monté en écriture sous C:\sbx\out. Le script
    -Script (chemin relatif à C:\sbx\in) est exécuté à l'ouverture de session (compte administrateur de la Sandbox) ; sa
    sortie est écrite dans C:\sbx\out\console.txt, puis la Sandbox s'arrête. Rien n'est exécuté sur le poste hôte.
    Une seule Sandbox à la fois (limite de Windows) : une Sandbox déjà ouverte est refusée.

.EXAMPLE
    .\tools\Start-SandboxRun.ps1 -Script 'tools\Measure-Performance.ps1' -Arguments '-Exe C:\sbx\in\exe\Oliv_Maintenance_1.20.17.exe -OutFile C:\sbx\out\perf.json' -Exe .\dist\Oliv_Maintenance_1.20.17.exe -OutDir $env:TEMP\sbx-perf
#>
param(
    [Parameter(Mandatory)] [string]$Script,
    [string]$Arguments = '',
    [string[]]$Exe = @(),
    [Parameter(Mandatory)] [string]$OutDir,
    [switch]$Network,
    [int]$TimeoutMinutes = 60
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (Get-Process WindowsSandboxRemoteSession, WindowsSandboxClient -ErrorAction SilentlyContinue) { throw 'Une Windows Sandbox est déjà ouverte : la fermer avant.' }
$OutDir = [IO.Path]::GetFullPath($OutDir)
$in = Join-Path $OutDir 'in'; $out = Join-Path $OutDir 'out'
foreach ($d in $in, $out) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force }; New-Item -ItemType Directory -Path $d | Out-Null }
foreach ($d in 'src', 'tests', 'tools', 'native') { Copy-Item -LiteralPath (Join-Path $root $d) -Destination $in -Recurse }
New-Item -ItemType Directory -Path (Join-Path $in 'dist\obj'), (Join-Path $in 'exe') | Out-Null
$dll = Join-Path $root 'dist\obj\olivm_natif.dll'
if (Test-Path -LiteralPath $dll) { Copy-Item -LiteralPath $dll -Destination (Join-Path $in 'dist\obj') }
foreach ($e in $Exe) { Copy-Item -LiteralPath $e -Destination (Join-Path $in 'exe') }
# script lancé à l'ouverture de session : sortie consignée, fin signalée par done.txt, puis arrêt de la Sandbox
$run = @"
`$ErrorActionPreference = 'Continue'
Set-Location C:\sbx\in
try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\sbx\in\$Script" $Arguments *> C:\sbx\out\console.txt } catch { `$_ | Out-File -Append C:\sbx\out\console.txt }
"fin `$(Get-Date -Format o)" | Out-File C:\sbx\out\done.txt
shutdown.exe /s /t 5
"@
[IO.File]::WriteAllText((Join-Path $in '_run.ps1'), $run, [Text.UTF8Encoding]::new($true))
$wsb = @"
<Configuration>
  <Networking>$(if ($Network) { 'Enable' } else { 'Disable' })</Networking>
  <MemoryInMB>6144</MemoryInMB>
  <MappedFolders>
    <MappedFolder><HostFolder>$in</HostFolder><SandboxFolder>C:\sbx\in</SandboxFolder><ReadOnly>true</ReadOnly></MappedFolder>
    <MappedFolder><HostFolder>$out</HostFolder><SandboxFolder>C:\sbx\out</SandboxFolder><ReadOnly>false</ReadOnly></MappedFolder>
  </MappedFolders>
  <LogonCommand><Command>powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\sbx\in\_run.ps1</Command></LogonCommand>
</Configuration>
"@
$wf = Join-Path $OutDir 'run.wsb'
[IO.File]::WriteAllText($wf, $wsb, [Text.UTF8Encoding]::new($false))
Start-Process -FilePath $wf
$lim = (Get-Date).AddMinutes($TimeoutMinutes)
while (-not (Test-Path -LiteralPath (Join-Path $out 'done.txt')) -and (Get-Date) -lt $lim) { Start-Sleep -Seconds 5 }
if (-not (Test-Path -LiteralPath (Join-Path $out 'done.txt'))) { Write-Warning "Pas de fin en $TimeoutMinutes min : Sandbox laissée ouverte ($out)." }
Get-Content -LiteralPath (Join-Path $out 'console.txt') -ErrorAction SilentlyContinue
