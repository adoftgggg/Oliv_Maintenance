# File d'attente (96) et activités du pied de page (95) : état créé dès maintenant, le pied de page et les réglages le lisent
# pendant la construction de l'interface, avant le chargement de ces deux fichiers. RunCur : action lancée par la file
# (Sig : signature, une même demande est refusée tant qu'elle tourne ; Job : opération de fond ; Upd : mises à jour de logiciels)
$RunQueue = [Collections.Generic.List[object]]::new()
$RunCur = @{ Sig = $null; Upd = $false; Job = ''; Label = '' }
$Activities = [ordered]@{}
# lignes de la tâche en cours (suivi d'une réparation, 72-reparation)
$RunTail = [Collections.Generic.List[string]]::new()
# nom complet de Windows, en français quelle que soit la source (registre en anglais, WMI) : « Windows 11 Professionnel »
function Format-OsName([string]$Name) {
    ($Name -replace '^\s*Microsoft\s+', '' -replace '\bPro for Workstations\b', 'Professionnel pour les stations de travail' -replace '\bPro Education\b', 'Professionnel Éducation' `
        -replace '\b(Professional|Pro)\b', 'Professionnel' -replace '\bHome\b', 'Famille' -replace '\bEnterprise\b', 'Entreprise' -replace '\bEducation\b', 'Éducation' -replace '\s{2,}', ' ').Trim()
}
# opération de fond lancée par la file et encore en cours : sa clé, sinon vide
function Get-RunJob { $(if ($RunCur.Job -and $BgJobs -and $BgJobs.ContainsKey("$($RunCur.Job)")) { "$($RunCur.Job)" } else { '' }) }
# opération de fond en cours ou en file d'attente
function Test-JobPending([string]$Key) { [bool](($BgJobs -and $BgJobs.ContainsKey($Key)) -or @($RunQueue | Where-Object { $_.Kind -eq 'Job' -and $_.Key -eq $Key }).Count) }

# Barre de progression en mode indéterminé : le modèle Windows l'anime par un état visuel répété sans fin, qui continuait
# une fois la barre masquée (liste des services lue, analyse terminée...) : fil d'interface occupé en permanence, environ
# 80 à 120 ms de processeur par seconde, fenêtre réduite comprise (mesuré dans la Sandbox, revue 1.20.16). Barre masquée :
# état « déterminé » forcé (animation arrêtée), IsIndeterminate inchangé ; état « indéterminé » rétabli quand elle réapparaît.
function Update-IdleBar($Bar) {
    if (-not $Bar.IsIndeterminate) { return }
    try { [void][Windows.VisualStateManager]::GoToState($Bar, $(if ($Bar.IsVisible) { 'Indeterminate' } else { 'Determinate' }), $false) } catch { $null = $_ }
}
$IdleBarProp = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.ProgressBar]::IsIndeterminateProperty, [Windows.Controls.ProgressBar])
# abonnement au changement de IsIndeterminate : un seul délégué partagé, posé au chargement de la barre et retiré à son
# déchargement (AddValueChanged garde une référence forte : avant, chaque barre retirée de l'écran restait en mémoire avec
# sa carte, barres des cartes Windows Update / constructeur / activités recréées à chaque changement d'état)
$IdleBarHandler = [EventHandler] { param($s, $e) Update-IdleBar $s }
function Register-IdleBar($Bar) {
    if (-not $Bar) { return }
    $Bar.Add_IsVisibleChanged({ param($s, $e) Update-IdleBar $s })
    $Bar.Add_Loaded({ param($s, $e) $IdleBarProp.RemoveValueChanged($s, $IdleBarHandler); $IdleBarProp.AddValueChanged($s, $IdleBarHandler) })
    $Bar.Add_Unloaded({ param($s, $e) $IdleBarProp.RemoveValueChanged($s, $IdleBarHandler) })
    if ($Bar.IsLoaded) { $IdleBarProp.AddValueChanged($Bar, $IdleBarHandler) }
}
foreach ($n in 'SvcProg', 'TskProg', 'ProgressBar') { Register-IdleBar $Ui[$n] }
# pourcentage affiché seulement quand il est mesuré et non nul (« 42 %  ·  ») : pas de « 0 % » figé en début d'étape
function Format-Pct([int]$Pct) { if ($Pct -gt 0) { "$Pct %  ·  " } else { '' } }
# temps écoulé « mm:ss », « h:mm:ss » au-delà d'une heure ({0:mm\:ss} seul repartirait de zéro chaque heure)
# Accord singulier / pluriel (0 et 1 au singulier), utilisé partout ; bibliothèque aussi ajoutée aux scripts des tâches de
# fond de Windows Update ($WuLib, 51-windows-update.ps1). Avant : définie dans le fichier de Windows Update
$PluralLib = @'
function Get-Plural([double]$N, [string]$One, [string]$Many) { if ([math]::Abs($N) -lt 2) { $One } else { $Many } }
# accord sur une valeur déjà formatée (« 1,5 Go », « 220,4 Go ») : nombre lu en tête de texte
function Get-PluralOf([string]$Text, [string]$One, [string]$Many) {
    $v = 2; if ($Text -match '^\s*([\d\s\u00A0\u202F]+(?:[.,]\d+)?)') {
        try { $v = [double]::Parse(($Matches[1] -replace '[\s\u00A0\u202F]', '' -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) } catch {}
    }
    Get-Plural $v $One $Many
}
'@
. ([scriptblock]::Create($PluralLib))
function Format-Elapsed($T) { $s = [TimeSpan]$T; if ($s.TotalHours -ge 1) { '{0}:{1:mm\:ss}' -f [int][math]::Floor($s.TotalHours), $s } else { '{0:mm\:ss}' -f $s } }
# Journal de session (rapport d'intervention, 89-rapport.ps1) : actions réalisées depuis l'ouverture ; Level : ok | warn | error | info
$Session = @{ Start = [DateTime]::Now; Events = [Collections.ArrayList]::new() }
function Add-SessionEvent([string]$Cat, [string]$Title, [string]$Result, [string]$Level = 'ok', [string]$Detail = '') {
    $e = @{ Time = [DateTime]::Now; Cat = $Cat; Title = $Title; Result = $Result; Level = $Level; Detail = $Detail }
    [void]$Session.Events.Add($e); Save-HistoryEvent $e
}
# Historique du poste : chaque action de l'application (réglage, tâche, mise à jour, installation...) ajoutée à
# _etat\historique.jsonl (une ligne JSON), conservé d'une session et d'une version à l'autre ; Journal > Historique du poste
function Save-HistoryEvent($E) {
    try {
        $f = Join-Path (Get-LogPath 'Etat') 'historique.jsonl'
        $o = @{ Date = ([DateTime]$E.Time).ToString('o'); Cat = "$($E.Cat)"; Title = "$($E.Title)"; Result = "$($E.Result)"; Level = "$($E.Level)"; User = "$env:USERNAME" }
        # ajout partagé (lecture de l'historique en cours : avant, conflit de partage et ligne perdue), 3 essais
        [_OlivM.SharedFile]::AppendText($f, (ConvertTo-Json -Compress -InputObject $o) + [Environment]::NewLine)
    } catch { Write-Ignored 'Historique du poste' $_ }
}
# doublons retirés seulement entre les deux fichiers (même minute, même titre : une mise à jour de logiciel figure parfois
# aussi dans l'historique des actions). Avant : aussi entre deux actions distinctes du même fichier (réglage activé puis
# désactivé dans la minute, deux nettoyages...), seule la plus récente restait. Src : A = actions, L = logiciels.
# Bibliothèque de la lecture en arrière-plan ($HistReadScript), chargée aussi ici (tests)
$HistLib = @'
# ligne d'un des deux fichiers en ligne affichée ; $null si sa date est illisible. $Soft : logiciels-historique.jsonl
function ConvertTo-HistoryRow($R, [bool]$Soft) {
    try { $d = [DateTime]$R.Date } catch { return $null }
    if (-not $Soft) { return [pscustomobject]@{ D = $d; Cat = "$($R.Cat)"; Title = "$($R.Title)"; Result = "$($R.Result)"; Src = 'A' } }
    $res = $(if ($R.Ok) { $(if ($R.From -and $R.To) { "$($R.From) > $($R.To)" } elseif ($R.To) { "installé ($($R.To))" } else { 'réussi' }) } else { 'échec (code {0})' -f $R.Code })
    [pscustomobject]@{ D = $d; Cat = 'Logiciels'; Title = "$($R.Name)"; Result = $res; Src = 'L' }
}
function Select-HistoryUnique($Rows) {
    $seen = @{}
    @($Rows | Sort-Object D -Descending | Where-Object {
        $k = '{0:yyyyMMddHHmm}|{1}' -f $_.D, $_.Title; $o = $seen[$k]
        if ($o -and $o -ne "$($_.Src)") { $false } else { if (-not $o) { $seen[$k] = "$($_.Src)" }; $true }
    })
}
'@
. ([scriptblock]::Create($HistLib))
function Format-HistoryLine($Rows) {
    $lines = [Collections.Generic.List[string]]::new(); $day = ''
    # jours et mois en français quelle que soit la langue de Windows (avant : « Monday 01 December » sur un Windows anglais)
    $fr = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
    foreach ($r in @($Rows | Select-Object -First 1000)) {
        $k = $r.D.ToString('dddd dd MMMM yyyy', $fr)
        if ($k -ne $day) { if ($day) { $lines.Add('') }; $lines.Add($k.Substring(0, 1).ToUpper() + $k.Substring(1)); $day = $k }
        $lines.Add(('  {0:HH:mm}   {1}  ·  {2}  ·  {3}' -f $r.D, $r.Cat, $r.Title, $r.Result))
    }
    if (-not $lines.Count) { $lines.Add('Aucune action ne correspond au filtre.') }
    @($lines)
}
# Historique unique : actions de l'application (historique.jsonl) + mises à jour et installations de logiciels
# (logiciels-historique.jsonl, écrit par la tâche de fond), filtrables par catégorie et par texte. Lecture, fusion et tri
# en arrière-plan (avant : sur le fil de l'interface, fenêtre figée plusieurs secondes sur un long historique), par paquets
# de 500 lignes (un ConvertFrom-Json par ligne était trop lent)
$HistReadScript = @'
$q = $Sync.HistReq; $out = [Collections.Generic.List[object]]::new()
foreach ($f in @($q.Files)) {
    if (-not [IO.File]::Exists($f)) { continue }
    $soft = $f -like '*logiciels-historique.jsonl'
    $ls = @([_OlivM.SharedFile]::ReadLines($f) | Where-Object { $_.Trim() })
    for ($i = 0; $i -lt $ls.Count; $i += 500) {
        $part = @($ls[$i..([math]::Min($i + 499, $ls.Count - 1))])
        $all = $null; try { $all = ConvertFrom-Json -InputObject ('[' + ($part -join ',') + ']') -ErrorAction Stop } catch { $all = $null }
        if ($null -eq $all) { $all = @(foreach ($l in $part) { try { ConvertFrom-Json -InputObject $l -ErrorAction Stop } catch { Write-Ignored 'Historique : ligne illisible ignorée' $_ } }) }
        foreach ($r in $all) {
            if (-not $r) { continue }
            $row = ConvertTo-HistoryRow $r $soft
            if ($row) { $out.Add($row) }
        }
    }
}
$Sync.HistRows = @(Select-HistoryUnique $out)
'@
# fenêtre modale demandée depuis le minuteur (suite d'une tâche de fond, fin d'installation) : ouverte après la fin du
# passage du minuteur. Avant : boucle modale ouverte dans le passage, les passages suivants s'y imbriquaient (2e boîte
# empilée, file d'attente relancée pendant la question). $Arg : table des valeurs utiles (lues à l'ouverture)
function Invoke-OutOfTick([scriptblock]$Action, [hashtable]$Arg = @{}) {
    $Arg.Act = $Action
    [void]$Window.Dispatcher.BeginInvoke([Action[object]]{ param($x) $Sync.UiStep = 'opération après le minuteur'; try { & $x.Act $x } catch { Write-Ignored 'Fenêtre ouverte après le minuteur' $_ } finally { $Sync.UiLast = 'opération après le minuteur'; $Sync.UiStep = '' } }, [Windows.Threading.DispatcherPriority]::Background, $Arg)
}
function Start-HistoryRead {
    if ($BgJobs.ContainsKey('Hist')) { return }
    $Sync.HistRows = $null
    $Sync.HistReq = @{ Files = @(foreach ($n in 'historique.jsonl', 'logiciels-historique.jsonl') { Join-Path (Get-LogPath 'Etat') $n }) }
    $Ui.HistoryBtn.IsEnabled = $false; $Ui.HistoryBtn.Tag = $Ui.HistoryBtn.Content; $Ui.HistoryBtn.Content = 'Lecture...'
    $BgJobDone['Hist'] = {
        $Ui.HistoryBtn.IsEnabled = $true; if ($Ui.HistoryBtn.Tag) { $Ui.HistoryBtn.Content = $Ui.HistoryBtn.Tag }
        if ($null -eq $Sync.HistRows) { Write-UiLog 'Historique du poste : lecture impossible.' 'ERROR'; Show-Info 'Lecture de l''historique du poste impossible.' 'Error'; return }
        Invoke-OutOfTick { param($a) try { Show-History $a.Rows } catch { Write-UiLog "Historique du poste : $($_.Exception.Message)" 'ERROR' } } @{ Rows = @($Sync.HistRows) }
    }
    Start-BgJob 'Hist' ($HistLib + "`n" + $HistReadScript)
}
# $Rows : lignes lues en arrière-plan (Start-HistoryRead)
function Show-History($Rows) {
    $rows = @($Rows)
    if (-not $rows.Count) { Show-Info "Historique du poste`n`nAucune action enregistrée pour l'instant."; return }
    $st = @{ Rows = $rows; Cat = ''; Q = ''; Box = $null; Count = $null }
    $bar = [Windows.Controls.DockPanel]::new(); $bar.LastChildFill = $true
    $cb = [Windows.Controls.ComboBox]::new(); $cb.Width = 200; $cb.Height = 32; $cb.Margin = New-Thickness 0 0 10 0; $cb.VerticalContentAlignment = 'Center'
    [void]$cb.Items.Add('Toutes les catégories'); foreach ($c in @($rows | ForEach-Object { $_.Cat } | Where-Object { $_ } | Sort-Object -Unique)) { [void]$cb.Items.Add($c) }
    $cb.SelectedIndex = 0; [Windows.Controls.DockPanel]::SetDock($cb, 'Left'); [void]$bar.Children.Add($cb)
    $cnt = New-Text ''; $cnt.VerticalAlignment = 'Center'; $cnt.Margin = New-Thickness 10 0 0 0; $cnt.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush')
    [Windows.Controls.DockPanel]::SetDock($cnt, 'Right'); [void]$bar.Children.Add($cnt); $st.Count = $cnt
    $q = [Windows.Controls.TextBox]::new(); $q.Height = 32; $q.VerticalContentAlignment = 'Center'; $q.ToolTip = 'Rechercher (titre, résultat, catégorie)'; [void]$bar.Children.Add($q)
    $refresh = {
        $f = @($st.Rows | Where-Object { (-not $st.Cat -or $_.Cat -eq $st.Cat) -and (-not $st.Q -or ('{0} {1} {2}' -f $_.Cat, $_.Title, $_.Result).IndexOf($st.Q, [StringComparison]::OrdinalIgnoreCase) -ge 0) })
        $st.Count.Text = '{0} / {1}' -f $f.Count, $st.Rows.Count
        if ($st.Box) { $st.Box.Text = (Format-HistoryLine $f) -join "`r`n"; $st.Box.ScrollToHome() }
    }.GetNewClosure()
    $cb.Tag = $refresh; $q.Tag = $refresh
    $cb.Add_SelectionChanged({ param($s) $st.Cat = $(if ($s.SelectedIndex -gt 0) { "$($s.SelectedItem)" } else { '' }); & $s.Tag }.GetNewClosure())
    $q.Add_TextChanged({ param($s) $st.Q = $s.Text.Trim(); & $s.Tag }.GetNewClosure())
    $ready = {
        param($dlg)
        $ex = $dlg.FindName('Extra'); [Windows.Controls.DockPanel]::SetDock($ex, 'Top'); $ex.Margin = New-Thickness 0 12 0 0
        $st.Box = @($dlg.FindName('List').Children)[0]; $dlg.Tag = $q; & $refresh
    }.GetNewClosure()
    [void](Show-Dialog ('Historique du poste  ·  {0} {1}' -f $rows.Count, (Get-Plural $rows.Count 'action' 'actions')) 'Info' $null @(Format-HistoryLine $rows) 'Actions de l''application, réglages, tâches, mises à jour et installations de logiciels (1 000 dernières lignes affichées par filtre).' 900 $bar $ready)
}
# détail technique sans intérêt pour l'utilisateur (incident non bloquant, relecture, préparation) : fichier journal du jour
# seulement, jamais affiché dans le Journal de l'application ni dans le bandeau
function Write-FileLog([string]$Message, [string]$Level = 'INFO') {
    try { [IO.File]::AppendAllText($TweakLog, ('{0:yyyy-MM-dd} {1:HH:mm:ss} [{2,-5}] {3}{4}' -f (Get-Date), (Get-Date), $Level, $Message, [Environment]::NewLine), [Text.Encoding]::UTF8) } catch { $null = $_ }
}
# 2.0 b36 : erreur déjà affichée dans une fenêtre d'erreur (Show-Info / Show-Dialog 'Error' juste après Write-UiLog 'ERROR') :
# pas de bandeau rouge en plus (Receive-LogQueue) ; avant : même erreur dite 2 fois
$UiErrDialog = [Collections.Generic.HashSet[string]]::new(); $UiErrLast = @{ Msg = $null; T = [DateTime]::MinValue }
function Set-UiErrShown {
    if ($UiErrLast.Msg -and ([DateTime]::UtcNow - $UiErrLast.T).TotalSeconds -lt 2) { [void]$UiErrDialog.Add($UiErrLast.Msg); $UiErrLast.Msg = $null }
}
function Write-UiLog([string]$Message, [string]$Level = 'INFO') {
    if ($Level -eq 'ERROR') { $UiErrLast.Msg = $Message; $UiErrLast.T = [DateTime]::UtcNow }
    $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    $Sync.Queue.Enqueue($line)
    try { [IO.File]::AppendAllText($TweakLog, ('{0:yyyy-MM-dd} {1}{2}' -f (Get-Date), $line, [Environment]::NewLine), [Text.Encoding]::UTF8) }
    catch {
        if (-not $script:TweakLogErr) {
            $script:TweakLogErr = $true
            $Sync.Queue.Enqueue(('{0} [WARN ] Écriture du journal impossible ({1}) : {2}' -f (Get-Date -Format 'HH:mm:ss'), $TweakLog, $_.Exception.Message))
        }
    }
}

# copie dans le presse-papiers (menus contextuels) : presse-papiers occupé par une autre application = avertissement
# Copie dans le presse-papiers : renvoie $true / $false ; $Done = message de confirmation affiché (bandeau bref) quand la copie
# vient d'un menu, sans bouton pour porter le retour visuel. Échec toujours signalé (bandeau rouge + journal).
# -Secret (clé de récupération BitLocker, clé Windows, mot de passe Wi-Fi) : texte exclu de l'historique du presse-papiers
# (Win+V) et de sa synchronisation avec le compte Microsoft (formats CanIncludeInClipboardHistory et
# CanUploadToCloudClipboard à 0, ExcludeClipboardContentFromMonitorProcessing), puis effacé au bout de 60 s s'il est
# toujours dans le presse-papiers. Avant : copié comme un texte ordinaire, gardé sans limite dans l'historique et envoyé
# au compte Microsoft, alors que l'affichage est remasqué au bout de 20 s.
function New-SecretClipData([string]$Text) {
    $d = [Windows.DataObject]::new()
    $d.SetData([Windows.DataFormats]::UnicodeText, $Text)
    foreach ($f in 'CanIncludeInClipboardHistory', 'CanUploadToCloudClipboard') { $d.SetData($f, [IO.MemoryStream]::new([BitConverter]::GetBytes([int]0))) }
    $d.SetData('ExcludeClipboardContentFromMonitorProcessing', [IO.MemoryStream]::new([byte[]]@(0)))
    $d
}
$ClipSecret = @{ Text = $null; Timer = $null }
function Clear-SecretClip {
    if ($ClipSecret.Timer) { $ClipSecret.Timer.Stop() }
    $t = $ClipSecret.Text; $ClipSecret.Text = $null
    if (-not $t) { return }
    # presse-papiers remplacé entre-temps par autre chose : laissé tel quel
    try { if ([Windows.Clipboard]::ContainsText() -and [Windows.Clipboard]::GetText() -ceq $t) { [Windows.Clipboard]::Clear() } } catch { Write-Ignored 'Effacement d''un secret du presse-papiers' $_ }
}
function Set-ClipText([string]$Text, [string]$Done, [switch]$Secret) {
    $ok = $false
    for ($k = 0; $k -lt 5 -and -not $ok; $k++) {
        try {
            if ($Secret) { [Windows.Clipboard]::SetDataObject((New-SecretClipData $Text), $true) } else { [Windows.Clipboard]::SetText($Text) }
            $ok = $true
        } catch { if ($k -eq 4) { Write-UiLog "Copie dans le presse-papiers impossible : $($_.Exception.Message)" 'WARN' } else { Start-Sleep -Milliseconds 60 } }
    }
    if ($ok -and $Secret) {
        $ClipSecret.Text = $Text
        if (-not $ClipSecret.Timer) { $ClipSecret.Timer = [Windows.Threading.DispatcherTimer]::new(); $ClipSecret.Timer.Interval = [TimeSpan]::FromSeconds(60); $ClipSecret.Timer.Add_Tick({ Clear-SecretClip }) }
        $ClipSecret.Timer.Stop(); $ClipSecret.Timer.Start()
    }
    if ($Done -or -not $ok) { Show-Toast $(if ($ok) { "$Done dans le presse-papiers" } else { 'Copie impossible : presse-papiers occupé par un autre programme' }) $ok }
    $ok
}
# attente sans figer la fenêtre : la boucle de messages continue (affichage, minuteurs, clics) pendant $Ms millisecondes.
# L'appelant désactive ce qui ne doit pas être relancé pendant l'attente
function Wait-UiDelay([int]$Ms) {
    $f = [Windows.Threading.DispatcherFrame]::new()
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromMilliseconds($Ms); $t.Tag = $f
    $t.Add_Tick({ param($s, $e) $s.Stop(); $s.Tag.Continue = $false })
    $t.Start(); [Windows.Threading.Dispatcher]::PushFrame($f)
}
# texte saisi dans un champ de filtre contenu dans $Text, sans distinction de casse. « -like "*$q*" » levait une erreur de
# motif dès qu'un [ était tapé (« Erreur interne » dans le Journal, bandeau rouge), et ? ou * y étaient des jokers
function Test-TextHas([string]$Text, [string]$Q) { $Text.IndexOf($Q, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
# page web ouverte par l'Explorateur de la session : le navigateur tourne sous le compte de l'utilisateur, sans les droits
# d'administrateur de l'application (Start-Process sur l'adresse l'ouvrait en administrateur). Adresses https seulement.
function Open-WebPage([string]$Url) {
    if ($Url -notmatch '^https://[^\s"]+$') { throw "adresse refusée : $Url" }
    Start-Process -FilePath (Join-Path $env:windir 'explorer.exe') -ArgumentList ('"{0}"' -f $Url)
}
# libellé de confirmation accordé depuis l'intitulé d'un menu « Copier ... » (genre et nombre du nom copié)
function Get-CopyDone([string]$Head) {
    # « les » essayé avant « le » (sinon « Copier les lignes » donnait « S lignes copiés »)
    $h = $Head -replace '^Copier\s+', '' -replace '^(les|le|la)\s+|^l''\s*', '' -replace '^\d+\s+', ''
    $fem = $h -match '^(erreur|version|ligne|clé|cle|adresse|valeur|commande|taille)'
    $plu = $Head -match '^Copier\s+les\s'
    $mot = $h.Substring(0, 1).ToUpper() + $h.Substring(1)
    '{0} {1}' -f $mot, $('copi' + 'é' + $(if ($fem) { 'e' } else { '' }) + $(if ($plu) { 's' } else { '' }))
}
# bandeau bref (2,5 s) en bas de la fenêtre : confirmation d'une action sans bouton dédié (copie depuis un menu...)
$ToastUI = @{}
# fenêtre de l'application au premier plan, fenêtres secondaires comprises (analyseur d'espace disque, Logiciels, variables
# d'environnement, moniteur de ressources) ; sinon fenêtre principale si visible, $null sinon. Propriétaire des boîtes de
# dialogue et des notifications (avant : moniteur et variables oubliés, boîte ouverte derrière eux ou sur un autre écran)
function Get-ActiveAppWindow {
    foreach ($w in @($TreeUI.Win, $SoftUI.Win, $EnvUI.Win, $MonUI.Win, $DupUI.Win, $LeftUI.Win, $AvUI.Win)) { if ($w -and $w.IsActive) { return $w } }
    if ($Window.IsVisible) { $Window } else { $null }
}
function Show-Toast([string]$Text, [bool]$Ok = $true) {
    if (-not $ToastUI.Pop) {
        $pp = [Windows.Controls.Primitives.Popup]::new(); $pp.AllowsTransparency = $true; $pp.Placement = 'Center'; $pp.StaysOpen = $true; $pp.IsHitTestVisible = $false
        $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.Padding = New-Thickness 14 8 16 8; $bd.Margin = New-Thickness 12 12 12 12; $bd.BorderThickness = New-Thickness 1 1 1 1
        $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
        $fx = [Windows.Media.Effects.DropShadowEffect]::new(); $fx.BlurRadius = 16; $fx.ShadowDepth = 2; $fx.Opacity = 0.3; $fx.Direction = 270; $bd.Effect = $fx
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
        $ToastUI.Glyph = New-Text ''; $ToastUI.Glyph.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ToastUI.Glyph.VerticalAlignment = 'Center'; $ToastUI.Glyph.Margin = New-Thickness 0 0 10 0
        $ToastUI.Text = New-Text ''; $ToastUI.Text.VerticalAlignment = 'Center'; $ToastUI.Text.FontWeight = [Windows.FontWeights]::SemiBold
        [void]$sp.Children.Add($ToastUI.Glyph); [void]$sp.Children.Add($ToastUI.Text); $bd.Child = $sp; $pp.Child = $bd
        $ToastUI.Pop = $pp
        $ToastUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $ToastUI.Timer.Interval = [TimeSpan]::FromMilliseconds(2500)
        $ToastUI.Timer.Add_Tick({ $ToastUI.Timer.Stop(); $ToastUI.Pop.IsOpen = $false })
    }
    $ToastUI.Glyph.Text = [string][char]$(if ($Ok) { 0xE73E } else { 0xE783 })
    foreach ($x in $ToastUI.Glyph, $ToastUI.Text) { $x.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Ok) { 'OkFgBrush' } else { 'ErrFgBrush' })) }
    $ToastUI.Text.Text = $Text
    # fenêtre active de l'application (Logiciels, Espace disque, Variables...) : bandeau affiché dans celle-ci, pas derrière
    $w = Get-ActiveAppWindow; if (-not $w) { $w = $Window }
    $ToastUI.Pop.PlacementTarget = $w.Content
    $ToastUI.Pop.VerticalOffset = [math]::Max([double]0, $w.ActualHeight / 2 - 60)
    $ToastUI.Pop.IsOpen = $false; $ToastUI.Pop.IsOpen = $true
    $ToastUI.Timer.Stop(); $ToastUI.Timer.Start()
}
# Bouton de copie (icône ou texte) : copie, puis le bouton affiche « Copié » / « Copiée » (accord avec ce qui est copié) et une
# coche en vert pendant 3 s, ou l'échec en rouge
function Invoke-CopyButton($Btn, [string]$Text, [string]$Word = 'Copié', [string]$Log, [switch]$Secret) {
    $ok = Set-ClipText $Text -Secret:$Secret
    if ($ok -and $Log) { Write-UiLog $Log 'APP' }
    Show-CopyFeedback $Btn $ok $Word
    $ok
}
# Ligne de clé secrète commune (licence Windows, récupération BitLocker...) : valeur masquée en points (points à la place des caractères, mêmes tirets
# que la clé), icône œil (afficher / masquer) et icône copier (« Copiée »), alignées à droite de la ligne
function Get-MaskedText([string]$S) { ($S -replace '[A-Za-z0-9]', [string][char]0x2022) }
# clé longue en blocs (BitLocker : 8 blocs de 6 chiffres) : coupée en 2 lignes égales à un tiret, jamais au milieu d'un
# bloc (avant : retour à la ligne automatique, un chiffre seul sur la 2e ligne) ; texte copié inchangé
function Format-SecretLine([string]$Text) {
    $p = $Text -split '-'
    if ($p.Count -lt 6) { return $Text }
    $h = [math]::Ceiling($p.Count / 2)
    (($p[0..($h - 1)] -join '-') + "-`n" + ($p[$h..($p.Count - 1)] -join '-'))
}
function Add-SecretKeyRow($Body, [string]$Label, [string]$Key, [string]$Tip, [string]$ShowLog, [string]$CopyLog) {
    $v = Add-KV $Body $Label (Format-SecretLine (Get-MaskedText $Key)); $g = $v.Parent
    $v.VerticalAlignment = 'Center'; $g.Children[0].VerticalAlignment = 'Center'; $v.FontFamily = [Windows.Media.FontFamily]::new('Consolas')
    if ($Tip) { $v.ToolTip = $Tip }
    $col = Add-AutoColumn $g
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'; $sp.Margin = New-Thickness 8 0 0 0
    $eye = New-ToolIconButton 0xE7B3 'Afficher' @{ Box = $v; Key = $Key; Shown = $false; Log = $ShowLog } {
        param($s, $e) $t = $s.Tag; $t.Shown = -not $t.Shown
        $t.Box.Text = Format-SecretLine $(if ($t.Shown) { $t.Key } else { Get-MaskedText $t.Key }); Set-EyeState $s $t.Shown
        if ($t.Shown -and $t.Log) { Write-UiLog $t.Log 'APP' }
    }
    $cp = New-ToolIconButton 0xE8C8 'Copier' @{ Key = $Key; Log = $CopyLog } { param($s, $e) [void](Invoke-CopyButton $s $s.Tag.Key 'Copiée' $s.Tag.Log -Secret) }
    # copie du texte sélectionné (Ctrl+C, menu Copier) faite comme celle du bouton : hors de l'historique Win+V et de la
    # synchronisation du presse-papiers (avant : clé affichée copiée en clair par une simple sélection)
    [Windows.DataObject]::AddCopyingHandler($v, [Windows.DataObjectCopyingEventHandler] {
        param($s, $e)
        $e.CancelCommand(); $t = ("$($s.SelectedText)" -replace "-`r?`n", '-')
        if ($t) { [void](Set-ClipText $t 'Clé copiée' -Secret) }
    })
    [void]$sp.Children.Add($eye); [void]$sp.Children.Add($cp)
    [Windows.Controls.Grid]::SetColumn($sp, $col); [void]$g.Children.Add($sp)
    $v
}
$EyeTimers = @{}
# Bouton œil : afficher / masquer un secret, icône et infobulle qui suivent l'état
function Set-EyeState($Btn, [bool]$Shown) {
    $Btn.Content = [string][char]$(if ($Shown) { 0xED1A } else { 0xE7B3 })
    $Btn.ToolTip = $(if ($Shown) { 'Masquer' } else { 'Afficher' })
    if ($Shown) { $Btn.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'AccentBrush') } else { $Btn.ClearValue([Windows.Controls.Control]::ForegroundProperty) }
    # secret affiché : remasqué tout seul au bout de 20 s (même action qu'un clic sur l'œil, si toujours affiché). Minuteur
    # gardé seulement pendant l'affichage : arrêté, détaché du bouton et retiré de la table au masquage ou à l'échéance
    # (avant : un minuteur par bouton jamais libéré, qui retenait le bouton et sa carte après leur remplacement)
    $k = [Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($Btn)
    $t = $EyeTimers[$k]; if ($t) { $t.Stop(); $t.Tag = $null; $EyeTimers.Remove($k) }
    if ($Shown) {
        $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromSeconds(20); $t.Tag = @{ Btn = $Btn; Key = $k }
        $t.Add_Tick({
                param($x, $e)
                $x.Stop(); $tg = $x.Tag; $x.Tag = $null; if (-not $tg) { return }
                $EyeTimers.Remove($tg.Key); $b = $tg.Btn
                if ($b.ToolTip -eq 'Masquer' -and $b.IsLoaded) { $b.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent, $b)) }
            })
        $EyeTimers[$k] = $t
        $t.Start()
    }
}

