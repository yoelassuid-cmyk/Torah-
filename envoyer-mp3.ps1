# Envoie chaque MP3 dans le MEME dossier que sa video sur le site.
# Les MP3 sont associes aux videos par leur nom :
#   1) meme nom que la video (sans l'extension), ou
#   2) meme nom que le dossier qui contient la video (videos nommees 00015.MTS dans un dossier "cours").
# Sans -Envoyer, le script AFFICHE seulement ce qu'il ferait (rien n'est envoye).
# Avec -Envoyer, il envoie. Ce qui existe deja sur le site est ignore.
#
#   .\envoyer-mp3.ps1 -Videos "D:\Videos" -Mp3 "D:\Audio"
#   .\envoyer-mp3.ps1 -Videos "D:\Videos" -Mp3 "D:\Audio" -Envoyer

param(
    [Parameter(Mandatory = $true)][string]$Videos,
    [Parameter(Mandatory = $true)][string]$Mp3,
    [string]$Remote = "b2",
    [string]$Bucket = "essaicours",
    [switch]$Envoyer
)

if (-not (Get-Command rclone -ErrorAction SilentlyContinue)) { Write-Host "rclone est introuvable." -ForegroundColor Red; exit 1 }
function Norm($s) { ($s -replace '\s+', ' ').Trim().ToLowerInvariant() }

$vid = (Resolve-Path -LiteralPath $Videos).Path.TrimEnd('\')
$aud = (Resolve-Path -LiteralPath $Mp3).Path.TrimEnd('\')

$parNom = @{}; $ambNom = @{}; $parDossier = @{}; $ambDossier = @{}
$videosTrouvees = Get-ChildItem -LiteralPath $vid -Recurse -File | Where-Object { $_.Extension -match '^\.(mts|m2ts|mp4)$' }
foreach ($v in $videosTrouvees) {
    $rel = $v.FullName.Substring($vid.Length).TrimStart('\')
    $dir = Split-Path -Parent $rel
    $k = Norm ([System.IO.Path]::GetFileNameWithoutExtension($v.Name))
    if ($parNom.ContainsKey($k) -and $parNom[$k] -ne $dir) { $ambNom[$k] = $true } else { $parNom[$k] = $dir }
    if ($dir) {
        $kd = Norm (Split-Path -Leaf $dir)
        if ($parDossier.ContainsKey($kd) -and $parDossier[$kd] -ne $dir) { $ambDossier[$kd] = $true } else { $parDossier[$kd] = $dir }
    }
}
Write-Host "Videos analysees : $($videosTrouvees.Count)"

$mp3s = Get-ChildItem -LiteralPath $aud -Recurse -File -Filter *.mp3
$ok = 0; $sans = @(); $ignores = 0; $erreurs = @(); $i = 0
foreach ($f in $mp3s) {
    $i++
    $k = Norm ([System.IO.Path]::GetFileNameWithoutExtension($f.Name))
    $dir = $null; $how = ""
    if ($parNom.ContainsKey($k) -and -not $ambNom.ContainsKey($k)) { $dir = $parNom[$k]; $how = "meme nom" }
    elseif ($parDossier.ContainsKey($k) -and -not $ambDossier.ContainsKey($k)) { $dir = $parDossier[$k]; $how = "nom du dossier" }
    if ($null -eq $dir) { $sans += $f.FullName; continue }

    if ($dir) { $relNet = ($dir -replace '\\', '/') + "/" + $f.Name } else { $relNet = $f.Name }
    $cible = $Remote + ":" + $Bucket + "/" + $relNet
    Write-Host "[$i/$($mp3s.Count)] $($f.Name)  ->  $relNet   ($how)"
    if (-not $Envoyer) { $ok++; continue }

    $existe = & rclone lsf --files-only $cible 2>$null
    if ($existe) { $ignores++; continue }
    & rclone copyto $f.FullName $cible --b2-upload-concurrency 8 --b2-chunk-size 64M
    if ($LASTEXITCODE -eq 0) { $ok++ } else { $erreurs += $f.FullName }
}

Write-Host ""
if ($Envoyer) { Write-Host "Termine : $ok envoyes, $ignores deja sur le site, $($erreurs.Count) en erreur, $($sans.Count) sans video correspondante." }
else { Write-Host "SIMULATION : $ok MP3 associes, $($sans.Count) sans video correspondante. Rien n'a ete envoye. Ajoutez -Envoyer pour envoyer." }
if ($sans.Count -gt 0) { Write-Host "MP3 sans video correspondante (non envoyes) :" -ForegroundColor Yellow; $sans | ForEach-Object { Write-Host "  $_" } }
if ($erreurs.Count -gt 0) { Write-Host "En erreur :" -ForegroundColor Yellow; $erreurs | ForEach-Object { Write-Host "  $_" } }
