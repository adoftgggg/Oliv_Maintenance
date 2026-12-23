<#
.SYNOPSIS
    Mesure des performances de Oliv_Maintenance (démarrage, onglets, fenêtres, recherche, tâches de fond, repos).

.DESCRIPTION
    À lancer en administrateur dans un environnement jetable (Windows Sandbox, VM) : l'application est lancée, pilotée par
    UI Automation (onglets, recherche, fenêtres secondaires, sélection des recommandations), puis tuée. Aucun réglage
    n'est appliqué au système (la sélection des recommandations reste en attente).

    Deux sources de mesure :
    - externes (toutes versions) : lancement de l'exe jusqu'à la fenêtre visible (UI Automation), puis jusqu'à la fenêtre
      utilisable (fil d'interface qui répond à WM_NULL en moins de 100 ms, 5 fois de suite) ; processeur et mémoire du
      processus de l'application au repos (fenêtre affichée, réduite, masquée dans la zone de notification) ;
    - internes (1.20.17 et suivantes) : repères écrits par l'application quand _OLIVM_PERF=1 (Write-PerfMark,
      src\01-natif.ps1), dans C:\ProgramData\Oliv_Maintenance\Maintenance\_etat\perf.tsv : préparation du script, XAML,
      premier affichage de chaque onglet et fenêtre jusqu'au fil d'interface libre (ApplicationIdle), recherche globale,
      durée des tâches de fond (Windows Update, constructeur, logiciels, nettoyage, diagnostic...).

    Résultat : un fichier JSON (une entrée par lancement) et un tableau médian affiché à la fin.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Measure-Performance.ps1 -Exe C:\sbx\in\Oliv_Maintenance_1.20.17.exe -OutFile C:\sbx\out\perf-1.20.17.json
