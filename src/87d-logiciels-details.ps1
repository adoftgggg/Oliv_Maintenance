# ================= Mes applications : présentation façon Paramètres > Applications > Applications installées
# Logo, éditeur, date d'installation et taille de chaque logiciel, lus en arrière-plan (tâche SoftMeta) et gardés en cache
# (logiciels-details.json + logos en PNG) : affichés tout de suite aux lancements suivants. Sources : entrée de
# désinstallation (Publisher, InstallDate, EstimatedSize, DisplayIcon) ; application du Store : manifeste du paquet
# (éditeur, logo), date du dossier d'installation.
# Tri (nom A à Z / Z à A, date d'installation, taille) et affichage (liste, vignettes, grille) au choix,
# mémorisés.
$SoftMetaFile = Join-Path (Get-LogPath 'Etat') 'logiciels-details.json'
$SoftIconDir = Join-Path (Get-LogPath 'Etat') 'logos-logiciels'
$Sync.SoftMeta = [hashtable]::Synchronized(@{})
try { if (Test-Path -LiteralPath $SoftMetaFile) { $j = Get-Content -LiteralPath $SoftMetaFile -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $Sync.SoftMeta[$p.Name] = ConvertTo-StateTable $p.Value } } } catch { Write-Ignored 'Lecture des détails des logiciels' $_ }
$SoftUI.Sort = "$(Get-RegValue $CardRegKey 'LogicielsTri')"; if ($SoftUI.Sort -notin 'NameAsc', 'NameDesc', 'Date', 'SizeDesc', 'SizeAsc') { $SoftUI.Sort = 'NameAsc' }
$SoftUI.View = "$(Get-RegValue $CardRegKey 'LogicielsAffichage')"; if ($SoftUI.View -notin 'List', 'Tiles', 'Table') { $SoftUI.View = 'List' }
$SoftUI.Logos = @{}
function Save-SoftPref {
    try { $k = Open-RegKey $CardRegKey $true $true; try { $k.SetValue('LogicielsTri', $SoftUI.Sort); $k.SetValue('LogicielsAffichage', $SoftUI.View) } finally { $k.Close() } } catch { Write-Ignored 'Préférences de Mes applications' $_ }
}
$SoftMetaScript = @'
[void][Reflection.Assembly]::LoadWithPartialName('System.Drawing')
$out = $Sync.SoftMeta; $dir = $Sync.SoftIconDir; [void][IO.Directory]::CreateDirectory($dir)
$norm = { param($n) ("$n".ToLower() -replace '[^a-z0-9]', '') }
# entrées de désinstallation indexées par nom de clé et par nom affiché
$byKey = @{}; $byName = @{}
foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall', "Registry::HKEY_USERS\$($Sync.SoftMetaSid)\Software\Microsoft\Windows\CurrentVersion\Uninstall") {
    foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue; if (-not $p) { continue }
        if (-not $byKey.ContainsKey($k.PSChildName)) { $byKey[$k.PSChildName] = $p }
        if ($p.DisplayName) { $n = & $norm $p.DisplayName; if (-not $byName.ContainsKey($n)) { $byName[$n] = $p } }
    }
}
# raccourcis du menu Démarrer (tous les comptes et compte ciblé) : nom normalisé -> fichier d'icône (IconLocation ou cible)
$lnk = @{}
try {
    $ws = New-Object -ComObject WScript.Shell
    foreach ($sm in @((Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'), (Join-Path "$($Sync.SoftMetaProf)" 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'))) {
        foreach ($f in @(Get-ChildItem -LiteralPath $sm -Filter *.lnk -Recurse -File -ErrorAction SilentlyContinue)) {
            $n = & $norm $f.BaseName; if ($n.Length -lt 3 -or $lnk.ContainsKey($n)) { continue }
            try { $l = $ws.CreateShortcut($f.FullName); $ic = [Environment]::ExpandEnvironmentVariables(("$($l.IconLocation)" -replace ',\s*-?\d+$', '').Trim()); if (-not ($ic -and [IO.File]::Exists($ic))) { $ic = "$($l.TargetPath)" }; if ($ic -and [IO.File]::Exists($ic)) { $lnk[$n] = $ic } } catch { $null = $_ }
        }
    }
} catch { $null = $_ }
function ConvertTo-PackedGuid([string]$G) {
    $g = $G.Trim('{}').Replace('-', ''); if ($g.Length -ne 32) { return '' }
    $rev = { param($t) -join ($t.ToCharArray()[($t.Length - 1)..0]) }
    $o = (& $rev $g.Substring(0, 8)) + (& $rev $g.Substring(8, 4)) + (& $rev $g.Substring(12, 4))
    for ($i = 16; $i -lt 32; $i += 2) { $o += (& $rev $g.Substring($i, 2)) }
    $o
}
$appx = @{}; try { foreach ($a in @(Get-AppxPackage -AllUsers -ErrorAction Stop)) { $appx["$($a.PackageFullName)"] = $a; if (-not $appx.ContainsKey("$($a.PackageFamilyName)")) { $appx["$($a.PackageFamilyName)"] = $a } } } catch { $null = $_ }
# logo blanc sur fond transparent (applications du Store : prévu pour une tuile colorée) : illisible sur fond clair, écarté
# (icône par défaut à la place). Blanc = pixels visibles presque tous clairs (échantillon d'une grille de 24 x 24)
function Test-WhiteLogo([string]$F) {
    try {
        $bm = [Drawing.Bitmap]::new($F)
        try {
            $vis = 0; $light = 0
            for ($y = 0; $y -lt 24; $y++) { for ($x = 0; $x -lt 24; $x++) {
                $c = $bm.GetPixel([int]($x * ($bm.Width - 1) / 23), [int]($y * ($bm.Height - 1) / 23))
                if ($c.A -lt 64) { continue }; $vis++; if ($c.R -gt 225 -and $c.G -gt 225 -and $c.B -gt 225) { $light++ }
            } }
            $vis -gt 0 -and $light / $vis -gt 0.85
        } finally { $bm.Dispose() }
    } catch { $false }
}
function Save-Png($Src, [string]$Key) {
    $f = Join-Path $dir ('{0}.png' -f ([BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($Key))) -replace '-', ''))
    try {
        if ($Src -match '(?i)\.png$') { if (Test-WhiteLogo $Src) { if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) }; return '' }; [IO.File]::Copy($Src, $f, $true); return $f }
        if ([IO.File]::Exists($f)) { return $f }
        $ic = [Drawing.Icon]::ExtractAssociatedIcon($Src); if (-not $ic) { return '' }
        try { $bm = $ic.ToBitmap(); try { $bm.Save($f, [Drawing.Imaging.ImageFormat]::Png) } finally { $bm.Dispose() } } finally { $ic.Dispose() }
        return $f
    } catch { return '' }
}
foreach ($x in @($Sync.SoftMetaIn)) {
    $m = @{ Pub = ''; Date = ''; Size = [long]0; Icon = ''; V = 4 }
    try {
        $lid = "$($x.LocalId)"
        $mx = $(if ($lid -match '^MSIX\\(.+)$') { $Matches[1] } else { '' })
        if ($mx -or $x.Pfn) {
            $pk = $(if ($mx -and $appx.ContainsKey($mx)) { $appx[$mx] } elseif ($x.Pfn -and $appx.ContainsKey("$($x.Pfn)")) { $appx["$($x.Pfn)"] } else { $null })
            if ($pk -and $pk.InstallLocation -and [IO.Directory]::Exists($pk.InstallLocation)) {
                $mf = Join-Path $pk.InstallLocation 'AppxManifest.xml'
                if ([IO.File]::Exists($mf)) {
                    $xm = [xml][IO.File]::ReadAllText($mf)
                    $m.Pub = "$($xm.Package.Properties.PublisherDisplayName)"
                    # logo des listes de Windows (Square44x44Logo, variante « altform-unplated » en couleur, 48 px), sinon StoreLogo
                    $sq = @($xm.GetElementsByTagName('*') | Where-Object { $_.LocalName -eq 'VisualElements' -and $_.GetAttribute('Square44x44Logo') } | ForEach-Object { $_.GetAttribute('Square44x44Logo') })[0]
                    if ($sq) {
                        $sp = Join-Path $pk.InstallLocation $sq; $bn = [IO.Path]::GetFileNameWithoutExtension($sp)
                        $vs = @(Get-ChildItem -LiteralPath (Split-Path $sp) -Filter ($bn + '*.png') -File -ErrorAction SilentlyContinue)
                        $best = @($vs | Sort-Object { $s = 9; if ($_.Name -match 'altform-unplated') { $s -= 4 }; if ($_.Name -match 'targetsize-48') { $s -= 2 } elseif ($_.Name -match 'targetsize-(32|64)') { $s -= 1 }; if ($_.Name -match 'contrast|lightunplated') { $s += 6 }; $s })
                        foreach ($c in $best) { $r = Save-Png $c.FullName "$lid|sq"; if ($r) { $m.Icon = $r; break } }
                    }
                    $lg = "$($xm.Package.Properties.Logo)"
                    if ($lg -and -not $m.Icon) {
                        $lp = Join-Path $pk.InstallLocation $lg
                        $cand = @(Get-ChildItem -LiteralPath (Split-Path $lp) -Filter ([IO.Path]::GetFileNameWithoutExtension($lp) + '*.png') -File -ErrorAction SilentlyContinue | Sort-Object { if ($_.Name -match 'scale-100') { 0 } elseif ($_.Name -match 'scale-200') { 1 } else { 2 } })
                        if ([IO.File]::Exists($lp)) { $m.Icon = Save-Png $lp $lid } elseif ($cand.Count) { $m.Icon = Save-Png $cand[0].FullName $lid }
                    }
                }
                $m.Date = ([IO.Directory]::GetCreationTime($pk.InstallLocation)).ToString('yyyy-MM-dd')
            }
        } else {
            $p = $null
            if ($lid -match '^ARP\\[^\\]+\\[^\\]+\\(.+)$' -and $byKey.ContainsKey($Matches[1])) { $p = $byKey[$Matches[1]] }
            if (-not $p) { $n = & $norm $x.Name; if ($byName.ContainsKey($n)) { $p = $byName[$n] } }
            if ($p) {
                $m.Pub = "$($p.Publisher)".Trim()
                if ("$($p.InstallDate)" -match '^(\d{4})(\d{2})(\d{2})$') { $m.Date = '{0}-{1}-{2}' -f $Matches[1], $Matches[2], $Matches[3] }
                if ($p.EstimatedSize) { $m.Size = [long]$p.EstimatedSize * 1KB }
                $ic = [Environment]::ExpandEnvironmentVariables(("$($p.DisplayIcon)".Trim() -replace ',\s*-?\d+$', '' -replace '"', ''))
                if (-not ($ic -and [IO.File]::Exists($ic)) -and $p.InstallLocation) { $ic = @(Get-ChildItem -LiteralPath "$($p.InstallLocation)" -Filter *.exe -File -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.FullName })[0] }
                if ($ic -and [IO.File]::Exists($ic) -and $ic -match '(?i)\.(exe|ico|dll)$') { $m.Icon = Save-Png $ic ("$lid|$ic") }
            }
            # icône de produit MSI (ARPPRODUCTICON gardée par Windows Installer)
            if (-not $m.Icon -and $lid -match '\\(\{[0-9A-Fa-f-]{36}\})$') {
                $pg = ConvertTo-PackedGuid $Matches[1]
                $pi = [Environment]::ExpandEnvironmentVariables("$((Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Classes\Installer\Products\$pg" -Name ProductIcon -ErrorAction SilentlyContinue).ProductIcon)" -replace ',\s*-?\d+$', '')
                if ($pi -and [IO.File]::Exists($pi)) { $m.Icon = Save-Png $pi ("$lid|$pi") }
            }
            # raccourci du menu Démarrer du même nom (comme Paramètres) : nom complet, puis nom sans version ni architecture
            if (-not $m.Icon) {
                $n1 = & $norm $x.Name; $n2 = & $norm (("$($x.Name)" -replace '\(.*?\)', '' -replace '\s+v?\d+([._]\d+)+.*$', '').Trim())
                $hit = $(if ($lnk.ContainsKey($n1)) { $lnk[$n1] } elseif ($lnk.ContainsKey($n2)) { $lnk[$n2] } else { @($lnk.Keys | Where-Object { $_.Length -ge 4 -and ($n2.StartsWith($_) -or $_.StartsWith($n2)) } | Sort-Object Length -Descending | Select-Object -First 1 | ForEach-Object { $lnk[$_] })[0] })
                if ($hit) { $m.Icon = Save-Png $hit ("$lid|$hit") }
            }
        }
    } catch { $null = $_ }
    $m.Ver = "$($x.Ver)"; $out["$($x.K)"] = $m
}
# détails sérialisés ici (ConvertTo-Json de toutes les entrées : avant fait sur le fil d'interface), enregistrés à la fin
try { $o = @{}; foreach ($k in @($out.Keys)) { $o[$k] = $out[$k] }; $Sync.SoftMetaJson = ConvertTo-Json -InputObject $o -Depth 3 } catch { $Sync.SoftMetaJson = $null }
'@
# détails manquants (logiciels nouveaux) lus en arrière-plan ; résultat enregistré, vue redessinée
function Start-SoftMeta {
    if ($BgJobs.ContainsKey('SoftMeta') -or -not $Sync.WgResult) { return }
    # absents, ou lus par une version précédente sans logo (sources d'icônes ajoutées depuis : V < 2), ou
    # version du logiciel changée depuis (taille et date à relire)
    $todo = @(@($Sync.WgResult.Apps) | Where-Object { $_ -and ($null -eq ($m = $Sync.SoftMeta[(Get-SoftKey $_)]) -or ([int]$m.V -lt 2 -and -not "$($m.Icon)") -or ([int]$m.V -lt 4 -and "$($_.Pfn)") -or "$($m.Ver)" -ne "$($_.From)") } | ForEach-Object { @{ K = (Get-SoftKey $_); Name = "$($_.Name)"; Ver = "$($_.From)"; LocalId = (Get-SoftLocalId $_); Pfn = "$($_.Pfn)" } })
    if (-not $todo.Count) { return }
    $Sync.SoftMetaIn = $todo; $Sync.SoftIconDir = $SoftIconDir; $Sync.SoftMetaSid = $UserSid; $Sync.SoftMetaProf = $UserProfilePath
    Start-BgJob 'SoftMeta' $SoftMetaScript
}
# lignes gardées : la signature de chaque ligne contient ses détails, seules celles dont les détails viennent d'arriver
# sont reconstruites (avant : toutes les lignes refaites de zéro)
$BgJobDone['SoftMeta'] = {
    $js = $Sync.SoftMetaJson; $Sync.SoftMetaJson = $null
    try {
        if (-not $js) { $o = @{}; foreach ($k in @($Sync.SoftMeta.Keys)) { $o[$k] = $Sync.SoftMeta[$k] }; $js = ConvertTo-Json -InputObject $o -Depth 3 }
        Write-FileAtomic $SoftMetaFile $js
    } catch { Write-Ignored 'Enregistrement des détails des logiciels' $_ }
    if ($SoftUI.Win) { Update-SoftView }
}
function Get-SoftMeta($App) { $Sync.SoftMeta[(Get-SoftKey $App)] }
# logo (image figée, cache par fichier) ; sans logo : icône générique
function Get-SoftLogo($App, [int]$Size) {
    $m = Get-SoftMeta $App; $f = $(if ($m) { "$($m.Icon)" } else { '' })
    $img = $null
    if ($f) {
        if (-not $SoftUI.Logos.ContainsKey($f)) {
            $bi = $null
            try { if ([IO.File]::Exists($f)) { $bi = [Windows.Media.Imaging.BitmapImage]::new(); $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.DecodePixelWidth = 64; $bi.UriSource = [uri]$f; $bi.EndInit(); $bi.Freeze() } } catch { $bi = $null }
            $SoftUI.Logos[$f] = $bi
        }
        if ($SoftUI.Logos[$f]) { $img = [Windows.Controls.Image]::new(); $img.Source = $SoftUI.Logos[$f] }
    }
    if (-not $img) { $img = New-Text ([string][char]0xE71D); $img.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $img.FontSize = [math]::Round($Size * 0.75); $img.TextAlignment = 'Center'; $img.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'MutedBrush') }
    $img.Width = $Size; $img.Height = $Size; $img.VerticalAlignment = 'Center'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
    $img
}
function Format-SoftSize([long]$B) { if ($B -le 0) { '' } elseif ($B -ge 1GB) { '{0:N2} Go' -f ($B / 1GB) } elseif ($B -ge 1MB) { '{0:N1} Mo' -f ($B / 1MB) } else { '{0:N0} Ko' -f ($B / 1KB) } }
function Format-SoftDate([string]$D) { if ($D -match '^(\d{4})-(\d{2})-(\d{2})$') { '{0}/{1}/{2}' -f $Matches[3], $Matches[2], $Matches[1] } else { '' } }
# ligne secondaire : version · éditeur · date (comme Paramètres)
function Get-SoftDetailText($App) {
    $m = Get-SoftMeta $App
    (@("$($App.From)", $(if ($m) { "$($m.Pub)" }), $(if ($m) { Format-SoftDate "$($m.Date)" })) | Where-Object { $_ -and $_ -ne 'inconnue' }) -join '  |  '
}
# tri choisi
function Get-SoftSorted($List) {
    $sz = { $m = Get-SoftMeta $_; if ($m) { [long]$m.Size } else { [long]0 } }
    $dt = { $m = Get-SoftMeta $_; if ($m) { "$($m.Date)" } else { '' } }
    switch ($SoftUI.Sort) {
        'NameDesc' { @($List | Sort-Object { "$($_.Name)" } -Descending) }
        'Date' { @($List | Sort-Object @{ E = $dt; Descending = $true }, @{ E = { "$($_.Name)" } }) }
        'SizeDesc' { @($List | Sort-Object @{ E = $sz; Descending = $true }, @{ E = { "$($_.Name)" } }) }
        'SizeAsc' { @($List | Sort-Object @{ E = $sz }, @{ E = { "$($_.Name)" } }) }
        default { @($List | Sort-Object { "$($_.Name)" }) }
    }
}
# cartes (comme Paramètres) : Vignettes = grande carte centrée (logo, nom, taille | date, Désinstaller), Grille = carte
# compacte (logo à gauche, nom, taille | date) ; menu « ... » et clic droit = menu de la ligne, double clic = mise à jour
function New-SoftTile($App, [bool]$Big) {
    $k = Get-SoftKey $App; $m = Get-SoftMeta $App
    $t = [Windows.Controls.Border]::new(); $t.Margin = New-Thickness 4 4 4 4; $t.CornerRadius = [Windows.CornerRadius]::new(6); $t.BorderThickness = New-Thickness 1 1 1 1
    $t.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush'); $t.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush')
    $t.Cursor = [Windows.Input.Cursors]::Hand; $t.DataContext = $App; $t.Tag = $k; $t.Uid = 'tile'
    $sub = (@($(if ($m) { Format-SoftSize ([long]$m.Size) }), $(if ($m) { Format-SoftDate "$($m.Date)" })) | Where-Object { $_ }) -join '  |  '
    $more = New-SoftDotsButton $t (-not $Big)
    $g = [Windows.Controls.Grid]::new()
    if ($Big) {
        $t.Width = 196; $t.Height = 186
        $sp = [Windows.Controls.StackPanel]::new(); $sp.Margin = New-Thickness 10 22 10 8
        $lg = Get-SoftLogo $App 48; $lg.HorizontalAlignment = 'Center'; $lg.Margin = New-Thickness 0 0 0 14; [void]$sp.Children.Add($lg)
        # nom sur une seule ligne, coupé par « ... » (nom complet au survol), comme Paramètres : cartes toutes alignées
        $n = New-Text "$($App.Name)"; $n.HorizontalAlignment = 'Center'; $n.TextAlignment = 'Center'; $n.TextWrapping = 'NoWrap'; $n.TextTrimming = 'CharacterEllipsis'; $n.MaxWidth = 172; $n.ToolTip = "$($App.Name)"; [void]$sp.Children.Add($n)
        $st = New-Text $(if ($sub) { $sub } else { ' ' }) 'Muted'; $st.FontSize = 11; $st.HorizontalAlignment = 'Center'; $st.TextWrapping = 'NoWrap'; $st.TextTrimming = 'CharacterEllipsis'; $st.Margin = New-Thickness 0 2 0 10; [void]$sp.Children.Add($st)
        $rm = New-Button 'Désinstaller'; $rm.HorizontalAlignment = 'Center'; $rm.Height = 28; $rm.Padding = New-Thickness 12 0 12 0; $rm.DataContext = $App
        $rm.Add_Click({ param($s, $e) $e.Handled = $true; try { Invoke-SoftRowRemove $s.DataContext } catch { Write-UiLog "Désinstaller : $($_.Exception.Message)" 'ERROR' } })
        [void]$sp.Children.Add($rm); [void]$g.Children.Add($sp)
        $more.HorizontalAlignment = 'Right'; $more.VerticalAlignment = 'Top'; $more.Margin = New-Thickness 0 4 4 0
    } else {
        $t.Width = 246; $t.Height = 64
        $d = [Windows.Controls.DockPanel]::new(); $d.Margin = New-Thickness 12 0 4 0
        $lg = Get-SoftLogo $App 24; $lg.Margin = New-Thickness 0 0 12 0; [Windows.Controls.DockPanel]::SetDock($lg, 'Left'); [void]$d.Children.Add($lg)
        $more.VerticalAlignment = 'Center'; [Windows.Controls.DockPanel]::SetDock($more, 'Right'); [void]$d.Children.Add($more)
        $sp = [Windows.Controls.StackPanel]::new(); $sp.VerticalAlignment = 'Center'
        $n = New-Text "$($App.Name)"; $n.TextWrapping = 'NoWrap'; $n.TextTrimming = 'CharacterEllipsis'; $n.ToolTip = "$($App.Name)"; [void]$sp.Children.Add($n)
        $st = New-Text $sub 'Muted'; $st.FontSize = 11; $st.TextWrapping = 'NoWrap'; $st.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($st)
        [void]$d.Children.Add($sp); [void]$g.Children.Add($d)
    }
    if ($Big) { [void]$g.Children.Add($more) }
    $t.Child = $g
    $t.Add_MouseEnter({ param($s, $e) if (-not $SoftUI.SelSet.Contains($s.Tag)) { $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') } })
    $t.Add_MouseLeave({ param($s, $e) if (-not $SoftUI.SelSet.Contains($s.Tag)) { $s.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'BgBrush') } })
    $t.Add_MouseLeftButtonDown({ param($s, $e)
        $mod = [Windows.Input.Keyboard]::Modifiers
        if ($mod -band [Windows.Input.ModifierKeys]::Shift) { Select-SoftRange $s.Tag } elseif ($mod -band [Windows.Input.ModifierKeys]::Control) { Select-SoftToggle $s.Tag } else { Select-SoftOnly $s.Tag }
        if ($e.ClickCount -eq 2) { $a = $s.DataContext; if ($a.To -and $a.Src) { Invoke-SoftUpgrade @($a) } }
    })
    $t.Add_MouseRightButtonUp({ param($s, $e) if (-not $SoftUI.SelSet.Contains($s.Tag)) { Select-SoftOnly $s.Tag }; Show-SoftMenu $s; $e.Handled = $true })
    @{ Row = $t; Key = $k; C4 = New-Text '' }
}
# barre de tri et d'affichage (Mes applications), ajoutée à gauche du champ de filtre
function Initialize-SoftViewBar {
    $host2 = $SoftUI.FBloat.Parent
    $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.VerticalAlignment = 'Center'; $sp.Margin = New-Thickness 0 0 10 0
    $lb = New-Text 'Trier par :' 'Muted'; $lb.VerticalAlignment = 'Center'; $lb.Margin = New-Thickness 0 0 6 0; [void]$sp.Children.Add($lb)
    $cb = [Windows.Controls.ComboBox]::new(); $cb.Height = 32; $cb.MinWidth = 190; $cb.VerticalContentAlignment = 'Center'
    foreach ($o in @(@('NameAsc', 'Nom, de A à Z'), @('NameDesc', 'Nom, de Z à A'), @('Date', 'Date d''installation'), @('SizeDesc', 'Taille (grande à petite)'), @('SizeAsc', 'Taille (petite à grande)'))) {
        $it = [Windows.Controls.ComboBoxItem]::new(); $it.Content = $o[1]; $it.Tag = $o[0]; [void]$cb.Items.Add($it); if ($o[0] -eq $SoftUI.Sort) { $cb.SelectedItem = $it }
    }
    $cb.Add_SelectionChanged({ param($s, $e) if ($s.SelectedItem) { $SoftUI.Sort = "$($s.SelectedItem.Tag)"; Save-SoftPref; Update-SoftView } })
    [void]$sp.Children.Add($cb)
    $vb = [Windows.Controls.StackPanel]::new(); $vb.Orientation = 'Horizontal'; $vb.Margin = New-Thickness 10 0 0 0; $SoftUI.ViewBtns = @()
    foreach ($o in @(@('List', 0xEA37, 'Liste'), @('Tiles', 0xECA5, 'Vignettes'), @('Table', 0xF0E2, 'Grille'))) {
        $b = [Windows.Controls.Button]::new(); $b.Content = [string][char]$o[1]; $b.Style = $Window.FindResource('IconBtn'); $b.Width = 34; $b.Height = 30; $b.ToolTip = $o[2]; $b.DataContext = $o[0]
        $b.Add_Click({ param($s, $e) $SoftUI.View = "$($s.DataContext)"; Save-SoftPref; $SoftUI.RowCache = @{}; Update-SoftView })
        [void]$vb.Children.Add($b); $SoftUI.ViewBtns += $b
    }
    [void]$sp.Children.Add($vb)
    $host2.Children.Insert(0, $sp); $SoftUI.ViewBar = $sp
    # page étroite : tri et affichage sur leur propre ligne (avant : champ de filtre coupé à droite)
    $bar = $host2.Parent; $bar.Add_SizeChanged({ param($s, $e) if ($e.WidthChanged) { Set-SoftBarWidth $e.NewSize.Width } }); Set-SoftBarWidth $bar.ActualWidth
}
function Set-SoftBarWidth([double]$Width) {
    if ($Width -le 0) { return }
    $nar = $Width -lt 780; $SoftUI.ViewBar.Width = $(if ($nar) { $Width } else { [double]::NaN })
    $SoftUI.ViewBar.Margin = $(if ($nar) { New-Thickness 0 0 0 8 } else { New-Thickness 0 0 10 0 })
}
function Update-SoftViewBar {
    if (-not $SoftUI.ViewBar) { Initialize-SoftViewBar }
    $SoftUI.ViewBar.Visibility = $(if ($SoftUI.Filter -eq 'All') { 'Visible' } else { 'Collapsed' })
    foreach ($b in $SoftUI.ViewBtns) { if ("$($b.DataContext)" -eq $SoftUI.View) { $b.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'AccentBrush'); $b.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'HoverBrush') } else { $b.ClearValue([Windows.Controls.Control]::ForegroundProperty); $b.ClearValue([Windows.Controls.Control]::BackgroundProperty) } }
}

