# ---------- Points de restauration : revenir à un point existant (Système, barre « Point de restauration »)
# Liste des points (Get-ComputerRestorePoint, du plus récent au plus ancien, 15 au plus) dans un menu sous le bouton,
# confirmation, puis SystemRestore.Restore (WMI root\default) et redémarrage : Windows restaure au démarrage.
$Ui.RestoreBack.Add_Click({ Start-RestorePointRead $Ui.RestoreBack })
# liste lue en arrière-plan (Get-ComputerRestorePoint : service de restauration et VSS, une à plusieurs secondes) ; bouton
# grisé « Lecture... » pendant la lecture (un 2e clic n'empile plus de lecture), menu ouvert à l'arrivée. Avant : lecture
# sur le fil d'interface, fenêtre figée sans retour visuel.
$RestPtScript = @'
$r = @{ Items = @(); Error = $null }
try {
    $r.Items = @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber -Descending | Select-Object -First 15 | ForEach-Object {
            @{ Seq = [uint32]$_.SequenceNumber; Date = [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime); Desc = "$($_.Description)" } })
} catch { $r.Error = $_.Exception.Message }
$Sync.RestPts = $r
'@
function Start-RestorePointRead($Btn) {
    if ($BgJobs.ContainsKey('RestPts')) { return }
    $Sync.RestPts = $null
    $Btn.IsEnabled = $false; $Btn.Tag = $Btn.Content; $Btn.Content = 'Lecture...'
    $BgJobDone['RestPts'] = {
        $b = $Ui.RestoreBack; $b.IsEnabled = $true; if ($b.Tag) { $b.Content = $b.Tag }
        # menu et messages ouverts après le passage du minuteur
        Invoke-OutOfTick { param($a) Show-RestorePointMenu $a.Btn $a.R } @{ Btn = $b; R = $Sync.RestPts }
    }
    Start-BgJob 'RestPts' $RestPtScript
}
function Show-RestorePointMenu($Btn, $R) {
    if (-not $R) { Show-Info 'Points de restauration illisibles : lecture interrompue.' 'Error'; return }
    if ($R.Error) { Show-Info ('Points de restauration illisibles : {0}' -f $R.Error) 'Error'; return }
    $pts = @($R.Items | Where-Object { $_ })
    if (-not $pts.Count) { Show-Info 'Aucun point de restauration sur ce poste : bouton Créer pour en faire un.'; return }
    $cm = [Windows.Controls.ContextMenu]::new()
    foreach ($p in $pts) {
        # libellé dans un TextBlock : en texte brut, WPF prenait le 1er « _ » de la description pour une touche d'accès et le masquait
        $mi = [Windows.Controls.MenuItem]::new(); $ht = [Windows.Controls.TextBlock]::new(); $ht.Text = '{0:dd/MM/yyyy HH:mm}  ·  {1}' -f $p.Date, $p.Desc; $mi.Header = $ht
        $mi.Tag = @{ Seq = [uint32]$p.Seq; Date = $p.Date; Desc = "$($p.Desc)" }
        $mi.Add_Click({ param($s, $e) Restore-ToPoint $s.Tag }); [void]$cm.Items.Add($mi)
    }
    $cm.PlacementTarget = $Btn; $cm.Placement = 'Bottom'; $cm.IsOpen = $true
}
function Restore-ToPoint($P) {
    if ($Sync.Running) { Show-Info 'Une tâche est en cours : restaurer une fois terminée.'; return }
    # retrait d'une langue d'Office (setup.exe, hors des tâches) : le redémarrage le couperait en pleine modification d'Office
    if ($LangUI.OffBusy -or $BgJobs.ContainsKey('OffLang')) { Show-Info 'Retrait d''une langue d''Office en cours : restaurer une fois terminé.'; return }
    # redémarrage dans 10 s : jamais pendant une installation constructeur (BIOS, firmware) ni devant la file d'attente
    if (-not (Test-DirectRunAllowed)) { return }
    $msg = "Restaurer le système au point du {0:dd/MM/yyyy à HH:mm} ?`n`n« {1} »`n`nLes programmes, pilotes, mises à jour et réglages système modifiés depuis sont annulés. Les documents, photos et fichiers personnels ne sont pas touchés.`n`nLe poste redémarre dans 10 secondes pour lancer la restauration : enregistrer le travail en cours avant de confirmer." -f $P.Date, $P.Desc
    if ((Show-Dialog $msg 'Warn' @(@{ T = 'Annuler'; V = $false; D = $true; C = $true }, @{ T = 'Restaurer et redémarrer'; V = $true; S = 'WarnBtn' })) -ne $true) { return }
    try {
        $r = Invoke-CimMethod -Namespace 'root/default' -ClassName SystemRestore -MethodName Restore -Arguments @{ SequenceNumber = $P.Seq } -ErrorAction Stop
        if ([int]$r.ReturnValue -ne 0) { throw ('SystemRestore.Restore a renvoyé {0}' -f $r.ReturnValue) }
        Write-UiLog ('Restauration système vers le point du {0:dd/MM/yyyy HH:mm} ({1}) : redémarrage dans 10 s.' -f $P.Date, $P.Desc) 'WARN'
        # redémarrage déjà programmé (1190, Request-Reboot...) : annulé puis reprogrammé à 10 s ; échec : l'utilisateur est
        # prévenu (la restauration, déjà armée, partirait sinon à un redémarrage ultérieur sans qu'il le sache)
        $sd = "$env:windir\System32\shutdown.exe"; $rsn = 'Oliv_Maintenance : restauration du système au redémarrage'
        & $sd /r /t 10 /c $rsn | Out-Null; $rc = $LASTEXITCODE
        if ($rc -eq 1190) { & $sd /a | Out-Null; Start-Sleep -Milliseconds 300; & $sd /r /t 10 /c $rsn | Out-Null; $rc = $LASTEXITCODE }
        if ($rc -ne 0) {
            Write-UiLog ('Restauration système armée, mais redémarrage refusé par Windows (code {0}) : redémarrer le poste pour la lancer.' -f $rc) 'ERROR'
            Show-Info ("La restauration est prête, mais Windows a refusé de redémarrer le poste (code $rc).`n`nEnregistrer le travail en cours puis redémarrer le poste : la restauration se lance au redémarrage.") 'Warn'
        }
    } catch { Write-UiLog "Restauration système impossible : $($_.Exception.Message)" 'ERROR'; Show-Info "Restauration impossible : $($_.Exception.Message)" 'Error' }
}

