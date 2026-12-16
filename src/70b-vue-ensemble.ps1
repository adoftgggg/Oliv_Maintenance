# ---------- Accueil, vue d'ensemble : une carte par besoin du poste (mises à jour Windows, constructeur, logiciels,
# nettoyage, performances, état du poste), état en une ligne colorée et l'action qui y répond. Mode Simple (sélecteur de
# l'en-tête) : Accueil = cette vue d'ensemble seule, et le Journal ; mode Expert : tous les onglets, Accueil d'origine
# (moniteur d'activité et cartes détaillées, sans vue d'ensemble). Choix enregistré dans HKCU\Software\Oliv_Maintenance\Affichage (valeur Mode, gardé aux mises à jour)
$OvUI = @{ Cards = @{}; Mode = 'Expert' }
$OvRegKey = 'HKCU\Software\Oliv_Maintenance\Affichage'
# nettoyage en un clic : tout ce qui est mesuré, sauf ce qui n'a pas de retour arrière ou sert encore (corbeilles,
# Windows.old, points de restauration, captures de Recall) et le préchargement (Prefetch : démarrages plus lents ensuite)
$OvCleanSkip = @('Recycle', 'WindowsOld', 'RestorePoints', 'RecallData', 'Prefetch')
# onglets du mode Simple
$OvSimplePages = @('Info', 'Log', 'Settings')
# pages sans onglet : Journal, ouvert par l'icône de l'en-tête
$NoTabPages = @('Log')

function Format-OvAge($T) {
    if (-not $T) { return '' }
    try { $d = [DateTime]$T } catch { return '' }
    $m = [int][math]::Floor(([DateTime]::Now - $d).TotalMinutes)
    if ($m -lt 1) { 'à l''instant' } elseif ($m -lt 60) { "il y a $m min" } elseif ($m -lt 1440) { 'il y a {0} h' -f [math]::Floor($m / 60) } else { $j = [math]::Floor($m / 1440); 'il y a {0} {1}' -f $j, (Get-Plural $j 'jour' 'jours') }
}
# éléments du nettoyage en un clic : mesurés, non vides, hors liste écartée
function Get-OvCleanId([string[]]$Ids, $Sizes, [string[]]$Skip) {
    @($Ids | Where-Object { $_ -and $Skip -notcontains $_ -and $Sizes.ContainsKey($_) -and [double]$Sizes[$_] -gt 0 })
}
# réglages de l'optimisation en un clic : recommandations vertes, et orange du groupe Performances et alimentation
function Test-OvPerfTweak([string]$Rec, [string]$Group) { $Rec -eq 'V' -or ($Rec -eq 'O' -and $Group -eq 'Performances et alimentation') }
function Get-OvPerfTarget {
    @(Get-RecTarget @('V', 'O') | Where-Object { Test-OvPerfTweak $TweakRec["$($_.Row.Tweak.Id)"] "$($_.Row.Tweak.Group)" } | Where-Object { -not $TweakDataLoss.ContainsKey("$($_.Row.Tweak.Id)") })
}

