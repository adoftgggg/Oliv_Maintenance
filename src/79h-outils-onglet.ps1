# ================= cartes Licence, Wi-Fi, hosts, comptes, menu clic droit, variables (ancien onglet Outils)
function New-ToolsCard([string]$Title, [string]$Desc, [int]$Glyph, $Column) {
    $c = New-Card $Title $Desc ([string][char]$Glyph)
    $body = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($body)
    [void]$Column.Children.Add($c.Card)
    $body
}
# carte Wi-Fi présente (connectée ou non, activée ou non)
function Test-WifiAdapter {
    try { [bool](@([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { "$($_.NetworkInterfaceType)" -eq 'Wireless80211' }).Count) }
    catch { Write-Ignored 'Carte Wi-Fi' $_; $true }
}
# 2.0 b39 : carte Wi-Fi apparue après le lancement (clé USB branchée, Wi-Fi activé dans le BIOS...) : carte ajoutée à
# l'ouverture de l'onglet Réseau, à sa place (avant la carte Fichier hosts), ordre et cartes masquées de l'utilisateur
# appliqués (avant : visible seulement au lancement suivant)
function Add-WifiCardLate {
    if (-not $ToolsUI.Built -or $ToolsUI.WifiBody -or -not (Test-WifiAdapter)) { return }
    $ToolsUI.WifiBody = New-ToolsCard 'Réseaux Wi-Fi enregistrés' 'Mots de passe des réseaux déjà utilisés sur ce PC' 0xE701 $Ui.NetLeft
    $col = $Ui.NetLeft; $card = $col.Children[$col.Children.Count - 1]
    $h = $ToolsUI.HostsBody; while ($h -and $h.Parent -ne $col) { $h = $h.Parent }
    if ($h) { $col.Children.Remove($card); $col.Children.Insert($col.Children.IndexOf($h), $card) }
    Update-CardVisibility 'Net'
    Start-WifiRead
    if ($SearchUI) { $SearchUI.Dirty = $true }
}
function New-ToolsPage {
    # cartes de l'ancien onglet Outils (jusqu'à la 1.21.49), placées dans l'onglet de leur sujet, sous ses propres cartes
    if ($ToolsUI.Built) { return }
    $ToolsUI.Built = $true
    $ToolsUI.LicBody = New-ToolsCard 'Licence Windows' 'Activation, type de licence et clé d''origine du PC' 0xE8D7 $Ui.PerfLeft
    $ToolsUI.EnvBody = New-ToolsCard 'Variables d''environnement' 'PATH et autres variables, de l''utilisateur et du système' 0xE943 $Ui.PerfRight
    $ToolsUI.AccBody = New-ToolsCard 'Comptes locaux' 'Comptes du PC, administrateurs, activation, mots de passe' 0xE716 $Ui.SecuLeft
    # 2.0 b37 : carte Wi-Fi seulement si le PC a une carte Wi-Fi (avant : aussi sur un PC fixe sans Wi-Fi)
    if (Test-WifiAdapter) { $ToolsUI.WifiBody = New-ToolsCard 'Réseaux Wi-Fi enregistrés' 'Mots de passe des réseaux déjà utilisés sur ce PC' 0xE701 $Ui.NetLeft }
    $ToolsUI.HostsBody = New-ToolsCard 'Fichier hosts' 'Noms locaux et sites bloqués à la main' 0xE774 $Ui.NetLeft
    $ToolsUI.CtxBody = New-ToolsCard 'Menu clic droit de l''Explorateur' 'Entrées ajoutées par les logiciels, les applications du Store et Windows (fond de dossier, Bureau)' 0xE8A4 $Ui.PersoRight
    Update-ToolsPage
}
function Update-ToolsPage {
    if (-not $ToolsUI.Built) { return }
    Start-LicRead $null; Start-WifiRead; Update-HostsCard; Start-AccRead; Start-CtxRead; Update-EnvCard
}

