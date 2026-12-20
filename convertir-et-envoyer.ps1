# Convertit chaque MTS en MP4 (desentrelace) et l'envoie IMMEDIATEMENT sur le site
# (bucket Backblaze), puis supprime le fichier temporaire du PC.
# Les MP3 sont envoyes directement depuis le disque dur, sans copie sur le PC.
# Place utilisee sur le PC : une seule video a la fois.
# Par defaut, ce qui existe deja sur le site est IGNORE (rien n'est ecrase).
# Ajoutez -Ecraser pour remplacer ce qui existe deja.
# Relancer le script apres une interruption est sans risque.
#
#   .\convertir-et-envoyer.ps1 -Source "E:\Cours"

param(
    [Parameter(Mandatory = $true)][string]$Source,
    [string]$Remote = "b2",
    [string]$Bucket = "essaicours",
    [int]$Crf = 24,
    [switch]$Gpu,
    [switch]$Qsv,
    [switch]$Ecraser
)

foreach ($outil in @("ffmpeg", "rclone")) {
    if (-not (Get-Command $outil -ErrorAction SilentlyContinue)) {
        Write-Host "$outil est introuvable. Fermez et rouvrez PowerShell, ou installez-le avec winget." -ForegroundColor Red
        exit 1
    }
}

$src = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
$tmpDir = Join-Path $env:TEMP "envoi-site"
New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
$tmp = Join-Path $tmpDir "cours.tmp.mp4"

$fichiers = Get-ChildItem -LiteralPath $src -Recurse -File | Where-Object { $_.Extension -match '^\.(mts|m2ts|mp3)$' }
$total = $fichiers.Count; $i = 0; $envoyes = 0; $ignores = 0; $erreurs = @()
$rcloneOpts = @("--b2-upload-concurrency", "8", "--b2-chunk-size", "64M")

foreach ($f in $fichiers) {
    $i++
    $rel = $f.FullName.Substring($src.Length).TrimStart('\')
    $relNet = $rel -replace '\\', '/'
    $estMp3 = ($f.Extension -ieq '.mp3')
    if (-not $estMp3) { $relNet = [System.IO.Path]::ChangeExtension($relNet, ".mp4") }
    $cible = $Remote + ":" + $Bucket + "/" + $relNet

    if (-not $Ecraser) {
        $existe = & rclone lsf --files-only $cible 2>$null
        if ($existe) { $ignores++; continue }
    }

    Write-Host "[$i/$total] $rel"
    if ($estMp3) {
        & rclone copyto $f.FullName $cible @rcloneOpts
        if ($LASTEXITCODE -eq 0) { $envoyes++ } else { $erreurs += $f.FullName }
        continue
    }

    Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
    $x264 = @("-c:v", "libx264", "-preset", "medium", "-crf", "$Crf", "-pix_fmt", "yuv420p")
    if ($Qsv)     { $video = @("-c:v", "h264_qsv", "-global_quality", "$Crf") }
    elseif ($Gpu) { $video = @("-c:v", "h264_nvenc", "-preset", "p5", "-cq", "$Crf", "-b:v", "0", "-pix_fmt", "yuv420p") }
    else          { $video = $x264 }
    & ffmpeg -nostdin -loglevel error -y -i $f.FullName -vf "bwdif=mode=send_frame" @video -c:a aac -b:a 160k -movflags +faststart -f mp4 $tmp
    if (($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmp)) -and ($Qsv -or $Gpu)) {
        Write-Host "   Echec de l'encodage materiel, nouvel essai avec le processeur..." -ForegroundColor Yellow
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        & ffmpeg -nostdin -loglevel error -y -i $f.FullName -vf "bwdif=mode=send_frame" @x264 -c:a aac -b:a 160k -movflags +faststart -f mp4 $tmp
    }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmp)) { $erreurs += $f.FullName; continue }

    & rclone copyto $tmp $cible @rcloneOpts
    if ($LASTEXITCODE -eq 0) { $envoyes++ } else { $erreurs += $f.FullName }
    Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "Termine : $envoyes envoyes, $ignores deja sur le site (ignores), $($erreurs.Count) en erreur."
if ($erreurs.Count -gt 0) { Write-Host "En erreur :" -ForegroundColor Yellow; $erreurs | ForEach-Object { Write-Host "  $_" } }
Write-Host "N'oubliez pas de mettre a jour le catalogue dans /admin."
