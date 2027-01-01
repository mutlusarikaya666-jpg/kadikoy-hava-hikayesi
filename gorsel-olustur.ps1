# Kadıköy günlük hava durumu hikâyesi (1080x1920 JPEG). Veri: MET Norway (CC BY 4.0)
param(
    [string]$Cikti = 'hikaye.jpg',
    [string]$Tarih = ''   # yyyy-MM-dd; boşsa bugün (Türkiye saati)
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
Add-Type -AssemblyName System.Drawing
$tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR')
$inv = [Globalization.CultureInfo]::InvariantCulture

if ($Tarih) { $gun = [datetime]::ParseExact($Tarih, 'yyyy-MM-dd', $inv) }
else { $gun = [datetime]::UtcNow.AddHours(3).Date }

# --- Veri ---
$yanit = Invoke-RestMethod 'https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=40.99&lon=29.03' -UserAgent 'daily-weather-image/1.0'
$saatler = @(foreach ($s in $yanit.properties.timeseries) {
    $utc = [DateTimeOffset]::Parse([string]$s.time, $inv, [Globalization.DateTimeStyles]::AssumeUniversal)
    $yerel = $utc.UtcDateTime.AddHours(3)
    if ($yerel.Date -eq $gun -and $yerel.Hour -ge 8 -and $s.data.next_1_hours) {
        [pscustomobject]@{
            Saat   = $yerel.Hour
            Derece = [double]$s.data.instant.details.air_temperature
            Ruzgar = [double]$s.data.instant.details.wind_speed * 3.6
            Nem    = [double]$s.data.instant.details.relative_humidity
            Yagis  = [double]$s.data.next_1_hours.details.precipitation_amount
            Kod    = [string]$s.data.next_1_hours.summary.symbol_code
        }
    }
})
if ($saatler.Count -lt 5) { throw "Bu tarih için yeterli saatlik veri yok: $($gun.ToString('yyyy-MM-dd'))" }

function Get-Derece($d) { [int][Math]::Round($d, [MidpointRounding]::AwayFromZero) }
function Get-Tur([string]$k) {
    if ($k -match 'thunder') { 'firtina' } elseif ($k -match 'sleet') { 'karlayagmur' }
    elseif ($k -match 'snow') { 'kar' } elseif ($k -match 'rain') { 'yagmur' }
    elseif ($k -match 'fog') { 'sis' } elseif ($k -match '^(clearsky|fair)') { 'acik' }
    elseif ($k -match 'partlycloudy') { 'parcali' } else { 'bulutlu' }
}
$adlar = @{ firtina='Gök gürültülü'; karlayagmur='Karla karışık yağmur'; kar='Karlı'; yagmur='Yağmurlu'
            sis='Sisli'; acik='Açık'; parcali='Parçalı bulutlu'; bulutlu='Bulutlu' }

$enYuksek = Get-Derece ($saatler | Measure-Object Derece -Maximum).Maximum
$enDusuk  = Get-Derece ($saatler | Measure-Object Derece -Minimum).Minimum
$ruzgar   = Get-Derece ($saatler | Measure-Object Ruzgar -Maximum).Maximum
$nem      = Get-Derece ($saatler | Measure-Object Nem -Average).Average
$yagis    = ($saatler | Measure-Object Yagis -Sum).Sum
# Günün ana durumu: gündüz saatlerinde en sık görülen hava
$gunduz = @($saatler | Where-Object { $_.Saat -le 19 }); if (-not $gunduz.Count) { $gunduz = $saatler }
$anaTur = ($gunduz | Group-Object { Get-Tur $_.Kod } | Sort-Object Count -Descending | Select-Object -First 1).Name

# Havaya göre not seçimi (metinler notlar.json içinde, her gün sıradaki kullanılır)
$turler = @($saatler | ForEach-Object { Get-Tur $_.Kod })
if ($turler -contains 'firtina') { $durum = 'firtina' }
elseif ($turler -match '^kar') { $durum = 'kar' }
elseif ($yagis -ge 1 -or $anaTur -eq 'yagmur') { $durum = 'yagmur' }
elseif ($anaTur -eq 'sis') { $durum = 'sis' }
elseif ($enYuksek -le 8) { $durum = 'soguk' }
elseif ($ruzgar -ge 35) { $durum = 'ruzgarli' }
elseif ($enYuksek -ge 30) { $durum = 'sicak' }
elseif ($anaTur -in 'acik','parcali' -and $enYuksek -ge 14) { $durum = if ($ruzgar -lt 15) { 'sakin' } else { 'guzel' } }
else { $durum = 'serin' }
$notlar = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'notlar.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
$sira = [int]($gun - [datetime]'2027-01-01').TotalDays
$oneriler = @($notlar.oneriler.$durum)
$grup = if ($durum -in 'firtina','kar','yagmur','sis','soguk') { 'iceride' } else { 'disarida' }
$cagrilar = @($notlar.cagrilar.$grup)
# Güzel havaya özel çağrılar yalnızca güzel günlerde kullanılır
if ($durum -notin 'sakin','guzel') { $cagrilar = @($cagrilar | Where-Object { $_ -notmatch 'güzel' }) }
$oneri = $oneriler[$sira % $oneriler.Count]
$cagri = $cagrilar[$sira % $cagrilar.Count]

# --- Çizim ---
$bmp = New-Object System.Drawing.Bitmap 1080, 1920
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
$g.Clear([System.Drawing.Color]::Black)
function New-Firca([string]$h) { New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml($h)) }
$koyu = New-Firca '#211C14'; $soluk = New-Firca '#6E6250'; $krem = New-Firca '#FBF5E6'; $altin = New-Firca '#CDAA69'
$orta = New-Object System.Drawing.StringFormat; $orta.Alignment = 'Center'; $orta.LineAlignment = 'Center'

