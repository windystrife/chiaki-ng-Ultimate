<#
  chiaki-ng DLSS 5 setup kit for NVIDIA RTX and AMD Radeon cards (AMD runs DLSS through NeuralHub).

  What it does:
    1. Checks the graphics card and its driver.
    2. Installs chiaki-ng DLSS 5 (the portable build bundled with the full kit, or the newest release from GitHub),
       checked against SHA256SUMS.txt, into %LOCALAPPDATA%\Programs\chiaki-ng-dlss5. Updates keep dxgi.dll,
       neuralhub.ini, nvngx_dlssnr.dll, the logs and the vfx folder.
    3. Gets NVIDIA's DLSS 5 runtime (nvngx_dlssnr.dll, DLSS NR): the best copy already on this PC (next to setup.cmd,
       older chiaki-ng folders, NeuralHub's store, RHI's or other DLSS tools' caches, Downloads, Desktop), or, when none
       is found or a newer one exists, downloads it the way RHI (ReShade HDR Installer) does: RHI's DLSS manifest
       (github.com/RankFTW/RHI) points to github.com/RankFTW/rhi-repo releases. The download is checked against the
       SHA-256 digest GitHub lists for that file. The file is not part of this kit.
    4. NVIDIA: copies nvngx_dlssnr.dll next to chiaki.exe. RTX 20 / RTX 30: offers MFG Unlocker
       (github.com/dashdogy/MFG-Unlocker, MIT; release 1.7.1 checked against its SHA-256) as version.dll next to
       chiaki.exe, so DLSS Frame Generation runs through NVIDIA Streamline; without it Flow frame generation is used.
    5. AMD: installs NeuralHub if it is missing (official installer from github.com/danielblnc/DLSS-NR-on-AMD, digest
       checked, silent install, then opened once so it sets up its runtime), imports the DLSS DLLs into NeuralHub's store (DLSS NR, DLSS Super Resolution and
       DLSS Frame Generation; the last two come with chiaki-ng), puts NeuralHub's loader next to chiaki.exe as dxgi.dll
       (taken from your NeuralHub install) and writes the neuralhub.ini that runs fastest with chiaki-ng (DLSS 5 small
       model CC, DLSS-SR preset M, DLSS Frame Generation multiplier Dynamic). Offers an RTSS profile
       when RivaTuner / MSI Afterburner is installed (it crashes chiaki-ng on AMD).
    6. Turns on DLSS 5 and DLSS Frame Generation in chiaki-ng's settings (asks first). On AMD also the rest of the
       configuration that runs fastest (remote stream 1080p at 30 fps, 30 Mbps, RCAS 60, stats overlay), only where
       chiaki-ng still has its own default.
    7. Creates "chiaki-ng DLSS5" shortcuts on the desktop and in the Start menu.

  Options:
    -Dir <folder>       install folder (default %LOCALAPPDATA%\Programs\chiaki-ng-dlss5)
    -Tag <tag>          a given chiaki-ng release, e.g. 1.10.0-dlss5.6 (default: the newest)
    -Zip <file.zip>     use this portable zip instead of downloading
    -Offline            no internet: use the portable zip next to setup.cmd (the "-full" kit has it); no downloads
    -NoDownload         never download nvngx_dlssnr.dll or NeuralHub (only use copies found on this PC)
    -DlssNr <file>      your nvngx_dlssnr.dll, if the kit does not find it
    -LoaderDir <dir>    AMD: a game folder with NeuralHub's loader, if the kit cannot take it from NeuralHub
    -Upscaler DLSS-SR|FSR   AMD: upscaler written to a new neuralhub.ini (default DLSS-SR)
    -Yes                no questions, take the defaults
    -NoSettings -NoShortcut -NoRtss -NoLaunch   skip that step
#>
param(
  [string]$Dir = (Join-Path $env:LOCALAPPDATA 'Programs\chiaki-ng-dlss5'),
  [string]$Tag = '',
  [string]$Zip = '',
  [string]$DlssNr = '',
  [string]$LoaderDir = '',
  [ValidateSet('DLSS-SR', 'FSR')][string]$Upscaler = 'DLSS-SR',
  [switch]$Yes,
  [switch]$Offline,
  [switch]$NoDownload,
  [switch]$NoSettings,
  [switch]$NoShortcut,
  [switch]$NoRtss,
  [switch]$NoLaunch
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$Repo = 'windystrife/chiaki-ng-Ultimate'
$NeuralHubRepo = 'danielblnc/DLSS-NR-on-AMD'
$RhiManifestUrl = 'https://raw.githubusercontent.com/RankFTW/RHI/main/dlss_manifest.json'
$StubNames = @('dxgi.dll', 'winmm.dll', 'version.dll', 'dinput8.dll', 'winhttp.dll', 'd3d11.dll', 'dsound.dll', 'xinput1_3.dll')
$KeepFiles = @('dxgi.dll', 'neuralhub.ini', 'nvngx_dlssnr.dll', 'version.dll')
# MFG Unlocker (github.com/dashdogy/MFG-Unlocker, MIT): DLSS Frame Generation on RTX 20 / RTX 30 through Streamline.
# The release tested with chiaki-ng is pinned; a copy you placed yourself is used as it is.
$MfgUrl = 'https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.1/MFGUnlocker-v1.7.1.zip'
$MfgZipSha = 'c85cb2a9e74f39be744fada4a1a75d72c606f73315114f334ad7755a3a13005d'
$script:MfgOn = $false
$NrTested = [version]'310.9.16.0'
# SHA-256 of DLSS NR builds tested with chiaki-ng (the mirror's builds are unsigned: a known build must match its pin).
$NrPins = @{ '310.9.16.0' = @('cdfa6c1ec784867182164c7836f324f087b5c9f374d0c9fe46f54999feabf3ed') }
$SettingsKey = 'HKCU:\Software\Chiaki\Chiaki\settings'
$NvDriverMin = [version]'610.0'   # DLSS 5 ran on an RTX 3070 with 610.88 (11-21)
$NvDriverTested = '621.14'
$AmdDriverTested = [version]'32.0.32029.2010'
$CanDownload = -not ($Offline -or $NoDownload)
$script:Gpu = $null

function Say([string]$t, [string]$c = 'Gray') { Write-Host $t -ForegroundColor $c }
function Step([string]$n, [string]$t) { Write-Host ''; Write-Host "[$n] $t" -ForegroundColor Cyan }
function Ok([string]$t) { Write-Host "    OK  $t" -ForegroundColor Green }
function Warn([string]$t) { Write-Host "    !!  $t" -ForegroundColor Yellow }
function Info([string]$t) { Write-Host "        $t" }
function Fail([string]$t) { Write-Host ''; Write-Host "ERROR: $t" -ForegroundColor Red; Stop-Log; exit 1 }
function Ask([string]$q, [bool]$def = $true) {
  if ($Yes) { return $def }
  $hint = '[y/N]'
  if ($def) { $hint = '[Y/n]' }
  $a = Read-Host "    $q $hint"
  if ([string]::IsNullOrWhiteSpace($a)) { return $def }
  return @('y', 'yes') -contains $a.Trim().ToLowerInvariant()
}

$script:LogPath = Join-Path $env:TEMP 'chiaki-dlss5-setup.log'
function Start-Log { try { Start-Transcript -Path $script:LogPath -Force | Out-Null } catch {} }
function Stop-Log { try { Stop-Transcript | Out-Null } catch {} }

# ---------------------------------------------------------------- graphics card
function Get-NvDriverVersion([string]$wmi) {
  # Windows driver version 32.0.16.2114 -> NVIDIA 621.14 (last 5 digits of the last two parts).
  $p = $wmi -split '\.'
  if ($p.Count -lt 4) { return $null }
  $d = ($p[2] + $p[3].PadLeft(4, '0'))
  if ($d.Length -lt 5) { return $null }
  $d = $d.Substring($d.Length - 5)
  return [version]('{0}.{1}' -f [int]$d.Substring(0, 3), [int]$d.Substring(3))
}

function Get-GpuInfo {
  $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name })
  foreach ($g in $gpus) { Info ("GPU: {0} (driver {1})" -f $g.Name, $g.DriverVersion) }
  $nv = @($gpus | Where-Object { $_.Name -match 'NVIDIA|GeForce|Quadro|RTX' }) | Select-Object -First 1
  $amd = @($gpus | Where-Object { $_.Name -match 'AMD|Radeon' } | Sort-Object { $_.AdapterRAM } -Descending) | Select-Object -First 1
  $hz = @($gpus | ForEach-Object { [int]$_.CurrentRefreshRate } | Sort-Object -Descending)[0]
  if ($nv) {
    $series = 0
    if ($nv.Name -match 'RTX\s*([2-9])0\d\d') { $series = [int]$Matches[1] * 10 }
    return [pscustomobject]@{ Mode = 'nvidia'; Name = $nv.Name; Driver = $nv.DriverVersion; NvDriver = (Get-NvDriverVersion $nv.DriverVersion); Series = $series; Hz = $hz }
  }
  if ($amd) { return [pscustomobject]@{ Mode = 'amd'; Name = $amd.Name; Driver = $amd.DriverVersion; NvDriver = $null; Series = 0; Hz = $hz } }
  return [pscustomobject]@{ Mode = 'other'; Name = ''; Driver = ''; NvDriver = $null; Series = 0; Hz = $hz }
}

