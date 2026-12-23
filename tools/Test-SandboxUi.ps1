<#
.SYNOPSIS
    Revue 1.20.16, C-05 et C-07 : position et taille réelles du menu « Appliquer les recommandations » à 100 % et 150 %
    (zoom de l'interface), mesurées par UI Automation dans Windows Sandbox.
.DESCRIPTION
    Pour chaque zoom : zoom.txt écrit, application lancée par l'exe, onglet Système, menu ouvert ; relevé des rectangles
    (pixels écran) du bouton, du menu et de sa première ligne. Sortie : une ligne par zoom et les rapports 150 / 100.
#>
param([Parameter(Mandatory)] [string]$Exe)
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
function Stop-App {
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '_OLIVM_SELF' })) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 2
}
function Wait-Responsive([IntPtr]$Hwnd) { $ok = 0; $lim = [DateTime]::UtcNow.AddSeconds(120); while ($ok -lt 5 -and [DateTime]::UtcNow -lt $lim) { $p = [PerfPing]::Ping($Hwnd, 5000); if ($p -ge 0 -and $p -lt 100) { $ok++ } else { $ok = 0 }; Start-Sleep -Milliseconds 20 } }
$etat = Join-Path $env:ProgramData 'Oliv_Maintenance\Maintenance\_etat'
$res = @{}
foreach ($z in '1.0', '1.5') {
    Stop-App
    [void][IO.Directory]::CreateDirectory($etat); [IO.File]::WriteAllText((Join-Path $etat 'zoom.txt'), $z)
    Start-Process -FilePath $Exe
    $win = $null; $proc = $null; $lim = [DateTime]::UtcNow.AddSeconds(180)
    while (-not $win -and [DateTime]::UtcNow -lt $lim) { if (-not $proc) { $proc = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '_OLIVM_SELF' })[0] }; if ($proc) { $win = Find-MainWindow ([int]$proc.ProcessId) }; if (-not $win) { Start-Sleep -Milliseconds 200 } }
    if (-not $win) { Write-Output "zoom $z : fenêtre introuvable"; continue }
    Wait-Responsive ([IntPtr]$win.Current.NativeWindowHandle); Start-Sleep -Seconds 3
    Invoke-Element (Find-ById $win 'NavPerf'); Start-Sleep -Seconds 2
    $b = Find-ById $win 'RecBtn'
    if (-not $b) { Write-Output "zoom $z : bouton RecBtn introuvable"; continue }
    $br = $b.Current.BoundingRectangle
    Invoke-Element $b; Start-Sleep -Seconds 1
    $pc = [Windows.Automation.PropertyCondition]::new($AE::ProcessIdProperty, [object][int]$proc.ProcessId)
    $menu = $AE::RootElement.FindFirst([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.AndCondition]::new($pc, [Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, [Windows.Automation.ControlType]::Menu)))
    $item = $(if ($menu) { $menu.FindFirst([Windows.Automation.TreeScope]::Descendants, [Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty, [Windows.Automation.ControlType]::MenuItem)) })
    if (-not $item) { Write-Output "zoom $z : menu introuvable"; continue }
    $mr = $menu.Current.BoundingRectangle; $ir = $item.Current.BoundingRectangle
    $res[$z] = @{ BtnH = $br.Height; ItemH = $ir.Height; ItemW = $ir.Width; Gap = $br.Top - $mr.Bottom; MenuLeft = $mr.Left; BtnLeft = $br.Left }
    Write-Output ('zoom {0} : bouton {1}x{2} en ({3};{4}) ; menu {5}x{6} en ({7};{8}) ; 1re ligne {9}x{10} ; écart menu-bouton {11} px ; décalage gauche {12} px' -f $z, $br.Width, $br.Height, $br.Left, $br.Top, $mr.Width, $mr.Height, $mr.Left, $mr.Top, $ir.Width, $ir.Height, ($br.Top - $mr.Bottom), ($mr.Left - $br.Left))
}
Stop-App
if ($res['1.0'] -and $res['1.5']) {
    Write-Output ('rapport 150/100 : bouton {0:N2} ; ligne de menu {1:N2} (C-07 : zoom appliqué au menu si proche du bouton)' -f ($res['1.5'].BtnH / $res['1.0'].BtnH), ($res['1.5'].ItemH / $res['1.0'].ItemH))
}
Remove-Item (Join-Path $etat 'zoom.txt') -ErrorAction SilentlyContinue
