# Builds the two setup kits of a release into a new folder:
#   chiaki-dlss5-setup.zip       setup.cmd, setup-dlss5.ps1 and the two guide PDFs (downloads the portable build from GitHub)
#   chiaki-dlss5-setup-full.zip  the same plus the release's portable zip and SHA256SUMS.txt (works offline)
# plus a copy of the two PDFs next to them. Build the PDFs first (guide\build.ps1, once per language).
#   .\make-kit.ps1 -Tag 1.10.0-dlss5.7 -Files <folder with the portable zip and SHA256SUMS.txt> -Out <new folder>
param(
  [Parameter(Mandatory = $true)][string]$Tag,
  [Parameter(Mandatory = $true)][string]$Files,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Guide = ''
)
$ErrorActionPreference = 'Stop'
$name = 'chiaki-dlss5-setup'
if (-not $Guide) {
  # The repository keeps the guide in docs\guide; the working folder next to the kit uses guide\.
  foreach ($g in @('..\..\docs\guide', '..\..\guide')) {
    $p = Join-Path $PSScriptRoot $g
    if (Test-Path -LiteralPath (Join-Path $p 'guide.html')) { $Guide = (Resolve-Path -LiteralPath $p).Path; break }
  }
}
$pdfs = @('chiaki-ng-dlss5-guide-en.pdf', 'chiaki-ng-dlss5-huong-dan.pdf') | ForEach-Object { Join-Path $Guide $_ }
foreach ($p in $pdfs) { if (-not (Test-Path -LiteralPath $p)) { throw "missing ${p}: build it with build.ps1 first" } }
if (Test-Path -LiteralPath $Out) { throw "output exists: $Out" }
$zip = Get-ChildItem -LiteralPath $Files -Filter "chiaki-ng-$Tag-win_x64-portable.zip" | Select-Object -First 1
if (-not $zip) { throw "no chiaki-ng-$Tag-win_x64-portable.zip in $Files" }
$sums = Join-Path $Files 'SHA256SUMS.txt'
if (-not (Test-Path -LiteralPath $sums)) { throw "no SHA256SUMS.txt in $Files" }
$want = (Get-Content -LiteralPath $sums | Where-Object { $_ -match [regex]::Escape($zip.Name) + '$' } | Select-Object -First 1) -replace '\s.*$', ''
$have = (Get-FileHash -LiteralPath $zip.FullName).Hash.ToLower()
if ($want -ne $have) { throw "SHA256SUMS.txt does not match $($zip.Name) ($have)" }

$stage = Join-Path $Out "stage\$name"
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'setup.cmd'), (Join-Path $PSScriptRoot 'setup-dlss5.ps1') -Destination $stage
Copy-Item -LiteralPath $pdfs -Destination $stage
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
# ZipFile.CreateFromDirectory on .NET Framework writes '\' into entry names; write '/' (zip spec).
function New-KitZip([string]$root, [string]$zipPath) {
  $za = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File) {
      $rel = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
      [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f.FullName, $rel, [IO.Compression.CompressionLevel]::Optimal)
    }
  } finally { $za.Dispose() }
}
New-KitZip (Join-Path $Out 'stage') (Join-Path $Out "$name.zip")
Copy-Item -LiteralPath $zip.FullName, $sums -Destination $stage
New-KitZip (Join-Path $Out 'stage') (Join-Path $Out "$name-full.zip")
Copy-Item -LiteralPath $pdfs -Destination $Out
Remove-Item -LiteralPath (Join-Path $Out 'stage') -Recurse -Force
foreach ($f in Get-ChildItem -LiteralPath $Out -File) {
  '{0,-36} {1,14:N0} bytes  {2}' -f $f.Name, $f.Length, (Get-FileHash -LiteralPath $f.FullName).Hash.ToLower()
  if ($f.Extension -eq '.zip') {
    $z = [IO.Compression.ZipFile]::OpenRead($f.FullName)
    $z.Entries | ForEach-Object { '    {0}' -f $_.FullName }
    $z.Dispose()
  }
}
