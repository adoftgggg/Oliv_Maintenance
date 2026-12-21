# ---------- Listes à colonnes communes (Services, Tâches planifiées, outils) : cache local, fusion sur place, en-têtes
# triables, ordre des lignes, colonnes ; dates courtes. Rangées ici (avant : dans 79-services.ps1 et 79-taches.ps1, utilisées
# par d'autres onglets, Format-TskDate défini après certains de ses fichiers appelants)
# ---- listes gardées en local (services, tâches) : affichées tout de suite à l'ouverture, puis actualisées en arrière-plan ;
# lignes existantes mises à jour sur place (pas de reconstruction), reconstruction seulement si des éléments
# apparaissent ou disparaissent
function Read-ListCache([string]$Name) {
    $f = Join-Path (Get-LogPath 'Etat') "liste-$Name.json"
    try { if (Test-Path -LiteralPath $f) { $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json; return @{ Items = @($j.Items | Where-Object { $_ }); Stamp = [DateTime]::Parse("$($j.Stamp)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } } } catch { Write-Ignored "Liste enregistrée ($Name)" $_ }
    $null
}
function Save-ListCache([string]$Name, $Items, $Stamp) {
    $f = Join-Path (Get-LogPath 'Etat') "liste-$Name.json"
    # fichier temporaire puis remplacement (Write-FileAtomic) : une coupure pendant l'écriture ne laisse plus un cache tronqué
    try { Write-FileAtomic $f (ConvertTo-Json -InputObject @{ Stamp = ([DateTime]$Stamp).ToString('o'); Items = @($Items) } -Depth 3 -Compress) -NoBackup } catch { Write-Ignored "Liste enregistrée ($Name)" $_ }
}
# (paramètre $ListUI et non $UI : PowerShell ne distingue pas la casse, $UI masquerait $Ui de la fenêtre principale
# pour les fonctions appelées pendant la fusion)
# Composition changée (élément apparu ou disparu) : avec $NewRow et $Panel, fusion sur place (lignes disparues retirées,
# nouvelles construites seules, $ListUI.Changed posé pour remettre l'ordre) ; sans eux, reconstruction complète. Avant :
# reconstruction complète à chaque nouvelle session Windows, les services par utilisateur changeant de suffixe
# (CDPUserSvc_214733 puis CDPUserSvc_281406). Construction par tranches en cours ($ListUI.Pending) : reconstruction.
function Merge-ListData($ListUI, [string]$KeyProp, $New, [scriptblock]$Rebuild, [scriptblock]$Look, [scriptblock]$NewRow = $null, $Panel = $null) {
    $ListUI.Changed = $false
    $nk = @($New | ForEach-Object { "$($_.$KeyProp)" } | Sort-Object); $ok = @($ListUI.Data | Where-Object { $_ } | ForEach-Object { "$($_.$KeyProp)" } | Sort-Object)
    $same = ($nk -join '|') -eq ($ok -join '|')
    if (-not $ListUI.Rows -or -not $ListUI.Rows.Count -or $ListUI.Pending -or (-not $same -and -not ($NewRow -and $Panel))) { $ListUI.Data = @($New); & $Rebuild; return }
    if (-not $same) {
        $ListUI.Changed = $true
        $nh = @{}; foreach ($k in $nk) { $nh[$k] = 1 }
        foreach ($k in @($ListUI.Rows.Keys)) { if (-not $nh.ContainsKey($k)) { [void]$Panel.Children.Remove($ListUI.Rows[$k].Row); $ListUI.Rows.Remove($k) } }
    }
    $data = [Collections.Generic.List[object]]::new()
    foreach ($n in $New) {
        $k = "$($n.$KeyProp)"; $r = $ListUI.Rows[$k]
        if (-not $r) {
            if (-not $same) { [void]$Panel.Children.Add((& $NewRow $n)) }
            $data.Add($n); continue
        }
        $o = $r.Row.DataContext; $data.Add($o)
        # propriété existante : affectée directement ; Add-Member (applet : environ 0,4 ms par appel, 280 lignes x 10
        # propriétés = 1,1 s sur le fil d'interface à chaque actualisation, mesuré par tools\Measure-ListMerge.ps1) seulement
        # pour une propriété nouvelle
        $op = $o.PSObject.Properties
        foreach ($p in $n.PSObject.Properties) { $q = $op[$p.Name]; if ($q) { $q.Value = $p.Value } else { $o | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value -Force } }
        & $Look $k
    }
    # données = objets des lignes (DataContext), dans l'ordre de la liste lue
    $ListUI.Data = $data.ToArray()
}
function Set-ListHeader($Head, $Cols, $ListUI, [scriptblock]$Apply) {
    $Head.Children.Clear(); $Head.ColumnDefinitions.Clear(); $ListUI.HeadCells = @{}
    $i = 0
    foreach ($c in $Cols) {
        [void]$Head.ColumnDefinitions.Add((New-SvcCol $c.W))
        if ($c.T) {
            $sp = [Windows.Controls.StackPanel]::new(); $sp.Orientation = 'Horizontal'; $sp.Background = [Windows.Media.Brushes]::Transparent
            $t = New-Text $c.T 'Muted'; $t.FontSize = 11; $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.TextWrapping = 'NoWrap'
            $ar = New-Text ''; $ar.FontFamily = [Windows.Media.FontFamily]::new('Segoe Fluent Icons, Segoe MDL2 Assets'); $ar.FontSize = 9; $ar.Margin = New-Thickness 6 2 0 0; $ar.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
            [void]$sp.Children.Add($t); [void]$sp.Children.Add($ar)
            if ($c.K) {
                $sp.Cursor = [Windows.Input.Cursors]::Hand; $sp.ToolTip = 'Trier sur cette colonne (nouveau clic : ordre inverse)'
                $sp.Tag = @{ K = $c.K; U = $ListUI; A = $Apply }
                $sp.Add_MouseLeftButtonUp({ param($s, $e) $x = $s.Tag; if ($x.U.SortKey -eq $x.K) { $x.U.SortDesc = -not $x.U.SortDesc } else { $x.U.SortKey = $x.K; $x.U.SortDesc = $false }; & $x.A })
                $ListUI.HeadCells[$c.K] = $ar
            }
            [Windows.Controls.Grid]::SetColumn($sp, $i); [void]$Head.Children.Add($sp)
        }
        $i++
    }
}
# en-tête aligné sur les lignes : marge droite = largeur de la barre de défilement. 2.0 b12 : zone d'affichage encore
# vide (largeur 0 pendant la lecture) ignorée, au plus 40 px (avant : marge = toute la largeur, en-tête vide pour de bon)
function Get-ListHeadRight([double]$Actual, [double]$Viewport) {
    if ($Viewport -le 0) { return [double]10 }
    10 + [math]::Min([double]40, [math]::Max([double]0, $Actual - $Viewport))
}
function Set-ListHeadMargin($Scroll, $Head) { $Head.Margin = New-Thickness 14 8 (Get-ListHeadRight $Scroll.ActualWidth $Scroll.ViewportWidth) 6 }
function Update-HeadArrow($ListUI) { foreach ($k in @($ListUI.HeadCells.Keys)) { $ListUI.HeadCells[$k].Text = $(if ($k -eq $ListUI.SortKey) { [string][char]$(if ($ListUI.SortDesc) { 0xE70D } else { 0xE70E }) } else { '' }) } }
# réordonne les lignes déjà construites (pas de reconstruction) selon la clé de tri
function Set-ListOrder($ListUI, $Panel, [string]$KeyProp, [scriptblock]$SortVal) {
    $d = @($ListUI.Data | Where-Object { $_ -and $ListUI.Rows["$($_.$KeyProp)"] })
    $sorted = @($d | Sort-Object -Property @{ Expression = { & $SortVal $_ }; Descending = [bool]$ListUI.SortDesc }, @{ Expression = { "$($_.$KeyProp)" } })
    $Panel.Children.Clear()
    foreach ($o in $sorted) { [void]$Panel.Children.Add($ListUI.Rows["$($o.$KeyProp)"].Row) }
    Update-HeadArrow $ListUI
}
# largeur de colonne : > 0 en pixels, 0 = part de la place restante, < 0 = |W| parts (colonne du nom plus large)
function New-SvcCol([double]$W) { $c = [Windows.Controls.ColumnDefinition]::new(); $c.Width = $(if ($W -gt 0) { [Windows.GridLength]::new($W) } else { [Windows.GridLength]::new([math]::Max([double]1, -$W), 'Star') }); $c }
# date courte : aujourd'hui / hier / date
function Format-TskDate($D) {
    if (-not $D) { return 'jamais' }
    # date par défaut du Planificateur (30/11/1999, liste en cache d'une version précédente comprise) : jamais
    $d = [DateTime]$D; if ($d.Year -lt 2000) { return 'jamais' }; $days = ([DateTime]::Today - $d.Date).Days
    $(if ($days -eq 0) { "aujourd'hui {0:HH:mm}" -f $d } elseif ($days -eq 1) { 'hier {0:HH:mm}' -f $d } elseif ($days -eq -1) { 'demain {0:HH:mm}' -f $d } else { '{0:dd/MM/yyyy HH:mm}' -f $d })
}