$BrushCache = @{}
function New-Brush([string]$Hex) {
    $c = $BrushCache[$Hex]
    if ($c) { return $c }
    $b = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color][Windows.Media.ColorConverter]::ConvertFromString($Hex))
    $b.Freeze()
    $BrushCache[$Hex] = $b.psobject.BaseObject
    $BrushCache[$Hex]
}
# Palettes 2.0 : surfaces étagées (BgBrush fond des pages < SideBrush barre latérale et barre de titre < PanelBrush cartes
# < ElevBrush menus et info-bulles), contours discrets (LineBrush cartes, StrokeBrush commandes), un seul bleu d'action,
# couleurs d'état en texte (OkFg...) et en fond teinté (OkBg...). Contrastes du texte >= 4,5:1 sur les cartes.
$Themes = @{
    Dark  = @{ BgBrush='#16171B'; SideBrush='#1B1C21'; PanelBrush='#202127'; ElevBrush='#292A31'; InputBrush='#18191D'; LineBrush='#2E3038'; StrokeBrush='#3D4049'
               FgBrush='#ECEDF1'; MutedBrush='#A2A6B0'; AccentBrush='#3D7BFA'; AccentHoverBrush='#5A8FFB'; AccentPressBrush='#2F6AE6'; AccentSoftBrush='#2B3D7BFA'; HeadBrush='#8AB4FF'
               BtnBrush='#2A2C33'; BtnHoverBrush='#33363E'; BtnPressBrush='#25272D'; OnAccentBrush='#FFFFFF'; HoverBrush='#26282F'; NavSelBrush='#2A2C34'; ScrollBrush='#4A4D57'; CheckBorderBrush='#80848F'; SelBrush='#3D7BFA'
               OkFgBrush='#4CD787'; WarnFgBrush='#F5B83D'; ErrFgBrush='#FF7B7B'; OkBgBrush='#224CD787'; WarnBgBrush='#22F5B83D'; ErrBgBrush='#22FF7B7B'; PendBgBrush='#2E2717'; ToggleOffBrush='#8A8E98'; DisabledFgBrush='#6F737D'; StagedRowBrush='#2ED97706'; MemChartBrush='#A78BFA'; DiskChartBrush='#2DD4BF' }
    Light = @{ BgBrush='#F4F5F7'; SideBrush='#EBEDF1'; PanelBrush='#FFFFFF'; ElevBrush='#FFFFFF'; InputBrush='#FFFFFF'; LineBrush='#E1E4E9'; StrokeBrush='#CDD1D8'
               FgBrush='#17191E'; MutedBrush='#5B616D'; AccentBrush='#2563EB'; AccentHoverBrush='#1D55D6'; AccentPressBrush='#1A4CC0'; AccentSoftBrush='#1F2563EB'; HeadBrush='#1D4ED8'
               BtnBrush='#FFFFFF'; BtnHoverBrush='#F1F3F6'; BtnPressBrush='#E6E9EE'; OnAccentBrush='#FFFFFF'; HoverBrush='#EEF1F5'; NavSelBrush='#DFE3EA'; ScrollBrush='#B9BEC7'; CheckBorderBrush='#868C97'; SelBrush='#2563EB'
               OkFgBrush='#15803D'; WarnFgBrush='#A35207'; ErrFgBrush='#C62828'; OkBgBrush='#1F15803D'; WarnBgBrush='#1FB45309'; ErrBgBrush='#1AC62828'; PendBgBrush='#FFF4DE'; ToggleOffBrush='#868C97'; DisabledFgBrush='#A0A5AE'; StagedRowBrush='#2ED97706'; MemChartBrush='#7C3AED'; DiskChartBrush='#0F766E' }
}
function Set-Theme([string]$Name) {
    foreach ($k in $Themes[$Name].Keys) { $Window.Resources[$k] = New-Brush $Themes[$Name][$k] }
    $Sync.Theme = $Name
}
$ThemeFile  = Join-Path (Get-LogPath 'Etat') 'theme.txt'
$StartFile  = Join-Path (Get-LogPath 'Etat') 'onglet.txt'
$SnapDir    = Join-Path (Get-LogPath 'Etat') 'instantanes'
$SetUI      = @{}
$ThemeModes = [ordered]@{ Systeme = @{ Glyph = 0xE7F4; Label = 'Système' }; Clair = @{ Glyph = 0xE706; Label = 'Clair' }; Sombre = @{ Glyph = 0xE708; Label = 'Sombre' } }
function Get-SystemTheme {
    $v = Get-RegValue 'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme'
    if ($v -eq 1) { 'Light' } else { 'Dark' }
}
function Set-ThemeMode([string]$Mode, [bool]$Save = $false) {
    if (-not $ThemeModes.Contains($Mode)) { $Mode = 'Systeme' }
    $Sync.ThemeMode = $Mode
    $want = switch ($Mode) { 'Clair' { 'Light' } 'Sombre' { 'Dark' } default { Get-SystemTheme } }
    if ($want -ne $Sync.Theme) { Set-Theme $want }
    if ($SetUI.Theme) { foreach ($b in $SetUI.Theme) { $b.Tag = $(if ("$($b.DataContext)" -eq $Mode) { 'on' } else { '' }) } }
    if ($Save) { try { [IO.File]::WriteAllText($ThemeFile, $Mode) } catch { Write-Ignored 'Enregistrement du thème' $_ } }
}
$m = 'Systeme'
try {
    if (Test-Path -LiteralPath $ThemeFile) { $m = [IO.File]::ReadAllText($ThemeFile).Trim() }
} catch { Write-Ignored 'Lecture du thème enregistré' $_ }
Set-ThemeMode $m