function Write-Yazi([string]$m, [single]$x, [single]$y, [single]$gen, [single]$boy, $firca, [string]$stil = 'Regular') {
    # Sığmayan metni küçülterek verilen genişliğe ortalar
    do {
        $f = New-Object System.Drawing.Font 'Segoe UI', $boy, ([System.Drawing.FontStyle]$stil), ([System.Drawing.GraphicsUnit]::Pixel)
        $en = $g.MeasureString($m, $f).Width
        if ($en -gt $gen) { $f.Dispose(); $boy -= 2 }
    } while ($en -gt $gen)
    $g.DrawString($m, $f, $firca, $x, $y, $orta); $f.Dispose()
}
function Add-Bulut($cx, $cy, $s, [string]$renk) {
    $b = New-Firca $renk
    $g.FillEllipse($b, $cx-0.48*$s, $cy-0.10*$s, 0.40*$s, 0.36*$s)
    $g.FillEllipse($b, $cx-0.28*$s, $cy-0.32*$s, 0.48*$s, 0.48*$s)
    $g.FillEllipse($b, $cx+0.06*$s, $cy-0.16*$s, 0.42*$s, 0.42*$s)
    $g.FillRectangle($b, $cx-0.28*$s, $cy+0.02*$s, 0.55*$s, 0.24*$s)
    $b.Dispose()
}
function Add-Gunes($cx, $cy, $s, [bool]$gece) {
    if ($gece) {
        $yol = New-Object System.Drawing.Drawing2D.GraphicsPath
        $yol.AddEllipse([single]($cx-0.3*$s), [single]($cy-0.3*$s), [single](0.6*$s), [single](0.6*$s))
        $alan = New-Object System.Drawing.Region $yol
        $kes = New-Object System.Drawing.Drawing2D.GraphicsPath
        $kes.AddEllipse([single]($cx-0.08*$s), [single]($cy-0.38*$s), [single](0.52*$s), [single](0.52*$s))
        $alan.Exclude($kes); $b = New-Firca '#8C86B0'; $g.FillRegion($b, $alan); return
    }
    $b = New-Firca '#E9A32B'
    $g.FillEllipse($b, $cx-0.24*$s, $cy-0.24*$s, 0.48*$s, 0.48*$s)
    $k = New-Object System.Drawing.Pen ([System.Drawing.ColorTranslator]::FromHtml('#E9A32B')), (0.055*$s)
    $k.StartCap = 'Round'; $k.EndCap = 'Round'
    foreach ($i in 0..7) {
        $a = $i * [Math]::PI / 4
        $g.DrawLine($k, [single]($cx+0.33*$s*[Math]::Cos($a)), [single]($cy+0.33*$s*[Math]::Sin($a)),
                        [single]($cx+0.44*$s*[Math]::Cos($a)), [single]($cy+0.44*$s*[Math]::Sin($a)))
    }
}
function Add-Simge([string]$tur, $cx, $cy, $s, [bool]$gece = $false) {
    if ($tur -eq 'acik') { Add-Gunes $cx $cy $s $gece; return }
    if ($tur -eq 'parcali') {
        Add-Gunes ($cx+0.16*$s) ($cy-0.14*$s) (0.8*$s) $gece
        Add-Bulut ($cx-0.06*$s) ($cy+0.12*$s) (0.82*$s) '#A9B0B8'; return
    }
    if ($tur -eq 'bulutlu') { Add-Bulut $cx $cy $s '#9AA2AB'; return }
    Add-Bulut $cx ($cy-0.12*$s) (0.9*$s) '#87909A'
    $mavi = New-Object System.Drawing.Pen ([System.Drawing.ColorTranslator]::FromHtml('#3E7CB8')), (0.055*$s)
    $mavi.StartCap = 'Round'; $mavi.EndCap = 'Round'
    $kar = New-Firca '#6FA8D6'
    $i = 0
    foreach ($dx in -0.22, 0.0, 0.22) {
        $x = $cx + $dx*$s; $y = $cy + 0.24*$s
        if ($tur -eq 'sis') { $g.DrawLine($mavi, [single]($cx-0.32*$s), [single]($y+$i*0.1*$s-0.02*$s), [single]($cx+0.32*$s), [single]($y+$i*0.1*$s-0.02*$s)) }
        elseif ($tur -eq 'kar' -or ($tur -eq 'karlayagmur' -and $i -eq 1)) { $g.FillEllipse($kar, $x-0.055*$s, $y+0.03*$s, 0.11*$s, 0.11*$s) }
        elseif ($tur -eq 'firtina' -and $i -eq 1) {
            $n = [System.Drawing.PointF[]]@(
                (New-Object System.Drawing.PointF ($x+0.04*$s), ($y-0.08*$s)), (New-Object System.Drawing.PointF ($x-0.09*$s), ($y+0.10*$s)),
                (New-Object System.Drawing.PointF ($x-0.01*$s), ($y+0.10*$s)), (New-Object System.Drawing.PointF ($x-0.05*$s), ($y+0.25*$s)),
                (New-Object System.Drawing.PointF ($x+0.10*$s), ($y+0.04*$s)), (New-Object System.Drawing.PointF ($x+0.02*$s), ($y+0.04*$s)))
            $b = New-Firca '#E9A32B'; $g.FillPolygon($b, $n)
        }
        else { $g.DrawLine($mavi, [single]($x+0.03*$s), [single]$y, [single]($x-0.03*$s), [single]($y+0.15*$s)) }
        $i++
    }
}

