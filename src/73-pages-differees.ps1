$Lazy = @{ Done = $false; Steps = $null; Clock = $null }
$StartupSort = 'Nom'
function New-StartupCard {
    $script:su = New-Card 'Applications au démarrage' "Utilisateur : $UserName" ([string][char]0xE768)
    # barre : dossier Démarrage à gauche (aligné sur les noms), tri à droite (aligné sur la colonne des interrupteurs)
    $script:suBar = [Windows.Controls.DockPanel]::new()
    $suBar.Margin = New-Thickness 50 0 16 10; $suBar.LastChildFill = $false
    $script:suFolder  = New-Button 'Ouvrir le dossier Démarrage'
    [void]$suBar.Children.Add($suFolder)
    $sortBox = [Windows.Controls.StackPanel]::new(); $sortBox.Orientation = 'Horizontal'; [Windows.Controls.DockPanel]::SetDock($sortBox, 'Right')
    [void](Add-CardIcon $su 0xE72C 'Actualiser' { Update-StartupList; Update-PendingBar; Write-FileLog 'Applications au démarrage relues (modifications non appliquées conservées).' 'APP'; Show-Toast 'Applications au démarrage relues' })
    $sl = New-Text 'Trier :' 'Muted'; $sl.FontSize = 13; $sl.VerticalAlignment = 'Center'; $sl.Margin = New-Thickness 12 0 8 0
    [void]$sortBox.Children.Add($sl)
    $script:suSortName  = New-Button 'Nom'
    $script:suSortState = New-Button 'Actives d''abord'
    $suSortName.MinWidth = 70; $suSortName.Tag = 'Nom'; $suSortState.Tag = ''
    $suSortState.Margin = New-Thickness 0 0 0 0
    [void]$sortBox.Children.Add($suSortName); [void]$sortBox.Children.Add($suSortState); [void]$suBar.Children.Add($sortBox)
    [void]$su.Body.Children.Add($suBar)
    $script:StartupList = [Windows.Controls.StackPanel]::new()
    [void]$su.Body.Children.Add($StartupList)
    Add-Spacer $su.Body; [Windows.Controls.Grid]::SetIsSharedSizeScope($su.Card, $true)
    [void]$Ui.PerfRight.Children.Add($su.Card)
    try { Update-StartupList } catch { Write-UiLog "Lecture des applications au démarrage : $($_.Exception.Message)" 'ERROR' }

    $sortClick = {
        param($s, $e)
        $script:StartupSort = $(if ($s -eq $suSortState) { 'Etat' } else { 'Nom' })
        $suSortName.Tag  = $(if ($StartupSort -eq 'Nom') { 'on' } else { '' })
        $suSortState.Tag = $(if ($StartupSort -eq 'Etat') { 'on' } else { '' })
        Update-StartupList
    }
    $suSortName.Add_Click($sortClick); $suSortState.Add_Click($sortClick)
    $suSortName.Tag = 'on'
    $suFolder.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f (Join-Path $UserProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup')) })
}
function New-DebloatCard {
    $script:dx = New-Card 'Applications préinstallées' '' ([string][char]0xE74D)
    # liste lue en arrière-plan dès la construction de la carte ; icône Actualiser pour la relire (désinstallation : bandeau du bas)
    $script:dxRefresh = Add-CardIcon $dx 0xE72C 'Actualiser' { Update-AppxList }
    $script:AppxList = [Windows.Controls.StackPanel]::new()
    $AppxList.Margin = New-Thickness 50 0 16 12
    [void]$dx.Body.Children.Add($AppxList)
    # onglet Applications, mode « Préinstallées »
    [void]$Ui.AppsPreList.Children.Add($dx.Card)
    # lecture lancée au démarrage (fin de ce fichier) : résultat affiché s'il est arrivé, sinon à son arrivée (minuteur)
    if ($Sync.AppxScan) { Show-AppxList }
    elseif ($Sync.AppxRunning) {
        $t = New-Text 'Lecture des applications installées...' 'Muted'
        $t.Margin = New-Thickness 8 4 0 4
        [void]$AppxList.Children.Add($t)
    }
    else { Update-AppxList }
}
function Initialize-LazyStep {
    $q = [System.Collections.Queue]::new()
    $q.Enqueue(@{ K = 'Startup' })
    foreach ($g in @($Tweaks | Where-Object { $_.Page -eq 'Perf' } | ForEach-Object { $_.Group } | Select-Object -Unique)) {
        $q.Enqueue(@{ K = 'T'; Page = 'Perf'; Group = $g })
    }
    # mode jeu sous les réglages de Système (usage rare, avant : première carte de l'onglet)
    $q.Enqueue(@{ K = 'GameMode' })
    foreach ($g in @($Tweaks | Where-Object { $_.Page -eq 'Secu' } | ForEach-Object { $_.Group } | Select-Object -Unique)) {
        $q.Enqueue(@{ K = 'T'; Page = 'Secu'; Group = $g })
    }
    foreach ($g in @($Tweaks | Where-Object { $_.Page -eq 'Perso' } | ForEach-Object { $_.Group } | Select-Object -Unique)) {
        $q.Enqueue(@{ K = 'T'; Page = 'Perso'; Group = $g })
    }
    $q.Enqueue(@{ K = 'End' })
    $Lazy.Steps = $q
    $Lazy.Clock = [Diagnostics.Stopwatch]::StartNew()
}
# cartes de réglages : lectures lentes faites en arrière-plan (Start-TweakPrefetch) encore en cours, attendues 30 s au plus
# depuis le début de la construction différée (au-delà : lecture directe à la construction de la ligne)
function Test-LazyPreWait([double]$Elapsed) {
    [bool]($Sync.TwPreSrc -and -not $Sync.TwPreDone -and $Elapsed -lt 30)
}
function Get-LazyElapsed { $(if ($Lazy.Clock) { $Lazy.Clock.Elapsed.TotalSeconds } else { [double]0 }) }
# cartes de réglages à attendre : détections d'arrière-plan (matériel, applications installées : 60 s au plus) ou lecture
# anticipée des réglages lents (30 s au plus) ; même règle pour la construction différée et l'ouverture d'un onglet
function Test-LazyWait {
    $el = Get-LazyElapsed
    [bool]((-not (Test-NeedPreReady) -and $el -lt 60) -or (Test-LazyPreWait $el))
}
# Plus aucune attente sur le fil d'interface (avant : Start-Sleep de 50 ms en boucle, jusqu'à 30 s de fenêtre figée) :
# l'attente de la lecture anticipée est faite par le minuteur d'Invoke-LazyNext ; une construction synchrone
# (New-DeferredPage) lit directement les valeurs pas encore arrivées.
function Invoke-LazyStep {
    if (-not $Lazy.Steps -or $Lazy.Steps.Count -eq 0) { return $false }
    $s = $Lazy.Steps.Dequeue()
    # étape nommée pour le message de blocage (fichier seulement)
    $was = $Sync.UiStep; $Sync.UiStep = ('construction différée : {0} {1} {2}' -f $s.K, $s.Page, $s.Group).Trim()
    try { $null = Invoke-LazyStepCore $s } finally { $Sync.UiLast = $Sync.UiStep; $Sync.UiStep = $was }
    $true
}
function Invoke-LazyStepCore($s) {
    switch ($s.K) {
        'T' {
            if ($s.Page -eq 'Perf') { Add-TweakCard 'Perf' $Ui.PerfLeft $Ui.PerfRight @('Windows Update') $s.Group }
            elseif ($s.Page -eq 'Secu') {
                # Sécurité + Réseau | Confidentialité | Publicités et suggestions (Set-SecuLayout)
                $pn = $(switch ($s.Group) { 'Confidentialité' { $Ui.SecuMid } 'Publicités et suggestions' { $Ui.SecuRight } default { $Ui.SecuLeft } })
                Add-TweakCard 'Secu' $pn $pn @() $s.Group
            }
            else { Add-TweakCard 'Perso' $Ui.PersoLeft $Ui.PersoRight @('Explorateur, souris et presse-papiers', 'Intelligence artificielle') $s.Group }
        }
        'GameMode' { New-GameCard }
        'Startup' { New-StartupCard }
        'Lang' {
            try { New-LangCard } catch { Write-Ignored 'Langues et claviers' $_ }
        }
        'Debloat' { New-DebloatCard }
        'End' {
            $Lazy.Done = $true
            Write-PerfIdle 'lazy-end'
            Update-ApplyButton; Update-PendingBar
            # page de réglages ouverte pendant l'attente : « Lecture des réglages... » retiré, cartes affichées ; index de
            # recherche refait (construit sans ces pages pendant l'attente)
            # cartes de l'ancien onglet Outils, réparties dans les onglets de leur sujet (avant la recherche)
            try { New-ToolsPage } catch { Write-Ignored 'Cartes Licence, comptes, Wi-Fi, hosts, menu clic droit' $_ }
            Hide-LazyWait
            if ($SearchUI) { $SearchUI.Dirty = $true }
            # libération de la mémoire du démarrage, une fois les premières collectes terminées
            $mt = [Windows.Threading.DispatcherTimer]::new(); $mt.Interval = [TimeSpan]::FromSeconds(15)
            $mt.Add_Tick({ param($s, $e)
                $s.Stop()
                try { Invoke-MemoryTrim } catch { Write-Ignored 'Libération de la mémoire' $_ }
            })
            $mt.Start()
        }
    }
}
function Invoke-LazyNext {
    # réglages : attente de la détection matérielle d'arrière-plan (60 s au plus, fil d'interface libre) plutôt que de la
    # refaire au premier plan (requêtes WMI et Appx bloquantes ; avant : 8 s, dépassées à l'ouverture de session, d'où la
    # même lecture Appx et WMI relancée sur le fil d'interface pendant celle d'arrière-plan)
    # même minuteur pour la lecture anticipée des réglages lents (Defender, pare-feu, partage SMB : 30 s au plus)
    $nextT = $Lazy.Steps -and $Lazy.Steps.Count -and $Lazy.Steps.Peek().K -eq 'T'
    if ($nextT -and (Test-LazyWait)) {
        if (-not $Lazy.Wait) {
            $Lazy.Wait = [Windows.Threading.DispatcherTimer]::new()
            $Lazy.Wait.Interval = [TimeSpan]::FromMilliseconds(150)
            $Lazy.Wait.Add_Tick({ $Lazy.Wait.Stop(); Invoke-LazyNext })
        }
        $Lazy.Wait.Start(); return
    }
    if (Invoke-LazyStep) { [void]$Window.Dispatcher.BeginInvoke([Action]{ Invoke-LazyNext }, [Windows.Threading.DispatcherPriority]::Background) }
}
# construction synchrone (recherche, configuration, cartes, menu des recommandations) : sans attente, valeurs pas encore
# lues en arrière-plan lues directement
function New-DeferredPage {
    if ($Lazy.Done) { return }
    if (-not $Lazy.Steps) { Initialize-LazyStep }
    while (Invoke-LazyStep) { }
}
# onglet Système, Sécurité ou Personnalisation ouvert pendant la lecture anticipée des réglages : page affichée tout de
# suite avec « Lecture des réglages... » à la place des cartes, complétée par la construction différée (Invoke-LazyNext),
# fenêtre libre pendant l'attente. Repère sans style ni Tag : ignoré par les cartes et la recherche.
function Show-LazyWait([string]$Name) {
    if (-not $Lazy.WaitUI) { $Lazy.WaitUI = @{} }
    if ($Lazy.WaitUI[$Name]) { return }
    $pg = $Ui["Page$Name"]; $sv = $null
    foreach ($c in $pg.Children) { if ($c -is [Windows.Controls.ScrollViewer]) { $sv = $c } }
    if (-not $sv) { return }
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.Padding = New-Thickness 16 10 16 10; $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $bd.HorizontalAlignment = 'Center'; $bd.VerticalAlignment = 'Center'; $bd.IsHitTestVisible = $false
    $bd.Child = New-Text 'Lecture des réglages...' 'Muted'
    [Windows.Controls.Grid]::SetRow($bd, [Windows.Controls.Grid]::GetRow($sv))
    $sv.Visibility = 'Hidden'
    [void]$pg.Children.Add($bd)
    $Lazy.WaitUI[$Name] = @{ Mark = $bd; View = $sv }
}
function Hide-LazyWait {
    if (-not $Lazy.WaitUI -or -not $Lazy.WaitUI.Count) { return }
    foreach ($w in @($Lazy.WaitUI.Values)) { $w.View.Visibility = 'Visible'; [void]$w.Mark.Parent.Children.Remove($w.Mark) }
    $Lazy.WaitUI = @{}
    # cartes construites pendant l'attente : masquage et ordre enregistrés appliqués à la page affichée
    try { Update-CardVisibility "$($Sync.ShownPage)" } catch { Write-Ignored 'Cartes masquées' $_ }
}

function Get-AppxRow { if (-not $AppxList) { return @() }; @($AppxList.Children) + @($AppxList.Children | Where-Object { $_ -is [Windows.Controls.StackPanel] } | ForEach-Object { $_.Children }) | Where-Object { $_ -is [Windows.Controls.Border] -and $_.Tag.Check } }
function Get-AppxChecked { @(Get-AppxRow | Where-Object { $_.Tag.Check.IsChecked }) }
function Update-AppxRemoveBtn { Update-ApplyButton }
$AppxAfter = { Update-AppxRemoveBtn }
# Lecture des applications installées et provisionnées en arrière-plan (Get-AppxPackage -AllUsers prend plusieurs secondes)
$AppxScanScript = @'
$r = @{ Inst = @(); Prov = @(); Error = $null }
try { $r.Inst = @(Get-AppxPackage -AllUsers -ErrorAction Stop | ForEach-Object { $_.Name }) } catch { $r.Error = $_.Exception.Message }
try { $r.Prov = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop | ForEach-Object { $_.DisplayName }) } catch {
    if (-not $r.Error) { $r.Error = $_.Exception.Message }
}
$r.Stamp = [DateTime]::Now
$Sync.AppxScan = $r
$Sync.AppxRunning = $false
'@
function Update-AppxList {
    if (-not $AppxList) { return }
    Close-BgJob
    if ($Sync.AppxRunning -or $BgJobs.ContainsKey('Appx')) { return }
    $Sync.AppxRunning = $true
    $AppxList.Children.Clear()
    $t = New-Text 'Lecture des applications installées...' 'Muted'; $t.Margin = New-Thickness 8 4 0 4; [void]$AppxList.Children.Add($t)
    Update-AppxRemoveBtn
    Start-BgJob 'Appx' $AppxScanScript
}
function Show-AppxList {
    $r = $Sync.AppxScan; if (-not $r -or -not $AppxList) { return }
    # résultat affiché une seule fois (carte construite après l'arrivée du résultat : pas de 2e rendu par le minuteur)
    $script:AppxShown = $r.Stamp
    $AppxList.Children.Clear()
    $inst = @($r.Inst); $prov = @($r.Prov)
    $count = 0
    foreach ($a in (Get-SortedByLabel $AppxCatalog 'L')) {
        if (($inst -contains $a.N) -or ($prov -contains $a.N)) {
            # liste complète affichée (plus de repli « Afficher tout »)
            $cb = New-HoverCheck $AppxList ('{0}  ({1})' -f $a.L, $a.N) $(if ($a.C) { 'Application souvent utilisée (assistance, messagerie, jeux) : ne la supprimer que si elle ne sert pas sur ce poste.' } else { '' }) $AppxAfter
            $cb.Uid = '{0}  ({1})' -f $a.L, $a.N
            if ($a.C) {
                $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
                [void]$sp.Children.Add((New-Text $cb.Uid))
                $tg = New-Text 'à conserver si utilisée'
                $tg.FontSize = 11
                $tg.Margin = New-Thickness 10 1 0 0
                $tg.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush')
                [void]$sp.Children.Add($tg); $cb.Content = $sp
            }
            $cb.Tag = $a.N; $count++
        }
    }
    if ($count -eq 0) {
        $t = New-Text $(if ($r.Error) { "Lecture impossible : $($r.Error)" } else { 'Aucune application de la liste n''est installée.' }) 'Muted'
        $t.Margin = New-Thickness 8 4 0 4
        [void]$AppxList.Children.Add($t)
    }
    Update-AppxRemoveBtn
    Write-UiLog $(if ($r.Error) { "Applications préinstallées : $($r.Error)" } else { "Applications préinstallées : $count de la liste $(Get-Plural $count 'présente' 'présentes')." }) $(if ($r.Error) { 'WARN' } else { 'APP' })
}
# applications installées lues dès le chargement (partagées avec les détections des réglages : une seule lecture Appx)
$Sync.AppxRunning = $true; Start-BgJob 'Appx' $AppxScanScript