function Test-Driver($g) {
  if ($g.Mode -eq 'nvidia') {
    if ($g.Name -notmatch 'RTX') { Warn "$($g.Name) is not a GeForce RTX card: DLSS needs an RTX card." }
    if ($g.NvDriver) {
      $have = '{0}.{1:D2}' -f $g.NvDriver.Major, $g.NvDriver.Minor
      $min = '{0}.{1:D2}' -f $NvDriverMin.Major, $NvDriverMin.Minor
      if ($g.NvDriver -lt $NvDriverMin) { Warn ("NVIDIA driver {0}: DLSS 5 needs {1} or newer (tested with {2}). Update the driver (NVIDIA app or nvidia.com)." -f $have, $min, $NvDriverTested) }
      else { Ok ("NVIDIA driver {0} (DLSS 5 needs {1}+, tested with {2})" -f $have, $min, $NvDriverTested) }
    }
  } elseif ($g.Mode -eq 'amd') {
    try {
      if ([version]$g.Driver -lt $AmdDriverTested) { Warn ("AMD driver {0} is older than the one tested with chiaki-ng ({1}). If DLSS 5 does not start, update AMD Software (Adrenalin)." -f $g.Driver, $AmdDriverTested) }
      else { Ok "AMD driver $($g.Driver)" }
    } catch {}
  }
}

# ---------------------------------------------------------------- downloads
function Find-Gh {
  $c = Get-Command gh -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($p in @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")) {
    if (Test-Path -LiteralPath $p) { return $p }
  }
  return $null
}

function Get-Json([string]$url) {
  $h = @{ 'User-Agent' = 'chiaki-dlss5-setup'; 'Accept' = 'application/vnd.github+json' }
  try { return Invoke-RestMethod -Uri $url -Headers $h -TimeoutSec 30 -ErrorAction Stop } catch { return $null }
}

function Save-Url([string]$url, [string]$out) {
  $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
  if (Test-Path -LiteralPath $curl) {
    & $curl -L --fail --retry 3 -o $out $url
    return ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $out))
  }
  try { Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing -ErrorAction Stop; return $true } catch { return $false }
}

function Get-AssetDigest([string]$url) {
  # SHA-256 GitHub lists for a release asset (https://github.com/<owner>/<repo>/releases/download/<tag>/<name>).
  if ($url -notmatch '^https://github\.com/([^/]+)/([^/]+)/releases/download/([^/]+)/([^/?#]+)$') { return $null }
  $name = [Uri]::UnescapeDataString($Matches[4])
  $rel = Get-Json ("https://api.github.com/repos/{0}/{1}/releases/tags/{2}" -f $Matches[1], $Matches[2], $Matches[3])
  if (-not $rel) { return $null }
  $a = @($rel.assets | Where-Object { $_.name -eq $name }) | Select-Object -First 1
  if ($a -and $a.digest -match '^sha256:([0-9a-f]{64})$') { return [pscustomobject]@{ Sha256 = $Matches[1]; Size = $a.size } }
  return $null
}

function Save-Verified([string]$url, [string]$out, [string]$what) {
  # Download and check against GitHub's digest; returns $true when the file is there and matches.
  $dg = Get-AssetDigest $url
  if (-not $dg) {
    Warn "GitHub did not give a checksum for ${what}."
    if (-not (Ask 'Download it without the checksum check?' $false)) { return $false }
  }
  Info "downloading $what ..."
  if (-not (Save-Url $url $out)) { Warn "download of $what failed"; return $false }
  if ($dg) {
    $got = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($got -ne $dg.Sha256) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue; Warn "SHA-256 of $what does not match GitHub's ($($dg.Sha256.Substring(0, 16))...): file deleted"; return $false }
    Ok "SHA-256 matches GitHub ($($got.Substring(0, 16))...)"
  }
  return $true
}

# ---------------------------------------------------------------- chiaki-ng build
function Select-Release($rels) {
  # GitHub lists the "Latest" release first even when a newer pre-release exists: sort by publish date.
  foreach ($rel in @(@($rels) | Sort-Object { try { [datetime]$_.published_at } catch { [datetime]::MinValue } } -Descending)) {
    if ($rel.draft) { continue }
    $z = @($rel.assets | Where-Object { $_.name -like '*-win_x64-portable.zip' }) | Select-Object -First 1
    if ($z) {
      $s = @($rel.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' }) | Select-Object -First 1
      $sumUrl = $null
      if ($s) { $sumUrl = $s.browser_download_url }
      return [pscustomobject]@{ Tag = $rel.tag_name; ZipName = $z.name; ZipUrl = $z.browser_download_url; ZipSize = $z.size; SumUrl = $sumUrl }
    }
  }
  return $null
}

function Get-ReleaseInfo {
  $u = "https://api.github.com/repos/$Repo/releases?per_page=10"
  if ($Tag) { $u = "https://api.github.com/repos/$Repo/releases/tags/$Tag" }
  $r = Get-Json $u
  if ($r) { $rel = Select-Release $r; if ($rel) { $rel | Add-Member via 'web'; return $rel } }
  # GitHub CLI signed in (when the repository is private)
  $gh = Find-Gh
  if ($gh) {
    $path = "repos/$Repo/releases?per_page=10"
    if ($Tag) { $path = "repos/$Repo/releases/tags/$Tag" }
    $json = (& $gh api $path 2>$null) -join "`n"
    if ($LASTEXITCODE -eq 0 -and $json) {
      try {
        $rel = Select-Release ($json | ConvertFrom-Json)
        if ($rel) { $rel | Add-Member via 'gh'; $rel | Add-Member gh $gh; return $rel }
      } catch {}
    }
  }
  return $null
}

function Get-Build([string]$tmp) {
  # Returns @{ Zip = path; Tag; Sums = SHA256SUMS path or $null }
  if ($Zip) {
    if (-not (Test-Path -LiteralPath $Zip)) { Fail "file not found: $Zip" }
    $z = (Resolve-Path -LiteralPath $Zip).Path
    $sums = Join-Path (Split-Path $z) 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $sums)) { $sums = $null }
    return [pscustomobject]@{ Zip = $z; Tag = '(given file)'; Sums = $sums }
  }
  # The zip bundled with the kit (the "-full" kit): used when it is the newest release, or when nothing can be downloaded.
  $local = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'chiaki-ng-*-win_x64-portable.zip' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
  $localSums = Join-Path $PSScriptRoot 'SHA256SUMS.txt'
  if (-not (Test-Path -LiteralPath $localSums)) { $localSums = $null }
  $rel = $null
  if ($Offline) { Info 'Offline mode (-Offline): using the zip bundled with the kit.' }
  else {
    Info 'Looking for the newest release on GitHub...'
    $rel = Get-ReleaseInfo
  }
  if ($rel) {
    $same = @($local | Where-Object { $_.Name -eq $rel.ZipName }) | Select-Object -First 1
    if ($same) {
      Info ("Release {0}: {1} is bundled with the kit, no download needed" -f $rel.Tag, $same.Name)
      return [pscustomobject]@{ Zip = $same.FullName; Tag = $rel.Tag; Sums = $localSums }
    }
    $mb = [math]::Round($rel.ZipSize / 1MB)
    Info ("Release {0}: {1} ({2} MB), downloading through {3}" -f $rel.Tag, $rel.ZipName, $mb, $rel.via)
    $out = Join-Path $tmp $rel.ZipName
    $sums = $null
    if ($rel.via -eq 'gh') {
      & $rel.gh release download $rel.Tag -R $Repo -p $rel.ZipName -p 'SHA256SUMS.txt' -D $tmp --clobber | Out-Host
      if (Test-Path -LiteralPath (Join-Path $tmp 'SHA256SUMS.txt')) { $sums = Join-Path $tmp 'SHA256SUMS.txt' }
    } else {
      if (-not (Save-Url $rel.ZipUrl $out)) { Fail "download of $($rel.ZipName) failed" }
      if ($rel.SumUrl -and (Save-Url $rel.SumUrl (Join-Path $tmp 'SHA256SUMS.txt'))) { $sums = Join-Path $tmp 'SHA256SUMS.txt' }
    }
    if (-not (Test-Path -LiteralPath $out)) { Fail "download of $($rel.ZipName) failed" }
    return [pscustomobject]@{ Zip = $out; Tag = $rel.Tag; Sums = $sums }
  }
  if ($local.Count) {
    if (-not $Offline) { Info 'GitHub is not reachable: using the zip bundled with the kit.' }
    Info "Build: $($local[0].Name)"
    return [pscustomobject]@{ Zip = $local[0].FullName; Tag = $local[0].Name; Sums = $localSums }
  }
  if ($Offline) { Fail '-Offline needs chiaki-ng-...-win_x64-portable.zip next to setup.cmd (use the "-full" kit).' }
  Fail ("could not download the build from github.com/$Repo. Put chiaki-ng-...-win_x64-portable.zip " +
    "(and SHA256SUMS.txt) next to setup.cmd, or run with -Zip <path>.")
}

