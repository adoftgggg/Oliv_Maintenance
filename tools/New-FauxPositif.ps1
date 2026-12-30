<#
.SYNOPSIS
    Cherche quels antivirus détectent à tort la version publiée, et prépare le signalement à ceux-là seulement.

.DESCRIPTION
    Lancé par la publication. Contrôle que l'exe en ligne est identique à celui de dist\, le fait analyser par VirusTotal
    (environ 70 antivirus), puis écrit une page HTML : un seul e-mail pour tous les éditeurs joignables par e-mail, un bouton
    par éditeur qui n'accepte que son formulaire. Aucune détection : rien à faire, aucune page ouverte.
    Rien n'est envoyé aux éditeurs sans l'auteur : formulaires avec captcha ou compte, e-mail à son nom.
    Clé VirusTotal gratuite, à enregistrer une fois (-Cle) : chiffrée par Windows pour ce compte, hors du projet et de OneDrive
    (%LOCALAPPDATA%\Oliv_Publication\virustotal.bin). Sans clé : liste complète des éditeurs, comme avant.
    Contacts : page officielle de VirusTotal (docs.virustotal.com/docs/false-positive-contacts), relevée le 29/12/2026.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-FauxPositif.ps1 -Cle
    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-FauxPositif.ps1
#>
[CmdletBinding()]
param([string]$OutDir, [switch]$Cle, [switch]$SansOuvrir, [string]$Resultat)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Security, System.Net.Http
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$root = Split-Path -Parent $PSScriptRoot; if (-not $OutDir) { $OutDir = Join-Path (Split-Path -Parent $root) '_revue\faux-positifs' }; $utf8 = [Text.UTF8Encoding]::new($false)
$keyFile = Join-Path $env:LOCALAPPDATA 'Oliv_Publication\virustotal.bin'; $api = 'https://www.virustotal.com/api/v3'

# appel de VirusTotal : { Code ; Data }. Clé dans l'en-tête, jamais affichée ; limite de l'offre gratuite (4 appels par minute) : attente puis nouvel essai
function Invoke-VtApi([string]$Method, [string]$Path, [string]$Key, [string]$File) {
    foreach ($try in 1..4) {
        $c = [Net.Http.HttpClient]::new(); $c.Timeout = [TimeSpan]::FromMinutes(3); $q = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), $api + $Path)
        try {
            [void]$q.Headers.TryAddWithoutValidation('x-apikey', $Key)
            if ($File) { $m = [Net.Http.MultipartFormDataContent]::new(); $m.Add([Net.Http.ByteArrayContent]::new([IO.File]::ReadAllBytes($File)), 'file', [IO.Path]::GetFileName($File)); $q.Content = $m }
            $r = $c.SendAsync($q).GetAwaiter().GetResult(); $code = [int]$r.StatusCode; $body = $r.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        } finally { $q.Dispose(); $c.Dispose() }
        if ($code -eq 429 -and $try -lt 4) { Start-Sleep -Seconds 20; continue }
        $d = $null; try { $d = ConvertFrom-Json $body } catch { $d = $null }
        return @{ Code = $code; Data = $d }
    }
}
# analyse à jour de l'exe : envoyé s'il est inconnu, réanalysé s'il est connu ; attend la fin
function Get-VtResult([string]$File, [string]$Sha, [string]$Key) {
    $r = Invoke-VtApi 'GET' "/files/$Sha" $Key ''
    if ($r.Code -eq 401) { throw 'clé VirusTotal refusée : la redonner avec -Cle.' }
    $r = $(if ($r.Code -eq 404) { Write-Host 'VirusTotal : envoi de l''exe...'; Invoke-VtApi 'POST' '/files' $Key $File } else { Write-Host 'VirusTotal : nouvelle analyse...'; Invoke-VtApi 'POST' "/files/$Sha/analyse" $Key '' })
    $id = "$($r.Data.data.id)"; if (-not $id) { throw "VirusTotal n'a pas accepté l'analyse (code $($r.Code))." }
    $end = [DateTime]::UtcNow.AddMinutes(10)
    while ([DateTime]::UtcNow -lt $end) {
        Start-Sleep -Seconds 20; $a = (Invoke-VtApi 'GET' "/analyses/$id" $Key '').Data.data.attributes
        if ("$($a.status)" -eq 'completed') { return $a.results }
    }
    throw 'VirusTotal n''a pas fini en 10 minutes : relancer plus tard.'
}
# résultats de VirusTotal -> { Total ; Hits (moteurs) ; Found : { Nom ; Contact ; Note ; Detection } ; Other : moteurs sans contact connu }
function Get-FpTarget($Results, $Vendors) {
    $o = @{ Total = 0; Hits = 0; Found = [Collections.Generic.List[object]]::new(); Other = [Collections.Generic.List[string]]::new() }
    $hit = [ordered]@{}
    foreach ($p in $Results.PSObject.Properties) {
        if ("$($p.Value.category)" -in 'malicious', 'suspicious') { $hit[$p.Name] = $(if ($p.Value.result) { "$($p.Value.result)" } else { "$($p.Value.category)" }) }
        if ("$($p.Value.category)" -in 'malicious', 'suspicious', 'undetected', 'harmless') { $o.Total++ }
    }
    $o.Hits = $hit.Count; $seen = @{}
    foreach ($v in $Vendors) {
        $n = @($hit.Keys | Where-Object { $_ -match "^($($v[3]))$" }); if (-not $n.Count) { continue }
        foreach ($x in $n) { $seen[$x] = $true }
        $o.Found.Add(@{ Nom = $v[0]; Contact = $v[1]; Note = $v[2]; Detection = (@($n | ForEach-Object { $hit[$_] } | Select-Object -Unique) -join ', ') })
    }
    foreach ($k in $hit.Keys) { if (-not $seen[$k]) { $o.Other.Add("$k ($($hit[$k]))") } }
    $o
}

