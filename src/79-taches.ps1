# ---------- Onglet Services et tâches, vue Tâches planifiées : même présentation que les services
# Lecture par l'interface COM du Planificateur (Schedule.Service, tâches masquées comprises), plus rapide que
# Get-ScheduledTaskInfo tâche par tâche. Microsoft = dossier \Microsoft ou auteur Microsoft. Actions à l'unité :
# Lancer / Arrêter (IRegisteredTask.Run / Stop), Désactiver / Activer (IRegisteredTask.Enabled).
$TskUI = @{ Data = $null; Reading = $false; Busy = $null; Scope = 'All'; RunOnly = $false; Rows = @{} }
$SvcUI.Mode = 'Svc'
function Set-SvcMode([string]$Mode) {
    $SvcUI.Mode = $Mode
    $Ui.SvcModeSvc.Tag = $(if ($Mode -eq 'Svc') { 'on' } else { '' }); $Ui.SvcModeTsk.Tag = $(if ($Mode -eq 'Tsk') { 'on' } else { '' })
    $Ui.SvcView.Visibility = $(if ($Mode -eq 'Svc') { 'Visible' } else { 'Collapsed' }); $Ui.TskView.Visibility = $(if ($Mode -eq 'Tsk') { 'Visible' } else { 'Collapsed' })
    if ($Mode -eq 'Tsk' -and -not $TskUI.Fresh -and -not $TskUI.Reading) { Start-TskRead }
    if ($Mode -eq 'Svc' -and -not $SvcUI.Fresh -and -not $SvcUI.Reading) { Start-SvcRead }
}
$Ui.SvcModeSvc.Add_Click({ Set-SvcMode 'Svc' })
$Ui.SvcModeTsk.Add_Click({ Set-SvcMode 'Tsk' })

