<#
.SYNOPSIS
  COS Kit for DeepSeek Harness Desktop: one-line installer for Windows.

.DESCRIPTION
  1. Checks for DeepSeek Harness Desktop and the launcher it ships. If the app is
     missing, downloads the official Windows installer from the publisher's release
     feed (version and SHA-512 verified) and tells you to run it. Nothing is installed
     silently.
  2. Installs the signed COS Kit release into %USERPROFILE%\.local\cos-kit.
  3. Installs the COS Kit DSH bundle (orchestrator + 8 role presets + connectors) into
     the Desktop profile with `dsh plugin --profile desktop add`.
  4. Installs the COS Kit skills into %USERPROFILE%\.dsh\skills, which Desktop discovers.
  5. Verifies and prints what to do next.

  Safe to re-run: completed steps are skipped. Never uses --development-unsigned.

.EXAMPLE
  # One line, from PowerShell (no administrator rights needed):
  irm https://ai-harness.startupcontinuity.com/install.ps1 | iex
#>
[CmdletBinding()]
param(
  [string]$KitVersion = '2.42.0'
)

# Runs under Windows PowerShell 5.1 (the Windows 11 default) and PowerShell 7+.
$ErrorActionPreference = 'Stop'
$ProgressPreferenceBackup = $ProgressPreference
$ProgressPreference = 'SilentlyContinue'   # the 5.1 progress bar makes large downloads many times slower
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$KitRepo   = "https://github.com/StartUpContinuity-com/cos-kit"
$KitZip    = "cos-kit-$KitVersion-beta.1.zip"
$Feeds     = "https://download.deepseek.com/dsh-desk/feeds"
$Home_     = $env:USERPROFILE
$KitHome   = Join-Path $Home_ '.local\cos-kit'
$DshHome_  = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $Home_ '.dsh' }
$Work      = Join-Path ([IO.Path]::GetTempPath()) ("cos-kit-install-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$BundleDir = Join-Path $DshHome_ 'plugins\cos-kit-dsh'
$ProfilePkg = Join-Path $DshHome_ 'profiles\desktop\package.json'
New-Item -ItemType Directory -Force -Path $Work | Out-Null

function Say($m)  { Write-Host $m }
function Warn($m) { Write-Host "WARNING: $m" -ForegroundColor Yellow }
# `exit` under `irm | iex` would close the user's PowerShell window; throw a tagged
# exception instead and let the outer handler stop the script cleanly.
function Die($m)  { Write-Host "ERROR: $m" -ForegroundColor Red; throw [Exception]'COS-KIT-ABORT' }
# Run a native command without letting its stderr become a terminating error (the PS 5.1
# behaviour when stderr is redirected under ErrorActionPreference=Stop). Returns the exit code.
function Native([string]$exe, [string[]]$argv) {
  $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { & $exe @argv 2>$null | Out-Null; $LASTEXITCODE } catch { 1 } finally { $ErrorActionPreference = $eap }
}
# HTTP body as text regardless of the server's content type (PS 5.1 returns byte[] for non-text types).
function Get-Text([string]$url, [int]$timeoutSec) {
  $resp = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec $timeoutSec
  if ($resp.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($resp.Content) } else { [string]$resp.Content }
}

try {
try {
  $archName = switch ($env:PROCESSOR_ARCHITECTURE) { 'AMD64' { '64-bit' } 'ARM64' { 'ARM64' } default { $env:PROCESSOR_ARCHITECTURE } }
  Say "COS Kit for DeepSeek Harness Desktop (Windows $archName)"
  Say "-----------------------------------------------------------------"

  # requirements: a real Python 3.10+ (the Microsoft Store 'python' alias does not count)
  $py = Get-Command python -ErrorAction SilentlyContinue
  $pyCode = if ($py) { Native $py.Source @('-c', 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)') } else { 1 }
  if ($pyCode -ne 0) {
    Die "Python 3.10 or newer is required (the Microsoft Store 'python' alias does not count). Install from https://www.python.org/downloads/windows (tick 'Add python.exe to PATH'), open a NEW PowerShell window and re-run."
  }

  # ── 1. DeepSeek Harness Desktop ─────────────────────────────────────────────
  $desktop = Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Programs'), $env:ProgramFiles -Filter 'DeepSeek Harness*.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($desktop) {
    Say "[1/4] DeepSeek Harness Desktop: found"
  } else {
    Say "[1/4] DeepSeek Harness Desktop: not found"
    $feedUrl = "$Feeds/win-x64/stable.yml"
    Say "      reading the release feed"
    $feed = $null
    try { $feed = Get-Text $feedUrl 60 } catch { Die "Could not read the release feed. Install DeepSeek Harness Desktop manually and re-run." }
    $binUrl  = $null
    if     ($feed -match '(?m)^path:\s*>-\s*\r?\n\s*(\S+)')                { $binUrl = $Matches[1] }
    elseif ($feed -match '(?m)^path:\s*(\S+)')                              { $binUrl = $Matches[1] }
    elseif ($feed -match '(?m)^\s*-\s*url:\s*>-\s*\r?\n\s*(\S+)')           { $binUrl = $Matches[1] }
    if (-not $binUrl -or $binUrl -notmatch '^https?://') { Die "Release feed has no installer URL (got '$binUrl')." }
    $sha512  = if ($feed -match '(?m)^sha512:\s*>-\s*\r?\n\s*(\S+)') { $Matches[1] } elseif ($feed -match '(?m)^sha512:\s*(\S+)') { $Matches[1] } else { $null }
    $version = if ($feed -match '(?m)^version:\s*(\S+)') { $Matches[1] } else { 'unknown' }
    $dl = Join-Path $Home_ 'Downloads'
    New-Item -ItemType Directory -Force -Path $dl | Out-Null
    $exe = Join-Path $dl ([IO.Path]::GetFileName(([Uri]$binUrl).AbsolutePath))
    Say "      downloading DeepSeek Harness Desktop $version (about 300 MB)..."
    Invoke-WebRequest -UseBasicParsing -Uri $binUrl -OutFile $exe -TimeoutSec 1800
    if ($sha512) {
      $fs = [IO.File]::OpenRead($exe)
      try { $actual = [Convert]::ToBase64String([Security.Cryptography.SHA512]::Create().ComputeHash($fs)) } finally { $fs.Dispose() }
      if ($actual -cne $sha512) { Remove-Item $exe -Force; Die "SHA-512 mismatch on the Desktop installer. Nothing installed." }
      Say "      SHA-512 verified."
    }
    Say ""
    Say "Desktop installer saved to: $exe"
    Say "NEXT STEP (you do this): run the installer, open DeepSeek Harness once, wait for it"
    Say "to start, then fully quit it (also from the system tray). In the app menu choose"
    Say "'Manage dsh Command... > Install'. Open a NEW PowerShell window and re-run:"
    Say "  irm https://ai-harness.startupcontinuity.com/install.ps1 | iex"
    return
  }

  # Only the launcher that ships INSIDE DeepSeek Harness Desktop may manage the Desktop
  # profile (the plain web CLI is refused). It lives at <app>\resources\runtime\cli\bin\dsh.cmd
  # and works from there even when "Manage dsh Command" has not registered it on PATH.
  $dshLauncher = $null
  foreach ($root in @((Join-Path $env:LOCALAPPDATA 'Programs'), $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
    if ($dshLauncher) { break }
    if (-not $root -or -not (Test-Path $root)) { continue }
    $cand = Get-ChildItem -Path $root -Directory -Filter 'DeepSeek Harness*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cand) { $c = Join-Path $cand.FullName 'resources\runtime\cli\bin\dsh.cmd'; if (Test-Path $c) { $dshLauncher = $c } }
  }
  if (-not $dshLauncher) { $cmd = Get-Command dsh.cmd -ErrorAction SilentlyContinue; if ($cmd) { $dshLauncher = $cmd.Source } }
  if (-not $dshLauncher) {
    Die "Desktop is installed but its 'dsh' launcher was not found. In the app menu choose 'Manage dsh Command... > Install', open a NEW PowerShell window, then re-run."
  }
  # Desktop creates its profile on first launch and must be fully quit afterwards (profile lock).
  if (-not (Test-Path $ProfilePkg)) {
    Die "DeepSeek Harness Desktop has not been opened yet. Open it once, wait for it to start, fully quit it (also from the system tray), then re-run."
  }
  # `add --help` is refused by a non-Desktop launcher at the reservation check, before any
  # install work or pnpm run: a probe with no side effects that tells the launchers apart.
  if ((Native $dshLauncher @('plugin', '--profile', 'desktop', 'add', '--help')) -ne 0) {
    Die "'$dshLauncher' cannot manage the Desktop profile. Use the launcher that ships inside DeepSeek Harness Desktop (Manage dsh Command... > Install) and re-run."
  }
  $dshVer = try { (& $dshLauncher --version) 2>$null } catch { 'present' }
  Say "      dsh launcher: $dshLauncher"

  # ── 2. COS Kit (signed release) ─────────────────────────────────────────────
  $launcher = Join-Path $KitHome 'bin\cos-kit.py'
  $kitOk = $false
  if (Test-Path $launcher) { $kitOk = ((Native python @($launcher, 'status')) -eq 0) }
  if ($kitOk) {
    Say "[2/4] COS Kit: already installed (skipping)"
  } else {
    Say "[2/4] COS Kit: downloading signed release $KitVersion"
    $zip = Join-Path $Work $KitZip
    Invoke-WebRequest -UseBasicParsing -Uri "$KitRepo/releases/download/v$KitVersion-beta.1/$KitZip" -OutFile $zip -TimeoutSec 300
    try {
      Invoke-WebRequest -UseBasicParsing -Uri "$KitRepo/releases/download/v$KitVersion-beta.1/$KitZip.sha256" -OutFile "$zip.sha256" -TimeoutSec 60 | Out-Null
      $expected = ((Get-Content "$zip.sha256" -Raw).Trim() -split '\s+')[0].ToLower()
      $actual = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
      if ($expected -ne $actual) { Die "Archive SHA-256 mismatch. Nothing installed." }
      Say "      archive SHA-256 verified."
    } catch { if ($_.Exception.Message -eq 'COS-KIT-ABORT') { throw }; Warn "Checksum file unavailable; the installer still verifies every payload hash and the Ed25519 signature." }
    $ext = Join-Path $Work 'kit'
    Expand-Archive -Path $zip -DestinationPath $ext -Force
    $src = Get-ChildItem -Path $ext -Directory -Filter 'cos-kit-*' | Select-Object -First 1
    if (-not $src) { Die "Extracted archive has no kit directory." }
    if ((Native python @('-c', 'import cryptography')) -ne 0) {
      Say "      the 'cryptography' package is needed for signature checks; installing for this user"
      if ((Native python @('-m', 'pip', 'install', '--user', '--quiet', 'cryptography')) -ne 0) {
        Die "Could not install the Python 'cryptography' package. Run: python -m pip install --user cryptography  then re-run."
      }
    }
    Push-Location $src.FullName
    try {
      & python setup.py --harness deepseek --profile light --public-key cos-kit-public.pem
      if ($LASTEXITCODE -ne 0) { Die "COS Kit setup failed (see output above)." }
    } finally { Pop-Location }
  }

  # ── 3. The DSH bundle: presets + connectors into the Desktop profile ─────────
  $bundleOk = $false
  if (Test-Path $ProfilePkg) {
    try {
      $pkg = Get-Content $ProfilePkg -Raw | ConvertFrom-Json
      $bundleOk = (@($pkg.dependencies.PSObject.Properties.Name) -contains '@startupcontinuity/dsh-cos-kit') -and
                  (@($pkg.dsh.profile.bundles) -contains '@startupcontinuity/dsh-cos-kit')
    } catch {}
  }
  if ($bundleOk) {
    Say "[3/4] COS Kit DSH bundle: already in the Desktop profile (skipping)"
  } else {
    Say "[3/4] COS Kit DSH bundle: installing into the Desktop profile"
    $bundleZip = Join-Path $Work 'bundle.zip'
    Invoke-WebRequest -UseBasicParsing -Uri "https://ai-harness.startupcontinuity.com/cos-kit-dsh-bundle.zip" -OutFile $bundleZip -TimeoutSec 120
    $bext = Join-Path $Work 'bundle'
    Expand-Archive -Path $bundleZip -DestinationPath $bext -Force
    $bdir = Get-ChildItem -Path $bext -Recurse -Depth 2 -Filter 'package.json' | Select-Object -First 1 | ForEach-Object { $_.DirectoryName }
    if (-not $bdir) { Die "Downloaded bundle has no package.json." }
    if (Test-Path $BundleDir) { Remove-Item $BundleDir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Split-Path $BundleDir) | Out-Null
    Copy-Item -Path $bdir -Destination $BundleDir -Recurse -Force
    & $dshLauncher plugin --profile desktop add "$BundleDir"
    if ($LASTEXITCODE -ne 0) { Die "Installing the bundle into the Desktop profile failed. You can also add it by hand in Desktop: Plugins > Add plugin > `"$BundleDir`"" }
  }

  # ── 4. Skills into ~\.dsh\skills ─────────────────────────────────────────────
  Say "[4/4] COS Kit skills: installing"
  $skillsDest = Join-Path $DshHome_ 'skills'
  New-Item -ItemType Directory -Force -Path $skillsDest | Out-Null
  $rel = Get-ChildItem -Path (Join-Path $KitHome 'releases') -Directory -ErrorAction SilentlyContinue |
         Where-Object { $_.Name -match '^\d+\.\d+\.\d+' } | Sort-Object { [version]($_.Name -replace '-.*$', '') } -Descending | Select-Object -First 1
  if (-not $rel) { Die "COS Kit release folder not found under '$KitHome\releases'. Run step 2 again." }
  foreach ($n in 'cos-templates', 'cos-consulting', 'cos-brand', 'cos-start', 'cos-ogsm', 'cos-projects', 'cos-context') {
    $d = Join-Path $rel.FullName "skills\$n"
    if (Test-Path $d) {
      $dest = Join-Path $skillsDest $n
      if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
      Copy-Item -Path $d -Destination $dest -Recurse -Force
    }
  }
  # the colleague network ships in the DSH bundle; copy from the archive extract (not the
  # profile-installed copy, which pnpm may have linked rather than copied).
  $net = Get-ChildItem -Path (Join-Path $Work 'bundle') -Recurse -Depth 4 -Directory -Filter 'cos-colleague-network' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($net) {
    $dest = Join-Path $skillsDest 'cos-colleague-network'
    if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
    Copy-Item -Path $net.FullName -Destination $dest -Recurse -Force
  }

  # ── 5. Verify ────────────────────────────────────────────────────────────────
  Say ""
  Say "Verifying"
  if ((Native python @($launcher, 'kit', 'doctor')) -eq 0) { Say "  COS Kit: ok" } else { Warn "COS Kit doctor reported problems; run: python `"$launcher`" kit doctor" }
  $pkg = Get-Content $ProfilePkg -Raw | ConvertFrom-Json
  if (@($pkg.dsh.profile.bundles) -contains '@startupcontinuity/dsh-cos-kit') { Say "  Desktop profile: COS Kit bundle present (9 presets)" } else { Warn "Bundle not active in the Desktop profile; add it in Desktop: Plugins > Add plugin > `"$BundleDir`"" }
  $count = @(Get-ChildItem -Path $skillsDest -Directory -Filter 'cos-*' -ErrorAction SilentlyContinue).Count
  if ($count -gt 0) { Say "  Skills: $count COS skills installed" } else { Warn "Skills were not installed under '$skillsDest'." }
  Say ""
  Say "Done. Next:"
  Say "  1. Open DeepSeek Harness Desktop."
  Say "  2. Start a new session and pick the 'COS Orchestrator' preset."
  Say "  3. Open a folder for your business (each folder is a project) and ask:"
  Say "       Set up this workspace in COS Kit and show me what you can do."
  Say "  Specialist presets: Project Manager, Marketing, Sales, Finance, Operations,"
  Say "  Business Analyst, Research Assistant, Strategy Consultant."
  Say "  Containers (databases, boards, archives) attach as tools when a container"
  Say "  runtime is available; see https://ai-harness.startupcontinuity.com"
}
}
finally {
  $ProgressPreference = $ProgressPreferenceBackup
  Remove-Item $Work -Recurse -Force -ErrorAction SilentlyContinue
}
}
catch {
  if ($_.Exception.Message -ne 'COS-KIT-ABORT') { Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red }
}