$C_OK = '#15803D'; $C_PEND = '#B45309'; $C_WARN = '#A16207'; $C_ERR = '#B91C1C'; $C_STAGE = '#D97706'; $C_WAIT = '#2563EB'; $C_SCHED = '#0E7490'
$Check = [string][char]0x2713

# police des icônes (Segoe Fluent Icons, repli Segoe MDL2 Assets sous Windows 10), partagée par les constructeurs d'interface
$FontIconUi = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets')
function New-Thickness([double]$Left, [double]$Top, [double]$Right, [double]$Bottom) { [Windows.Thickness]::new($Left, $Top, $Right, $Bottom) }

function New-Text([string]$Text, [string]$StyleKey) {
    $tb = [Windows.Controls.TextBlock]::new()
    $tb.Text = $Text; $tb.TextWrapping = 'Wrap'
    if ($StyleKey) { $tb.Style = $Window.FindResource($StyleKey) }
    $tb
}

function New-Card([string]$Title, [string]$Desc, [string]$Glyph) {
    $card = [Windows.Controls.Border]::new()
    $card.Tag    = "card:$Title"
    $card.Style  = $Window.FindResource('Panel')
    $card.Margin = New-Thickness 0 0 0 12
    $body = [Windows.Controls.StackPanel]::new()
    $hdr  = [Windows.Controls.Grid]::new()
    # en-tête de carte commun (2.0) : icône de 16 px et titre de 15 px, mêmes marges que les cartes décrites en XAML
    $hdr.Margin = New-Thickness 18 16 18 10
    $c0 = [Windows.Controls.ColumnDefinition]::new(); $c0.Width = [Windows.GridLength]::Auto
    $c1 = [Windows.Controls.ColumnDefinition]::new()
    [void]$hdr.ColumnDefinitions.Add($c0); [void]$hdr.ColumnDefinitions.Add($c1)
    $g = New-Text $Glyph
    $g.FontFamily = $FontIconUi; $g.FontSize = 16
    $g.Margin = New-Thickness 0 2 10 0; $g.VerticalAlignment = 'Top'
    $g.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'HeadBrush')
    $tx = [Windows.Controls.StackPanel]::new()
    [Windows.Controls.Grid]::SetColumn($tx, 1)
    $t1 = New-Text $Title
    $t1.FontSize = 15; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextWrapping = 'Wrap'
    [void]$tx.Children.Add($t1)
    if ($Desc) { [void]$tx.Children.Add((New-Text $Desc 'Muted')) }
    [void]$hdr.Children.Add($g); [void]$hdr.Children.Add($tx)
    [void]$body.Children.Add($hdr)
    $card.Child = $body
    @{ Card = $card; Body = $body; Title = $t1 }
}
# Icône d'action en haut à droite d'une carte (Actualiser, Copier...) : même taille et même position partout.
# -Hover : visible uniquement au survol de la carte.
function Add-AutoColumn($Grid) { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = [Windows.GridLength]::Auto; [void]$Grid.ColumnDefinitions.Add($cd); $Grid.ColumnDefinitions.Count - 1 }
function Add-CardIcon($C, [int]$Glyph, [string]$Tip, [scriptblock]$Click, [switch]$Hover) {
    $hdr = $C.Body.Children[0]
    $col = Add-AutoColumn $hdr
    $b = [Windows.Controls.Button]::new()
    $b.Style = $Window.FindResource('IconBtn'); $b.Content = [string][char]$Glyph; $b.Width = 32; $b.Height = 32
    $b.Margin = New-Thickness 2 -4 -6 0; $b.VerticalAlignment = 'Top'; $b.ToolTip = $Tip; $b.Tag = $C.Card
    if ($Click) { $b.Add_Click($Click) }
    [Windows.Controls.Grid]::SetColumn($b, $col)
    [void]$hdr.Children.Add($b)
    if ($Hover) {
        $b.Uid = 'hover'; $b.Visibility = 'Hidden'
        if (-not $C.Card.Uid) {
            $C.Card.Uid = 'hoverhost'
            $C.Card.Add_MouseEnter({ param($s, $e)
                foreach ($x in $s.Child.Children[0].Children) { if ($x.Uid -eq 'hover') { $x.Visibility = 'Visible' } }
            })
            $C.Card.Add_MouseLeave({ param($s, $e)
                # bouton qui affiche encore « Copié » : laissé visible, masqué à la fin de son retour (Show-CopyFeedback)
                foreach ($x in $s.Child.Children[0].Children) { if ($x.Uid -eq 'hover' -and -not $CopyFb.ContainsKey([Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($x))) { $x.Visibility = 'Hidden' } }
            })
        }
    }
    $b
}

$SettingRowUp = {
    param($s, $e)
    if (Test-InButton $e.OriginalSource) { return }
    $r = $s.Tag
    if ($r -and $r.Toggle -and $r.Toggle.IsEnabled) {
        $r.Toggle.IsChecked = -not [bool]$r.Toggle.IsChecked
        Set-Staged $r ([bool]$r.Toggle.IsChecked)
    }
}
$HoverToggleUp = {
    param($s, $e)
    if (Test-InButton $e.OriginalSource) { return }
    $i = $s.Tag
    if (-not $i.Check.IsEnabled) { return }
    $i.Check.IsChecked = -not [bool]$i.Check.IsChecked
    if ($i.After) { & $i.After }
}
function Test-InButton($Element) {
    try {
        while ($Element) {
            if ($Element -is [Windows.Controls.Primitives.ButtonBase]) { return $true }
            $Element = [Windows.Media.VisualTreeHelper]::GetParent($Element)
        }
    } catch {}
    $false
}
# ---------- Clavier et Narrateur, communs à toute l'application
# bouton sans aspect de bouton (style PlainBtn ou MenuPickBtn) : Tab, Entrée ou Espace, contour de focus, nom lu
function New-PlainButton($Content, [scriptblock]$Click, $Tag, [string]$Name, [string]$StyleKey = 'PlainBtn') {
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource($StyleKey); $b.Content = $Content; $b.Tag = $Tag
    if ($Name) { [Windows.Automation.AutomationProperties]::SetName($b, $Name) }
    if ($Click) { $b.Add_Click($Click) }
    $b
}
# bloc cliquable qui ne peut pas être un bouton (tuile avec ses propres boutons ou son texte sélectionnable) : atteint par
# Tab, contour de focus, Entrée ou Espace = $Act (reçoit le bloc)
function Enable-KeyClick($El, [scriptblock]$Act) {
    $El.Focusable = $true; $El.FocusVisualStyle = $Window.FindResource('FocusRing'); $El.Resources['_keyAct'] = $Act
    $El.Add_KeyDown({ param($s, $e) if ("$($e.Key)" -in 'Return', 'Space' -and $e.OriginalSource -eq $s) { $e.Handled = $true; & $s.Resources['_keyAct'] $s } })
}
# nom lu par le Narrateur pour une case ou un interrupteur sans texte : son contenu, sinon le premier texte de la ligne où il
# est placé ; posé à l'affichage (la ligne est alors complète), jamais à la place d'un nom déjà donné
# ($Own : texte propre à la commande, valeur d'une liste de choix, qui n'est pas son libellé)
function Get-NearLabel($El, [string]$Own) {
    $acc = [Collections.ArrayList]::new(); $e = $El
    if ($El.Content -and -not $Own) { Get-UiText $El.Content $acc }
    for ($n = 0; $n -lt 6 -and $e; $n++) {
        # « ? » : aide à côté du libellé, pas un nom
        $t = @($acc | Where-Object { "$_".Trim() -and "$_".Trim() -ne '?' -and "$_" -ne $Own })[0]; if ($t) { return "$t".Trim() }
        $e = [Windows.LogicalTreeHelper]::GetParent($e); if ($e) { $acc.Clear(); Get-UiText $e $acc }
    }
    ''
}
function Set-NearName($El) {
    # contenu en texte simple : déjà lu tel quel (et suivi s'il change)
    if ($El.Content -is [string] -or [Windows.Automation.AutomationProperties]::GetName($El)) { return }
    $t = Get-NearLabel $El; if ($t) { [Windows.Automation.AutomationProperties]::SetName($El, $t) }
}
$AutoNameLoaded = { param($s, $e) try { Set-NearName $s } catch { Write-Ignored 'Nom d''une commande (Narrateur)' $_ } }
# flèches d'un menu flottant : rang du choix suivant, $null si la touche n'est pas pour le menu
function Get-MenuStep([string]$Key, [int]$Index, [int]$Count) {
    if ($Count -le 0) { return $null }
    switch ($Key) {
        'Down' { return ($Index + 1) % $Count }
        'Up'   { return $(if ($Index -le 0) { $Count - 1 } else { $Index - 1 }) }
        'Home' { return 0 }
        'End'  { return $Count - 1 }
    }
    $null
}
# menu flottant au clavier : focus sur le choix en cours à l'ouverture, flèches, Origine / Fin, Entrée ou Espace pour
# choisir (boutons), Échap ou Tab pour fermer en revenant au bouton du menu
function Enable-MenuKey($Pop, $List, $Btn, $Sel) {
    $List.Tag = @{ Pop = $Pop; Btn = $Btn }
    $List.Add_PreviewKeyDown({ param($s, $e)
        $k = "$($e.Key)"; $i = Get-MenuStep $k $s.Children.IndexOf([Windows.Input.Keyboard]::FocusedElement) $s.Children.Count
        if ($null -ne $i) { [void]$s.Children[$i].Focus(); $e.Handled = $true }
        elseif ($k -in 'Escape', 'Tab') { $s.Tag.Pop.IsOpen = $false; [void]$s.Tag.Btn.Focus(); $e.Handled = $true }
    })
    $f = $(if ($Sel) { $Sel } elseif ($List.Children.Count) { $List.Children[0] } else { $null })
    if ($f) { [void]$List.Dispatcher.BeginInvoke([Action[object]]{ param($x) [void]$x.Focus() }, [Windows.Threading.DispatcherPriority]::Input, $f) }
}
function New-HoverCheck($Parent, [string]$Label, [string]$Tip, [scriptblock]$After) {
    $b = [Windows.Controls.Border]::new()
    $b.Style = $Window.FindResource('HoverRow')
    $cb = [Windows.Controls.CheckBox]::new()
    # explication : « ? » à côté de l'intitulé (comme partout ailleurs), plus d'infobulle sur toute la ligne
    $cb.Style = $Window.FindResource('TaskCheck'); $cb.Margin = New-Thickness 8 4 8 4
    $cb.Content = $(if ($Tip) { $lt = New-Text $Label; $lt.TextWrapping = 'Wrap'; New-LabelWithHelp $lt $Tip } else { $Label })
    if ($After) { $cb.Add_Click($After) }
    $cb.Add_Loaded($AutoNameLoaded)
    $b.Child = $cb
    $b.Tag = @{ Check = $cb; After = $After }
    $b.Add_MouseLeftButtonUp($HoverToggleUp)
    [void]$Parent.Children.Add($b)
    $cb
}

# Intitulé de la colonne des pastilles (Immédiat, Redémarrage, Déconnexion...) sur la ligne de titre de la carte.
# Colonnes de l'en-tête alignées sur celles des lignes (groupes partagés SrBadge / SrHost, portée = la carte) ;
# icônes d'en-tête (Actualiser...) placées dans la colonne des interrupteurs pour ne pas décaler l'intitulé.
$SrHostWidth = 52
function Add-EffectHeader($C) {
    $hdr = $C.Body.Children[0]
    [Windows.Controls.Grid]::SetIsSharedSizeScope($C.Card, $true)
    $cb = [Windows.Controls.ColumnDefinition]::new(); $cb.Width = [Windows.GridLength]::Auto; $cb.SharedSizeGroup = 'SrBadge'
    $ch = [Windows.Controls.ColumnDefinition]::new(); $ch.Width = [Windows.GridLength]::new($SrHostWidth)
    $ce = [Windows.Controls.ColumnDefinition]::new(); $ce.Width = [Windows.GridLength]::Auto; $ce.SharedSizeGroup = 'SrExtra'
    foreach ($cd in $cb, $ch, $ce) { [void]$hdr.ColumnDefinitions.Add($cd) }
    $ie = $hdr.ColumnDefinitions.Count - 1
    foreach ($x in @($hdr.Children)) {
        if ([Windows.Controls.Grid]::GetColumn($x) -ge 2) { [Windows.Controls.Grid]::SetColumn($x, $ie); $x.HorizontalAlignment = 'Right' }
    }
    # 2.0 b11 : plus d'intitulé « Prend effet » (moment d'effet écrit sous chaque libellé) ; colonnes gardées pour l'alignement
}
# Aide contextuelle : point d'interrogation à côté d'un libellé, explication au survol ou au clic (clic suivant : refermée),
# à la place des info-bulles sur toute la ligne
function New-HelpMark([string]$Text) {
    $b = [Windows.Controls.Border]::new(); $b.Width = 18; $b.Height = 18; $b.CornerRadius = [Windows.CornerRadius]::new(9); $b.BorderThickness = New-Thickness 1 1 1 1
    $b.Margin = New-Thickness 8 0 0 0; $b.VerticalAlignment = 'Center'; $b.Cursor = [Windows.Input.Cursors]::Hand; $b.Background = [Windows.Media.Brushes]::Transparent
    $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush')
    $q = New-Text '?'; $q.FontSize = 11; $q.FontWeight = [Windows.FontWeights]::SemiBold; $q.HorizontalAlignment = 'Center'; $q.VerticalAlignment = 'Center'; $q.Margin = New-Thickness 0 -1 0 0
    $q.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); $b.Child = $q
    # contenu = texte brut : le style global des infobulles l'affiche dans un TextBlock enveloppé (un TextBlock passé en contenu
    # s'affichait « System.Windows.Controls.TextBlock »)
    $tt = [Windows.Controls.ToolTip]::new(); $tt.Content = $Text
    $b.ToolTip = $tt; [Windows.Controls.ToolTipService]::SetShowDuration($b, 60000); [Windows.Controls.ToolTipService]::SetInitialShowDelay($b, 150)
    $b.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true })
    $b.Add_MouseLeftButtonUp({ param($s, $e) $t = $s.ToolTip; $t.PlacementTarget = $s; $t.IsOpen = -not $t.IsOpen; $e.Handled = $true })
    $b
}
# libellé + point d'interrogation sur une ligne (texte enveloppé à gauche, aide alignée en haut)
function New-LabelWithHelp($TextEl, [string]$Help) {
    if (-not $Help) { return $TextEl }
    $d = [Windows.Controls.DockPanel]::new(); $m = New-HelpMark $Help; [Windows.Controls.DockPanel]::SetDock($m, 'Right'); $m.VerticalAlignment = 'Top'; $m.Margin = New-Thickness 8 1 0 0
    $d.HorizontalAlignment = 'Left'; [void]$d.Children.Add($m); [void]$d.Children.Add($TextEl); $d
}
# pastilles de recommandation des réglages (Système, Personnalisation, Sécurité) : niveau par réglage dans $TweakRec (10-catalogue.ps1)
$RecInfo = [ordered]@{
    V = @{ Color = '#22A559'; Tip = 'Conseillé : à appliquer sans hésiter, aucun inconvénient connu pour un usage courant.' }
    O = @{ Color = '#E8A317'; Tip = 'Selon l''usage : utile dans la plupart des cas, mais une fonction de Windows peut changer ou disparaître. À choisir ligne par ligne, jamais appliqué avec les recommandations.' }
    R = @{ Color = '#D64545'; Tip = 'À réserver à un besoin précis : peut gêner des logiciels, des fonctions ou la sécurité du poste.' }
}
function New-SettingRow([string]$Label, [string]$Desc, [string]$Tip, [string]$Effect, [string]$Rec) {
    $row = [Windows.Controls.Border]::new()
    $row.BorderThickness = New-Thickness 0 1 0 0
    $row.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    # hauteur de ligne commune à toute l'application (40 px) : réglages, applications au démarrage, lignes de Maintenance
    $row.Padding = New-Thickness 16 4 16 4; $row.MinHeight = 40
    $row.Style = $Window.FindResource('HoverLine')
    $row.Add_MouseLeftButtonUp($SettingRowUp)
    $g = [Windows.Controls.Grid]::new()
    $c0 = [Windows.Controls.ColumnDefinition]::new()
    # colonnes : libellé | choix (boutons, à gauche de la pastille) | pastille (largeur partagée dans la carte) |
    # interrupteur (largeur fixe : pastilles alignées d'une carte à l'autre) | action supplémentaire (corbeille des applications au démarrage)
    $cc = [Windows.Controls.ColumnDefinition]::new(); $cc.Width = [Windows.GridLength]::Auto
    $c1 = [Windows.Controls.ColumnDefinition]::new(); $c1.Width = [Windows.GridLength]::Auto; $c1.SharedSizeGroup = 'SrBadge'
    $c2 = [Windows.Controls.ColumnDefinition]::new(); $c2.Width = [Windows.GridLength]::new($SrHostWidth)
    $c3 = [Windows.Controls.ColumnDefinition]::new(); $c3.Width = [Windows.GridLength]::Auto; $c3.SharedSizeGroup = 'SrExtra'
    foreach ($cd in $c0, $cc, $c1, $c2, $c3) { [void]$g.ColumnDefinitions.Add($cd) }
    $sp = [Windows.Controls.StackPanel]::new()
    $sp.VerticalAlignment = 'Center'; $sp.Margin = New-Thickness 34 0 12 0
    $lb = New-Text $Label; $lb.TextWrapping = 'Wrap'
    [void]$sp.Children.Add((New-LabelWithHelp $lb $Tip))
    # 2.0 b13 : détail sur une ligne (texte complet au survol) : chemins et commandes longs ne font plus 3 lignes
    if ($Desc) { $dt = New-Text $Desc 'Muted'; $dt.TextWrapping = 'NoWrap'; $dt.TextTrimming = 'CharacterEllipsis'; $dt.ToolTip = $Desc; [void]$sp.Children.Add($dt) }
    # 2.0 b11 : moment d'effet sous le libellé (avant : colonne « Prend effet » qui serrait le libellé, coupé lettre par lettre)
    $et = New-Text '' 'Muted'; $et.Margin = New-Thickness 0 1 0 0; [void]$sp.Children.Add($et)
    # pastille de recommandation (comme O&O ShutUp10++) dans la marge du libellé : vert conseillé, orange selon l'usage,
    # rouge à réserver à un besoin précis
    # 2.0 b32 : pastille pleine du niveau de conseil (retour de l'auteur : les coches de la b16, qui disaient l'état, prêtaient
    # à confusion) ; l'état est écrit sous le libellé, avant tout clic (« Conseillé : ... » ou « À revoir · ... »)
    $dot = $null
    if ($Rec -and $RecInfo.Contains($Rec)) {
        $dot = [Windows.Controls.Grid]::new(); $dot.Width = 16; $dot.Height = 16; $dot.Margin = New-Thickness 9 0 0 0
        $dot.HorizontalAlignment = 'Left'; $dot.VerticalAlignment = 'Center'; $dot.Background = [Windows.Media.Brushes]::Transparent
        [void]$g.Children.Add($dot)
    }
    $badge = [Windows.Controls.Border]::new()
    $badge.CornerRadius = [Windows.CornerRadius]::new(10)
    $badge.BorderThickness = New-Thickness 1 1 1 1
    $badge.Padding = New-Thickness 10 3 10 3
    $badge.Margin = New-Thickness 0 0 14 0
    $badge.MaxWidth = 240
    $badge.VerticalAlignment = 'Center'
    $bt = New-Text ''
    $bt.FontSize = 11; $bt.HorizontalAlignment = 'Center'; $bt.TextWrapping = 'Wrap'; $bt.TextAlignment = 'Center'
    $badge.Child = $bt
    [Windows.Controls.Grid]::SetColumn($badge, 2)
    $ch = [Windows.Controls.StackPanel]::new(); $ch.Orientation = 'Horizontal'; $ch.VerticalAlignment = 'Center'; $ch.Margin = New-Thickness 0 0 10 0
    [Windows.Controls.Grid]::SetColumn($ch, 1)
    $host_ = [Windows.Controls.StackPanel]::new()
    $host_.Orientation = 'Horizontal'; $host_.VerticalAlignment = 'Center'; $host_.HorizontalAlignment = 'Left'
    [Windows.Controls.Grid]::SetColumn($host_, 3)
    $ex = [Windows.Controls.StackPanel]::new(); $ex.Orientation = 'Horizontal'; $ex.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($ex, 4)
    [void]$g.Children.Add($sp); [void]$g.Children.Add($ch); [void]$g.Children.Add($badge); [void]$g.Children.Add($host_); [void]$g.Children.Add($ex)
    $row.Child = $g
    $r = @{ Row = $row; Host = $host_; Choices = $ch; Extra = $ex; Badge = $badge; BadgeText = $bt; EffText = $et; Effect = $Effect; Label = "$Label $Desc"; Pending = $null; Dot = $dot; Rec = $Rec }
    if ($dot) { Set-RecDot $dot $Rec }
    $row.Tag = $r
    Set-Badge $r 'idle'
    $r
}

