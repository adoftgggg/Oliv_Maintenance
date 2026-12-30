# Lectures lentes (modules CIM : Defender, pare-feu, partage SMB ; plusieurs secondes au 1er appel, interface figée
# 10 s à l'ouverture de Sécurité) faites à l'avance en arrière-plan au démarrage (Start-TweakPrefetch) ; valeur utilisée
# une seule fois (construction de la ligne), les relectures suivantes (après un changement) sont faites en direct.
$TwSlowPattern = 'Get-SmbServerConfiguration|Get-NetFirewallProfile|Get-MpPreference'
function Start-TweakPrefetch {
    $src = @{}
    foreach ($t in $Tweaks) { if ($t.Get -and $t.Get.ToString() -match $TwSlowPattern) { $src["$($t.Id)"] = $t.Get.ToString() } }
    if (-not $src.Count) { return }
    $Sync.TwPreSrc = $src; $Sync.TwCache = [hashtable]::Synchronized(@{}); $Sync.TwPreDone = $false
    Start-BgJob 'TwPrefetch' @'
foreach ($k in @($Sync.TwPreSrc.Keys)) { try { $Sync.TwCache[$k] = [bool](& ([scriptblock]::Create($Sync.TwPreSrc[$k]))) } catch { $null = $_ } }
$Sync.TwPreDone = $true
'@
}
# valeur lue à l'avance utilisée seulement pendant la construction des lignes ($TwUseCache, Add-TweakCard) : arrivée après,
# elle restait en cache et la 1re relecture après un changement renvoyait l'ancienne valeur (faux « Non appliqué »,
# mauvaise valeur écrite dans la référence)
$TwUseCache = $false
function Get-TweakState($Tw) {
    if ($TwUseCache -and $Sync.TwCache -and $Sync.TwCache.ContainsKey("$($Tw.Id)")) { $v = $Sync.TwCache["$($Tw.Id)"]; $Sync.TwCache.Remove("$($Tw.Id)"); return $v }
    if ($Tw.Get) { return [bool](& $Tw.Get) }
    $r = $Tw.Reg[0]
    if ($r.T -eq 'Key') { return (Test-RegKey $r.P) }
    $cur = Get-RegValue $r.P $r.N
    if ($null -eq $cur) { $cur = $r.D }
    $onv = if ($null -eq $r.On) { $r.D } else { $r.On }
    return ("$cur" -eq "$onv")
}
function Set-TweakState($Tw, [bool]$On) {
    if ($Tw.Set) { & $Tw.Set $On; return }
    foreach ($r in $Tw.Reg) {
        if ($r.T -eq 'Key') {
            if ($On) { Set-RegValue $r.P '' '' 'String' }
            else { Remove-RegKey $(if ($r.KillPath) { $r.KillPath } else { $r.P }) }
            continue
        }
        $v = if ($On) { $r.On } else { $r.Off }
        Set-RegValue $r.P $r.N $v $r.T
    }
}
function Get-TweakValue($Tw) {
    if ($Tw.Kind -eq 'Choice' -and $Tw.GetV) { return "$(& $Tw.GetV)" }
    if ($Tw.Kind -eq 'Choice') {
        $r = $Tw.Reg[0]
        $v = Get-RegValue $r.P $r.N
        if ($null -eq $v) { $v = $r.D }
        return $v
    }
    Get-TweakState $Tw
}
function Set-TweakValue($Tw, $Value) {
    if ($Tw.Kind -eq 'Choice' -and $Tw.SetV) { & $Tw.SetV $Value }
    elseif ($Tw.Kind -eq 'Choice') { $r = $Tw.Reg[0]; Set-RegValue $r.P $r.N ([int]$Value) $r.T }
    else { Set-TweakState $Tw ([bool]$Value) }
    if ($Tw.PostSet) { & $Tw.PostSet }
}
function Format-TweakValue($Tw, $Value) {
    if ($Tw.Kind -eq 'Choice') {
        $o = $Tw.Options | Where-Object { "$($_.V)" -eq "$Value" } | Select-Object -First 1
        if ($o) { return $o.L } else { return "valeur $Value" }
    }
    if ($Value) { 'activé' } else { 'désactivé' }
}
function Set-RowDisplay($R, $Value) {
    if ($R.Tweak.Kind -eq 'Choice') {
        # toutes les options « Masquée / Icône / Zone », celle en vigueur en gras, les autres en gris
        $R.Shown = "$Value"
        if ($R.DdText) {
            $R.DdText.Inlines.Clear(); $first = $true
            # plus de 3 options (DNS...) ou libellés longs (plan d'alimentation : plus de 30 caractères en tout) : valeur en
            # vigueur seule, liste complète dans le menu (2.0 : avec la barre latérale, la ligne coupait le libellé du réglage)
            $vis = @($R.Tweak.Options | Where-Object { -not $_.H -or "$($_.V)" -eq "$Value" })
            if ($vis.Count -gt 3 -or (($vis | ForEach-Object { "$($_.L)".Length } | Measure-Object -Sum).Sum -gt 30)) {
                $o = @($vis | Where-Object { "$($_.V)" -eq "$Value" })[0]
                $run = [Windows.Documents.Run]::new($(if ($o) { "$($o.L)" } else { "valeur $Value" })); $run.FontWeight = [Windows.FontWeights]::SemiBold
                $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'FgBrush'); $R.DdText.Inlines.Add($run)
                return
            }
            foreach ($o in $R.Tweak.Options) {
                # option masquée (H) : affichée seulement si c'est la valeur en vigueur
                if ($o.H -and "$($o.V)" -ne "$Value") { continue }
                if (-not $first) {
                    $sp = [Windows.Documents.Run]::new('  /  ')
                    $sp.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'LineBrush')
                    $R.DdText.Inlines.Add($sp)
                }
                $run = [Windows.Documents.Run]::new("$($o.L)")
                if ("$($o.V)" -eq "$Value") {
                    $run.FontWeight = [Windows.FontWeights]::SemiBold
                    $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'FgBrush')
                }
                else { $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'MutedBrush') }
                $R.DdText.Inlines.Add($run); $first = $false
            }
        }
    } else { $R.Toggle.IsChecked = [bool]$Value }
}
# menu des options d'un réglage à choix : fenêtre flottante aux couleurs de l'application (coins arrondis, ombre),
# alignée sur le bord droit de l'icône ; option en vigueur cochée ; clic = option retenue (à appliquer)
function Show-ChoiceMenu($Btn) {
    $r = $Btn.DataContext
    $pop = [Windows.Controls.Primitives.Popup]::new(); $pop.StaysOpen = $false; $pop.AllowsTransparency = $true; $pop.PopupAnimation = 'Fade'
    $pop.PlacementTarget = $Btn; $pop.Placement = 'Bottom'; $pop.VerticalOffset = 4
    $bd = [Windows.Controls.Border]::new()
    $bd.CornerRadius = [Windows.CornerRadius]::new(8)
    # zoom général (revue 1.20.16, C-07) : fenêtre flottante hors de la transformation de la fenêtre
    $bd.SetResourceReference([Windows.FrameworkElement]::LayoutTransformProperty, 'UiMenuZoom')
    $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.Padding = New-Thickness 4 4 4 4
    $bd.Margin = New-Thickness 0 0 12 12
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush')
    $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $sh = [Windows.Media.Effects.DropShadowEffect]::new(); $sh.BlurRadius = 16; $sh.ShadowDepth = 3; $sh.Opacity = 0.25; $bd.Effect = $sh
    $bd.MinWidth = 170
    # police explicite : une fenêtre flottante n'hérite pas de la police de la fenêtre (sinon police d'icônes du bouton)
    $bd.SetValue([Windows.Documents.TextElement]::FontFamilyProperty, [Windows.Media.FontFamily]::new('Segoe UI'))
    $bd.SetValue([Windows.Documents.TextElement]::FontSizeProperty, [double]13)
    $list = [Windows.Controls.StackPanel]::new(); $bd.Child = $list; $sel = $null
    foreach ($o in $r.Tweak.Options) {
        if ($o.H) { continue }
        $on = "$($o.V)" -eq "$($r.Shown)"
        $g = [Windows.Controls.StackPanel]::new(); $g.Orientation = 'Horizontal'
        $ck = New-Text $(if ($on) { [string][char]0xE73E } else { '' })
        $ck.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets')
        $ck.FontSize = 12
        $ck.Width = 22
        $ck.VerticalAlignment = 'Center'
        $ck.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
        $tx = New-Text "$($o.L)"
        $tx.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI')
        $tx.VerticalAlignment = 'Center'
        if ($on) { $tx.FontWeight = [Windows.FontWeights]::SemiBold }
        [void]$g.Children.Add($ck); [void]$g.Children.Add($tx)
        $it = New-PlainButton $g { param($s, $e) $t = $s.Tag; $t.Pop.IsOpen = $false; [void]$t.Btn.Focus(); Set-RowDisplay $t.Row $t.V; Set-Staged $t.Row $t.V } @{ Row = $r; V = $o.V; Pop = $pop; Btn = $Btn } ("$($o.L)" + $(if ($on) { ', choix en cours' } else { '' })) 'MenuPickBtn'
        [void]$list.Children.Add($it); if ($on) { $sel = $it }
    }
    $pop.Child = $bd
    # bord droit du menu sur le bord droit de l'icône
    $bd.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
    $pop.HorizontalOffset = $Btn.ActualWidth - ($bd.DesiredSize.Width - 12)
    $pop.IsOpen = $true
    Enable-MenuKey $pop $list $Btn $sel
}