# Başlık
Write-Yazi 'KADIKÖY' 540 290 860 84 $krem 'Bold'
Write-Yazi ($gun.ToString('d MMMM yyyy, dddd', $tr)) 540 358 860 38 $altin

# Hava kartı
function Add-Kart($x, $y, $gen, $yuk, $firca) {
    $yol = New-Object System.Drawing.Drawing2D.GraphicsPath
    $yol.AddArc($x, $y, 52, 52, 180, 90); $yol.AddArc($x+$gen-52, $y, 52, 52, 270, 90)
    $yol.AddArc($x+$gen-52, $y+$yuk-52, 52, 52, 0, 90); $yol.AddArc($x, $y+$yuk-52, 52, 52, 90, 90)
    $yol.CloseFigure(); $g.FillPath($firca, $yol)
}
Add-Kart 90 405 900 745 $krem
Add-Simge $anaTur 310 535 230
Write-Yazi "$enYuksek°" 740 510 420 170 $koyu 'Bold'
Write-Yazi "En düşük $enDusuk°" 740 618 420 36 $soluk
Write-Yazi $adlar[$anaTur] 540 700 820 54 $koyu 'Bold'

$cizgi = New-Object System.Drawing.Pen ([System.Drawing.ColorTranslator]::FromHtml('#DCCFB0')), 3
$g.DrawLine($cizgi, 150, 752, 930, 752)