function Test-Sum([string]$zipPath, [string]$sums) {
  if (-not $sums) { Warn 'No SHA256SUMS.txt: the zip is not checked.'; return }
  $name = Split-Path $zipPath -Leaf
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s\*?' + [regex]::Escape($name) + '\s*$') } | Select-Object -First 1
  if (-not $line) { Warn "SHA256SUMS.txt has no line for ${name}: not checked."; return }
  $want = ($line -split '\s+')[0].ToLowerInvariant()
  $got = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($got -ne $want) { Fail "SHA256 of $name does not match (broken download?). Expected $want, got $got" }
  Ok "SHA256 matches ($($got.Substring(0, 16))...)"
}

function Install-Build([string]$zipPath, [string]$tmp) {
  $running = @(Get-Process chiaki -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($Dir, [StringComparison]::OrdinalIgnoreCase) })
  if ($running.Count) { Fail "chiaki-ng is running from $Dir (PID $($running.Id -join ', ')). Close it and run setup.cmd again." }
  $x = Join-Path $tmp 'x'
  Info 'Unpacking...'
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  try { [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $x) } catch { Fail "could not unpack: $($_.Exception.Message)" }
  $exe = Get-ChildItem -LiteralPath $x -Filter chiaki.exe -Recurse -File | Select-Object -First 1
  if (-not $exe) { Fail 'no chiaki.exe in the zip' }
  # Never overwrite a loader / ini / NR DLL the user placed (the zip does not contain them anyway).
  foreach ($k in $KeepFiles) { $p = Join-Path $exe.DirectoryName $k; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
  New-Item -ItemType Directory -Force -Path $Dir | Out-Null
  $null = & robocopy $exe.DirectoryName $Dir /E /R:2 /W:2 /NFL /NDL /NP /NJH /NJS
  if ($LASTEXITCODE -ge 8) { Fail "could not copy to $Dir (robocopy $LASTEXITCODE)" }
  $n = @(Get-ChildItem -LiteralPath $exe.DirectoryName -Recurse -File).Count
  Ok "installed $n files to $Dir"
}

# ---------------------------------------------------------------- DLSS 5 runtime (nvngx_dlssnr.dll)
function Test-NrDll([string]$path) {
  # NVIDIA's DLSS NR runtime: about 160-280 MB, ProductName "NVIDIA DLSSNR" / InternalName "DLSSNR".
  # (nvngx.dll_dlssnr.dll next to chiaki.exe is chiaki-ng's own 12 KB shim, not this file.)
  if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }  # keeps the setup log free of caught errors
  try {
    $fi = Get-Item -LiteralPath $path -ErrorAction Stop
    if ($fi.PSIsContainer -or $fi.Length -lt 50MB) { return $null }
    $vi = $fi.VersionInfo
    if (-not ($vi.InternalName -eq 'DLSSNR' -or "$($vi.ProductName)" -match 'DLSS\s*-?NR')) { return $null }
    $ver = [version]('{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart)
    $sig = Get-AuthenticodeSignature -LiteralPath $fi.FullName -ErrorAction SilentlyContinue
    $nvSigned = ($sig.Status -eq 'Valid' -and "$($sig.SignerCertificate.Subject)" -match 'NVIDIA')
    return [pscustomobject]@{ Path = $fi.FullName; Version = $ver; Size = $fi.Length; NvSigned = $nvSigned }
  } catch { return $null }
}

function Test-NrFits($n) {
  # NVIDIA-signed DLSS NR builds are NVIDIA's originals, which RHI lists for RTX 50 only; the unsigned
  # "20/30/40/50" builds also run on older RTX cards and on AMD through NeuralHub.
  if (-not $n.NvSigned) { return $true }
  return ($script:Gpu.Mode -eq 'nvidia' -and $script:Gpu.Series -ge 50)
}

