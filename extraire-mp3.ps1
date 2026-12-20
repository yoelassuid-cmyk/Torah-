# Extrait le MP3 de chaque MP4 d'un dossier (sous-dossiers inclus).
# Le MP3 est créé à côté du MP4, avec le même nom (le site les associe ainsi).
# Les MP3 déjà existants sont ignorés : on peut relancer sans risque.
#
# Utilisation (PowerShell) :
#   .\extraire-mp3.ps1 -Dossier "D:\Shiurim"
#   .\extraire-mp3.ps1 -Dossier "D:\Shiurim" -Debit 96k

param(
    [Parameter(Mandatory = $true)][string]$Dossier,
    [string]$Debit = "128k"
)

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Write-Host "ffmpeg est introuvable. Installez-le avec :  winget install Gyan.FFmpeg" -ForegroundColor Red
    Write-Host "Puis fermez et rouvrez PowerShell." -ForegroundColor Red
    exit 1
}

$videos = Get-ChildItem -LiteralPath $Dossier -Recurse -File -Filter *.mp4
$total = $videos.Count
$i = 0; $faits = 0; $ignores = 0; $erreurs = @()

foreach ($v in $videos) {
    $i++
    $mp3 = [System.IO.Path]::ChangeExtension($v.FullName, ".mp3")
    if (Test-Path -LiteralPath $mp3) { $ignores++; continue }

    Write-Host "[$i/$total] $($v.Name)"
    # Écrit d'abord dans un fichier temporaire pour ne jamais laisser un MP3 incomplet.
    $tmp = $mp3 + ".tmp.mp3"
    & ffmpeg -nostdin -loglevel error -y -i $v.FullName -vn -map_metadata 0 -c:a libmp3lame -b:a $Debit $tmp
    if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmp)) {
        Move-Item -LiteralPath $tmp -Destination $mp3
        $faits++
    } else {
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        $erreurs += $v.FullName
    }
}

Write-Host ""
Write-Host "Terminé : $faits créés, $ignores déjà existants, $($erreurs.Count) en erreur."
if ($erreurs.Count -gt 0) {
    Write-Host "Fichiers en erreur :" -ForegroundColor Yellow
    $erreurs | ForEach-Object { Write-Host "  $_" }
}
