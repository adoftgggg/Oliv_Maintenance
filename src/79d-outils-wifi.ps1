# ================= Réseaux Wi-Fi enregistrés (netsh wlan export profile key=clear : XML indépendant de la langue)
$WifiScript = @'
$r = @{ Items = @() }
# profils exportés avec les clés en clair : sous-dossier unique du dossier protégé de l'application (Outils), créé
# directement avec des droits réservés aux Administrateurs et à SYSTEM (sans héritage : le dossier Outils est lisible par
# les Utilisateurs). Avant : %TEMP% du compte administrateur, lisible par ses programmes non élevés quand ce compte est
# celui de la session. Dossier de l'application non protégé : lecture refusée. Supprimé dans tous les cas ; restes d'une
# lecture interrompue (ici et dans %TEMP%, versions précédentes) effacés avant chaque lecture, par handle (_OlivM.SafeFs)
foreach ($old in @([IO.Directory]::GetDirectories($env:TEMP, 'olivm-wifi-*'))) { try { [void][_OlivM.SafeFs]::Remove($old, $env:TEMP, $false) } catch { $null = $_ } }
$base = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils'
$dir = Join-Path $base ('olivm-wifi-' + [guid]::NewGuid().ToString('N'))
try {
    if (-not $Sync.AppDirSafe) { throw ('dossier de l''application ({0}) non sécurisé : mots de passe Wi-Fi non lus.' -f (Split-Path $base)) }
    [void][IO.Directory]::CreateDirectory($base)
    foreach ($old in @([IO.Directory]::GetDirectories($base, 'olivm-wifi-*'))) { try { [void][_OlivM.SafeFs]::Remove($old, $base, $false) } catch { $null = $_ } }
    $ds = [Security.AccessControl.DirectorySecurity]::new()
    $ds.SetAccessRuleProtection($true, $false)
    foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') {
        $ds.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid), 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow'))
    }
    # DROITS DU PROPRIÉTAIRE (S-1-3-4) réduits à la lecture des attributs : si le propriétaire est le compte lui-même (et non
    # le groupe Administrateurs), ses programmes non élevés ne peuvent pas réécrire ces droits (droit implicite du propriétaire)
    $ds.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-3-4'), 'ReadAttributes', 'ContainerInherit, ObjectInherit', 'None', 'Allow'))
    [void][IO.Directory]::CreateDirectory($dir, $ds)
    $out = & (Join-Path $env:windir 'System32\netsh.exe') wlan export profile key=clear folder="$dir" 2>&1
    $files = @(Get-ChildItem -LiteralPath $dir -Filter *.xml -File)
    if (-not $files.Count -and $LASTEXITCODE -ne 0) { $r.Error = ((@($out) | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) -join ' ') }
    $seen = @{}
    foreach ($f in $files) {
        try {
            $x = [xml][IO.File]::ReadAllText($f.FullName)
            $n = "$($x.WLANProfile.name)"; if (-not $n -or $seen.ContainsKey($n)) { continue }; $seen[$n] = 1
            $sec = $x.WLANProfile.MSM.security
            $r.Items += [pscustomobject]@{ Name = $n; Auth = "$($sec.authEncryption.authentication)"; Key = "$($sec.sharedKey.keyMaterial)"; Auto = "$($x.WLANProfile.connectionMode)" -eq 'auto' }
        } catch { $null = $_ }
    }
} catch { $r.Error = $_.Exception.Message }
finally { if ([IO.Directory]::Exists($dir)) { try { [void][_OlivM.SafeFs]::Remove($dir, $base, $false) } catch { Write-Ignored 'Suppression des profils Wi-Fi exportés' $_ } } }
$Sync.Wifi = $r
'@
function Start-WifiRead {
    if ($BgJobs.ContainsKey('Wifi')) { return }
    $ToolsUI.WifiBody.Children.Clear(); $t = New-Text 'Lecture des réseaux enregistrés...' 'Muted'; $t.Margin = New-Thickness 38 0 10 12; [void]$ToolsUI.WifiBody.Children.Add($t)
    $Sync.Wifi = $null; Start-BgJob 'Wifi' $WifiScript
}
$BgJobDone['Wifi'] = { Update-WifiCard $Sync.Wifi }
function Get-WifiAuthText([string]$A) { $(switch -Regex ($A) { '^open$' { 'ouvert, sans mot de passe' } 'WPA3' { 'WPA3' } 'WPA2PSK' { 'WPA2' } 'WPAPSK' { 'WPA' } 'WPA2$|WPA$' { 'WPA entreprise (identifiants)' } default { $A } }) }
function Update-WifiCard($R) {
    $b = $ToolsUI.WifiBody; $b.Children.Clear()
    $items = @($(if ($R) { $R.Items }) | Sort-Object Name)
    if (-not $items.Count) {
        $t = New-Text $(if ($R -and $R.Error) { "Aucun réseau lisible : $($R.Error)" } else { 'Aucun réseau Wi-Fi enregistré sur ce PC.' }) 'Muted'; $t.TextWrapping = 'Wrap'; $t.Margin = New-Thickness 38 0 10 12
        [void]$b.Children.Add($t); return
    }
    foreach ($w in $items) {
        $hasKey = [bool]$w.Key
        $sec = @{ Shown = $false; Clear = $w.Key + '   ·   ' + (Get-WifiAuthText $w.Auth); Masked = (Get-MaskedText 'xxxxxxxxxx') + '   ·   ' + (Get-WifiAuthText $w.Auth) }
        $eye = $(if ($hasKey) { New-ToolIconButton 0xE7B3 'Afficher / masquer le mot de passe' $sec { param($s, $e) Switch-ToolSecret $s.Tag $s } })
        $cp = $(if ($hasKey) { New-ToolIconButton 0xE8C8 'Copier le mot de passe' $w { param($s, $e) [void](Invoke-CopyButton $s $s.Tag.Key 'Copié' ('Mot de passe du réseau Wi-Fi « {0} » copié.' -f $s.Tag.Name) -Secret) } })
        $del = New-ToolIconButton 0xE74D 'Oublier ce réseau' $w { param($s, $e) Remove-WifiProfile $s.Tag.Name }
        $sub = $(if ($hasKey) { (Get-MaskedText 'xxxxxxxxxx') + '   ·   ' + (Get-WifiAuthText $w.Auth) } else { Get-WifiAuthText $w.Auth })
        $row = New-ToolRow $w.Name $sub @($eye, $cp, $del) $(if ($w.Auto) { 'Connexion automatique' } else { 'Connexion manuelle' })
        $sec.Box = $row.Sub
        [void]$b.Children.Add($row.Row)
    }
    $n = New-Text ('{0} {1}. Mot de passe en clair visible uniquement ici (droits administrateur).' -f $items.Count, (Get-Plural $items.Count 'réseau enregistré' 'réseaux enregistrés')) 'Muted'; $n.FontSize = 12; $n.TextWrapping = 'Wrap'; $n.Margin = New-Thickness 40 6 10 12
    [void]$b.Children.Add($n)
}
# nom transmissible à netsh : « * » y désigne tous les profils (« Oublier » les effaçait tous) et un guillemet coupe
# l'argument (Windows PowerShell 5.1 ne l'échappe pas pour un programme externe)
function Test-WifiNameSafe([string]$Name) { $Name.Trim() -ne '' -and $Name.IndexOfAny([char[]]'*?"') -lt 0 }
function Remove-WifiProfile([string]$Name) {
    if (-not (Test-WifiNameSafe $Name)) {
        Write-UiLog "Réseau Wi-Fi « $Name » : suppression refusée ici (nom contenant * ? ou un guillemet, mal compris par netsh)." 'WARN'
        Start-Process 'ms-settings:network-wifisettings'
        Show-Info "Le nom du réseau « $Name » contient un caractère que netsh interprète (* ? ou guillemet) : le supprimer ici risquerait d'effacer d'autres réseaux.`n`nParamètres Windows vient de s'ouvrir : Wi-Fi > Gérer les réseaux connus > $Name > Oublier."
        return
    }
    if (-not (Confirm-Action "Oublier le réseau Wi-Fi « $Name » ?`n`nLe PC ne s'y connecte plus automatiquement ; il faudra ressaisir le mot de passe.")) { return }
    $out = & (Join-Path $env:windir 'System32\netsh.exe') wlan delete profile name="$Name" 2>&1
    if ($LASTEXITCODE -eq 0) { Write-UiLog "Réseau Wi-Fi « $Name » oublié." 'OK'; Add-SessionEvent 'Réglages' 'Réseau Wi-Fi oublié' $Name 'ok' }
    else { $m = (@($out) -join ' ').Trim(); Write-UiLog "Réseau Wi-Fi « $Name » : $m" 'ERROR'; Show-Info "Suppression impossible.`n`n$m" 'Error' }
    Start-WifiRead
}

