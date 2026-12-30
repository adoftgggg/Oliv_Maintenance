# ---------- Onglet Périphériques : souris, clavier, Bluetooth (écrans : 76b-ecrans.ps1) : réglages du compte appliqués tout de suite (_OlivM.Entrees,
# SystemParametersInfo enregistré), appareils Bluetooth associés avec leur batterie et oubli d'un appareil (WinRT)
$PeriUI = @{}
# ligne libellé (avec aide au survol) + contrôle à droite
function Add-PeriRow($Body, [string]$Label, [string]$Tip, $Ctl) {
    $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 8 3 8 3
    foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $t = New-Text $Label; $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'Wrap'; $t.ToolTip = $Tip
    [void]$g.Children.Add($t); [Windows.Controls.Grid]::SetColumn($Ctl, 1); [void]$g.Children.Add($Ctl); [void]$Body.Children.Add($g)
}
function Write-PeriResult([bool]$Ok, [string]$What) {
    if ($Ok) { Write-UiLog "$What." 'OK'; Add-SessionEvent 'Réglages' 'Périphériques' $What 'ok' }
    else { Write-UiLog "$What : refusé par Windows." 'ERROR'; Show-Info "$What : refusé par Windows." 'Error' }
}
# onglet Périphériques : Écrans à gauche ; Souris, Clavier et Bluetooth à droite (construits à la 1re ouverture de l'onglet)
$HwUI = @{ Built = $false }
function New-HwPage {
    $HwUI.Built = $true
    # 2.0 b12 (maquette) : Écrans pleine largeur ; Son puis Langues à gauche ; Souris, Clavier, Tests, Bluetooth à droite
    try { New-ScreenCard } catch { Write-Ignored 'Écrans' $_ }
    try { New-SoundCard } catch { Write-Ignored 'Son' $_ }
    try { New-LangCard } catch { Write-Ignored 'Langues' $_ }
    foreach ($k in @(@('Souris', 0xE962, 'Mouse'), @('Clavier', 0xE765, 'Keys'), @('Tests'), @('Bluetooth', 0xE702, 'Bt'))) {
        if ($k[0] -eq 'Tests') { try { New-TestCard } catch { Write-Ignored 'Tests' $_ }; continue }
        $c = New-Card $k[0] '' ([string][char]$k[1])
        $b = [Windows.Controls.StackPanel]::new(); if ($k[2] -ne 'Bt') { $b.Margin = New-Thickness 30 0 10 8 }; [void]$c.Body.Children.Add($b); $PeriUI[$k[2]] = $b
        if ($k[2] -eq 'Bt') { [void](Add-CardIcon $c 0xE72C 'Actualiser' { Start-BtRead }); $PeriUI.BtCard = $c.Card }
        [void]$Ui.HwRight.Children.Add($c.Card)
    }
    try { Update-MouseCard } catch { Write-Ignored 'Souris' $_ }; try { Update-KeysCard } catch { Write-Ignored 'Clavier' $_ }; Start-BtRead
    try { Update-CardVisibility 'Hw' } catch { Write-Ignored 'Cartes masquées' $_ }
}
function Update-MouseCard {
    $b = $PeriUI.Mouse; $b.Children.Clear()
    $sp = 10; try { $sp = [_OlivM.Entrees]::GetMouseSpeed() } catch { Write-Ignored 'Souris' $_ }
    $it = @(1..20 | ForEach-Object { @{ L = $(if ($_ -eq 10) { '10  (par défaut)' } else { "$_" }); V = $_ } })
    Add-PeriRow $b 'Vitesse du pointeur' 'De 1 (lent) à 20 (rapide), 10 par défaut. Appliquée tout de suite.' (New-PickBox $it $sp { param($V) if (Test-SameUser 'Souris' 'Paramètres > Bluetooth et appareils > Souris') { Write-PeriResult ([_OlivM.Entrees]::SetMouseSpeed([int]$V)) "Souris : vitesse du pointeur $V" }; Update-MouseCard } $null 180)
    # précision du pointeur : réglage « Améliorer la précision du pointeur » de Personnalisation (pas de doublon ici)
    $sw = $false; try { $sw = [_OlivM.Entrees]::GetSwap() } catch { Write-Ignored 'Souris' $_ }
    Add-PeriRow $b 'Inverser les boutons (gaucher)' 'Le bouton droit devient le bouton principal (clic, sélection, glisser).' (New-Toggle $sw { param($s, $e) if (Test-SameUser 'Souris' 'Paramètres > Bluetooth et appareils > Souris') { Write-PeriResult ([_OlivM.Entrees]::SetSwap([bool]$s.IsChecked)) ('Souris : boutons ' + $(if ($s.IsChecked) { 'inversés' } else { 'normaux' })) }; Update-MouseCard })
}
function Update-KeysCard {
    $b = $PeriUI.Keys; $b.Children.Clear()
    $d = 1; $v = 31; try { $d = [_OlivM.Entrees]::GetKeyDelay(); $v = [_OlivM.Entrees]::GetKeySpeed() } catch { Write-Ignored 'Clavier' $_ }
    $di = @(@{ L = 'Court'; V = 0 }, @{ L = 'Moyen  (par défaut)'; V = 1 }, @{ L = 'Long'; V = 2 }, @{ L = 'Très long'; V = 3 })
    # Journal : libellé choisi (« long ») plutôt que la valeur brute de Windows (« 2 »)
    Add-PeriRow $b 'Délai avant répétition' 'Temps à garder une touche enfoncée avant qu''elle se répète.' (New-PickBox $di $d { param($V) if (Test-SameUser 'Clavier' 'Panneau de configuration > Clavier') { Write-PeriResult ([_OlivM.Entrees]::SetKeyDelay([int]$V)) ('Clavier : délai avant répétition ' + (Get-PickLabel $di $V)) }; Update-KeysCard } $null 180)
    $vi = @(31, 28, 24, 20, 16, 12, 8, 4, 0 | ForEach-Object { @{ L = $(switch ($_) { 31 { 'Rapide  (par défaut)' } 0 { 'Lente' } default { "$_" } }); V = $_ } })
    if ($vi.V -notcontains $v) { $vi += @{ L = "$v"; V = $v } }
    Add-PeriRow $b 'Vitesse de répétition' 'Nombre de répétitions par seconde quand une touche reste enfoncée (31 = le plus rapide).' (New-PickBox $vi $v { param($V) if (Test-SameUser 'Clavier' 'Panneau de configuration > Clavier') { Write-PeriResult ([_OlivM.Entrees]::SetKeySpeed([int]$V)) ('Clavier : vitesse de répétition ' + (Get-PickLabel $vi $V)) }; Update-KeysCard } $null 180)
    $st = '0|1'; try { $st = [_OlivM.Entrees]::GetAccess() } catch { Write-Ignored 'Clavier' $_ }
    $p = $st -split '\|'; $off = $p[0] -eq '0' -and $p[1] -eq '0'
    Add-PeriRow $b 'Désactiver touches rémanentes et raccourcis' 'Coupe les touches rémanentes, les touches filtres et les touches bascules, et leurs raccourcis (Maj 5 fois, Maj droite 8 secondes, Verr Num 5 secondes) qui s''ouvrent par erreur en jeu ou en tapant.' (New-Toggle $off { param($s, $e) if (Test-SameUser 'Clavier' 'Paramètres > Accessibilité > Clavier') { Write-PeriResult ([_OlivM.Entrees]::SetAccessOff([bool]$s.IsChecked)) ('Clavier : touches rémanentes et raccourcis ' + $(if ($s.IsChecked) { 'désactivés' } else { 'raccourcis réactivés' })) }; Update-KeysCard })
}
# Bluetooth : appareils associés = nœuds BTHENUM\DEV_<adresse> (classique) et BTHLE\DEV_<adresse> (basse consommation) ;
# batterie : propriété DEVPKEY_Bluetooth_Battery ({104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2), quand l'appareil la donne ;
# connecté : propriété DEVPKEY_Device_IsConnected ({83DA6326-97A6-4088-9453-A1923F573B29} 15)
$BtScript = @'
$r = @{ Items = @(); Error = $null; Radio = $true }
try {
    $seen = @{}
    $all = @(Get-PnpDevice -ErrorAction Stop)
    # adaptateur Bluetooth présent (USB, PCI... : hors appareils associés et services BTH*)
    $r.Radio = [bool](@($all | Where-Object { "$($_.Class)" -eq 'Bluetooth' -and $_.Present -and $_.InstanceId -notmatch '^(BTHENUM|BTHLE|BTHLEDEVICE|BTH|SWD)\\' }).Count)
    foreach ($d in @($all | Where-Object { $_.InstanceId -match '^(BTHENUM|BTHLE)\\DEV_([0-9A-F]{12})' })) {
        $mac = ([regex]::Match($d.InstanceId, 'DEV_([0-9A-F]{12})')).Groups[1].Value
        $bat = $null; $con = $null
        try { $p = Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2' -ErrorAction Stop; if ($null -ne $p.Data -and "$($p.Data)" -ne '') { $bat = [int]$p.Data } } catch { $null = $_ }
        try { $p = Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName '{83DA6326-97A6-4088-9453-A1923F573B29} 15' -ErrorAction Stop; if ($null -ne $p.Data) { $con = [bool]$p.Data } } catch { $null = $_ }
        $ct = ''; try { $ct = "$((Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName '{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c} 2' -ErrorAction Stop).Data)" } catch { $null = $_ }
        # même adresse en Bluetooth classique et basse consommation : un seul élément, complété (avant : le 2e était sauté avec sa
        # batterie et sa connexion)
        $s = $seen[$mac]
        if ($s) { if ($null -eq $s.Bat) { $s.Bat = $bat }; if ($con -eq $true -or $null -eq $s.Con) { $s.Con = $con }; if ("$($d.Status)" -eq 'OK') { $s.Ok = $true }; if (-not $s.Ct) { $s.Ct = $ct }; continue }
        $r.Items += $seen[$mac] = @{ Name = "$($d.FriendlyName)"; Mac = $mac; Le = $d.InstanceId -like 'BTHLE*'; Bat = $bat; Con = $con; Ok = "$($d.Status)" -eq 'OK'; Class = "$($d.Class)"; Ct = $ct }
    }
    # casques : batterie donnée par le service mains libres (BTHENUM\{0000111E...), pas par l'appareil lui-même
    foreach ($s in @($r.Items | Where-Object { $null -eq $_.Bat -and $_.Con -ne $false })) {
        foreach ($d in @($all | Where-Object { $_.InstanceId -like 'BTHENUM\{0000111E*' -and $_.InstanceId -like "*$($s.Mac)*" } | Select-Object -First 1)) {
            try { $p = Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2' -ErrorAction Stop; if ($null -ne $p.Data -and "$($p.Data)" -ne '') { $s.Bat = [int]$p.Data } } catch { $null = $_ }
        }
    }
} catch { $r.Error = $_.Exception.Message }
$Sync.Bt = $r
'@
function Start-BtRead {
    if ($BgJobs.ContainsKey('Bt')) { return }
    $PeriUI.Bt.Children.Clear(); [void](New-NoteText 'Lecture des appareils...' 'Muted' (New-Thickness 38 0 10 10) $PeriUI.Bt)
    Start-BgJob 'Bt' $BtScript
}
$BgJobDone['Bt'] = { Update-BtCard }
function Update-BtCard {
    $b = $PeriUI.Bt; if (-not $b) { return }; $b.Children.Clear(); $r = $Sync.Bt
    # 2.0 b37 : PC sans Bluetooth (adaptateur absent, aucun appareil associé) : carte masquée (avant : « Aucun appareil
    # Bluetooth associé » et un bouton de recherche inutilisable)
    # carte masquée par l'utilisateur (clic droit > Masquer cette carte) jamais réaffichée ici : visibilité rendue à
    # Update-CardVisibility quand un adaptateur réapparaît
    $none = [bool]($r -and -not $r.Error -and -not $r.Radio -and -not @($r.Items | Where-Object { $_ }).Count)
    if ($PeriUI.BtCard) {
        if ($none) { $PeriUI.BtCard.Visibility = 'Collapsed'; $PeriUI.BtNone = $true }
        elseif ($PeriUI.BtNone) { $PeriUI.BtNone = $false; try { Update-CardVisibility 'Hw' } catch { Write-Ignored 'Cartes masquées' $_ } }
    }
    if (-not $r -or $r.Error) { [void](New-NoteText ('Appareils illisibles' + $(if ($r.Error) { " : $($r.Error)" } else { '' })) 'Muted' (New-Thickness 38 0 10 10) $b); return }
    # un même appareil peut être associé 2 fois (Bluetooth classique pour le son, basse consommation pour la batterie : casque
    # Jabra...) : regroupé comme dans Paramètres, par conteneur Windows, une seule ligne ; par le nom seulement si l'un des
    # deux n'a pas de conteneur et à nom identique (avant : début de nom, « MX Master 3 » et « MX Master 3S » fusionnés, et
    # « Oublier » dissociait les deux)
    $raw = @($r.Items | Where-Object { $_ }); $grp = [Collections.ArrayList]::new()
    foreach ($d in $raw) {
        $g = $null
        foreach ($x in $grp) {
            if (Test-BtSameDevice $d $x) { $g = $x; break }
        }
        if (-not $g) { $g = @{ Name = $d.Name; Names = [Collections.ArrayList]::new(); Ct = [Collections.ArrayList]::new(); Macs = [Collections.ArrayList]::new(); Mac = $d.Mac; Le = $d.Le; Bat = $null; Con = $null; Ok = $false; Kinds = [Collections.ArrayList]::new() }; [void]$grp.Add($g) }
        [void]$g.Names.Add($d.Name); if ($d.Ct) { [void]$g.Ct.Add($d.Ct) }; [void]$g.Macs.Add($d.Mac); [void]$g.Kinds.Add($(if ($d.Le) { 'basse consommation' } else { 'classique' }))
        if ($d.Name.Length -lt $g.Name.Length) { $g.Name = $d.Name }
        if ($null -ne $d.Bat) { $g.Bat = $d.Bat }; if ($d.Con -eq $true) { $g.Con = $true } elseif ($null -eq $g.Con) { $g.Con = $d.Con }; if ($d.Ok) { $g.Ok = $true }
    }
    $items = @($grp | Sort-Object { -not $_.Con }, Name)
    if (-not $items.Count) { [void](New-NoteText 'Aucun appareil Bluetooth associé.' 'Muted' (New-Thickness 38 0 10 4) $b); Add-BtScanPart $b; return }
    foreach ($d in $items) {
        $st = $(if ($d.Con -eq $true) { 'connecté' } elseif ($d.Con -eq $false) { 'non connecté' } elseif ($d.Ok) { 'présent' } else { 'absent' })
        $sub = @($st); if ($null -ne $d.Bat) { $sub += "batterie $($d.Bat) %" }; $sub += 'Bluetooth ' + ((@($d.Kinds) | Sort-Object -Unique) -join ' et ')
        $rm = New-ToolButton 'Oublier' $d { param($s, $e) Remove-BtDevice $s.Tag }
        $rm.ToolTip = 'Supprime l''association : l''appareil ne se reconnecte plus seul, à réassocier avec « Ajouter un appareil » (mode appairage sur l''appareil).'; $rm.IsEnabled = -not $PeriUI.BtBusy
        $row = New-ToolRow $d.Name ($sub -join '  ·  ') @($rm) ((Get-Plural @($d.Macs).Count 'Adresse ' 'Adresses ') + ((@($d.Macs) | ForEach-Object { ($_ -split '(..)' | Where-Object { $_ }) -join ':' }) -join ', '))
        if ($null -ne $d.Bat -and $d.Bat -le 20) { $row.Sub.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush') }
        if ($d.Con -eq $false) { $row.Main.Opacity = 0.6 }
        [void]$b.Children.Add($row.Row)
    }
    Add-BtScanPart $b
}
# même appareil : même conteneur Windows, ou nom identique quand l'un des deux n'a pas de conteneur
function Test-BtSameDevice($D, $G) {
    if ($D.Ct -and @($G.Ct) -contains $D.Ct) { return $true }
    ((-not $D.Ct -or -not @($G.Ct).Count) -and @($G.Names) -contains $D.Name)
}
# recherche et association : bouton « Ajouter un appareil », appareils à proximité avec « Associer »
function Add-BtScanPart($B) {
    $busy = $PeriUI.BtBusy
    $ab = New-ToolButton $(switch ($busy) { 'Scan' { 'Recherche en cours...' } 'Pair' { 'Association en cours...' } 'Unpair' { 'Oubli en cours...' } default { 'Ajouter un appareil' } }) $null { Start-BtOp @{ Mode = 'Scan' } } 'PrimaryBtn'
    $ab.IsEnabled = -not $busy; $ab.ToolTip = 'Cherche les appareils Bluetooth à proximité (10 à 20 s) : mettre l''appareil en mode appairage avant.'
    [void]$B.Children.Add((New-ToolBar @($ab)))
    $f = @($PeriUI.BtFound | Where-Object { $_ })
    if ($null -ne $PeriUI.BtFound -and -not $busy) {
        $h = New-Text $(if ($f.Count) { 'Appareils à proximité' } else { 'Aucun appareil trouvé : vérifier qu''il est en mode appairage, puis relancer.' }) $(if ($f.Count) { '' } else { 'Muted' })
        if ($f.Count) { $h.FontWeight = [Windows.FontWeights]::SemiBold }; $h.TextWrapping = 'Wrap'; $h.Margin = New-Thickness 38 0 10 4; [void]$B.Children.Add($h)
        foreach ($d in $f) {
            $pb = New-ToolButton 'Associer' $d { param($s, $e) Start-BtOp @{ Mode = 'Pair'; Id = $s.Tag.Id; Name = $s.Tag.Name } }
            $r = New-ToolRow $d.Name $(if ($d.Le) { 'Bluetooth basse consommation' } else { 'Bluetooth' }) @($pb) ''
            [void]$B.Children.Add($r.Row)
        }
    }
    $sp = [Windows.Controls.Border]::new(); $sp.Height = 8; [void]$B.Children.Add($sp)
}
# Bluetooth par les API Windows (WinRT, comme Paramètres) : recherche d'appareils à proximité, association, oubli (aussi les
# appareils Bluetooth basse consommation, que l'ancienne API BluetoothRemoveDevice ne trouvait pas : code 1168)
$BtOpScript = @'
$q = $Sync.BtOp; $q.Ok = $false; $q.Msg = ''; $q.Found = @()
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $at = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    $await = { param($Op, [type]$T, [int]$Ms = 30000) $t = $at.MakeGenericMethod($T).Invoke($null, @($Op)); if (-not $t.Wait($Ms)) { throw 'délai dépassé' }; $t.Result }
    $null = [Windows.Devices.Enumeration.DeviceInformation,Windows.Devices.Enumeration,ContentType=WindowsRuntime]
    $null = [Windows.Devices.Bluetooth.BluetoothDevice,Windows.Devices.Bluetooth,ContentType=WindowsRuntime]
    $null = [Windows.Devices.Bluetooth.BluetoothLEDevice,Windows.Devices.Bluetooth,ContentType=WindowsRuntime]
    $DI = [Windows.Devices.Enumeration.DeviceInformation]; $Col = [Windows.Devices.Enumeration.DeviceInformationCollection]
    $find = { param([bool]$Paired) $l = @()
        foreach ($sel in @([Windows.Devices.Bluetooth.BluetoothDevice]::GetDeviceSelectorFromPairingState($Paired), [Windows.Devices.Bluetooth.BluetoothLEDevice]::GetDeviceSelectorFromPairingState($Paired))) {
            try { $l += @(& $await ($DI::FindAllAsync($sel)) $Col 20000) } catch { $null = $_ } }
        $l }
    switch ($q.Mode) {
        'Scan' {
            $q.Found = @(& $find $false | Where-Object { $_.Name } | ForEach-Object { @{ Id = "$($_.Id)"; Name = "$($_.Name)"; Le = "$($_.Id)" -like '*BluetoothLE*' } } | Sort-Object { $_.Id } -Unique | Sort-Object { $_.Name })
            $q.Ok = $true
        }
        'Pair' {
            $d = & $await ($DI::CreateFromIdAsync($q.Id)) $DI
            $r = & $await ($d.Pairing.PairAsync()) ([Windows.Devices.Enumeration.DevicePairingResult]) 60000
            $q.Ok = "$($r.Status)" -in 'Paired', 'AlreadyPaired'; $q.Msg = "$($r.Status)"
        }
        'Unpair' {
            # appareil associé retrouvé par son adresse (dans l'identifiant Windows : ...-aa:bb:cc:dd:ee:ff)
            $macs = @($q.Macs | ForEach-Object { (($_ -split '(..)' | Where-Object { $_ }) -join ':').ToLower() })
            $hits = @(& $find $true | Where-Object { $id = "$($_.Id)".ToLower(); @($macs | Where-Object { $id.EndsWith($_) }).Count })
            # aucune association restante (déjà oubliée, ou nœud Windows resté après l'oubli) : rien à faire, liste relue
            if (-not $hits.Count) { $q.Ok = $true; $q.Msg = 'déjà oublié' }
            # toutes les associations de l'appareil retirées (avant : une seule réussite suffisait à le dire oublié)
            $q.Ok = $true
            foreach ($d in $hits) { $r = & $await ($d.Pairing.UnpairAsync()) ([Windows.Devices.Enumeration.DeviceUnpairingResult]); if ("$($r.Status)" -notin 'Unpaired', 'AlreadyUnpaired') { $q.Ok = $false; $q.Msg = "$($r.Status)" } }
        }
    }
} catch { $q.Msg = $_.Exception.Message }
'@
function Start-BtOp([hashtable]$Req) {
    if ($BgJobs.ContainsKey('BtOp')) { return }
    $Sync.BtOp = [hashtable]::Synchronized($Req); $PeriUI.BtBusy = $Req.Mode
    Start-BgJob 'BtOp' $BtOpScript; Update-BtCard
}
$BgJobDone['BtOp'] = {
    $q = $Sync.BtOp; $PeriUI.BtBusy = $null; if (-not $q) { return }
    switch ($q.Mode) {
        'Scan' { $PeriUI.BtFound = @($q.Found | Where-Object { $_ }); if (-not $q.Ok) { Write-UiLog "Bluetooth : recherche impossible ($($q.Msg))." 'ERROR' } }
        'Pair' { if ($q.Ok) { Write-UiLog "Bluetooth : « $($q.Name) » associé." 'OK'; Add-SessionEvent 'Réglages' 'Bluetooth' "$($q.Name) associé" 'ok'; $PeriUI.BtFound = @($PeriUI.BtFound | Where-Object { $_.Id -ne $q.Id }) }
                 else { Write-UiLog "Bluetooth : association de « $($q.Name) » refusée ($($q.Msg))." 'ERROR'; Invoke-OutOfTick { param($a) Show-Info $a.M 'Error' } @{ M = "Association de « $($q.Name) » impossible ($($q.Msg)).`n`nMettre l'appareil en mode appairage puis réessayer ; un appareil qui demande un code se règle depuis Paramètres > Bluetooth et appareils." } } }
        'Unpair' { if ($q.Ok) { Write-UiLog "Bluetooth : « $($q.Name) » $(if ($q.Msg -eq 'déjà oublié') { 'déjà oublié' } else { 'oublié' })." 'OK'; Add-SessionEvent 'Réglages' 'Bluetooth' "$($q.Name) oublié" 'ok' }
                   else { Write-UiLog "Bluetooth : « $($q.Name) » non oublié ($($q.Msg))." 'ERROR'; Invoke-OutOfTick { param($a) Show-Info $a.M 'Error' } @{ M = "Windows a refusé d'oublier « $($q.Name) » ($($q.Msg))." } } }
    }
    if ($q.Mode -eq 'Scan') { Update-BtCard } else { Start-BtRead }
}
function Remove-BtDevice($D) {
    if (-not (Confirm-Action "Oublier « $($D.Name) » ?`n`nL'appareil ne se reconnecte plus seul ; à réassocier ici (Ajouter un appareil) en mode appairage.")) { return }
    Start-BtOp @{ Mode = 'Unpair'; Macs = @($D.Macs); Name = $D.Name }
}

# ---------- Son (onglet Périphériques) : sorties et entrées (par défaut, volume, muet, propriétés), volume par
# application sur la sortie par défaut (_OlivM.Son). Relu à chaque ouverture de l'onglet et par Actualiser.
function New-SoundCard {
    $c = New-Card 'Son' '' ([string][char]0xE767)
    $PeriUI.Snd = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($PeriUI.Snd)
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { Update-SoundCardSafe })
    [void]$Ui.HwLeft.Children.Insert(0, $c.Card)
    Update-SoundCardSafe
}
# erreur de lecture du son : affichée dans la carte et au journal (avant : carte vide sans explication)
function Update-SoundCardSafe {
    try { Update-SoundCard } catch {
        $m = $_.Exception.Message; if ($_.Exception.InnerException) { $m += ' / ' + $_.Exception.InnerException.Message }
        Write-UiLog "Son : $m" 'ERROR'
        $PeriUI.Snd.Children.Clear(); [void](New-NoteText "Lecture du son impossible : $m" 'Muted' (New-Thickness 38 0 10 10) $PeriUI.Snd)
    }
}
function New-SndSlider([int]$Val, $Tag, [scriptblock]$OnSet) {
    $s = [Windows.Controls.Slider]::new(); $s.Minimum = 0; $s.Maximum = 100; $s.Value = [math]::Max([int]0, [int]$Val); $s.Width = 150; $s.VerticalAlignment = 'Center'
    $s.IsSnapToTickEnabled = $true; $s.TickFrequency = 1; $s.IsMoveToPointEnabled = $true; $s.Tag = @{ T = $Tag; Set = $OnSet; L = $null; H = $null }
    $s.Add_ValueChanged({ param($o, $e) $t = $o.Tag; if ($t.L) { $t.L.Text = '{0} %' -f [int]$o.Value }; if ($t.H) { $t.H.Text = '{0} %' -f [int]$o.Value }; & $t.Set $t.T ([int]$o.Value) })
    $s
}
# ligne d'un périphérique : nom et état, réglages (curseur, muet, par défaut, propriétés) dessous ; $Fold (périphérique par défaut
# d'une section) : flèche, clic sur la ligne = autres périphériques de la section affichés ou masqués
function Add-SndRow($B, [string]$Main, [string]$Sub, [int]$Vol, $Tag, [scriptblock]$OnVol, [object[]]$Btns, [string]$Tip, $Fold) {
    $bd = [Windows.Controls.Border]::new(); $bd.Style = $Window.FindResource('SvcRow'); $bd.Padding = New-Thickness 10 6 8 6; $bd.Margin = New-Thickness 30 0 10 0
    $bd.BorderThickness = New-Thickness 0 0 0 1; $bd.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'LineBrush')
    $sp = [Windows.Controls.StackPanel]::new(); $bd.Child = $sp
    $hg = [Windows.Controls.Grid]::new(); foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$hg.ColumnDefinitions.Add($cd) }
    $tp = [Windows.Controls.StackPanel]::new(); $tp.VerticalAlignment = 'Center'
    $t1 = New-Text $Main; $t1.FontWeight = [Windows.FontWeights]::SemiBold; $t1.TextTrimming = 'CharacterEllipsis'; [void]$tp.Children.Add($t1)
    $t2 = $null; if ($Sub) { $t2 = New-Text $Sub 'Muted'; [void]$tp.Children.Add($t2) }
    [void]$hg.Children.Add($tp)
    if ($Fold) {
        # libellé « N autres » suivi du chevron commun (New-FoldChevron), dépliage animé (Set-Fold)
        $ch = New-Text '' 'Muted'; $ch.VerticalAlignment = 'Center'
        $ch.Inlines.Add([Windows.Documents.Run]::new($Fold.Label + '  ')); $ar = New-FoldChevron ([bool]$Fold.Open) -Run; $ch.Inlines.Add($ar)
        [Windows.Controls.Grid]::SetColumn($ch, 1); [void]$hg.Children.Add($ch)
        $hg.Background = [Windows.Media.Brushes]::Transparent; $hg.Cursor = [Windows.Input.Cursors]::Hand
        $hg.ToolTip = 'Afficher ou masquer les autres périphériques'
        $hg.Tag = @{ P = $Fold.Panel; A = $ar; K = $Fold.Key }
        $hg.Add_MouseLeftButtonUp({ param($s, $e) $t = $s.Tag; $o = $t.P.Visibility -ne 'Visible'; Set-Fold $t.P $o; Set-FoldChevron $t.A $o; $PeriUI.SndOpen[$t.K] = $o })
    }
    [void]$sp.Children.Add($hg)
    $dp = [Windows.Controls.StackPanel]::new(); $dp.Orientation = 'Horizontal'; $dp.Margin = New-Thickness 0 6 0 2
    $sl = New-SndSlider $Vol $Tag $OnVol; $sl.Width = 200
    $lab = New-Text ('{0} %' -f [math]::Max([int]0, [int]$Vol)) 'Muted'; $lab.Width = 44; $lab.TextAlignment = 'Right'; $lab.VerticalAlignment = 'Center'; $lab.Margin = New-Thickness 6 0 8 0
    $sl.Tag.L = $lab
    [void]$dp.Children.Add($sl); [void]$dp.Children.Add($lab); foreach ($x in $Btns) { if ($x) { [void]$dp.Children.Add($x) } }
    [void]$sp.Children.Add($dp)
    if ($Tip) { $tp.ToolTip = $Tip }
    [void]$B.Children.Add($bd)
    @{ Row = $bd; Main = $t1; Sub = $t2 }
}
function Update-SoundCard {
    $b = $PeriUI.Snd; if (-not $b) { return }; $b.Children.Clear()
    $devs = @(); try { $devs = @([_OlivM.Son]::List() | ForEach-Object { $p = $_ -split '\|'; @{ F = [int]$p[0]; Id = $p[1]; Name = $p[2]; Def = $p[3] -eq '1'; Vol = [int]$p[4]; Mute = $p[5] -eq '1' } }) }
    catch { [void](New-NoteText "Périphériques audio illisibles : $($_.Exception.Message)" 'Muted' (New-Thickness 38 0 10 10) $b); return }
    foreach ($f in 0, 1) {
        if ($f -eq 1) { Add-SndSep $b }
        $h = New-Text $(if ($f -eq 0) { 'Sortie (haut-parleurs, casque)' } else { 'Entrée (micro)' }); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 38 10 10 2; [void]$b.Children.Add($h)
        $l = @($devs | Where-Object { $_.F -eq $f } | Sort-Object { -not $_.Def }, Name); $foldDone = $false
        if (-not $l.Count) { [void](New-NoteText 'Aucun périphérique actif.' 'Muted' (New-Thickness 46 0 10 4) $b); continue }
        # périphérique par défaut affiché, les autres repliés sous lui (clic sur le périphérique par défaut)
        if (-not $PeriUI.SndOpen) { $PeriUI.SndOpen = @{} }
        $others = [Windows.Controls.StackPanel]::new(); $ok = "sec$f"; $others.Visibility = $(if ($PeriUI.SndOpen[$ok]) { 'Visible' } else { 'Collapsed' })
        # sans périphérique par défaut dans la section, tout est affiché : pas de « N autres » sur un panneau vide
        $hasDef = @($l | Where-Object { $_.Def }).Count -gt 0
        $nOth = $(if ($hasDef) { @($l | Where-Object { -not $_.Def }).Count } else { 0 })
        foreach ($d in $l) {
            $dst = $(if ($d.Def -or -not $hasDef) { $b } else { $others })
            $fold = $null
            if ($dst -eq $b -and $nOth -and -not $foldDone) { $fold = @{ Panel = $others; Open = [bool]$PeriUI.SndOpen[$ok]; Key = $ok; Label = $(if ($nOth -gt 1) { "$nOth autres" } else { '1 autre' }) } }
            $btns = @()
            $mb = New-ToolIconButton $(if ($d.Mute) { 0xE74F } else { 0xE767 }) $(if ($d.Mute) { 'Muet : cliquer pour rétablir le son' } else { 'Couper le son' }) $d { param($s, $e) $rc = -1; try { $rc = [_OlivM.Son]::SetMute($s.Tag.Id, -not $s.Tag.Mute) } catch { Write-Ignored 'Son : muet' $_ }; if ($rc -ne 0) { Write-UiLog "Son : muet refusé (code $rc)." 'ERROR'; Show-Toast 'Muet refusé par Windows.' $false }; Update-SoundCardSafe }
            $btns += $mb
            $pw = New-ToolButton 'Propriétés' $d { param($s, $e) Open-SndProp $s.Tag }
            $pw.ToolTip = 'Ouvre le panneau Son de Windows (onglet Lecture ou Enregistrement) : double-clic sur ce périphérique pour ses propriétés (onglets Améliorations, Avancé...).'
            if (-not $d.Def) { $btns += New-ToolButton 'Par défaut' $d { param($s, $e) $rc = [_OlivM.Son]::SetDefault($s.Tag.Id); if ($rc -eq 0) { Write-UiLog "Son : « $($s.Tag.Name) » par défaut." 'OK'; Add-SessionEvent 'Réglages' 'Son' "$($s.Tag.Name) par défaut" 'ok' } else { Write-UiLog "Son : choix par défaut refusé (code $rc)." 'ERROR'; Show-Info "Windows a refusé (code $rc)." 'Error' }; Update-SoundCardSafe } }
            # effets audio : non proposés. Microsoft réserve ce réglage au service audio (« les clients ne doivent pas modifier
            # ces propriétés », documentation Core Audio), le registre est protégé et les pilotes récents l'ignorent ; la liste des
            # effets dépend de chaque pilote. Bouton vers la page Son de Paramètres, où Windows les gère
            $btns += $pw
            $sub = @($(if ($d.Def) { 'par défaut' } else { '' }), $(if ($d.Mute) { 'muet' } else { '' })) | Where-Object { $_ }
            $r = Add-SndRow $dst $d.Name ($sub -join '  ·  ') $d.Vol $d { param($T, $V) $rc = -1; try { $rc = [_OlivM.Son]::SetVolume($T.Id, $V) } catch { Write-Ignored 'Son : volume' $_ }; Write-SndRefusal $rc 'Volume' } $btns '' $fold
            if ($fold) { $foldDone = $true; [void]$b.Children.Add($others) }
            if ($d.Def) { $r.Main.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush') }
            if ($d.Mute) { $r.Sub.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush') }
        }
    }
    # applications (sortie par défaut)
    # muet « -1 » : session réglable seulement par IChannelAudioVolume (pas de muet : bouton absent)
    $apps = @(); try { $apps = @([_OlivM.Son]::Apps() | ForEach-Object { $p = $_ -split '\|', 5; @{ Pid = [int]$p[0]; Name = $p[1]; Vol = [int]$p[2]; Mute = $p[3] -eq '1'; NoMute = $p[3] -eq '-1'; Sid = $p[4] } }) } catch { Write-Ignored 'Son : applications' $_ }
    $skip = ''; try { $skip = "$([_OlivM.Son]::LastSkipped)" } catch { $skip = '' }
    if ($skip -and $skip -ne $PeriUI.SndSkip) { $PeriUI.SndSkip = $skip; Write-FileLog "Son : sessions sans volume réglable écartées (pid et code) : $skip" }
    Add-SndSep $b
    $h = New-Text 'Volume des applications'; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 38 10 10 2; [void]$b.Children.Add($h)
    if (-not $apps.Count) { [void](New-NoteText $(if ($skip) { 'Volume par application non pris en charge par cette version de Windows.' } else { 'Aucune application ne joue de son.' }) 'Muted' (New-Thickness 46 0 10 4) $b) }
    $seen = @{}
    foreach ($a in $apps) {
        $n = $a.Name; $pr = $null
        if (-not $n -or $n -like '@*') { try { $pr = Get-Process -Id $a.Pid -ErrorAction Stop; $n = $(if ($pr.MainWindowTitle -and $pr.Description) { $pr.Description } elseif ($pr.Description) { $pr.Description } else { $pr.ProcessName }) } catch { $n = "Processus $($a.Pid)" } }
        if ($seen.ContainsKey("$n|$($a.Pid)")) { continue }; $seen["$n|$($a.Pid)"] = 1
        $mb = $null
        if (-not $a.NoMute) { $mb = New-ToolIconButton $(if ($a.Mute) { 0xE74F } else { 0xE767 }) $(if ($a.Mute) { 'Muet : cliquer pour rétablir' } else { 'Couper le son de l''application' }) $a { param($s, $e) $rc = -1; try { $rc = [_OlivM.Son]::SetAppMute($s.Tag.Sid, -not $s.Tag.Mute) } catch { Write-Ignored 'Son : muet de l''application' $_ }; Write-SndRefusal $rc 'Muet'; Update-SoundCardSafe } }
        $r = Add-SndRow $b $n $(if ($a.Mute) { 'muette' } else { '' }) $a.Vol $a { param($T, $V) $rc = -1; try { $rc = [_OlivM.Son]::SetAppVolume($T.Sid, $V) } catch { Write-Ignored 'Son : volume de l''application' $_ }; Write-SndRefusal $rc 'Volume de l''application' } @($mb) '' $null
    }
    $sp = [Windows.Controls.Border]::new(); $sp.Height = 10; [void]$b.Children.Add($sp)
}

# réglage du son refusé (code non nul) : fichier journal et bandeau, une fois par seconde au plus (le curseur appelle à
# chaque cran)
function Write-SndRefusal([int]$Rc, [string]$What) {
    if ($Rc -eq 0) { return }
    $now = [DateTime]::UtcNow; if ($PeriUI.SndErrAt -and ($now - $PeriUI.SndErrAt).TotalSeconds -lt 1) { return }; $PeriUI.SndErrAt = $now
    Write-FileLog ('Son : {0} refusé (code {1}).' -f $What, $(if ($Rc -eq -1) { 'session ou périphérique introuvable' } elseif ($Rc -eq -2) { 'non réglable' } else { '0x{0:X8}' -f $Rc })) 'WARN'
    Show-Toast "$What refusé par Windows." $false
}
function Add-SndSep($B) { $l = [Windows.Controls.Border]::new(); $l.Height = 1; $l.Margin = New-Thickness 30 10 10 2; $l.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'LineBrush'); [void]$B.Children.Add($l) }
# Propriétés d'un périphérique : panneau Son de Windows (mmsys.cpl) ouvert sur l'onglet Lecture (sortie) ou Enregistrement
# (entrée). Avant : tâche de fond dont le script n'existait pas (rien ne s'ouvrait, message « non ouvertes » dans le Journal)
function Open-SndProp($D) {
    $tab = $(if ([int]$D.F -eq 1) { 1 } else { 0 })
    try {
        Start-Process -FilePath "$env:windir\System32\control.exe" -ArgumentList "mmsys.cpl,,$tab" -ErrorAction Stop
        Show-Toast ('Panneau Son ouvert : double-clic sur « {0} » pour ses propriétés.' -f $D.Name)
    } catch { Write-UiLog "Son : panneau Son non ouvert - $($_.Exception.Message)" 'ERROR'; Show-Toast 'Panneau Son non ouvert.' $false }
}
