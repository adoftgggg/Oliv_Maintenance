# ---------- Confidentialité : accès à la caméra, au micro et à la localisation par application, avec la dernière
# utilisation (journal de Windows : CapabilityAccessManager\ConsentStore du compte, LastUsedTimeStart / Stop) ; extensions
# des navigateurs (Chrome, Edge, Brave, Opera, Vivaldi, Firefox)
$PrivUI = @{}
$PrivCaps = [ordered]@{ webcam = 'Caméra'; microphone = 'Micro'; location = 'Localisation' }
$PrivBase = 'HKCU\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
function New-PrivCard {
    $c = New-Card 'Caméra, micro et localisation' 'Applications qui y ont accès, et quand elles s''en sont servies' ([string][char]0xE722)
    $PrivUI.Perm = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($PrivUI.Perm)
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { Update-PermCard })
    [void]$Ui.SecuMid.Children.Add($c.Card)
    $c = New-Card 'Extensions des navigateurs' 'Modules ajoutés à Chrome, Edge, Brave, Opera, Vivaldi et Firefox' ([string][char]0xE74C)
    $PrivUI.Ext = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($PrivUI.Ext)
    [void](Add-CardIcon $c 0xE72C 'Actualiser' { Update-ExtCard })
    [void]$Ui.SecuMid.Children.Add($c.Card)
    Update-PermCard; Update-ExtCard
}
function Format-PrivWhen($Ft) {
    if (-not $Ft -or [long]$Ft -le 0) { return 'jamais' }
    $d = [DateTime]::FromFileTime([long]$Ft); $a = [DateTime]::Now - $d
    if ($a.TotalMinutes -lt 2) { 'à l''instant' } elseif ($a.TotalHours -lt 1) { 'il y a {0} min' -f [int]$a.TotalMinutes } elseif ($d.Date -eq [DateTime]::Today) { 'aujourd''hui à {0:HH:mm}' -f $d }
    elseif ($d.Date -eq [DateTime]::Today.AddDays(-1)) { 'hier à {0:HH:mm}' -f $d } else { 'le {0:dd/MM/yyyy}' -f $d }
}
# nom lisible : paquet « Microsoft.WindowsCamera_8wekyb3d8bbwe » -> « WindowsCamera » ; bureau « C:#Program Files#x#app.exe » -> « app.exe »
function Get-PrivAppName([string]$K) {
    if ($K -match '#') { return [IO.Path]::GetFileNameWithoutExtension(($K -split '#')[-1]) }
    ($K -replace '_[a-z0-9]{13}$', '' -replace '^[^.]+\.', '') -creplace '(?<=[a-z])(?=[A-Z])', ' '
}
function Update-PermCard {
    $b = $PrivUI.Perm; if (-not $b) { return }; $b.Children.Clear()
    foreach ($cap in $PrivCaps.Keys) {
        $base = "$PrivBase\$cap"
        $all = "$(Get-RegValue $base 'Value')" -ne 'Deny'
        $h = New-Text $PrivCaps[$cap]; $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 38 10 10 2; [void]$b.Children.Add($h)
        # accès global (toutes les applications) et applications de bureau
        $tg = New-ToolButton $(if ($all) { 'Bloquer pour toutes' } else { 'Autoriser' }) @{ K = $base; V = $(if ($all) { 'Deny' } else { 'Allow' }); N = "$($PrivCaps[$cap]) : toutes les applications" } { param($s, $e) Set-PrivValue $s.Tag }
        $r = New-ToolRow 'Toutes les applications' $(if ($all) { 'autorisé' } else { 'bloqué pour toutes les applications' }) @($tg) 'Interrupteur général de Paramètres > Confidentialité et sécurité.'
        if (-not $all) { $r.Sub.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush') }
        [void]$b.Children.Add($r.Row)
        $apps = @()
        $k = Open-RegKey $base
        if ($k) {
            try {
                foreach ($n in $k.GetSubKeyNames()) {
                    if ($n -eq 'NonPackaged') {
                        $nk = $k.OpenSubKey($n); if (-not $nk) { continue }
                        try { foreach ($m in $nk.GetSubKeyNames()) { $sk = $nk.OpenSubKey($m); if ($sk) { try { $apps += @{ Name = (Get-PrivAppName $m); Path = ($m -replace '#', '\'); Desk = $true; S = $sk.GetValue('LastUsedTimeStart'); E = $sk.GetValue('LastUsedTimeStop'); V = "$($sk.GetValue('Value'))"; Key = "$base\NonPackaged\$m" } } finally { $sk.Close() } } } } finally { $nk.Close() }
                    } else {
                        $sk = $k.OpenSubKey($n); if ($sk) { try { $apps += @{ Name = (Get-PrivAppName $n); Path = $n; Desk = $false; S = $sk.GetValue('LastUsedTimeStart'); E = $sk.GetValue('LastUsedTimeStop'); V = "$($sk.GetValue('Value'))"; Key = "$base\$n" } } finally { $sk.Close() } }
                    }
                }
            } finally { $k.Close() }
        }
        $deskAll = "$(Get-RegValue "$base\NonPackaged" 'Value')" -ne 'Deny'
        foreach ($a in @($apps | Sort-Object { [long]$(if ($_.S) { $_.S } else { 0 }) } -Descending)) {
            $inUse = $a.S -and (-not $a.E -or [long]$a.E -lt [long]$a.S -or [long]$a.E -eq 0)
            $ok = $(if ($a.Desk) { $deskAll } else { $a.V -ne 'Deny' })
            $sub = @($(if ($inUse) { 'en cours d''utilisation' } else { 'dernière utilisation : ' + (Format-PrivWhen $a.S) }), $(if ($ok) { 'autorisée' } else { 'bloquée' }), $(if ($a.Desk) { 'application de bureau' } else { 'application du Store' }))
            $btns = @()
            if (-not $a.Desk) { $btns += New-ToolButton $(if ($ok) { 'Bloquer' } else { 'Autoriser' }) @{ K = $a.Key; V = $(if ($ok) { 'Deny' } else { 'Allow' }); N = "$($PrivCaps[$cap]) : $($a.Name)" } { param($s, $e) Set-PrivValue $s.Tag } }
            $r = New-ToolRow $a.Name ($sub -join '  ·  ') $btns $(if ($a.Desk) { "$($a.Path)`nApplications de bureau : Windows ne permet de les bloquer qu'ensemble (bouton ci-dessous)." } else { $a.Path })
            if ($inUse) { $r.Sub.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'WarnFgBrush') }
            if (-not $ok) { $r.Main.Opacity = 0.6 }
            [void]$b.Children.Add($r.Row)
        }
        if (@($apps | Where-Object { $_.Desk }).Count) {
            $tg = New-ToolButton $(if ($deskAll) { 'Bloquer les applications de bureau' } else { 'Autoriser les applications de bureau' }) @{ K = "$base\NonPackaged"; V = $(if ($deskAll) { 'Deny' } else { 'Allow' }); N = "$($PrivCaps[$cap]) : applications de bureau" } { param($s, $e) Set-PrivValue $s.Tag }
            [void]$b.Children.Add((New-ToolBar @($tg)))
        }
    }
    $sp = [Windows.Controls.Border]::new(); $sp.Height = 10; [void]$b.Children.Add($sp)
}
function Set-PrivValue($T) {
    # HKCU redirigé vers la ruche du compte de la session (Open-RegKey) : refus seulement si cette ruche n'est pas joignable
    if (-not $HkuSidOk -and -not (Test-SameUser 'Confidentialité' 'Paramètres > Confidentialité et sécurité')) { return }
    try { Set-RegValue $T.K 'Value' $T.V 'String'; Write-UiLog ('Confidentialité : {0} {1}.' -f $T.N, $(if ($T.V -eq 'Deny') { 'bloqué' } else { 'autorisé' })) 'OK'; Add-SessionEvent 'Réglages' 'Confidentialité' "$($T.N) : $($T.V)" 'ok' }
    catch { Write-UiLog "Confidentialité : $($_.Exception.Message)" 'ERROR'; Show-Info "Modification impossible : $($_.Exception.Message)" 'Error' }
    Update-PermCard
}

# ---- extensions : Chromium = <profil>\Extensions\<id>\<version>\manifest.json (nom traduit par _locales), Firefox =
# extensions.json du profil. Suppression : Firefox, fichier de l'extension retiré navigateur fermé (Firefox la désinstalle
# au démarrage) ; Chromium, page de l'extension ouverte dans le navigateur (seul moyen fiable : un dossier supprimé est
# réinstallé par la synchronisation ou signalé « endommagé »)
$ExtBrowsers = [ordered]@{
    Chrome  = @{ N = 'Chrome'; D = 'AppData\Local\Google\Chrome\User Data'; Exe = 'chrome'; Url = 'chrome://extensions/?id=' }
    Edge    = @{ N = 'Edge'; D = 'AppData\Local\Microsoft\Edge\User Data'; Exe = 'msedge'; Url = 'edge://extensions/?id=' }
    Brave   = @{ N = 'Brave'; D = 'AppData\Local\BraveSoftware\Brave-Browser\User Data'; Exe = 'brave'; Url = 'brave://extensions/?id=' }
    Vivaldi = @{ N = 'Vivaldi'; D = 'AppData\Local\Vivaldi\User Data'; Exe = 'vivaldi'; Url = 'vivaldi://extensions/?id=' }
    Opera   = @{ N = 'Opera'; D = 'AppData\Roaming\Opera Software\Opera Stable'; Exe = 'opera'; Url = 'opera://extensions/?id='; Flat = $true }
}
function Get-ExtMsg([string]$Dir, [string]$Txt) {
    if ($Txt -notmatch '^__MSG_(.+)__$') { return $Txt }
    $key = $Matches[1]
    foreach ($l in 'fr', 'fr_FR', 'en', 'en_US', 'en_GB') {
        $f = Join-Path $Dir "_locales\$l\messages.json"
        if (Test-Path -LiteralPath $f) { try { $j = [IO.File]::ReadAllText($f) | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { if ($p.Name -ieq $key) { return "$($p.Value.message)" } } } catch { $null = $_ } }
    }
    $Txt
}
function Get-BrowserExt {
    $l = @()
    foreach ($bk in $ExtBrowsers.Keys) {
        $bi = $ExtBrowsers[$bk]; $ud = Join-Path $UserProfilePath $bi.D
        if (-not (Test-Path -LiteralPath $ud)) { continue }
        $profs = $(if ($bi.Flat) { @(Get-Item -LiteralPath $ud) } else { @(Get-ChildItem -LiteralPath $ud -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) })
        foreach ($p in $profs) {
            $ed = Join-Path $p.FullName 'Extensions'; if (-not (Test-Path -LiteralPath $ed)) { continue }
            foreach ($x in @(Get-ChildItem -LiteralPath $ed -Directory -ErrorAction SilentlyContinue)) {
                $v = @(Get-ChildItem -LiteralPath $x.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)[0]; if (-not $v) { continue }
                $mf = Join-Path $v.FullName 'manifest.json'; if (-not (Test-Path -LiteralPath $mf)) { continue }
                try { $m = [IO.File]::ReadAllText($mf) | ConvertFrom-Json } catch { continue }
                # composants internes du navigateur (sans page d'options ni icône d'action, nom technique) écartés
                $n = Get-ExtMsg $v.FullName "$($m.name)"; if (-not $n -or $n -match '^__MSG_') { $n = $x.Name }
                $l += @{ B = $bk; BN = $bi.N; Prof = $(if ($bi.Flat) { '' } else { $p.Name }); Id = $x.Name; Name = $n; Ver = "$($m.version)"; Date = $v.LastWriteTime; Dir = $x.FullName }
            }
        }
    }
    $fp = Join-Path $UserProfilePath 'AppData\Roaming\Mozilla\Firefox\Profiles'
    foreach ($p in @(Get-ChildItem -LiteralPath $fp -Directory -ErrorAction SilentlyContinue)) {
        $ej = Join-Path $p.FullName 'extensions.json'; if (-not (Test-Path -LiteralPath $ej)) { continue }
        try { $j = [IO.File]::ReadAllText($ej) | ConvertFrom-Json } catch { continue }
        foreach ($a in @($j.addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' })) {
            $l += @{ B = 'Firefox'; BN = 'Firefox'; Prof = ($p.Name -replace '^[^.]+\.', ''); Id = "$($a.id)"; Name = "$($a.defaultLocale.name)"; Ver = "$($a.version)"; Date = $(if ($a.installDate) { [DateTimeOffset]::FromUnixTimeMilliseconds([long]$a.installDate).LocalDateTime } else { $null }); Dir = "$($a.path)"; On = [bool]$a.active }
        }
    }
    $l
}
# lecture en tâche de fond (avant : sur le fil d'interface, un ConvertFrom-Json par manifeste, extensions.json de Firefox
# souvent > 500 Ko : interface figée au 1er affichage de l'onglet Sécurité) ; « Lecture des extensions... » en attendant
$ExtReadScript = @'
$ExtBrowsers = $Sync.ExtReq.Browsers; $UserProfilePath = $Sync.ExtReq.Profile
try { $Sync.Ext = @{ L = @(Get-BrowserExt) } } catch { $Sync.Ext = @{ L = @(); Error = $_.Exception.Message } }
'@
function Update-ExtCard {
    $b = $PrivUI.Ext; if (-not $b -or $BgJobs.ContainsKey('Ext')) { return }; $b.Children.Clear()
    $t = New-Text 'Lecture des extensions...' 'Muted'; $t.Margin = New-Thickness 38 0 10 10; [void]$b.Children.Add($t)
    $Sync.Ext = $null; $Sync.ExtReq = @{ Browsers = $ExtBrowsers; Profile = $UserProfilePath }
    # fonctions de lecture reprises telles quelles dans la tâche (sans copie dans le code source)
    $fn = (@('Get-ExtMsg', 'Get-BrowserExt') | ForEach-Object { "function $_ {`n$((Get-Item "function:$_").Definition)`n}`n" }) -join ''
    Start-BgJob 'Ext' ($fn + $ExtReadScript)
}
$BgJobDone['Ext'] = { Show-ExtCard }
function Show-ExtCard {
    $b = $PrivUI.Ext; if (-not $b) { return }; $b.Children.Clear()
    $r = $Sync.Ext; $l = @()
    if (-not $r) { Write-Ignored 'Extensions des navigateurs' 'tâche interrompue' } elseif ($r.Error) { Write-Ignored 'Extensions des navigateurs' $r.Error } else { $l = @($r.L | Where-Object { $_ }) }
    if (-not $l.Count) { $t = New-Text 'Aucune extension trouvée.' 'Muted'; $t.Margin = New-Thickness 38 0 10 10; [void]$b.Children.Add($t); return }
    foreach ($g in @($l | Group-Object { $_.BN } | Sort-Object Name)) {
        $h = New-Text ('{0}  ·  {1}' -f $g.Name, $g.Count); $h.FontWeight = [Windows.FontWeights]::SemiBold; $h.Margin = New-Thickness 38 10 10 2; [void]$b.Children.Add($h)
        foreach ($x in @($g.Group | Sort-Object { $_.Name })) {
            $sub = @("version $($x.Ver)"); if ($x.Prof) { $sub += "profil $($x.Prof)" }; if ($x.Date) { $sub += 'installée le {0:dd/MM/yyyy}' -f $x.Date }; if ($x.B -eq 'Firefox' -and -not $x.On) { $sub += 'désactivée' }
            $btn = New-ToolButton $(if ($x.B -eq 'Firefox') { 'Supprimer' } else { 'Copier l''adresse' }) $x { param($s, $e) Remove-BrowserExt $s.Tag $s }
            $btn.ToolTip = $(if ($x.B -eq 'Firefox') { 'Supprime l''extension (Firefox fermé ; désinstallée au prochain démarrage de Firefox).' } else { "Copie l'adresse de la page de l'extension, à coller dans la barre d'adresse de $($x.BN) : bouton Supprimer de la page (le navigateur la retire aussi des autres appareils synchronisés)." })
            $r = New-ToolRow $x.Name ($sub -join '  ·  ') @($btn) "Identifiant : $($x.Id)`n$($x.Dir)"
            [void]$b.Children.Add($r.Row)
        }
    }
    $sp = [Windows.Controls.Border]::new(); $sp.Height = 10; [void]$b.Children.Add($sp)
}
# Chromium : adresse de la page de l'extension copiée, à coller dans le navigateur de l'utilisateur. Avant : navigateur lancé
# par l'application, donc en administrateur (et, élevée avec un autre compte, sur le profil de ce compte-là, où l'extension
# n'est pas) ; une adresse chrome:// ou edge:// ne peut pas passer par l'Explorateur comme une page https.
function Remove-BrowserExt($X, $Btn) {
    if ($X.B -ne 'Firefox') {
        $bi = $ExtBrowsers[$X.B]; $url = $bi.Url + $X.Id
        if (Invoke-CopyButton $Btn $url 'Copiée') {
            Show-Info ("Adresse copiée : $url`n`nLa coller dans la barre d'adresse de $($X.BN)" + $(if ($X.Prof) { " (profil $($X.Prof))" } else { '' }) + ", puis cliquer sur Supprimer dans la page de l'extension.")
        }
        return
    }
    if (@(Get-Process -Name firefox -ErrorAction SilentlyContinue).Count) { Show-Info 'Fermer Firefox puis recommencer : l''extension ne peut être retirée que navigateur fermé.' 'Warn'; return }
    if (-not (Confirm-Action "Supprimer l'extension « $($X.Name) » de Firefox ?`n`nRetirée au prochain démarrage de Firefox.")) { return }
    try {
        # fichier de l'extension dans le dossier du profil Firefox seulement (chemin lu dans extensions.json)
        if ("$($X.Dir)" -notlike (Join-Path $UserProfilePath 'AppData\Roaming\Mozilla\Firefox\Profiles\*')) { throw "emplacement inattendu : $($X.Dir)" }
        if ($X.Dir -and (Test-Path -LiteralPath $X.Dir)) { [_OlivM.SafeFs]::RemoveTree($X.Dir) }
        Write-UiLog "Extensions : « $($X.Name) » supprimée de Firefox." 'OK'; Add-SessionEvent 'Réglages' 'Extensions' "$($X.Name) (Firefox) supprimée" 'ok'
    } catch { Write-UiLog "Extensions : $($_.Exception.Message)" 'ERROR'; Show-Info "Suppression impossible : $($_.Exception.Message)" 'Error' }
    Update-ExtCard
}