# Options avancées d'une application du Store (comme Paramètres) : spécifications (éditeur, version, taille de l'application
# et de ses données), Terminer (processus de l'application), Réparer (réinscription du paquet, données gardées),
# Réinitialiser (Reset-AppxPackage : données de l'application supprimées). Paquet du compte qui exécute l'application.
# tailles de l'application et de ses données calculées en arrière-plan (dossiers parcourus en entier : souvent des Go et des
# dizaines de milliers de fichiers), affichées à leur arrivée dans la fenêtre encore ouverte
$SoftAdvScript = @'
$x = $Sync.SoftAdvIn; $res = @{ Gen = $x.Gen }
foreach ($k in 'App', 'Dat') {
    $s = [double]0; $d = "$($x[$k])"
    if ($d -and [IO.Directory]::Exists($d)) { try { $s = [double]([_OlivM.DirSize]::Measure($d, $false)[0]) } catch { $null = $_ } }
    $res[$k] = $s
}
$Sync.SoftAdv = $res
'@
$BgJobDone['SoftAdv'] = {
    $r = $Sync.SoftAdv; $c = $SoftUI.AdvCells
    if (-not $r -or -not $c -or [int]$r.Gen -ne [int]$c.Gen) { return }
    $c.App.Text = Format-SoftSize ([long]$r.App); $c.Dat.Text = Format-SoftSize ([long]$r.Dat); $c.Tot.Text = Format-SoftSize ([long]($r.App + $r.Dat))
    foreach ($t in $c.App, $c.Dat, $c.Tot) { if (-not $t.Text) { $t.Text = '-' } }
}
function Show-SoftAdvanced($App) {
    $nm = Get-SoftShortName "$($App.Name)"
    # paquet cherché par son nom (filtre natif) plutôt que parmi tous les paquets du compte
    $pn = ("$($App.Pfn)" -split '_')[0]; if (-not $pn) { $pn = '*' }
    $pk = @(Get-AppxPackage -Name $pn -ErrorAction SilentlyContinue | Where-Object { "$($_.PackageFamilyName)" -eq "$($App.Pfn)" } | Sort-Object Version -Descending)[0]
    if (-not $pk) { $pk = @(Get-AppxPackage -AllUsers -Name $pn -ErrorAction SilentlyContinue | Where-Object { "$($_.PackageFamilyName)" -eq "$($App.Pfn)" } | Sort-Object Version -Descending)[0] }
    if (-not $pk) { Show-Info "$nm : paquet introuvable sur ce poste." 'Warn'; return }
    $m = Get-SoftMeta $App
    $dat = Join-Path $UserProfilePath "AppData\Local\Packages\$($pk.PackageFamilyName)"
    $sp = [Windows.Controls.StackPanel]::new()
    $sec = { param($T, $D) $h = New-Text $T; $h.FontSize = 15; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 0 12 0 4; [void]$sp.Children.Add($h); if ($D) { $d = New-Text $D 'Muted'; $d.TextWrapping = 'Wrap'; $d.Margin = New-Thickness 0 0 0 6; [void]$sp.Children.Add($d) } }
    & $sec 'Spécifications' $null
    $cells = @{}
    foreach ($kv in @(@('Éditeur', $(if ($m -and $m.Pub) { "$($m.Pub)" } else { "$($pk.Publisher)" -replace '^CN=([^,]+).*$', '$1' })), @('Version', "$($pk.Version)"), @('Application', 'calcul...'), @('Données', 'calcul...'), @('Utilisation totale', 'calcul...'))) {
        $g = [Windows.Controls.Grid]::new(); foreach ($w in 140, 0) { $cd = [Windows.Controls.ColumnDefinition]::new(); if ($w) { $cd.Width = [Windows.GridLength]::new($w) }; [void]$g.ColumnDefinitions.Add($cd) }
        $a = New-Text $kv[0]; $b = New-Text $(if ($kv[1]) { $kv[1] } else { '-' }) 'Muted'; [Windows.Controls.Grid]::SetColumn($b, 1); [void]$g.Children.Add($a); [void]$g.Children.Add($b); $g.Margin = New-Thickness 0 2 0 2; [void]$sp.Children.Add($g)
        $cells[$kv[0]] = $b
    }
    $SoftUI.AdvGen = 1 + [int]$SoftUI.AdvGen
    $SoftUI.AdvCells = @{ Gen = $SoftUI.AdvGen; App = $cells['Application']; Dat = $cells['Données']; Tot = $cells['Utilisation totale'] }
    $Sync.SoftAdvIn = @{ Gen = $SoftUI.AdvGen; App = "$($pk.InstallLocation)"; Dat = $dat }
    try { Start-BgJob 'SoftAdv' $SoftAdvScript } catch { Write-Ignored 'Options avancées (tailles)' $_; foreach ($x in $cells['Application'], $cells['Données'], $cells['Utilisation totale']) { $x.Text = '-' } }
    $mk = { param($T, $Tag) $bt = New-Button $T; $bt.HorizontalAlignment = 'Left'; $bt.Padding = New-Thickness 14 0 14 0; $bt.Margin = New-Thickness 0 2 0 8; $bt.Tag = @{ K = $Tag; P = $pk; N = $nm }; $bt.Add_Click({ param($s, $e) Invoke-SoftAdvancedAction $s.Tag $s }); [void]$sp.Children.Add($bt) }
    & $sec 'Terminer' 'Fermer immédiatement cette application et ses processus associés.'; & $mk 'Terminer' 'kill'
    & $sec 'Réinitialiser' 'Réparer : l''application est réinscrite si elle ne fonctionne pas correctement. Ses données ne sont pas touchées.'; & $mk 'Réparer' 'repair'
    $d2 = New-Text 'Réinitialiser si elle ne fonctionne toujours pas correctement : ses données sont supprimées.' 'Muted'; $d2.TextWrapping = 'Wrap'; $d2.Margin = New-Thickness 0 4 0 6; [void]$sp.Children.Add($d2); & $mk 'Réinitialiser' 'reset'
    & $sec 'Autres réglages' 'Autorisations, utilisation de la batterie, applications par défaut : dans Paramètres.'; & $mk 'Ouvrir Paramètres > Applications installées' 'settings'
    [void](Show-Dialog "Options avancées : $nm`n`n$($pk.PackageFamilyName)" 'Info' @(@{ T = 'Fermer'; V = 'x'; C = $true }) $null $null 560 $sp)
    if ($sp.Parent) { $sp.Parent.Content = $null }
    $SoftUI.AdvCells = $null
}
# Réparer / Réinitialiser une application du Store, en tâche de fond (avant : fenêtre figée pendant l'opération)
$SoftFixScript = @'
$q = $Sync.SoftFix
try {
    if ($q.Mode -eq 'repair') { Add-AppxPackage -Register (Join-Path $q.Dir 'AppxManifest.xml') -DisableDevelopmentMode -ForceApplicationShutdown -ErrorAction Stop }
    else { Reset-AppxPackage -Package $q.Full -ErrorAction Stop }
    $q.Ok = $true
} catch { $q.Msg = $_.Exception.Message }
'@
function Start-SoftFix([string]$Mode, $Pk, [string]$Name, $Btn) {
    $Sync.SoftFix = [hashtable]::Synchronized(@{ Mode = $Mode; Dir = "$($Pk.InstallLocation)"; Full = "$($Pk.PackageFullName)"; Name = $Name; Ok = $false; Msg = 'opération interrompue' })
    $SoftUI.FixBtn = @{ B = $Btn; T = $Btn.Content }; $Btn.IsEnabled = $false; $Btn.Content = $(if ($Mode -eq 'repair') { 'Réparation en cours...' } else { 'Réinitialisation en cours...' })
    Start-BgJob 'SoftFix' $SoftFixScript
}
$BgJobDone['SoftFix'] = {
    $q = $Sync.SoftFix; $x = $SoftUI.FixBtn; $SoftUI.FixBtn = $null
    if ($x) { $x.B.Content = $x.T; $x.B.IsEnabled = $true }
    if (-not $q) { return }
    if ($q.Ok) {
        Write-UiLog ('{0} : application {1}.' -f $q.Name, $(if ($q.Mode -eq 'repair') { 'réparée (réinscription du paquet)' } else { 'réinitialisée (données supprimées)' })) 'OK'
        Show-Toast ('{0} {1}' -f $q.Name, $(if ($q.Mode -eq 'repair') { 'réparé' } else { 'réinitialisé' }))
    } else { Write-UiLog "$($q.Name) : $($q.Msg)" 'ERROR'; Invoke-OutOfTick { param($a) Show-Info $a.M 'Error' } @{ M = "$($q.Name) : action impossible.`n`n$($q.Msg)" } }
}
function Invoke-SoftAdvancedAction($T, $Btn) {
    $pk = $T.P; $nm = $T.N
    try {
        switch ($T.K) {
            'kill' {
                $loc = "$($pk.InstallLocation)".TrimEnd('\') + '\'
                $ps = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path.StartsWith($loc, [StringComparison]::OrdinalIgnoreCase) } catch { $false } })
                foreach ($p in $ps) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { $null = $_ } }
                Write-UiLog ('{0} : {1} processus {2}.' -f $nm, $ps.Count, (Get-Plural $ps.Count 'arrêté' 'arrêtés')) 'OK'; Show-Toast $(if ($ps.Count) { "$nm fermé" } else { "$nm n'était pas ouvert" })
            }
            'repair' {
                if ($BgJobs.ContainsKey('SoftFix') -or -not (Test-SameUser $nm 'Paramètres > Applications installées > Options avancées')) { return }
                if (-not (Confirm-Action "Réparer $nm ?`n`nL'application est fermée puis réinscrite ; ses données sont gardées.")) { return }
                Start-SoftFix 'repair' $pk $nm $Btn
            }
            'reset' {
                if ($BgJobs.ContainsKey('SoftFix') -or -not (Test-SameUser $nm 'Paramètres > Applications installées > Options avancées')) { return }
                if (-not (Confirm-Action "Réinitialiser $nm ?`n`nLes données de l'application (réglages, connexions, contenus enregistrés par elle) sont supprimées.")) { return }
                if (-not (Get-Command Reset-AppxPackage -ErrorAction SilentlyContinue)) { Start-Process 'ms-settings:appsfeatures'; Show-Info 'Réinitialisation non disponible sur cette version de Windows : Paramètres > Applications installées > ... > Options avancées > Réinitialiser.'; return }
                Start-SoftFix 'reset' $pk $nm $Btn
            }
            'settings' { Start-Process 'ms-settings:appsfeatures' }
        }
    } catch { Write-UiLog "$nm : $($_.Exception.Message)" 'ERROR'; Show-Info "$nm : action impossible.`n`n$($_.Exception.Message)" 'Error' }
}

