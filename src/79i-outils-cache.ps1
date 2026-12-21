# ================= Cache des cartes de l'onglet Outils qui changent rarement (licence Windows, réseaux Wi-Fi enregistrés,
# comptes locaux), comme l'inventaire des logiciels : dernier résultat enregistré (dossier d'état), affiché tout de suite à
# l'ouverture de l'onglet, puis relu en arrière-plan et remplacé (enregistré de nouveau) à la fin de la lecture.
# Secrets jamais enregistrés : clés de produit (installée, BIOS) et mots de passe Wi-Fi ; affichés à la fin de la relecture.
# Affichage depuis le cache : mention « enregistré le ... · actualisation en cours », actions retirées tant que la relecture
# n'est pas finie (elles s'appuient sur des données à jour). Variables d'environnement : lues directement dans le registre
# (instantané), sans cache.
$ToolCacheDir = Get-LogPath 'Etat'
$ToolCache = @{
    Lic  = @{ File = 'outils-licence.json'; Body = 'LicBody'; Update = 'Update-LicCard'; What = 'la licence' }
    Wifi = @{ File = 'outils-wifi.json'; Body = 'WifiBody'; Update = 'Update-WifiCard'; What = 'les réseaux Wi-Fi' }
    Acc  = @{ File = 'outils-comptes.json'; Body = 'AccBody'; Update = 'Update-AccCard'; What = 'les comptes' }
}
# résultat sans ses secrets, prêt à enregistrer
function ConvertTo-ToolCache([string]$Key, $R) {
    if (-not $R -or $R.Error) { return $null }
    switch ($Key) {
        'Lic' { [ordered]@{ Name = $R.Name; Desc = $R.Desc; Status = $R.Status; Partial = $R.Partial; Grace = $R.Grace; Family = $R.Family; HasFull = [bool]$R.Full; HasOa3 = [bool]$R.Oa3; Oa3Desc = $R.Oa3Desc } }
        'Wifi' { @{ Items = @(@($R.Items) | ForEach-Object { [ordered]@{ Name = "$($_.Name)"; Auth = "$($_.Auth)"; Auto = [bool]$_.Auto; HasKey = [bool]$_.Key } }) } }
        'Acc' { @{ AdmError = $R.AdmError; Items = @(@($R.Items) | ForEach-Object { [ordered]@{ Name = $_.Name; Full = $_.Full; Desc = $_.Desc; Enabled = $_.Enabled; Sid = $_.Sid; Admin = $_.Admin; Last = $(if ($_.Last) { ([DateTime]$_.Last).ToString('o') }); Ms = $_.Ms; Builtin = $_.Builtin; PwdSet = $(if ($_.PwdSet) { ([DateTime]$_.PwdSet).ToString('o') }); NoExpire = $_.NoExpire } }) } }
    }
}
function Save-ToolCache([string]$Key, $R) {
    $o = ConvertTo-ToolCache $Key $R; if (-not $o) { return }
    try { Write-FileAtomic (Join-Path $ToolCacheDir $ToolCache[$Key].File) (ConvertTo-Json -InputObject @{ Stamp = [DateTime]::Now.ToString('o'); Data = $o } -Depth 5) } catch { Write-Ignored "Enregistrement du cache ($($ToolCache[$Key].What))" $_ }
}
# dernier résultat enregistré, au format attendu par les cartes (dates relues), marqué Cached ; $null si absent
function Read-ToolCache([string]$Key) {
    $st = Read-JsonState (Join-Path $ToolCacheDir $ToolCache[$Key].File) "Lecture du cache ($($ToolCache[$Key].What))"
    $d = $st.Data; if (-not $d -or -not $d.Data) { return $null }
    $x = $d.Data; $r = @{ Cached = $true; Stamp = $null }
    try { $r.Stamp = [DateTime]::Parse("$($d.Stamp)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { $null = $_ }
    switch ($Key) {
        'Lic' { foreach ($p in $x.PSObject.Properties) { $r[$p.Name] = $p.Value }; $r.Status = [int]$r.Status; $r.Grace = [int]$r.Grace }
        'Wifi' { $r.Items = @(@($x.Items) | ForEach-Object { [pscustomobject]@{ Name = "$($_.Name)"; Auth = "$($_.Auth)"; Auto = [bool]$_.Auto; Key = ''; HasKey = [bool]$_.HasKey } }) }
        'Acc' {
            $r.AdmError = $x.AdmError
            $r.Items = @(@($x.Items) | ForEach-Object {
                $l = $null; if ($_.Last) { try { $l = [DateTime]::Parse("$($_.Last)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { $null = $_ } }
                $pw = $null; if ($_.PwdSet) { try { $pw = [DateTime]::Parse("$($_.PwdSet)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { $null = $_ } }
                [pscustomobject]@{ Name = "$($_.Name)"; Full = "$($_.Full)"; Desc = "$($_.Desc)"; Enabled = [bool]$_.Enabled; Sid = "$($_.Sid)"; Admin = [bool]$_.Admin; Last = $l; Ms = [bool]$_.Ms; Builtin = [bool]$_.Builtin; PwdSet = $pw; NoExpire = [bool]$_.NoExpire }
            })
        }
    }
    $r
}
# carte affichée depuis le cache : carte inactive (boutons, menus) jusqu'à la fin de la relecture, mention de la date et de la relecture
function Show-ToolCache([string]$Key) {
    # seulement à la 1re lecture de la session : après une action (réseau oublié, compte créé), le cache serait périmé
    $c = $ToolCache[$Key]; $b = $ToolsUI[$c.Body]; if (-not $b -or $c.Fresh) { return $false }
    $r = Read-ToolCache $Key; if (-not $r) { return $false }
    try { & $c.Update $r } catch { Write-Ignored "Affichage du cache ($($c.What))" $_; return $false }
    $b.IsEnabled = $false
    $t = New-Text ('Enregistré {0}  ·  actualisation en cours...' -f $(if ($r.Stamp) { 'le ' + $r.Stamp.ToString('dd/MM/yyyy à HH:mm') } else { 'précédemment' })) 'Muted'
    $t.FontSize = 12; $t.Margin = New-Thickness 38 0 10 10; [void]$b.Children.Add($t)
    $true
}

# lectures : cache affiché d'abord (s'il existe et que la carte n'affiche pas déjà un résultat), relecture en arrière-plan
function Start-LicRead($Act) {
    if ($BgJobs.ContainsKey('Lic')) { return }
    $Sync.LicAct = $Act; $Sync.Lic = $null
    if ($Act -or -not (Show-ToolCache 'Lic')) {
        $ToolsUI.LicBody.Children.Clear(); $t = New-Text $(if ($Act) { 'Activation en cours (serveurs Microsoft)...' } else { 'Lecture de la licence...' }) 'Muted'; $t.Margin = New-Thickness 38 0 10 12
        [void]$ToolsUI.LicBody.Children.Add($t)
    }
    Start-BgJob 'Lic' $LicScript
}
function Start-WifiRead {
    if (-not $ToolsUI.WifiBody -or $BgJobs.ContainsKey('Wifi')) { return }
    if (-not (Show-ToolCache 'Wifi')) { $ToolsUI.WifiBody.Children.Clear(); $t = New-Text 'Lecture des réseaux enregistrés...' 'Muted'; $t.Margin = New-Thickness 38 0 10 12; [void]$ToolsUI.WifiBody.Children.Add($t) }
    $Sync.Wifi = $null; Start-BgJob 'Wifi' $WifiScript
}
function Start-AccRead {
    if ($BgJobs.ContainsKey('Acc')) { return }
    if (-not (Show-ToolCache 'Acc')) { $ToolsUI.AccBody.Children.Clear(); $t = New-Text 'Lecture des comptes...' 'Muted'; $t.Margin = New-Thickness 38 0 10 12; [void]$ToolsUI.AccBody.Children.Add($t) }
    $Sync.Acc = $null; Start-BgJob 'Acc' $AccScript
}
# fin des lectures : résultat affiché (comme avant) puis enregistré
$ToolCacheDone = @{ Lic = $BgJobDone['Lic']; Wifi = $BgJobDone['Wifi']; Acc = $BgJobDone['Acc'] }
$BgJobDone['Lic'] = { $r = $Sync.Lic; $ToolsUI.LicBody.IsEnabled = $true; $ToolCache.Lic.Fresh = $true; & $ToolCacheDone.Lic; Save-ToolCache 'Lic' $r }
$BgJobDone['Wifi'] = { if (-not $ToolsUI.WifiBody) { return }; $ToolsUI.WifiBody.IsEnabled = $true; $ToolCache.Wifi.Fresh = $true; & $ToolCacheDone.Wifi; Save-ToolCache 'Wifi' $Sync.Wifi }
$BgJobDone['Acc'] = { $ToolsUI.AccBody.IsEnabled = $true; $ToolCache.Acc.Fresh = $true; & $ToolCacheDone.Acc; Save-ToolCache 'Acc' $Sync.Acc }
