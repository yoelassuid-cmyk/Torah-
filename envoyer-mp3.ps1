# Envoie chaque MP3 dans le MEME dossier (categorie) que sa video sur le site.
# Association par le nom, meme approximatif : ponctuation, majuscules, mots en plus
# ou en moins sont toleres. Deux noms qui different par une lettre ou un numero
# (ex. "cours a" et "cours b") ne sont JAMAIS associes.
# Sans -Envoyer : SIMULATION (rien n'est envoye). Avec -Envoyer : envoi.
# Ce qui existe deja sur le site est ignore.
#
#   .\envoyer-mp3.ps1 -Videos "D:\Videos" -Mp3 "D:\Audio"
#   .\envoyer-mp3.ps1 -Videos "D:\Videos" -Mp3 "D:\Audio" -Envoyer
# -Seuil : 0.6 par defaut (plus haut = plus strict, plus bas = plus permissif)

param(
    [Parameter(Mandatory = $true)][string]$Videos,
    [Parameter(Mandatory = $true)][string]$Mp3,
    [string]$Remote = "b2",
    [string]$Bucket = "essaicours",
    [double]$Seuil = 0.6,
    [switch]$Envoyer
)

if (-not (Get-Command rclone -ErrorAction SilentlyContinue)) { Write-Host "rclone est introuvable." -ForegroundColor Red; exit 1 }

function Tokens([string]$s) {
    $t = ($s.ToLowerInvariant() -replace '[^\p{L}\p{Nd}]+', ' ').Trim()
    if (-not $t) { return [string[]]@() }
    return [string[]]@($t -split ' ' | Select-Object -Unique)
}
function Score([string[]]$a, [string[]]$b) {
    if ($a.Count -eq 0 -or $b.Count -eq 0) { return 0.0 }
    $sa = (@($a | Where-Object { $_.Length -le 2 -or $_ -match '^\d+$' } | Sort-Object) -join '|')
    $sb = (@($b | Where-Object { $_.Length -le 2 -or $_ -match '^\d+$' } | Sort-Object) -join '|')
    if ($sa -ne $sb) { return 0.0 }
    $inter = @($a | Where-Object { $b -contains $_ }).Count
    $union = $a.Count + $b.Count - $inter
    if ($union -eq 0) { return 0.0 }
    return [double]($inter / $union)
}

$vid = (Resolve-Path -LiteralPath $Videos).Path.TrimEnd('\')
$aud = (Resolve-Path -LiteralPath $Mp3).Path.TrimEnd('\')

$cands = New-Object System.Collections.ArrayList
$vus = @{}
$videosTrouvees = Get-ChildItem -LiteralPath $vid -Recurse -File | Where-Object { $_.Extension -match '^\.(mts|m2ts|mp4)$' }
foreach ($v in $videosTrouvees) {
    $rel = $v.FullName.Substring($vid.Length).TrimStart('\')
    $dir = Split-Path -Parent $rel
    $labels = @([System.IO.Path]::GetFileNameWithoutExtension($v.Name))
    if ($dir) { $labels += (Split-Path -Leaf $dir) }
    foreach ($label in $labels) {
        $key = $dir + "|" + $label
        if ($vus.ContainsKey($key)) { continue }
        $vus[$key] = $true
        [void]$cands.Add([pscustomobject]@{ Tokens = (Tokens $label); Dir = $dir; Label = $label })
    }
}
Write-Host "Videos analysees : $($videosTrouvees.Count)"

$mp3s = Get-ChildItem -LiteralPath $aud -Recurse -File -Filter *.mp3
$ok = 0; $sans = @(); $ambigus = @(); $ignores = 0; $erreurs = @(); $i = 0
foreach ($f in $mp3s) {
    $i++
    $tm = Tokens ([System.IO.Path]::GetFileNameWithoutExtension($f.Name))
    $scored = @($cands | ForEach-Object { [pscustomobject]@{ S = (Score $tm $_.Tokens); Dir = $_.Dir; Label = $_.Label } } | Where-Object { $_.S -ge $Seuil } | Sort-Object S -Descending)
    if ($scored.Count -eq 0) { $sans += $f.FullName; continue }
    $best = $scored[0].S
    $dirs = @($scored | Where-Object { $_.S -ge ($best - 0.05) } | ForEach-Object { $_.Dir } | Select-Object -Unique)
    if ($dirs.Count -gt 1) { $ambigus += $f.FullName; continue }
    $dir = $dirs[0]
    if ($best -ge 0.999) { $how = "meme nom" } else { $how = "approx. " + [math]::Round($best, 2) + " : " + $scored[0].Label }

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
if ($Envoyer) { Write-Host "Termine : $ok envoyes, $ignores deja sur le site, $($erreurs.Count) en erreur, $($sans.Count) sans video, $($ambigus.Count) ambigus." }
else { Write-Host "SIMULATION : $ok MP3 associes, $($sans.Count) sans video, $($ambigus.Count) ambigus. Rien n'a ete envoye. Ajoutez -Envoyer pour envoyer." }
if ($sans.Count -gt 0) { Write-Host "MP3 sans video correspondante (non envoyes) :" -ForegroundColor Yellow; $sans | ForEach-Object { Write-Host "  $_" } }
if ($ambigus.Count -gt 0) { Write-Host "MP3 ambigus, plusieurs categories possibles (non envoyes) :" -ForegroundColor Yellow; $ambigus | ForEach-Object { Write-Host "  $_" } }
if ($erreurs.Count -gt 0) { Write-Host "En erreur :" -ForegroundColor Yellow; $erreurs | ForEach-Object { Write-Host "  $_" } }
