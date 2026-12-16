# ---------- Onglet Outils : licence Windows, réseaux Wi-Fi enregistrés, fichier hosts, menu clic droit de l'Explorateur,
# variables d'environnement. Cartes construites à la 1re ouverture de l'onglet ; lectures longues en tâche de fond.
$ToolsUI = @{ Built = $false }
$HostsFile = Join-Path $env:windir 'System32\drivers\etc\hosts'
# copie unique du fichier hosts des versions précédentes : plus écrite ni relue (remplacée par les versions datées de
# hosts-sauvegardes), fichier existant conservé, y compris à la réinitialisation (règle des sauvegardes)
$HostsBackup = Join-Path (Get-LogPath 'Etat') 'hosts.sauvegarde'
$HostsBakDir = Join-Path (Get-LogPath 'Etat') 'hosts-sauvegardes'
$HostsMarkA = '# >>> Oliv_Maintenance : blocage pubs et traqueurs'
$HostsMarkB = '# <<< Oliv_Maintenance'


# saisie : champs @(@{ L = libellé; V = valeur; M = multiligne; H = hauteur }) ; renvoie les valeurs, ou $null si annulé
function Read-ToolInput([string]$Message, [object[]]$Fields, [string]$OkText = 'Enregistrer', [int]$Width = 640) {
    $sp = [Windows.Controls.StackPanel]::new(); $boxes = @()
    foreach ($f in $Fields) {
        if ($f.L) { $l = New-Text $f.L 'Muted'; $l.Margin = New-Thickness 0 6 0 4; [void]$sp.Children.Add($l) }
        $tb = New-ToolTextBox "$($f.V)" ([bool]$f.M) ([double]$f.H); if ($f.RO) { $tb.IsReadOnly = $true; $tb.Opacity = 0.7 }
        [void]$sp.Children.Add($tb); $boxes += $tb
    }
    $first = @($boxes | Where-Object { -not $_.IsReadOnly })[0]
    $v = Show-Dialog $Message 'Question' @(@{ T = 'Annuler'; V = 'no'; C = $true }, @{ T = $OkText; V = 'ok'; K = 'OkBtn' }) $null $null $Width $sp { param($d, $bp) $d.Tag = $first; foreach ($c in $bp.Children) { $c.IsDefault = $c.Name -eq 'OkBtn' } }
    if ($v -ne 'ok') { return $null }
    , @($boxes | ForEach-Object { $_.Text })
}