# bouton « ... » (comme Paramètres) : Modifier (logiciel classique) ou Options avancées (application du Store), puis
# Désinstaller sauf sur les vignettes (bouton déjà sur la carte). Clic droit : menu complet (mise à jour, exclusion...)
function New-SoftDotsButton($Row, [bool]$WithUninstall) {
    $b = [Windows.Controls.Button]::new(); $b.Content = [string][char]0xE712; $b.Style = $Window.FindResource('IconBtn'); $b.Width = 30; $b.Height = 28; $b.ToolTip = 'Plus d''options'
    $b.Tag = @{ R = $Row; U = $WithUninstall }
    $b.Add_Click({ param($s, $e)
        $e.Handled = $true; $r = $s.Tag.R; $a = $r.DataContext
        if (-not $SoftUI.SelSet.Contains($r.Tag)) { Select-SoftOnly $r.Tag }
        $m = [Windows.Controls.ContextMenu]::new(); $m.PlacementTarget = $s; $m.Placement = 'Bottom'
        $i1 = [Windows.Controls.MenuItem]::new(); $i1.Tag = $a
        if ($a.Pfn) { $i1.Header = 'Options avancées'; $i1.Add_Click({ param($x, $y) Show-SoftAdvanced $x.Tag }) }
        else { $i1.Header = 'Modifier'; $i1.Add_Click({ param($x, $y) try { Invoke-SoftModify $x.Tag } catch { Write-UiLog "Modifier : $($_.Exception.Message)" 'ERROR' } }) }
        [void]$m.Items.Add($i1)
        if ($s.Tag.U) {
            $i2 = [Windows.Controls.MenuItem]::new(); $i2.Header = 'Désinstaller'; $i2.Tag = $a
            $i2.Add_Click({ param($x, $y) try { Invoke-SoftRowRemove $x.Tag } catch { Write-UiLog "Désinstaller : $($_.Exception.Message)" 'ERROR' } })
            [void]$m.Items.Add($i2)
        }
        $m.IsOpen = $true
    })
    $b
}