# ---------- cartes
function New-OvCard([string]$Key, [string]$Title, [int]$Glyph, [string]$Page) {
    $bd = [Windows.Controls.Border]::new(); $bd.CornerRadius = [Windows.CornerRadius]::new(10); $bd.BorderThickness = New-Thickness 1 1 1 1
    $bd.Padding = New-Thickness 16 12 16 14; $bd.Margin = New-Thickness 0 0 12 12
    $bd.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'PanelBrush'); $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $dp = [Windows.Controls.DockPanel]::new(); $bd.Child = $dp
    # en-tête : icône, titre, lien vers le détail (onglet de la fonction ; en mode Simple, passe en mode Expert)
    $hd = [Windows.Controls.DockPanel]::new(); [Windows.Controls.DockPanel]::SetDock($hd, 'Top'); [void]$dp.Children.Add($hd)
    $go = New-Button 'Détail'; $go.Height = 26; $go.Padding = New-Thickness 10 0 10 0; $go.Tag = $Page; $go.ToolTip = 'Voir le détail (mode Expert)'
    $go.Add_Click({ param($s, $e) Show-OvDetail "$($s.Tag)" }); [Windows.Controls.DockPanel]::SetDock($go, 'Right'); [void]$hd.Children.Add($go)
    $ic = [Windows.Controls.TextBlock]::new(); $ic.Text = [string][char]$Glyph; $ic.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ic.FontSize = 16; $ic.Margin = New-Thickness 0 0 10 0; $ic.VerticalAlignment = 'Center'
    $ic.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush'); [void]$hd.Children.Add($ic)
    $ti = New-Text $Title; $ti.FontSize = 14; $ti.FontWeight = [Windows.FontWeights]::SemiBold; $ti.VerticalAlignment = 'Center'; [void]$hd.Children.Add($ti)
    # bouton d'action en bas
    $btn = New-Button '' 'PrimaryBtn'; $btn.Margin = New-Thickness 0 10 0 0; $btn.HorizontalAlignment = 'Left'; $btn.Tag = $Key
    $btn.Add_Click({ param($s, $e) Invoke-OvAction "$($s.Tag)" }); [Windows.Controls.DockPanel]::SetDock($btn, 'Bottom'); [void]$dp.Children.Add($btn)
    # état : pastille et texte principal, détail en gris
    $st = [Windows.Controls.StackPanel]::new(); $st.Margin = New-Thickness 26 8 0 0; [void]$dp.Children.Add($st)
    $row = [Windows.Controls.StackPanel]::new(); $row.Orientation = 'Horizontal'; [void]$st.Children.Add($row)
    $dot = [Windows.Shapes.Ellipse]::new(); $dot.Width = 10; $dot.Height = 10; $dot.Margin = New-Thickness 0 0 8 0; $dot.VerticalAlignment = 'Center'; [void]$row.Children.Add($dot)
    $main = New-Text ''; $main.FontSize = 15; $main.FontWeight = [Windows.FontWeights]::SemiBold; $main.TextWrapping = 'Wrap'; [void]$row.Children.Add($main)
    $sub = New-Text '' 'Muted'; $sub.TextWrapping = 'Wrap'; $sub.Margin = New-Thickness 0 4 0 0; [void]$st.Children.Add($sub)
    $OvUI.Cards[$Key] = @{ Card = $bd; Dot = $dot; Main = $main; Sub = $sub; Btn = $btn; Go = $go; Sig = '' }
    $bd
}
function Initialize-Overview {
    if ($OvUI.Root) { return }
    $root = [Windows.Controls.StackPanel]::new(); $root.Margin = New-Thickness 0 0 0 6; $OvUI.Root = $root
    $hd = [Windows.Controls.DockPanel]::new(); $hd.Margin = New-Thickness 2 0 12 10; [void]$root.Children.Add($hd)
    $all = New-Button 'Tout vérifier' 'ActionBtn'; $all.ToolTip = 'Recherche les mises à jour (Windows, constructeur, logiciels) et mesure l''espace à nettoyer'
    $all.Add_Click({ Invoke-OvCheckAll }); [Windows.Controls.DockPanel]::SetDock($all, 'Right'); [void]$hd.Children.Add($all); $OvUI.All = $all
    $t = New-Text 'Vue d''ensemble'; $t.FontSize = 16; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.VerticalAlignment = 'Center'; [void]$hd.Children.Add($t)
    $OvUI.Head = New-Text '' 'Muted'; $OvUI.Head.Margin = New-Thickness 14 2 0 0; $OvUI.Head.VerticalAlignment = 'Center'; [void]$hd.Children.Add($OvUI.Head)
    $g = [Windows.Controls.Primitives.UniformGrid]::new(); $g.Columns = 3; $OvUI.Grid = $g; [void]$root.Children.Add($g)
    foreach ($c in @(@('Wu', 'Mises à jour Windows', 0xE895, 'Info'), @('Oem', 'Mises à jour constructeur', 0xE896, 'Info'), @('Soft', 'Logiciels', 0xE71D, 'Apps'),
                     @('Clean', 'Fichiers inutiles', 0xE74D, 'Maint'), @('Perf', 'Performances', 0xE945, 'Perf'), @('State', 'État du poste', 0xE9D9, 'Info'))) {
        [void]$g.Children.Add((New-OvCard $c[0] $c[1] $c[2] $c[3]))
    }
    # 3 colonnes, 2 sur une fenêtre étroite
    $g.Add_SizeChanged({ param($s, $e) $n = $(if ($e.NewSize.Width -lt 900) { 2 } else { 3 }); if ($s.Columns -ne $n) { $s.Columns = $n } })
    $sp = $Ui.ActGrid.Parent; $sp.Children.Insert(0, $root)
}
# état d'une carte : Lvl (ok, warn, err, busy, idle), texte principal, détail, bouton (texte, actif)
function Get-OvState([string]$Key) {
    switch ($Key) {
        'Wu' {
            $w = $Sync.WuPending
            if (Test-WuInstallBusy) { return @{ Lvl = 'busy'; Main = 'Installation en cours'; Sub = 'Avancement en bas de la fenêtre'; Btn = 'Installer'; On = $false } }
            if ($Sync.WuSearching) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = 'Windows Update interroge les serveurs de Microsoft'; Btn = 'Rechercher'; On = $false } }
            if (-not $w) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = ''; Btn = 'Rechercher'; On = $true } }
            if ($w.Error) { return @{ Lvl = 'err'; Main = 'Lecture impossible'; Sub = "$($w.Error)"; Btn = 'Rechercher'; On = $true } }
            $n = @($w.Items | Where-Object { $_ }).Count; $rb = @($w.Reboot | Where-Object { $_ }).Count
            $age = Format-OvAge $(if ($w.OwnScan) { $w.OwnScan } else { $w.LastScan })
            if ($n) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles'); Sub = (@($w.Items | Select-Object -First 2 | ForEach-Object { Get-WuShortTitle $_ }) -join ' ; ') + $(if ($n -gt 2) { ' ...' } else { '' }); Btn = 'Installer'; On = [bool]$InfoUI.WuBtn.IsEnabled } }
            if ($rb) { return @{ Lvl = 'warn'; Main = 'Redémarrage requis'; Sub = '{0} {1}, finalisée{2} au redémarrage' -f $rb, (Get-Plural $rb 'mise à jour installée' 'mises à jour installées'), $(if ($rb -gt 1) { 's' } else { '' }); Btn = 'Rechercher'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = $(if ($age) { "Vérifié $age" } else { '' }); Btn = 'Rechercher'; On = $true }
        }
        'Oem' {
            $r = $Sync.OemResult
            if ($Sync.OemInstalling -or (Test-OemInstallBusy)) { return @{ Lvl = 'busy'; Main = 'Installation en cours'; Sub = 'Pilotes, BIOS, firmware : ne pas éteindre le poste'; Btn = 'Installer'; On = $false } }
            if ($Sync.OemRunning) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = "$($Sync.OemStep)"; Btn = 'Rechercher'; On = $false } }
            if (-not $r) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = 'Pilotes, BIOS et firmware du fabricant'; Btn = 'Rechercher'; On = $true } }
            $n = @($r.Items | Where-Object { $_ -and $_.Id }).Count; $age = Format-OvAge $r.Time
            $vend = "$(if ($r.Vendor) { $r.Vendor } else { 'Constructeur' })"
            if ($n) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'mise à jour disponible' 'mises à jour disponibles'); Sub = '{0}{1}' -f $vend, $(if ($r.Tool) { " · $($r.Tool)" } else { '' }); Btn = 'Installer'; On = [bool]$InfoUI.OemInstBtn.IsEnabled } }
            if ($r.Error -and -not $r.WuDone) { return @{ Lvl = 'err'; Main = 'Recherche impossible'; Sub = "$($r.Error)"; Btn = 'Rechercher'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = '{0}{1}' -f $vend, $(if ($age) { " · vérifié $age" } else { '' }); Btn = 'Rechercher'; On = $true }
        }
        'Soft' {
            $r = $Sync.WgResult
            if (Test-SoftUpgrading) { return @{ Lvl = 'busy'; Main = 'Mise à jour en cours'; Sub = 'Un logiciel après l''autre'; Btn = 'Mettre à jour'; On = $false } }
            if ($Sync.WgRunning -and -not $Sync.WgListOnly) { return @{ Lvl = 'busy'; Main = 'Recherche en cours'; Sub = 'winget et Microsoft Store'; Btn = 'Rechercher'; On = $false } }
            if (-not $r) { return @{ Lvl = 'idle'; Main = 'Pas encore vérifié'; Sub = 'Logiciels installés (winget, Microsoft Store)'; Btn = 'Rechercher'; On = -not $Sync.WgRunning } }
            if ($r.Error) { return @{ Lvl = 'err'; Main = 'Recherche impossible'; Sub = "$($r.Error)"; Btn = 'Rechercher'; On = $true } }
            $up = @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] }); $age = Format-OvAge (Get-SoftSearchStamp $r)
            if ($up.Count) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $up.Count, (Get-Plural $up.Count 'logiciel à mettre à jour' 'logiciels à mettre à jour'); Sub = (@($up | Select-Object -First 3 | ForEach-Object { Get-SoftShortName $_.Name }) -join ', ') + $(if ($up.Count -gt 3) { ' ...' } else { '' }); Btn = 'Mettre à jour'; On = -not $Sync.WgRunning } }
            return @{ Lvl = 'ok'; Main = 'À jour'; Sub = '{0} {1}{2}' -f @($r.Apps).Count, (Get-Plural @($r.Apps).Count 'logiciel' 'logiciels'), $(if ($age) { " · vérifié $age" } else { '' }); Btn = 'Rechercher'; On = -not $Sync.WgRunning }
        }
        'Clean' {
            if ($Sync.Running -and @($Sync.Selected) -contains 'Clean') { return @{ Lvl = 'busy'; Main = 'Nettoyage en cours'; Sub = 'Bilan affiché à la fin'; Btn = 'Nettoyer'; On = $false } }
            if (-not $Sync.CleanScanAt) { return @{ Lvl = 'idle'; Main = 'Pas encore mesuré'; Sub = 'Fichiers temporaires, caches, journaux...'; Btn = 'Mesurer'; On = $true } }
            $ids = @(Get-OvCleanId @($CleanUI.Keys) $Sync.CleanSizes $OvCleanSkip); $sum = [double]0; foreach ($id in $ids) { $sum += [double]$Sync.CleanSizes[$id] }
            if (-not $Sync.CleanScanDone) { return @{ Lvl = 'busy'; Main = 'Mesure en cours'; Sub = $(if ($sum -gt 0) { '{0} trouvés pour l''instant' -f (Format-SizeUi $sum) } else { '' }); Btn = 'Nettoyer'; On = $false } }
            if ($sum -lt 1MB) { return @{ Lvl = 'ok'; Main = 'Rien à nettoyer'; Sub = 'Mesuré ' + (Format-OvAge $Sync.CleanScanAt); Btn = 'Mesurer'; On = $true } }
            return @{ Lvl = $(if ($sum -ge 500MB) { 'warn' } else { 'ok' }); Main = '{0} à libérer' -f (Format-SizeUi $sum); Sub = '{0} {1} · corbeilles et Windows.old non touchés' -f $ids.Count, (Get-Plural $ids.Count 'élément' 'éléments'); Btn = 'Nettoyer'; On = $true }
        }
        'Perf' {
            if ($Sync.Running -and @($Sync.Selected) -contains 'Optimize') { return @{ Lvl = 'busy'; Main = 'Optimisation en cours'; Sub = 'Optimisation du disque système'; Btn = 'Optimiser'; On = $false } }
            $last = "$($Ui.OptimizeLast.Text)".Trim()
            $sub = 'Réglages de Windows conseillés et optimisation du disque' + $(if ($last) { " · disque : $last" } else { '' })
            if (-not @($TweakRows).Count) { return @{ Lvl = 'idle'; Main = 'Réglages et disque'; Sub = $sub; Btn = 'Optimiser'; On = $true } }
            $n = @(Get-OvPerfTarget).Count
            if ($n) { return @{ Lvl = 'warn'; Main = '{0} {1}' -f $n, (Get-Plural $n 'réglage à optimiser' 'réglages à optimiser'); Sub = $sub; Btn = 'Optimiser'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'Réglages optimisés'; Sub = $sub; Btn = 'Optimiser le disque'; On = $true }
        }
        'State' {
            # points du diagnostic rapide en rouge ou orange (antivirus, pare-feu, BitLocker, disques...) et espace disque
            $bad = @(); $lvl = 'ok'
            foreach ($it in @($Sync.Diag.Items)) {
                if (-not $it -or "$($it.K)" -like 'Dernière mise à jour*') { continue }
                if ("$($it.B)" -eq 'ErrFgBrush') { $lvl = 'err'; $bad += "$($it.K)" } elseif ("$($it.B)" -eq 'WarnFgBrush') { if ($lvl -ne 'err') { $lvl = 'warn' }; $bad += "$($it.K)" }
            }
            try {
                $d = [IO.DriveInfo]::new($env:SystemDrive.TrimEnd(':'))
                $fr = [double]$d.AvailableFreeSpace; $pct = 100 * $fr / [math]::Max([double]1, [double]$d.TotalSize)
                if ($pct -lt 10 -or $fr -lt 10GB) { if ($lvl -ne 'err') { $lvl = 'warn' }; $bad += ('{0} presque plein ({1} libres)' -f $env:SystemDrive, (Format-SizeUi $fr)) }
            } catch { Write-Ignored 'Vue d''ensemble (espace disque)' $_ }
            $rs = $null; try { $rs = Get-RebootState } catch { $rs = $null }
            if ($rs -and @($rs.Why).Count) { if ($lvl -ne 'err') { $lvl = 'warn' }; $bad += 'redémarrage en attente' }
            if (-not $Sync.Diag) { return @{ Lvl = 'busy'; Main = 'Analyse en cours'; Sub = (@($bad) -join ', '); Btn = 'Actualiser'; On = $false } }
            if ($bad.Count) { return @{ Lvl = $lvl; Main = '{0} {1}' -f $bad.Count, (Get-Plural $bad.Count 'point à vérifier' 'points à vérifier'); Sub = (@($bad | Select-Object -Unique) -join ', '); Btn = 'Actualiser'; On = $true } }
            return @{ Lvl = 'ok'; Main = 'Rien à signaler'; Sub = 'Protection, disques et stabilité vérifiés ' + (Format-OvAge $Sync.Diag.Stamp); Btn = 'Actualiser'; On = $true }
        }
    }
}
# rafraîchissement (minuteur, Accueil affiché) : textes et couleurs changés seulement si l'état a changé
function Update-Overview {
    if (-not $OvUI.Root -or $OvUI.Mode -ne 'Simple') { return }
    # mesure du nettoyage lancée à la 1re ouverture de l'Accueil (comme l'onglet Maintenance)
    if (-not $Sync.CleanScanAt -and $Sync.Started) { try { Start-CleanScan } catch { Write-Ignored 'Vue d''ensemble (calcul du nettoyage)' $_ } }
    $nWarn = 0; $nBusy = 0
    foreach ($k in @($OvUI.Cards.Keys)) {
        $c = $OvUI.Cards[$k]; $s = $null
        try { $s = Get-OvState $k } catch { Write-Ignored "Vue d'ensemble ($k)" $_; continue }
        if (-not $s) { continue }
        if ($s.Lvl -in 'warn', 'err') { $nWarn++ } elseif ($s.Lvl -eq 'busy') { $nBusy++ }
        $sig = '{0}|{1}|{2}|{3}|{4}' -f $s.Lvl, $s.Main, $s.Sub, $s.Btn, $s.On
        if ($sig -eq $c.Sig) { continue }
        $c.Sig = $sig
        $br = $(switch ($s.Lvl) { 'ok' { 'OkFgBrush' } 'warn' { 'WarnFgBrush' } 'err' { 'ErrFgBrush' } 'busy' { 'AccentBrush' } default { 'MutedBrush' } })
        $c.Dot.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $br)
        $c.Main.Text = $s.Main; $c.Main.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($s.Lvl -eq 'idle') { 'FgBrush' } else { $br }))
        $c.Sub.Text = "$($s.Sub)"; $c.Sub.Visibility = $(if ($s.Sub) { 'Visible' } else { 'Collapsed' })
        $c.Btn.Content = $s.Btn; $c.Btn.IsEnabled = [bool]$s.On
        # action principale mise en avant seulement quand il y a quelque chose à faire
        $c.Btn.Style = $Window.FindResource($(if ($s.Lvl -in 'warn', 'err', 'idle') { 'PrimaryBtn' } else { 'ActionBtn' }))
    }
    $OvUI.Head.Text = $(if ($nWarn) { '{0} {1}' -f $nWarn, (Get-Plural $nWarn 'besoin' 'besoins') } elseif ($nBusy) { 'vérification en cours' } else { 'tout est en ordre' })
    $OvUI.Head.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($nWarn) { 'WarnFgBrush' } elseif ($nBusy) { 'MutedBrush' } else { 'OkFgBrush' }))
}
function Request-OvUpdate { foreach ($c in $OvUI.Cards.Values) { $c.Sig = '' }; try { Update-Overview } catch { Write-Ignored 'Vue d''ensemble' $_ } }
# bouton d'une carte : la même action que dans l'onglet de la fonction (mêmes confirmations, même file d'attente)
function Invoke-OvAction([string]$Key) {
    $s = Get-OvState $Key; $click = [Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent)
    switch ($Key) {
        'Wu' { if ($s.Btn -eq 'Installer') { $InfoUI.WuBtn.RaiseEvent($click) } else { [void](Start-WuOnlineSearch) } }
        'Oem' { if ($s.Btn -eq 'Installer') { $InfoUI.OemInstBtn.RaiseEvent($click) } else { Start-OemScan } }
        'Soft' { if ($s.Btn -eq 'Mettre à jour') { Invoke-SoftUpgrade @(Get-SoftUpdate | Where-Object { -not $SoftExcl[(Get-SoftKey $_)] }) } else { Start-SoftSearch } }
        'Clean' { if ($s.Btn -eq 'Nettoyer') { Invoke-OvClean } else { Start-CleanScan } }
        'Perf' { Invoke-OvOptimize }
        'State' { Start-DiagCollector; Show-Toast 'État du poste : nouvelle analyse lancée' }
    }
    Request-OvUpdate
}
# « Tout vérifier » : Windows Update et constructeur (recherche commune), logiciels, mesure du nettoyage, état du poste
function Invoke-OvCheckAll {
    try { Start-AllUpdateSearch } catch { Write-Ignored 'Tout vérifier (mises à jour)' $_ }
    try { if (-not $Sync.WgRunning) { Start-SoftSearch } } catch { Write-Ignored 'Tout vérifier (logiciels)' $_ }
    try { if ($Sync.CleanScanDone -or -not $Sync.CleanScanAt) { Start-CleanScan } } catch { Write-Ignored 'Tout vérifier (nettoyage)' $_ }
    try { Start-DiagCollector } catch { Write-Ignored 'Tout vérifier (état du poste)' $_ }
    Write-UiLog 'Vue d''ensemble : vérification complète lancée (mises à jour Windows, constructeur, logiciels, nettoyage, état du poste).' 'APP'
    Show-Toast 'Vérification lancée : les cartes se mettent à jour au fil des résultats'
    Request-OvUpdate
}
function Invoke-OvClean {
    $ids = @(Get-OvCleanId @($CleanUI.Keys) $Sync.CleanSizes $OvCleanSkip)
    if (-not $ids.Count) { Show-Toast 'Rien à nettoyer'; return }
    $sum = [double]0; foreach ($id in $ids) { $sum += [double]$Sync.CleanSizes[$id] }
    $lines = @($ids | Sort-Object { -[double]$Sync.CleanSizes[$_] } | ForEach-Object { '{0} / {1}  ·  {2}' -f $CleanUI[$_].Group, $CleanUI[$_].Item.Label, (Format-SizeUi $Sync.CleanSizes[$_]) })
    $foot = 'Corbeilles, Windows.old, points de restauration, captures de Recall et préchargement ne sont pas touchés (à choisir dans l''onglet Maintenance). Les navigateurs ouverts gardent leur cache en cours d''utilisation.'
    if (-not (Confirm-List ('Libérer environ {0} ?' -f (Format-SizeUi $sum)) $lines $foot 'Nettoyer' 'ActionBtn')) { return }
    [void](Request-Run @{ Kind = 'Worker'; Ids = @('Clean'); Params = @{ Clean = $ids }; Label = 'Nettoyage' })
}
# optimisation en un clic : réglages conseillés (appliqués tout de suite, instantané des réglages d'avant enregistré, comme
# « Appliquer la sélection ») puis optimisation du disque système (TRIM ou défragmentation) dans la file d'attente
function Invoke-OvOptimize {
    if (-not $Lazy.Done) {
        if ($Lazy.Steps -and (Test-LazyWait)) { Show-Toast 'Lecture des réglages de Windows en cours : réessayer dans quelques secondes' $false; return }
        $Window.Cursor = [Windows.Input.Cursors]::Wait
        try { New-DeferredPage } finally { $Window.Cursor = $null }
    }
    $tg = @(Get-OvPerfTarget)
    $lines = @($tg | ForEach-Object { '{0} : {1}' -f $_.Row.Tweak.Label, (Format-TweakValue $_.Row.Tweak $_.V) }) + @('Optimisation du disque système (TRIM sur SSD, défragmentation sur disque dur)')
    $head = $(if ($tg.Count) { 'Appliquer {0} {1} et optimiser le disque ?' -f $tg.Count, (Get-Plural $tg.Count 'réglage conseillé' 'réglages conseillés') } else { 'Réglages déjà optimisés. Optimiser le disque système ?' })
    $foot = 'Réglages conseillés : pastilles vertes de tous les onglets et orange de « Performances et alimentation ». Les réglages d''avant sont enregistrés (Paramètres > Instantanés) pour revenir en arrière.'
    if (-not (Confirm-List $head $lines $foot 'Optimiser' 'ActionBtn')) { return }
    if ($tg.Count) {
        Save-TweakSnapshot 'Avant optimisation' @($tg | ForEach-Object { '{0} : {1} > {2}' -f $_.Row.Tweak.Label, (Format-TweakValue $_.Row.Tweak $_.Row.Current), (Format-TweakValue $_.Row.Tweak $_.V) })
        foreach ($x in $tg) { Invoke-TweakChange $x.Row $x.V }
        Update-ApplyButton
        Write-UiLog ('Optimisation : {0} {1}.' -f $tg.Count, (Get-Plural $tg.Count 'réglage conseillé appliqué' 'réglages conseillés appliqués')) 'OK'
    }
    Request-Task 'Optimize'
}
# lien « Détail » : onglet de la fonction (mode Expert si besoin)
function Show-OvDetail([string]$Page) {
    # cartes détaillées de l'Accueil masquées en mode Simple : détail = mode Expert
    if ($OvUI.Mode -eq 'Simple') { Set-AppMode 'Expert' }
    if ($Page -eq 'Info') {
        Show-Page 'Info'; try { $Ui.InfoGrid.BringIntoView() } catch { Write-Ignored 'Vue d''ensemble (détail)' $_ }
        return
    }
    Show-Page $Page
    if ($Page -eq 'Apps') { Set-AppsMode 'Upd' }
}