$GpState = @{ Started = $false }
$GpRows = [Collections.ArrayList]::new()
# Notification de l'Explorateur après des réglages d'effet immédiat : demandée par chaque réglage, envoyée une seule fois
# quand le fil d'interface a fini la série en cours (BeginInvoke à priorité Background : après la boucle d'« Appliquer la
# sélection », d'une restauration ou d'un instantané), et diffusée hors du fil d'interface (_OlivM.Shell, fil du pool .NET).
# Avant : 3 diffusions et un rafraîchissement par réglage, sur le fil d'interface (jusqu'à 1 s par fenêtre lente, Bureau
# redessiné à chaque réglage).
$ShellNotify = @{ Due = $false }
function Request-ShellNotify {
    if ($ShellNotify.Due) { return }
    $ShellNotify.Due = $true
    [void]$Window.Dispatcher.BeginInvoke([Action]{ Send-ShellNotify }, [Windows.Threading.DispatcherPriority]::Background)
}
function Send-ShellNotify {
    $ShellNotify.Due = $false
    try { [_OlivM.Shell]::NotifyShellChangeAsync([string[]]@('TraySettings', 'ImmersiveColorSet', 'Policy'), $true) } catch { Write-Ignored 'Notification du changement de réglage' $_ }
}
# effet propre à la valeur appliquée, posé par le SetV d'un réglage (UAC réactivé après « Réduit » : redémarrage requis,
# alors que ses autres changements sont immédiats) ; relevé par Invoke-TweakChange pour ce seul changement
$TweakFx = @{ Effect = $null }
# Référence des réglages (81z) écrite une seule fois par changement ou par série, avec les valeurs qui viennent d'être lues :
# Depth > 0 pendant une série, Vals = identifiant > valeur à enregistrer. Avant : à chaque réglage d'une série, valeur relue une
# 2e fois (plusieurs secondes pour Defender ou le pare-feu) et fichier entier relu puis réécrit
$TweakBatch = @{ Depth = 0; Vals = @{} }
function Save-TweakBatchReference {
    if ($TweakBatch.Depth -gt 0 -or -not $TweakBatch.Vals.Count) { return }
    $v = $TweakBatch.Vals; $TweakBatch.Vals = @{}
    try { Update-TweakReference @($v.Keys) $v } catch { Write-Ignored 'Réglages de référence' $_ }
}
# série de réglages ({ R = ligne ; V = valeur voulue }) : valeurs relevées à l'appel (l'appliquer vide la sélection de la ligne),
# référence écrite en fin de série. Ligne déjà passée à la valeur voulue par un réglage lié : pas réappliquée.
# -NoReference : l'appelant enregistre la référence lui-même
function Invoke-TweakBatch($Diff, [switch]$NoReference) {
    $TweakBatch.Depth++
    foreach ($d in @($Diff)) { $d.R.FromLink = $false }
    try {
        foreach ($d in @($Diff)) {
            if ("$($d.R.Current)" -eq "$($d.V)" -and $d.R.FromLink) { $d.R.Staged = $null; $d.R.LastResult = 'ok'; continue }
            Invoke-TweakChange $d.R $d.V
        }
    } finally {
        $TweakBatch.Depth--
        if ($NoReference) { $TweakBatch.Vals = @{} }
        Save-TweakBatchReference
    }
}
# réglages liés à celui qui vient de changer (champ Linked du catalogue) : relus et terminés comme un changement voulu (Journal,
# pastille, référence). Avant : couper la mise en veille prolongée coupait aussi le démarrage rapide, sa ligne restait
# « activé » et le lancement suivant l'annonçait « modifié hors de l'application ». Sélection en attente de la ligne gardée si
# elle diffère encore de la nouvelle valeur
function Update-LinkedRow($R) {
    foreach ($id in @($R.Tweak.Linked | Where-Object { $_ })) {
        foreach ($x in @($TweakRows | Where-Object { $_.Tweak -and "$($_.Tweak.Id)" -eq $id })) {
            try {
                $v = Get-TweakValue $x.Tweak
                if ("$v" -eq "$($x.Current)") { continue }
                $want = $x.Staged; $x.Staged = $null; $x.FxOnce = 'I'; $x.FromLink = $true
                Complete-TweakChange $x $v $v
                if ($null -ne $want -and "$want" -ne "$v") { $x.Staged = $want; Set-RowDisplay $x $want; Set-Badge $x 'staged' }
            } catch { Write-Ignored "Réglage lié « $id »" $_ }
        }
    }
}
function Complete-TweakChange($R, $Want, $Now) {
    $TweakBatch.Depth++
    try { Complete-TweakChangeCore $R $Want $Now } finally { $TweakBatch.Depth--; Save-TweakBatchReference }
}
function Complete-TweakChangeCore($R, $Want, $Now) {
    $tw = $R.Tweak
    $R.Current = $Now
    $eff = $(if ($R.FxOnce -and $EffectInfo.ContainsKey("$($R.FxOnce)")) { "$($R.FxOnce)" } else { $R.Effect }); $R.FxOnce = $null
    # réglages de l'Explorateur et du menu Démarrer pris en compte tout de suite : notification de changement diffusée
    # (barre des tâches, menu Démarrer, recherche) puis fenêtres de l'Explorateur rafraîchies, comme le fait Paramètres ;
    # une seule fois pour toute la série (Request-ShellNotify)
    if ($R.Effect -in 'I', 'E') { Request-ShellNotify }
    Set-RowDisplay $R $Now
    if ("$Now" -ne "$Want") {
        Write-UiLog ('{0} : écrit mais relu « {1} » (stratégie de groupe prioritaire ?)' -f $tw.Label, (Format-TweakValue $tw $Now)) 'WARN'
        Set-Badge $R 'warn'; $R.LastResult = 'warn'
    } else {
        $R.LastResult = 'ok'
        $fx = $EffectInfo[$eff].Idle; $fx = $fx.Substring(0, 1).ToLower() + $fx.Substring(1)
        Write-UiLog ('{0} : {1} - {2}' -f $tw.Label, (Format-TweakValue $tw $Now), $fx) 'OK'
        Add-SessionEvent 'Réglages' $tw.Label ('{0} > {1}' -f (Format-TweakValue $tw $R.Orig), (Format-TweakValue $tw $Now)) 'ok' $fx
        if ("$Now" -eq "$($R.Orig)") { $R.Pending = $null; Set-Badge $R 'idle'; Remove-PendingRecord $R.Key }
        elseif ($EffectInfo[$eff].Pending) {
            $R.Pending = $eff
            Set-Badge $R 'pending'
            Add-PendingRecord $R.Key $eff $tw.Label $R.Orig
        }
        else { $R.Pending = $null; Set-Badge $R 'ok' }
    }
    # nouvelle référence des réglages (comparaison de la prochaine ouverture, 81z-surveillance-reglages.ps1)
    if ($null -ne $Now) { $TweakBatch.Vals["$($tw.Id)"] = $Now }
    Update-LinkedRow $R
    # réglage porté par un service (Windows Search, télémétrie...) : liste des services à relire à sa prochaine ouverture
    if ("$($tw.Set)" -match '(?i)Service\b|sc\.exe') { $SvcUI.Fresh = $false }
    # bilan des recommandations recalculé (avant : resté sur l'ancienne valeur pour un réglage de stratégie locale, terminé
    # plus tard par Update-GpRow)
    try { Request-RecSummary } catch { Write-Ignored 'Bilan des réglages' $_ }
}
# service de Microsoft Defender arrêté (0x800106BA : autre antivirus installé depuis l'ouverture, service désactivé)
function Test-DefenderOff([string]$Message) { $Message -match '(?i)800106ba' }
function Invoke-TweakChange($R, $Want) {
    Write-PerfMark 'tweak' "$($R.Tweak.Id)"; Write-PerfIdle 'tweak-idle' "$($R.Tweak.Id)"
    $tw = $R.Tweak
    # serveurs DNS : appliqués en arrière-plan, état « en cours » sur la ligne et bandeau d'activité, fin dans $BgJobDone['Dns']
    # résultat lu par les restaurations groupées (rétablir, instantané, usine, import) : ok, warn (relu différent), wait
    # (stratégie de groupe ou DNS en cours), error
    $R.LastResult = 'wait'
    if ($tw.Id -eq 'DnsProvider') {
        # changement déjà en cours : demande refusée sans toucher à la ligne suivie ni au bandeau (avant : ligne perdue,
        # pastille « Erreur » même si le 1er changement réussissait)
        if (Test-JobPending 'Dns') { $R.Staged = $null; Set-RowDisplay $R $R.Current; Show-Info 'Un changement des serveurs DNS est déjà en cours ou en file d''attente : attendre sa fin avant d''en demander un autre.'; Update-PendingBar; return }
        try { $R.Staged = $null; $DnsUI.Row = $R; Set-Badge $R 'wait'; Set-DnsProvider "$Want" }
        catch { $DnsUI.Row = $null; $R.LastResult = 'error'; Write-UiLog ('{0} : {1}' -f $tw.Label, $_.Exception.Message) 'ERROR'; Set-Badge $R 'error'; Remove-BgActivity 'Dns' }
        Update-PendingBar; return
    }
    try {
        $GpState.Started = $false; $GpState.Batch = [guid]::NewGuid().ToString('N')
        $TweakFx.Effect = $null
        try { Set-TweakValue $tw $Want } finally { $GpState.Batch = $null }
        $R.FxOnce = $TweakFx.Effect; $TweakFx.Effect = $null
        $now = Get-TweakValue $tw
        $R.Staged = $null
        if ($GpState.Started -and "$now" -ne "$Want") {
            # stratégie locale : gpupdate tourne en arrière-plan, la valeur est relue par le minuteur (Update-GpRow)
            $R.GpWant = $Want; $R.GpUntil = [DateTime]::Now.AddSeconds(120)
            if (-not $GpRows.Contains($R)) { [void]$GpRows.Add($R) }
            Set-Badge $R 'wait'
        } else { Complete-TweakChange $R $Want $now }
    } catch {
        # Defender arrêté : réglage sans objet sur ce poste, plus proposé pendant la session (avant : erreur à chaque optimisation)
        $off = $tw.Need -eq 'Defender' -and (Test-DefenderOff $_.Exception.Message)
        if ($off) {
            $R.LastResult = 'warn'; $R.Enabled = $false; $NeedCache['Defender'] = $false
            Write-UiLog ('{0} : non modifié, Microsoft Defender n''est pas actif sur ce poste (autre antivirus ou service arrêté).' -f $tw.Label) 'WARN'
        } else {
            $R.LastResult = 'error'
            Write-UiLog ('{0} : {1}' -f $tw.Label, $_.Exception.Message) 'ERROR'
        }
        $R.Staged = $null
        try { $R.Current = Get-TweakValue $tw; Set-RowDisplay $R $R.Current } catch { Write-Ignored "Lecture du réglage « $($tw.Label) »" $_ }
        Set-Badge $R $(if ($off) { 'warn' } else { 'error' })
    }
    Update-PendingBar
}
# changements groupés : bilan au Journal (réussis, en échec avec leur nom) ; renvoie les lignes en échec ou relues différentes
function Write-TweakBatchResult($Diff, [string]$What) {
    $bad = @($Diff | Where-Object { $_.R.LastResult -in 'error', 'warn' })
    $ok = @($Diff).Count - $bad.Count
    if ($bad.Count) {
        Write-UiLog ('{0} : {1} {2}, {3} en échec ou non pris en compte ({4}).' -f $What, $ok, (Get-Plural $ok 'réglage appliqué' 'réglages appliqués'), $bad.Count, ((@($bad | ForEach-Object { $_.R.Tweak.Label })) -join ', ')) 'WARN'
    } else { Write-UiLog ('{0} : {1} {2}.' -f $What, $ok, (Get-Plural $ok 'réglage appliqué' 'réglages appliqués')) 'OK' }
    , $bad
}
function Update-GpRow {
    foreach ($r in @($GpRows)) {
        $now = try { Get-TweakValue $r.Tweak } catch { $null }
        if ("$now" -eq "$($r.GpWant)" -or [DateTime]::Now -gt $r.GpUntil) { $GpRows.Remove($r); Complete-TweakChange $r $r.GpWant $now }
    }
    Update-PendingBar
}

function Set-Staged($R, $Want) {
    if ("$Want" -eq "$($R.Current)") {
        $R.Staged = $null
        Set-Badge $R $(if ($R.BadgeState) { $R.BadgeState } else { 'idle' })
    } else {
        $R.Staged = $Want
        Set-Badge $R 'staged'
    }
    # pastille de la ligne cliquée tout de suite ; bilan de l'onglet et des autres lignes regroupé (Request-RecSummary)
    try { Update-RowMeta $R } catch { Write-Ignored 'Ligne de réglage' $_ }
    # sélection groupée (recommandations) : compteurs recalculés une seule fois à la fin (revue 1.20.16, P-05 : avant, un
    # recomptage de toutes les lignes par réglage sélectionné)
    if (-not $script:StageBatch) { Update-ApplyButton }
}
$StageBatch = $false
function Get-StagedRow { @(@($TweakRows) + @($StartupRows) | Where-Object { $null -ne $_.Staged }) }
# Pied de page affiché seulement s'il sert : sélection à appliquer (onglets de réglages et Maintenance), tâche en cours,
# ou résultat de la dernière tâche (fermable). Appliquer : sélection présente hors traitement ; Interrompre : pendant un traitement.
# activité affichée dans le pied de page : une seule. Action de la file en cours ($Job) d'abord ; rien si une tâche a déjà sa
# barre ($Run) ; sinon la première de la liste (chiffrement BitLocker en dernier : fait par Windows, pendant des heures)
function Select-FooterActivity([string[]]$Keys, [bool]$Run, [string]$Job) {
    if ($Job -and $Keys -contains $Job) { return $Job }
    if ($Run) { return '' }
    $o = 'Queue', 'UpdDl', 'WuSearch', 'OemSearch'
    foreach ($k in @($o) + @($Keys | Where-Object { $_ -and $_ -notin $o -and $_ -ne 'BitLocker' }) + 'BitLocker') { if ($Keys -contains $k) { return $k } }
    ''
}
function Update-Footer {
    if (-not $Ui.Footer) { return }
    # installation constructeur (hors worker) : même pied de page qu'une tâche, avancement au même endroit
    $oem = [bool]$Sync.OemInstalling -and -not $Sync.Running
    # entre deux actions de la file : pied de page gardé (il disparaissait un instant)
    $job = Get-RunJob; $nq = $RunQueue.Count
    $run = [bool]$Sync.Running -or $oem -or ($nq -and -not $job -and -not (Test-QueueBlocked $Sync.RebootAt ([DateTime]::Now)))
    # sélection présente : bouton Appliquer gardé pendant une tâche (réglages appliqués tout de suite, nettoyage et
    # désinstallation mis en file d'attente ; avant : bouton masqué, rien ne pouvait être ajouté à la file)
    # 2.0 b36 : seulement là où se prépare une sélection (réglages, Maintenance) ; avant : « Appliquer la sélection (3) »
    # aussi sur Applications, Services, Réseau..., sans rapport avec la page
    $sel = [int]$Sync.SelCount -gt 0 -and $Sync.CurPage -in 'Perf', 'Perso', 'Secu', 'Maint'
    $set = { param($el, [bool]$on) $v = $(if ($on) { 'Visible' } else { 'Collapsed' }); if ("$($el.Visibility)" -ne $v) { $el.Visibility = $v } }
    # onglets de réglages : pied de page toujours là (« Appliquer la sélection » et ce qui attend), même sans sélection
    $rec = $Sync.CurPage -in 'Perf', 'Perso', 'Secu'
    # opérations en arrière-plan (95-activites) : pied de page affiché sur tous les onglets tant qu'il y en a, une seule ligne
    $show = Select-FooterActivity @($Activities.Keys) $run $job; $act = [bool]$show
    foreach ($k in @($Activities.Keys)) { & $set $Activities[$k].Row ($k -eq $show) }
    if ($job -and $act) { $jt = (Get-ChainPrefix) + $Activities[$show].Raw; if ($Activities[$show].Text.Text -ne $jt) { $Activities[$show].Text.Text = $jt } }
    # entre deux actions : la suivante est annoncée (avant : texte d'une action précédente)
    if ($nq -and -not $job -and -not $Sync.Running -and -not $oem -and -not $Sync.OemRunning) { $Ui.StatusText.Text = "Suite : $($RunQueue[0].Label)..."; $Ui.ProgressBar.IsIndeterminate = $true }
    $hid = $Activities.Count - [int]$act
    & $set $Ui.Footer ($run -or $sel -or $rec -or $act)
    & $set $Ui.QueueBtn (($nq -and $show -ne 'Queue') -or $hid -gt 0)
    $qt = $(if ($nq) { "File d'attente ($nq)" } else { "En cours ($($hid + 1))" }); if ("$($Ui.QueueBtn.Content)" -ne $qt) { $Ui.QueueBtn.Content = $qt }
    & $set $Ui.RunBtn ($sel -or ($rec -and -not $run))
    # Interrompre : tâches du worker seulement (une installation constructeur, BIOS compris, ne s'interrompt pas)
    & $set $Ui.StopBtn ([bool]$Sync.Running)
    & $set $Ui.AutoReboot ($run -and [bool]$Sync.RebootPossible)
    & $set $Ui.FooterStatus $run
    # 2.0 b13 (maquette) : sur les onglets de réglages, ce qui attend « Appliquer » écrit à côté du bouton, et « Annuler les
    # changements » quand il y en a (avant : bouton grisé seul, sans dire comment préparer un changement)
    $hint = $rec -and -not $run
    # 2.0 b36 : réglages seulement (avant : cases du nettoyage comptées comme « changements », et décochées par « Annuler
    # les changements ») ; cases du nettoyage cochées signalées à part, puisque « Appliquer la sélection » les lance aussi
    $nSt = [int]$Sync.SelStaged; $nCl = [int]$Sync.SelClean
    & $set $Ui.SelHint $hint; & $set $Ui.UndoSelBtn ($hint -and $nSt -gt 0)
    if ($hint) {
        $n = $nSt
        $ht = Format-SelHint $nSt $nCl
        if ($Ui.SelHint.Text -ne $ht) { $Ui.SelHint.Text = $ht; $Ui.SelHint.FontWeight = $(if ($n) { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal }); $Ui.SelHint.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($n) { 'WarnFgBrush' } else { 'MutedBrush' })) }
    }
    $m = New-Thickness $(if ($sel -or $rec) { 0 } else { 14 }) 10 8 10
    if ("$($Ui.StopBtn.Margin)" -ne "$m") { $Ui.StopBtn.Margin = $m }
    # sans bouton à gauche : même marge que le contenu des pages
    $sm = New-Thickness $(if ($sel -or $run -or $rec) { 10 } else { 20 }) 12 16 12
    if ("$($Ui.FooterStatus.Margin)" -ne "$sm") { $Ui.FooterStatus.Margin = $sm }
    # pendant une tâche : barre cliquable (ouvre la fenêtre Logiciels ou l'onglet Journal, voir 87c-logiciels-actions.ps1)
    $soft = $run -and $Sync.Selected -contains 'SoftUpgrade'
    $tip = $(if ($soft) { 'Afficher la mise à jour des logiciels' } elseif ($run -and (Test-RepairRun)) { 'Suivre l''avancement' } elseif ($run) { 'Afficher le détail dans le Journal' } else { $null })
    if ("$($Ui.FooterStatus.ToolTip)" -ne "$tip") {
        $Ui.FooterStatus.ToolTip = $tip
        $Ui.FooterStatus.Cursor = $(if ($run) { [Windows.Input.Cursors]::Hand } else { $null })
        $Ui.FooterStatus.Background = [Windows.Media.Brushes]::Transparent
    }
}
# texte du pied des onglets de réglages : réglages préparés, puis nettoyage coché (lancé aussi par « Appliquer la sélection »)
function Format-SelHint([int]$Staged, [int]$Clean) {
    $t = $(if ($Staged) { '{0} {1} · les réglages d''avant sont gardés en instantané' -f $Staged, (Get-Plural $Staged 'changement à appliquer' 'changements à appliquer') } else { 'Aucun changement en attente · cliquer un interrupteur pour préparer un changement' })
    if ($Clean) { $t += ' · + {0} {1} du nettoyage (Maintenance)' -f $Clean, (Get-Plural $Clean 'élément coché' 'éléments cochés') }
    $t
}
function Update-ApplyButton {
    $nStaged = @(Get-StagedRow).Count
    $nClean  = 0
    if ($CleanUI -and $CleanUI.Count) { $nClean = @(Get-CleanSelection).Count }
    $n = $nStaged + $nClean
    # libellé selon le contenu : uniquement du nettoyage -> Nettoyer ; sinon Appliquer
    $verb = $(if ($nClean -and -not $nStaged) { 'Nettoyer' } else { 'Appliquer' })
    $lbl = $(if ($Resp.Short) { $verb } else { "$verb la sélection" })
    $Ui.RunBtn.Content = $(if ($n) { "$lbl ($n)" } else { $lbl })
    # pendant une tâche : réglages appliqués tout de suite, nettoyage mis en file d'attente
    $Ui.RunBtn.IsEnabled  = $n -gt 0
    $Sync.SelCount = $n; $Sync.SelStaged = $nStaged; $Sync.SelClean = $nClean
    try { Update-TabBadge } catch { Write-Ignored 'Compteurs des onglets' $_ }
    Request-RecSummary
    Update-Footer
}