# Saatlik beş sütun
$secilen = @($saatler | Where-Object { $_.Saat -in 9,12,15,18,21 })
if ($secilen.Count -lt 5) { $secilen = @($saatler | Select-Object -First 5) }
$x = 196
foreach ($s in $secilen) {
    Write-Yazi ('{0:00}:00' -f $s.Saat) $x 790 160 34 $soluk
    Add-Simge (Get-Tur $s.Kod) $x 868 96 ($s.Kod -match '_night$')
    Write-Yazi "$(Get-Derece $s.Derece)°" $x 956 160 48 $koyu 'Bold'
    $x += 172
}
$g.DrawLine($cizgi, 150, 1008, 930, 1008)

Write-Yazi 'Yağış' 240 1050 250 32 $soluk
Write-Yazi ($yagis.ToString('0.#', $tr) + ' mm') 240 1102 250 44 $koyu 'Bold'
Write-Yazi 'Rüzgâr' 540 1050 250 32 $soluk
Write-Yazi "$ruzgar km/sa" 540 1102 280 44 $koyu 'Bold'
Write-Yazi 'Nem' 840 1050 250 32 $soluk
Write-Yazi "%$nem" 840 1102 250 44 $koyu 'Bold'

# Günün notu: bantla tutturulmuş etiket
function Write-Paragraf([string]$m, $x, $y, $gen, $yuk, [single]$boy, $firca, [string]$stil) {
    # Uzun metni iki dengeli satıra böl
    if ($m.Length -gt 34) {
        $enIyi = -1
        for ($i = 0; $i -lt $m.Length; $i++) {
            if ($m[$i] -eq ' ' -and ($enIyi -lt 0 -or [Math]::Abs($m.Length/2 - $i) -lt [Math]::Abs($m.Length/2 - $enIyi))) { $enIyi = $i }
        }
        if ($enIyi -gt 0) { $m = $m.Substring(0, $enIyi) + "`n" + $m.Substring($enIyi + 1) }
    }
    do {
        $f = New-Object System.Drawing.Font 'Segoe UI', $boy, ([System.Drawing.FontStyle]$stil), ([System.Drawing.GraphicsUnit]::Pixel)
        $tasti = $g.MeasureString($m, $f, [int]$gen, $orta).Height -gt $yuk
        if ($tasti) { $f.Dispose(); $boy -= 2 }
    } while ($tasti)
    $g.DrawString($m, $f, $firca, (New-Object System.Drawing.RectangleF $x, $y, $gen, $yuk), $orta); $f.Dispose()
}
$etiket = New-Firca '#F3DFA6'
Add-Kart 90 1200 900 310 $etiket
$durumG = $g.Save()
$g.TranslateTransform(540, 1200); $g.RotateTransform(-3)
$bant = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(235, 205, 170, 105))
$g.FillRectangle($bant, -110, -26, 220, 52)
$g.Restore($durumG)
Write-Paragraf $oneri 130 1236 820 126 44 $koyu 'Regular'
Write-Paragraf $cagri 130 1372 820 118 44 (New-Firca '#8A2F1D') 'Bold'

Write-Yazi '@mutlunun_evleri' 540 1550 860 42 $altin 'Bold'
Write-Yazi 'Veri: MET Norway' 540 1594 860 22 $soluk

# --- Kaydet ---
if (-not [IO.Path]::IsPathRooted($Cikti)) { $Cikti = Join-Path (Get-Location).Path $Cikti }
$kodlayici = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
$ayar = New-Object System.Drawing.Imaging.EncoderParameters 1
$ayar.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]93)
$bmp.Save($Cikti, $kodlayici, $ayar); $g.Dispose(); $bmp.Dispose()
Write-Output "Hazır: $Cikti | $($adlar[$anaTur]) | $enYuksek/$enDusuk | yağış $yagis mm | rüzgâr $ruzgar | nem $nem | not: $durum"
