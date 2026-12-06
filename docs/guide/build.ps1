# Builds the guide PDF from guide.html (Vietnamese) or guide-en.html (English) with Edge (headless), then renders
# each page to PNG for checking.
#   .\build.ps1                 -> chiaki-ng-dlss5-huong-dan.pdf
#   .\build.ps1 -Lang en        -> chiaki-ng-dlss5-guide-en.pdf
# Comparison shots: img\compare_<n>.jpg|png, captions img\compare_<n>.txt (vi) and img\compare_<n>.en.txt (en).
param([ValidateSet('vi', 'en')][string]$Lang = 'vi',
      [string]$Credit = '',
      [switch]$NoPages)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'guide.html'
$Out = Join-Path $PSScriptRoot 'chiaki-ng-dlss5-huong-dan.pdf'
$heading = 'Trước / sau'
$capExt = '.txt'
if ($Lang -eq 'en') {
  $src = Join-Path $PSScriptRoot 'guide-en.html'
  $Out = Join-Path $PSScriptRoot 'chiaki-ng-dlss5-guide-en.pdf'
  $heading = 'Before / after'
  $capExt = '.en.txt'
}
$Pages = Join-Path $PSScriptRoot "_pages_$Lang"
$html = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)
$shots = @(Get-ChildItem (Join-Path $PSScriptRoot 'img') -File | Where-Object { $_.Name -match '^compare_[^.]*\.(jpg|jpeg|png)$' } | Sort-Object Name)
$cmp = ''
if ($shots.Count) {
  $cmp = "<h3>$heading</h3>`n"
  foreach ($s in $shots) {
    $capFile = Join-Path $s.DirectoryName ($s.BaseName + $capExt)
    $cap = ''
    if (Test-Path -LiteralPath $capFile) { $cap = [Net.WebUtility]::HtmlEncode(([IO.File]::ReadAllText($capFile, [Text.Encoding]::UTF8)).Trim()) }
    $cmp += "<figure><img src=""img/$($s.Name)"" alt=""""><figcaption>$cap</figcaption></figure>`n"
  }
}
$html = $html.Replace('<!--COMPARE-->', $cmp)
$cred = ''
if ($shots.Count -and $Credit) { $cred = '<li>' + [Net.WebUtility]::HtmlEncode($Credit) + '</li>' }
$html = $html.Replace('<!--COMPARE-CREDIT-->', $cred)
$tmp = Join-Path $PSScriptRoot "_build_$Lang.html"
[IO.File]::WriteAllText($tmp, $html, (New-Object Text.UTF8Encoding($false)))
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $edge) { throw 'Edge not found' }
$prof = Join-Path $env:TEMP ('edge-pdf-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }
$uri = ([Uri]$tmp).AbsoluteUri
$p = Start-Process -FilePath $edge -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=""$prof""", '--no-pdf-header-footer', "--print-to-pdf=""$Out""", $uri) -PassThru -WindowStyle Hidden
if (-not $p.WaitForExit(120000)) { Stop-Process -Id $p.Id -Force; throw 'Edge timeout' }
Start-Sleep -Milliseconds 500
Remove-Item -LiteralPath $prof -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $tmp -Force
if (-not (Test-Path -LiteralPath $Out)) { throw 'no PDF written' }
'{0}: {1:N0} bytes, {2} comparison shot(s)' -f $Out, (Get-Item -LiteralPath $Out).Length, $shots.Count
if (-not $NoPages) {
  if (Test-Path -LiteralPath $Pages) { Get-ChildItem -LiteralPath $Pages -Filter 'p*.png' | Remove-Item -Force }
  $null = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'pdfpng.ps1') -Pdf $Out -OutDir $Pages -Width 1100
  Add-Type -AssemblyName System.Drawing
  $files = @(Get-ChildItem -LiteralPath $Pages -Filter 'p*.png' | Sort-Object { [int]($_.BaseName.Substring(1)) })
  $imgs = @($files | ForEach-Object { [Drawing.Image]::FromFile($_.FullName) })
  $tw = 550; $th = [int]($imgs[0].Height * $tw / $imgs[0].Width)
  $rows = [math]::Ceiling($imgs.Count / 3)
  $sheet = New-Object Drawing.Bitmap ($tw * 3 + 40), ($th * $rows + 10 * ($rows + 1))
  $gr = [Drawing.Graphics]::FromImage($sheet); $gr.Clear([Drawing.Color]::Gray); $gr.InterpolationMode = 'HighQualityBicubic'
  for ($i = 0; $i -lt $imgs.Count; $i++) { $gr.DrawImage($imgs[$i], 10 + ($i % 3) * ($tw + 10), 10 + [math]::Floor($i / 3) * ($th + 10), $tw, $th) }
  $gr.Dispose(); $imgs | ForEach-Object { $_.Dispose() }
  $sheet.Save((Join-Path $Pages 'sheet.png'), [Drawing.Imaging.ImageFormat]::Png); $sheet.Dispose()
  "pages $($files.Count), sheet $(Join-Path $Pages 'sheet.png')"
}