# 2.0 b13 : ligne sous le libellé : moment d'effet (« Immédiatement » omis) et conseil.
# 2.0 b32 : conseil toujours écrit, avant de cliquer (avant : « Conseillé : ... » n'apparaissait qu'une fois la valeur
# changée à l'inverse du conseil) : gris si la valeur est comme conseillé, orange « À revoir » sinon ; pastille rouge :
# « À ne changer que pour un besoin précis » ; pastille orange : « Selon l'usage », avec la valeur à envisager si elle diffère
# (avant : « À revoir », comme une pastille verte)
# pastille pleine du niveau de conseil ($RecInfo : V vert, O orange, R rouge), explication au survol ; autre niveau : rien
function Set-RecDot($Dot, [string]$Level) {
    if ($Dot.Tag -eq $Level) { return }; $Dot.Tag = $Level; $Dot.Children.Clear()
    $b = [Windows.Controls.Border]::new(); $b.HorizontalAlignment = 'Center'; $b.VerticalAlignment = 'Center'; $b.Width = 0
    if ($Level -and $RecInfo.Contains($Level)) { $b.Width = 10; $b.Height = 10; $b.CornerRadius = [Windows.CornerRadius]::new(5); $b.Background = New-Brush $RecInfo[$Level].Color }
    [void]$Dot.Children.Add($b)
    $Dot.ToolTip = $(if ($Level -and $RecInfo.Contains($Level)) { $RecInfo[$Level].Tip } else { $null })
}
function Get-RecLabel($Tweak, $V) {
    if ($Tweak.Kind -eq 'Choice') { $o = @($Tweak.Options | Where-Object { "$($_.V)" -eq "$V" })[0]; if ($o) { return "$($o.L)".ToLower() } else { return "$V" } }
    $(if ([bool]$V) { 'activé' } else { 'désactivé' })
}
function Format-RowMeta([string]$Eff, [string]$Level, [bool]$HasRec, $RecV, $Shown, $Tweak) {
    $p = @(); if ($Eff) { $p += , @($Eff, '') }
    if ($Level -eq 'O') { $p += , @($(if ($HasRec -and "$RecV" -ne "$Shown") { 'Selon l''usage · à envisager : {0}' -f (Get-RecLabel $Tweak $RecV) } else { 'Selon l''usage' }), '') }
    elseif ($HasRec) {
        if ("$RecV" -eq "$Shown") { $p += , @(('Conseillé : {0}' -f (Get-RecLabel $Tweak $RecV)), '') }
        else { $p += , @(('À revoir · conseillé : {0}' -f (Get-RecLabel $Tweak $RecV)), 'WarnFgBrush') }
    } elseif ($Level -eq 'R') { $p += , @('À ne changer que pour un besoin précis', '') }
    , $p
}
function Update-RowMeta($R) {
    if (-not $R.EffText) { return }
    $eff = $(if ($R.Entry -or $R.Effect -eq 'I' -or -not $EffectInfo.ContainsKey("$($R.Effect)")) { '' } else { $EffectInfo["$($R.Effect)"].Idle })
    $id = $(if ($R.Tweak) { "$($R.Tweak.Id)" } else { '' })
    # pastille rouge (besoin précis) : pas de « Conseillé », la valeur n'est à choisir que pour un besoin donné
    $has = [bool]($id -and $TweakRecValue -and $TweakRecValue.ContainsKey($id) -and -not $R.Leftover -and $TweakRec[$id] -in 'V', 'O')
    $shown = $(if ($null -ne $R.Staged) { $R.Staged } else { $R.Current })
    $lv = $(if ($R.Leftover) { '' } else { "$($R.Rec)" })
    $parts = Format-RowMeta $eff $lv $has $(if ($has) { $TweakRecValue[$id] } else { $null }) $shown $R.Tweak; $parts = @($parts)
    if ($R.Dot) { Set-RecDot $R.Dot $lv }
    $sig = ($parts | ForEach-Object { $_ -join '~' }) -join '|'
    if ($R.MetaSig -eq $sig) { return }; $R.MetaSig = $sig
    $R.EffText.Inlines.Clear(); $first = $true
    foreach ($x in $parts) {
        if (-not $first) { $R.EffText.Inlines.Add([Windows.Documents.Run]::new('  ·  ')) }; $first = $false
        $run = [Windows.Documents.Run]::new($x[0]); if ($x[1]) { $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, $x[1]) }
        $R.EffText.Inlines.Add($run)
    }
    $R.EffText.Visibility = $(if ($parts.Count) { 'Visible' } else { 'Collapsed' })
}
function Set-Badge($R, [string]$State) {
    # en attente : effet du changement appliqué (R.Pending), qui peut différer de l'effet habituel du réglage (UAC réactivé :
    # redémarrage requis) ; sinon effet du réglage
    $info = $EffectInfo[$(if ($State -eq 'pending' -and $R.Pending -and $EffectInfo.ContainsKey("$($R.Pending)")) { "$($R.Pending)" } else { $R.Effect })]
    if ($State -ne 'staged') { $R.BadgeState = $State }
    switch ($State) {
        # modification en attente : pastille ambre et ligne teintée (repérable d'un coup d'œil, distincte du bleu des interrupteurs)
        'staged'  { $txt = 'À appliquer'; $bg = $C_STAGE }
        'ok'      { $txt = "$Check Appliqué"; if ($R.Effect -eq 'P') { $txt += ' - rouvrir Paramètres' }; $bg = $C_OK }
        'pending' {
            if ($info.Bar) { $txt = $info.Pending; $bg = $C_PEND }
            elseif ($R.Entry) {
                $txt = "$Check " + $(if ($R.Current) { 'Activé' } else { 'Désactivé' }) + ' - effectif après déconnexion'
                $bg = $C_SCHED
            }
            else { $txt = "$Check " + $info.Pending; $bg = $C_SCHED }
        }
        'wait'    { $txt = 'Application en cours...'; $bg = $C_WAIT }
        'warn'    { $txt = 'Non appliqué - voir le Journal'; $bg = $C_WARN }
        'error'   { $txt = 'Erreur - voir le Journal'; $bg = $C_ERR }
        default   { $txt = $info.Idle; $bg = $null }
    }
    # applications au démarrage : moment d'effet identique pour toutes (indiqué une fois dans l'en-tête de la carte),
    # pastille affichée seulement quand une modification est en attente ou vient d'être appliquée
    # au repos, la même pastille montre l'impact au démarrage (R.Impact) ; masquée sans mesure
    $imp = $(if ($R.Entry -and $State -eq 'idle') { $R.Impact } else { $null })
    # 2.0 b11 : au repos, plus de pastille (moment d'effet écrit sous le libellé, « Immédiatement » omis) ; pastille seulement
    # pour un état (À appliquer, Appliqué, en attente, erreur) ou l'impact d'une application au démarrage
    $R.Badge.Visibility = $(if ($State -eq 'idle' -and -not $imp) { 'Collapsed' } else { 'Visible' })
    if ($R.EffText) { Update-RowMeta $R }
    if ($imp) { $txt = $imp.Text }
    $R.Badge.ToolTip = $(if ($imp) { $imp.Tip } else { $null })
    $R.BadgeText.Text = $txt
    if ($State -eq 'staged') { $R.Row.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'StagedRowBrush') } else { $R.Row.ClearValue([Windows.Controls.Border]::BackgroundProperty) }
    if ($bg) {
        $R.Badge.Background = New-Brush $bg; $R.Badge.BorderBrush = New-Brush $bg
        $R.BadgeText.Foreground = [Windows.Media.Brushes]::White
    } else {
        $R.Badge.Background = [Windows.Media.Brushes]::Transparent
        $R.Badge.BorderBrush = [Windows.Media.Brushes]::Transparent
        $R.BadgeText.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush')
        if ($imp) { $R.Badge.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $imp.Brush); $R.BadgeText.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $imp.Brush) }
    }
}