#>
param(
    [Parameter(Mandatory)] [string]$Exe,
    [Parameter(Mandatory)] [string]$OutFile,
    [int]$Runs = 3,
    [int]$IdleSeconds = 20
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PerfPing {
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam, uint flags, uint timeout, out IntPtr result);
    // durée de réponse du fil d'interface (ms), -1 au-delà du délai
    public static int Ping(IntPtr hwnd, int timeoutMs) {
        IntPtr r; var sw = System.Diagnostics.Stopwatch.StartNew();
        IntPtr ok = SendMessageTimeout(hwnd, 0, IntPtr.Zero, IntPtr.Zero, 0x0002, (uint)timeoutMs, out r);
        return ok == IntPtr.Zero ? -1 : (int)sw.ElapsedMilliseconds;
    }
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
    // clic gauche réel (éléments sans motif Invoke : vignettes de l'Accueil)
    public static void Click(int x, int y) { SetCursorPos(x, y); mouse_event(0x02, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(40); mouse_event(0x04, 0, 0, 0, IntPtr.Zero); }
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
    public static int UiThread(IntPtr hwnd) { int p; return GetWindowThreadProcessId(hwnd, out p); }
}
'@
$AE = [Windows.Automation.AutomationElement]
$Perf = Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\_etat\perf.tsv'
$TrayKey = 'HKCU:\Software\Oliv_Maintenance\Maintenance'

function Get-AppProcess {
    # processus de l'application : powershell.exe lancé par l'exe (variable _OLIVM_SELF), le plus récent
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '_OLIVM_SELF' } | Sort-Object CreationDate -Descending)[0]
}
function Find-MainWindow([int]$ProcessId) {
    $c = [Windows.Automation.AndCondition]::new(
        [Windows.Automation.PropertyCondition]::new($AE::ProcessIdProperty, [object][int]$ProcessId),
        [Windows.Automation.PropertyCondition]::new($AE::NameProperty, 'Oliv_Maintenance'))
    $AE::RootElement.FindFirst([Windows.Automation.TreeScope]::Children, $c)
}
function Find-ById($Root, [string]$Id) {
    $Root.FindFirst([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.PropertyCondition]::new($AE::AutomationIdProperty, $Id))
}
function Find-ByName($Root, [string]$Name, $Type = $null) {
    $c = [Windows.Automation.PropertyCondition]::new($AE::NameProperty, $Name)
    if ($Type) { $c = [Windows.Automation.AndCondition]::new($c, [Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, $Type)) }
    $Root.FindFirst([Windows.Automation.TreeScope]::Descendants, $c)
}
function Invoke-Element($El) { ($El.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern)).Invoke() }
# repères de l'application lus depuis l'heure de référence (UTC) : nom, détail, ms écoulées
function Read-Mark([datetime]$T0) {
    if (-not (Test-Path -LiteralPath $Perf)) { return @() }
    # fichier ouvert en partage : l'application y ajoute des lignes pendant la lecture (avant : ReadAllLines, IOException)
    $txt = ''
    for ($i = 0; $i -lt 5; $i++) {
        try { $fs = [IO.FileStream]::new($Perf, 'Open', 'Read', 'ReadWrite, Delete'); try { $txt = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8).ReadToEnd() } finally { $fs.Dispose() }; break }
        catch { Start-Sleep -Milliseconds 100 }
    }
    @(foreach ($l in ($txt -split "`r?`n")) {
        $f = $l -split "`t"; if ($f.Count -lt 3) { continue }
        [pscustomobject]@{ Name = $f[1]; Detail = $f[2]; Ms = [math]::Round(([datetime]::Parse($f[0]).ToUniversalTime() - $T0).TotalMilliseconds) }
    })
}
function Wait-Mark([datetime]$T0, [string]$Name, $Detail = $null, [int]$TimeoutS = 60, [int]$After = 0) {
    # version sans repères (avant 1.20.17) : mesures externes seulement
    if ($script:NoMarks) { return $null }
    $lim = [DateTime]::UtcNow.AddSeconds($TimeoutS)
    while ([DateTime]::UtcNow -lt $lim) {
        $m = @(Read-Mark $T0 | Where-Object { $_.Name -eq $Name -and ($null -eq $Detail -or $_.Detail -eq $Detail) -and $_.Ms -ge $After })
        if ($m.Count) { return $m[0] }
        Start-Sleep -Milliseconds 100
    }
    $null
}
# fil d'interface utilisable : 5 réponses consécutives à WM_NULL en moins de 100 ms
function Wait-Responsive([IntPtr]$Hwnd, [int]$TimeoutS = 120) {
    $lim = [DateTime]::UtcNow.AddSeconds($TimeoutS); $ok = 0
    while ([DateTime]::UtcNow -lt $lim) {
        $p = [PerfPing]::Ping($Hwnd, 5000)
        if ($p -ge 0 -and $p -lt 100) { $ok++; if ($ok -ge 5) { return $true } } else { $ok = 0 }
        Start-Sleep -Milliseconds 20
    }
    $false
}
# processeur (ms de temps CPU par seconde) et mémoire (Mo) du processus de l'application sur une durée
function Measure-Idle([int]$ProcessId, [int]$Seconds, [int]$UiThread = 0) {
    $p = Get-Process -Id $ProcessId; $c0 = $p.TotalProcessorTime.TotalMilliseconds
    # profil : temps processeur par fil (fil d'interface repéré par la fenêtre principale, autres fils = runspaces, .NET)
    $t0 = @{}; foreach ($t in $p.Threads) { try { $t0[$t.Id] = $t.TotalProcessorTime.TotalMilliseconds } catch { $null = $_ } }
    Start-Sleep -Seconds $Seconds
    $p.Refresh()
    $th = @(foreach ($t in $p.Threads) { try { [pscustomobject]@{ Id = $t.Id; Ms = $t.TotalProcessorTime.TotalMilliseconds - $(if ($t0.ContainsKey($t.Id)) { $t0[$t.Id] } else { 0 }) } } catch { $null = $_ } }) | Sort-Object Ms -Descending
    $top = @($th | Select-Object -First 4 | ForEach-Object { '{0}{1}={2:N1}' -f $(if ($_.Id -eq $UiThread) { 'UI:' } else { '' }), $_.Id, ($_.Ms / $Seconds) }) -join ' '
    [pscustomobject]@{ CpuMsPerS = [math]::Round(($p.TotalProcessorTime.TotalMilliseconds - $c0) / $Seconds, 1); WorkingSetMB = [math]::Round($p.WorkingSet64 / 1MB); PrivateMB = [math]::Round($p.PrivateMemorySize64 / 1MB)
        UiMsPerS = [math]::Round((@($th | Where-Object { $_.Id -eq $UiThread }) | Measure-Object Ms -Sum).Sum / $Seconds, 1); Threads = $p.Threads.Count; TopThreads = $top }
}
function Stop-App {
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '_OLIVM_SELF' })) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 2
}