$TweakRows   = [System.Collections.ArrayList]::new()
$StartupRows = [System.Collections.ArrayList]::new()

$ToggleClick = { param($s, $e) Set-Staged $s.DataContext ([bool]$s.IsChecked) }

function Get-SortedByLabel($Items, [string]$Prop = 'Label') {
    @($Items | Sort-Object -Culture 'fr-FR' -Property { "$($_.$Prop)" -replace '^[^\p{L}\p{N}]+', '' })
}
# Présence du matériel / de la fonction avant d'afficher une option (une seule détection par session) :
# Laptop (châssis portable ou capot), Hibernate (état S4 pris en charge), Camera, CopilotPlus (NPU présent), Widgets, Notepad.
# Les détections lentes sont faites en arrière-plan dès le démarrage, sans requête en double : matériel par la passe
# initiale de l'Accueil ($InfoScript : LaptopCim, Camera, CopilotPlus dans $Sync.NeedPre), Widgets et Bloc-notes par la
# lecture des applications installées ($AppxScanScript, $Sync.AppxScan). Test-Need ne refait une détection au premier plan
# que si le résultat n'est pas encore arrivé.
$NeedAppx = @{ Widgets = 'MicrosoftWindows.Client.WebExperience'; Notepad = 'Microsoft.WindowsNotepad'; Paint = 'Microsoft.Paint' }
function Get-NeedPre([string]$Key) {
    if ($NeedAppx.ContainsKey($Key)) {
        $a = $Sync.AppxScan
        if ($a -and -not $a.Error) { return [bool](@($a.Inst) -contains $NeedAppx[$Key]) }
        return $null
    }
    $p = $Sync.NeedPre; if ($p -and $p.ContainsKey($Key)) { [bool]$p[$Key] } else { $null }
}
function Test-NeedPreReady { [bool]($Sync.InfoBaseDone -and $Sync.AppxScan) }
# portable : capot (lecture native instantanée), sinon type de châssis (WMI, détection d'arrière-plan si déjà arrivée)
function Test-IsLaptop {
    if ($null -eq $script:IsLaptopCache) {
        $v = $false
        $pc = Get-PowerCapability; if ($pc -and $pc.Lid) { $v = $true }
        if (-not $v) {
            $pre = Get-NeedPre 'LaptopCim'
            if ($null -ne $pre) { $v = $pre }
            else {
                try {
                    $mob = [int](Get-CimInstance Win32_ComputerSystem -Property PCSystemType -ErrorAction Stop).PCSystemType -eq 2
                    $ch = @((Get-CimInstance Win32_SystemEnclosure -Property ChassisTypes -ErrorAction SilentlyContinue).ChassisTypes)
                    $v = $mob -or @($ch | Where-Object { [int]$_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }).Count -gt 0
                } catch { Write-Ignored 'Détection du type de poste' $_ }
            }
        }
        $script:IsLaptopCache = $v
    }
    $script:IsLaptopCache
}
$NeedCache = @{}
function Test-Need([string]$Need) {
    if (-not $Need) { return $true }
    # plusieurs conditions « A|B » : toutes requises
    if ($Need -like '*|*') { foreach ($n in $Need -split '\|') { if (-not (Test-Need $n)) { return $false } }; return $true }
    if ($NeedCache.ContainsKey($Need)) { return $NeedCache[$Need] }
    $v = $true
    try {
        switch ($Need) {
            'Laptop' { $v = Test-IsLaptop }
            'Hibernate' { $c = Get-PowerCapability; $v = $(if ($c) { $c.S4 } else { $true }) }
            # veille moderne (S0, AoAc) : Windows ne prévoit que le plan Équilibré
            'ClassicPower' { $c = Get-PowerCapability; $v = $(if ($c) { -not $c.AoAc } else { $true }) }
            'Hags' { $h = [_OlivM.Gpu]::HwSch(); $v = $h -ge 0 -and ($h -band 1) -ne 0 }
            # signature SMB : exigée par défaut depuis Windows 11 24H2 (build 26100), réglage utile avant
            'OldSmb' { $v = $Build -lt 26100 }
            'NotHome' { $v = "$(Get-RegValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID')" -notlike 'Core*' }
            # stratégies honorées seulement en Entreprise / Éducation (SettingsAgent, DisableSettingsAgent : Pro exclu par Microsoft)
            'Entreprise' { $v = "$(Get-RegValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID')" -match '(?i)^(Enterprise|Education|IoTEnterprise)' }
            # Defender actif (ni passif ni désactivé au profit d'un autre antivirus) : réglages Defender utiles
            'Defender' { $pre = Get-NeedPre 'Defender'; $v = $(if ($null -ne $pre) { $pre } else { "$((Get-MpComputerStatus -ErrorAction Stop).AMRunningMode)" -eq 'Normal' }) }
            # version cible : éditions Pro / Entreprise / Éducation (pas Famille = Core*), version affichée lisible (24H2...)
            'TargetRelease' { $v = "$(Get-RegValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'EditionID')" -notlike 'Core*' -and "$WinDisplayVer" -match '^\d{2}H\d$' }
            default {
                $pre = Get-NeedPre $Need
                if ($null -ne $pre) { $v = $pre }
                else {
                    switch ($Need) {
                        'Camera' { $v = @(Get-CimInstance Win32_PnPEntity -Filter "PNPClass='Camera' OR PNPClass='Image'" -ErrorAction Stop | Where-Object { "$($_.Status)" -eq 'OK' -and ($_.PNPClass -eq 'Camera' -or "$($_.Service)" -match '^(usbvideo|uvc)') }).Count -gt 0 }
                        'CopilotPlus' { $v = @(Get-CimInstance Win32_PnPEntity -Filter "PNPClass='ComputeAccelerator'" -ErrorAction Stop).Count -gt 0 }
                        'Widgets' { $v = @(Get-AppxPackage -AllUsers -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction Stop).Count -gt 0 }
                        'Notepad' { $v = @(Get-AppxPackage -AllUsers -Name 'Microsoft.WindowsNotepad' -ErrorAction Stop).Count -gt 0 }
                        'Paint' { $v = @(Get-AppxPackage -AllUsers -Name 'Microsoft.Paint' -ErrorAction Stop).Count -gt 0 }
                    }
                }
            }
        }
    } catch {
        # détection impossible : réglage affiché, sauf Defender (exception = antivirus tiers ou service arrêté, réglages sans effet)
        Write-Ignored "Détection préalable ($Need)" $_; $v = $Need -ne 'Defender'
    }
    $NeedCache[$Need] = [bool]$v
    [bool]$v
}
# mise en veille prolongée active (démarrage rapide et veille prolongée) : HibernateEnabled, sinon HibernateEnabledDefault
# (installation où powercfg n'a jamais réglé la veille prolongée), sinon active (défaut de Windows quand S4 est pris en charge)
function Test-HibernateOn($Value, $Default) {
    if ($null -ne $Value) { return [int]$Value -ne 0 }
    if ($null -ne $Default) { return [int]$Default -ne 0 }
    $true
}
# GetPwrCapabilities (powrprof) : SYSTEM_POWER_CAPABILITIES, octets 0..7 = bouton, veille, capot, S1..S5, octet 20 = AoAc
# (veille moderne) : 20 champs BOOLEAN d'un octet avant lui
function Get-PowerCapability {
    try {
        $buf = [Runtime.InteropServices.Marshal]::AllocHGlobal(256)
        try {
            if ([_OlivM.Pwr]::GetPwrCapabilities($buf) -eq 0) { return $null }
            @{ Lid = [Runtime.InteropServices.Marshal]::ReadByte($buf, 2) -ne 0; S3 = [Runtime.InteropServices.Marshal]::ReadByte($buf, 5) -ne 0; S4 = [Runtime.InteropServices.Marshal]::ReadByte($buf, 6) -ne 0; AoAc = [Runtime.InteropServices.Marshal]::ReadByte($buf, 20) -ne 0 }
        } finally { [Runtime.InteropServices.Marshal]::FreeHGlobal($buf) }
    } catch { $null }
}
# réglage (Leftover) dont la condition n'est pas remplie mais dont une valeur est écrite dans le registre : N-04, recherche
# agentique des Paramètres (DisableSettingsAgent) posée par une version précédente sur un PC Copilot+ en édition Pro, qui
# l'ignore ; sans cette ligne, la valeur ne pouvait plus être retirée
function Test-TweakLeftover($Tw) {
    if (-not $Tw.Leftover -or (Test-Need $Tw.Need)) { return $false }
    foreach ($x in @($Tw.Reg)) { if ($x -and $null -ne (Get-RegValue $x.P $x.N)) { return $true } }
    $false
}
function Add-TweakCard([string]$Page, $LeftPanel, $RightPanel, [string[]]$RightGroups, [string]$OnlyGroup) {
    $script:TwUseCache = $true
    try { Add-TweakCardCore $Page $LeftPanel $RightPanel $RightGroups $OnlyGroup } finally { $script:TwUseCache = $false }
}
# ---------- Assistants et moteurs d'IA installés sur le poste (carte Intelligence artificielle, lecture seule) : programmes
# installés (Uninstall machine 64 / 32 bits et compte de la session) et applications du Store du profil (dossiers
# AppData\Local\Packages, sans Get-AppxPackage : instantané). Moteurs locaux (modèles exécutés sur le poste) signalés.
$LocalAiCatalog = @(
    @{ N = 'Claude (Anthropic)'; P = '(?i)^(claude|anthropic)'; Local = $false }
    @{ N = 'ChatGPT (OpenAI)'; P = '(?i)chatgpt|^openai'; Local = $false }
    @{ N = 'Copilot (Microsoft)'; P = '(?i)^microsoft\.copilot|^copilot$'; Local = $false }
    @{ N = 'Gemini (Google)'; P = '(?i)gemini'; Local = $false }
    @{ N = 'Perplexity'; P = '(?i)perplexity'; Local = $false }
    @{ N = 'Le Chat (Mistral AI)'; P = '(?i)mistral|^le chat'; Local = $false }
    @{ N = 'DeepSeek'; P = '(?i)deepseek'; Local = $false }
    @{ N = 'Grok (xAI)'; P = '(?i)^grok'; Local = $false }
    @{ N = 'Ollama'; P = '(?i)^ollama'; Local = $true }
    @{ N = 'LM Studio'; P = '(?i)^lm ?studio|lmstudio'; Local = $true }
    @{ N = 'GPT4All'; P = '(?i)gpt4all'; Local = $true }
    @{ N = 'Jan'; P = '(?i)^jan$|^jan\.ai'; Local = $true }
    @{ N = 'AnythingLLM'; P = '(?i)anythingllm'; Local = $true }
    @{ N = 'Msty'; P = '(?i)^msty'; Local = $true }
)
function Get-LocalAiApp {
    $names = [Collections.Generic.List[object]]::new()
    $roots = @(@{ H = [Microsoft.Win32.RegistryHive]::LocalMachine; V = [Microsoft.Win32.RegistryView]::Registry64; K = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' },
        @{ H = [Microsoft.Win32.RegistryHive]::LocalMachine; V = [Microsoft.Win32.RegistryView]::Registry32; K = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall' },
        @{ H = [Microsoft.Win32.RegistryHive]::Users; V = [Microsoft.Win32.RegistryView]::Default; K = "$UserSid\Software\Microsoft\Windows\CurrentVersion\Uninstall" })
    foreach ($r in $roots) {
        $b = $null; $k = $null
        try {
            $b = [Microsoft.Win32.RegistryKey]::OpenBaseKey($r.H, $r.V); $k = $b.OpenSubKey($r.K)
            if (-not $k) { continue }
            foreach ($sn in $k.GetSubKeyNames()) {
                $s = $null
                try { $s = $k.OpenSubKey($sn); if ($s) { $dn = "$($s.GetValue('DisplayName'))".Trim(); if ($dn) { $names.Add(@{ Name = $dn; Ver = "$($s.GetValue('DisplayVersion'))".Trim(); Src = 'programme' }) } } }
                finally { if ($s) { $s.Dispose() } }
            }
        } catch { Write-Ignored 'Assistants IA (programmes installés)' $_ }
        finally { if ($k) { $k.Dispose() }; if ($b) { $b.Dispose() } }
    }
    try {
        $pk = Join-Path "$UserProfilePath" 'AppData\Local\Packages'
        if ([IO.Directory]::Exists($pk)) { foreach ($d in [IO.Directory]::GetDirectories($pk)) { $names.Add(@{ Name = ([IO.Path]::GetFileName($d) -split '_')[0]; Ver = ''; Src = 'Microsoft Store' }) } }
    } catch { Write-Ignored 'Assistants IA (applications du Store)' $_ }
    $out = [Collections.Generic.List[object]]::new()
    foreach ($a in $LocalAiCatalog) {
        $hit = @($names | Where-Object { $_.Name -match $a.P }) | Select-Object -First 1
        if ($hit) { $out.Add(@{ Name = $a.N; Ver = $hit.Ver; Src = $hit.Src; Local = $a.Local }) }
    }
    @($out)
}
function Add-LocalAiInfo($Body) {
    $apps = @(); try { $apps = @(Get-LocalAiApp) } catch { Write-Ignored 'Assistants IA installés' $_ }
    $txt = $(if ($apps.Count) {
            'Installés sur le poste : ' + (@($apps | ForEach-Object { $_.Name + $(if ($_.Ver) { " $($_.Ver)" } else { '' }) + $(if ($_.Local) { ' (modèles exécutés sur le poste)' } else { '' }) }) -join '  ·  ')
        } else { 'Aucun assistant ni moteur d''IA connu installé sur le poste (Claude, ChatGPT, Copilot, Gemini, Ollama, LM Studio...).' })
    $t = New-Text $txt 'Muted'; $t.TextWrapping = 'Wrap'; $t.Margin = New-Thickness 20 2 18 8
    $t.ToolTip = 'Programmes installés et applications du Microsoft Store du compte de la session. Lecture seule : rien n''est modifié.'
    [void]$Body.Children.Add($t)
}

function Add-TweakCardCore([string]$Page, $LeftPanel, $RightPanel, [string[]]$RightGroups, [string]$OnlyGroup) {
    $groups = @($Tweaks | Where-Object { $_.Page -eq $Page } | ForEach-Object { $_.Group } | Select-Object -Unique)
    if ($OnlyGroup) { $groups = @($OnlyGroup) }
    foreach ($grp in $groups) {
        $info = $GroupInfo[$grp]
        # options masquées si elles n'existent pas sur ce poste : version de Windows ou matériel / fonction absents
        # réglage marqué Leftover hors de sa condition (édition qui ignore la stratégie) : affiché quand même si sa valeur
        # est écrite (par une version précédente), pour pouvoir la retirer
        $list = @(Get-SortedByLabel ($Tweaks | Where-Object { $_.Page -eq $Page -and $_.Group -eq $grp -and $Build -ge $_.MinBuild -and ((Test-Need $_.Need) -or (Test-TweakLeftover $_)) }))
        if (-not $list.Count) { continue }
        $c = New-Card $grp '' $info.Glyph
        if ($grp -eq 'Intelligence artificielle') { Add-LocalAiInfo $c.Body }
        $cardRows = [Collections.ArrayList]::new()
        foreach ($tw in $list) {
            # réglages absents de cette version de Windows déjà écartés par le filtre MinBuild : toujours disponibles ici
            $desc = ''
            $lo = -not (Test-Need $tw.Need)
            if ($lo) { $desc = 'Sans effet sur cette édition de Windows : valeur écrite par une version précédente de l''application, à retirer en activant la fonction.' }
            # précision entre parenthèses du libellé (« LLMNR (résolution de noms locale) ») : dans l'aide « ? », libellé court
            $lbl = "$($tw.Label)"; $pre = ''
            if ($lbl -match '^(.+?)\s*\(([^()]+)\)$') { $lbl = $Matches[1]; $pre = $Matches[2].Substring(0, 1).ToUpper() + $Matches[2].Substring(1) + '.' + "`n`n" }
            $r = New-SettingRow $lbl $desc ("{0}{1}`n`n{2}" -f $pre, $tw.Desc, $tw.Tip) $tw.Effect $(if ($lo) { $null } else { $TweakRec["$($tw.Id)"] })
            $r.Tweak = $tw; $r.Enabled = $true; $r.Leftover = $lo
            try { $r.Orig = Get-TweakValue $tw } catch { $r.Orig = $null }
            $r.Current = $r.Orig; $r.Staged = $null
            $r.Key = "T|$($tw.Id)|$UserSid"
            if ($tw.Kind -eq 'Choice') {
                # valeur actuelle en texte à gauche de la pastille ; icône à la place de l'interrupteur (même colonne, même
                # alignement) qui ouvre le menu des options, valeur actuelle cochée
                $r.Buttons = [System.Collections.ArrayList]::new()
                $r.DdText = New-Text ''; $r.DdText.VerticalAlignment = 'Center'; $r.DdText.TextWrapping = 'NoWrap'; $r.DdText.FontSize = 13
                [void]$r.Choices.Children.Add($r.DdText)
                $dd = [Windows.Controls.Button]::new(); $dd.Style = $Window.FindResource('IconBtn'); $dd.Content = [string][char]0xE70D
                $dd.Width = 40; $dd.Height = 28; $dd.ToolTip = 'Choisir'; $dd.DataContext = $r
                $dd.Add_Click({ param($s, $e) Show-ChoiceMenu $s })
                [void]$r.Host.Children.Add($dd); $r.Dropdown = $dd
            } else {
                $tg = New-Toggle $false $ToggleClick; $tg.DataContext = $r
                [void]$r.Host.Children.Add($tg)
                $r.Toggle = $tg
            }
            if ($null -ne $r.Orig) { Set-RowDisplay $r $r.Orig }
            Restore-PendingRow $r $r.Key
            if ($tw.Id -eq 'DnsProvider') { Add-DnsPreviousButton $r }
            [void]$c.Body.Children.Add($r.Row)
            [void]$TweakRows.Add($r); [void]$cardRows.Add($r)
        }
        Add-Spacer $c.Body; Add-EffectHeader $c
        Add-CardRecButton $c $cardRows
        if ($RightGroups -contains $grp) { [void]$RightPanel.Children.Add($c.Card) } else { [void]$LeftPanel.Children.Add($c.Card) }
    }
}


# 2.0 b13 : titre du bandeau selon l'action la plus forte qui reste à faire
function Format-PendingTitle([int]$E, [int]$L, [int]$R) {
    $n = $E + $L + $R
    $what = $(if ($R) { 'Redémarrage du poste' } elseif ($L) { 'Déconnexion' } else { 'Redémarrage de l''Explorateur' })
    '{0} nécessaire pour {1} {2}' -f $what, $n, $(if ($n -gt 1) { 'réglages' } else { 'réglage' })
}
function Update-PendingBar {
    $counts = @{}
    foreach ($r in @($TweakRows) + @($StartupRows)) {
        if ($r.Pending -and $EffectInfo[$r.Pending].Bar) { $counts[$r.Pending] = 1 + [int]$counts[$r.Pending] }
    }
    # nombre de réglages « au redémarrage » changé : état du redémarrage de l'Accueil recalculé (cache de 20 s)
    if ([int]$counts.R -ne [int]$Sync.PendingR) { $Sync.PendingR = [int]$counts.R; $Sync.RebootState = $null }
    # 2.0 b33 : redémarrage programmé par l'application : réglages « au redémarrage » annoncés dans son compte à rebours
    # (Update-RebootCountdown), plus ici (avant : « Redémarrage du poste nécessaire » en orange juste au-dessus de
    # « Redémarrage du poste dans 1 h 05 »)
    if (Test-RebootPlanned) { [void]$counts.Remove('R') }
    try { Update-RebootCountdown } catch { Write-Ignored 'Compte à rebours du redémarrage' $_ }
    $gb = @($(if ($Sync.GpuBoot.Count -and -not (Test-RebootPlanned)) { Get-GpuBootWhy })); $ng = $(if ($gb.Count) { $Sync.GpuBoot.Count } else { 0 })
    if ($counts.Count -eq 0 -and -not $ng) { $Ui.PendingBar.Visibility = 'Collapsed'; return }
    $Ui.PendingTitle.Text = Format-PendingTitle ([int]$counts.E) ([int]$counts.L) ([int]$counts.R + $ng)
    $parts = @(); if ($ng) { $parts += ($gb -join ', ') + ' au redémarrage du poste' }
    if ($counts.R) { $parts += '{0} {1} au redémarrage du poste' -f [int]$counts.R, (Get-Plural ([int]$counts.R) 'réglage' 'réglages') }
    if ($counts.L) { $parts += '{0} {1} à la reconnexion' -f [int]$counts.L, (Get-Plural ([int]$counts.L) 'réglage' 'réglages') }
    if ($counts.E) { $parts += '{0} {1} au redémarrage de l''Explorateur (quelques secondes, rien ne se ferme)' -f [int]$counts.E, (Get-Plural ([int]$counts.E) 'réglage' 'réglages') }
    $Ui.PendingText.Text = 'Appliqué, prend effet : ' + ($parts -join '  ·  ')
    $Ui.PendingExplorer.Visibility = $(if ($counts.E) { 'Visible' } else { 'Collapsed' })
    $Ui.PendingLogoff.Visibility   = $(if ($counts.L) { 'Visible' } else { 'Collapsed' })
    $Ui.PendingReboot.Visibility   = $(if ($counts.R -or $ng) { 'Visible' } else { 'Collapsed' })
    $Ui.PendingBar.Visibility = 'Visible'
}

$PendingFile = Join-Path (Get-LogPath 'Etat') 'en-attente.json'
function Get-RefTime {
    $ex = Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $UserSession } | Sort-Object StartTime | Select-Object -First 1
    $si = Get-Process -Name sihost -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $UserSession } | Sort-Object StartTime | Select-Object -First 1
    $min = [DateTime]::MinValue
    @{
        Explorer = $(if ($ex) { $ex.StartTime } else { $min })
        Logon    = $(if ($si) { $si.StartTime } elseif ($ex) { $ex.StartTime } else { $min })
        Boot     = Get-BootTime
    }
}
# fichier illisible (tronqué, verrouillé) : version précédente (.bak) relue ; aucune lisible : $PendingReadOk faux, le
# fichier n'est pas réécrit au démarrage (copie gardée en .illisible), réglages en attente et valeurs d'avant conservés
function Read-PendingStore {
    $h = @{}
    $st = Read-JsonState $PendingFile 'Lecture des réglages en attente'
    $script:PendingReadOk = $st.Ok
    # Data : tableau JSON gardé tel quel par Read-JsonState (un seul objet sous Windows PowerShell 5.1), éléments énumérés ici
    foreach ($o in @($st.Data)) { if ($o -and $o.Key) { $h[$o.Key] = $o } }
    $ref = Get-RefTime
    foreach ($k in @($h.Keys)) {
        $o = $h[$k]
        try { $when = if ($o.Time -is [DateTime]) { $o.Time } else { [DateTime]::Parse("$($o.Time)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } }
        catch { $h.Remove($k); continue }
        $limit = switch ($o.Effect) { 'E' { $ref.Explorer } 'L' { $ref.Logon } 'N' { $ref.Logon } default { $ref.Boot } }
        if ($when -le $limit) { $h.Remove($k) }
    }
    $h
}
function Save-PendingStore {
    try {
        Write-FileAtomic $PendingFile (ConvertTo-Json -InputObject @($PendingStore.Values) -Depth 3)
    } catch {
        Write-Ignored 'Enregistrement des réglages en attente' $_
    }
}
function Add-PendingRecord([string]$Key, [string]$Effect, [string]$Label, $Before) {
    if ($PendingStore.ContainsKey($Key)) { $Before = $PendingStore[$Key].Before }
    $PendingStore[$Key] = [pscustomobject]@{ Key = $Key; Effect = $Effect; Label = $Label; Before = $Before; Time = [DateTime]::Now.ToString('o') }
    Save-PendingStore
}
function Remove-PendingRecord([string]$Key) {
    if ($PendingStore.ContainsKey($Key)) { $PendingStore.Remove($Key); Save-PendingStore }
}
function Restore-PendingRow($R, [string]$Key) {
    $rec = $PendingStore[$Key]
    if (-not $rec) { return }
    if ("$($R.Current)" -eq "$($rec.Before)") { Remove-PendingRecord $Key; return }
    $R.Orig = $rec.Before
    $R.Pending = $(if ($rec.Effect -eq 'S') { 'R' } else { $rec.Effect })
    Set-Badge $R 'pending'
}
$PendingStore = Read-PendingStore
# entrées périmées retirées du fichier ; jamais après une lecture en échec (le fichier aurait été vidé)
if ($PendingReadOk) { Save-PendingStore }

function Get-StartupEntry {
    $list = [System.Collections.ArrayList]::new()
    $sources = @(
        @{ Scope = "Utilisateur ($UserName)"; Reg = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
        @{ Scope = 'Tous les utilisateurs';   Reg = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
        @{ Scope = 'Tous les utilisateurs (32 bits)'; Reg = 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
    )
    foreach ($s in $sources) {
        $k = Open-RegKey $s.Reg
        if (-not $k) { continue }
        try {
            foreach ($n in $k.GetValueNames()) {
                if (-not $n) { continue }
                [void]$list.Add([pscustomobject]@{ Name = $n; Command = "$($k.GetValue($n, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames))"; Scope = $s.Scope; Approved = $s.Approved; ValueName = $n; Reg = $s.Reg; Kind = "$($k.GetValueKind($n))"; File = $null })
            }
        } finally { $k.Close() }
    }
    $folders = @(
        @{ Scope = "Dossier Démarrage ($UserName)"; Path = Join-Path $UserProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'; Approved = 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
        @{ Scope = 'Dossier Démarrage commun'; Path = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp'; Approved = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
    )
    foreach ($f in $folders) {
        if (-not (Test-Path -LiteralPath $f.Path)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $f.Path -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }) {
            [void]$list.Add([pscustomobject]@{ Name = $file.BaseName; Command = $file.FullName; Scope = $f.Scope; Approved = $f.Approved; ValueName = $file.Name; Reg = $null; Kind = $null; File = $file.FullName })
        }
    }
    foreach ($e in $list) {
        $b = Get-RegValue $e.Approved $e.ValueName
        $en = $true
        if ($b -is [byte[]] -and $b.Length -gt 0) { $en = (($b[0] -band 1) -eq 0) }
        $e | Add-Member -NotePropertyName Enabled -NotePropertyValue $en
    }
    $list | Sort-Object Name
}
# Impact au démarrage (colonne « Impact » du Gestionnaire des tâches) : mesures CPU et disque de chaque programme lancé
# à l'ouverture de session, relevées par Windows (WDI) dans System32\wdi\LogFiles\StartupInfo\<SID>_StartupInfo<n>.xml.
# Seuils Microsoft : élevé > 1 s de CPU ou > 3 Mo de disque ; moyen 300 ms - 1 s ou 300 Ko - 3 Mo ; faible en dessous.
# Unités supposées (non documentées) : CpuUsage en microsecondes, DiskUsage en octets ; moyenne des relevés disponibles.
function Get-StartupImpactMap {
    $m = @{}
    $dir = "$env:windir\System32\wdi\LogFiles\StartupInfo"
    $files = @(Get-ChildItem -LiteralPath $dir -Filter "$($UserSid)_StartupInfo*.xml" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    $acc = @{}
    foreach ($f in $files) {
        try {
            $x = [xml][IO.File]::ReadAllText($f.FullName)
            foreach ($p in @($x.SelectNodes("//*[local-name()='Process']"))) {
                $n = [IO.Path]::GetFileName("$($p.GetAttribute('Name'))").ToLower(); if (-not $n) { continue }
                $cpu = 0.0; $disk = 0.0
                foreach ($c in @($p.ChildNodes)) { if ($c.LocalName -eq 'CpuUsage') { $cpu = [double]$c.InnerText } elseif ($c.LocalName -eq 'DiskUsage') { $disk = [double]$c.InnerText } }
                if (-not $acc[$n]) { $acc[$n] = @{ Cpu = 0.0; Disk = 0.0; N = 0 } }
                $acc[$n].Cpu += $cpu; $acc[$n].Disk += $disk; $acc[$n].N++
            }
        } catch { Write-Ignored 'Impact au démarrage' $_ }
    }
    foreach ($n in $acc.Keys) {
        $a = $acc[$n]; $cpuMs = $a.Cpu / $a.N / 1000; $disk = $a.Disk / $a.N
        $lvl = $(if ($cpuMs -gt 1000 -or $disk -gt 3MB) { 'Élevé' } elseif ($cpuMs -gt 300 -or $disk -gt 300KB) { 'Moyen' } else { 'Faible' })
        $m[$n] = @{ Level = $lvl; CpuMs = [math]::Round($cpuMs); Disk = $disk; N = $a.N }
    }
    $m
}
# exécutable d'une commande de démarrage (guillemets, arguments, variables d'environnement) : nom de fichier en minuscules
function Get-StartupExeName([string]$Cmd) {
    $c = [Environment]::ExpandEnvironmentVariables($Cmd).Trim()
    $p = $(if ($c.StartsWith('"')) { $c.Substring(1).Split('"')[0] } elseif ($c -match '^(.+?\.(exe|com|bat|cmd))\b') { $Matches[1] } else { ($c -split ' ')[0] })
    if ($p -like '*.lnk') { try { $p = (New-Object -ComObject WScript.Shell).CreateShortcut($p).TargetPath } catch { Write-Ignored 'Raccourci' $_ } }
    [IO.Path]::GetFileName($p).ToLower()
}
function Set-StartupEntry($Entry, [bool]$Enable) {
    if ($Enable) { $bytes = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }
    else { $bytes = [byte[]](@(3, 0, 0, 0) + [BitConverter]::GetBytes([DateTime]::Now.ToFileTime())) }
    Set-RegValue $Entry.Approved $Entry.ValueName $bytes 'Binary'
}

# ligne d'un fichier .reg pour une valeur de tout type (texte, texte extensible, DWORD, QWORD, binaire, multi-chaîne)
function ConvertTo-RegExportLine([string]$Name, [string]$Kind, $Data) {
    $esc = { param($t) "$t".Replace('\', '\\').Replace('"', '\"') }
    $hex = { param([byte[]]$B) ($B | ForEach-Object { '{0:x2}' -f $_ }) -join ',' }
    $n = '"{0}"' -f (& $esc $Name)
    switch ($Kind) {
        'String'       { '{0}="{1}"' -f $n, (& $esc $Data) }
        'ExpandString' { '{0}=hex(2):{1}' -f $n, (& $hex ([Text.Encoding]::Unicode.GetBytes("$Data" + [char]0))) }
        'DWord'        { '{0}=dword:{1:x8}' -f $n, ([uint32]([int64]$Data -band 0xFFFFFFFFL)) }
        'QWord'        { '{0}=hex(b):{1}' -f $n, (& $hex ([BitConverter]::GetBytes([int64]$Data))) }
        'MultiString'  { '{0}=hex(7):{1}' -f $n, (& $hex ([Text.Encoding]::Unicode.GetBytes((@($Data) -join [char]0) + [char]0 + [char]0))) }
        default        { '{0}=hex:{1}' -f $n, (& $hex ([byte[]]$Data)) }
    }
}
# chemin de clé au format .reg (HKCU de l'application = ruche de l'utilisateur ciblé)
function Get-RegExportPath([string]$Reg) {
    if ($Reg -like 'HKCU\*' -and $HkuSidOk) { "HKEY_USERS\$UserSid\" + $Reg.Substring(5) } else { $Reg -replace '^HKLM\\', 'HKEY_LOCAL_MACHINE\' -replace '^HKCU\\', 'HKEY_CURRENT_USER\' }
}
# Sauvegarde avant suppression : fichier du dossier Démarrage déplacé, ou valeur Run en .reg (tout type de valeur, avant :
# une valeur non texte était écrite « System.Byte[] »), avec la valeur StartupApproved (état activé / désactivé) supprimée
# elle aussi : sans elle, une entrée désactivée revenait activée à la restauration. Fichier : état en .etat.reg à côté.
function Remove-StartupEntry($Entry) {
    $bak = Get-LogPath 'Demarrage'
    [void][IO.Directory]::CreateDirectory($bak)
    # horodatage à la milliseconde : deux entrées de même nom (« OneDrive » dans Run utilisateur et machine) supprimées dans
    # la même seconde écrasaient la sauvegarde de la première, plus restaurable
    $stamp = '{0:yyyyMMdd-HHmmss-fff}' -f (Get-Date)
    $safe = ($Entry.Name -replace '[\\/:*?"<>|]', '_')
    $appr = @()
    $ak = Open-RegKey $Entry.Approved
    if ($ak) { try { $av = $ak.GetValue($Entry.ValueName, $null); if ($null -ne $av) { $appr = @('', "[$(Get-RegExportPath $Entry.Approved)]", (ConvertTo-RegExportLine $Entry.ValueName "$($ak.GetValueKind($Entry.ValueName))" $av)) } } finally { $ak.Close() } }
    if ($Entry.File) {
        $dest = Join-Path $bak ('{0}_{1}' -f $stamp, (Split-Path $Entry.File -Leaf))
        # copie dans le dossier protégé puis suppression par handle sous le dossier Démarrage vérifié (revue 1.20.16, X-11).
        # Avant : Move-Item par nom, en administrateur, dans un dossier du profil modifiable sans élévation (dossier remplacé
        # par une jonction entre l'affichage et le clic = fichier d'un autre dossier déplacé)
        try {
            [_OlivM.SafeFs]::CopyFile($Entry.File, $dest, $bak)
            $rm = [_OlivM.SafeFs]::Remove($Entry.File, (Split-Path -Parent $Entry.File), $false)
        } catch [Management.Automation.MethodInvocationException] { throw $_.Exception.InnerException }
        if (-not $rm[0]) { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue; throw 'raccourci non supprimé (ouvert, lien ou dossier remplacé)' }
        $saved = $dest
        # dossier d'origine à côté : la restauration remet le raccourci au même endroit (Get-StartupDeleted)
        try { Set-Content -LiteralPath "$dest.origine.txt" -Encoding UTF8 -Value (Split-Path -Parent $Entry.File) } catch { Write-Ignored 'Dossier d''origine du raccourci' $_ }
        if ($appr.Count) { Set-Content -LiteralPath "$dest.etat.reg" -Encoding Unicode -Value (@('Windows Registry Editor Version 5.00') + $appr + @('')) }
    } else {
        $k = Open-RegKey $Entry.Reg
        if (-not $k) { throw "clé $($Entry.Reg) inaccessible" }
        try { $raw = $k.GetValue($Entry.ValueName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames); $kind = "$($k.GetValueKind($Entry.ValueName))" } finally { $k.Close() }
        $saved = Join-Path $bak ('{0}_{1}.reg' -f $stamp, $safe)
        Set-Content -LiteralPath $saved -Encoding Unicode -Value (@('Windows Registry Editor Version 5.00', '', "[$(Get-RegExportPath $Entry.Reg)]", (ConvertTo-RegExportLine $Entry.ValueName $kind $raw)) + $appr + @(''))
        $k = Open-RegKey $Entry.Reg $true
        if (-not $k) { throw "clé $($Entry.Reg) inaccessible en écriture" }
        try { $k.DeleteValue($Entry.ValueName, $true) } finally { $k.Close() }
    }
    Set-RegValue $Entry.Approved $Entry.ValueName $null
    $saved
}
# sauvegarde .reg d'une entrée de démarrage : seules les clés Run et StartupApproved sont acceptées (fichier importé en
# administrateur). Renvoie @{ Key (HKCU\... ou HKLM\...) ; Name ; Appr } de la 1re clé, $null si ce n'en est pas une.
function Read-StartupReg([string[]]$Lines) {
    $key = $null; $name = $null
    foreach ($l in $Lines) {
        if ($l -notmatch '^\[') { if ($key -and $null -eq $name -and $l -match '^"((?:[^"\\]|\\.)*)"=') { $name = $Matches[1] -replace '\\(.)', '$1' }; continue }
        if ($l -notmatch '^\[(HKEY_LOCAL_MACHINE|HKEY_CURRENT_USER|HKEY_USERS\\S-[\d-]+)(\\SOFTWARE\\(?:WOW6432Node\\)?Microsoft\\Windows\\CurrentVersion\\(?:Run|Explorer\\StartupApproved\\(?:Run|Run32|StartupFolder)))\]\s*$') { return $null }
        if (-not $key) { $h = $Matches[1]; $key = $(switch -Wildcard ($h) { 'HKEY_LOCAL_MACHINE' { 'HKLM' } 'HKEY_CURRENT_USER' { 'HKCU' } default { 'HKU\' + $h.Substring(11) } }) + $Matches[2] }
    }
    if (-not $key -or $null -eq $name) { return $null }
    @{ Key = $key; Name = $name; Appr = $key -match 'StartupApproved' }
}
# entrée supprimée relue de sa sauvegarde (anciennes sauvegardes comprises : sans dossier d'origine, retrouvé par la clé
# d'état, sinon dossier Démarrage de l'utilisateur) ; $null si le fichier n'en est pas une
function Get-StartupBackup([string]$Path) {
    $f = [IO.Path]::GetFileName($Path)
    if ($f -match '\.(etat\.reg|origine\.txt)$') { return $null }
    $d = [IO.File]::GetLastWriteTime($Path); $n = $f
    if ($f -match '^(\d{8}-\d{6})(?:-\d{3})?_(.+)$') { $n = $Matches[2]; $d = [DateTime]::ParseExact($Matches[1], 'yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture) }
    $side = [IO.File]::Exists("$Path.etat.reg") -or [IO.File]::Exists("$Path.origine.txt")
    if ($f -like '*.reg' -and -not $side) {
        $r = Read-StartupReg ([IO.File]::ReadAllText($Path) -split '\r?\n'); if (-not $r -or $r.Appr) { return $null }
        return @{ Bak = $Path; File = $null; Key = $r.Key; Name = $r.Name; Date = $d; Scope = $(if ($r.Key -like 'HKLM*') { 'Tous les utilisateurs' } else { 'Utilisateur' }) }
    }
    if ($n -eq $f) { return $null }
    $user = Join-Path $UserProfilePath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'; $all = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp'
    $to = $user
    if ([IO.File]::Exists("$Path.origine.txt")) { if ([IO.File]::ReadAllText("$Path.origine.txt").Trim() -ieq $all) { $to = $all } }
    elseif ([IO.File]::Exists("$Path.etat.reg")) { $r = Read-StartupReg ([IO.File]::ReadAllLines("$Path.etat.reg")); if ($r -and $r.Key -like 'HKLM*') { $to = $all } }
    @{ Bak = $Path; File = $n; To = $to; Name = [IO.Path]::GetFileNameWithoutExtension($n); Date = $d; Scope = $(if ($to -eq $all) { 'Dossier Démarrage commun' } else { 'Dossier Démarrage' }) }
}
function Get-StartupDeleted {
    $d = Get-LogPath 'Demarrage'; if (-not [IO.Directory]::Exists($d)) { return @() }
    @(foreach ($f in [IO.Directory]::GetFiles($d)) { try { $x = Get-StartupBackup $f; if ($x) { $x } } catch { Write-Ignored 'Entrées de démarrage supprimées (copie illisible)' $_ } }) | Sort-Object { $_.Date } -Descending
}
function Import-StartupReg([string]$Path) {
    if (-not (Read-StartupReg ([IO.File]::ReadAllText($Path) -split '\r?\n'))) { throw 'sauvegarde refusée : autre chose qu''une entrée de démarrage.' }
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try { $o = & "$env:windir\System32\reg.exe" import $Path 2>&1; $c = $LASTEXITCODE } finally { $ErrorActionPreference = $eap }
    if ($c -ne 0) { throw ('reg.exe import, code {0} : {1}' -f $c, ((@($o) | ForEach-Object { "$_" }) -join ' ').Trim()) }
}
# entrée remise telle qu'elle était (état activé ou désactivé compris) ; une entrée du même nom déjà là n'est jamais écrasée
function Restore-StartupEntry($X) {
    if (-not $Sync.AppDirSafe) { throw 'dossier de l''application non sécurisé : sauvegarde non reprise.' }
    if ($X.File) {
        $dst = Join-Path $X.To $X.File
        if ([IO.File]::Exists($dst)) { throw 'une entrée du même nom est déjà au démarrage.' }
        try { [_OlivM.SafeFs]::CopyFile($X.Bak, $dst, $X.To) } catch [Management.Automation.MethodInvocationException] { throw $_.Exception.InnerException }
        if ([IO.File]::Exists("$($X.Bak).etat.reg")) { Import-StartupReg "$($X.Bak).etat.reg" }
    } else {
        if ($null -ne (Get-RegValue $X.Key $X.Name)) { throw 'une entrée du même nom est déjà au démarrage.' }
        Import-StartupReg $X.Bak
        if ($null -eq (Get-RegValue $X.Key $X.Name)) { throw 'entrée non retrouvée après l''écriture.' }
    }
    # copie gardée dans « restaurees » (jamais effacée)
    try { $dn = Join-Path (Split-Path $X.Bak) 'restaurees'; [void][IO.Directory]::CreateDirectory($dn); foreach ($f in $X.Bak, "$($X.Bak).etat.reg", "$($X.Bak).origine.txt") { if ([IO.File]::Exists($f)) { Move-Item -LiteralPath $f -Destination $dn -Force } } } catch { Write-Ignored 'Entrée de démarrage restaurée (copie)' $_ }
}
# liste des entrées supprimées : une ligne par entrée, bouton « Restaurer » (comme les tâches planifiées)
function Show-StartupDeleted {
    $items = @(Get-StartupDeleted); if (-not $items.Count) { Update-StartupList; return }
    $sp = [Windows.Controls.StackPanel]::new()
    foreach ($it in $items) {
        $g = [Windows.Controls.DockPanel]::new(); $g.Margin = New-Thickness 0 0 0 8
        $bt = New-Button 'Restaurer'; $bt.MinWidth = 0; $bt.Padding = New-Thickness 12 0 12 0; $bt.Height = 28; $bt.Tag = $it
        [Windows.Controls.DockPanel]::SetDock($bt, 'Right'); [void]$g.Children.Add($bt)
        $tx = [Windows.Controls.StackPanel]::new(); $tx.VerticalAlignment = 'Center'
        $t1 = New-Text $it.Name; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'
        $t2 = New-Text ('{0}  ·  supprimée le {1:dd/MM/yyyy HH:mm}' -f $it.Scope, $it.Date) 'Muted'; $t2.FontSize = 11; $t2.TextTrimming = 'CharacterEllipsis'
        [void]$tx.Children.Add($t1); [void]$tx.Children.Add($t2); [void]$g.Children.Add($tx)
        $bt.Add_Click({ param($s, $e)
            $x = $s.Tag; $w = [Windows.Window]::GetWindow($s); if ($w) { $w.Close() }
            try {
                Restore-StartupEntry $x
                Write-UiLog ('Démarrage - {0} [{1}] : restaurée.' -f $x.Name, $x.Scope) 'OK'; Add-SessionEvent 'Applications au démarrage' $x.Name 'restaurée' 'ok' 'à la prochaine session'
                Show-Toast ('Application « {0} » restaurée au démarrage' -f $x.Name)
            } catch { Write-UiLog ('Démarrage - {0} : non restaurée ({1})' -f $x.Name, $_.Exception.Message) 'ERROR'; Show-Info ("Application « {0} » non restaurée.`n`n{1}" -f $x.Name, $_.Exception.Message) 'Error' }
            Update-StartupList })
        [void]$sp.Children.Add($g)
    }
    [void](Show-Dialog ("Entrées de démarrage supprimées depuis l'application ({0}). Restaurer remet l'entrée telle qu'elle était, activée ou désactivée." -f $items.Count) 'Info' @(@{ T = 'Fermer'; V = $false; D = $true; C = $true }) $null $null 620 $sp)
    if ($sp.Parent) { $sp.Parent.Content = $null }
}
# applications du Microsoft Store qui se lancent à l'ouverture de session (tâches de démarrage de leur paquet, absentes des clés
# Run) : état lu dans SystemAppData (0 et 1 désactivée, 2 activée, 3 et 4 imposé par une stratégie), réglé dans les Paramètres
function Get-StoreStartupApp {
    $base = 'HKCU\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel'
    $pk = @{}; $k = Open-RegKey "$base\Repository\Packages"
    if ($k) { try { foreach ($n in $k.GetSubKeyNames()) { $p = $n -split '_'; if ($p.Count -ge 5) { $f = "$($p[0])_$($p[-1])"; if (-not $pk[$f] -or -not $p[-2]) { $pk[$f] = $n } } } } finally { $k.Close() } }
    $k = Open-RegKey "$base\SystemAppData"; if (-not $k) { return @() }
    $h = [ordered]@{}
    try {
        foreach ($f in $k.GetSubKeyNames()) {
            # paquet désinstallé : reste de clé, ignoré
            if (-not $pk[$f]) { continue }
            $a = $k.OpenSubKey($f); if (-not $a) { continue }
            try {
                foreach ($t in $a.GetSubKeyNames()) {
                    $s = $a.OpenSubKey($t); if (-not $s) { continue }
                    try { $v = $s.GetValue('State', $null); if ($v -isnot [int] -or $s.GetValueNames() -notcontains 'UserEnabledStartupOnce') { continue } } finally { $s.Close() }
                    if (-not $h.Contains($f)) {
                        $dn = "$(Get-RegValue "$base\Repository\Packages\$($pk[$f])" 'DisplayName')"
                        if ($dn -like '@*') { try { $dn = "$([_OlivM.Shell]::Indirect($dn))" } catch { $dn = '' } }
                        if (-not $dn -or $dn -like 'ms-resource*') { $dn = (($f -split '_')[0] -split '\.')[-1] }
                        $h[$f] = [pscustomobject]@{ Name = $dn; On = $false }
                    }
                    if ($v -in 2, 4) { $h[$f].On = $true }
                }
            } finally { $a.Close() }
        }
    } finally { $k.Close() }
    @($h.Values | Sort-Object Name)
}
function Format-StoreStartup($Apps) {
    $on = @($Apps | Where-Object { $_.On } | ForEach-Object { $_.Name }); $off = @($Apps | Where-Object { -not $_.On } | ForEach-Object { $_.Name })
    @($(if ($on.Count) { '{0} : {1}' -f (Get-Plural $on.Count 'Activée' 'Activées'), ($on -join ', ') }), $(if ($off.Count) { '{0} : {1}' -f (Get-Plural $off.Count 'Désactivée' 'Désactivées'), ($off -join ', ') }) | Where-Object { $_ }) -join '  ·  '
}
# bas de la carte : applications du Store (réglées dans les Paramètres de Windows) et entrées supprimées à restaurer
function Add-StartupExtra {
    $st = @(); try { $st = @(Get-StoreStartupApp) } catch { Write-Ignored 'Applications du Store au démarrage' $_ }
    $rows = @()
    if ($st.Count) { $rows += , @('Applications du Microsoft Store', (Format-StoreStartup $st), 'Paramètres', { try { Start-Process 'ms-settings:startupapps'; Show-Toast 'Paramètres ouverts : bouton Actualiser ensuite' } catch { Write-UiLog "Paramètres de démarrage : $($_.Exception.Message)" 'ERROR' } }) }
    $n = 0; try { $n = @(Get-StartupDeleted).Count } catch { Write-Ignored 'Entrées de démarrage supprimées' $_ }
    if ($n) { $rows += , @(('Entrées supprimées ({0})' -f $n), 'Supprimées depuis l''application, copie gardée', 'Restaurer...', { Show-StartupDeleted }) }
    foreach ($x in $rows) {
        $b = [Windows.Controls.Border]::new(); $b.BorderThickness = New-Thickness 0 1 0 0; $b.Padding = New-Thickness 50 6 16 6; $b.MinHeight = 40; $b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
        $dp = [Windows.Controls.DockPanel]::new(); $b.Child = $dp
        $bt = New-Button $x[2]; $bt.Margin = New-Thickness 12 0 0 0; $bt.VerticalAlignment = 'Center'; $bt.Add_Click($x[3]); [Windows.Controls.DockPanel]::SetDock($bt, 'Right'); [void]$dp.Children.Add($bt)
        $tx = [Windows.Controls.StackPanel]::new(); $tx.VerticalAlignment = 'Center'
        $t1 = New-Text $x[0]; $t2 = New-Text $x[1] 'Muted'; $t2.TextWrapping = 'Wrap'; [void]$tx.Children.Add($t1); [void]$tx.Children.Add($t2); [void]$dp.Children.Add($tx)
        [void]$StartupList.Children.Add($b)
    }
}
$StartupDeleteClick = {
    param($s, $e)
    $r = $s.DataContext; $en = $r.Entry
    $what = $(if ($en.File) { 'Le raccourci est déplacé (sauvegarde)' } else { 'Une sauvegarde .reg est conservée' })
    if (-not (Confirm-Action ("Supprimer « {0} » du démarrage ?`n`n{1}`n{2}`n`nLe programme n'est pas désinstallé. {3} dans {4}, restaurable par le bouton « Entrées supprimées »." -f $en.Name, $en.Scope, $en.Command, $what, (Get-LogPath 'Demarrage')))) {
        return
    }
    try {
        $saved = Remove-StartupEntry $en
        Remove-PendingRecord $r.Key
        Write-UiLog ('Démarrage - {0} [{1}] : supprimée. Sauvegarde : {2}' -f $en.Name, $en.Scope, $saved) 'OK'
        Add-SessionEvent 'Applications au démarrage' $en.Name 'supprimée du démarrage' 'ok' "sauvegarde : $saved"
    } catch { Write-UiLog ('Démarrage - suppression de {0} : {1}' -f $en.Name, $_.Exception.Message) 'ERROR' }
    Update-StartupList
}

function Invoke-StartupChange($R) {
    $want = [bool]$R.Staged
    try {
        Set-StartupEntry $R.Entry $want
        $b = Get-RegValue $R.Entry.Approved $R.Entry.ValueName
        $now = if ($b -is [byte[]] -and $b.Length -gt 0) { (($b[0] -band 1) -eq 0) } else { $true }
        $R.Current = $now; $R.Staged = $null; $R.Toggle.IsChecked = $now
        if ($now -ne $want) {
            Write-UiLog ('Démarrage - {0} : écriture non confirmée dans {1}\{2}' -f $R.Entry.Name, $R.Entry.Approved, $R.Entry.ValueName) 'WARN'
            Set-Badge $R 'warn'; return
        }
        Write-UiLog ('Démarrage - {0} [{1}] : {2} - écrit dans {3}, prise en compte après déconnexion' -f $R.Entry.Name, $R.Entry.Scope, $(if ($want) { 'activée' } else { 'désactivée' }), $R.Entry.Approved) 'OK'
        Add-SessionEvent 'Applications au démarrage' $R.Entry.Name $(if ($want) { 'activée' } else { 'désactivée' }) 'ok' 'à la prochaine session'
        if ("$want" -eq "$($R.Orig)") { $R.Pending = $null; Set-Badge $R 'idle'; Remove-PendingRecord $R.Key }
        else { $R.Pending = 'N'; Set-Badge $R 'pending'; Add-PendingRecord $R.Key 'N' ("Démarrage - $($R.Entry.Name)") $R.Orig }
    } catch {
        Write-UiLog ('Démarrage - {0} : {1}' -f $R.Entry.Name, $_.Exception.Message) 'ERROR'
        $R.Staged = $null; $R.Toggle.IsChecked = [bool]$R.Current
        Set-Badge $R 'error'
    }
}

# pastille d'une entrée : impact mesuré par Windows (Get-StartupImpactMap, $Sync.SuImpact), sinon « non mesuré »
function Get-StartupImpact($E) {
    $im = $null; try { $im = $Sync.SuImpact[(Get-StartupExeName $E.Command)] } catch { $im = $null }
    if ($null -eq $Sync.SuImpact) { return @{ Text = 'Impact : lecture...'; Brush = 'MutedBrush'; Tip = 'Lecture des mesures de Windows en cours' } }
    $(if ($im) {
                @{ Text = "Impact $($im.Level.ToLower())"; Brush = $(switch ($im.Level) { 'Élevé' { 'ErrFgBrush' } 'Moyen' { 'WarnFgBrush' } default { 'OkFgBrush' } })
                   Tip = ('Mesuré par Windows aux dernières ouvertures de session ({0} {3}) : {1} ms de processeur, {2} lus ou écrits sur le disque. Élevé : plus de 1 s ou 3 Mo ; moyen : 300 ms à 1 s ou 300 Ko à 3 Mo.' -f $im.N, $im.CpuMs, (Format-SizeUi $im.Disk), (Get-Plural ([int]$im.N) 'relevé' 'relevés')) }
            } else {
                @{ Text = 'Impact non mesuré'; Brush = 'MutedBrush'
                   Tip = $(if ($E.Enabled) { 'Windows n''a pas encore mesuré ce programme : mesure à la prochaine ouverture de session (ou programme lancé par un autre).' } else { 'Programme désactivé : il ne se lance plus à l''ouverture de session, Windows ne peut donc pas le mesurer. Pas d''impact tant qu''il reste désactivé.' }) }
            })
}
function Update-StartupList {
    $keep = @{}
    foreach ($r in $StartupRows) { if ($null -ne $r.Staged) { $keep[$r.Key] = $r.Staged } }
    $StartupList.Children.Clear()
    $StartupRows.Clear()
    # 2.0 b36 : plus de ligne Oliv_Maintenance (lancement à l'ouverture de session : Paramètres > Général et menu de la zone
    # de notification ; avant : aussi ici, mélangé aux applications de Windows)
    # impact lu en arrière-plan (fichiers de mesure de Windows), posé ensuite dans les pastilles ; temps des étapes au journal
    # au-delà d'une seconde (interface bloquée 2 à 3 s au lancement, vu dans les journaux)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    if ($null -eq $Sync.SuImpact -and -not $BgJobs.ContainsKey('SuImpact')) { $Sync.SuSid = $UserSid; Start-BgJob 'SuImpact' ("function Get-StartupImpactMap {`n" + ${function:Get-StartupImpactMap} + "}`n" + '$UserSid = $Sync.SuSid; $Sync.SuImpact = Get-StartupImpactMap') }
    $entries = @(Get-StartupEntry); $ms1 = $sw.ElapsedMilliseconds
    if ($StartupSort -eq 'Etat') { $entries = @($entries | Sort-Object @{ Expression = { $_.Enabled }; Descending = $true }, Name) }
    if ($entries.Count -eq 0) {
        $t = New-Text 'Aucune application ne se lance à l''ouverture de session.' 'Muted'; $t.Margin = New-Thickness 50 8 16 8
        [void]$StartupList.Children.Add($t); Add-StartupExtra; return
    }
    # 4 entrées affichées, les suivantes dans un panneau déplié par « Afficher tout (N) »
    $more = [Windows.Controls.StackPanel]::new(); $idx = 0
    foreach ($e in $entries) {
        $r = New-SettingRow $e.Name ('{0}  ·  {1}' -f $e.Scope, $e.Command) '' 'N'

        $r.Entry = $e; $r.Orig = $e.Enabled; $r.Current = $e.Enabled; $r.Staged = $null
        # impact (Gestionnaire des tâches) dans la pastille d'état, remplacée par « À appliquer » pendant une modification ;
        # rien pour une entrée désactivée ou sans mesure
        # toutes les entrées ont une pastille : mesure des dernières ouvertures de session (une entrée désactivée garde sa
        # dernière mesure si Windows l'a encore), sinon « non mesuré » comme le Gestionnaire des tâches
        $r.Impact = Get-StartupImpact $e
        Set-Badge $r 'idle'
        $r.Key = "S|$($e.Approved)|$($e.ValueName)|$UserSid"
        $tg = New-Toggle ([bool]$e.Enabled) $ToggleClick; $tg.DataContext = $r
        $r.Toggle = $tg
        [void]$r.Host.Children.Add($tg)
        $del = [Windows.Controls.Button]::new()
        $del.Style = $Window.FindResource('IconBtn'); $del.Content = [string][char]0xE74D; $del.Margin = New-Thickness 10 0 0 0
        $del.ToolTip = 'Supprimer'; $del.DataContext = $r
        $del.Add_Click($StartupDeleteClick)
        [void]$r.Extra.Children.Add($del)
        ($r.Row.Child.Children[0].Children[1]).TextWrapping = 'Wrap'
        if ($idx -lt $ListMax) { [void]$StartupList.Children.Add($r.Row) } else { [void]$more.Children.Add($r.Row) }
        $idx++
        [void]$StartupRows.Add($r)
        Restore-PendingRow $r $r.Key
        if ($keep.ContainsKey($r.Key) -and "$($keep[$r.Key])" -ne "$($r.Current)") {
            $tg.IsChecked = [bool]$keep[$r.Key]
            Set-Staged $r ([bool]$keep[$r.Key])
        }
    }
    $ms2 = $sw.ElapsedMilliseconds; Add-FoldMore $StartupList $more $entries.Count 'Startup'
    Add-StartupExtra
    $ms3 = $sw.ElapsedMilliseconds; Update-ApplyButton
    Update-PendingBar
    if ($sw.ElapsedMilliseconds -gt 1000) { Write-FileLog ('Applications au démarrage : {0} ms (lecture {1}, lignes {2}, Store et supprimées {3}, bandeau {4})' -f $sw.ElapsedMilliseconds, $ms1, ($ms2 - $ms1), ($ms3 - $ms2), ($sw.ElapsedMilliseconds - $ms3)) 'APP' }
}


# Plans d'alimentation : modèles Windows, plus une copie à identifiant fixe créée par l'application quand le plan n'est pas
# installé (Performances élevées masqué par certains constructeurs, Performances optimales jamais installé par défaut)
$PowerSchemesKey = 'HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
$PowerPlans = [ordered]@{
    Balanced = @('381b4222-f694-41f0-9685-ff5bb260df2e')
    High     = @('8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c', 'b7a4e9c1-4c53-4a1f-9e2b-0a4d53595301')
    Ultimate = @('e9a42b02-d5df-448d-aa00-03f14749eb61', 'b7a4e9c1-4c53-4a1f-9e2b-0a4d53595302')
}
function Get-PowerPlanKey {
    $g = "$(Get-RegValue $PowerSchemesKey 'ActivePowerScheme')".ToLower()
    foreach ($k in $PowerPlans.Keys) { if ($PowerPlans[$k] -contains $g) { return $k } }
    'Other'
}
function Set-PowerPlan([string]$Key) {
    if (-not $PowerPlans.Contains($Key)) { return }
    $pc = "$env:windir\System32\powercfg.exe"; $ids = $PowerPlans[$Key]
    foreach ($id in $ids) { & $pc /setactive $id 2>&1 | Out-Null; if ($LASTEXITCODE -eq 0) { return } }
    # aucun plan installé : copie du modèle Windows sous l'identifiant fixe de l'application, puis activation
    $out = & $pc /duplicatescheme $ids[0] $ids[-1] 2>&1
    if ($LASTEXITCODE -ne 0) { throw ('plan indisponible sur ce poste (powercfg /duplicatescheme : {0})' -f ("$out".Trim())) }
    $out = & $pc /setactive $ids[-1] 2>&1
    if ($LASTEXITCODE -ne 0) { throw ('activation refusée (powercfg /setactive : {0})' -f ("$out".Trim())) }
}

# ---------- DNS des cartes réseau actives (physiques, connectées) : fournisseurs connus et modèles DNS over HTTPS
$DnsProviders = [ordered]@{
    Cloudflare = @{ V4 = @('1.1.1.1', '1.0.0.1'); V6 = @('2606:4700:4700::1111', '2606:4700:4700::1001'); Doh = 'https://cloudflare-dns.com/dns-query' }
    # Quad9 retiré : service arrêté en France depuis le 24/11/2026 (avis opérateur)
    Google     = @{ V4 = @('8.8.8.8', '8.8.4.4'); V6 = @('2001:4860:4860::8888', '2001:4860:4860::8844'); Doh = 'https://dns.google/dns-query' }
    AdGuard    = @{ V4 = @('94.140.14.14', '94.140.15.15'); V6 = @('2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff'); Doh = 'https://dns.adguard-dns.com/dns-query' }
}
# fournisseur en vigueur : DNS IPv4 de la 1re carte active ; DHCP (aucun serveur fixé dans le registre de la carte) = Auto
function Get-DnsProvider {
    # carte active (Ethernet ou Wi-Fi) lue par .NET : instantané, Get-NetAdapter (CIM) figeait l'interface. Celle qui a une
    # passerelle d'abord : carte vEthernet d'un commutateur virtuel Hyper-V comprise (elle porte l'IP et les DNS, la carte
    # physique reliée au commutateur n'en a pas)
    $c = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { "$($_.OperationalStatus)" -eq 'Up' -and "$($_.NetworkInterfaceType)" -in 'Ethernet', 'Wireless80211' -and $_.Description -notmatch '(?i)vpn|tap|loopback' })
    $a = @($c | Where-Object { try { @($_.GetIPProperties().GatewayAddresses | Where-Object { "$($_.Address)" -notin '0.0.0.0', '::' }).Count -gt 0 } catch { $false } })[0]
    if (-not $a) { $a = @($c | Where-Object { $_.Description -notmatch '(?i)virtual|hyper-v' })[0] }
    if (-not $a) { return 'Auto' }
    $static = "$(Get-RegValue "HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.Id)" 'NameServer')".Trim()
    if (-not $static) { return 'Auto' }
    $ips = @($static -split '[ ,]+' | Where-Object { $_ })
    foreach ($k in $DnsProviders.Keys) { if ($DnsProviders[$k].V4 -contains $ips[0]) { return $k } }
    'Other'
}
# DNS fixés par l'utilisateur (Pi-hole, serveur interne...) avant que l'application les remplace : gardés par carte dans
# _etat\dns-precedents.json. Les fournisseurs proposés par l'application n'y entrent jamais (Cloudflare puis Google : les
# serveurs d'origine restent mémorisés) ; carte en automatique : rien à garder, choix « Automatique » dans la liste
$DnsPrevFile = Join-Path (Get-LogPath 'Etat') 'dns-precedents.json'
function Test-DnsCustom([string[]]$Ips) {
    $known = @(foreach ($k in $DnsProviders.Keys) { @($DnsProviders[$k].V4) + @($DnsProviders[$k].V6) })
    @($Ips | Where-Object { $_ -and $_ -notin $known }).Count -gt 0
}
# mémoire après un changement : cartes aux serveurs personnels ajoutées ou mises à jour, les autres inchangées
function Merge-DnsMemory($Old, $Cur) {
    $h = @{}; foreach ($k in @($Old.Keys)) { $h[$k] = $Old[$k] }
    foreach ($k in @($Cur.Keys)) { if (Test-DnsCustom (@($Cur[$k].V4) + @($Cur[$k].V6))) { $h[$k] = $Cur[$k] } }
    $h
}
# serveurs fixés à la main sur chaque carte, lus dans le registre (instantané)
function Get-DnsStatic {
    $h = @{}; $k = Open-RegKey 'HKLM\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'; if (-not $k) { return $h }
    try { $ids = @($k.GetSubKeyNames()) } finally { $k.Close() }
    foreach ($i in $ids) {
        $v = @{}; foreach ($p in 'Tcpip', 'Tcpip6') { $v[$p] = @("$(Get-RegValue "HKLM\SYSTEM\CurrentControlSet\Services\$p\Parameters\Interfaces\$i" 'NameServer')" -split '[ ,]+' | Where-Object { $_ }) }
        if ($v.Tcpip.Count -or $v.Tcpip6.Count) { $h[$i.ToUpperInvariant()] = @{ V4 = $v.Tcpip; V6 = $v.Tcpip6 } }
    }
    $h
}
function Read-DnsMemory {
    $h = @{}; if (-not [IO.File]::Exists($DnsPrevFile)) { return $h }
    try { $o = [IO.File]::ReadAllText($DnsPrevFile) | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = @{ V4 = @($p.Value.V4 | Where-Object { $_ }); V6 = @($p.Value.V6 | Where-Object { $_ }) } } } catch { Write-Ignored 'DNS précédents' $_ }
    $h
}
function Save-DnsMemory {
    try {
        $old = Read-DnsMemory; $new = Merge-DnsMemory $old (Get-DnsStatic); if (-not $new.Count) { return }
        [void][IO.Directory]::CreateDirectory((Split-Path $DnsPrevFile)); Write-FileAtomic $DnsPrevFile (ConvertTo-Json -InputObject ([pscustomobject]$new) -Depth 4)
    } catch { Write-Ignored 'DNS précédents (enregistrement)' $_ }
}
# serveurs mémorisés des cartes connectées, différents de ceux en place ; vide : rien à remettre
function Get-DnsRestorable {
    $h = @{}; $m = Read-DnsMemory; if (-not $m.Count) { return $h }
    $cur = Get-DnsStatic
    foreach ($n in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        $i = "$($n.Id)".ToUpperInvariant(); if ("$($n.OperationalStatus)" -ne 'Up' -or -not $m.ContainsKey($i)) { continue }
        $c = $cur[$i]; $now = $(if ($c) { (@($c.V4) + @($c.V6)) -join ',' } else { '' })
        if ($now -ne ((@($m[$i].V4) + @($m[$i].V6)) -join ',')) { $h[$i] = $m[$i] }
    }
    $h
}
# bouton sous le réglage « Serveurs DNS », visible seulement quand il y a des serveurs à remettre
function Update-DnsPreviousButton {
    $b = $DnsUI.PrevBtn; if (-not $b) { return }
    $h = @{}; try { $h = Get-DnsRestorable } catch { Write-Ignored 'DNS précédents' $_ }
    $b.Visibility = $(if ($h.Count) { 'Visible' } else { 'Collapsed' }); $b.IsEnabled = -not (Test-JobPending 'Dns')
    if ($h.Count) { $b.ToolTip = (@($h.Values | ForEach-Object { (@($_.V4) + @($_.V6)) -join ', ' } | Select-Object -Unique) -join ' ; ') }
}
function Add-DnsPreviousButton($R) {
    $sp = @($R.Row.Child.Children | Where-Object { $_ -is [Windows.Controls.StackPanel] -and [Windows.Controls.Grid]::GetColumn($_) -eq 0 })[0]; if (-not $sp) { return }
    $b = New-Button 'Remettre mes DNS précédents'; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Thickness 0 6 0 4; $b.Tag = $R
    $b.Add_Click({ param($s, $e)
        try { Set-DnsProvider 'Previous'; $DnsUI.Row = $s.Tag; $s.Tag.Staged = $null; Set-Badge $s.Tag 'wait'; $s.IsEnabled = $false; Update-PendingBar }
        catch { Write-UiLog "DNS : $($_.Exception.Message)" 'ERROR'; Show-Info "DNS précédents non remis.`n`n$($_.Exception.Message)" 'Error' } })
    [void]$sp.Children.Add($b); $DnsUI.PrevBtn = $b; Update-DnsPreviousButton
}
# Application en arrière-plan (cartes réseau, DoH, cache DNS : plusieurs secondes, parfois bien plus quand une carte
# se reconfigure ; fait dans l'interface, le retour en automatique figeait la fenêtre sans message). IPv4 et IPv6 appliqués
# séparément : IPv6 seulement sur les cartes où il est activé, erreur IPv6 sans effet sur IPv4.
$DnsScript = @'
$q = $Sync.DnsReq; $r = @{ Done = @(); Warn = @(); Prev = @() }
try {
    # cartes visées : actives ET dotées d'une configuration DNS (pile IP liée). Une carte physique reliée à un commutateur
    # virtuel Hyper-V (WSL, Docker, machines virtuelles) est active mais sans IP : Set-DnsClientServerAddress échouait
    # (« aucun objet MSFT_DNSClientServerAddress ») et tout le changement était refusé. Sa carte vEthernet, qui porte l'IP
    # et la passerelle, est retenue à sa place ; cartes virtuelles sans passerelle (réseau interne WSL) ignorées.
    $dnsIdx = @(Get-DnsClient -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.InterfaceIndex })
    $gwIdx = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway -or $_.IPv6DefaultGateway } | ForEach-Object { [int]$_.InterfaceIndex })
    $phyIdx = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.ifIndex })
    $ad = @(Get-NetAdapter -ErrorAction Stop | Where-Object { "$($_.Status)" -eq 'Up' -and [int]$_.ifIndex -in $dnsIdx -and ([int]$_.ifIndex -in $gwIdx -or ([int]$_.ifIndex -in $phyIdx -and -not $gwIdx.Count)) })
    if (-not $ad.Count) { throw 'aucune carte réseau active avec une configuration IP.' }
    if ($q.Key -notin 'Auto', 'Previous' -and $q.Build -ge 22000) {
        $Sync.DnsStep = 'chiffrement (DNS over HTTPS)'
        foreach ($ip in @($q.V4) + @($q.V6)) {
            try {
                if (Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue) { Set-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $q.Doh -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop }
                else { Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $q.Doh -AllowFallbackToUdp $true -AutoUpgrade $true -ErrorAction Stop }
            } catch { $r.Warn += "chiffrement $ip : $($_.Exception.Message)" }
        }
    }
    $fail = @()
    foreach ($a in $ad) {
        $Sync.DnsStep = "carte $($a.Name)"
        $mem = $null; if ($q.Key -eq 'Previous') { $mem = $q.Prev["$($a.InterfaceGuid)".ToUpperInvariant()]; if (-not $mem) { continue } }
        # une carte en échec n'empêche pas les autres : signalée, le changement n'échoue que si aucune carte n'a pu être réglée
        try {
        # serveurs d'avant notés dans le journal (DNS fixé à la main, Pi-hole, serveur interne : retrouvables pour revenir en arrière)
        try { $old = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ErrorAction Stop) | ForEach-Object { $_.ServerAddresses } | Where-Object { $_ }); $r.Prev += ('{0} : {1}' -f $a.Name, $(if ($old.Count) { $old -join ', ' } else { 'aucun' })) } catch { $null = $_ }
        $v6 = $false; try { $v6 = [bool](Get-NetAdapterBinding -Name $a.Name -ComponentID ms_tcpip6 -ErrorAction Stop).Enabled } catch { $v6 = $false }
        if ($mem) {
            # remise à zéro d'abord : une famille sans serveur mémorisé revient en automatique
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop
            if (@($mem.V4).Count) { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses @($mem.V4) -ErrorAction Stop }
            if (@($mem.V6).Count -and $v6) { try { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses @($mem.V6) -ErrorAction Stop } catch { $r.Warn += "IPv6 sur $($a.Name) : $($_.Exception.Message)" } }
        } elseif ($q.Key -eq 'Auto') {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop
        } else {
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses @($q.V4) -ErrorAction Stop
            if ($v6) { try { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses @($q.V6) -ErrorAction Stop } catch { $r.Warn += "IPv6 sur $($a.Name) : $($_.Exception.Message)" } }
            else { $r.Warn += "IPv6 désactivé sur $($a.Name) : DNS IPv4 seulement" }
        }
        $r.Done += $a.Name
        } catch { $fail += "$($a.Name) : $($_.Exception.Message)" }
    }
    if (-not $r.Done.Count) { throw $(if ($fail.Count) { $fail -join ' ; ' } else { 'la carte dont les serveurs ont été mémorisés n''est pas connectée.' }) }
    foreach ($f in $fail) { $r.Warn += "carte ignorée, $f" }
    $Sync.DnsStep = 'vidage du cache DNS'
    Clear-DnsClientCache -ErrorAction SilentlyContinue
} catch { $r.Error = $_.Exception.Message }
$Sync.DnsRes = $r
'@
function Get-DnsLabel([string]$Key) { $(switch ($Key) { 'Auto' { 'automatique (box / routeur)' } 'Previous' { 'serveurs précédents' } default { $Key } }) }
function Set-DnsProvider([string]$Key) {
    # fournisseur inconnu (ancien choix retiré, « Autre ») : erreur (avant : retour silencieux, ligne « en cours » sans fin)
    if ($Key -notin 'Auto', 'Previous' -and -not $DnsProviders.Contains($Key)) { throw "serveurs DNS « $Key » inconnus de cette version." }
    if (Test-JobPending 'Dns') { throw 'changement de DNS déjà en cours.' }
    # poste du domaine : les contrôleurs de domaine doivent rester ses serveurs DNS (sinon ouverture de session, stratégies
    # de groupe et partages du domaine tombent en panne)
    if ($Key -notin 'Auto', 'Previous') { $dom = try { [bool](Get-CimInstance Win32_ComputerSystem -Property PartOfDomain -ErrorAction Stop).PartOfDomain } catch { $false }
        if ($dom) { throw 'poste joint à un domaine : ses serveurs DNS doivent rester ceux du domaine (DNS public refusé).' } }
    $prev = $(if ($Key -eq 'Previous') { Get-DnsRestorable } else { Save-DnsMemory; @{} })
    if ($Key -eq 'Previous' -and -not $prev.Count) { throw 'aucun serveur DNS mémorisé pour les cartes connectées.' }
    # 2.0.14 : par la file d'attente (un changement de DNS coupait un téléchargement en cours)
    [void](Request-Run @{ Kind = 'Job'; Key = 'Dns'; Ids = @('Dns'); Go = 'Start-DnsJob'; Arg = @{ Key = $Key; Prev = $prev }; Drop = 'Undo-DnsQueued'; Label = "DNS : $(Get-DnsLabel $Key)" })
}
# changement retiré de la file avant son lancement : ligne du réglage remise à sa valeur
function Undo-DnsQueued {
    $row = $DnsUI.Row; $DnsUI.Row = $null
    if ($row) { Set-RowDisplay $row $row.Current; Set-Badge $row 'idle'; Update-PendingBar }
    Update-DnsPreviousButton
}
function Start-DnsJob($A) {
    $Key = $A.Key; $prev = $A.Prev
    $p = $DnsProviders[$Key]
    $Sync.DnsReq = @{ Key = $Key; Prev = $prev; V4 = @($p.V4); V6 = @($p.V6); Doh = $(if ($p) { $p.Doh } else { '' }); Build = $Build }; $Sync.DnsRes = $null; $Sync.DnsStep = 'cartes réseau'
    $DnsUI.Key = $Key; $DnsUI.T0 = [DateTime]::Now
    $lbl = Get-DnsLabel $Key
    Set-BgActivity 'Dns' "DNS : passage en $lbl..." -1 'Application sur les cartes réseau actives'
    if (-not $DnsUI.Timer) {
        $DnsUI.Timer = [Windows.Threading.DispatcherTimer]::new(); $DnsUI.Timer.Interval = [TimeSpan]::FromMilliseconds(500)
        $DnsUI.Timer.Add_Tick({
            if (-not $BgJobs.ContainsKey('Dns')) { $DnsUI.Timer.Stop(); return }
            $el = [int]([DateTime]::Now - $DnsUI.T0).TotalSeconds
            $slow = $(if ($el -ge 15) { '  ·  plus long que prévu : la carte réseau se reconfigure, connexion coupée quelques secondes possible' } else { '' })
            Set-BgActivity 'Dns' ('DNS : passage en {0}  ·  {1}  ·  {2} s{3}' -f (Get-DnsLabel $DnsUI.Key), $Sync.DnsStep, $el, $slow) -1 'Application sur les cartes réseau actives'
        })
    }
    $DnsUI.Timer.Start()
    $BgJobDone['Dns'] = $DnsJobDone
    Start-BgJob 'Dns' $DnsScript
}
$DnsUI = @{ Key = $null; T0 = $null; Timer = $null; Row = $null; PrevBtn = $null }
# fin (enregistrée dans $BgJobDone au lancement : ce fichier est chargé avant 49-arriere-plan)
$DnsJobDone = {
    if ($DnsUI.Timer) { $DnsUI.Timer.Stop() }
    Remove-BgActivity 'Dns'
    $r = $Sync.DnsRes; $key = $DnsUI.Key; $p = $DnsProviders[$key]
    if (-not $r -or $r.Error) {
        $m = $(if ($r) { $r.Error } else { 'opération interrompue' })
        Write-UiLog "DNS : changement impossible - $m" 'ERROR'; Show-Info "Changement des serveurs DNS impossible.`n`n$m" 'Error'
    } else {
        Write-UiLog ('DNS : {0} sur {1}.' -f $(if ($key -in 'Auto', 'Previous') { Get-DnsLabel $key } else { "$key ($($p.V4 -join ', '))" + $(if ($Build -ge 22000) { ', chiffré si possible' } else { '' }) }), (@($r.Done) -join ', ')) 'APP'
        foreach ($w in @($r.Warn)) { if ($w) { Write-UiLog "DNS : $w" 'WARN' } }
        if (@($r.Prev).Count) { Write-UiLog ('DNS : serveurs avant le changement - ' + (@($r.Prev) -join ' ; ')) 'INFO' }
    }
    # Accueil : carte Réseau relue tout de suite (serveurs DNS affichés par carte)
    try { Update-InfoFast -Force } catch { Write-Ignored 'Accueil (réseau)' $_ }
    # Outils : carte du fichier hosts (état du blocage par le DNS AdGuard)
    try { if ($ToolsUI.Built -and $ToolsUI.HostsBody) { Update-HostsCard } } catch { Write-Ignored 'Carte du fichier hosts' $_ }
    # ligne du réglage : valeur relue et état final
    # $row et non $R : PowerShell ne distingue pas la casse, $R écrasait le résultat $r (échec traité comme une réussite)
    if ($DnsUI.Row) { $row = $DnsUI.Row; $DnsUI.Row = $null; $now = try { Get-DnsProvider } catch { $null }; if ($r -and -not $r.Error) { Complete-TweakChange $row $(if ($key -eq 'Previous') { $now } else { $key }) $now } else { $row.Current = $now; Set-RowDisplay $row $now; Set-Badge $row 'error' }; Update-PendingBar }
    Update-DnsPreviousButton
}

# ---------- Bureau à distance : règles du pare-feu (groupe « Bureau à distance », nom indépendant de la langue) activées ou
# désactivées avec le réglage, en arrière-plan (module CIM du pare-feu : une à plusieurs secondes, fenêtre figée avant) ;
# avertissement au Journal en cas d'échec. Le réglage lui-même (registre) est déjà
# écrit et relu : la ligne n'attend pas le pare-feu. Nouvelle demande pendant l'opération : la précédente est arrêtée.
$RdpFwScript = @'
$r = @{ On = [bool]$Sync.RdpFwReq.On; Error = $null }
try {
    if ($r.On) { Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction Stop } else { Disable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction Stop }
} catch { $r.Error = $_.Exception.Message }
$Sync.RdpFwRes = $r
'@
function Start-RdpFirewall([bool]$On) {
    $Sync.RdpFwReq = @{ On = $On }; $Sync.RdpFwRes = $null
    $BgJobDone['RdpFw'] = {
        $r = $Sync.RdpFwRes; $on = [bool]$Sync.RdpFwReq.On
        if ($r -and -not $r.Error) { Write-FileLog ('Bureau à distance : règles du pare-feu {0}.' -f $(if ($on) { 'activées' } else { 'désactivées' })) 'APP'; return }
        Write-Ignored 'Pare-feu du Bureau à distance' $(if ($r) { $r.Error } else { 'opération interrompue' })
        Write-UiLog ('Bureau à distance : règles du pare-feu non {0} ; les régler dans Sécurité Windows > Pare-feu > Autoriser une application via le pare-feu.' -f $(if ($on) { 'activées' } else { 'désactivées' })) 'WARN'
    }
    Start-BgJob 'RdpFw' $RdpFwScript
}

# ---------- « Appliquer les recommandations » : sélection d'un coup des réglages verts ($TweakRec) de l'onglet affiché, à leur
# valeur conseillée ($TweakRecValue). Rien n'est écrit : les lignes passent en « à appliquer » et la confirmation habituelle
# d'« Appliquer la sélection » liste tout. Orange (« selon l'usage ») et rouges (« besoin précis ») : choix ligne par ligne.
# Avant : un menu proposait aussi les orange, et « Conseillé (N) » d'une carte les prenait toujours (localisation, Bureau à
# distance, partages coupés sans que l'utilisateur l'ait voulu)
# avertissements des réglages désactivés qui suppriment des données de l'utilisateur ($TweakDataLoss : Recall), pour les
# confirmations (Appliquer la sélection, restauration d'un instantané, importation d'une configuration) ; Diff : { R ; V }
function Get-TweakDataLossLine($Diff) {
    foreach ($d in @($Diff)) { $id = "$($d.R.Tweak.Id)"; if ($id -and $TweakDataLoss.ContainsKey($id) -and "$($d.V)" -eq 'False') { $TweakDataLoss[$id] } }
}
# lignes de réglage à changer pour ces niveaux : valeur conseillée connue et différente de la valeur actuelle
# $Page : onglet (Perf, Secu, Perso), vide = tous
function Get-RecTarget([string[]]$Levels, [switch]$All, [string]$Page) {
    foreach ($r in @($TweakRows)) {
        # ligne affichée seulement pour retirer une valeur sans effet (Leftover) : jamais réécrite par les recommandations
        if (-not $r.Tweak -or -not $r.Enabled -or $r.Leftover) { continue }
        if ($Page -and "$($r.Tweak.Page)" -ne $Page) { continue }
        $id = "$($r.Tweak.Id)"
        if ($TweakRec[$id] -notin $Levels -or -not $TweakRecValue.ContainsKey($id)) { continue }
        $v = $TweakRecValue[$id]
        if ($r.Tweak.Kind -eq 'Choice') { if (-not @($r.Tweak.Options | Where-Object { "$($_.V)" -eq "$v" -and -not $_.H }).Count) { continue } }
        if ($All -or "$v" -ne "$($r.Current)") { @{ Row = $r; V = $v } }
    }
}
function Select-RecPage([string]$Page) {
    if (-not $Lazy.Done) { New-DeferredPage }
    Write-PerfMark 'rec' $Page; Write-PerfIdle 'rec-idle' $Page
    # lignes déjà choisies à leur valeur conseillée : pas recomptées
    $t = @(Get-RecTarget @('V') -Page $Page | Where-Object { "$($_.Row.Staged)" -ne "$($_.V)" })
    if (-not $t.Count) { Show-Toast 'Rien à changer : ces réglages sont déjà comme conseillé ou sélectionnés'; return }
    $script:StageBatch = $true
    try { foreach ($x in $t) { Set-RowDisplay $x.Row $x.V; Set-Staged $x.Row $x.V } } finally { $script:StageBatch = $false; Update-ApplyButton }
    Write-UiLog ('Recommandations : {0} {1} en attente, à valider par « Appliquer la sélection ».' -f $t.Count, (Get-Plural $t.Count 'réglage' 'réglages')) 'APP'
    Show-Toast ('{0} {1} : valider par « Appliquer la sélection »' -f $t.Count, (Get-Plural $t.Count 'réglage sélectionné' 'réglages sélectionnés'))
}
$Ui.UndoSelBtn.Add_Click({ Clear-StagedSelection -SettingsOnly })
# « Annuler la sélection en attente » : tout ce qui serait appliqué par « Appliquer la sélection » est retiré pour de bon
# (réglages et applications au démarrage remis à leur valeur actuelle, cases du nettoyage et des applications décochées),
# vérifié ensuite : le bouton du bas repasse à « Appliquer la sélection » grisé
# -SettingsOnly : « Annuler les changements » du pied des onglets de réglages, réglages seulement (le nettoyage coché reste)
function Clear-StagedSelection([switch]$SettingsOnly) {
    $n = 0
    foreach ($r in @(Get-StagedRow)) {
        $r.Staged = $null; $n++
        try { Set-RowDisplay $r $r.Current } catch { Write-Ignored 'Annulation de la sélection (affichage)' $_ }
        Set-Badge $r $(if ($r.Pending) { 'pending' } elseif ($r.BadgeState) { $r.BadgeState } else { 'idle' })
    }
    if (-not $SettingsOnly) { foreach ($k in @(Get-CleanSelection)) { $CleanUI[$k].Check.IsChecked = $false; $n++ } }
    if ($GroupUI) { foreach ($g in @($GroupUI.Keys)) { try { Update-GroupState $g } catch { Write-Ignored 'Annulation de la sélection (nettoyage)' $_ } } }
    try { Update-CleanSummary } catch { Write-Ignored 'Annulation de la sélection (résumé du nettoyage)' $_ }
    Update-ApplyButton
    $left = @(Get-StagedRow).Count + $(if ($SettingsOnly) { 0 } else { @(Get-CleanSelection).Count })
    if ($left) { Write-UiLog ("Annulation de la sélection : $left " + (Get-Plural $left 'élément encore sélectionné.' 'éléments encore sélectionnés.')) 'WARN'; Show-Toast 'Sélection incomplètement annulée (voir le Journal)' $false }
    elseif ($SettingsOnly) { Write-UiLog ('Changements annulés : {0} {1} remis à leur valeur actuelle.' -f $n, (Get-Plural $n 'réglage' 'réglages')) 'APP'; Show-Toast 'Changements annulés : réglages inchangés' }
    else { Write-UiLog ('Sélection annulée : {0} {1} retiré{2}, rien ne sera appliqué.' -f $n, (Get-Plural $n 'élément' 'éléments'), $(if ($n -gt 1) { 's' } else { '' })) 'APP'; Show-Toast 'Sélection annulée : rien ne sera appliqué' }
}