# Chevron de dépliant, le même dans toute l'application (Segoe MDL2 : vers la droite replié, vers le bas déplié, 10 px,
# couleur muette). Avant : triangles en texte (ligne Mémoire, processeur des Températures), flèches haut / bas (Son),
# tailles de 9 à 12. -Run : morceau de texte à placer dans un TextBlock, collé à un libellé
function Get-FoldGlyph([bool]$Open) { [string][char]$(if ($Open) { 0xE70D } else { 0xE76C }) }
function Set-FoldChevron($El, [bool]$Open) { $El.Text = Get-FoldGlyph $Open }
function New-FoldChevron([bool]$Open, [switch]$Run) {
    if ($Run) { $x = [Windows.Documents.Run]::new('') } else { $x = [Windows.Controls.TextBlock]::new(); $x.VerticalAlignment = 'Center' }
    $x.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $x.FontSize = 10
    $x.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush')
    Set-FoldChevron $x $Open
    $x
}
# Dépliant : en-tête cliquable (chevron commun + $Header) et contenu $Panel replié dessous, dépliage animé (Set-Fold).
# Remplace l'Expander de WPF (flèche ronde d'origine, seul de l'application). Renvoie le bloc à ajouter par l'appelant
function New-FoldHeader($Header, $Panel, [bool]$Open) {
    $sp = [Windows.Controls.StackPanel]::new()
    $dp = [Windows.Controls.DockPanel]::new(); $ch = New-FoldChevron $Open; $ch.Margin = New-Thickness 0 0 10 0
    [Windows.Controls.DockPanel]::SetDock($ch, 'Left'); [void]$dp.Children.Add($ch); [void]$dp.Children.Add($Header)
    $hb = New-PlainButton $dp { param($s, $e) $t = $s.Tag; $o = $t.P.Visibility -ne 'Visible'; Set-Fold $t.P $o; Set-FoldChevron $t.C $o; [Windows.Automation.AutomationProperties]::SetItemStatus($s, $(if ($o) { 'déplié' } else { 'replié' })) } @{ P = $Panel; C = $ch }
    $hb.Padding = New-Thickness 4 4 4 4; $hb.Margin = New-Thickness 0 1 0 1; $hb.Add_Loaded($AutoNameLoaded)
    [Windows.Automation.AutomationProperties]::SetItemStatus($hb, $(if ($Open) { 'déplié' } else { 'replié' }))
    $Panel.Visibility = $(if ($Open) { 'Visible' } else { 'Collapsed' })
    [void]$sp.Children.Add($hb); [void]$sp.Children.Add($Panel)
    $sp
}
# Texte d'information d'une carte ou d'une fenêtre : muet (style Muted, 12 px) ou avertissement / erreur / succès (-Kind Warn,
# Err, Ok : texte courant dans la couleur d'état du thème), toujours avec retour à la ligne. Marge par défaut : retrait des
# lignes de carte. Avant : construit à la main dans chaque carte, avec des marges différentes. $Parent : panneau où l'ajouter
function New-NoteText([string]$Text, [string]$Kind = 'Muted', $Margin = $null, $Parent = $null) {
    if ($Kind -eq 'Muted') { $t = New-Text $Text 'Muted' }
    else { $t = New-Text $Text; $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, ('{0}FgBrush' -f $Kind)) }
    $t.TextWrapping = 'Wrap'
    $t.Margin = $(if ($null -ne $Margin) { $Margin } else { New-Thickness 46 6 18 6 })
    if ($Parent) { [void]$Parent.Children.Add($t) }
    $t
}
# Case à cocher de l'application (style TaskCheck : case arrondie, coche bleue, aussi en thème sombre), centrée verticalement.
# Avant : style recopié à la main, ou case Windows d'origine (blanche, survol bleu Aero) dans 3 fenêtres
function New-CheckBox($Content, [bool]$On, [scriptblock]$Click, $Tag) {
    $c = [Windows.Controls.CheckBox]::new(); $c.Style = $Window.FindResource('TaskCheck'); $c.VerticalAlignment = 'Center'
    $c.Content = $Content; $c.IsChecked = $On; $c.Add_Loaded($AutoNameLoaded)
    if ($null -ne $Tag) { $c.Tag = $Tag }
    if ($Click) { $c.Add_Click($Click) }
    $c
}
# Bouton radio de l'application (style TaskRadio, même gabarit que TaskCheck, rond) ; $Group : groupe exclusif
function New-RadioButton($Content, [string]$Group, [bool]$On) {
    $r = [Windows.Controls.RadioButton]::new(); $r.Style = $Window.FindResource('TaskRadio'); $r.GroupName = $Group
    $r.Content = $Content; $r.IsChecked = $On; $r.Add_Loaded($AutoNameLoaded)
    $r
}