$TskReadScript = @'
$items = [Collections.Generic.List[object]]::new()
function Get-Ind([string]$S) { if ($S -match '^\$\((@.+)\)$') { $S = $Matches[1] }; if ($S -like '@*') { try { $v = [_OlivM.Shell]::Indirect($S); if ($v) { return $v } } catch { $null = $_ } }; $S }
try {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    $stack = [Collections.Stack]::new(); $stack.Push($svc.GetFolder('\'))
    while ($stack.Count) {
        $f = $stack.Pop()
        try { foreach ($sub in @($f.GetFolders(0))) { $stack.Push($sub) } } catch { $null = $_ }
        $ts = @(); try { $ts = @($f.GetTasks(1)) } catch { continue }
        foreach ($t in $ts) {
            try {
                $d = $t.Definition; $au = Get-Ind "$($d.RegistrationInfo.Author)"
                $act = @(foreach ($a in $d.Actions) { if ($a.Type -eq 0) { ('{0} {1}' -f $a.Path, $a.Arguments).Trim() } elseif ($a.Type -eq 5) { 'Objet COM ' + $a.ClassId } else { 'Action de type ' + $a.Type } })
                # tâche jamais lancée : le Planificateur renvoie le 30/11/1999 (avant : seuil 1900, date affichée telle quelle)
                $last = [DateTime]$t.LastRunTime; $next = [DateTime]$t.NextRunTime
                $items.Add([pscustomobject]@{
                    Key = "$($t.Path)"; Name = "$($t.Name)"; Folder = "$($f.Path)"; State = [int]$t.State; Enabled = [bool]$t.Enabled
                    Last = $(if ($last.Year -ge 2000) { $last.ToString('o') } else { $null }); Next = $(if ($next.Year -ge 2000) { $next.ToString('o') } else { $null }); Res = [int]$t.LastTaskResult
                    Author = $au; Desc = (Get-Ind "$($d.RegistrationInfo.Description)"); Act = ($act -join "`n")
                    Ms = "$($f.Path)" -like '\Microsoft*' -or $au -match '^Microsoft'
                })
            } catch { $null = $_ }
        }
    }
    $Sync.TskRead = @{ Items = $items.ToArray(); Stamp = [DateTime]::Now }
} catch { $Sync.TskRead = @{ Error = $_.Exception.Message } }
'@
$TskActScript = @'
$a = $Sync.TskActReq; $r = @{ Key = $a.Key; Op = $a.Op; Ok = $false; Msg = '' }
try {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    # restauration : définition relue depuis la copie XML, enregistrée sous son nom d'origine (jamais par-dessus une tâche
    # existante : 2 = création seulement) avec le mode d'ouverture de session qu'elle déclare
    if ($a.Op -eq 'restore') {
        $def = $svc.NewTask(0); $def.XmlText = [IO.File]::ReadAllText($a.Bak)
        $fo = $svc.GetFolder('\')
        if ($a.Folder -ne '\') { try { $fo = $svc.GetFolder($a.Folder) } catch { $fo = $svc.GetFolder('\').CreateFolder($a.Folder.TrimStart('\'), $null) } }
        [void]$fo.RegisterTaskDefinition($a.Name, $def, 2, $null, $null, $def.Principal.LogonType, $null)
        $r.Ok = $true; $Sync.TskActRes = $r; return
    }
    $t = $svc.GetFolder($a.Folder).GetTask($a.Name)
    # suppression : copie de la définition (XML, avec dossier et nom dans un fichier .json voisin) écrite avant, rien supprimé
    # si elle échoue ; tâche restaurable ensuite (bouton « Tâches supprimées »)
    if ($a.Op -eq 'delete') {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($a.Bak))
        [IO.File]::WriteAllText($a.Bak, $t.Xml, [Text.Encoding]::Unicode)
        [IO.File]::WriteAllText([IO.Path]::ChangeExtension($a.Bak, '.json'), (ConvertTo-Json -InputObject @{ Folder = $a.Folder; Name = $a.Name; Date = (Get-Date).ToString('o') }), [Text.UTF8Encoding]::new($false))
        $svc.GetFolder($a.Folder).DeleteTask($a.Name, 0)
        $r.Ok = $true; $Sync.TskActRes = $r; return
    }
    switch ($a.Op) {
        'run' { [void]$t.Run($null) }
        'stop' { $t.Stop(0) }
        'disable' { $t.Enabled = $false }
        'enable' { $t.Enabled = $true }
    }
    if ($a.Op -eq 'run') { Start-Sleep -Milliseconds 800 }
    $r.State = [int]$t.State; $r.Enabled = [bool]$t.Enabled; $r.Res = [int]$t.LastTaskResult
    $l = [DateTime]$t.LastRunTime; $n = [DateTime]$t.NextRunTime
    $r.Last = $(if ($l.Year -ge 2000) { $l } else { $null }); $r.Next = $(if ($n.Year -ge 2000) { $n } else { $null })
    $r.Ok = $true
} catch {
    $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
    $r.Msg = $(if ($e.HResult -eq -2147024891) { 'accès refusé (tâche protégée par Windows)' } elseif ($e.HResult -eq -2147024713) { 'une tâche du même nom existe déjà (recréée par son logiciel ?) : la supprimer d''abord pour restaurer la copie' } elseif ($e.HResult -eq -2147024894) { 'tâche introuvable (déjà supprimée ?) : actualiser la liste' } else { $e.Message })
}
$Sync.TskActRes = $r
'@

function Start-TskRead {
    if ($TskUI.Reading -or $TskUI.Busy) { return }
    if (-not $TskUI.Data) { $c = Read-ListCache 'taches'; if ($c -and $c.Items.Count) { $TskUI.Data = $c.Items; $TskUI.Stamp = $c.Stamp; Update-TskList } }
    $TskUI.Reading = $true; $Sync.TskRead = $null
    $Ui.TskProg.IsIndeterminate = $true; $Ui.TskProg.Visibility = 'Visible'; $Ui.TskRefresh.IsEnabled = $false
    $Ui.TskStatus.Text = $(if ($TskUI.Data) { 'Liste du {0:dd/MM HH:mm} affichée  ·  actualisation en cours...' -f $TskUI.Stamp } else { 'Lecture des tâches planifiées...' })
    if (-not $TskUI.Data) { $Ui.TskEmpty.Text = 'Lecture des tâches planifiées...'; $Ui.TskEmpty.Visibility = 'Visible' }
    Start-BgJob 'TskRead' $TskReadScript
}
$BgJobDone['TskRead'] = {
    $TskUI.Reading = $false; $Ui.TskProg.Visibility = 'Collapsed'; $Ui.TskRefresh.IsEnabled = $true
    $r = $Sync.TskRead
    if (-not $r -or $r.Error) {
        $m = 'Lecture des tâches planifiées impossible : ' + $(if ($r) { $r.Error } else { 'tâche interrompue' })
        $Ui.TskStatus.Text = $m; if (-not $TskUI.Data) { $Ui.TskEmpty.Text = $m }
        Write-UiLog $m 'ERROR'; return
    }
    $TskUI.Stamp = $r.Stamp; $TskUI.Fresh = $true
    Merge-ListData $TskUI 'Key' @($r.Items | Sort-Object Ms, Name) { Update-TskList } { param($k) Set-TskRowLook $k } { param($t) New-TskRow $t } $Ui.TskList
    if ($TskUI.Changed -or $TskUI.SortKey -in 'State', 'Last', 'Next') { Set-TskOrder }
    Update-TskFilter
    Save-ListCache 'taches' $TskUI.Data $TskUI.Stamp
}
# construction par tranches de 40 lignes, comme les services (avant : 150 à 250 lignes d'un bloc sur le fil de
# l'interface, à l'ouverture de l'onglet et à chaque relecture) : la 1re tout de suite, la suite en priorité Background ;
# une nouvelle construction annule la précédente (numéro de génération). Tri et compteurs une fois la liste complète.
function Update-TskList {
    $TskUI.Gen = 1 + [int]$TskUI.Gen
    $Ui.TskList.Children.Clear(); $TskUI.Rows = @{}
    $TskUI.Pending = [Collections.Generic.Queue[object]]::new()
    foreach ($t in @($TskUI.Data)) { if ($t) { $TskUI.Pending.Enqueue($t) } }
    Add-TskRowChunk $TskUI.Gen
}
function Add-TskRowChunk([int]$Gen) {
    if ($Gen -ne $TskUI.Gen -or -not $TskUI.Pending) { return }
    $q = "$($Ui.TskFind.Text)".Trim() -replace '[\[\]\*\?]', ''
    $n = 0
    while ($TskUI.Pending.Count -and $n -lt 40) {
        $t = $TskUI.Pending.Dequeue(); $row = New-TskRow $t
        # filtre et recherche en cours appliqués dès la construction
        $row.Visibility = $(if (Test-TskVisible $t $q) { 'Visible' } else { 'Collapsed' })
        [void]$Ui.TskList.Children.Add($row); $n++
    }
    if ($TskUI.Pending.Count) {
        if (-not $TskUI.Busy -and -not $TskUI.Reading) { $Ui.TskStatus.Text = 'Affichage des tâches... ({0} sur {1})' -f $TskUI.Rows.Count, @($TskUI.Data).Count }
        [void]$Window.Dispatcher.BeginInvoke([Action[object]]{ param($g) try { Add-TskRowChunk $g } catch { $TskUI.Pending = $null; Write-Ignored 'Liste des tâches planifiées' $_ } }, [Windows.Threading.DispatcherPriority]::Background, [object]$Gen)
        return
    }
    $TskUI.Pending = $null
    Set-TskOrder
    Update-TskFilter
}
# résultat de la dernière exécution (codes SCHED_S_* / SCHED_E_* courants)
function Get-TskResultText([int]$Res, $Last) {
    if (-not $Last) { return '' }
    switch ($Res) { 0 { 'réussie' } 267009 { 'en cours' } 267011 { 'pas encore lancée' } 267014 { 'arrêtée' } -2147020576 { 'opérateur ou administrateur a refusé' } default { 'code 0x{0:X8}' -f $Res } }
}
# importance des tâches : Importante (mise à jour, sécurité, entretien de Windows), Désactivable si..., Windows, Logiciel
$TskImportant = @('\Microsoft\Windows\WindowsUpdate\*', '\Microsoft\Windows\UpdateOrchestrator\*', '\Microsoft\Windows\Windows Defender\*', '\Microsoft\Windows\TPM\*',
    '\Microsoft\Windows\BitLocker\*', '\Microsoft\Windows\Time Synchronization\*', '\Microsoft\Windows\WaaSMedic\*', '\Microsoft\Windows\Servicing\*',
    '\Microsoft\Windows\SoftwareProtectionPlatform\*', '\Microsoft\Windows\Plug and Play\*', '\Microsoft\Windows\TaskScheduler\*', '\Microsoft\Windows\Registry\*',
    '\Microsoft\Windows\SystemRestore\*', '\Microsoft\Windows\Chkdsk\*', '\Microsoft\Windows\InstallService\*', '\Microsoft\Windows\Shell\*', '\Microsoft\Windows\User Profile Service\*')
$TskOptional = [ordered]@{
    '\Microsoft\Windows\Customer Experience Improvement Program\*' = 'télémétrie (programme d''amélioration) : désactivable'
    '\Microsoft\Windows\Application Experience\*' = 'télémétrie de compatibilité : désactivable'
    '\Microsoft\Windows\Feedback\Siuf\*' = 'demandes d''avis de Windows : désactivable'
    '\Microsoft\Windows\DiskDiagnostic\*' = 'diagnostic disque envoyé à Microsoft : désactivable'
    '\Microsoft\Windows\Autochk\Proxy' = 'télémétrie : désactivable'
    '\Microsoft\Windows\PI\Sqm-Tasks' = 'télémétrie : désactivable'
    '\Microsoft\Windows\Windows Error Reporting\*' = 'rapports d''erreurs envoyés à Microsoft : désactivable'
    '\Microsoft\Windows\CloudExperienceHost\*' = 'suggestions de configuration du compte : désactivable'
    '\Microsoft\Windows\Maps\*' = 'si l''application Cartes n''est pas utilisée'
    '\Microsoft\XblGameSave\*' = 'si aucun jeu Xbox / Game Pass'
    '\Microsoft\Office\Office*Telemetry*' = 'télémétrie d''Office : désactivable'
    '\Microsoft\Office\OfficeTelemetry*' = 'télémétrie d''Office : désactivable'
    '\OneDrive*' = 'si OneDrive n''est pas utilisé'
    '\MicrosoftEdgeUpdate*' = 'à garder : Edge ne serait plus mis à jour'
    '\GoogleUpdate*' = 'à garder : Google Chrome ne serait plus mis à jour'
    '\GoogleSystem\*' = 'à garder : Google Chrome ne serait plus mis à jour'
}
function Get-TskLevel($T) {
    foreach ($p in $TskImportant) { if ($T.Key -like $p) { return @{ L = 'Importante'; B = 'ErrFgBrush'; T = 'Mise à jour, sécurité ou entretien de Windows : ne pas désactiver.' } } }
    foreach ($p in $TskOptional.Keys) {
        if ($T.Key -like $p) { $c = $TskOptional[$p]; return @{ L = $(if ($c -like 'à garder*') { 'À garder' } else { 'Désactivable' }); B = $(if ($c -like 'à garder*') { 'WarnFgBrush' } else { 'OkFgBrush' }); T = $c.Substring(0, 1).ToUpper() + $c.Substring(1) + '.' } }
    }
    if ($T.Ms) { return @{ L = 'Windows'; B = 'MutedBrush'; T = 'Tâche de Windows : à laisser telle quelle sauf besoin précis.' } }
    @{ L = 'Logiciel'; B = 'AccentBrush'; T = 'Créée par un logiciel (auteur : ' + $(if ($T.Author) { $T.Author } else { 'inconnu' }) + ') : souvent sa recherche de mises à jour ; désactivable si le logiciel ne sert plus ou se met à jour autrement.' }
}
# colonnes des tâches : celles des services, colonne des boutons élargie pour « Supprimer » (icône)
$TskColW = @(-2, 110, 100, 130, 0, 240)
function New-TskRow($T) {
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('SvcRow'); $b.Padding = New-Thickness 10 5 6 5; $b.DataContext = $T
    $g = [Windows.Controls.Grid]::new(); foreach ($w in $TskColW) { [void]$g.ColumnDefinitions.Add((New-SvcCol $w)) }
    $np = [Windows.Controls.StackPanel]::new(); $np.Margin = New-Thickness 0 0 10 0; $np.VerticalAlignment = 'Center'
    $t1 = New-Text $T.Name; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'; $t1.TextWrapping = 'NoWrap'
    $help = (@($T.Desc, $(if ($T.Author) { 'Auteur : ' + $T.Author }), $(if ($T.Act) { "Action :`n" + $T.Act })) | Where-Object { $_ }) -join "`n`n"
    $t2 = New-Text $T.Folder 'Muted'; $t2.FontSize = 11; $t2.TextTrimming = 'CharacterEllipsis'; $t2.TextWrapping = 'NoWrap'
    [void]$np.Children.Add((New-LabelWithHelp $t1 $help)); [void]$np.Children.Add($t2); [void]$g.Children.Add($np)
    $lv = Get-TskLevel $T; $lb = New-LevelCell $lv; [Windows.Controls.Grid]::SetColumn($lb, 1); [void]$g.Children.Add($lb)
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'
    $dot = [Windows.Shapes.Ellipse]::new(); $dot.Width = 8; $dot.Height = 8; $dot.Margin = New-Thickness 0 0 8 0; $dot.VerticalAlignment = 'Center'
    $st = New-Text ''; $st.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($dot); [void]$sp.Children.Add($st); [Windows.Controls.Grid]::SetColumn($sp, 2); [void]$g.Children.Add($sp)
    $lp = [Windows.Controls.StackPanel]::new(); $lp.VerticalAlignment = 'Center'; $lp.Margin = New-Thickness 0 0 8 0
    $l1 = New-Text ''; $l2 = New-Text '' 'Muted'; $l2.FontSize = 11
    [void]$lp.Children.Add($l1); [void]$lp.Children.Add($l2); [Windows.Controls.Grid]::SetColumn($lp, 3); [void]$g.Children.Add($lp)
    $nx = New-Text ''; $nx.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($nx, 4); [void]$g.Children.Add($nx)
    $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; $bp.VerticalAlignment = 'Center'
    $b1 = New-Button 'Lancer'; $b2 = New-Button 'Désactiver'
    foreach ($x in $b1, $b2) { $x.Width = 98; $x.MinWidth = 0; $x.Height = 28; $x.Padding = New-Thickness 6 0 6 0; $x.Margin = New-Thickness 4 0 0 0; $x.Tag = $T.Key; [void]$bp.Children.Add($x) }
    $b1.Add_Click({ param($s, $e) Invoke-TskAction "$($s.Tag)" "$($s.DataContext)" })
    $b2.Add_Click({ param($s, $e) Invoke-TskAction "$($s.Tag)" "$($s.DataContext)" })
    # suppression : tâches des logiciels seulement (dossier \Microsoft et tâches de Microsoft : désactivables, jamais
    # supprimées, Windows en dépend ou les recrée) ; place gardée sinon, boutons alignés d'une ligne à l'autre
    $b3 = New-ToolIconButton 0xE74D 'Supprimer la tâche (copie gardée, restaurable)' $T.Key { param($s, $e) Invoke-TskAction "$($s.Tag)" 'delete' }
    $b3.Margin = New-Thickness 4 0 0 0; $b3.Visibility = $(if ($T.Ms) { 'Hidden' } else { 'Visible' }); [void]$bp.Children.Add($b3)
    [Windows.Controls.Grid]::SetColumn($bp, 5); [void]$g.Children.Add($bp)
    $b.Child = $g
    $TskUI.Rows[$T.Key] = @{ Row = $b; Dot = $dot; State = $st; L1 = $l1; L2 = $l2; Next = $nx; B1 = $b1; B2 = $b2; B3 = $b3; Level = $lv }
    Set-TskRowLook $T.Key
    $b
}
function Set-TskRowLook([string]$Key) {
    $r = $TskUI.Rows[$Key]; if (-not $r) { return }
    $T = $r.Row.DataContext; $run = $T.State -eq 4; $busy = [bool]$TskUI.Busy
    $r.State.Text = $(if ($run) { 'En cours' } elseif (-not $T.Enabled) { 'Désactivée' } else { 'Prête' })
    $r.Dot.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $(if ($run) { 'OkFgBrush' } elseif (-not $T.Enabled) { 'ErrFgBrush' } else { 'MutedBrush' }))
    $r.L1.Text = Format-TskDate $T.Last; $r.L2.Text = Get-TskResultText $T.Res $T.Last
    $r.L2.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($T.Last -and $T.Res -notin 0, 267009, 267011, 267014) { 'ErrFgBrush' } else { 'MutedBrush' }))
    $r.L2.Visibility = $(if ($r.L2.Text) { 'Visible' } else { 'Collapsed' })
    $r.Next.Text = $(if (-not $T.Enabled) { '-' } elseif ($T.Next) { Format-TskDate $T.Next } else { 'sur événement' })
    $r.B1.DataContext = $(if ($run) { 'stop' } else { 'run' }); $r.B1.Content = $(if ($run) { 'Arrêter' } else { 'Lancer' })
    $r.B1.IsEnabled = -not $busy -and ($run -or $T.Enabled)
    $r.B1.ToolTip = $(if (-not $run -and -not $T.Enabled) { 'Tâche désactivée : l''activer d''abord' } else { $null })
    $r.B2.DataContext = $(if ($T.Enabled) { 'disable' } else { 'enable' }); $r.B2.Content = $(if ($T.Enabled) { 'Désactiver' } else { 'Activer' })
    $r.B2.IsEnabled = -not $busy
    if ($r.B3) { $r.B3.IsEnabled = -not $busy -and -not $run; $r.B3.ToolTip = $(if ($run) { 'Tâche en cours : l''arrêter d''abord' } else { 'Supprimer la tâche (copie gardée, restaurable)' }) }
}
# tâche visible avec la vue (éditeurs, Microsoft, toutes ; actives seulement) et la recherche en cours
function Test-TskVisible($T, [string]$Q) {
    -not (($TskUI.Scope -eq 'Other' -and $T.Ms) -or ($TskUI.Scope -eq 'Ms' -and -not $T.Ms) -or ($TskUI.RunOnly -and -not $T.Enabled)) -and
        (-not $Q -or (Test-TextHas "$($T.Name)" $Q) -or (Test-TextHas "$($T.Folder)" $Q) -or (Test-TextHas "$($T.Author)" $Q) -or (Test-TextHas "$($T.Act)" $Q))
}
function Update-TskFilter {
    $d = @($TskUI.Data | Where-Object { $_ -and $_.Key }); $q = "$($Ui.TskFind.Text)".Trim() -replace '[\[\]\*\?]', ''
    $n = 0
    foreach ($t in $d) {
        $r = $TskUI.Rows[$t.Key]; if (-not $r) { continue }
        $v = Test-TskVisible $t $q
        $r.Row.Visibility = $(if ($v) { 'Visible' } else { 'Collapsed' }); if ($v) { $n++ }
    }
    $ms = @($d | Where-Object { $_.Ms }).Count
    $Ui.TskFOther.Content = 'Autres éditeurs ({0})' -f ($d.Count - $ms); $Ui.TskFMs.Content = 'Microsoft ({0})' -f $ms; $Ui.TskFAll.Content = 'Toutes ({0})' -f $d.Count
    foreach ($p in @(@($Ui.TskFOther, 'Other'), @($Ui.TskFMs, 'Ms'), @($Ui.TskFAll, 'All'))) { $p[0].Tag = $(if ($p[1] -eq $TskUI.Scope) { 'on' } else { '' }) }
    $Ui.TskFRun.Tag = $(if ($TskUI.RunOnly) { 'on' } else { '' })
    $Ui.TskEmpty.Text = $(if ($n) { '' } elseif ($q) { 'Aucune tâche pour cette recherche.' } else { 'Aucune tâche dans cette vue.' })
    $Ui.TskEmpty.Visibility = $(if ($n -or $TskUI.Pending) { 'Collapsed' } else { 'Visible' })
    if (-not $TskUI.Busy -and -not $TskUI.Reading -and -not $TskUI.Pending) {
        $off = @($d | Where-Object { -not $_.Enabled }).Count
        $Ui.TskStatus.Text = '{0} {1} sur {2}  ·  {3} {4}  ·  lu {5}  ·  détail (auteur, programme lancé) au survol' -f $n, (Get-Plural $n 'tâche affichée' 'tâches affichées'), $d.Count, $off, (Get-Plural $off 'désactivée' 'désactivées'), (Format-Age $TskUI.Stamp)
    }
}
function Invoke-TskAction([string]$Key, [string]$Op) {
    $r = $TskUI.Rows[$Key]; if (-not $r -or $TskUI.Busy -or $TskUI.Reading) { return }
    $T = $r.Row.DataContext
    $warn = $(if ($T.Ms) { "`n`nTâche Microsoft : une fonction de Windows (mise à jour, maintenance, diagnostic) peut ne plus s'exécuter." } else { '' })
    # tâche « Importante » (mise à jour, sécurité, entretien de Windows) : avertissement de la pastille repris, bouton rouge,
    # Annuler par défaut (avant : même confirmation que toute tâche Microsoft)
    if ($Op -eq 'disable' -and $r.Level.L -eq 'Importante') {
        $msg = ("Désactiver la tâche « {0} » ({1}) ?`n`n{2} Elle ne se lance plus, ni à l'heure prévue ni sur événement : des fonctions de Windows peuvent cesser de fonctionner. Réactivable ici." -f $T.Name, $T.Folder, $r.Level.T)
        if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Désactiver quand même'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
    }
    elseif ($Op -eq 'disable' -and -not (Confirm-Action ((("Désactiver la tâche « {0} » ({1}) ?`n`nElle ne se lance plus, ni à l'heure prévue ni sur événement. Réactivable ici." -f $T.Name, $T.Folder)) + $warn))) { return }
    if ($Op -eq 'stop' -and -not (Confirm-Action ('Arrêter la tâche « {0} » en cours ?' -f $T.Name))) { return }
    $bak = $null
    if ($Op -eq 'delete') {
        if ($T.Ms) { return }
        $why = $(if ($r.Level.L -eq 'À garder') { "`n`n" + $r.Level.T } else { '' })
        $msg = "Supprimer la tâche « {0} » ({1}) ?{2}`n`nLe logiciel qui l'a créée peut la recréer à sa prochaine installation ou mise à jour. Une copie est gardée : restaurable ici avec le bouton « Tâches supprimées »." -f $T.Name, $T.Folder, $why
        if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Supprimer'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
        $bak = Join-Path (Get-LogPath 'TachesSuppr') ('{0:yyyyMMdd-HHmmss-fff}_{1}.xml' -f (Get-Date), ($T.Name -replace '[\\/:*?"<>|]', '_'))
    }
    Start-TskAct @{ Key = $Key; Op = $Op; Folder = $T.Folder; Name = $T.Name; Bak = $bak }
}
# action lancée en tâche de fond (boutons bloqués jusqu'au résultat)
# état, résultat et dates d'une ligne (action terminée, suivi d'une tâche en cours)
function Set-TskRowState($Row, $R) {
    $o = $Row.Row.DataContext; $o.State = $R.State; $o.Enabled = $R.Enabled; $o.Res = $R.Res
    $o.Last = $(if ($R.Last) { ([DateTime]$R.Last).ToString('o') } else { $null }); $o.Next = $(if ($R.Next) { ([DateTime]$R.Next).ToString('o') } else { $null })
}
# suivi d'une tâche lancée : état relu en tâche de fond toutes les 5 s, 10 min au plus, jusqu'à ce qu'elle ne tourne plus
$TskPollScript = @'
$q = $Sync.TskPoll
try {
    $svc = New-Object -ComObject Schedule.Service; $svc.Connect()
    $t = $svc.GetFolder($q.Folder).GetTask($q.Name)
    $q.State = [int]$t.State; $q.Enabled = [bool]$t.Enabled; $q.Res = [int]$t.LastTaskResult
    $l = [DateTime]$t.LastRunTime; $n = [DateTime]$t.NextRunTime
    $q.Last = $(if ($l.Year -ge 2000) { $l } else { $null }); $q.Next = $(if ($n.Year -ge 2000) { $n } else { $null })
} catch { $q.Err = $true }
$q.Done = $true
'@
function Watch-TskRun([string]$Key, [string]$Folder, [string]$Name) {
    $TskUI.Poll = @{ Key = $Key; Folder = $Folder; Name = $Name; Until = [DateTime]::Now.AddMinutes(10); Job = $null }
    if (-not $TskUI.PollTimer) {
        $TskUI.PollTimer = [Windows.Threading.DispatcherTimer]::new(); $TskUI.PollTimer.Interval = [TimeSpan]::FromSeconds(5)
        $TskUI.PollTimer.Add_Tick({ try { Update-TskRunPoll } catch { $TskUI.PollTimer.Stop(); Write-Ignored 'Suivi de la tâche lancée' $_ } })
    }
    $TskUI.PollTimer.Start()
}
function Update-TskRunPoll {
    $p = $TskUI.Poll; if (-not $p) { $TskUI.PollTimer.Stop(); return }
    if ($p.Job) {
        if (-not $p.Job.Handle.IsCompleted) { return }
        try { [void]$p.Job.PS.EndInvoke($p.Job.Handle) } catch { Write-Ignored 'Suivi de la tâche lancée' $_ }
        try { $p.Job.PS.Dispose() } catch { $null = $_ }
        $p.Job = $null; $q = $Sync.TskPoll
        $row = $TskUI.Rows[$p.Key]
        if ($q -and -not $q.Err -and $row -and -not $TskUI.Busy -and -not $TskUI.Reading) { Set-TskRowState $row $q; Set-TskRowLook $p.Key; Update-TskFilter }
        if (-not $q -or $q.Err -or $q.State -ne 4 -or -not $row -or [DateTime]::Now -gt $p.Until) { $TskUI.Poll = $null; $TskUI.PollTimer.Stop() }
        return
    }
    if ($TskUI.Busy -or $TskUI.Reading) { return }
    $Sync.TskPoll = [hashtable]::Synchronized(@{ Folder = $p.Folder; Name = $p.Name; Done = $false })
    $p.Job = New-PsJob $TskPollScript
}
function Start-TskAct($Req) {
    $TskUI.Busy = @{ Key = $Req.Key; Op = $Req.Op; Name = $Req.Name; Bak = $Req.Bak; T0 = [DateTime]::Now }
    $Sync.TskActReq = $Req; $Sync.TskActRes = $null
    foreach ($k in @($TskUI.Rows.Keys)) { $TskUI.Rows[$k].B1.IsEnabled = $false; $TskUI.Rows[$k].B2.IsEnabled = $false; if ($TskUI.Rows[$k].B3) { $TskUI.Rows[$k].B3.IsEnabled = $false } }
    $Ui.TskRefresh.IsEnabled = $false; $Ui.TskRestore.IsEnabled = $false; $Ui.TskProg.Visibility = 'Visible'
    $Ui.TskStatus.Text = '{0} de « {1} »...' -f $(switch ($Req.Op) { 'run' { 'Lancement' } 'stop' { 'Arrêt' } 'disable' { 'Désactivation' } 'delete' { 'Suppression' } 'restore' { 'Restauration' } default { 'Activation' } }), $Req.Name
    Start-BgJob 'TskAct' $TskActScript
}
$BgJobDone['TskAct'] = {
    $b = $TskUI.Busy; $TskUI.Busy = $null
    $Ui.TskProg.Visibility = 'Collapsed'; $Ui.TskRefresh.IsEnabled = $true; $Ui.TskRestore.IsEnabled = $true
    $r = $Sync.TskActRes
    # tâche de fond terminée sans résultat (runspace en erreur) : échec affiché (avant : état « en cours » effacé sans message)
    if ($b -and -not $r) { $r = @{ Ok = $false; Msg = 'action interrompue sans résultat (tâche de fond en erreur)' } }
    if ($b -and $r) {
        $row = $TskUI.Rows[$b.Key]
        $v = $(switch ($b.Op) { 'run' { 'lancée' } 'stop' { 'arrêtée' } 'disable' { 'désactivée' } 'delete' { 'supprimée' } 'restore' { 'restaurée' } default { 'activée' } })
        if ($r.Ok -and $b.Op -eq 'delete') {
            # ligne retirée de la liste et du cache ; copie indiquée au Journal
            if ($row) { [void]$Ui.TskList.Children.Remove($row.Row); $TskUI.Rows.Remove($b.Key) }
            $TskUI.Data = @($TskUI.Data | Where-Object { $_ -and "$($_.Key)" -ne $b.Key })
            try { Save-ListCache 'taches' $TskUI.Data $TskUI.Stamp } catch { Write-Ignored 'Liste des tâches (cache)' $_ }
            Write-UiLog ('Tâche planifiée « {0} » supprimée (copie : {1}).' -f $b.Name, $b.Bak) 'OK'; Add-SessionEvent 'Réglages' ('Tâche ' + $b.Name) 'supprimée' 'ok'
            Show-Toast ('Tâche « {0} » supprimée' -f $b.Name)
        } elseif ($r.Ok -and $b.Op -eq 'restore') {
            # copie gardée dans « restaurées » (jamais effacée), tâche relue dans la liste
            try { $dn = Join-Path (Split-Path $b.Bak) 'restaurees'; [void][IO.Directory]::CreateDirectory($dn); foreach ($x in $b.Bak, [IO.Path]::ChangeExtension($b.Bak, '.json')) { if ([IO.File]::Exists($x)) { Move-Item -LiteralPath $x -Destination $dn -Force } } } catch { Write-Ignored 'Tâche restaurée (copie)' $_ }
            Write-UiLog ('Tâche planifiée « {0} » restaurée.' -f $b.Name) 'OK'; Add-SessionEvent 'Réglages' ('Tâche ' + $b.Name) 'restaurée' 'ok'
            Show-Toast ('Tâche « {0} » restaurée' -f $b.Name)
            $TskUI.ReadAfter = $true
        } elseif ($r.Ok) {
            if ($row) { Set-TskRowState $row $r }
            Write-UiLog ('Tâche planifiée « {0} » {1}.' -f $b.Name, $v) 'OK'; Add-SessionEvent 'Réglages' ('Tâche ' + $b.Name) $v 'ok'
            # tâche encore en cours (lancée, ou arrêt pas encore effectif) : état relu jusqu'à sa fin (avant : « En cours » figé)
            if ($r.State -eq 4 -and $b.Op -in 'run', 'stop') { Watch-TskRun $b.Key $Sync.TskActReq.Folder $Sync.TskActReq.Name }
        } else {
            Write-UiLog ('Tâche planifiée « {0} » non {1} : {2}' -f $b.Name, $v, $r.Msg) 'ERROR'
            Show-Info ("Tâche « {0} » non {1}.`n`n{2}" -f $b.Name, $v, $r.Msg) 'Error'
        }
    }
    foreach ($k in @($TskUI.Rows.Keys)) { Set-TskRowLook $k }
    Update-TskFilter
    Update-TskRestoreButton
    if ($TskUI.ReadAfter) { $TskUI.ReadAfter = $false; Start-TskRead }
}
# copies des tâches supprimées (dossier protégé de l'application, jamais purgé) : .xml + .json (dossier, nom, date)
function Get-TskDeleted {
    $d = Get-LogPath 'TachesSuppr'; if (-not [IO.Directory]::Exists($d)) { return @() }
    @(foreach ($j in [IO.Directory]::GetFiles($d, '*.json')) {
        $x = [IO.Path]::ChangeExtension($j, '.xml'); if (-not [IO.File]::Exists($x)) { continue }
        try { $m = [IO.File]::ReadAllText($j) | ConvertFrom-Json; @{ Bak = $x; Folder = "$($m.Folder)"; Name = "$($m.Name)"; Date = [DateTime]$m.Date } } catch { Write-Ignored 'Tâches supprimées (copie illisible)' $_ }
    }) | Sort-Object { $_.Date } -Descending
}
function Update-TskRestoreButton {
    $n = @(Get-TskDeleted).Count
    $Ui.TskRestore.Content = 'Tâches supprimées ({0})' -f $n
    $Ui.TskRestore.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
}
# liste des copies : une ligne par tâche, bouton « Restaurer » (tâche du même nom déjà présente : refusé par Windows, message)
function Show-TskDeleted {
    $items = @(Get-TskDeleted); if (-not $items.Count) { Update-TskRestoreButton; return }
    $sp = [Windows.Controls.StackPanel]::new()
    foreach ($it in $items) {
        $g = [Windows.Controls.DockPanel]::new(); $g.Margin = New-Thickness 0 0 0 8
        $bt = New-Button 'Restaurer'; $bt.MinWidth = 0; $bt.Padding = New-Thickness 12 0 12 0; $bt.Height = 28; $bt.Tag = $it
        [Windows.Controls.DockPanel]::SetDock($bt, 'Right'); [void]$g.Children.Add($bt)
        $tx = [Windows.Controls.StackPanel]::new(); $tx.VerticalAlignment = 'Center'
        $t1 = New-Text $it.Name; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'
        $t2 = New-Text ('{0}  ·  supprimée le {1:dd/MM/yyyy HH:mm}' -f $it.Folder, $it.Date) 'Muted'; $t2.FontSize = 11; $t2.TextTrimming = 'CharacterEllipsis'
        [void]$tx.Children.Add($t1); [void]$tx.Children.Add($t2); [void]$g.Children.Add($tx)
        $bt.Add_Click({ param($s, $e)
            $x = $s.Tag; $w = [Windows.Window]::GetWindow($s); if ($w) { $w.Close() }
            if ($TskUI.Busy -or $TskUI.Reading) { Show-Info 'Une lecture ou une action sur les tâches est en cours : réessayer dans un instant.' 'Info'; return }
            Start-TskAct @{ Key = ''; Op = 'restore'; Folder = $x.Folder; Name = $x.Name; Bak = $x.Bak } })
        [void]$sp.Children.Add($g)
    }
    [void](Show-Dialog ("Tâches planifiées supprimées depuis l'application ({0}). Restaurer remet la tâche telle qu'elle était, sous son nom et dans son dossier d'origine." -f $items.Count) 'Info' @(@{ T = 'Fermer'; V = $false; D = $true; C = $true }) $null $null 620 $sp)
    if ($sp.Parent) { $sp.Parent.Content = $null }
}
$Ui.TskRestore.Add_Click({ Show-TskDeleted })
Update-TskRestoreButton
foreach ($p in @(@($Ui.TskFOther, 'Other'), @($Ui.TskFMs, 'Ms'), @($Ui.TskFAll, 'All'))) {
    $p[0].DataContext = $p[1]; $p[0].Add_Click({ param($s, $e) $TskUI.Scope = "$($s.DataContext)"; Update-TskFilter; $Ui.TskScroll.ScrollToTop() })
}
$Ui.TskFRun.Add_Click({ $TskUI.RunOnly = -not $TskUI.RunOnly; Update-TskFilter; $Ui.TskScroll.ScrollToTop() })
$Ui.TskRefresh.Add_Click({ Start-TskRead })
$TskUI.FindTimer = [Windows.Threading.DispatcherTimer]::new(); $TskUI.FindTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$TskUI.FindTimer.Add_Tick({ $TskUI.FindTimer.Stop(); Update-TskFilter })
$Ui.TskFind.Add_TextChanged({ $Ui.TskFindHint.Visibility = $(if ($Ui.TskFind.Text) { 'Collapsed' } else { 'Visible' }); $TskUI.FindTimer.Stop(); $TskUI.FindTimer.Start() })
$Ui.TskFind.Add_GotKeyboardFocus({ $Ui.TskFindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush') })
$Ui.TskFind.Add_LostKeyboardFocus({ $Ui.TskFindBox.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') })
$Ui.TskFindBox.Add_MouseLeftButtonDown({ [void]$Ui.TskFind.Focus() })
$Ui.TskScroll.Add_ScrollChanged({ param($s, $e) if ($e.ViewportWidthChange -or $e.ExtentHeightChange) { Set-ListHeadMargin $Ui.TskScroll $Ui.TskHead } })

# en-tête des tâches : colonnes triables (tri par défaut : logiciels d'abord, puis nom)
function Set-TskOrder {
    Set-ListOrder $TskUI $Ui.TskList 'Key' {
        param($o)
        switch ($TskUI.SortKey) {
            'Level' { $LevelRank[$TskUI.Rows[$o.Key].Level.L] }
            'State' { $(if ($o.State -eq 4) { 0 } elseif ($o.Enabled) { 1 } else { 2 }) }
            'Last' { $(if ($o.Last) { [DateTime]$o.Last } else { [DateTime]::MinValue }) }
            'Next' { $(if ($o.Next) { [DateTime]$o.Next } else { [DateTime]::MaxValue }) }
            'Name' { "$($o.Name)" }
            default { '{0}|{1}' -f [int][bool]$o.Ms, $o.Name }
        }
    }
}
$TskUI.SortKey = 'Default'; $TskUI.SortDesc = $false
Set-ListHeader $Ui.TskHead @(@{ T = 'TÂCHE'; W = -2; K = 'Name' }, @{ T = 'IMPORTANCE'; W = 110; K = 'Level' }, @{ T = 'ÉTAT'; W = 100; K = 'State' }, @{ T = 'DERNIÈRE EXÉCUTION'; W = 130; K = 'Last' }, @{ T = 'PROCHAINE'; W = 0; K = 'Next' }, @{ T = ''; W = 240 }) $TskUI { Set-TskOrder }
