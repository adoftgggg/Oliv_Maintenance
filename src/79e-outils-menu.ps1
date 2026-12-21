# ================= Menu clic droit de l'Explorateur : entrées ajoutées par les logiciels (éditeur autre que Microsoft)
# Extensions COM (shellex\ContextMenuHandlers) masquées par la liste Shell Extensions\Blocked (tout l'Explorateur) ;
# commandes simples (shell\<verbe>) masquées par la valeur LegacyDisable ; entrées des applications empaquetées (MSIX)
# lues dans leur manifeste et masquées par la même liste Blocked.
$CtxScript = @'
$r = @{ Items = @() }
$locs = [ordered]@{ '*' = 'fichiers'; 'AllFilesystemObjects' = 'fichiers et dossiers'; 'Directory' = 'dossiers'; 'Folder' = 'dossiers'; 'Directory\Background' = 'fond de dossier'; 'DesktopBackground' = 'Bureau'; 'Drive' = 'lecteurs' }
$roots = @('HKLM:\SOFTWARE\Classes'); if ($Sync.CtxSid) { $roots += "Registry::HKEY_USERS\$($Sync.CtxSid)\Software\Classes" }
$blocked = @{}; try { $bk = Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked' -ErrorAction Stop; foreach ($n in $bk.GetValueNames()) { $blocked[$n.ToUpper()] = 1 } } catch { $null = $_ }
# libellés lisibles des entrées connues (identifiant du manifeste ou du verbe)
$VerbFr = @{ OpenTerminalHere = 'Ouvrir dans le Terminal'; OpenInNotepad = 'Modifier dans le Bloc-notes'; AShellEdit = 'Modifier avec Photos'
    EditInPaint = 'Modifier avec Paint'; EditInIdle = 'Modifier avec IDLE (Python)'; TreeSizeFree = 'Analyse avec TreeSize Free'
    '.SpotlightLearnMore' = 'En savoir plus sur cette image (Windows à la une)'; '.SpotlightNextImage' = 'Image suivante (Windows à la une)'
    EditStickers = 'Ajouter ou modifier des autocollants' }
$co = @{}
function Get-Co([string]$F) {
    if (-not $F) { return '' }; $F = [Environment]::ExpandEnvironmentVariables($F.Trim('"'))
    if (-not $co.ContainsKey($F)) { $c = ''; try { if (Test-Path -LiteralPath $F) { $c = "$([Diagnostics.FileVersionInfo]::GetVersionInfo($F).CompanyName)".Trim() } } catch { $null = $_ }; $co[$F] = $c }
    $co[$F]
}
function Get-Ind([string]$S) { if ($S -like '@*') { try { $v = [_OlivM.Shell]::Indirect($S); if ($v) { return $v } } catch { $null = $_ } }; $S }
$h = @{}; $v = @{}
foreach ($root in $roots) {
    foreach ($loc in $locs.Keys) {
        # extensions COM
        $hk = "$root\$loc\shellex\ContextMenuHandlers"
        if (Test-Path -LiteralPath $hk) {
            foreach ($k in @(Get-ChildItem -LiteralPath $hk -ErrorAction SilentlyContinue)) {
                $id = "$($k.GetValue(''))"; if ($id -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') { $id = $k.PSChildName }
                if ($id -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') { continue }
                $id = $id.ToUpper()
                if (-not $h.ContainsKey($id)) {
                    $nm = ''; $dll = ''
                    foreach ($cr in $roots) { if (-not $nm) { $nm = "$((Get-ItemProperty -LiteralPath "$cr\CLSID\$id" -ErrorAction SilentlyContinue).'(default)')" }; if (-not $dll) { $dll = "$((Get-ItemProperty -LiteralPath "$cr\CLSID\$id\InprocServer32" -ErrorAction SilentlyContinue).'(default)')" } }
                    $c = Get-Co $dll
                    $h[$id] = [pscustomobject]@{ Kind = 'ext'; Id = $id; Name = $(if ($nm) { $nm } else { $k.PSChildName }); Handler = $k.PSChildName; File = $dll; Co = $c; Ms = $c -match '^Microsoft'; Off = $blocked.ContainsKey($id); Where = [Collections.Generic.List[string]]::new(); Keys = @() }
                }
                if (-not $h[$id].Where.Contains($locs[$loc])) { $h[$id].Where.Add($locs[$loc]) }
            }
        }
        # commandes simples
        $sk = "$root\$loc\shell"
        if (Test-Path -LiteralPath $sk) {
            foreach ($k in @(Get-ChildItem -LiteralPath $sk -ErrorAction SilentlyContinue)) {
                $cmd = "$((Get-ItemProperty -LiteralPath "$($k.PSPath)\command" -ErrorAction SilentlyContinue).'(default)')"
                # commande sans ligne de commande (ExplorerCommandHandler, DelegateExecute : « Paramètres d'affichage »,
                # « Personnaliser », TreeSize...) : fichier du composant COM, pour l'éditeur (avant : entrée ignorée)
                $exe = ''
                if (-not $cmd) {
                    $kp = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                    $cid = "$($kp.ExplorerCommandHandler)"; if (-not $cid) { $cid = "$((Get-ItemProperty -LiteralPath "$($k.PSPath)\command" -ErrorAction SilentlyContinue).DelegateExecute)" }
                    if ($cid -notmatch '^\{[0-9A-Fa-f\-]{36}\}$') { continue }
                    foreach ($cr in $roots) { foreach ($sv in 'InprocServer32', 'LocalServer32') { if (-not $exe) { $exe = "$((Get-ItemProperty -LiteralPath "$cr\CLSID\$cid\$sv" -ErrorAction SilentlyContinue).'(default)')".Trim('"') } } }
                    if (-not $exe) { $exe = "$env:windir\explorer.exe" }
                } else { $exe = $(if ($cmd -match '^\s*"([^"]+)"') { $Matches[1] } elseif ($cmd -match '^\s*(\S+)') { $Matches[1] } else { '' }) }
                # « Ouvrir une fenêtre de commandes / PowerShell ici » (cmd, Powershell) : gardées, masquables ; autres commandes
                # de Microsoft écartées. Exe sans chemin (powershell.exe) : cherché dans System32 (avant : « éditeur inconnu »)
                $win = $k.PSChildName -in 'cmd', 'Powershell' -and $exe -match '(?i)(^|\\)(cmd|powershell)\.exe$'
                if ($exe -and -not [IO.Path]::IsPathRooted([Environment]::ExpandEnvironmentVariables($exe))) { $exe = Join-Path $env:windir "System32\$exe" }
                $c = Get-Co $exe
                # fond de dossier et Bureau : entrées de Microsoft aussi proposées (Ouvrir avec Visual Studio, Paramètres
                # d'affichage, Personnaliser...), sauf les commandes de base de l'Explorateur
                $bg = $loc -in 'Directory\Background', 'DesktopBackground' -and $k.PSChildName -notmatch '^(?i)(open|opennewwindow|opennewtab|explore|find|runas|properties|pintohome|pintostartscreen|print|edit|new|paste|refresh|undo|redo)$'
                if (-not $win -and -not $bg -and ($c -match '^Microsoft' -or $exe -match '(?i)\\(cmd|powershell|explorer|rundll32|regsvr32|msiexec)\.exe$')) { continue }
                $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                $lb = "$($p.MUIVerb)"; if (-not $lb) { $lb = "$($p.'(default)')" }; if (-not $lb) { $lb = $k.PSChildName }
                $key = "$($k.PSChildName)|$exe"
                $lb = $(if ($VerbFr.ContainsKey($k.PSChildName)) { $VerbFr[$k.PSChildName] } else { (Get-Ind $lb) -replace '&', '' })
                if (-not $v.ContainsKey($key)) { $v[$key] = [pscustomobject]@{ Kind = 'verb'; Id = $key; Name = $lb; Handler = $k.PSChildName; File = $exe; Co = $c; Ms = $false; Off = $false; Where = [Collections.Generic.List[string]]::new(); Keys = @(); UserKeys = @() } }
                $v[$key].Keys += $k.PSPath
                if ($null -ne $p.LegacyDisable) { $v[$key].Off = $true }
                # masquage pour le compte (clé du système protégée par TrustedInstaller) : LegacyDisable dans ses Classes
                if ($Sync.CtxSid -and $root -like 'HKLM:*') {
                    $uk = "Registry::HKEY_USERS\$($Sync.CtxSid)\Software\Classes\$loc\shell\$($k.PSChildName)"
                    if ($null -ne (Get-ItemProperty -LiteralPath $uk -Name LegacyDisable -ErrorAction SilentlyContinue).LegacyDisable) { $v[$key].Off = $true; $v[$key].UserKeys += $uk }
                    elseif (-not ($v[$key].UserKeys -contains $uk)) { $v[$key].UserKeys += $uk }
                }
                if (-not $v[$key].Where.Contains($locs[$loc])) { $v[$key].Where.Add($locs[$loc]) }
            }
        }
    }
}
# applications empaquetées (MSIX : Terminal, TreeSize du Store...) : entrées déclarées dans leur manifeste
# (windows.fileExplorerContextMenus, Verb Clsid), masquées comme les extensions COM (liste Shell Extensions\Blocked)
$pkgWhere = @{ '*' = 'fichiers'; 'Directory' = 'dossiers'; 'Directory\Background' = 'fond de dossier'; 'Drive' = 'lecteurs' }
try {
    $pk = @($(if ($Sync.CtxSid) { Get-AppxPackage -User $Sync.CtxSid -ErrorAction Stop } else { Get-AppxPackage -ErrorAction Stop }))
    foreach ($a in $pk) {
        $mf = Join-Path "$($a.InstallLocation)" 'AppxManifest.xml'
        if (-not $a.InstallLocation -or -not (Test-Path -LiteralPath $mf)) { continue }
        $raw = [IO.File]::ReadAllText($mf); if ($raw -notmatch 'fileExplorerContextMenus') { continue }
        $x = [xml]$raw
        $dn = "$($x.SelectSingleNode("//*[local-name()='Properties']/*[local-name()='DisplayName']").InnerText)"
        if (-not $dn -or $dn -like 'ms-resource:*') { $dn = ("$($a.Name)" -replace '^[^.]+\.', '') -replace '(?<=[a-z])(?=[A-Z])', ' ' -replace '^Windows ', '' }
        $pub = "$($x.SelectSingleNode("//*[local-name()='Properties']/*[local-name()='PublisherDisplayName']").InnerText)"
        if (-not $pub -or $pub -like 'ms-resource:*') { $pub = "$($a.Publisher)" -replace '^CN=([^,]+).*$', '$1' }
        if ($pub -match '^[0-9A-Fa-f\-]{30,}$') { $pub = '' }
        foreach ($it in @($x.SelectNodes("//*[local-name()='ItemType']"))) {
            foreach ($vb in @($it.SelectNodes("*[local-name()='Verb']"))) {
                $id = "{$("$($vb.GetAttribute('Clsid'))".Trim('{}').ToUpper())}"; if ($id -notmatch '^\{[0-9A-F\-]{36}\}$') { continue }
                $wh = $pkgWhere["$($it.GetAttribute('Type'))"]; if (-not $wh) { $wh = "$($it.GetAttribute('Type'))" }
                if (-not $h.ContainsKey($id)) {
                    $h[$id] = [pscustomobject]@{ Kind = 'ext'; Id = $id; Name = $(if ($VerbFr.ContainsKey("$($vb.GetAttribute('Id'))")) { $VerbFr["$($vb.GetAttribute('Id'))"] } else { '{0} : {1}' -f $dn, (("$($vb.GetAttribute('Id'))" -creplace '(?<=[a-z])(?=[A-Z])', ' ').ToLower()) }); Handler = "$($a.Name)"; File = "$($a.InstallLocation)"; Co = $pub; Ms = $false; Off = $blocked.ContainsKey($id); Where = [Collections.Generic.List[string]]::new() }
                }
                if (-not $h[$id].Where.Contains($wh)) { $h[$id].Where.Add($wh) }
            }
        }
    }
} catch { $null = $_ }
$r.Items = @(@($h.Values | Where-Object { -not $_.Ms }) + @($v.Values)) | Sort-Object Name
$Sync.Ctx = $r
'@
function Start-CtxRead {
    if ($BgJobs.ContainsKey('Ctx')) { return }
    $ToolsUI.CtxBody.Children.Clear(); $t = New-Text 'Lecture des entrées du menu...' 'Muted'; $t.Margin = New-Thickness 38 0 10 12; [void]$ToolsUI.CtxBody.Children.Add($t)
    $Sync.CtxSid = $(if ($HkuSidOk) { $UserSid } else { $null }); $Sync.Ctx = $null
    Start-BgJob 'Ctx' $CtxScript
}
$BgJobDone['Ctx'] = { Update-CtxCard $Sync.Ctx }
function Update-CtxCard($R) {
    $b = $ToolsUI.CtxBody; $b.Children.Clear()
    $items = @($(if ($R) { $R.Items }))
    if (-not $items.Count) { $t = New-Text 'Aucune entrée ajoutée par un logiciel.' 'Muted'; $t.Margin = New-Thickness 38 0 10 12; [void]$b.Children.Add($t) }
    # rangement par endroit du clic droit (1er endroit de l'entrée), entrées visibles d'abord puis masquées ; types de fichiers
    # (.jpg, .png...) résumés en « N types de fichiers »
    $grp = [ordered]@{ 'Bureau' = 'Clic droit sur le Bureau'; 'fond de dossier' = 'Clic droit dans un dossier (fond)'; 'dossiers' = 'Clic droit sur un dossier ou un lecteur'; 'fichiers' = 'Clic droit sur un fichier' }
    $groupOf = { param($It) $w = @($It.Where); foreach ($g in $grp.Keys) { if ($w -contains $g) { return $g } }; if (@($w | Where-Object { $_ -like 'lecteur*' }).Count) { return 'dossiers' }; 'fichiers' }
    $sorted = @($items | Sort-Object @{ E = { @($grp.Keys).IndexOf((& $groupOf $_)) } }, @{ E = { [bool]$_.Off } }, Name)
    # comme Applications au démarrage : 5 premières entrées affichées, les autres (et leurs titres d'endroit) repliées sous
    # un seul « Afficher tout (N) » ; interrupteur affichée / masquée au lieu d'un bouton
    $cur = $null; $n = 0; $more = [Windows.Controls.StackPanel]::new()
    foreach ($it in $sorted) {
        $n++; $dst = $(if ($n -le 5) { $b } else { $more })
        $gk = & $groupOf $it
        if ($gk -ne $cur) {
            $cur = $gk; $hd = New-Text $grp[$gk]; $hd.FontWeight = [Windows.FontWeights]::SemiBold; $hd.Margin = New-Thickness 38 12 10 4; $hd.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'HeadBrush')
            [void]$dst.Children.Add($hd)
        }
        $ext = @($it.Where | Where-Object { "$_" -like '.*' }); $oth = @($it.Where | Where-Object { "$_" -notlike '.*' })
        if ($ext.Count) { $oth += $(if ($ext.Count -le 3) { $ext -join ', ' } else { '{0} types de fichiers' -f $ext.Count }) }
        $it | Add-Member -NotePropertyName WhereTxt -NotePropertyValue ($oth -join ', ') -Force
        $it | Add-Member -NotePropertyName ExtTxt -NotePropertyValue ($ext -join ' ') -Force
        $tg = New-Toggle ([bool](-not $it.Off)); $tg.VerticalAlignment = 'Center'; $tg.Tag = $it; $tg.Margin = New-Thickness 4 0 6 0
        $tg.ToolTip = $(if ($it.Off) { 'Masquée : cliquer pour l''afficher dans le menu clic droit' } else { 'Affichée : cliquer pour la masquer du menu clic droit' })
        $tg.Add_Click({ param($s, $e) Switch-CtxEntry $s.Tag })
        $sub = '{0}  ·  {1}' -f $(if ($it.Co) { $it.Co } else { 'éditeur inconnu' }), $it.WhereTxt
        $row = New-ToolRow $it.Name $sub @($tg) ('{0}{1}{2}' -f $(if ($it.File) { 'Fichier : ' + $it.File } else { '' }), $(if ($it.Kind -eq 'ext') { "`nExtension $($it.Handler) $($it.Id)" } else { "`nCommande « $($it.Handler) »" }), $(if ($it.ExtTxt) { "`nTypes : $($it.ExtTxt)" } else { '' }))
        if ($it.Off) { $row.Main.Opacity = 0.55; $row.Sub.Text = 'masquée  ·  ' + $sub }
        # 2.0 b22 : entrées en retrait sous le titre de leur endroit (avant : titre à 38 px, entrées à 40 px, liste à plat)
        $row.Row.Margin = New-Thickness 52 1 10 1
        [void]$dst.Children.Add($row.Row)
    }
    Add-FoldMore $b $more $sorted.Count 'CtxAll'
    $btns = @((New-ToolButton 'Redémarrer l''Explorateur' $null { Restart-Explorer }), (New-ToolButton 'Actualiser' $null { Start-CtxRead }))
    [void]$b.Children.Add((New-ToolBar $btns))
}
function Switch-CtxEntry($It) {
    try {
        if ($It.Kind -eq 'ext') {
            $k = Open-RegKey 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked' $true $true
            try { if ($It.Off) { $k.DeleteValue($It.Id, $false) } else { $k.SetValue($It.Id, $It.Name, [Microsoft.Win32.RegistryValueKind]::String) } } finally { $k.Close() }
        } else {
            # clés du système modifiables : LegacyDisable posé dessus ; refusées (clés de Windows protégées par TrustedInstaller,
            # « Ouvrir la fenêtre PowerShell ici »...) : masquage pour le compte, dans ses Classes (prioritaires sur celles du
            # système). Avant : « Accès au registre demandé non autorisé », entrée impossible à masquer
            $denied = $false
            foreach ($p in $It.Keys) {
                try { if ($It.Off) { Remove-ItemProperty -LiteralPath $p -Name 'LegacyDisable' -ErrorAction Stop } else { Set-ItemProperty -LiteralPath $p -Name 'LegacyDisable' -Value '' -Type String -ErrorAction Stop } }
                catch { if ($_.Exception -is [UnauthorizedAccessException] -or $_.Exception -is [Security.SecurityException] -or "$($_.Exception.Message)" -match 'autoris|denied|refus') { $denied = $true } elseif (-not $It.Off) { throw } }
            }
            foreach ($u in @($It.UserKeys)) {
                if ($It.Off) {
                    Remove-ItemProperty -LiteralPath $u -Name 'LegacyDisable' -ErrorAction SilentlyContinue
                    # clé créée seulement pour le masquage (vide) : retirée
                    try { $ki = Get-Item -LiteralPath $u -ErrorAction Stop; if (-not $ki.ValueCount -and -not $ki.SubKeyCount) { Remove-Item -LiteralPath $u -ErrorAction SilentlyContinue } } catch { $null = $_ }
                } elseif ($denied) {
                    if (-not (Test-Path -LiteralPath $u)) { [void](New-Item -Path $u -Force -ErrorAction Stop) }
                    Set-ItemProperty -LiteralPath $u -Name 'LegacyDisable' -Value '' -Type String -ErrorAction Stop
                }
            }
            if ($denied -and -not $It.Off -and -not @($It.UserKeys).Count) { throw 'clé du système protégée et compte ciblé inconnu : masquage impossible' }
            # réaffichage refusé sur une clé du système protégée qui garde son LegacyDisable (posé par un installeur ou un
            # outil avec les droits TrustedInstaller) : échec annoncé, état inchangé (avant : « réaffichée » en OK, entrée
            # toujours masquée)
            if ($denied -and $It.Off -and @($It.Keys | Where-Object { "$_" -match '(?i)HKEY_LOCAL_MACHINE|^HKLM:' -and $null -ne (Get-ItemProperty -LiteralPath $_ -Name 'LegacyDisable' -ErrorAction SilentlyContinue).LegacyDisable }).Count) {
                throw 'entrée masquée par une clé du système protégée par Windows : réaffichage impossible ici'
            }
            if ($denied -and -not $It.Off) { Write-UiLog ('Menu clic droit : « {0} » protégée par Windows, masquée pour le compte {1}.' -f $It.Name, $UserName) 'APP' }
        }
        $It.Off = -not $It.Off
        Write-UiLog ('Menu clic droit : « {0} » {1} (effectif après redémarrage de l''Explorateur).' -f $It.Name, $(if ($It.Off) { 'masquée' } else { 'réaffichée' })) 'OK'
    } catch {
        # clé en cause dans le message (avant : « Accès au registre demandé non autorisé » sans rien d'autre)
        $m = $_.Exception.Message
        $key = $(if ($It.Kind -eq 'ext') { 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Shell Extensions\Blocked' } else { "$(@($It.Keys)[0])" -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' -replace '^HKEY_LOCAL_MACHINE', 'HKLM' -replace '^HKEY_USERS', 'HKU' })
        if ($key -and $m -notmatch 'réaffichage impossible|masquage impossible') { $m += " ($key)" }
        Write-UiLog "Menu clic droit : « $($It.Name) » : $m" 'ERROR'; Show-Info "Modification impossible.`n`n$m" 'Error'
    }
    Update-CtxCard $Sync.Ctx
}
# relance automatique de l'Explorateur par Windows (AutoRestartShell, absente = active). Désactivée : l'utilisateur
# resterait sans barre des tâches ni Bureau, et l'application ne doit pas lancer l'Explorateur elle-même (élevé) : tout
# redémarrage de l'Explorateur refusé (revue 1.20.16, X-16)
function Test-ShellAutoRestart { $v = Get-RegValue 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' 'AutoRestartShell'; -not ($null -ne $v -and "$v" -match '^\d+$' -and [int]$v -eq 0) }
function Restart-Explorer {
    if (-not (Test-ShellAutoRestart)) { Show-Info 'Relance automatique de l''Explorateur désactivée sur ce poste (AutoRestartShell = 0) : redémarrage refusé, la barre des tâches ne reviendrait pas. Fermer puis rouvrir la session à la place.' 'Warn'; return }
    if (-not (Confirm-Action "Redémarrer l'Explorateur Windows ?`n`nLa barre des tâches et les fenêtres de l'Explorateur se ferment quelques secondes ; les autres programmes restent ouverts.")) { return }
    # arrêt refusé : erreur affichée, rien d'annoncé (avant : « Explorateur Windows redémarré » journalisé même en échec)
    try { Get-Process -Name explorer -ErrorAction Stop | Where-Object { $_.SessionId -eq $UserSession } | Stop-Process -Force -ErrorAction Stop }
    catch { Write-UiLog "Redémarrage de l'Explorateur impossible : $($_.Exception.Message)" 'ERROR'; Show-Info "Redémarrage de l'Explorateur impossible.`n`n$($_.Exception.Message)" 'Error'; return }
    # relancé automatiquement par Windows (AutoRestartShell). Jamais lancé d'ici : un Explorateur démarré par l'application
    # (administrateur) tournerait élevé, et tout programme ouvert depuis le Bureau aussi
    $t = [Windows.Threading.DispatcherTimer]::new(); $t.Interval = [TimeSpan]::FromSeconds(6)
    # résultat annoncé une fois la relance constatée par Windows (6 s), plus au moment de l'arrêt
    $t.Add_Tick({ param($s, $e) $s.Stop(); if (-not @(Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $UserSession }).Count) { Write-UiLog 'Explorateur non relancé automatiquement : Gestionnaire des tâches > Exécuter une nouvelle tâche > explorer.exe (sans cocher « droits administrateur »).' 'WARN' } else { Write-UiLog 'Explorateur Windows redémarré.' 'APP' } })
    $t.Start()
}