# Bouton « Afficher tout (N) » / « Afficher moins » sous une liste raccourcie : centré, chevron vers le bas ou le haut
function Set-ShowMoreContent($Btn, [int]$Total, [bool]$Expanded) {
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
    $t = New-Text $(if ($Expanded) { 'Afficher moins' } else { "Afficher tout ($Total)" }); $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'NoWrap'
    $g = New-Text ([string][char]$(if ($Expanded) { 0xE70E } else { 0xE70D }))
    $g.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets')
    $g.FontSize = 10
    $g.VerticalAlignment = 'Center'
    $g.Margin = New-Thickness 10 1 0 0
    [void]$sp.Children.Add($t); [void]$sp.Children.Add($g); $Btn.Content = $sp
}
# Listes raccourcies (même règle partout : mises à jour Windows et constructeur, applications au démarrage, applications
# préinstallées, imprimantes) : $ListMax éléments affichés, les suivants dans un panneau replié sous le bouton
# « Afficher tout (N) » / « Afficher moins ». État déplié gardé par liste ($ListFold[clé]) quand la liste est reconstruite.
$ListMax = 4
$ListFold = @{}
function Add-FoldMore($Panel, $More, [int]$Total, [string]$Key) {
    if (-not $More.Children.Count) { return }
    $exp = [bool]$ListFold[$Key]
    $More.Visibility = $(if ($exp) { 'Visible' } else { 'Collapsed' })
    [void]$Panel.Children.Add($More)
    $b = New-ShowMoreButton $Total $exp
    $b.Tag = @{ Panel = $More; Total = $Total; Key = $Key }
    $b.Add_Click({
        param($s, $e)
        $t = $s.Tag; $ListFold[$t.Key] = -not [bool]$ListFold[$t.Key]
        Set-ShowMoreContent $s $t.Total ([bool]$ListFold[$t.Key])
        Set-Fold $t.Panel ([bool]$ListFold[$t.Key])
    })
    [void]$Panel.Children.Add($b)
}
function New-ShowMoreButton([int]$Total, [bool]$Expanded) {
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('ActionBtn')
    $b.HorizontalAlignment = 'Center'; $b.MinWidth = 160; $b.Padding = New-Thickness 18 0 18 0; $b.Margin = New-Thickness 0 10 0 4
    Set-ShowMoreContent $b $Total $Expanded
    $b
}
function New-Button([string]$Text, [string]$StyleKey = 'ActionBtn') {
    $b = [Windows.Controls.Button]::new()
    $b.Content = $Text; $b.Style = $Window.FindResource($StyleKey); $b.Margin = New-Thickness 0 0 6 0
    $b
}

# interrupteur (style Toggle de l'application), centré verticalement ; clic optionnel
function New-Toggle([bool]$On, [scriptblock]$Click) {
    $x = [Windows.Controls.CheckBox]::new(); $x.Style = $Window.FindResource('Toggle'); $x.IsChecked = $On; $x.VerticalAlignment = 'Center'; $x.Add_Loaded($AutoNameLoaded)
    if ($Click) { $x.Add_Click($Click) }; $x
}
# 2.0 : ligne « libellé : valeur » ; libellé à gauche (colonne commune à la carte) sur une carte large, au-dessus de la
# valeur sur une carte étroite (avant : colonne de libellés de 190 px qui écrasait la valeur sur 4 à 6 lignes) ; filet
# entre deux lignes. Structure inchangée pour les appelants : Border (Tag kv) > Grid > libellé, valeur (+ boutons ajoutés)
$KvStackWidth = 440
function Add-KV($Body, [string]$Key, [string]$Value, [string]$Color) {
    $hb = [Windows.Controls.Border]::new()
    $hb.Style = $Window.FindResource('HoverPlain'); $hb.Margin = New-Thickness 38 0 10 0; $hb.Tag = 'kv'
    $prev = $(if ($Body.Children.Count) { $Body.Children[$Body.Children.Count - 1] } else { $null })
    if ($prev -is [Windows.Controls.Border] -and "$($prev.Tag)" -eq 'kv') { $hb.BorderThickness = New-Thickness 0 1 0 0; $hb.CornerRadius = [Windows.CornerRadius]::new(0); $hb.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') }
    $g = [Windows.Controls.Grid]::new()
    $g.Margin = New-Thickness 8 6 8 6
    $hb.Child = $g
    $c0 = [Windows.Controls.ColumnDefinition]::new()
    $c0.Width = [Windows.GridLength]::Auto
    $c0.SharedSizeGroup = 'KvKey'
    $c0.MinWidth = 120
    $c0.MaxWidth = 200
    $c1 = [Windows.Controls.ColumnDefinition]::new()
    [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add($c1)
    foreach ($n in 1, 2) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    $k = [Windows.Controls.TextBox]::new()
    $k.Text = $Key; $k.IsReadOnly = $true; $k.TextWrapping = 'Wrap'; $k.FontSize = 13; $k.Margin = New-Thickness 0 0 12 0; $k.VerticalAlignment = 'Top'
    $k.BorderThickness = New-Thickness 0 0 0 0; $k.Background = [Windows.Media.Brushes]::Transparent; $k.Padding = New-Thickness 0 0 0 0
    $k.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'MutedBrush')
    $k.SetResourceReference([Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, 'FgBrush')
    $v = [Windows.Controls.TextBox]::new()
    $v.Text = $Value; $v.IsReadOnly = $true; $v.TextWrapping = 'Wrap'; $v.FontSize = 13; $v.VerticalAlignment = 'Top'
    $v.BorderThickness = New-Thickness 0 0 0 0; $v.Background = [Windows.Media.Brushes]::Transparent; $v.Padding = New-Thickness 0 0 0 0
    $v.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
    $v.SetResourceReference([Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, 'FgBrush')
    if ($Color) { $v.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $Color); $v.FontWeight = [Windows.FontWeights]::SemiBold }
    [Windows.Controls.Grid]::SetColumn($v, 1)
    [void]$g.Children.Add($k); [void]$g.Children.Add($v)
    [void]$Body.Children.Add($hb)
    $g.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Set-KvLayout $s ($e.NewSize.Width -lt $KvStackWidth) } })
    $v
}
# disposition d'une ligne libellé / valeur : côte à côte, ou libellé au-dessus. Empilé : colonne 0 en largeur automatique
# hors groupe commun, libellé et valeur sur les 2 colonnes ; un élément ajouté plus tard en colonne 0 (libellé avec
# bouton : antivirus) reste ainsi visible, les boutons ajoutés au bout (colonnes 2 et plus) couvrent les 2 lignes
function Set-KvLayout($G, [bool]$Stack) {
    if ($G.Tag -is [bool] -and $G.Tag -eq $Stack) { return }
    $G.Tag = $Stack
    $c0 = $G.ColumnDefinitions[0]; $k = $G.Children[0]; $v = $G.Children[1]
    if ($Stack) {
        # ClearValue et non $null : PowerShell passe $null en chaîne vide, refusée par SharedSizeGroup (plantage)
        $c0.ClearValue([Windows.Controls.DefinitionBase]::SharedSizeGroupProperty); $c0.MinWidth = 0
        [Windows.Controls.Grid]::SetRow($k, 0); [Windows.Controls.Grid]::SetColumnSpan($k, 2); $k.FontSize = 12; $k.Margin = New-Thickness 0 0 0 1
        [Windows.Controls.Grid]::SetColumn($v, 0); [Windows.Controls.Grid]::SetRow($v, 1); [Windows.Controls.Grid]::SetColumnSpan($v, 2)
    } else {
        $c0.MinWidth = 120; $c0.SharedSizeGroup = 'KvKey'
        [Windows.Controls.Grid]::SetColumnSpan($k, 1); $k.FontSize = 13; $k.Margin = New-Thickness 0 0 12 0
        [Windows.Controls.Grid]::SetColumn($v, 1); [Windows.Controls.Grid]::SetRow($v, 0); [Windows.Controls.Grid]::SetColumnSpan($v, 1)
    }
    for ($i = 2; $i -lt $G.Children.Count; $i++) { if ([Windows.Controls.Grid]::GetColumn($G.Children[$i]) -ge 2) { [Windows.Controls.Grid]::SetRowSpan($G.Children[$i], $(if ($Stack) { 2 } else { 1 })) } }
}# 2.0 : ligne en tuile (cartes d'état de l'Accueil : sécurité, connexion, imprimantes) : fond propre, pastille ronde à
# gauche (état déduit de la couleur : coche verte, alerte orange, erreur rouge ; sinon icône neutre), libellé au-dessus,
# valeur dessous. Même structure que Add-KV pour les appelants (valeur.Parent = grille libellé / valeur / boutons
# ajoutés ; grille.Parent = DockPanel de la tuile ; Border Tag kv pour la copie et la recherche)
function Add-TileKV($Body, [string]$Key, [string]$Value, [string]$Color, [int]$Glyph, [switch]$Inline, [switch]$Title) {
    # 2.0 (maquette) : ligne de liste (plus de tuile grise), séparée de la précédente par un trait ; pastille ronde colorée
    # selon l'état (coche, alerte, erreur) ou icône neutre. -Inline : clé à gauche, valeur à droite sur la même ligne
    # (Sécurité et stabilité) ; -Title : clé en gras et valeur en gris dessous (réseau, imprimantes)
    $hb = [Windows.Controls.Border]::new(); $hb.Tag = 'kv'; $hb.Margin = New-Thickness 38 0 14 0; $hb.Padding = New-Thickness 0 9 0 9
    $n = $Body.Children.Count; $prev = $(if ($n) { $Body.Children[$n - 1] } else { $null })
    if ($prev -is [Windows.Controls.Border] -and "$($prev.Tag)" -eq 'kv') { $hb.BorderThickness = New-Thickness 0 1 0 0; $hb.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') }
    $dp = [Windows.Controls.DockPanel]::new(); $dp.Background = [Windows.Media.Brushes]::Transparent; $hb.Child = $dp
    $lv = $(switch -Wildcard ($Color) { 'Ok*' { @(0xE73E, 'OkFgBrush', 'OkBgBrush') } 'Warn*' { @(0xE7BA, 'WarnFgBrush', 'WarnBgBrush') } 'Err*' { @(0xEA39, 'ErrFgBrush', 'ErrBgBrush') } default { @($(if ($Glyph) { $Glyph } else { 0xE946 }), 'AccentBrush', 'AccentSoftBrush') } })
    $sz = $(if ($Color) { 24 } else { 32 })
    $ib = [Windows.Controls.Border]::new(); $ib.Width = $sz; $ib.Height = $sz; $ib.CornerRadius = [Windows.CornerRadius]::new($sz / 2); $ib.Margin = New-Thickness 0 0 12 0; $ib.VerticalAlignment = 'Center'
    $ic = [Windows.Controls.TextBlock]::new(); $ic.FontFamily = $FontIconUi; $ic.FontSize = $(if ($Color) { 11 } else { 15 }); $ic.HorizontalAlignment = 'Center'; $ic.VerticalAlignment = 'Center'; $ib.Child = $ic
    $ic.Text = [string][char][int]$lv[0]; $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $lv[1]); $ib.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $lv[2])
    [Windows.Controls.DockPanel]::SetDock($ib, 'Left'); [void]$dp.Children.Add($ib)
    $g = [Windows.Controls.Grid]::new(); $g.VerticalAlignment = 'Center'; [void]$dp.Children.Add($g)
    $c0 = [Windows.Controls.ColumnDefinition]::new(); $c0.Width = [Windows.GridLength]::Auto
    [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add([Windows.Controls.ColumnDefinition]::new())
    foreach ($r in 1, 2) { $rd = [Windows.Controls.RowDefinition]::new(); $rd.Height = [Windows.GridLength]::Auto; [void]$g.RowDefinitions.Add($rd) }
    if ($Inline) {
        $k = New-SelText $Key 'FgBrush'; $k.FontSize = 13; $k.VerticalAlignment = 'Center'; $k.Margin = New-Thickness 0 0 12 0
        $v = New-SelText $Value 'FgBrush'; $v.FontSize = 13; $v.TextWrapping = 'Wrap'; $v.TextAlignment = 'Right'; $v.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($v, 1)
        # colonne étroite : valeur sous la clé (avant d'être coupée lettre par lettre à droite)
        $g.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Set-TileInline $s (Test-TileInline $e.NewSize.Width ($s.ColumnDefinitions.Count -gt 2)) } })
    } else {
        $k = New-SelText $Key $(if ($Title) { 'FgBrush' } else { 'MutedBrush' }); $k.FontSize = $(if ($Title) { 13 } else { 12 }); $k.TextWrapping = 'Wrap'; [Windows.Controls.Grid]::SetColumnSpan($k, 2)
        if ($Title) { $k.FontWeight = [Windows.FontWeights]::SemiBold }
        $v = New-SelText $Value $(if ($Title) { 'MutedBrush' } else { 'FgBrush' }); $v.FontSize = $(if ($Title) { 12 } else { 13 }); $v.TextWrapping = 'Wrap'; $v.Margin = New-Thickness 0 1 0 0
        [Windows.Controls.Grid]::SetRow($v, 1); [Windows.Controls.Grid]::SetColumnSpan($v, 2)
    }
    if ($Color) { $v.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $Color); $v.FontWeight = [Windows.FontWeights]::SemiBold }
    [void]$g.Children.Add($k); [void]$g.Children.Add($v)
    [void]$Body.Children.Add($hb)
    $v
}# ligne -Inline d'Add-TileKV : clé et valeur sur la même ligne si la place le permet (moins avec un bouton à droite)
function Test-TileInline([double]$Width, [bool]$WithButton) { $Width -ge $(if ($WithButton) { 380 } else { 280 }) }
function Set-TileInline($G, [bool]$On) {
    if ($G.Tag -eq $On) { return }; $G.Tag = $On
    $k = $G.Children[0]; $v = $G.Children[1]
    [Windows.Controls.Grid]::SetRow($v, $(if ($On) { 0 } else { 1 })); [Windows.Controls.Grid]::SetColumn($v, $(if ($On) { 1 } else { 0 }))
    [Windows.Controls.Grid]::SetColumnSpan($v, $(if ($On) { 1 } else { 2 }))
    # valeur en bloc (Uid « block » : antivirus, un produit par ligne) : lignes alignées à gauche, bloc calé à droite
    $blk = "$($v.Uid)" -eq 'block'
    $v.TextAlignment = $(if ($On -and -not $blk) { 'Right' } else { 'Left' }); $v.HorizontalAlignment = $(if ($On -and $blk) { 'Right' } else { 'Stretch' })
    $v.Margin = New-Thickness 0 $(if ($On) { 0 } else { 1 }) 0 0
    $k.Margin = New-Thickness 0 0 $(if ($On) { 12 } else { 0 }) 0
}
function Add-Spacer($Body) { $s = [Windows.Controls.Border]::new(); $s.Height = 10; [void]$Body.Children.Add($s) }
function New-SelText([string]$Text, [string]$BrushKey) {
    $x = [Windows.Controls.TextBox]::new()
    $x.Text = $Text; $x.IsReadOnly = $true; $x.BorderThickness = New-Thickness 0 0 0 0
    $x.Background = [Windows.Media.Brushes]::Transparent; $x.Padding = New-Thickness 0 0 0 0
    $x.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $BrushKey)
    $x.SetResourceReference([Windows.Controls.Primitives.TextBoxBase]::CaretBrushProperty, 'FgBrush')
    $x
}
function New-Meter($Body, [string]$Label) {
    $sp = [Windows.Controls.StackPanel]::new()
    $sp.Tag = 'meter'
    $sp.Margin = New-Thickness 46 4 18 8
    $g = [Windows.Controls.Grid]::new()
    $c0 = [Windows.Controls.ColumnDefinition]::new()
    $c1 = [Windows.Controls.ColumnDefinition]::new(); $c1.Width = [Windows.GridLength]::Auto
    [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add($c1)
    $l = New-SelText $Label 'FgBrush'; $l.FontWeight = [Windows.FontWeights]::SemiBold
    $r = New-SelText '' 'MutedBrush'; $r.FontSize = 13
    [Windows.Controls.Grid]::SetColumn($r, 1)
    [void]$g.Children.Add($l); [void]$g.Children.Add($r)
    $pb = [Windows.Controls.ProgressBar]::new(); Register-IdleBar $pb
    $pb.Height = 8; $pb.Minimum = 0; $pb.Maximum = 100; $pb.Margin = New-Thickness 0 5 0 0
    $pb.BorderThickness = New-Thickness 0 0 0 0
    $pb.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'BgBrush')
    [void]$sp.Children.Add($g); [void]$sp.Children.Add($pb)
    [void]$Body.Children.Add($sp)
    @{ Label = $l; Text = $r; Bar = $pb }
}
function Set-Meter($M, [double]$Percent, [string]$Text) {
    $M.Bar.Value = $Percent; $M.Text.Text = $Text
    $M.Bar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $(if ($Percent -ge 90) { 'ErrFgBrush' } elseif ($Percent -ge 80) { 'WarnFgBrush' } else { 'AccentBrush' }))
}

