# Açık adresteki JPEG'i Instagram hikâyesi olarak paylaşır (resmî Instagram API).
# Anahtar IG_TOKEN ortam değişkeninden okunur; dosyaya yazılmaz, ekrana basılmaz.
param([Parameter(Mandatory)][string]$GorselUrl)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
if (-not $env:IG_TOKEN) { throw 'IG_TOKEN tanımlı değil.' }
# Unified Login: istekler graph.facebook.com üzerinden, hesap kimliğiyle yapılır
$api = 'https://graph.facebook.com/v27.0'
$hesapId = '17841472884829608'   # mutlunun_evleri
$baslik = @{ Authorization = "Bearer $env:IG_TOKEN" }

$hesap = Invoke-RestMethod "$api/$($hesapId)?fields=username" -Headers $baslik
if ($hesap.username -ne 'mutlunun_evleri') { throw "Beklenmeyen hesap: $($hesap.username). Paylaşılmadı." }

$kap = Invoke-RestMethod "$api/$hesapId/media" -Method Post -Headers $baslik -Body @{ image_url = $GorselUrl; media_type = 'STORIES' }

$durum = ''
foreach ($i in 1..10) {
    $durum = (Invoke-RestMethod "$api/$($kap.id)?fields=status_code" -Headers $baslik).status_code
    if ($durum -eq 'FINISHED') { break }
    if ($durum -in 'ERROR', 'EXPIRED') { throw "Instagram görseli işleyemedi: $durum" }
    Start-Sleep -Seconds 30
}
if ($durum -ne 'FINISHED') { throw "Görsel zamanında hazır olmadı: $durum" }

$sonuc = Invoke-RestMethod "$api/$hesapId/media_publish" -Method Post -Headers $baslik -Body @{ creation_id = $kap.id }
Write-Output "Hikâye paylaşıldı. Kimlik: $($sonuc.id)"
