# ================= cartes Licence, Wi-Fi, hosts, comptes, menu clic droit, variables (ancien onglet Outils)
function New-ToolsCard([string]$Title, [string]$Desc, [int]$Glyph, $Column) {
    $c = New-Card $Title $Desc ([string][char]$Glyph)
    $body = [Windows.Controls.StackPanel]::new(); [void]$c.Body.Children.Add($body)
    [void]$Column.Children.Add($c.Card)
    $body
}
function New-ToolsPage {
    # cartes de l'ancien onglet Outils (jusqu'à la 1.21.49), placées dans l'onglet de leur sujet, sous ses propres cartes
    if ($ToolsUI.Built) { return }
    $ToolsUI.Built = $true
    $ToolsUI.LicBody = New-ToolsCard 'Licence Windows' 'Activation, type de licence et clé d''origine du PC' 0xE8D7 $Ui.PerfLeft
    $ToolsUI.EnvBody = New-ToolsCard 'Variables d''environnement' 'PATH et autres variables, de l''utilisateur et du système' 0xE943 $Ui.PerfRight
    $ToolsUI.AccBody = New-ToolsCard 'Comptes locaux' 'Comptes du PC, administrateurs, activation, mots de passe' 0xE716 $Ui.SecuLeft
    $ToolsUI.WifiBody = New-ToolsCard 'Réseaux Wi-Fi enregistrés' 'Mots de passe des réseaux déjà utilisés sur ce PC' 0xE701 $Ui.NetLeft
    $ToolsUI.HostsBody = New-ToolsCard 'Fichier hosts' 'Noms locaux et sites bloqués à la main' 0xE774 $Ui.NetLeft
    $ToolsUI.CtxBody = New-ToolsCard 'Menu clic droit de l''Explorateur' 'Entrées ajoutées par les logiciels, les applications du Store et Windows (fond de dossier, Bureau)' 0xE8A4 $Ui.PersoRight
    Update-ToolsPage
}
function Update-ToolsPage {
    if (-not $ToolsUI.Built) { return }
    Start-LicRead $null; Start-WifiRead; Update-HostsCard; Start-AccRead; Start-CtxRead; Update-EnvCard
}