# Menu Couper / Copier / Coller des champs de saisie : le menu intégré de WPF (classe interne, non stylable) gardait l'aspect
# Windows d'origine. Menu de l'application (styles ContextMenu / MenuItem, coins arrondis) créé au premier clic droit sur
# le champ (avant : à chaque chargement de chaque champ, lignes clé / valeur comprises, des centaines de menus jamais
# ouverts à chaque reconstruction d'une carte), sauf s'il a déjà son propre menu. Raccourcis affichés à droite
# (InputGestureText des commandes). Mots de passe : Coller seulement (WPF interdit de couper ou copier un PasswordBox).
function New-EditMenu($Box) {
    $cm = [Windows.Controls.ContextMenu]::new()
    if ($Box -is [Windows.Controls.PasswordBox]) {
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = 'Coller'; $mi.Command = [Windows.Input.ApplicationCommands]::Paste; $mi.CommandTarget = $Box
        [void]$cm.Items.Add($mi)
        return $cm
    }
    foreach ($c in @(@('Couper', [Windows.Input.ApplicationCommands]::Cut), @('Copier', [Windows.Input.ApplicationCommands]::Copy), @('Coller', [Windows.Input.ApplicationCommands]::Paste))) {
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = $c[0]; $mi.Command = $c[1]; $mi.CommandTarget = $Box
        [void]$cm.Items.Add($mi)
    }
    $cm.Items.Add([Windows.Controls.Separator]::new()) | Out-Null
    $mi = [Windows.Controls.MenuItem]::new(); $mi.Header = 'Tout sélectionner'; $mi.Command = [Windows.Input.ApplicationCommands]::SelectAll; $mi.CommandTarget = $Box
    [void]$cm.Items.Add($mi)
    $cm
}
# gestionnaire de classe des types concrets (TextBox, RichTextBox, PasswordBox) : appelé avant celui de WPF, posé sur la
# classe de base, qui ouvre le menu intégré quand le champ n'a pas de menu ; menu posé ici = menu ouvert par WPF
$EditMenuOpening = [Windows.Controls.ContextMenuEventHandler]{
    param($s, $e)
    try { if (-not $s.ContextMenu) { $s.ContextMenu = New-EditMenu $s } } catch { Write-Ignored 'Menu des champs de saisie' $_ }
}
foreach ($ty in [Windows.Controls.TextBox], [Windows.Controls.RichTextBox], [Windows.Controls.PasswordBox]) {
    [Windows.EventManager]::RegisterClassHandler($ty, [Windows.FrameworkElement]::ContextMenuOpeningEvent, $EditMenuOpening)
}