function Find-NrDll {
  $found = New-Object System.Collections.Generic.List[object]
  $seen = @{}
  $add = {
    param($p)
    if (-not $p) { return }
    $full = [IO.Path]::GetFullPath($p)
    if ($seen.ContainsKey($full)) { return }
    $seen[$full] = $true
    $n = Test-NrDll $full
    if ($n) { $found.Add($n) }
  }
  if ($DlssNr) {
    if (Test-Path -LiteralPath $DlssNr) { & $add (Resolve-Path -LiteralPath $DlssNr).ProviderPath } else { Warn "file not found: $DlssNr" }
  }
  & $add (Join-Path $PSScriptRoot 'nvngx_dlssnr.dll')
  $nh = Get-NeuralHub
  if ($nh) {
    $dll = Get-ImportedDlls $nh.Store
    if ($dll.ContainsKey('nr')) { & $add (Join-Path $nh.Store ('data\' + $dll['nr'])) }
  }
  # Caches of other DLSS tools (RHI, DLSS5 Easy Installer), installed chiaki-ng copies, Downloads, Desktop, Program Files.
  $roots = @((Join-Path $env:LOCALAPPDATA 'RHI\DLSS-NR'), (Join-Path $env:LOCALAPPDATA 'DLSS5EasyInstaller'), (Join-Path $env:LOCALAPPDATA 'Programs'),
    $env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:USERPROFILE 'Downloads'), [Environment]::GetFolderPath('Desktop'))
  foreach ($r in $roots) {
    if (-not $r -or -not (Test-Path -LiteralPath $r)) { continue }
    foreach ($f in Get-ChildItem -LiteralPath $r -Filter 'nvngx_dlssnr.dll' -Recurse -Depth 3 -File -ErrorAction SilentlyContinue) { & $add $f.FullName }
  }
  # Folders right under each drive's root (e.g. D:\chiaki-ng\nvngx_dlssnr.dll).
  foreach ($d in Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue) {
    if (-not $d.Root -or -not (Test-Path -LiteralPath $d.Root)) { continue }
    foreach ($f in Get-ChildItem -Path (Join-Path $d.Root '*\nvngx_dlssnr.dll') -File -ErrorAction SilentlyContinue) { & $add $f.FullName }
    foreach ($f in Get-ChildItem -Path (Join-Path $d.Root '*\*\nvngx_dlssnr.dll') -File -ErrorAction SilentlyContinue) { & $add $f.FullName }
  }
  # Builds that fit this card first, then the newest.
  return @($found | Sort-Object @{ Expression = { Test-NrFits $_ }; Descending = $true }, @{ Expression = { $_.Version }; Descending = $true })
}

function Get-NrOnline {
  # RHI's DLSS manifest: dlssnr = [{ version = "310.9.16 (20/30/40/50)", url = ".../nvngx_dlssnr_310.9.16.zip" }, ...]
  $m = Get-Json $RhiManifestUrl
  if (-not $m -or -not $m.dlssnr) { return $null }
  $list = foreach ($e in @($m.dlssnr)) {
    if ("$($e.version)" -notmatch '(\d+\.\d+(\.\d+){0,2})') { continue }
    $v = [version]$Matches[1]
    $label = ''
    if ("$($e.version)" -match '\(([^)]*)\)') { $label = $Matches[1] }
    $multi = $label -match '\d\d\s*/\s*\d\d'
    $fits = $false
    if ($script:Gpu.Mode -eq 'nvidia' -and $script:Gpu.Series -ge 20) {
      if ($label) { $fits = $label -match [string]$script:Gpu.Series } else { $fits = ($script:Gpu.Series -ge 50) }
    } else { $fits = $multi }
    if ($fits) { [pscustomobject]@{ Version = $v; Label = "$($e.version)"; Url = "$($e.url)"; Multi = $multi } }
  }
  # Newest first; at the same version the multi-generation build (the one tested with chiaki-ng) first.
  return @($list | Sort-Object @{ Expression = { $_.Version }; Descending = $true }, @{ Expression = { $_.Multi }; Descending = $true }) | Select-Object -First 1
}

function Get-NrDownload($online, [string]$tmp, [bool]$haveLocal = $false) {
  # Downloads the zip, checks it, returns the extracted DLL (Test-NrDll object) or $null.
  $name = Split-Path $online.Url -Leaf
  $zipPath = Join-Path $tmp $name
  if (-not (Save-Verified $online.Url $zipPath "DLSS NR $($online.Label)")) { return $null }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  try {
    $z = [IO.Compression.ZipFile]::OpenRead($zipPath)
    $e = @($z.Entries | Where-Object { $_.Name -ieq 'nvngx_dlssnr.dll' } | Sort-Object Length -Descending) | Select-Object -First 1
    if (-not $e) { $z.Dispose(); Warn "no nvngx_dlssnr.dll in $name"; return $null }
    $outDir = Join-Path $tmp 'dlssnr'
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $out = Join-Path $outDir 'nvngx_dlssnr.dll'
    [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
    $z.Dispose()
  } catch { Warn "could not unpack ${name}: $($_.Exception.Message)"; return $null }
  Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
  $n = Test-NrDll $out
  if (-not $n) { Warn "the file in $name is not NVIDIA's DLSS NR runtime"; return $null }
  $sha = (Get-FileHash -LiteralPath $n.Path -Algorithm SHA256).Hash.ToLowerInvariant()
  $pins = $NrPins["$($n.Version)"]
  if ($pins) {
    if ($pins -notcontains $sha) { Warn "DLSS NR $($n.Version) from the mirror is not the build tested with chiaki-ng (SHA-256 $($sha.Substring(0, 16))...): not used"; return $null }
    Ok "the same DLSS NR $($n.Version) build that was tested with chiaki-ng"
  } elseif ($n.NvSigned) { Ok "DLSS NR $($n.Version), signed by NVIDIA" }
  else {
    Warn "DLSS NR $($n.Version) is newer than the builds tested with chiaki-ng and not signed by NVIDIA (community build)."
    if (-not (Ask 'Use it anyway?' (-not $haveLocal))) { return $null }
  }
  return $n
}

function Get-BestNr([string]$tmp, $have) {
  # The best DLSS NR runtime for this card: a local copy, or a download when none is found or a newer one exists.
  # Returns a Test-NrDll object, or $null.
  Info 'Looking for nvngx_dlssnr.dll (DLSS 5) on this PC...'
  $local = @(Find-NrDll | Where-Object { Test-NrFits $_ })
  $best = $local | Select-Object -First 1
  if ($have -and (Test-NrFits $have) -and (-not $best -or $have.Version -ge $best.Version)) { $best = $have }
  if ($best) { Info ("found: {0} ({1}, {2} MB{3})" -f $best.Path, $best.Version, [math]::Round($best.Size / 1MB), $(if ($best.NvSigned) { ', NVIDIA-signed' } else { '' })) }
  $online = $null
  if ($CanDownload) {
    $online = Get-NrOnline
    if (-not $online) { Info "could not read RHI's DLSS list (no internet?)" }
  }
  if ($online -and (-not $best -or $online.Version -gt $best.Version)) {
    $why = 'none on this PC'
    if ($best) { $why = "newer than $($best.Version)" }
    Info ("DLSS NR {0} ({1}) is available from github.com/RankFTW/rhi-repo, the community mirror RHI uses (not NVIDIA)." -f $online.Label, $why)
    if (Ask 'Download it?' $true) {
      $dl = Get-NrDownload $online $tmp ([bool]$best)
      if ($dl) { Ok "downloaded DLSS NR $($dl.Version)"; return $dl }
    }
  }
  return $best
}

# ---------------------------------------------------------------- NVIDIA
function Setup-NvidiaNr([string]$tmp) {
  $dst = Join-Path $Dir 'nvngx_dlssnr.dll'
  # A NeuralHub loader left from an AMD setup sits between chiaki-ng and the driver on NVIDIA.
  $stubPath = Join-Path $Dir 'dxgi.dll'
  if ((Test-Path -LiteralPath $stubPath) -and (Test-Stub $stubPath)) {
    Warn 'There is a NeuralHub loader (dxgi.dll, for AMD cards) next to chiaki.exe. It should go on NVIDIA.'
    if (Ask 'Rename dxgi.dll to dxgi.dll.bak?' $true) {
      Move-Item -LiteralPath $stubPath -Destination "$stubPath.bak" -Force
      Ok 'renamed to dxgi.dll.bak'
    }
  }
  $have = $null
  if (Test-Path -LiteralPath $dst) { $have = Test-NrDll $dst }
  $best = Get-BestNr $tmp $have
  if (-not $best) {
    Warn 'No nvngx_dlssnr.dll (DLSS 5) found or downloaded. Put the file next to setup.cmd and run it again, or use -DlssNr "<path>".'
    Info 'Without it DLSS Frame Generation, DLSS Super Resolution and RTX VSR still work; only DLSS 5 neural rendering is unavailable.'
    return
  }
  if ($best.Version -lt $NrTested) { Warn "DLSS NR $($best.Version) is older than the version tested with chiaki-ng ($NrTested)." }
  if ($have -and $best.Path -eq $have.Path) { Ok "keeping nvngx_dlssnr.dll $($have.Version) next to chiaki.exe"; return }
  try {
    Copy-Item -LiteralPath $best.Path -Destination $dst -Force -ErrorAction Stop
    Ok "copied DLSS NR $($best.Version) next to chiaki.exe"
  } catch { Warn "copy failed: $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- AMD: NeuralHub
function Get-NeuralHub {
  $k = Get-ItemProperty 'HKCU:\Software\Danielblnc\NeuralHub' -ErrorAction SilentlyContinue
  if (-not $k) { return $null }
  $store = $k.StorePath
  if (-not $store) { $store = $k.'(default)' }
  if (-not $store -or -not (Test-Path -LiteralPath $store)) { return $null }
  $host_ = $null
  if ($k.RuntimePath) { $host_ = Join-Path $k.RuntimePath 'neuralhub_host.dll' }
  return [pscustomobject]@{
    Store = $store.TrimEnd('\'); Version = $k.RuntimeVersion; Abi = $k.RuntimeAbi
    HostOk = [bool]($host_ -and (Test-Path -LiteralPath $host_))
  }
}

function Install-NeuralHub([string]$tmp) {
  if (-not $CanDownload) { return $false }
  $rel = Get-Json "https://api.github.com/repos/$NeuralHubRepo/releases/latest"
  $a = $null
  if ($rel) { $a = @($rel.assets | Where-Object { $_.name -match '(?i)setup.*\.exe$' }) | Select-Object -First 1 }
  if (-not $a) { Warn "could not find NeuralHub's installer on github.com/$NeuralHubRepo"; return $false }
  Info ("NeuralHub {0}: {1} ({2} MB) from github.com/{3} (official releases)" -f $rel.tag_name, $a.name, [math]::Round($a.size / 1MB), $NeuralHubRepo)
  if (-not (Ask 'Download and install NeuralHub?' $true)) { return $false }
  $exe = Join-Path $tmp $a.name
  if (-not (Save-Verified $a.browser_download_url $exe "NeuralHub $($rel.tag_name)")) { return $false }
  Info 'installing NeuralHub (silent, for this Windows user)...'
  try { $p = Start-Process -FilePath $exe -ArgumentList '/S' -Wait -PassThru -ErrorAction Stop; Info "installer exit code $($p.ExitCode)" }
  catch { Warn "the installer did not run: $($_.Exception.Message)"; return $false }
  Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
  return [bool](Get-NeuralHub)
}

function Start-NeuralHubOnce {
  # NeuralHub's installer only copies the app. The app unpacks its runtime (neuralhub_host.dll) and registers it
  # in HKCU the first time it starts, so open it once and close it again.
  $k = Get-ItemProperty 'HKCU:\Software\Danielblnc\NeuralHub' -ErrorAction SilentlyContinue
  $exe = $null
  if ($k -and $k.'(default)') { $exe = Join-Path $k.'(default)' 'neuralhub.exe' }
  if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { $exe = Join-Path $env:LOCALAPPDATA 'Danielblnc\NeuralHub\neuralhub.exe' }
  if (-not (Test-Path -LiteralPath $exe)) { return }
  if (@(Get-Process neuralhub -ErrorAction SilentlyContinue).Count) { return }
  Info 'opening NeuralHub once so it sets up its runtime...'
  try { $p = Start-Process -FilePath $exe -PassThru -ErrorAction Stop } catch { Warn "could not start NeuralHub: $($_.Exception.Message)"; return }
  $ready = $false
  for ($i = 0; $i -lt 60 -and -not $p.HasExited; $i++) {
    Start-Sleep -Seconds 1
    $nh = Get-NeuralHub
    if ($nh -and $nh.HostOk -and $nh.Version) { $ready = $true; break }
  }
  if ($ready) { Ok 'NeuralHub set up its runtime' } else { Warn 'NeuralHub did not set up its runtime within a minute' }
  Start-Sleep -Seconds 3
  if (-not $p.HasExited) {
    $null = $p.CloseMainWindow()
    if (-not $p.WaitForExit(10000)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  }
}

function Get-ImportedDlls([string]$store) {
  # data\index.ini: sections [sr] [fg] [rr] [nr], each with File= / Sha256= / FileVersion=
  $res = @{}
  $ini = Join-Path $store 'data\index.ini'
  if (-not (Test-Path -LiteralPath $ini)) { return $res }
  $sec = ''
  foreach ($line in Get-Content -LiteralPath $ini) {
    if ($line -match '^\s*\[(\w+)\]\s*$') { $sec = $Matches[1].ToLowerInvariant(); continue }
    if ($sec -and $line -match '^\s*File\s*=\s*(.+?)\s*$') {
      if (Test-Path -LiteralPath (Join-Path $store ('data\' + $Matches[1]))) { $res[$sec] = $Matches[1] }
    }
    if ($sec -and $line -match '^\s*FileVersion\s*=\s*(.+?)\s*$') { $res[$sec + '_ver'] = $Matches[1] }
  }
  return $res
}

function Import-NhDll([string]$store, [string]$kind, [string]$src, [string]$models = '') {
  # What NeuralHub's Import does: data\<kind>-<sha256>.dll plus a [kind] section in data\index.ini.
  $data = Join-Path $store 'data'
  New-Item -ItemType Directory -Force -Path $data | Out-Null
  $sha = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToLowerInvariant()
  $file = "$kind-$sha.dll"
  $dst = Join-Path $data $file
  if (-not (Test-Path -LiteralPath $dst)) { Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop }
  $vi = (Get-Item -LiteralPath $src).VersionInfo
  $ver = '{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart
  $sec = @("[$kind]", "File=$file", "Sha256=$sha", "FileVersion=$ver", "Source=$src", ('Imported=' + (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') + 'Z'))
  if ($models) { $sec += "Models=$models" }
  $ini = Join-Path $data 'index.ini'
  $out = New-Object System.Collections.Generic.List[string]
  $skip = $false; $hasHeader = $false
  if (Test-Path -LiteralPath $ini) {
    foreach ($line in Get-Content -LiteralPath $ini) {
      if ($line -match '^\s*\[(\w+)\]\s*$') { $skip = ($Matches[1].ToLowerInvariant() -eq $kind) }
      elseif ($line -match '^\s*;') { $hasHeader = $true }
      if (-not $skip) { $out.Add($line) }
    }
  }
  if (-not $hasHeader) { $out.Insert(0, '; NeuralHub data index: the imported NVIDIA DLLs (the host reads File / Sha256 / FileVersion). Written by the manager.') }
  foreach ($l in $sec) { $out.Add($l) }
  [IO.File]::WriteAllText($ini, (($out -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
  return $ver
}

function Test-Stub([string]$path) {
  # NeuralHub's loader: a small DLL with the text "NeuralHub stub ABI <n> v<x.y.z>".
  if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
  try {
    $fi = Get-Item -LiteralPath $path -ErrorAction Stop
    if ($fi.Length -gt 2MB) { return $null }
    $txt = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($path))
    $m = [regex]::Match($txt, 'NeuralHub stub ABI (\d+) v([0-9.]+)')
    if ($m.Success) { return [pscustomobject]@{ Path = $path; Abi = $m.Groups[1].Value; Version = $m.Groups[2].Value } }
  } catch {}
  return $null
}

function Find-StubIn([string]$d) {
  if (-not $d -or -not (Test-Path -LiteralPath $d)) { return $null }
  foreach ($n in $StubNames) {
    $p = Join-Path $d $n
    if (Test-Path -LiteralPath $p) { $s = Test-Stub $p; if ($s) { return $s } }
  }
  return $null
}

function Get-StubFromManager([string]$store, [string]$tmp) {
  # neuralhub.exe carries the loader it installs into games; take it from the user's own install.
  $exe = Join-Path $store 'neuralhub.exe'
  if (-not (Test-Path -LiteralPath $exe)) { return $null }
  if (-not ('NhPe' -as [type])) {
    Add-Type @'
using System; using System.Collections.Generic;
public static class NhPe {
  public static List<long[]> Find(byte[] b) {
    var r = new List<long[]>();
    for (int i = 1; i + 0x40 < b.Length; i++) {
      if (b[i] != 0x4D || b[i + 1] != 0x5A) continue;
      int lf = BitConverter.ToInt32(b, i + 0x3C);
      if (lf < 0x40 || lf > 0x1000 || i + lf + 0x200 > b.Length) continue;
      if (b[i + lf] != 0x50 || b[i + lf + 1] != 0x45 || b[i + lf + 2] != 0 || b[i + lf + 3] != 0) continue;
      int nsec = BitConverter.ToUInt16(b, i + lf + 6), optsz = BitConverter.ToUInt16(b, i + lf + 20);
      int sec = i + lf + 24 + optsz; long end = 0;
      for (int s = 0; s < nsec && sec + 40 * (s + 1) <= b.Length; s++) {
        int o = sec + 40 * s; long sz = BitConverter.ToUInt32(b, o + 16), ptr = BitConverter.ToUInt32(b, o + 20);
        if (ptr + sz > end) end = ptr + sz;
      }
      if (end > 0 && i + end <= b.Length) r.Add(new long[] { i, end });
    }
    return r;
  }
}
'@
  }
  try { $b = [IO.File]::ReadAllBytes($exe) } catch { return $null }
  foreach ($pe in [NhPe]::Find($b)) {
    $len = [int]$pe[1]
    if ($len -gt 2MB) { continue }
    $seg = New-Object byte[] $len
    [Array]::Copy($b, [int]$pe[0], $seg, 0, $len)
    $out = Join-Path $tmp 'nh-loader.dll'
    [IO.File]::WriteAllBytes($out, $seg)
    $s = Test-Stub $out
    if ($s) { return $s }
  }
  return $null
}

function Get-SteamLibraries {
  $libs = @()
  $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
  if ($sp) {
    $sp = $sp -replace '/', '\'
    $libs += $sp
    $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
      foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
  }
  return @($libs | Where-Object { $_ } | Select-Object -Unique)
}

function Find-Loader([string]$store, [string]$tmp) {
  if ($LoaderDir) {
    $s = Find-StubIn $LoaderDir
    if ($s) { return $s }
    Warn "no NeuralHub loader in $LoaderDir"
  }
  $s = Get-StubFromManager $store $tmp
  if ($s) { Info 'loader taken from your NeuralHub install (neuralhub.exe)'; return $s }
  # Games NeuralHub installed into (games.json), then Steam libraries with a neuralhub.ini.
  $gj = Join-Path $store 'games.json'
  if (Test-Path -LiteralPath $gj) {
    try {
      foreach ($g in @((Get-Content -LiteralPath $gj -Raw | ConvertFrom-Json).games)) {
        $s = Find-StubIn $g.dir
        if ($s) { Info "loader found in game: $($g.name)"; return $s }
      }
    } catch {}
  }
  foreach ($lib in Get-SteamLibraries) {
    $common = Join-Path $lib 'steamapps\common'
    if (-not (Test-Path -LiteralPath $common)) { continue }
    Info "searching $common ..."
    foreach ($i in Get-ChildItem -LiteralPath $common -Filter 'neuralhub.ini' -Recurse -Depth 6 -File -ErrorAction SilentlyContinue) { $s = Find-StubIn $i.DirectoryName; if ($s) { return $s } }
  }
  return $null
}

# The settings lines of a neuralhub.ini (no comments, no blank lines), joined with '|', to compare files.
function Get-IniBody([string]$text) {
  (@($text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith(';') })) -join '|'
}

# The neuralhub.ini that runs fastest with chiaki-ng on AMD (tested on an RX 9070 XT): DLSS 5 with the small model (CC)
# before the upscale, DLSS-SR preset M, DLSS Frame Generation with the multiplier chiaki-ng asks for (Dynamic).
function Get-DefaultIniLines([bool]$dlssSr) {
  $lines = @(
    '[Compatibility]',
    'GpuSpoof=Streamline',
    '[DLSS-NR]',
    'Model=CC',
    'SkinStructureIntensity=1',
    'ToneIntensity=1',
    'Style=Natural',
    'ToneCurve=ACES',
    '[FrameGeneration]',
    'MultiplierMode=Dynamic',
    'Multiplier=3x')
  if ($dlssSr) { $lines += @('[Upscaling]', 'Provider=DLSS-SR', '[DLSS-SR]', 'Model=M') }
  return $lines
}

# What the 5.6 kit wrote; a neuralhub.ini still exactly like this was never changed in NeuralHub's panel.
$OldKitIniBodies = @('[Compatibility]|GpuSpoof=Streamline|[DLSS-NR]|Model=CC', '[Compatibility]|GpuSpoof=Streamline|[DLSS-NR]|Model=CC|[Upscaling]|Provider=DLSS-SR')

function Write-DefaultIni([string]$path, [bool]$dlssSr) {
  $lines = @(
    '; neuralhub.ini for chiaki-ng: overrides only. NeuralHub''s in-game panel (End while streaming) edits this file.',
    '; Written by the chiaki-ng DLSS 5 setup kit: the settings that run fastest with chiaki-ng on AMD.') + (Get-DefaultIniLines $dlssSr)
  [IO.File]::WriteAllText($path, (($lines -join "`r`n") + "`r`n"), (New-Object Text.ASCIIEncoding))
}

function Setup-NeuralHub([string]$tmp) {
  $nh = Get-NeuralHub
  if (-not $nh) {
    Warn 'NeuralHub (DLSS on AMD cards) is not installed.'
    if (Install-NeuralHub $tmp) { $nh = Get-NeuralHub }
  }
  while (-not $nh) {
    Info "Install NeuralHub yourself from https://github.com/$NeuralHubRepo/releases (0.9.0 or newer), then continue."
    if ($Yes) { Fail 'NeuralHub is not installed. Install it and run setup.cmd again.' }
    $a = Read-Host '    Press Enter when it is installed (q + Enter to quit)'
    if ($a -match '^\s*q') { Fail 'NeuralHub is not installed. Install it and run setup.cmd again.' }
    $nh = Get-NeuralHub
  }
  if (-not ($nh.HostOk -and $nh.Version)) { Start-NeuralHubOnce; $n2 = Get-NeuralHub; if ($n2) { $nh = $n2 } }
  Ok ("NeuralHub {0} (ABI {1}) in {2}" -f $nh.Version, $nh.Abi, $nh.Store)
  if (-not $nh.HostOk) { Warn "neuralhub_host.dll is missing from NeuralHub's runtime folder: open NeuralHub once so it repairs itself." }
  $mgr = @(Get-Process neuralhub -ErrorAction SilentlyContinue)
  if ($mgr.Count) {
    Warn 'The NeuralHub window is open: close it so it does not overwrite the DLL list the kit writes.'
    if (-not $Yes) { $null = Read-Host '    Press Enter when NeuralHub is closed' }
  }

  # DLSS DLLs in NeuralHub's store: DLSS NR (found or downloaded), DLSS SR and DLSS FG (they come with chiaki-ng).
  $dll = Get-ImportedDlls $nh.Store
  $haveNr = $null
  if ($dll.ContainsKey('nr')) { $haveNr = Test-NrDll (Join-Path $nh.Store ('data\' + $dll['nr'])) }
  $nr = Get-BestNr $tmp $haveNr
  if ($nr -and -not ($haveNr -and $nr.Path -eq $haveNr.Path)) {
    $models = ''
    if ($nr.Version -ge [version]'310.9.0.0') { $models = 'HT, CC' }
    try { $v = Import-NhDll $nh.Store 'nr' $nr.Path $models; Ok "imported DLSS NR $v into NeuralHub" } catch { Warn "import of DLSS NR failed: $($_.Exception.Message)" }
  } elseif ($haveNr) { Ok "NeuralHub has DLSS NR $($haveNr.Version)" }
  else { Warn 'No DLSS NR (nvngx_dlssnr.dll) for NeuralHub: DLSS 5 neural rendering will not run. Put the file next to setup.cmd and run it again.' }
  foreach ($k in @(@{ Kind = 'sr'; File = 'nvngx_dlss.dll'; What = 'DLSS Super Resolution' }, @{ Kind = 'fg'; File = 'nvngx_dlssg.dll'; What = 'DLSS Frame Generation' })) {
    $src = Join-Path $Dir $k.File
    $cur = $null
    if ($dll.ContainsKey($k.Kind)) { $cur = $dll[$k.Kind + '_ver'] }
    $srcVer = $null
    if (Test-Path -LiteralPath $src) { $vi = (Get-Item -LiteralPath $src).VersionInfo; $srcVer = [version]('{0}.{1}.{2}.{3}' -f $vi.FileMajorPart, $vi.FileMinorPart, $vi.FileBuildPart, $vi.FilePrivatePart) }
    if ($cur -and (-not $srcVer -or [version]$cur -ge $srcVer)) { Ok "NeuralHub has $($k.What) $cur"; continue }
    if (-not $srcVer) { Warn "$($k.File) is missing from $Dir"; continue }
    try { $v = Import-NhDll $nh.Store $k.Kind $src; Ok "imported $($k.What) $v into NeuralHub" } catch { Warn "import of $($k.What) failed: $($_.Exception.Message)" }
  }
  $dll = Get-ImportedDlls $nh.Store
  $dlssSr = ($Upscaler -eq 'DLSS-SR') -and $dll.ContainsKey('sr')

  # NeuralHub's loader next to chiaki.exe as dxgi.dll.
  $dst = Join-Path $Dir 'dxgi.dll'
  $have = $null
  if (Test-Path -LiteralPath $dst) { $have = Test-Stub $dst }
  $stub = Find-Loader $nh.Store $tmp
  if (-not $stub -and -not $have) {
    Fail "no NeuralHub loader found. Open NeuralHub, press Install for any game, then run setup.cmd again (or use -LoaderDir `"<game folder>`")."
  }
  if ($stub) {
    Info ("loader v{0}, ABI {1}" -f $stub.Version, $stub.Abi)
    if ($nh.Abi -and $stub.Abi -ne [string]$nh.Abi) { Warn "loader ABI ($($stub.Abi)) differs from the runtime ABI ($($nh.Abi)): update NeuralHub." }
    if ((Test-Path -LiteralPath $dst) -and -not $have) {
      Copy-Item -LiteralPath $dst -Destination "$dst.bak" -Force
      Warn "the old dxgi.dll in $Dir was not a NeuralHub loader: kept as dxgi.dll.bak"
    }
    $same = (Test-Path -LiteralPath $dst) -and ((Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $stub.Path).Hash)
    if ($same) { Ok 'dxgi.dll next to chiaki.exe is already this loader' }
    else { Copy-Item -LiteralPath $stub.Path -Destination $dst -Force; Ok 'copied the loader as dxgi.dll next to chiaki.exe' }
  } else { Ok "keeping the loader next to chiaki.exe (v$($have.Version))" }

  Update-NeuralHubIni (Join-Path $Dir 'neuralhub.ini') $dlssSr
}

# A new neuralhub.ini, or the 5.6 kit's one brought up to the current settings; one changed in NeuralHub's panel stays.
function Update-NeuralHubIni([string]$ini, [bool]$dlssSr) {
  $old = $null
  if (Test-Path -LiteralPath $ini) { $old = Get-IniBody ([IO.File]::ReadAllText($ini)) }
  if ($null -ne $old -and ($OldKitIniBodies -contains $old)) {
    $dlssSr = $dlssSr -and ($old -like '*Provider=DLSS-SR*')  # keep the upscaler picked then
  }
  if ($null -ne $old -and ($old -eq ((Get-DefaultIniLines $true) -join '|') -or $old -eq ((Get-DefaultIniLines $false) -join '|'))) {
    Ok 'neuralhub.ini already has the settings that run fastest with chiaki-ng'
  } elseif ($null -ne $old -and -not ($OldKitIniBodies -contains $old)) {
    Ok 'keeping the existing neuralhub.ini (your settings from the End panel)'
  } else {
    Write-DefaultIni $ini $dlssSr
    $up = 'FSR 4 (driver)'
    if ($dlssSr) { $up = 'DLSS-SR preset M' }
    $how = 'wrote'
    if ($null -ne $old) { $how = 'updated the kit''s old' }
    Ok "$how neuralhub.ini: DLSS 5 small model (CC), Natural, ACES; upscaler $up; DLSS Frame Generation multiplier Dynamic"
  }
}

# ---------------------------------------------------------------- RivaTuner
function Get-RtssDir {
  $d = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Unwinder\RTSS' -ErrorAction SilentlyContinue).InstallDir
  if (-not $d) { $d = Join-Path ${env:ProgramFiles(x86)} 'RivaTuner Statistics Server' }
  if (Test-Path -LiteralPath (Join-Path $d 'Profiles')) { return $d }
  return $null
}

function New-RtssProfileText([string]$global) {
  $out = New-Object System.Collections.Generic.List[string]
  $inHook = $false; $done = $false; $sawHook = $false
  foreach ($line in [IO.File]::ReadAllLines($global)) {
    if ($line -match '^\s*\[(.+)\]\s*$') {
      if ($inHook -and -not $done) { $out.Add('EnableHooking=0'); $done = $true }
      $inHook = ($Matches[1] -eq 'Hooking')
      if ($inHook) { $sawHook = $true }
      $out.Add($line); continue
    }
    if ($inHook -and $line -match '^\s*EnableHooking\s*=') { $out.Add('EnableHooking=0'); $done = $true; continue }
    $out.Add($line)
  }
  if ($inHook -and -not $done) { $out.Add('EnableHooking=0'); $done = $true }
  if (-not $sawHook) { $out.Add('[Hooking]'); $out.Add('EnableHooking=0') }
  return ($out -join "`r`n") + "`r`n"
}

function Setup-Rtss {
  $d = Get-RtssDir
  if (-not $d) { Ok 'no RivaTuner (MSI Afterburner): skipped'; return }
  $cfg = Join-Path $d 'Profiles\chiaki.exe.cfg'
  if (Test-Path -LiteralPath $cfg) {
    $hook = Select-String -LiteralPath $cfg -Pattern '^\s*EnableHooking\s*=\s*(\d+)' | Select-Object -First 1
    if ($hook -and $hook.Matches[0].Groups[1].Value -eq '0') { Ok 'RivaTuner already has a profile with hooking off for chiaki.exe' }
    else { Warn 'RivaTuner has a chiaki.exe profile with hooking on: chiaki-ng may crash a few seconds after start. In RivaTuner pick chiaki.exe and set Application detection level to None.' }
    return
  }
  Warn 'RivaTuner (MSI Afterburner) is installed: on AMD cards it crashes chiaki-ng a few seconds after start.'
  Info 'Fix: a chiaki.exe profile with hooking off (Afterburner then shows no FPS for chiaki-ng;'
  Info 'use chiaki-ng''s Stats Overlay: Ctrl+O -> Enhancement -> Stats Overlay).'
  if ($NoRtss -or -not (Ask 'Create that profile now (Windows asks for admin rights)?' $true)) { Info 'skipped.'; return }
  $global = Join-Path $d 'Profiles\Global'
  if (-not (Test-Path -LiteralPath $global)) { Warn "${global} not found: skipped."; return }
  $tmpCfg = Join-Path $env:TEMP 'chiaki.exe.cfg'
  [IO.File]::WriteAllText($tmpCfg, (New-RtssProfileText $global), (New-Object Text.ASCIIEncoding))
  $cmd = "Copy-Item -LiteralPath '{0}' -Destination '{1}' -Force" -f ($tmpCfg -replace "'", "''"), ($cfg -replace "'", "''")
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
  try { Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -EncodedCommand $enc" -ErrorAction Stop }
  catch { Warn 'no admin rights (did you press No?): the profile was not created.' }
  Remove-Item -LiteralPath $tmpCfg -Force -ErrorAction SilentlyContinue
  if (Test-Path -LiteralPath $cfg) { Ok "created $cfg (EnableHooking=0); delete it to undo" }
}

# ---------------------------------------------------------------- MFG Unlocker (RTX 20 / RTX 30)
function Test-MfgDll([string]$path) {
  # The VersionInfo of an MFG Unlocker DLL (whatever its file name), or $null.
  if (-not (Test-Path -LiteralPath $path)) { return $null }
  $vi = (Get-Item -LiteralPath $path).VersionInfo
  if ($vi.ProductName -ne 'MFG Unlocker') { return $null }
  return $vi
}

function Get-MfgZip([string]$tmp) {
  # The pinned MFG Unlocker zip: next to setup.cmd, or downloaded. Returns its path or $null.
  $local = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'MFGUnlocker*.zip' -File -ErrorAction SilentlyContinue)
  foreach ($z in $local) {
    if ((Get-FileHash -LiteralPath $z.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -eq $MfgZipSha) { Ok "found $($z.Name) next to setup.cmd"; return $z.FullName }
  }
  if (-not $CanDownload) { return $null }
  $out = Join-Path $tmp 'MFGUnlocker.zip'
  Info 'downloading MFG Unlocker 1.7.1 (3 MB) from github.com/dashdogy/MFG-Unlocker ...'
  if (-not (Save-Url $MfgUrl $out)) { Warn 'download of MFG Unlocker failed'; return $null }
  $got = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($got -ne $MfgZipSha) { Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue; Warn 'SHA-256 of the MFG Unlocker zip is not the one tested with chiaki-ng: file deleted'; return $null }
  Ok "SHA-256 matches the tested release ($($got.Substring(0, 16))...)"
  return $out
}

function Setup-MfgUnlocker([string]$tmp) {
  # chiaki-ng runs DLSS Frame Generation through NVIDIA Streamline (sl.*.dll next to chiaki.exe) when MFG Unlocker is
  # next to chiaki.exe as version.dll; Streamline's DLSS Frame Generation then runs on RTX 20 / RTX 30 cards.
  $script:MfgOn = $false
  $dst = Join-Path $Dir 'version.dll'
  if (-not (Test-Path -LiteralPath (Join-Path $Dir 'sl.interposer.dll'))) {
    Info 'this chiaki-ng build has no Streamline (sl.interposer.dll): Flow frame generation is used'
    return
  }
  if (Test-Path -LiteralPath $dst) {
    $vi = Test-MfgDll $dst
    if ($vi) { Ok "MFG Unlocker $($vi.ProductVersion) is next to chiaki.exe: DLSS Frame Generation runs through Streamline"; $script:MfgOn = $true }
    else { Warn "$dst is not MFG Unlocker: left as it is, Flow frame generation is used" }
    return
  }
  Info "RTX $($script:Gpu.Series) cards have no DLSS Frame Generation of their own. MFG Unlocker (github.com/dashdogy/MFG-Unlocker,"
  Info 'MIT licence, not made by NVIDIA) turns it on through NVIDIA Streamline (an RTX 3070 keeps 2x at 1080p, 4x at 720p). Without it,'
  Info 'chiaki-ng uses its own Flow frame generation.'
  # A DLL you saved yourself next to setup.cmd (MFGUnlocker.dll or version.dll) comes first.
  $src = $null
  foreach ($n in @('MFGUnlocker.dll', 'version.dll')) {
    $p = Join-Path $PSScriptRoot $n
    if (Test-MfgDll $p) { $src = $p; break }
  }
  if (-not $src -and -not $CanDownload) { Info 'no downloads (-Offline / -NoDownload) and no MFGUnlocker zip or DLL next to setup.cmd: Flow frame generation is used'; return }
  if (-not (Ask 'Use DLSS Frame Generation with MFG Unlocker?' $true)) { Info 'skipped: Flow frame generation is used'; return }
  if (-not $src) {
    $zip = Get-MfgZip $tmp
    if (-not $zip) { Info 'Flow frame generation is used'; return }
    $x = Join-Path $tmp 'mfg'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try { [IO.Compression.ZipFile]::ExtractToDirectory($zip, $x) } catch { Warn "could not unpack MFG Unlocker: $($_.Exception.Message)"; return }
    $src = @(Get-ChildItem -LiteralPath $x -Filter '*.dll' -Recurse -File | Where-Object { Test-MfgDll $_.FullName } | Select-Object -ExpandProperty FullName) | Select-Object -First 1
    if (-not $src) { Warn 'no MFG Unlocker DLL in the zip: Flow frame generation is used'; return }
  }
  try { Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop } catch { Warn "could not copy MFG Unlocker to ${dst}: $($_.Exception.Message)"; return }
  Ok "put MFG Unlocker $((Test-MfgDll $dst).ProductVersion) next to chiaki.exe as version.dll (delete it to go back to Flow frame generation)"
  $script:MfgOn = $true
}

# ---------------------------------------------------------------- chiaki-ng settings
function Set-ChiakiSettings {
  # chiaki-ng keeps its settings in HKCU\Software\Chiaki\Chiaki\settings (shared by every chiaki-ng copy on this PC).
  $k = $SettingsKey
  $mult = 2
  if ($script:Gpu.Hz -ge 120) { $mult = 4 }
  # DLSS Frame Generation: 1 on NVIDIA (it goes through D3D12 by itself next to DLSS 5), 5 (through D3D12) on AMD.
  # RTX 20 and RTX 30 have no DLSS Frame Generation of their own: with MFG Unlocker next to chiaki.exe chiaki-ng runs it
  # through Streamline (5, D3D12); without it they get chiaki-ng's own Flow frame generation (3), 2x to 4x on any GPU.
  $fg = 1; $fgName = 'NVIDIA DLSS Frame Generation'; $fgOk = @('1', '5')
  if ($script:Gpu.Mode -eq 'amd') { $fg = 5; $fgName = 'DLSS Frame Generation (D3D12)' }
  elseif ($script:Gpu.Mode -eq 'nvidia' -and $script:Gpu.Series -ge 20 -and $script:Gpu.Series -lt 40) {
    if ($script:MfgOn) { $fg = 5; $fgName = 'DLSS Frame Generation (D3D12, through Streamline with MFG Unlocker)' }
    else { $fg = 3; $fgName = "Flow Frame Generation (RTX $($script:Gpu.Series) cards have no DLSS Frame Generation without MFG Unlocker)"; $fgOk = @('3') }
  }
  $want = [ordered]@{
    neural_render          = @('String', 'true', 'DLSS Neural Rendering = DLSS 5 via D3D12')
    neural_render_upscale  = @('String', 'true', 'DLSS NR Upscaling = up to 2x toward the window')
    frame_gen_backend      = @('DWord', $fg, "Frame Generation = $fgName")
    frame_gen_last_backend = @('DWord', $fg, '')
    frame_gen_multiplier   = @('DWord', $mult, "Frame Generation Multiplier = ${mult}x")
  }
  # AMD (NeuralHub): the rest of the configuration that runs fastest with chiaki-ng (tested on an RX 9070 XT), written only
  # where chiaki-ng still has its own default; a value you chose stays. A 30 fps remote stream leaves the card room for
  # DLSS 5 and 4x frame generation (120 fps). On AMD NeuralHub runs the DLSS 5 model set in neuralhub.ini (CC).
  $tune = @()
  if ($script:Gpu.Mode -eq 'amd') {
    $want['resolution_remote_ps5'] = @('String', '1080p', 'Remote stream (over the internet) = 1080p')
    $want['fps_remote_ps5'] = @('DWord', 30, 'Remote stream = 30 fps (frame generation multiplies it)')
    $want['bitrate_local_ps5'] = @('DWord', 30000, 'Bitrate = 30 Mbps (local and remote)')
    $want['bitrate_remote_ps5'] = @('DWord', 30000, '')
    $want['neural_render_model'] = @('DWord', 1, 'DLSS NR model = HT')
    $want['rcas_strength'] = @('DWord', 60, 'Sharpening (RCAS) = 60')
    $want['frame_gen_flow_high_quality'] = @('String', 'true', 'Flow frame generation = high quality (when you switch to Flow)')
    $want['show_stream_stats'] = @('String', 'true', 'Stats overlay = on')
    $want['stream_stats_style'] = @('DWord', 3, 'Stats overlay style = Full (all stats, one enhancement per line)')
    $tune = @('resolution_remote_ps5', 'fps_remote_ps5', 'bitrate_local_ps5', 'bitrate_remote_ps5', 'neural_render_model',
      'rcas_strength', 'frame_gen_flow_high_quality', 'show_stream_stats', 'stream_stats_style')
  }
  $cur = Get-ItemProperty $k -ErrorAction SilentlyContinue
  $change = @($want.Keys | Where-Object {
      $v = $null
      if ($cur) { $v = $cur.$_ }
      if ($_ -like 'frame_gen_*backend') { return ($fgOk -notcontains "$v") }  # either DLSS FG choice is fine
      if ($_ -eq 'frame_gen_multiplier') { return ($null -eq $v) }                     # keep a multiplier you chose
      if ($tune -contains $_) { return ($null -eq $v) }                                # keep a value you chose
      return ("$v" -ne "$($want[$_][1])")
    })
  if (-not $change.Count) { Ok 'DLSS 5 and frame generation are already on in chiaki-ng'; return }
  Info 'chiaki-ng settings to turn on:'
  foreach ($n in $change) { if ($want[$n][2]) { Info "  $($want[$n][2])" } }
  if ($change -contains 'frame_gen_multiplier' -and $mult -eq 2) { Info "  (2x because the display runs at $($script:Gpu.Hz) Hz; 4x needs 120 Hz or more for a 30 fps stream)" }
  if ($NoSettings -or -not (Ask 'Turn them on now?' $true)) { Info 'skipped: set them in chiaki-ng -> Settings -> Video.'; return }
  if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
  foreach ($n in $change) { New-ItemProperty -Path $k -Name $n -PropertyType $want[$n][0] -Value $want[$n][1] -Force | Out-Null }
  if (@(Get-Process chiaki -ErrorAction SilentlyContinue).Count) { Warn 'chiaki-ng is running: restart it to use the new settings.' }
  if (@($change | Where-Object { $tune -contains $_ }).Count) { Ok 'turned on DLSS 5 and frame generation in chiaki-ng, with the stream settings that run fastest on AMD' }
  else { Ok 'turned on DLSS 5 and frame generation in chiaki-ng' }
}

# ---------------------------------------------------------------- shortcut
function New-Shortcuts {
  $exe = Join-Path $Dir 'chiaki.exe'
  $sh = New-Object -ComObject WScript.Shell
  foreach ($folder in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
    if (-not $folder) { continue }
    $lnk = $sh.CreateShortcut((Join-Path $folder 'chiaki-ng DLSS5.lnk'))
    $lnk.TargetPath = $exe
    $lnk.WorkingDirectory = $Dir
    $lnk.IconLocation = "$exe,0"
    $lnk.Description = 'chiaki-ng DLSS 5 (PS5 Remote Play)'
    $lnk.Save()
  }
  Ok 'created "chiaki-ng DLSS5" shortcuts on the desktop and in the Start menu'
}

# ---------------------------------------------------------------- main
function Main {
  Start-Log
  Say ''
  Say '=== chiaki-ng DLSS 5 setup (NVIDIA RTX, or AMD through NeuralHub) ===' 'White'
  Say "Install folder: $Dir"

  Step 1 'Checking this PC'
  if (-not [Environment]::Is64BitOperatingSystem) { Fail '64-bit Windows is needed.' }
  $script:Gpu = Get-GpuInfo
  if ($script:Gpu.Mode -eq 'nvidia') { Ok 'NVIDIA card: DLSS runs through the NVIDIA driver, no NeuralHub needed' }
  elseif ($script:Gpu.Mode -eq 'amd') { Ok 'AMD card: DLSS runs through NeuralHub' }
  else {
    Warn 'No AMD or NVIDIA card found: DLSS will not run, but chiaki-ng can still be installed.'
    if (-not (Ask 'Continue?' $false)) { Stop-Log; exit 1 }
  }
  Test-Driver $script:Gpu

  $tmp = Join-Path $env:TEMP ('chiaki-dlss5-setup-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Force -Path $tmp | Out-Null
  $n = 4
  try {
    Step 2 'Getting chiaki-ng DLSS 5'
    $b = Get-Build $tmp
    Test-Sum $b.Zip $b.Sums
    Step 3 "Installing to $Dir"
    Install-Build $b.Zip $tmp
    if ($script:Gpu.Mode -eq 'amd') {
      Step 4 'NeuralHub (DLSS on AMD cards)'
      Setup-NeuralHub $tmp
      Step 5 'RivaTuner / MSI Afterburner'
      Setup-Rtss
      $n = 6
    } elseif ($script:Gpu.Mode -eq 'nvidia') {
      Step 4 'DLSS 5 on NVIDIA (nvngx_dlssnr.dll)'
      Setup-NvidiaNr $tmp
      $n = 5
      if ($script:Gpu.Series -ge 20 -and $script:Gpu.Series -lt 40) {
        Step 5 "DLSS Frame Generation on RTX $($script:Gpu.Series) (MFG Unlocker)"
        Setup-MfgUnlocker $tmp
        $n = 6
      }
    }
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }

  if ($script:Gpu.Mode -ne 'other') {
    Step $n 'chiaki-ng settings'
    Set-ChiakiSettings
    $n++
  }
  Step $n 'Shortcuts'
  if ($NoShortcut) { Info 'skipped.' } else { New-Shortcuts }

  Say ''
  Say '=== Done ===' 'Green'
  Info "chiaki-ng: $(Join-Path $Dir 'chiaki.exe')"
  Info 'While streaming: Ctrl+O -> Enhancement -> Stats Overlay shows the FPS, DLSS 5 and frame generation.'
  if ($script:Gpu.Mode -eq 'amd') { Info 'End opens NeuralHub''s panel; the RTX settings button at the top right opens chiaki-ng''s.' }
  else { Info 'End (or the RTX settings button at the top right) opens chiaki-ng''s RTX settings panel.' }
  Info '4x frame generation needs a display at 4x the stream''s fps (a 30 fps stream: 120 Hz or more).'
  if ($script:MfgOn) {
    Info 'DLSS Frame Generation through MFG Unlocker runs while the chiaki-ng window has the focus. When the card cannot'
    Info 'keep up with the multiplier you chose (4x at 1080p on an RTX 3070), chiaki-ng lowers it by itself.'
  }
  Info 'If you registered your PS5 in chiaki-ng on this PC before, this copy uses it as is.'
  Info "Setup log: $script:LogPath"
  Stop-Log
  if (-not $NoLaunch -and (Ask 'Start chiaki-ng now?' $true)) { Start-Process -FilePath (Join-Path $Dir 'chiaki.exe') -WorkingDirectory $Dir }
}

if ($MyInvocation.InvocationName -ne '.') { Main }