# ---------- Langues et claviers du compte (Personnalisation) : retrait des langues et dispositions de clavier en trop
# Get / Set-WinUserLanguageList (compte qui exécute l'application) ; nom des claviers : Keyboard Layouts\<KLID>\Layout Text.
# La 1re langue (langue d'affichage préférée) et le dernier clavier restant ne peuvent pas être retirés.
$LangUI = @{}
# Set-WinUserLanguageList agit sur le compte qui exécute l'application : élevée avec un autre compte administrateur que celui
# de la session, la modification partait sur ce compte-là sans le dire ; refusée dans ce cas
# Même règle pour tout réglage appliqué au compte qui exécute l'application (souris, clavier, éclairage nocturne) : message
# au nom du réglage et de sa page de Paramètres (avant : « Langues et claviers » pour tous)
function Test-SameUser([string]$What, [string]$Where) {
    if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq $UserSid) { return $true }
    Show-Info ("$What : modification impossible pour $UserName.`n`nL'application tourne sous le compte administrateur $env:USERDOMAIN\$env:USERNAME, et Windows n'applique ce réglage qu'au compte qui le fait. À changer depuis la session de $UserName, dans $Where.") 'Warn'
    $false
}
function Test-LangSameUser { Test-SameUser 'Langues et claviers' 'Paramètres > Heure et langue' }
function Get-KeyboardName([string]$Tip) {
    $klid = ($Tip -split ':')[-1]
    if ($klid -match '^\{') { return 'méthode de saisie' }
    Get-KlidName $klid
}
# nom d'un clavier dans la langue de Windows (Layout Display Name, chaîne indirecte), sinon nom anglais (Layout Text)
function Get-KlidName([string]$Klid) {
    $k = "HKLM\SYSTEM\CurrentControlSet\Control\Keyboard Layouts\$Klid"
    $n = $null; $dn = "$(Get-RegValue $k 'Layout Display Name')"
    if ($dn) { try { $n = [_OlivM.Shell]::Indirect($dn) } catch { $n = $null } }
    if (-not $n) { $n = "$(Get-RegValue $k 'Layout Text')" }
    $(if ($n) { $n } else { "clavier $Klid" })
}
# clavier proposé au retrait : plus d'un clavier sur le poste, et jamais le dernier de la langue principale (indice 0)
function Test-KeyboardRemovable([int]$LangIndex, [int]$LangKb, [int]$TotalKb) { $TotalKb -gt 1 -and -not ($LangIndex -eq 0 -and $LangKb -le 1) }
function New-LangCard {
    # « Langues » : dispositions de clavier rattachées à chaque langue ; réglages du clavier lui-même (répétition,
    # touches rémanentes) dans la carte Clavier juste au-dessus (onglet Périphériques depuis la 1.21.50)
    $c = New-Card 'Langues' 'Langues, dispositions de clavier et formats' ([string][char]0xE775)
    $LangUI.Body = [Windows.Controls.StackPanel]::new(); $LangUI.Body.Margin = New-Thickness 38 0 10 8
    [void]$c.Body.Children.Add($LangUI.Body)
    [void]$Ui.HwLeft.Children.Add($c.Card)
    Update-LangCard
}
function Update-LangCard {
    $b = $LangUI.Body; if (-not $b) { return }
    $b.Children.Clear()
    # application élevée avec un autre compte que celui de la session : Get-WinUserLanguageList lirait les langues de ce
    # compte-là (affichées avant sans le dire, boutons ensuite refusés) ; la raison est affichée à la place de la liste
    if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $UserSid) {
        $t = New-Text "Langues et claviers de $UserName : à gérer depuis sa session (Paramètres > Heure et langue). L'application tourne sous le compte administrateur $env:USERDOMAIN\$env:USERNAME, et Windows n'applique ce réglage qu'au compte qui le fait." 'Muted'
        $t.TextWrapping = 'Wrap'; [void]$b.Children.Add($t)
        try { Add-OfficeLangSection $b } catch { Write-Ignored 'Langues d''Office' $_ }
        return
    }
    $list = $null
    try { $list = Get-WinUserLanguageList -ErrorAction Stop } catch { $t = New-Text "Langues illisibles : $($_.Exception.Message)" 'Muted'; [void]$b.Children.Add($t); return }
    $nKb = 0; foreach ($l in $list) { $nKb += @($l.InputMethodTips).Count }
    $i = 0
    foreach ($l in $list) {
        # bloc langue (ligne + claviers) : surligné au survol de « Retirer la langue », chaque ligne clavier surlignée au
        # survol de sa croix : on voit ce qui sera retiré avant de cliquer
        $blk = [Windows.Controls.Border]::new(); $blk.CornerRadius = [Windows.CornerRadius]::new(6); $blk.Margin = New-Thickness 0 2 0 2; $blk.Padding = New-Thickness 0 0 0 4
        $sp = [Windows.Controls.StackPanel]::new(); $blk.Child = $sp
        $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 8 6 8 2
        foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
        $n = New-Text ('{0}{1}' -f $(if ($l.Autonym) { $l.Autonym } else { $l.LanguageTag }), $(if ($i -eq 0) { '  ·  langue principale' } else { '' })); $n.FontWeight = [Windows.FontWeights]::SemiBold; $n.VerticalAlignment = 'Center'
        [void]$g.Children.Add($n)
        if ($i -eq 0) {
            # ajout d'un clavier : sur la ligne de la langue principale, à côté de ses claviers
            $bp0 = [Windows.Controls.StackPanel]::new(); $bp0.Orientation = 'Horizontal'
            $al = New-Button 'Ajouter une langue'; $al.Padding = New-Thickness 10 0 10 0; $al.Margin = New-Thickness 0 0 6 0
            $al.Add_Click({ param($s, $e) Show-AddLanguageMenu $s }); [void]$bp0.Children.Add($al)
            $ab = New-Button 'Ajouter un clavier'; $ab.Padding = New-Thickness 10 0 10 0
            $ab.Add_Click({ param($s, $e) Show-AddKeyboardMenu $s }); [void]$bp0.Children.Add($ab)
            [Windows.Controls.Grid]::SetColumn($bp0, 1); [void]$g.Children.Add($bp0)
        }
        if ($i -gt 0) {
            $rb = New-Button 'Retirer la langue'; $rb.Padding = New-Thickness 10 0 10 0; $rb.Tag = "$($l.LanguageTag)"
            $rb.ToolTip = 'Retire cette langue et ses claviers de la liste des langues du compte (Paramètres > Langue et région) : elle n''apparaît plus dans le sélecteur de clavier (Win + Espace). Les applications ne sont pas touchées.'
            $rb.Add_Click({ param($s, $e) Remove-UserLanguage "$($s.Tag)" $null })
            $rb.Resources['Hl'] = $blk
            $rb.Add_MouseEnter({ param($s, $e) $s.Resources['Hl'].SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') })
            $rb.Add_MouseLeave({ param($s, $e) $s.Resources['Hl'].Background = $null })
            $bp1 = [Windows.Controls.StackPanel]::new(); $bp1.Orientation = 'Horizontal'
            $pb = New-Button 'Mettre en principale'; $pb.Padding = New-Thickness 10 0 10 0; $pb.Margin = New-Thickness 0 0 6 0; $pb.Tag = "$($l.LanguageTag)"
            $pb.ToolTip = 'Place cette langue en tête : langue préférée des applications et, si son pack d''affichage est installé, langue de Windows à la prochaine ouverture de session.'
            $pb.Add_Click({ param($s, $e) Set-PrimaryUserLanguage "$($s.Tag)" }); [void]$bp1.Children.Add($pb)
            $pb.Resources['Hl'] = $blk
            $pb.Add_MouseEnter({ param($s, $e) $s.Resources['Hl'].SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') })
            $pb.Add_MouseLeave({ param($s, $e) $s.Resources['Hl'].Background = $null })
            [void]$bp1.Children.Add($rb)
            [Windows.Controls.Grid]::SetColumn($bp1, 1); [void]$g.Children.Add($bp1)
        }
        [void]$sp.Children.Add($g)
        foreach ($tip in @($l.InputMethodTips)) {
            $kr = [Windows.Controls.Border]::new(); $kr.CornerRadius = [Windows.CornerRadius]::new(4); $kr.Margin = New-Thickness 20 1 0 1
            $kg = [Windows.Controls.Grid]::new(); $kg.Margin = New-Thickness 8 1 8 1; $kr.Child = $kg
            foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$kg.ColumnDefinitions.Add($cd) }
            $kt = New-Text ('Clavier  ' + (Get-KeyboardName $tip)) 'Muted'; $kt.VerticalAlignment = 'Center'; $kt.ToolTip = $tip
            [void]$kg.Children.Add($kt)
            # langue principale : son dernier clavier n'est pas proposé au retrait (il emportait la langue, la langue
            # d'affichage préférée passait à la suivante)
            # langue secondaire avec un seul clavier : pas de croix, « Retirer la langue » fait la même chose (avant : 2 boutons
            # pour une seule action, la croix emportait aussi la langue)
            if ((Test-KeyboardRemovable $i @($l.InputMethodTips).Count $nKb) -and -not ($i -gt 0 -and @($l.InputMethodTips).Count -le 1)) {
                $kb = [Windows.Controls.Button]::new(); $kb.Style = $Window.FindResource('IconBtn'); $kb.Content = [string][char]0xE711; $kb.Width = 28; $kb.Height = 24
                $kb.ToolTip = 'Retirer ce clavier'; $kb.Tag = @{ L = "$($l.LanguageTag)"; T = "$tip" }
                $kb.Add_Click({ param($s, $e) Remove-UserLanguage $s.Tag.L $s.Tag.T })
                $kb.Resources['Hl'] = $kr
                $kb.Add_MouseEnter({ param($s, $e) $s.Resources['Hl'].SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'HoverBrush') })
                $kb.Add_MouseLeave({ param($s, $e) $s.Resources['Hl'].Background = $null })
                [Windows.Controls.Grid]::SetColumn($kb, 1); [void]$kg.Children.Add($kb)
            }
            [void]$sp.Children.Add($kr)
        }
        [void]$b.Children.Add($blk)
        $i++
    }
    try { Add-WinLangSection $b @($list) } catch { Write-Ignored 'Langues de Windows' $_ }
    try { Add-OfficeLangSection $b } catch { Write-Ignored 'Langues d''Office' $_ }
}
# ---------- Langues d'Office (Click-to-Run : Microsoft 365, Office 2019 / 2021 / 2024)
# Langues installées : ProductReleaseIDs\<configuration active>\<produit>\<langue> (registre Click-to-Run), complétées par
# les entrées de désinstallation (« productstoremove=<produit>.16_<langue>_x-none »). Langue d'affichage d'Office
# en cours (voir Get-OfficeUiLang) jamais proposée au retrait. Retrait par l'outil de déploiement d'Office (setup.exe, CDN
# Microsoft, signature vérifiée) : <Remove><Product ID><Language ID/></Product></Remove>, sans interface, Office fermé.
$OfficeC2R = 'HKLM\SOFTWARE\Microsoft\Office\ClickToRun'
function Get-OfficeLang {
    $h = [ordered]@{}
    $add = { param($P, $L) $L = $L.ToLower(); if (-not $h.Contains($L)) { $h[$L] = [Collections.Generic.List[string]]::new() }; if (-not $h[$L].Contains($P)) { $h[$L].Add($P) } }
    $k = Open-RegKey "$OfficeC2R\ProductReleaseIDs"
    if ($k) {
        try {
            $act = "$($k.GetValue('ActiveConfiguration'))"
            foreach ($cfg in @($(if ($act) { $act } else { $k.GetSubKeyNames() }))) {
                $ck = $k.OpenSubKey($cfg); if (-not $ck) { continue }
                try {
                    foreach ($pn in $ck.GetSubKeyNames()) {
                        $pk = $ck.OpenSubKey($pn); if (-not $pk) { continue }
                        try { foreach ($ln in $pk.GetSubKeyNames()) { if ($ln -match '^[a-z]{2,3}-[a-z]{2,4}$' -and $ln -ne 'x-none') { & $add ($pn -replace '\.\d+$', '') $ln } } } finally { $pk.Close() }
                    }
                } finally { $ck.Close() }
            }
        } finally { $k.Close() }
    }
    foreach ($root in 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        $k = Open-RegKey $root; if (-not $k) { continue }
        try {
            foreach ($n in $k.GetSubKeyNames()) {
                $sk = $k.OpenSubKey($n); if (-not $sk) { continue }
                $u = ''; try { $u = "$($sk.GetValue('UninstallString'))" } finally { $sk.Close() }
                if ($u -notmatch '(?i)OfficeClickToRun\.exe' -or $u -notmatch '(?i)productstoremove=(\S+)') { continue }
                foreach ($x in ($Matches[1] -split '\|')) { if ($x -match '^([A-Za-z0-9]+)\.\d+_([A-Za-z]{2,3}-[A-Za-z]{2,4})_') { & $add $Matches[1] $Matches[2] } }
            }
        } finally { $k.Close() }
    }
    $h
}
# langue d'affichage d'Office pour l'utilisateur ciblé : choix fait dans Office (Options > Langue, enregistré dans
# HKCU\Software\Microsoft\Office\16.0\Common\LanguageResources : UILanguageTag, FollowSystemUI), sinon langue de Windows
# si Office l'a, sinon langue d'installation (ClickToRun\Configuration\ClientCulture)
$OfficeLangRes = 'HKCU\Software\Microsoft\Office\16.0\Common\LanguageResources'
function Get-OfficeUiLang($Langs) {
    $t = "$(Get-RegValue $OfficeLangRes 'UILanguageTag')".ToLower(); $f = "$(Get-RegValue $OfficeLangRes 'FollowSystemUI')"
    if ($t -and $f -ne 'On' -and $Langs.Contains($t)) { return $t }
    $w = "$((Get-UICulture).Name)"
    # élévation par un autre compte : langue de Windows de l'utilisateur de la session, pas de l'administrateur
    if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $UserSid) {
        foreach ($x in @(@('HKCU\Control Panel\Desktop', 'PreferredUILanguages'), @('HKCU\Control Panel\Desktop\MuiCached', 'MachinePreferredUILanguages'))) { $v = Get-RegValue $x[0] $x[1]; $v = "$(@($v)[0])"; if ($v) { $w = $v; break } }
    }
    $w = $w.ToLower(); if ($Langs.Contains($w)) { return $w }
    "$(Get-RegValue "$OfficeC2R\Configuration" 'ClientCulture')".ToLower()
}
function Set-OfficeUiLang([string]$Lang) {
    try {
        Set-RegValue $OfficeLangRes 'UILanguageTag' $Lang 'String'; Set-RegValue $OfficeLangRes 'FollowSystemUI' 'Off' 'String'
        Write-UiLog "Office : langue d'affichage $Lang (effective à la réouverture des applications Office)." 'OK'
        Add-SessionEvent 'Réglages' 'Langue d''affichage d''Office' $Lang 'ok'
    } catch { Write-UiLog "Office : langue d'affichage - $($_.Exception.Message)" 'ERROR'; Show-Info "Changement impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}
function Get-CultureName([string]$Tag) { try { [Globalization.CultureInfo]::GetCultureInfo($Tag).NativeName } catch { $Tag } }
function Add-OfficeLangSection($B) {
    $langs = Get-OfficeLang; if (-not $langs.Count) { return }
    $ui = Get-OfficeUiLang $langs
    $hg = New-LangRow $B 'Office' $true; $hg.Margin = New-Thickness 8 14 8 2
    $oa = New-Button $(if ($LangUI.OffBusy -and $Sync.OffLangReq.Mode -eq 'Add') { 'Ajout en cours...' } else { 'Ajouter une langue à Office' }); $oa.Padding = New-Thickness 10 0 10 0; $oa.IsEnabled = -not $LangUI.OffBusy
    $oa.Tag = @($langs.Keys); $oa.ToolTip = 'Pack de langue Office (interface, aide, vérification) téléchargé chez Microsoft et ajouté à tous les produits Office installés, même version.'
    $oa.Add_Click({ param($s, $e) Show-LangPickMenu $s @($s.Tag) { param($T) Add-OfficeLang $T } })
    [Windows.Controls.Grid]::SetColumn($oa, 1); [void]$hg.Children.Add($oa)
    foreach ($l in $langs.Keys) {
        # une ligne encadrée par langue, surlignée au survol (boutons compris) : on voit à quelle langue s'appliquent les boutons
        $row = [Windows.Controls.Border]::new(); $row.Style = $Window.FindResource('SvcRow'); $row.Padding = New-Thickness 10 4 6 4; $row.Margin = New-Thickness 20 2 8 2
        $g = [Windows.Controls.Grid]::new(); $row.Child = $g
        foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
        $isUi = $l -eq $ui
        $t = New-Text ('{0}  ({1})' -f (Get-CultureName $l), $l); $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'Wrap'
        if ($isUi) { $t.Inlines.Add([Windows.Documents.Run]::new('  ·  langue d''affichage d''Office')); $t.FontWeight = [Windows.FontWeights]::SemiBold; $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush') }
        $t.ToolTip = 'Produits : ' + ($langs[$l] -join ', ')
        [void]$g.Children.Add($t)
        if (-not $isUi) {
            # autre langue : passage en langue d'affichage, ou retrait (jamais la langue d'affichage en cours)
            $bp = [Windows.Controls.StackPanel]::new(); $bp.Orientation = 'Horizontal'
            $db = New-Button ('Afficher Office en ' + ((Get-CultureName $l) -replace '\s*\(.*$', '')); $db.Padding = New-Thickness 10 0 10 0; $db.Tag = $l; $db.IsEnabled = -not $LangUI.OffBusy
            $db.Add_Click({ param($s, $e) Set-OfficeUiLang "$($s.Tag)" })
            [void]$bp.Children.Add($db)
            $rb = New-Button $(if ($LangUI.OffBusy -eq $l) { 'Retrait en cours...' } else { 'Retirer cette langue' }); $rb.Padding = New-Thickness 10 0 10 0; $rb.Margin = New-Thickness 0 0 0 0
            $rb.Tag = @{ L = $l; P = @($langs[$l]) }; $rb.IsEnabled = -not $LangUI.OffBusy
            $rb.Add_Click({ param($s, $e) Remove-OfficeLang $s.Tag.L $s.Tag.P })
            [void]$bp.Children.Add($rb)
            $db.Margin = New-Thickness 0 0 6 0
            [Windows.Controls.Grid]::SetColumn($bp, 1); [void]$g.Children.Add($bp)
        }
        [void]$B.Children.Add($row)
    }
    $LangUI.OffState = New-Text '' 'Muted'; $LangUI.OffState.Margin = New-Thickness 28 4 8 0; $LangUI.OffState.FontSize = 12; $LangUI.OffState.TextWrapping = 'Wrap'
    $LangUI.OffState.Visibility = $(if ($LangUI.OffBusy) { 'Visible' } else { 'Collapsed' })
    [void]$B.Children.Add($LangUI.OffState)
}
$OfficeLangScript = @'
$p = $Sync.OffLangReq; $st = $Sync.OffLang
try {
    # dossier aux droits non conformes : setup.exe (lancé en administrateur) remplaçable avant son lancement, refusé
    if (-not $Sync.AppDirSafe) { throw "dossier de l'application ($env:ProgramData\Oliv_Maintenance) non sécurisé : outil de déploiement d'Office non exécuté." }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # dossier protégé de l'application (écriture réservée aux administrateurs), vidé avant le téléchargement : dans %TEMP%,
    # un programme sans élévation pouvait déposer une DLL chargée par setup.exe ou le remplacer après le contrôle de signature
    $dir = Join-Path $env:ProgramData 'Oliv_Maintenance\Outils\ODT'
    if (Test-Path -LiteralPath $dir) { [_OlivM.SafeFs]::RemoveTree($dir) }
    [void][IO.Directory]::CreateDirectory($dir)
    $exe = Join-Path $dir 'setup.exe'; $cfg = Join-Path $dir 'retrait-langue.xml'
    $st.Phase = 'téléchargement de l''outil de déploiement d''Office'
    (New-Object Net.WebClient).DownloadFile('https://officecdn.microsoft.com/pr/wsus/setup.exe', $exe)
    $sig = Get-AuthenticodeSignature -LiteralPath $exe
    if ("$($sig.Status)" -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'O=Microsoft Corporation') { throw "signature de setup.exe non valide ($($sig.Status))" }
    # ajout : pack de langue sur l'installation existante, même version, architecture et canal (Version="MatchInstalled")
    $x = $(if ($p.Mode -eq 'Add') { '<Configuration><Add Version="MatchInstalled"><Product ID="LanguagePack"><Language ID="{0}"/></Product></Add><Display Level="None" AcceptEULA="TRUE"/><Property Name="FORCEAPPSHUTDOWN" Value="TRUE"/></Configuration>' -f $p.Lang }
        else { '<Configuration><Remove All="FALSE">' + (($p.Products | ForEach-Object { '<Product ID="{0}"><Language ID="{1}"/></Product>' -f $_, $p.Lang }) -join '') + '</Remove><Display Level="None" AcceptEULA="TRUE"/><Property Name="FORCEAPPSHUTDOWN" Value="TRUE"/></Configuration>' })
    [IO.File]::WriteAllText($cfg, $x, [Text.UTF8Encoding]::new($false))
    $st.Phase = $(if ($p.Mode -eq 'Add') { 'téléchargement et ajout du pack de langue (applications Office fermées)' } else { 'retrait de la langue (applications Office fermées)' })
    $pr = Start-Process -FilePath $exe -ArgumentList @('/configure', ('"{0}"' -f $cfg)) -WorkingDirectory $dir -WindowStyle Hidden -Wait -PassThru
    $st.Code = $pr.ExitCode; $st.Ok = $pr.ExitCode -eq 0
    if (-not $st.Ok) { $st.Msg = 'code de retour {0} (0x{0:X8}) ; journal : %TEMP% du compte administrateur, fichiers <PC>-<date>.log' -f $pr.ExitCode }
} catch { $st.Ok = $false; $st.Msg = $_.Exception.Message }
'@
function Remove-OfficeLang([string]$Lang, [string[]]$Products) {
    if ($LangUI.OffBusy) { return }
    $n = Get-CultureName $Lang
    if (-not (Confirm-Action ("Retirer la langue « $n » ($Lang) d'Office ?`n`nProduits : " + ($Products -join ', ') + ".`n`nWord, Excel, Outlook et les autres applications Office ouvertes sont fermées (travail non enregistré perdu). Plusieurs minutes. Rajout possible depuis le site Microsoft 365 (packs de langue)."))) { return }
    $LangUI.OffBusy = $Lang; $LangUI.OffT0 = [DateTime]::Now
    $Sync.OffLangReq = @{ Mode = 'Remove'; Lang = $Lang; Products = $Products }; $Sync.OffLang = [hashtable]::Synchronized(@{ Phase = 'préparation'; Ok = $false; Msg = ''; Code = $null })
    Request-OffLang "Office : retrait de la langue $Lang"
}
function Add-OfficeLang([string]$Lang) {
    if ($LangUI.OffBusy) { return }
    $n = Get-CultureName $Lang
    if (-not (Confirm-Action ("Ajouter la langue « $n » ($Lang) à Office ?`n`nPack téléchargé chez Microsoft (plusieurs centaines de Mo), même version qu'Office. Word, Excel, Outlook et les autres applications Office ouvertes sont fermées (travail non enregistré perdu). Plusieurs minutes."))) { return }
    $LangUI.OffBusy = $Lang; $LangUI.OffT0 = [DateTime]::Now
    $Sync.OffLangReq = @{ Mode = 'Add'; Lang = $Lang; Products = @() }; $Sync.OffLang = [hashtable]::Synchronized(@{ Phase = 'préparation'; Ok = $false; Msg = ''; Code = $null })
    Request-OffLang "Office : ajout de la langue $Lang"
}
function Request-OffLang([string]$Label) {
    [void](Request-Run @{ Kind = 'Job'; Key = 'OffLang'; Ids = @('OffLang'); Go = 'Start-OffLangJob'; Arg = $Label; Drop = 'Undo-OffLang'; Label = $Label })
    Update-LangCard
}
function Undo-OffLang { $LangUI.OffBusy = $null; Update-LangCard }
function Start-OffLangJob([string]$Label) {
    $LangUI.OffT0 = [DateTime]::Now
    Write-UiLog "$Label." 'APP'
    Start-BgJob 'OffLang' $OfficeLangScript
    Set-BgActivity 'OffLang' "$Label..." -1 ''
    if (-not $LangUI.OffTimer) {
        $LangUI.OffTimer = [Windows.Threading.DispatcherTimer]::new(); $LangUI.OffTimer.Interval = [TimeSpan]::FromSeconds(1)
        $LangUI.OffTimer.Add_Tick({ if ($Sync.OffLang -and $BgJobs.ContainsKey('OffLang')) { Set-BgActivity 'OffLang' ('Office, langue {0} : {1}  ·  {2}' -f $LangUI.OffBusy, $Sync.OffLang.Phase, (Format-Elapsed ([DateTime]::Now - $LangUI.OffT0))) -1 '' }; if ($LangUI.OffState -and $Sync.OffLang) { $LangUI.OffState.Text = '{0} : {1}  ·  {2}' -f $LangUI.OffBusy, $Sync.OffLang.Phase, (Format-Elapsed ([DateTime]::Now - $LangUI.OffT0)) } })
    }
    $LangUI.OffTimer.Start()
}
$BgJobDone['OffLang'] = {
    if ($LangUI.OffTimer) { $LangUI.OffTimer.Stop() }; Remove-BgActivity 'OffLang'
    $l = $LangUI.OffBusy; $LangUI.OffBusy = $null; $st = $Sync.OffLang
    $add = $Sync.OffLangReq.Mode -eq 'Add'
    if ($st -and $st.Ok) {
        $w = $(if ($add) { 'ajoutée' } else { 'retirée' })
        Write-UiLog "Office : langue $l $w." 'OK'; Add-SessionEvent 'Réglages' 'Langue d''Office' "$l $w" 'ok'
        # boîtes ouvertes après le passage du minuteur (suite de tâche de fond : Invoke-OutOfTick)
        if ($add) { Invoke-OutOfTick { param($a) Show-Info $a.M 'Ok' } @{ M = "Langue $l ajoutée à Office : bouton « Afficher Office en ... » pour l'utiliser." } }
    } else {
        $m = $(if ($st -and $st.Msg) { $st.Msg } else { 'tâche interrompue' })
        $w = $(if ($add) { 'Ajout' } else { 'Retrait' })
        Write-UiLog "Office : $($w.ToLower()) de la langue $l en échec - $m" 'ERROR'; Add-SessionEvent 'Réglages' 'Langue d''Office' "échec : $m" 'error'
        Invoke-OutOfTick { param($a) Show-Info $a.M 'Error' } @{ M = "$w de la langue $l pour Office impossible.`n`n$m" }
    }
    Update-LangCard
}
# Tip absent : toute la langue retirée ; sinon un clavier (langue retirée avec son dernier clavier)
function Remove-UserLanguage([string]$Tag, $Tip) {
    if (-not (Test-LangSameUser)) { return }
    try {
        $list = Get-WinUserLanguageList -ErrorAction Stop
        $l = @($list | Where-Object { $_.LanguageTag -eq $Tag })[0]; if (-not $l) { return }
        if ($l.LanguageTag -eq $list[0].LanguageTag -and (-not $Tip -or @($l.InputMethodTips).Count -le 1)) {
            Show-Info 'La langue principale et son dernier clavier ne peuvent pas être retirés : changer d''abord de langue principale dans Paramètres > Heure et langue.' 'Warn'; return
        }
        $what = $(if ($Tip) { 'le clavier « {0} »' -f (Get-KeyboardName $Tip) } else { 'la langue « {0} » et ses claviers' -f $l.Autonym })
        if (-not (Confirm-Action "Retirer $what ?`n`nSe rajoute à tout moment dans Paramètres > Heure et langue.")) { return }
        if ($Tip) { [void]$l.InputMethodTips.Remove($Tip); if (-not $l.InputMethodTips.Count) { [void]$list.Remove($l) } }
        else { [void]$list.Remove($l) }
        Set-WinUserLanguageList -LanguageList $list -Force -ErrorAction Stop
        $done = $(if ($Tip) { 'retiré' } else { 'retirée' })
        Write-UiLog "Langues et claviers : $what $done." 'OK'
        Add-SessionEvent 'Réglages' 'Langues et claviers' "$what $done" 'ok'
    } catch {
        # échec visible aussi dans la page (avant : Journal seulement, carte redessinée à l'identique)
        Write-UiLog "Langues et claviers : $($_.Exception.Message)" 'ERROR'
        Show-Info "Retrait impossible : $($_.Exception.Message)" 'Error'
    }
    Update-LangCard
}

# Ajout d'un clavier : courants en tête, puis tous les claviers de Windows (Keyboard Layouts) dans un sous-menu.
# Langue déduite de l'identifiant du clavier (mot de poids faible = LCID : 0000080C > fr-BE), entrée « LCID:KLID ».
# Français : un seul AZERTY proposé en tête (le traditionnel, celui de Windows par défaut) ; l'AZERTY « Standard » (norme
# AFNOR 2019, accents et symboles réorganisés) reste dans « Tous les claviers »
$KbCommon = @('0000040C', '0002040C', '0000080C', '0000100C', '00001009', '00011009', '00000409', '00020409', '00000809', '00000407', '0000040A', '00000410', '00000816', '00000413')
# claviers canadiens : rattachés au français du Canada (leur identifiant porte la langue anglaise du Canada, 1009)
$KbLang = @{ '00001009' = 0x0C0C; '00011009' = 0x0C0C }
function Get-KlidEntry([string]$Klid) {
    try {
        $lcid = $(if ($KbLang.ContainsKey($Klid.ToUpper())) { $KbLang[$Klid.ToUpper()] } else { [Convert]::ToInt32($Klid.Substring($Klid.Length - 4), 16) })
        $ci = [Globalization.CultureInfo]::GetCultureInfo($lcid)
        if (-not $ci.Name) { return $null }
        @{ Klid = $Klid.ToUpper(); Tag = $ci.Name; Tip = ('{0:X4}:{1}' -f $lcid, $Klid.ToUpper()); Name = (Get-KlidName $Klid); Lang = $ci.DisplayName }
    } catch { $null }
}
function Show-AddKeyboardMenu($Btn) {
    $cm = [Windows.Controls.ContextMenu]::new()
    $all = @()
    $k = Open-RegKey 'HKLM\SYSTEM\CurrentControlSet\Control\Keyboard Layouts'
    if ($k) { try { $all = @($k.GetSubKeyNames() | Where-Object { $_ -match '^[0-9A-Fa-f]{8}$' }) } finally { $k.Close() } }
    # claviers déjà présents (toutes langues) : grisés, non sélectionnables
    $have = @{}
    try { foreach ($l in (Get-WinUserLanguageList -ErrorAction Stop)) { foreach ($t in @($l.InputMethodTips)) { $have[("$t" -split ':')[-1].ToUpper()] = 1 } } } catch { Write-Ignored 'Langues et claviers' $_ }
    $mk = { param($E)
        $mi = [Windows.Controls.MenuItem]::new(); $mi.Tag = $E
        if ($have.ContainsKey($E.Klid)) { $mi.Header = '{0}  ({1})  ·  déjà installé' -f $E.Name, $E.Lang; $mi.IsEnabled = $false }
        else { $mi.Header = '{0}  ({1})' -f $E.Name, $E.Lang; $mi.Add_Click({ param($s, $ev) Add-UserKeyboard $s.Tag }) }
        $mi }.GetNewClosure()
    foreach ($kl in $KbCommon) { if ($all -contains $kl) { $en = Get-KlidEntry $kl; if ($en) { [void]$cm.Items.Add((& $mk $en)) } } }
    [void]$cm.Items.Add([Windows.Controls.Separator]::new())
    # « Tous les claviers » (environ 200, deux lectures du registre chacun) construit à sa 1re ouverture seulement : avant,
    # construit avant l'ouverture du menu, qui mettait plusieurs dixièmes de seconde à s'afficher
    $sub = [Windows.Controls.MenuItem]::new(); $sub.Header = 'Tous les claviers'; $sub.Tag = @{ All = $all; Mk = $mk; Done = $false }
    $wait = [Windows.Controls.MenuItem]::new(); $wait.Header = 'Lecture des claviers...'; $wait.IsEnabled = $false; [void]$sub.Items.Add($wait)
    $sub.Add_SubmenuOpened({
        param($s, $e)
        $t = $s.Tag; if ($t.Done -or $e.OriginalSource -ne $s) { return }
        $t.Done = $true; $s.Items.Clear()
        foreach ($en in @($t.All | ForEach-Object { Get-KlidEntry $_ } | Where-Object { $_ } | Sort-Object { $_.Name })) { [void]$s.Items.Add((& $t.Mk $en)) }
    })
    [void]$cm.Items.Add($sub)
    $cm.PlacementTarget = $Btn; $cm.Placement = 'Bottom'; $cm.MaxHeight = 560; $cm.IsOpen = $true
}
function Add-UserKeyboard($E) {
    if (-not (Test-LangSameUser)) { return }
    try {
        $list = Get-WinUserLanguageList -ErrorAction Stop
        $l = @($list | Where-Object { $_.LanguageTag -eq $E.Tag })[0]
        if ($l -and @($l.InputMethodTips) -contains $E.Tip) { Show-Info "Le clavier « $($E.Name) » est déjà présent."; return }
        if ($l) { $l.InputMethodTips.Add($E.Tip) }
        else {
            $nl = (New-WinUserLanguageList -Language $E.Tag -ErrorAction Stop)[0]
            $nl.InputMethodTips.Clear(); $nl.InputMethodTips.Add($E.Tip); $list.Add($nl)
        }
        Set-WinUserLanguageList -LanguageList $list -Force -ErrorAction Stop
        Write-UiLog ('Langues et claviers : clavier « {0} » ajouté ({1}).' -f $E.Name, $E.Lang) 'OK'
        Add-SessionEvent 'Réglages' 'Langues et claviers' "clavier $($E.Name) ajouté" 'ok'
    } catch { Write-UiLog "Langues et claviers : $($_.Exception.Message)" 'ERROR'; Show-Info "Ajout du clavier impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}


# ---------- Langues : ajout d'une langue, langue principale, affichage de Windows, format régional, raccourci Alt + Maj,
# copie vers l'écran d'accueil et les nouveaux comptes
$LangCommon = @('fr-FR', 'en-US', 'en-GB', 'de-DE', 'es-ES', 'it-IT', 'pt-PT', 'pt-BR', 'nl-NL', 'fr-BE', 'fr-CH', 'fr-CA', 'ar-SA', 'tr-TR', 'pl-PL', 'ru-RU', 'zh-CN', 'ja-JP')
# ligne titre + colonne de boutons (grille 2 colonnes) ajoutée à $B
function New-LangRow($B, [string]$Text, [bool]$Bold = $false) {
    $g = [Windows.Controls.Grid]::new(); $g.Margin = New-Thickness 8 4 8 2
    foreach ($w in '*', 'Auto') { $cd = [Windows.Controls.ColumnDefinition]::new(); $cd.Width = $(if ($w -eq '*') { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto }); [void]$g.ColumnDefinitions.Add($cd) }
    $t = New-Text $Text $(if ($Bold) { '' } else { 'Muted' }); $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'Wrap'
    if ($Bold) { $t.FontWeight = [Windows.FontWeights]::SemiBold }
    [void]$g.Children.Add($t); [void]$B.Children.Add($g); $g
}
# menu de langues : courantes en tête, toutes les langues (cultures spécifiques) en sous-menu construit à l'ouverture ;
# langues de $Have grisées
function Show-LangPickMenu($Btn, [string[]]$Have, [scriptblock]$OnPick) {
    $cm = [Windows.Controls.ContextMenu]::new(); $hv = @{}; foreach ($h in $Have) { $hv["$h".ToLower()] = 1 }
    $mk = { param($Tag)
        $mi = [Windows.Controls.MenuItem]::new(); $ht = [Windows.Controls.TextBlock]::new(); $mi.Header = $ht; $mi.Tag = $Tag
        $ht.Text = '{0}  ({1})' -f (Get-CultureName $Tag), $Tag
        if ($hv.ContainsKey($Tag.ToLower())) { $ht.Text += '  ·  déjà présente'; $mi.IsEnabled = $false }
        else { $mi.Add_Click({ param($s, $ev) & $OnPick "$($s.Tag)" }.GetNewClosure()) }
        $mi }.GetNewClosure()
    foreach ($t in $LangCommon) { [void]$cm.Items.Add((& $mk $t)) }
    [void]$cm.Items.Add([Windows.Controls.Separator]::new())
    $sub = [Windows.Controls.MenuItem]::new(); $sub.Header = 'Toutes les langues'; $sub.Tag = @{ Mk = $mk; Done = $false }
    $wait = [Windows.Controls.MenuItem]::new(); $wait.Header = 'Lecture des langues...'; $wait.IsEnabled = $false; [void]$sub.Items.Add($wait)
    $sub.Add_SubmenuOpened({
        param($s, $e)
        $t = $s.Tag; if ($t.Done -or $e.OriginalSource -ne $s) { return }
        $t.Done = $true; $s.Items.Clear()
        foreach ($c in @([Globalization.CultureInfo]::GetCultures('SpecificCultures') | Where-Object { $_.Name -match '^[a-z]{2,3}-[A-Z]{2}$' } | Sort-Object NativeName)) { [void]$s.Items.Add((& $t.Mk $c.Name)) }
    })
    [void]$cm.Items.Add($sub)
    $cm.PlacementTarget = $Btn; $cm.Placement = 'Bottom'; $cm.MaxHeight = 560; $cm.IsOpen = $true
}
function Show-AddLanguageMenu($Btn) {
    $have = @(); try { $have = @(Get-WinUserLanguageList -ErrorAction Stop | ForEach-Object { $_.LanguageTag }) } catch { Write-Ignored 'Langues et claviers' $_ }
    Show-LangPickMenu $Btn $have { param($T) Add-UserLanguage $T }
}
function Add-UserLanguage([string]$Tag) {
    if (-not (Test-LangSameUser)) { return }
    try {
        $list = Get-WinUserLanguageList -ErrorAction Stop
        if (@($list | Where-Object { $_.LanguageTag -eq $Tag }).Count) { Show-Info "La langue $Tag est déjà présente."; return }
        # clavier par défaut de la langue fourni par Windows (New-WinUserLanguageList)
        $list.Add((New-WinUserLanguageList -Language $Tag -ErrorAction Stop)[0])
        Set-WinUserLanguageList -LanguageList $list -Force -ErrorAction Stop
        Write-UiLog ('Langues et claviers : langue {0} ({1}) ajoutée.' -f (Get-CultureName $Tag), $Tag) 'OK'
        Add-SessionEvent 'Réglages' 'Langues et claviers' "langue $Tag ajoutée" 'ok'
    } catch { Write-UiLog "Langues et claviers : $($_.Exception.Message)" 'ERROR'; Show-Info "Ajout de la langue impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}
# langue placée en tête ; langue d'affichage forcée sur elle si son pack est installé (sinon le pack est proposé), effet
# à la prochaine ouverture de session
function Set-PrimaryUserLanguage([string]$Tag) {
    if (-not (Test-LangSameUser)) { return }
    # packs pas encore lus : un pack installé était dit absent
    if ($null -eq $LangUI.Packs) { [void](Get-WinLangPack) }
    if ($null -eq $LangUI.Packs) { Show-Toast 'Lecture des packs de langue en cours : réessayer dans quelques secondes' $false; return }
    $n = Get-CultureName $Tag; $pk = Test-WinLangPack $Tag
    $msg = "Mettre « $n » en langue principale ?`n`n" + $(if ($pk) { 'Windows s''affichera dans cette langue à la prochaine ouverture de session.' } else { 'Son pack d''affichage n''est pas installé : Windows reste dans sa langue actuelle (bouton « Installer le pack d''affichage » ensuite pour changer l''affichage).' })
    if (-not (Confirm-Action $msg)) { return }
    try {
        $list = Get-WinUserLanguageList -ErrorAction Stop
        $l = @($list | Where-Object { $_.LanguageTag -eq $Tag })[0]; if (-not $l) { return }
        [void]$list.Remove($l); $list.Insert(0, $l)
        Set-WinUserLanguageList -LanguageList $list -Force -ErrorAction Stop
        if ($pk) { Set-WinUILanguageOverride -Language $Tag -ErrorAction Stop }
        Write-UiLog "Langues et claviers : $n ($Tag) en langue principale (effet à la prochaine ouverture de session)." 'OK'
        Add-SessionEvent 'Réglages' 'Langues et claviers' "$Tag en langue principale" 'ok'
    } catch { Write-UiLog "Langues et claviers : $($_.Exception.Message)" 'ERROR'; Show-Info "Changement impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}
# packs d'affichage installés (LanguagePackManagement : Windows 11 et Windows 10 21H2+) ; lu une fois, relu après installation
# Lecture en tâche de fond (runspaces de Start-BgJob : MTA, cmdlet refusé sur le fil d'interface STA) ; avant : runspace
# MTA créé, ouvert et exécuté en synchrone sur le fil d'interface (1,8 s de fenêtre figée au démarrage et après chaque
# installation de pack). En attendant : langue d'affichage actuelle (valeur provisoire, non retenue), carte redessinée à
# l'arrivée.
$WinPackScript = @'
$r = @{ Packs = @(); Error = $null }
try { $r.Packs = @(Get-InstalledLanguage -ErrorAction Stop | Where-Object { "$($_.LanguagePacks)" -match 'LpCab|LXP' } | ForEach-Object { "$($_.LanguageId)" }) } catch { $r.Error = $_.Exception.Message }
$Sync.WinPacks = $r
'@
function Get-WinLangPack {
    if ($null -ne $LangUI.Packs) { return $LangUI.Packs }
    if (-not (Get-Command Get-InstalledLanguage -ErrorAction SilentlyContinue)) { $LangUI.Packs = @("$((Get-UICulture).Name)"); return $LangUI.Packs }
    if (-not $BgJobs.ContainsKey('WinPacks')) { $Sync.WinPacks = $null; Start-BgJob 'WinPacks' $WinPackScript }
    @("$((Get-UICulture).Name)")
}
$BgJobDone['WinPacks'] = {
    $r = $Sync.WinPacks
    if ($r -and $r.Error) { Write-Ignored 'Packs de langue' $r.Error }
    $LangUI.Packs = $(if ($r -and @($r.Packs).Count) { @($r.Packs | ForEach-Object { "$_" }) } else { @("$((Get-UICulture).Name)") })
    try { Update-LangCard } catch { Write-Ignored 'Langues et claviers' $_ }
}
function Test-WinLangPack([string]$Tag) { @(Get-WinLangPack | Where-Object { $_ -eq $Tag }).Count -gt 0 }
function Add-WinLangSection($B, $List) {
    $null = New-LangRow $B 'Windows' $true | ForEach-Object { $_.Margin = New-Thickness 8 14 8 2 }
    # affichage
    $ui = "$((Get-UICulture).Name)"; $ov = "$((Get-WinUILanguageOverride -ErrorAction SilentlyContinue).Name)"; $first = "$($List[0].LanguageTag)"
    $packs = Get-WinLangPack; $read = $null -ne $LangUI.Packs
    $r = New-LangRow $B ('Affichage : {0}  ·  packs installés : {1}' -f (Get-CultureName $(if ($ov) { $ov } else { $ui })), $(if ($read) { $packs -join ', ' } else { 'lecture...' }))
    $r.Children[0].ToolTip = 'Langue des menus et fenêtres de Windows. Un changement prend effet à la prochaine ouverture de session.'
    # installation proposée seulement une fois les packs lus (pas sur la valeur provisoire)
    if ($read -and $first -and -not (Test-WinLangPack $first) -and (Get-Command Install-Language -ErrorAction SilentlyContinue)) {
        $ib = New-Button $(if ($BgJobs.ContainsKey('WinLang')) { 'Installation en cours...' } elseif (Test-JobPending 'WinLang') { 'En file d''attente' } else { "Installer le pack d'affichage ($first)" }); $ib.Padding = New-Thickness 10 0 10 0
        $ib.IsEnabled = -not (Test-JobPending 'WinLang'); $ib.Tag = $first
        $ib.ToolTip = 'Télécharge le pack d''affichage de la langue principale chez Microsoft (Windows Update) et en fait la langue de Windows à la prochaine ouverture de session. Plusieurs minutes.'
        $ib.Add_Click({ param($s, $e) Install-WinLangPack "$($s.Tag)" })
        [Windows.Controls.Grid]::SetColumn($ib, 1); [void]$r.Children.Add($ib)
    }
    # format régional
    $c = Get-Culture; $now = [DateTime]::Now
    $r = New-LangRow $B ('Format régional : {0}  ·  {1}  {2}  ·  {3}' -f $c.NativeName, $now.ToString('d', $c), $now.ToString('t', $c), (1234.56).ToString('N2', $c))
    $r.Children[0].ToolTip = 'Format des dates, heures, nombres et monnaies du compte (Paramètres > Heure et langue > Langue et région > Format régional).'
    $fb = New-Button 'Changer le format'; $fb.Padding = New-Thickness 10 0 10 0; $fb.Tag = "$($c.Name)"
    $fb.Add_Click({ param($s, $e) Show-LangPickMenu $s @("$($s.Tag)") { param($T) Set-UserFormat $T } })
    [Windows.Controls.Grid]::SetColumn($fb, 1); [void]$r.Children.Add($fb)
    # raccourci de changement de langue (Toggle : 1 = Alt gauche + Maj, 2 = Ctrl + Maj, 3 = aucun ; défaut 1 / 1 / 2)
    $off = "$(Get-RegValue 'HKCU\Keyboard Layout\Toggle' 'Language Hotkey')" -eq '3'
    $r = New-LangRow $B ('Changement de clavier par Alt + Maj et Ctrl + Maj : ' + $(if ($off) { 'désactivé (Win + Espace reste disponible)' } else { 'activé' }))
    $r.Children[0].ToolTip = 'Raccourcis qui changent de langue ou de clavier par erreur (passage en QWERTY). Win + Espace n''est pas concerné. Effet à la prochaine ouverture de session.'
    $hb = New-Button $(if ($off) { 'Réactiver' } else { 'Désactiver' }); $hb.Padding = New-Thickness 10 0 10 0; $hb.Tag = $off
    $hb.Add_Click({ param($s, $e) Set-LangHotkey ([bool]$s.Tag) })
    [Windows.Controls.Grid]::SetColumn($hb, 1); [void]$r.Children.Add($hb)
}
function Set-UserFormat([string]$Tag) {
    if (-not (Test-LangSameUser)) { return }
    try {
        Set-Culture -CultureInfo $Tag -ErrorAction Stop
        Write-UiLog ('Format régional : {0} ({1}), effectif dans les applications relancées.' -f (Get-CultureName $Tag), $Tag) 'OK'
        Add-SessionEvent 'Réglages' 'Format régional' $Tag 'ok'
    } catch { Write-UiLog "Format régional : $($_.Exception.Message)" 'ERROR'; Show-Info "Changement impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}
function Set-LangHotkey([bool]$Enable) {
    if (-not (Test-LangSameUser)) { return }
    $k = 'HKCU\Keyboard Layout\Toggle'
    try {
        if ($Enable) { $v = @{ 'Hotkey' = '1'; 'Language Hotkey' = '1'; 'Layout Hotkey' = '2' } } else { $v = @{ 'Hotkey' = '3'; 'Language Hotkey' = '3'; 'Layout Hotkey' = '3' } }
        foreach ($n in $v.Keys) { Set-RegValue $k $n $v[$n] 'String' }
        $w = $(if ($Enable) { 'réactivé' } else { 'désactivé' })
        Write-UiLog "Changement de clavier par Alt + Maj / Ctrl + Maj $w (effet à la prochaine ouverture de session)." 'OK'
        Add-SessionEvent 'Réglages' 'Raccourci de clavier' $w 'ok'
    } catch { Write-UiLog "Raccourci de clavier : $($_.Exception.Message)" 'ERROR'; Show-Info "Changement impossible : $($_.Exception.Message)" 'Error' }
    Update-LangCard
}
# pack d'affichage : Install-Language (Windows Update, plusieurs minutes) en arrière-plan, puis langue d'affichage du compte
$WinLangScript = @'
$r = $Sync.WinLang
try { Install-Language -Language $r.Tag -ErrorAction Stop | Out-Null; $r.Ok = $true } catch { $r.Msg = $_.Exception.Message }
'@
function Install-WinLangPack([string]$Tag) {
    if ((Test-JobPending 'WinLang') -or -not (Test-LangSameUser)) { return }
    if (-not (Confirm-Action ("Installer le pack d'affichage « $(Get-CultureName $Tag) » ($Tag) ?`n`nTéléchargé chez Microsoft (Windows Update), plusieurs minutes. Windows passe dans cette langue à la prochaine ouverture de session."))) { return }
    [void](Request-Run @{ Kind = 'Job'; Key = 'WinLang'; Ids = @('WinLang'); Go = 'Start-WinLangJob'; Arg = $Tag; Drop = 'Update-LangCard'; Label = "Windows : pack d'affichage $Tag" })
    Update-LangCard
}
function Start-WinLangJob([string]$Tag) {
    $Sync.WinLang = [hashtable]::Synchronized(@{ Tag = $Tag; Ok = $false; Msg = '' })
    Write-UiLog "Windows : installation du pack d'affichage $Tag." 'APP'
    Start-BgJob 'WinLang' $WinLangScript
    Set-BgActivity 'WinLang' "Windows : installation du pack d'affichage $Tag, plusieurs minutes..." -1 ''
    Update-LangCard
}
$BgJobDone['WinLang'] = {
    $r = $Sync.WinLang; $LangUI.Packs = $null; Remove-BgActivity 'WinLang'
    if ($r -and $r.Ok) {
        # langue d'affichage posée : sinon le pack est installé mais rien ne change à la reconnexion (annoncé comme actif
        # avant, alors que l'échec n'allait qu'au fichier journal)
        $set = $true; try { Set-WinUILanguageOverride -Language $r.Tag -ErrorAction Stop } catch { $set = $false; Write-Ignored 'Langue d''affichage' $_ }
        Add-SessionEvent 'Réglages' 'Pack d''affichage' "$($r.Tag) installé" 'ok'
        if ($set) {
            Write-UiLog "Windows : pack d'affichage $($r.Tag) installé, actif à la prochaine ouverture de session." 'OK'
            Invoke-OutOfTick { param($a) Show-Info $a.M 'Ok' } @{ M = "Pack d'affichage $($r.Tag) installé : Windows passe dans cette langue à la prochaine ouverture de session." }
        } else {
            Write-UiLog "Windows : pack d'affichage $($r.Tag) installé, mais la langue d'affichage n'a pas pu être choisie : la choisir dans Paramètres > Heure et langue > Langue." 'WARN'
            try { Start-Process 'ms-settings:regionlanguage' } catch { Write-Ignored 'Paramètres de langue' $_ }
            Invoke-OutOfTick { param($a) Show-Info $a.M 'Warn' } @{ M = "Pack d'affichage $($r.Tag) installé, mais Windows n'a pas accepté de le choisir comme langue d'affichage.`n`nLe choisir dans Paramètres > Heure et langue > Langue (fenêtre ouverte), puis fermer et rouvrir la session." }
        }
    } else {
        $m = $(if ($r -and $r.Msg) { $r.Msg } else { 'tâche interrompue' })
        Write-UiLog "Windows : pack d'affichage $($r.Tag) en échec - $m" 'ERROR'; Add-SessionEvent 'Réglages' 'Pack d''affichage' "échec : $m" 'error'
        Invoke-OutOfTick { param($a) Show-Info $a.M 'Error' } @{ M = "Installation du pack d'affichage impossible.`n`n$m" }
    }
    Update-LangCard
}