# ---------- Composants communs à plusieurs onglets, rangés ici (avant : dans Écrans, Périphériques, Outils, Espace disque,
# Windows Update, Accueil, Mise à jour, où d'autres onglets les utilisaient) : listes déroulantes, lignes et boutons des
# outils, sélecteur de dossier, choix enregistrés, lignes d'état et d'avancement, retour visuel des copies
# liste déroulante au style des menus de l'application (comme Show-ChoiceMenu des réglages) : bouton arrondi avec le choix
# en cours et une flèche ; menu flottant arrondi avec ombre, coche bleue sur le choix en cours, lignes surlignées au
# survol, défilement au-delà de 12 lignes. $Items : @{ L = libellé ; V = valeur }. $OnPick : param($Value, $Tag)
function New-PickBox($Items, $Cur, [scriptblock]$OnPick, $Tag, [double]$Width = 240) {
    $b = [Windows.Controls.Button]::new(); $b.Style = $Window.FindResource('ActionBtn'); $b.Width = $Width; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Thickness 0 3 0 3
    $b.HorizontalContentAlignment = 'Stretch'; $b.Padding = New-Thickness 12 0 10 0
    $dp = [Windows.Controls.DockPanel]::new()
    $ar = New-Text ([string][char]0xE70D); $ar.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ar.FontSize = 10; $ar.VerticalAlignment = 'Center'; $ar.Margin = New-Thickness 8 0 0 0
    [Windows.Controls.DockPanel]::SetDock($ar, 'Right'); [void]$dp.Children.Add($ar)
    $cl = @($Items | Where-Object { "$($_.V)" -eq "$Cur" })[0]
    $t = New-Text $(if ($cl) { $cl.L } else { '' }); $t.VerticalAlignment = 'Center'; $t.TextTrimming = 'CharacterEllipsis'; [void]$dp.Children.Add($t)
    $b.Content = $dp
    $b.Tag = @{ Items = @($Items); Cur = $Cur; Pick = $OnPick; Tag = $Tag; Text = $t }
    $b.Add_Click({ param($s, $e) Show-PickMenu $s })
    # nom lu : libellé de la ligne et choix en cours
    $b.Add_Loaded({ param($s, $e) try { $s.Tag.Label = Get-NearLabel $s "$($s.Tag.Text.Text)"; Set-PickName $s } catch { Write-Ignored 'Nom d''une liste de choix' $_ } })
    $b
}
function Set-PickName($Btn) {
    $t = $Btn.Tag; $l = $t.Label; $v = "$($t.Text.Text)"
    [Windows.Automation.AutomationProperties]::SetName($Btn, $(if ($l -and $l -ne $v) { "$l : $v" } else { $v }))
}
# choix affiché par une liste New-PickBox (valeur courante et texte du bouton)
function Set-PickBoxValue($Btn, $V) {
    $bt = $Btn.Tag; $bt.Cur = $V
    if ($bt.Text) { $bt.Text.Text = "$(@($bt.Items | Where-Object { "$($_.V)" -eq "$V" })[0].L)"; Set-PickName $Btn }
}
function Show-PickMenu($Btn) {
    $d = $Btn.Tag
    $pop = [Windows.Controls.Primitives.Popup]::new(); $pop.StaysOpen = $false; $pop.AllowsTransparency = $true; $pop.PopupAnimation = 'Fade'
    $pop.PlacementTarget = $Btn; $pop.Placement = 'Bottom'; $pop.VerticalOffset = 4
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(8); $bd.BorderThickness = New-Thickness 1 1 1 1; $bd.Padding = New-Thickness 4 4 4 4; $bd.Margin = New-Thickness 0 0 12 12
    $bd.SetResourceReference([Windows.FrameworkElement]::LayoutTransformProperty, 'UiMenuZoom')
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $sh = [Windows.Media.Effects.DropShadowEffect]::new(); $sh.BlurRadius = 16; $sh.ShadowDepth = 3; $sh.Opacity = 0.25; $bd.Effect = $sh
    $bd.MinWidth = $Btn.ActualWidth
    $bd.SetValue([Windows.Documents.TextElement]::FontFamilyProperty, [Windows.Media.FontFamily]::new('Segoe UI')); $bd.SetValue([Windows.Documents.TextElement]::FontSizeProperty, [double]13)
    $sv = [Windows.Controls.ScrollViewer]::new(); $sv.VerticalScrollBarVisibility = 'Auto'; $sv.MaxHeight = 12 * 32
    $list = [Windows.Controls.StackPanel]::new(); $sv.Content = $list; $bd.Child = $sv
    $sel = $null
    foreach ($o in $d.Items) {
        $on = "$($o.V)" -eq "$($d.Cur)"
        $g = [Windows.Controls.StackPanel]::new(); $g.Orientation = 'Horizontal'
        $ck = New-Text $(if ($on) { [string][char]0xE73E } else { '' }); $ck.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ck.FontSize = 12; $ck.Width = 22; $ck.VerticalAlignment = 'Center'
        $ck.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
        $tx = New-Text "$($o.L)"; $tx.VerticalAlignment = 'Center'; if ($on) { $tx.FontWeight = [Windows.FontWeights]::SemiBold }
        [void]$g.Children.Add($ck); [void]$g.Children.Add($tx)
        # choix courant et texte du bouton mis à jour avant l'appel (fenêtres qui ne reconstruisent pas la liste : micro,
        # webcam ; avant, le bouton gardait l'ancien choix et revenir au premier était impossible)
        $it = New-PlainButton $g { param($s, $e) $t = $s.Tag; $t.Pop.IsOpen = $false; [void]$t.Btn.Focus(); $bt = $t.Btn.Tag
            if ("$($t.V)" -ne "$($bt.Cur)") { Set-PickBoxValue $t.Btn $t.V; & $bt.Pick $t.V $bt.Tag } } @{ V = $o.V; Pop = $pop; Btn = $Btn } ("$($o.L)" + $(if ($on) { ', choix en cours' } else { '' })) 'MenuPickBtn'
        [void]$list.Children.Add($it); if ($on) { $sel = $it }
    }
    $pop.Child = $bd; $pop.IsOpen = $true
    if ($sel) { $sel.BringIntoView() }
    Enable-MenuKey $pop $list $Btn $sel
}
# libellé d'un choix de liste pour le Journal, en minuscules et sans « (par défaut) » ; valeur brute si absente
function Get-PickLabel($Items, $V) {
    $l = "$(@($Items | Where-Object { "$($_.V)" -eq "$V" })[0].L)" -replace '\s*\(par défaut\)\s*$', ''
    $(if ($l.Trim()) { $l.Trim().ToLower() } else { "$V" })
}
# ---- éléments communs : ligne (survol, hors index de la recherche), bouton icône, saisie de texte
function New-ToolRow([string]$Main, [string]$Sub, [object[]]$Buttons, [string]$Tip) {
    $b = [Windows.Controls.Border]::new(); $b.Style = $Window.FindResource('SvcRow'); $b.Padding = New-Thickness 10 4 6 4; $b.Margin = New-Thickness 30 1 10 1
    $g = [Windows.Controls.Grid]::new(); foreach ($w in 0, -1) { [void]$g.ColumnDefinitions.Add($(if ($w) { $c = [Windows.Controls.ColumnDefinition]::new(); $c.Width = [Windows.GridLength]::Auto; $c } else { New-SvcCol 0 })) }
    $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'; $sp.Margin = New-Thickness 0 0 8 0
    $t1 = New-Text $Main; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add((New-LabelWithHelp $t1 $Tip))
    $t2 = $null; if ($Sub) { $t2 = New-Text $Sub 'Muted'; $t2.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($t2) }
    [void]$g.Children.Add($sp)
    $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'; $bp.VerticalAlignment = 'Center'
    foreach ($x in $Buttons) { if ($x) { [void]$bp.Children.Add($x) } }
    [Windows.Controls.Grid]::SetColumn($bp, 1); [void]$g.Children.Add($bp)
    $b.Child = $g
    @{ Row = $b; Main = $t1; Sub = $t2; Btns = $bp }
}
function New-ToolIconButton([int]$Glyph, [string]$Tip, $Tag, [scriptblock]$Click) {
    $x = [Windows.Controls.Button]::new(); $x.Style = $Window.FindResource('IconBtn'); $x.Content = [string][char]$Glyph; $x.Width = 32; $x.Height = 28; $x.Margin = New-Thickness 2 0 0 0
    $x.ToolTip = $Tip; $x.Tag = $Tag; $x.Add_Click($Click); $x
}
function New-ToolButton([string]$Text, $Tag, [scriptblock]$Click, [string]$StyleKey = 'ActionBtn') {
    $x = New-Button $Text $StyleKey; $x.MinWidth = 0; $x.Padding = New-Thickness 12 0 12 0; $x.Margin = New-Thickness 0 0 8 0; $x.Tag = $Tag; $x.Add_Click($Click); $x
}
function New-ToolBar([object[]]$Buttons) {
    $w = [Windows.Controls.WrapPanel]::new(); $w.Margin = New-Thickness 38 8 10 12
    foreach ($x in $Buttons) { if ($x) { $x.Margin = New-Thickness 0 0 8 4; [void]$w.Children.Add($x) } }
    $w
}
function New-ToolTextBox([string]$Text, [bool]$Multi, [double]$Height = 0) {
    $t = [Windows.Controls.TextBox]::new(); $t.Text = $Text; $t.Padding = New-Thickness 8 6 8 6; $t.FontSize = 13
    $t.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'BgBrush'); $t.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush')
    $t.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, 'LineBrush'); $t.SetResourceReference([Windows.Controls.TextBox]::CaretBrushProperty, 'FgBrush')
    if ($Multi) { $t.AcceptsReturn = $true; $t.TextWrapping = 'NoWrap'; $t.VerticalScrollBarVisibility = 'Auto'; $t.HorizontalScrollBarVisibility = 'Auto'; $t.FontFamily = [Windows.Media.FontFamily]::new('Consolas'); $t.Height = $(if ($Height) { $Height } else { 220 }) }
    $t
}
# Sélecteur de dossier moderne (IFileOpenDialog + FOS_PICKFOLDERS, celui de l'Explorateur) ; FolderBrowserDialog en secours
function Select-Folder([string]$Title, [string]$Start, $Owner) {
    if (-not $Owner) { $Owner = $Window }
    try {
        $h = [Windows.Interop.WindowInteropHelper]::new($Owner).Handle
        return [_OlivM.FolderPick]::Pick($h, $Title, $Start)
    } catch {
        Write-FileLog "Sélecteur de dossier moderne indisponible : $($_.Exception.Message)" 'WARN'
        if (-not $Sync.FormsLoaded) { Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $Sync.FormsLoaded = $true }
        $fb = [Windows.Forms.FolderBrowserDialog]::new(); $fb.Description = $Title; $fb.SelectedPath = $Start
        if ("$($fb.ShowDialog())" -eq 'OK') { return $fb.SelectedPath }
        return $null
    }
}
# ---------- Avancement réel des recherches en arrière-plan : étape publiée par le script (Set-JobStep) et, pendant une étape
# longue, dernière progression publiée par la commande elle-même (Write-Progress d'Install-Module, d'un module constructeur...).
# Étape sans mesure possible (recherche Windows Update : l'API ne donne aucune progression) : pourcentage du début d'étape.
function Get-JobProgress([string]$Key, [string]$Job) {
    $s = $Sync["${Key}Step"]
    if (-not $s) { return @{ Pct = 0; Text = 'préparation' } }
    $sub = [double]$s.Sub; $detail = ''
    if ($sub -lt 0 -and $Job -and $BgJobs[$Job]) {
        try {
            $pr = $BgJobs[$Job].PS.Streams.Progress
            if ($pr.Count -gt 400) { $pr.Clear() }
            elseif ($pr.Count) {
                $last = $pr[$pr.Count - 1]
                if ("$($last.RecordType)" -ne 'Completed' -and $last.PercentComplete -ge 0) {
                    $sub = [double]$last.PercentComplete
                    $detail = "$($last.StatusDescription)".Trim()
                }
            }
        } catch {}
    }
    $pct = [int][math]::Floor(100 * (($s.Step - 1) + $(if ($sub -ge 0) { [math]::Min([double]100, $sub) / 100 } else { 0 })) / $s.Steps)
    $t = '{0} (étape {1}/{2})' -f $s.Label, $s.Step, $s.Steps
    if ($detail -and $detail.Length -lt 60) { $t += "  ·  $detail" }
    @{ Pct = [math]::Min([double]99, $pct); Text = $t }
}
# Ligne d'état pleine largeur dans une carte (« Aucune mise à jour disponible »...) ; même vocabulaire pour Windows Update
# et le constructeur : « disponible » = proposée, pas encore installée
# 2.0 : état d'une carte (mises à jour Windows et constructeur, imprimantes) en bandeau : fond teinté, pastille d'icône
# (coche, alerte, erreur, horloge pour un état d'attente), phrase en gras (avant : simple ligne de texte colorée)
function Add-StateLine($Panel, [string]$Text, [string]$Brush) {
    $lv = $(switch ($Brush) { 'OkFgBrush' { @(0xE73E, 'OkBgBrush') } 'WarnFgBrush' { @(0xE7BA, 'WarnBgBrush') } 'ErrFgBrush' { @(0xEA39, 'ErrBgBrush') } default { @(0xE823, 'BgBrush') } })
    $b = [Windows.Controls.Border]::new(); $b.CornerRadius = [Windows.CornerRadius]::new(8); $b.Margin = New-Thickness 38 4 10 8; $b.Padding = New-Thickness 12 9 12 9
    $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $lv[1])
    $dp = [Windows.Controls.DockPanel]::new(); $b.Child = $dp
    $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char]$lv[0]; $ic.FontFamily = $FontIconUi; $ic.FontSize = 16; $ic.Margin = New-Thickness 0 1 10 0; $ic.VerticalAlignment = 'Top'
    $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $Brush); [void]$dp.Children.Add($ic)
    $t = New-Text $Text; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.VerticalAlignment = 'Center'
    $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $Brush); [void]$dp.Children.Add($t)
    [void]$Panel.Children.Add($b)
}
# libellé commun aux 2 cartes : 1 élément / tout / sélection
# même libellé partout, quel que soit le nombre de mises à jour : rien de coché = tout, sinon la sélection
function Get-InstallLabel([int]$Total, [int]$Checked) {
    if ($Checked) { "Installer la sélection ($Checked)" } else { "Installer tout ($Total)" }
}
# Retour visuel d'une copie : « Copié » / « Copiée » (ou échec) en couleur collé à une coche, pendant 3 s, puis contenu,
# infobulle, largeur et couleur d'origine du bouton rétablis. $Word : libellé accordé (ancien 3e paramètre = phrase ignorée)
$CopyFb = @{}
function Show-CopyFeedback($Btn, [bool]$Ok, [string]$Word = 'Copié') {
    if ($Word -notmatch '^Copi') { $Word = 'Copié' }
    $h = [Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($Btn)
    if (-not $CopyFb.ContainsKey($h)) { $CopyFb[$h] = @{ Content = $Btn.Content; Tip = $Btn.ToolTip; Width = $Btn.Width; Timer = $null } }
    $st = $CopyFb[$h]
    $Btn.ToolTip = $null; $Btn.Width = [double]::NaN
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'
    $tx = New-Text $(if ($Ok) { $Word } else { 'Échec de la copie' })
    $tx.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI'); $tx.FontSize = 12; $tx.FontWeight = [Windows.FontWeights]::SemiBold
    $tx.VerticalAlignment = 'Center'; $tx.Margin = New-Thickness 6 0 6 0
    $gl = New-Text ([string][char]$(if ($Ok) { 0xE73E } else { 0xE783 }))
    $gl.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $gl.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($gl); [void]$sp.Children.Add($tx)
    $Btn.Content = $sp
    $Btn.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $(if ($Ok) { 'OkFgBrush' } else { 'ErrFgBrush' }))
    if ($st.Timer) { $st.Timer.Stop() }
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromSeconds(3); $t.Tag = @{ Btn = $Btn; H = $h }
    $t.Add_Tick({
        param($s, $e)
        $s.Stop(); $b = $s.Tag.Btn; $o = $CopyFb[$s.Tag.H]; $CopyFb.Remove($s.Tag.H)
        if ($o) { $b.Content = $o.Content; $b.ToolTip = $o.Tip; $b.Width = $o.Width }
        $b.ClearValue([Windows.Controls.Control]::ForegroundProperty)
        if ($b.Uid -eq 'hover' -and -not $b.Tag.IsMouseOver) { $b.Visibility = 'Hidden' }
    })
    $st.Timer = $t; $t.Start()
}

# 2.0 b20 : champ de recherche des fenêtres, identique à celui des pages (cadre arrondi, loupe, texte d'aide, clic sur le
# cadre = saisie, cadre en couleur d'accent pendant la saisie) ; renvoie @{ Box; Text }
function New-FindBox([string]$Hint, [double]$Width) {
    $bx = [Windows.Controls.Border]::new(); $bx.Width = $Width; $bx.Height = 32; $bx.CornerRadius = [Windows.CornerRadius]::new(16); $bx.BorderThickness = New-Thickness 1.5 1.5 1.5 1.5
    $bx.Cursor = [Windows.Input.Cursors]::IBeam; $bx.VerticalAlignment = 'Center'
    $bx.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush'); $bx.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $g = [Windows.Controls.Grid]::new(); $bx.Child = $g
    foreach ($w in 'Auto', '*') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $ic = New-Text ([string][char]0xE721); $ic.FontFamily = $FontIconUi; $ic.FontSize = 12; $ic.Margin = New-Thickness 12 0 8 0; $ic.VerticalAlignment = 'Center'
    $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); [void]$g.Children.Add($ic)
    $tb = [Windows.Controls.TextBox]::new(); $tb.BorderThickness = New-Thickness 0 0 0 0; $tb.Background = [Windows.Media.Brushes]::Transparent; $tb.VerticalAlignment = 'Center'; $tb.Margin = New-Thickness 0 0 12 0
    $tb.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'FgBrush'); $tb.SetResourceReference([Windows.Controls.TextBox]::CaretBrushProperty, 'FgBrush')
    [Windows.Controls.Grid]::SetColumn($tb, 1); [void]$g.Children.Add($tb)
    $h = New-Text $Hint 'Muted'; $h.IsHitTestVisible = $false; $h.VerticalAlignment = 'Center'; $h.TextTrimming = 'CharacterEllipsis'; [Windows.Controls.Grid]::SetColumn($h, 1); [void]$g.Children.Add($h)
    $tb.Tag = @{ Hint = $h; Box = $bx }
    $tb.Add_TextChanged({ param($s, $e) $s.Tag.Hint.Visibility = $(if ($s.Text) { 'Collapsed' } else { 'Visible' }) })
    $tb.Add_GotKeyboardFocus({ param($s, $e) $s.Tag.Box.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush') })
    $tb.Add_LostKeyboardFocus({ param($s, $e) $s.Tag.Box.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush') })
    $bx.Tag = $tb; $bx.Add_MouseLeftButtonDown({ param($s, $e) [void]$s.Tag.Focus() })
    @{ Box = $bx; Text = $tb }
}
# 2.0 b21 : en-tête des fenêtres secondaires, comme les pages : titre 20 px, rôle en dessous (gris)
function New-WinHeader([string]$Title, [string]$Desc) {
    $h = [Windows.Controls.StackPanel]::new(); $h.Margin = New-Thickness 0 0 0 14
    $t = New-Text $Title; $t.FontSize = 20; $t.FontWeight = [Windows.FontWeights]::SemiBold; [void]$h.Children.Add($t)
    if ($Desc) { $d = New-Text $Desc 'Muted'; $d.TextWrapping = 'Wrap'; $d.Margin = New-Thickness 0 2 0 0; [void]$h.Children.Add($d) }
    $h
}