if ($Cle) {
    Write-Host 'Page de la clé ouverte dans le navigateur : créer un compte gratuit ou se connecter, puis copier la clé (API key).'
    Start-Process 'https://www.virustotal.com/gui/my-apikey'
    $k = [Net.NetworkCredential]::new('', (Read-Host 'Coller la clé ici, puis Entrée' -AsSecureString)).Password.Trim()
    if ($k -notmatch '^[0-9a-fA-F]{64}$') { throw 'ce n''est pas une clé VirusTotal (64 caractères) : rien d''enregistré.' }
    # fichier d'essai EICAR, connu de VirusTotal : la clé marche ou non
    $r = Invoke-VtApi 'GET' '/files/275a021bbfb6489e54d471899f7db9d1663fc695ec2fe2a2c4538aabf651fd0f' $k ''
    if ($r.Code -ne 200) { throw "clé refusée par VirusTotal (code $($r.Code)) : rien d'enregistré." }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $keyFile))
    [IO.File]::WriteAllBytes($keyFile, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($k), $null, 'CurrentUser'))
    Write-Host 'Clé vérifiée et enregistrée. La recherche se fera seule à chaque publication.'; return
}

$ver = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
$name = "Oliv_Maintenance_$ver.exe"; $exe = Join-Path $root "dist\$name"
$repo = 'https://github.com/adoftgggg/Oliv_Maintenance'; $url = "https://raw.githubusercontent.com/adoftgggg/Oliv_Maintenance/binaires/$name"
$sha = $(if ($Resultat) { '0' * 64 } else { (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash })
# signaler un fichier que personne ne télécharge ne sert à rien : exe en ligne identique exigé
if (-not $Resultat) {
    $tmp = [IO.Path]::GetTempFileName()
    try { (New-Object Net.WebClient).DownloadFile($url, $tmp); if ((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $sha) { throw "l'exe en ligne n'est pas celui de dist\ : publier d'abord la version $ver." } } finally { [IO.File]::Delete($tmp) }
}

# { Nom ; adresse web ou e-mail ; note ; noms de ses moteurs chez VirusTotal }
$vendors = @(
    @('Kaspersky', 'newvirus@kaspersky.com', '', 'Kaspersky'),
    @('Microsoft Defender', 'https://www.microsoft.com/en-us/wdsi/filesubmission', 'Choisir « Software developer », puis « Incorrectly detected ».', 'Microsoft'),
    @('Avast et AVG', 'https://www.avast.com/report-false-positive', '', 'Avast|AVG|Avast-Mobile'),
    @('Norton', 'https://submissions.norton.com/submitsample', '', 'Norton'),
    @('Symantec', 'https://symsubmit.symantec.com', '', 'Symantec|SymantecMobileInsight'),
    @('Bitdefender', 'virus_submission@bitdefender.com', 'Son moteur est aussi utilisé par d''autres antivirus.', 'BitDefender|BitDefenderTheta|BitDefenderFalx|ALYac|Arcabit|GData|MicroWorld-eScan|VIPRE|CTX'),
    @('ESET', 'https://support.eset.com/en/kb141', 'La page explique l''envoi par e-mail.', 'ESET-NOD32'),
    @('Avira', 'https://www.avira.com/en/analysis/submit', '', 'Avira'),
    @('McAfee', 'virus_research@mcafee.com', '', 'McAfee|McAfeeD'),
    @('Malwarebytes', 'https://forums.malwarebytes.com/forum/122-false-positives/', 'Message public sur leur forum (compte nécessaire).', 'Malwarebytes'),
    @('Sophos', 'https://support.sophos.com/support/s/filesubmission', '', 'Sophos'),
    @('Trend Micro', 'https://www.trendmicro.com/en_us/about/legal/detection-reevaluation.html', '', 'TrendMicro|TrendMicro-HouseCall'),
    @('Elastic', 'https://docs.google.com/forms/d/e/1FAIpQLSfKZOPSPcucmgNR9_j316JnG_qYbJBpti5JSsNxQNQtTHjsxw/viewform', '', 'Elastic'),
    @('Kingsoft', 'ti@mingting.cn', '', 'Kingsoft'),
    @('Trapmine', 'fp@trapmine.com', '', 'Trapmine'),
    @('Acronis', 'virustotal-falsepositive@acronis.com', '', 'Acronis'),
    @('AhnLab', 'v3sos@ahnlab.com', '', 'AhnLab-V3'),
    @('Bkav', 'fpreport@bkav.com', '', 'Bkav|Bkav Pro'),
    @('ClamAV', 'https://www.clamav.net/reports/fp', '', 'ClamAV'),
    @('CrowdStrike', 'VTscanner@crowdstrike.com', '', 'CrowdStrike'),
    @('Cynet', 'soc@cynet.com', '', 'Cynet'),
    @('Deep Instinct', 'vt-fps-requests@deepinstinct.com', '', 'DeepInstinct'),
    @('Dr.Web', 'vms@drweb.com', '', 'DrWeb'),
    @('Emsisoft', 'fp@emsisoft.com', '', 'Emsisoft'),
    @('F-Secure / WithSecure', 'https://www.withsecure.com/en/support/contact-support/submit-a-sample', '', 'F-Secure|WithSecure'),
    @('Fortinet', 'https://www.fortiguard.com/faq/classificationdispute', '', 'Fortinet'),
    @('Gridinsoft', 'virus@gridinsoft.com', '', 'GridinSoft'),
    @('Ikarus', 'fp@ikarus.at', '', 'Ikarus'),
    @('K7', 'reportfp@labs.k7computing.com', '', 'K7AntiVirus|K7GW'),
    @('MaxSecure', 'tech@maxpcsecure.com', '', 'MaxSecure'),
    @('Palo Alto', 'vt-pan-false-positive@paloaltonetworks.com', '', 'Paloalto'),
    @('Panda', 'falsepositives@pandasecurity.com', '', 'Panda'),
    @('Rising', 'fp@rising.com.cn', '', 'Rising'),
    @('SentinelOne', 'report@sentinelone.com', '', 'SentinelOne'),
    @('Skyhigh', 'gatewayantimalwarefpsubmission@skyhighsecurity.com', '', 'Skyhigh|McAfee-GW-Edition'),
    @('Tencent', 'TAVfp@tencent.com', '', 'Tencent'),
    @('Trellix', 'datasubmission@trellix.com', '', 'Trellix|TrellixENS|FireEye'),
    @('VirIT', 'virustotal@viritpro.com', '', 'VirIT'),
    @('ZoneAlarm', 'zonealarm_VT_reports@checkpoint.com', '', 'ZoneAlarm'))
# description exacte, y compris ce qui déclenche les alertes : un analyste le verra de toute façon
$text = @"
Hello,

I am the developer of Oliv_Maintenance, a free Windows maintenance tool. Your product detects it as malware: {DETECTION}. I believe this is a false positive and I would like it to be reviewed.

File: $name
Version: $ver
SHA-256: $sha
Download: $url
Full source code: $repo

What may trigger the detection:
- The exe is a small .NET launcher. It writes the application, a PowerShell script embedded in the exe, to C:\ProgramData\Oliv_Maintenance, then runs it with Windows PowerShell (no console window, ExecutionPolicy Bypass).
- It requires administrator rights, because it installs updates and drivers, repairs Windows, cleans temporary files and changes system settings when the user asks for it.
- Its native code (a small .NET DLL, source in the native folder) is stored compressed in the script and loaded in memory.
- It can change Microsoft Defender settings (unwanted app blocking, network protection, controlled folder access) and allow or restore a detected file, only when the user asks for it. It never turns off real-time protection.
- It can start with Windows through a scheduled task. The user can turn this off in the settings.
- It downloads software and drivers from vendor servers (Microsoft, HP, Dell, Lenovo, NVIDIA, AMD), winget and GitHub.
- It sends its version number to count active PCs (can be turned off) and, only when the user clicks Send, an error report. Both go to a Cloudflare Worker (oliv-rapports.oliv-maintenance.workers.dev).
- On Windows 10, at the user's request, it can set the registry values that let Microsoft's installer upgrade an unsupported PC to Windows 11.

It contains no miner, no advertising and no hidden remote control. The exe is not code-signed yet.

Thank you for your help.
"@
$key = ''; if (-not $Resultat -and (Test-Path -LiteralPath $keyFile)) { $key = [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($keyFile), $null, 'CurrentUser')) }
$res = $null; if ($Resultat) { $res = ConvertFrom-Json ([IO.File]::ReadAllText($Resultat)) } elseif ($key) { $res = Get-VtResult $exe $sha $key }
$fp = $(if ($res) { Get-FpTarget $res $vendors } else { $null })
if ($fp -and -not $fp.Total) { throw 'VirusTotal n''a donné aucun résultat : relancer plus tard.' }
if ($fp -and -not $fp.Found.Count -and -not $fp.Other.Count) { Write-Host "Aucun des $($fp.Total) antivirus de VirusTotal ne détecte la version $ver : rien à signaler."; return }

$enc = { param($t) [Net.WebUtility]::HtmlEncode($t) }
$row = { param($n, $to, $note, $det)
    '<li data-n="{0}"><label><input type="checkbox"> <b>{0}</b></label><span class="n">{1}</span><button type="button" data-to="{2}" data-det="{3}">{4}</button></li>' -f (& $enc $n), (& $enc (@($det, $note | Where-Object { $_ }) -join ' · ')), (& $enc $to), (& $enc $det), $(if ($to -match '^https?:') { 'Copier et ouvrir' } else { 'Écrire l''e-mail' }) }
$found = @(if ($fp) { $fp.Found }); $mail = @($found | Where-Object { $_.Contact -notmatch '^https?:' }); $web = @($found | Where-Object { $_.Contact -match '^https?:' })
$b = [Text.StringBuilder]::new()
if (-not $fp) { [void]$b.Append('<p><b>VirusTotal non interrogé</b> : aucune clé enregistrée. Signaler seulement aux éditeurs qui détectent le fichier.</p>') }
else { [void]$b.Append(('<p class="s">Détecté par {0} antivirus sur {1}.</p>' -f $fp.Hits, $fp.Total)) }
if ($mail.Count) {
    [void]$b.Append(('<h2>Par e-mail : un seul envoi</h2><p>{0}</p><p><button type="button" id="gm" data-to="{1}" data-det="{2}">Ouvrir l''e-mail dans Gmail</button> <span class="n">Destinataires, objet et texte déjà remplis : il reste à cliquer sur Envoyer.</span></p>' -f
        (& $enc (@($mail | ForEach-Object { "$($_.Nom) ($($_.Detection))" }) -join ', ')), (& $enc (@($mail | ForEach-Object { $_.Contact } | Select-Object -Unique) -join ',')), (& $enc (@($mail | ForEach-Object { "$($_.Nom): $($_.Detection)" }) -join '; '))))
}
if ($web.Count) { [void]$b.Append(('<h2>Par formulaire</h2><p>Le texte est copié, il reste à le coller.</p><ul>{0}</ul>' -f (@($web | ForEach-Object { & $row $_.Nom $_.Contact $_.Note $_.Detection }) -join "`n"))) }
if ($fp -and $fp.Other.Count) { [void]$b.Append(('<h2>Sans contact connu</h2><p>{0}</p>' -f (& $enc ($fp.Other -join ', ')))) }
$names = @($found | ForEach-Object { $_.Nom }); $rest = @($vendors | Where-Object { $_[0] -notin $names })
[void]$b.Append(('<details{0}><summary>{1}</summary><p>Un antivirus installé sur un PC peut réagir alors que VirusTotal ne signale rien. Nom de la détection : <input type="text" id="d" aria-label="Nom de la détection"></p><ul>{2}</ul></details>' -f $(if ($fp) { '' } else { ' open' }), $(if ($fp) { 'Signaler à un autre antivirus' } else { 'Tous les éditeurs' }), (@($rest | ForEach-Object { & $row $_[0] $_[1] $_[2] '' }) -join "`n")))
$html = @'
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Faux positif - Oliv_Maintenance __VER__</title><style>
:root{color-scheme:light dark;--b:light-dark(#fff,#1b1d22);--p:light-dark(#f3f5f9,#25282f);--l:light-dark(#d5dae3,#3a3f49);--m:light-dark(#5a6270,#a5adba);--a:light-dark(#2059d6,#7ea6ff)}
body{font:15px/1.5 "Segoe UI",sans-serif;background:var(--b);max-width:900px;margin:0 auto;padding:28px 20px 60px}h1{font-size:24px;margin:0 0 4px}h2{font-size:18px;margin:30px 0 8px}p{margin:6px 0}.s{font-size:18px}.n{color:var(--m);font-size:13px;flex:1}a{color:var(--a)}
ul{list-style:none;padding:0;margin:0}li{display:flex;gap:14px;align-items:center;padding:10px 0;border-bottom:1px solid var(--l)}label{min-width:190px}li.ok b{opacity:.55}button{font:inherit;padding:6px 12px;border:1px solid var(--l);border-radius:8px;background:var(--p);color:inherit;cursor:pointer}#gm{border-color:var(--a);color:var(--a);font-weight:600}
textarea{width:100%;height:330px;box-sizing:border-box;font:13px/1.45 Consolas,monospace;padding:12px;border:1px solid var(--l);border-radius:8px;background:var(--p);color:inherit}input[type=text]{font:inherit;padding:6px 10px;width:min(360px,100%);box-sizing:border-box;border:1px solid var(--l);border-radius:8px;background:var(--p);color:inherit}details{margin-top:30px}summary{cursor:pointer;font-size:18px}
@media(max-width:640px){li{flex-wrap:wrap}.n{flex-basis:100%;order:3}}
</style></head><body><h1>Faux positifs : version __VER__</h1>
<p><a href="https://www.virustotal.com/gui/file/__SHA__">Rapport de VirusTotal</a> · <a href="__URL__">Télécharger l'exe</a> (certains formulaires le demandent)</p>
__BODY__
<h2>Texte envoyé</h2><textarea id="t" readonly aria-label="Texte envoyé">__TEXT__</textarea>
<script>
const t=document.getElementById('t'),d=document.getElementById('d'),src=t.value,k='fp-__VER__',sujet='False positive report: __NAME__';let s={};try{s=JSON.parse(localStorage[k]||'{}')}catch(e){}
const mettre=n=>{t.value=src.replace('{DETECTION}',()=>n||d.value.trim()||'see VirusTotal report')};mettre('');d.oninput=()=>mettre('');
const mail=(champ,to)=>window.open('https://mail.google.com/mail/?view=cm&fs=1&'+champ+'='+encodeURIComponent(to)+'&su='+encodeURIComponent(sujet)+'&body='+encodeURIComponent(t.value),'_blank','noopener');
document.querySelectorAll('li').forEach(li=>{const c=li.querySelector('input'),b=li.querySelector('button'),n=li.dataset.n,f=()=>li.classList.toggle('ok',c.checked);c.checked=!!s[n];f();
c.onchange=()=>{s[n]=c.checked;try{localStorage[k]=JSON.stringify(s)}catch(e){}f()};
b.onclick=()=>{mettre(b.dataset.det);if(!b.dataset.to.startsWith('http')){mail('to',b.dataset.to);return}t.select();document.execCommand('copy');const o=b.textContent;b.textContent='Texte copié';setTimeout(()=>b.textContent=o,2000);window.open(b.dataset.to,'_blank','noopener')}});
const g=document.getElementById('gm');if(g)g.onclick=()=>{mettre(g.dataset.det);mail('bcc',g.dataset.to)};
</script></body></html>
'@
$html = $html.Replace('__BODY__', "$b").Replace('__TEXT__', (& $enc $text)).Replace('__VER__', $ver).Replace('__URL__', $url).Replace('__SHA__', $sha).Replace('__NAME__', $name)
[void][IO.Directory]::CreateDirectory($OutDir); $out = Join-Path $OutDir "faux-positif-$ver.html"
[IO.File]::WriteAllText($out, $html, $utf8)
if ($fp) { Write-Host "Détecté par $($fp.Hits) antivirus sur $($fp.Total) : $(@(@($names) + @($fp.Other) | Where-Object { $_ }) -join ', ')." } else { Write-Host 'VirusTotal non interrogé : enregistrer une clé gratuite une fois avec -Cle.' }
Write-Host "Signalement prêt : $out"
if ($fp -and -not $SansOuvrir) { Start-Process $out }