$all = [Collections.Generic.List[object]]::new()
New-Item -ItemType Directory -Force -Path $TrayKey | Out-Null
Set-ItemProperty $TrayKey FermerReduit 0 -Type DWord
# lancement de préparation (droits du dossier, premier extrait du script, caches de Windows) : non compté
$env:_OLIVM_PERF = '1'
for ($run = 0; $run -le $Runs; $run++) {
    $tray = $run -eq $Runs -and $Runs -gt 1
    Set-ItemProperty $TrayKey ReduireZoneNotification ([int]$tray) -Type DWord
    Stop-App
    Remove-Item -LiteralPath $Perf -Force -ErrorAction SilentlyContinue
    $r = [ordered]@{ Run = $run; Warmup = ($run -eq 0) }
    Write-Output ('Lancement {0} ({1:HH:mm:ss})' -f $run, (Get-Date))
    $t0 = [DateTime]::UtcNow
    Start-Process -FilePath $Exe
    # fenêtre visible
    $win = $null; $proc = $null; $lim = [DateTime]::UtcNow.AddSeconds(180)
    while (-not $win -and [DateTime]::UtcNow -lt $lim) {
        if (-not $proc) { $proc = Get-AppProcess }
        if ($proc) { $win = Find-MainWindow ([int]$proc.ProcessId) }
        if (-not $win) { Start-Sleep -Milliseconds 50 }
    }
    if (-not $win) { $r.Error = 'fenêtre introuvable'; $all.Add([pscustomobject]$r); continue }
    $r.WindowShownMs = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
    $hwnd = [IntPtr]$win.Current.NativeWindowHandle
    [void](Wait-Responsive $hwnd)
    $r.WindowUsableMs = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
    $script:NoMarks = $false; if (-not (Wait-Mark $t0 'script' -TimeoutS 3)) { $script:NoMarks = $true; $r.NoMarks = $true }
    foreach ($m in 'script', 'xaml-start', 'xaml', 'ready', 'rendered', 'idle') { $x = Wait-Mark $t0 $m -TimeoutS 5; if ($x) { $r["Mark_$m"] = $x.Ms } }
    $x = Wait-Mark $t0 'lazy-end' -TimeoutS 90; if ($x) { $r.Mark_lazyEnd = $x.Ms }
    if ($run -eq 0) { Stop-App; $all.Add([pscustomobject]$r); continue }

    # premier affichage de chaque onglet : clic, puis fil d'interface libre (repère page-idle) ou, à défaut, WM_NULL
    foreach ($pg in 'Maint', 'Perf', 'Secu', 'Perso', 'Apps', 'Svc', 'Tools', 'Log', 'Info') {
        $b = Find-ById $win "Nav$pg"; if (-not $b) { continue }
        $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds); $sw = [Diagnostics.Stopwatch]::StartNew()
        Invoke-Element $b
        $i = Wait-Mark $t0 'page-idle' $pg -TimeoutS 60 -After $tc
        if ($i) { $r["Tab_$pg"] = $i.Ms - $tc } else { Start-Sleep -Milliseconds 50; [void](Wait-Responsive $hwnd); $r["TabExt_$pg"] = $sw.ElapsedMilliseconds }
        Start-Sleep -Milliseconds 400
    }
    # recherche globale (index construit à la première recherche)
    $sb = Find-ById $win 'GlobalSearch'
    if ($sb) {
        $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
        ($sb.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern)).SetValue('pare-feu')
        $i = Wait-Mark $t0 'search-idle' 'pare-feu' -TimeoutS 30 -After $tc; if ($i) { $r.Search_first = $i.Ms - $tc }
        $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
        ($sb.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern)).SetValue('imprimante')
        $i = Wait-Mark $t0 'search-idle' 'imprimante' -TimeoutS 30 -After $tc; if ($i) { $r.Search_next = $i.Ms - $tc }
        ($sb.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern)).SetValue('')
        Start-Sleep -Milliseconds 300
    }
    # menu « Appliquer les recommandations » (onglet Système), puis sélection des recommandations vertes
    $b = Find-ById $win 'NavPerf'; if ($b) { Invoke-Element $b; Start-Sleep -Milliseconds 600 }
    $b = Find-ById $win 'RecBtn'
    if ($b) {
        $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds); Invoke-Element $b
        $i = Wait-Mark $t0 'win-idle' 'RecMenu' -TimeoutS 30 -After $tc; if ($i) { $r.Menu_Rec = $i.Ms - $tc }
        Start-Sleep -Milliseconds 300
        $items = @($AE::RootElement.FindAll([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, [Windows.Automation.ControlType]::MenuItem)))
        $it = @($items | Where-Object { $_.Current.ProcessId -eq [int]$proc.ProcessId })[0]
        if ($it) {
            $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
            try { Invoke-Element $it } catch { ($it.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern)).Expand() }
            $i = Wait-Mark $t0 'rec-idle' -TimeoutS 30 -After $tc; if ($i) { $r.Rec_Select = $i.Ms - $tc }
        }
    }
    # fenêtres secondaires : Espace disque (Maintenance), Moniteur et Variables d'environnement (Outils)
    foreach ($w in @(@{ K = 'Space'; Page = 'Maint'; Id = 'SpaceBtn' }, @{ K = 'Monitor'; Page = 'Info'; Name = 'Processeur'; Mouse = $true }, @{ K = 'Env'; Page = 'Tools'; Name = 'Gérer les variables...' })) {
        $b = Find-ById $win "Nav$($w.Page)"; if ($b) { Invoke-Element $b; Start-Sleep -Milliseconds 600 }
        $b = $(if ($w.Id) { Find-ById $win $w.Id } elseif ($w.Mouse) { Find-ByName $win $w.Name } else { Find-ByName $win $w.Name ([Windows.Automation.ControlType]::Button) })
        if (-not $b) { $r["Win_$($w.K)"] = 'bouton introuvable'; continue }
        $tc = [math]::Round(([DateTime]::UtcNow - $t0).TotalMilliseconds)
        if ($w.Mouse) { $rc = $b.Current.BoundingRectangle; [PerfPing]::Click([int]($rc.X + $rc.Width / 2), [int]($rc.Y + $rc.Height / 2)) } else { Invoke-Element $b }
        $i = Wait-Mark $t0 'win-idle' $w.K -TimeoutS 60 -After $tc; if ($i) { $r["Win_$($w.K)"] = $i.Ms - $tc }
        Start-Sleep -Seconds 1
        # fenêtre secondaire fermée (toutes les fenêtres du processus sauf la principale)
        $c = [Windows.Automation.PropertyCondition]::new($AE::ProcessIdProperty, [object][int]$proc.ProcessId)
        foreach ($sw2 in @($AE::RootElement.FindAll([Windows.Automation.TreeScope]::Children, $c))) {
            if ($sw2.Current.NativeWindowHandle -ne $win.Current.NativeWindowHandle) { try { ($sw2.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern)).Close() } catch { $null = $_ } }
        }
        Start-Sleep -Milliseconds 500
    }
    # tâches de fond lancées au démarrage : durée entre lancement et libération (résolution : minuteur de l'interface)
    Start-Sleep -Seconds 5
    $marks = @(Read-Mark $t0)
    foreach ($j in @($marks | Where-Object { $_.Name -eq 'job' })) {
        $e = @($marks | Where-Object { $_.Name -eq 'job-end' -and $_.Detail -eq $j.Detail -and $_.Ms -ge $j.Ms })[0]
        $r["Job_$($j.Detail)"] = $(if ($e) { $e.Ms - $j.Ms } else { 'non terminée' })
    }
    # repos : fenêtre affichée, puis réduite (ou masquée dans la zone de notification au dernier lancement)
    $b = Find-ById $win 'NavInfo'; if ($b) { Invoke-Element $b }
    Start-Sleep -Seconds 3
    $uiT = [PerfPing]::UiThread($hwnd)
    $idle = Measure-Idle ([int]$proc.ProcessId) $IdleSeconds $uiT
    $r.IdleShown_UiMsPerS = $idle.UiMsPerS; $r.IdleShown_Threads = $idle.TopThreads; $r.IdleShown_ThreadCount = $idle.Threads
    $r.IdleShown_CpuMsPerS = $idle.CpuMsPerS; $r.IdleShown_WorkingSetMB = $idle.WorkingSetMB; $r.IdleShown_PrivateMB = $idle.PrivateMB
    ($win.GetCurrentPattern([Windows.Automation.WindowPattern]::Pattern)).SetWindowVisualState([Windows.Automation.WindowVisualState]::Minimized)
    Start-Sleep -Seconds 3
    $idle = Measure-Idle ([int]$proc.ProcessId) $IdleSeconds $uiT
    $k = $(if ($tray) { 'IdleTray' } else { 'IdleMin' })
    $r["$($k)_CpuMsPerS"] = $idle.CpuMsPerS; $r["$($k)_WorkingSetMB"] = $idle.WorkingSetMB; $r["$($k)_PrivateMB"] = $idle.PrivateMB
    $r["$($k)_UiMsPerS"] = $idle.UiMsPerS; $r["$($k)_Threads"] = $idle.TopThreads
    # régime établi : seconde mesure, une fois passés les traitements ponctuels de la réduction (libération de la mémoire)
    $idle = Measure-Idle ([int]$proc.ProcessId) $IdleSeconds $uiT
    $r["$($k)2_CpuMsPerS"] = $idle.CpuMsPerS; $r["$($k)2_UiMsPerS"] = $idle.UiMsPerS; $r["$($k)2_WorkingSetMB"] = $idle.WorkingSetMB; $r["$($k)2_Threads"] = $idle.TopThreads
    # repères relus après les mesures de repos (minuteur principal : lignes « tick » écrites toutes les 10 s)
    $r.Marks = @(@(Read-Mark $t0) | ForEach-Object { '{0}|{1}|{2}' -f $_.Ms, $_.Name, $_.Detail })
    Stop-App
    $all.Add([pscustomobject]$r)
    ConvertTo-Json -InputObject @($all) -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
}
ConvertTo-Json -InputObject @($all) -Depth 4 | Set-Content -LiteralPath $OutFile -Encoding UTF8
# médiane par point mesuré (lancements comptés seulement)
$keys = @($all | Where-Object { -not $_.Warmup } | ForEach-Object { $_.PSObject.Properties.Name } | Where-Object { $_ -notin 'Run', 'Warmup', 'Marks', 'Error' } | Select-Object -Unique)
foreach ($k in $keys) {
    $v = @($all | Where-Object { -not $_.Warmup -and $_.$k -is [ValueType] } | ForEach-Object { [double]$_.$k } | Sort-Object)
    if ($v.Count) { '{0,-28} {1,10}' -f $k, $v[[int][math]::Floor(($v.Count - 1) / 2)] }
}