# ---------- mode Simple / Expert
function Get-AppMode { $v = "$(Get-RegValue $OvRegKey 'Mode')"; $(if ($v -eq 'Simple') { 'Simple' } else { 'Expert' }) }
function Set-AppMode([string]$Mode, [switch]$Quiet) {
    $OvUI.Mode = $(if ($Mode -eq 'Simple') { 'Simple' } else { 'Expert' }); $simple = $OvUI.Mode -eq 'Simple'
    foreach ($p in $PageNames) { $Ui["Nav$p"].Visibility = $(if (Test-NavShown $p $OvUI.Mode) { 'Visible' } else { 'Collapsed' }) }
    # Accueil en mode Simple : vue d'ensemble seulement (moniteur d'activité et cartes détaillées masqués)
    $Ui.ActGrid.Visibility = $(if ($simple) { 'Collapsed' } else { 'Visible' }); $Ui.InfoGrid.Visibility = $Ui.ActGrid.Visibility
    if ($OvUI.Root) { $OvUI.Root.Visibility = $(if ($simple) { 'Visible' } else { 'Collapsed' }) }
    foreach ($k in 'Simple', 'Expert') {
        $on = $OvUI.Mode -eq $k
        $Ui["Mode$k"].SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($on) { 'AccentBrush' } else { 'BgBrush' }))
        $Ui["Mode$($k)Text"].SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $(if ($on) { 'OnAccentBrush' } else { 'MutedBrush' }))
        $Ui["Mode$($k)Text"].FontWeight = $(if ($on) { [Windows.FontWeights]::SemiBold } else { [Windows.FontWeights]::Normal })
    }
    if (-not $Quiet) {
        try { $k = Open-RegKey $OvRegKey $true $true; try { $k.SetValue('Mode', $OvUI.Mode) } finally { $k.Close() } } catch { Write-FileLog "Mode d'affichage : $($_.Exception.Message)" 'WARN' }
        Write-UiLog $(if ($simple) { 'Mode Simple : vue d''ensemble et actions essentielles.' } else { 'Mode Expert : tous les onglets.' }) 'APP'
        Show-Toast $(if ($simple) { 'Mode Simple : l''essentiel sur l''Accueil' } else { 'Mode Expert : tous les onglets affichés' })
    }
    # onglet affiché masqué par le mode Simple : retour à l'Accueil ; trait sous l'onglet replacé (onglets décalés)
    if ($simple -and $Sync.CurPage -and $Sync.CurPage -notin $OvSimplePages) { Show-Page 'Info' }
    elseif ($Sync.CurPage -and $Sync.CurPage -ne 'Settings') { [void]$Window.Dispatcher.BeginInvoke([Action]{ try { Move-TabIndicator "$($Sync.CurPage)" $false } catch { Write-Ignored 'Mode d''affichage' $_ } }, [Windows.Threading.DispatcherPriority]::Loaded) }
    Request-OvUpdate
}
# onglet demandé hors du mode Simple (raccourci Ctrl+chiffre, recherche, notification) : passage au mode Expert
function Test-PageAllowed([string]$Name, [string]$Mode) { $Mode -ne 'Simple' -or $Name -in $OvSimplePages }
# onglet affiché : page avec onglet, permise par le mode, non masquée dans les Paramètres (avant : le mode Expert
# réaffichait les onglets masqués, et les Paramètres réaffichaient en mode Simple les onglets du mode Expert)
function Test-NavShown([string]$Page, [string]$Mode) {
    [bool]($Page -notin $NoTabPages -and -not ($HiddenTabs -and $HiddenTabs.Contains($Page)) -and (Test-PageAllowed $Page $Mode))
}
function Initialize-AppMode {
    $Ui.ModeSimple.Add_MouseLeftButtonUp({ if ($OvUI.Mode -ne 'Simple') { Set-AppMode 'Simple' } })
    $Ui.ModeExpert.Add_MouseLeftButtonUp({ if ($OvUI.Mode -ne 'Expert') { Set-AppMode 'Expert' } })
    Set-AppMode (Get-AppMode) -Quiet
    # aucun mode encore choisi (1er démarrage, ou 1er démarrage d'une version qui le propose) : question posée une fois la
    # fenêtre affichée (minuteur, Watch-AppModeChoice)
    $OvUI.AskMode = -not (Test-AppModeChosen "$(Get-RegValue $OvRegKey 'Mode')")
}
function Test-AppModeChosen([string]$Value) { $Value -in 'Simple', 'Expert' }
# question du 1er démarrage : mode Simple ou Expert, et comment en changer ; fenêtre fermée sans choix : mode Expert gardé
# pour cette fois, question reposée au démarrage suivant
function Request-AppModeChoice {
    $msg = "Quel affichage préférez-vous ?`n`nSimple : une vue d'ensemble du poste et les actions essentielles en un clic (mises à jour de Windows, du constructeur et des logiciels, nettoyage des fichiers inutiles, optimisation des performances).`n`nExpert : tous les onglets et tous les réglages, pour aller dans le détail."
    $foot = 'Pour changer plus tard : sélecteur « Simple | Expert » en haut à droite de la fenêtre, à côté de la roue des Paramètres. Le passage est immédiat, rien n''est perdu.'
    $r = Show-Dialog $msg 'Question' @(@{ T = 'Mode Expert'; V = 'Expert' }, @{ T = 'Mode Simple'; V = 'Simple'; S = 'PrimaryBtn'; D = $true }) $null $foot 620
    if ("$r" -in 'Simple', 'Expert') { Set-AppMode "$r" }
}
function Watch-AppModeChoice {
    if (-not $OvUI.AskMode -or -not $Sync.Started -or -not $Window.IsVisible -or $Window.WindowState -eq 'Minimized') { return }
    $OvUI.AskMode = $false
    Request-AppModeChoice
}
