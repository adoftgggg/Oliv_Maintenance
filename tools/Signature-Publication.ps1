<#
.SYNOPSIS
    Clé de signature des versions publiées : création, signature d'une version, sauvegarde et reprise de la clé.

.DESCRIPTION
    La clé privée (RSA 3072) est gardée hors du projet, de GitHub et de OneDrive, chiffrée par Windows pour ce compte :
    %LOCALAPPDATA%\Oliv_Publication\cle.bin. La clé publique va dans src\94-mise-a-jour.ps1 ($UpdKeys).
    Sans la clé privée, plus aucune mise à jour n'est acceptée par les postes : en garder une copie sur une clé USB
    (-Sauvegarder), protégée par un mot de passe.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Signature-Publication.ps1 -Creer
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Signature-Publication.ps1 -Sauvegarder E:\cle-publication.txt
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Signature-Publication.ps1 -Reprendre E:\cle-publication.txt
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Signature-Publication.ps1 -Signer 2.0.9 -Empreinte <SHA-256>
#>
[CmdletBinding()]
param([switch]$Creer, [string]$Sauvegarder, [string]$Reprendre, [string]$Signer, [string]$Empreinte, [string]$Dossier = (Join-Path $env:LOCALAPPDATA 'Oliv_Publication'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security
$file = Join-Path $Dossier 'cle.bin'
$salt = [Text.Encoding]::UTF8.GetBytes('Oliv_Maintenance publication')
function Save-PrivateKey([string]$Xml) {
    if (Test-Path -LiteralPath $file) { throw "Une clé existe déjà ($file) : jamais remplacée." }
    [void][IO.Directory]::CreateDirectory($Dossier)
    [IO.File]::WriteAllBytes($file, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($Xml), $salt, 'CurrentUser'))
}
function Read-PrivateKey {
    if (-not (Test-Path -LiteralPath $file)) { throw "Clé de publication absente ($file) : la reprendre depuis sa sauvegarde (-Reprendre)." }
    [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($file), $salt, 'CurrentUser'))
}
# mot de passe -> 64 octets : clé AES puis clé de contrôle
function Get-PasswordKey([byte[]]$Seed) {
    $s = Read-Host 'Mot de passe de la sauvegarde (12 caractères au moins)' -AsSecureString
    $t = [Net.NetworkCredential]::new('', $s).Password
    if ($t.Length -lt 12) { throw 'Mot de passe trop court.' }
    $d = [Security.Cryptography.Rfc2898DeriveBytes]::new($t, $Seed, 600000, [Security.Cryptography.HashAlgorithmName]::SHA256)
    try { , $d.GetBytes(64) } finally { $d.Dispose() }
}
function Convert-AesData([byte[]]$Data, [byte[]]$Key, [byte[]]$Iv, [bool]$Encrypt) {
    $a = [Security.Cryptography.Aes]::Create(); $a.Key = $Key[0..31]; $a.IV = $Iv
    $c = $(if ($Encrypt) { $a.CreateEncryptor() } else { $a.CreateDecryptor() })
    try { , $c.TransformFinalBlock($Data, 0, $Data.Length) } finally { $c.Dispose(); $a.Dispose() }
}
function Get-Mac([byte[]]$Data, [byte[]]$Key) { $h = [Security.Cryptography.HMACSHA256]::new([byte[]]$Key[32..63]); try { [Convert]::ToBase64String($h.ComputeHash($Data)) } finally { $h.Dispose() } }
function Get-PublicKey([string]$Xml) { $r = [Security.Cryptography.RSACryptoServiceProvider]::new(); try { $r.PersistKeyInCsp = $false; $r.FromXmlString($Xml); $r.ToXmlString($false) } finally { $r.Dispose() } }

if ($Creer) {
    $r = [Security.Cryptography.RSACryptoServiceProvider]::new(3072)
    try { $r.PersistKeyInCsp = $false; Save-PrivateKey $r.ToXmlString($true) } finally { $r.Dispose() }
    Get-PublicKey (Read-PrivateKey)
} elseif ($Sauvegarder) {
    if (Test-Path -LiteralPath $Sauvegarder) { throw "Le fichier existe déjà : $Sauvegarder" }
    $seed = [byte[]]::new(32); $g = [Security.Cryptography.RandomNumberGenerator]::Create(); try { $g.GetBytes($seed) } finally { $g.Dispose() }
    $k = Get-PasswordKey $seed; $e = Convert-AesData ([Text.Encoding]::UTF8.GetBytes((Read-PrivateKey))) $k ([byte[]]$seed[0..15]) $true
    [IO.File]::WriteAllLines($Sauvegarder, [string[]]@([Convert]::ToBase64String($seed), [Convert]::ToBase64String($e), (Get-Mac $e $k)))
    Write-Host "Clé sauvegardée dans $Sauvegarder. La garder hors de ce PC, le mot de passe à part."
} elseif ($Reprendre) {
    $l = [IO.File]::ReadAllLines($Reprendre); $seed = [Convert]::FromBase64String($l[0]); $e = [Convert]::FromBase64String($l[1])
    $k = Get-PasswordKey $seed
    if ((Get-Mac $e $k) -cne $l[2]) { throw 'Mot de passe faux ou sauvegarde abîmée.' }
    Save-PrivateKey ([Text.Encoding]::UTF8.GetString((Convert-AesData $e $k ([byte[]]$seed[0..15]) $false)))
    Write-Host 'Clé de publication reprise.'
} elseif ($Signer) {
    if ($Empreinte -notmatch '^[0-9a-fA-F]{64}$') { throw 'Empreinte SHA-256 attendue (64 caractères).' }
    $r = [Security.Cryptography.RSACryptoServiceProvider]::new()
    try { $r.PersistKeyInCsp = $false; $r.FromXmlString((Read-PrivateKey)); [Convert]::ToBase64String($r.SignData([Text.Encoding]::UTF8.GetBytes(('Oliv_Maintenance|{0}|{1}' -f $Signer, $Empreinte.ToLower())), 'SHA256')) } finally { $r.Dispose() }
} else { Get-PublicKey (Read-PrivateKey) }
