# Convertit les videos MTS (camera AVCHD) en MP4 pour le site, en gardant
# EXACTEMENT les memes dossiers et les memes noms que sur le disque dur.
# Les MP3 sont copies tels quels, au meme endroit, avec le meme nom.
# Le script peut etre arrete et relance : ce qui est deja fait est ignore.
#
# Utilisation (PowerShell) :
#   .\convertir-mts.ps1 -Source "E:\Cours" -Dest "D:\Pret-pour-site"
#   .\convertir-mts.ps1 -Source "E:\Cours" -Dest "D:\Pret-pour-site" -Gpu     (carte Nvidia, plus rapide)
#
# Qualite : resolution d'origine conservee (1080), video desentrelacee
# (supprime les lignes pendant les mouvements). -Crf : plus petit = meilleure qualite
# et fichiers plus gros (defaut 22).

param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Dest,
    [int]$Crf = 22,
    [switch]$Gpu
)

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Write-Host "ffmpeg est introuvable. Installez-le avec :  winget install Gyan.FFmpeg" -ForegroundColor Red
    Write-Host "Puis fermez et rouvrez PowerShell." -ForegroundColor Red
    exit 1
}

$src = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
$dst = (Resolve-Path -LiteralPath $Dest).Path.TrimEnd('\')

$fichiers = Get-ChildItem -LiteralPath $src -Recurse -File | Where-Object { $_.Extension -match '^\.(mts|m2ts|mp3)$' }
$total = $fichiers.Count; $i = 0; $faits = 0; $ignores = 0; $erreurs = @()

foreach ($f in $fichiers) {
    $i++
    $rel = $f.FullName.Substring($src.Length).TrimStart('\')
    $sortie = Join-Path $dst $rel
    $dossier = Split-Path -Parent $sortie
    New-Item -ItemType Directory -Force -Path $dossier | Out-Null

    if ($f.Extension -ieq '.mp3') {
        if (-not (Test-Path -LiteralPath $sortie)) { Copy-Item -LiteralPath $f.FullName -Destination $sortie; $faits++ } else { $ignores++ }
        continue
    }

    $mp4 = [System.IO.Path]::ChangeExtension($sortie, ".mp4")
    if (Test-Path -LiteralPath $mp4) { $ignores++; continue }

    Write-Host "[$i/$total] $rel"
    $tmp = $mp4 + ".tmp.mp4"
    if ($Gpu) { $video = @("-c:v", "h264_nvenc", "-preset", "p5", "-cq", "$Crf", "-b:v", "0") }
    else      { $video = @("-c:v", "libx264", "-preset", "medium", "-crf", "$Crf") }
    & ffmpeg -nostdin -loglevel error -y -i $f.FullName -vf "bwdif=mode=send_frame" @video -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart -f mp4 $tmp
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmp)) {
        Move-Item -LiteralPath $tmp -Destination $mp4
        $faits++
    } else {
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        $erreurs += $f.FullName
    }
}

Write-Host ""
Write-Host "Termine : $faits traites, $ignores deja faits, $($erreurs.Count) en erreur."
if ($erreurs.Count -gt 0) { Write-Host "En erreur :" -ForegroundColor Yellow; $erreurs | ForEach-Object { Write-Host "  $_" } }
