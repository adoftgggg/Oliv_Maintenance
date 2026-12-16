<#
.SYNOPSIS
    Fonctions destructives de l'application exécutées pour de vrai, en administrateur, sur des cibles piégées (Windows
    Sandbox seulement). Chargé par tools\Test-Sandbox.ps1 (fonctions Write-Result, Test-Group, Import-SrcFunction).

.DESCRIPTION
    Chaque essai prépare un dossier « témoin » qui ne doit jamais être touché, une cible piégée (jonction, lien
    symbolique, lien physique, chemin vide, racine, dossier protégé) puis appelle la fonction de l'application et vérifie
    que seule la cible attendue a disparu.
#>
if (Test-Group 'Destructif') {
    $t = Join-Path $env:SystemDrive ('olivm-d-' + [guid]::NewGuid().ToString('N'))
    $temoin = Join-Path $env:SystemDrive 'olivm-temoin'
    function New-Temoin { if (Test-Path $temoin) { cmd /c rmdir /s /q $temoin }; [void][IO.Directory]::CreateDirectory("$temoin\sous"); foreach ($k in 1..5) { [IO.File]::WriteAllText("$temoin\sous\f$k.txt", 'garder') } }
    function Test-Temoin { (Get-ChildItem $temoin -Recurse -File -ErrorAction SilentlyContinue).Count -eq 5 }
    try {
        # 1. SafeFs.Remove : dossier contenant une jonction, un lien symbolique et un lien physique vers le témoin
        New-Temoin; [void][IO.Directory]::CreateDirectory("$t\cible\x"); [IO.File]::WriteAllText("$t\cible\x\a.tmp", 'x')
        cmd /c mklink /J "$t\cible\jonction" $temoin | Out-Null
        cmd /c mklink /D "$t\cible\lien" $temoin | Out-Null
        cmd /c mklink /H "$t\cible\physique.txt" "$temoin\sous\f1.txt" | Out-Null
        $c = [_OlivM.SafeFs]::Remove("$t\cible", $t, $false)
        Write-Result 'B réel : SafeFs.Remove, liens retirés sans suivre leur cible' ((Test-Temoin) -and -not (Test-Path "$t\cible")) ('supprimés {0}, restants {1}, refusés {2} ; témoin {3} fichiers' -f $c[0], $c[1], $c[2], (Get-ChildItem $temoin -Recurse -File).Count)
        # 2. SafeFs.Remove sur des emplacements protégés, en administrateur : refus avant toute ouverture
        foreach ($x in @('', "$env:SystemDrive\", $env:windir, $env:ProgramFiles, $env:ProgramData, "$env:ProgramData\Oliv_Maintenance", $env:USERPROFILE, "$env:USERPROFILE\Documents", "$env:USERPROFILE\AppData\Local", (Split-Path $env:USERPROFILE))) {
            $e = $null; try { [void][_OlivM.SafeFs]::Remove($x, (Split-Path $x -ErrorAction SilentlyContinue), $true) } catch { $e = $_.Exception }
            Write-Result "B réel : SafeFs.Remove refusé « $x »" ([bool]$e -and (Test-Path $env:windir)) "$(if ($e) { $e.InnerException.Message } else { 'ACCEPTÉ' })"
        }
        # 3. analyseur d'espace : élément dont le parent est devenu une jonction vers le témoin après l'analyse
        Import-SrcFunction 'Test-TreeProtected', 'Get-TreeDeleteRefusal'
        New-Temoin; [void][IO.Directory]::CreateDirectory("$t\an\sous"); $item = @{ Path = "$t\an\sous"; Other = $false }
        [IO.Directory]::Delete("$t\an", $true); cmd /c mklink /J "$t\an" $temoin | Out-Null
        $why = Get-TreeDeleteRefusal $item
        Write-Result 'X-01 réel : parent remplacé par une jonction, suppression refusée' ([bool]$why -and (Test-Temoin)) "$why"
        # 4. file d'impression : valeur de registre détournée vers le témoin, dossier par défaut retenu
        Import-SrcFunction 'Get-SpoolDir'
        Write-Result 'X-07 réel : dossier d''impression détourné ignoré' ((Get-SpoolDir $temoin "$env:windir\System32\spool\PRINTERS") -eq "$env:windir\System32\spool\PRINTERS") ''
        # 5. clé de registre : suppression réelle d'une clé de test, refus des clés système
        Import-SrcFunction 'Test-RegKeyDeletable', 'Open-RegKey', 'Remove-RegKey'
        $k = 'HKCU\Software\OlivmTest\Sous\Cle'; [void](New-Item -Path 'HKCU:\Software\OlivmTest\Sous\Cle' -Force)
        $e = $null; try { Remove-RegKey 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run' } catch { $e = $_ }
        Write-Result 'X-05 réel : clé Run refusée' ([bool]$e -and (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run')) "$e"
        try { Remove-RegKey $k; $ok = -not (Test-Path 'HKCU:\Software\OlivmTest\Sous\Cle') } catch { $ok = $false; $e = $_ }
        Write-Result 'X-05 réel : clé de test supprimée' $ok "$(if (-not $ok) { $e })"
        Remove-Item 'HKCU:\Software\OlivmTest' -Recurse -Force -ErrorAction SilentlyContinue
        # 6. fermeture : enfant msiexec épargné, enfant ordinaire arrêté
        Import-SrcFunction 'Get-ExitKillList'
        $p1 = Start-Process cmd.exe -ArgumentList '/c', 'ping -n 60 127.0.0.1 >nul' -WindowStyle Hidden -PassThru
        $all = @(Get-CimInstance Win32_Process | ForEach-Object { @{ Id = [int]$_.ProcessId; Parent = [int]$_.ParentProcessId; Name = "$($_.Name)" } })
        $kl = @(Get-ExitKillList $PID $all @())
        Write-Result 'X-04 réel : enfant ordinaire listé pour arrêt' ([bool]@($kl | Where-Object { $_.Id -eq $p1.Id -and -not $_.Spared }).Count) ''
        try { $p1.Kill() } catch { $null = $_ }
    } finally {
        cmd /c rmdir /s /q $t 2>$null
        cmd /c rmdir /s /q $temoin 2>$null
    }
}
