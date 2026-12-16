#!/bin/sh
# COS Kit for DeepSeek Harness Desktop: one-line installer for Linux and macOS.
#
# What it does, in order, stopping for the user where a human must act:
#   1. Checks for DeepSeek Harness Desktop (and the `dsh` command it can install).
#      If missing, downloads the official installer for this platform from the
#      publisher's release feed (version and SHA-512 verified) and tells the user
#      to run it. Nothing is installed silently.
#   2. Installs the signed COS Kit release into ~/.local/cos-kit (signature-checked).
#   3. Installs the COS Kit DSH bundle (orchestrator + 8 role presets + connectors)
#      into the Desktop profile with `dsh plugin --profile desktop add`.
#   4. Installs the COS Kit skills (templates, consulting, brand, colleague network)
#      into ~/.dsh/skills, where Desktop discovers them on every OS.
#   5. Verifies and prints what to do next.
#
# Usage (one line):
#   curl -fsSL https://ai-harness.startupcontinuity.com/install.sh | sh
#
# Safe to re-run: completed steps are skipped. Never uses --development-unsigned.
set -eu

KIT_VERSION="2.42.0"
KIT_REPO="https://github.com/StartUpContinuity-com/cos-kit"
KIT_ZIP="cos-kit-${KIT_VERSION}-beta.1.zip"
FEEDS="https://download.deepseek.com/dsh-desk/feeds"
OS="$(uname -s)"
ARCH="$(uname -m)"
WORK="${TMPDIR:-/tmp}/cos-kit-install-$$"
HOME_DIR="${HOME:?}"
KIT_HOME="$HOME_DIR/.local/cos-kit"
DSH_HOME_DIR="${DSH_HOME:-$HOME_DIR/.dsh}"

say() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT INT TERM
mkdir -p "$WORK"

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed. $2"; }
need curl "Install curl and re-run."
need python3 "Install Python 3.10 or newer and re-run. On macOS: brew install python@3; on Debian/Ubuntu: sudo apt install python3."
need unzip "Install unzip and re-run. On macOS it is built in; on Debian/Ubuntu: sudo apt install unzip."

say "COS Kit for DeepSeek Harness Desktop ($OS $ARCH)"
say "------------------------------------------------"

# ── 1. DeepSeek Harness Desktop ────────────────────────────────────────────────
desktop_present() {
  case "$OS" in
    Darwin) [ -d "/Applications/DeepSeek Harness.app" ] || [ -d "$HOME_DIR/Applications/DeepSeek Harness.app" ] ;;
    *) command -v deepseek-harness >/dev/null 2>&1 || ls "$HOME_DIR/Applications"/*.AppImage /opt/*/deepseek-harness* >/dev/null 2>&1 \
         || [ -x "$HOME_DIR/Applications/DeepSeek Harness/resources/runtime/cli/bin/dsh" ] || [ -x "/opt/DeepSeek Harness/resources/runtime/cli/bin/dsh" ] ;;
  esac
}

desktop_download() {
  case "$OS/$ARCH" in
    Darwin/arm64) target="mac-arm64"; feed="stable-mac.yml"; ext="zip" ;;
    Darwin/x86_64) target="mac-x64";  feed="nightly-mac.yml"; ext="zip"
      warn "No stable macOS Intel build yet; using the nightly feed. Apple Silicon has a stable build." ;;
    Linux/x86_64)  target="linux-x64"; feed="nightly-linux.yml"; ext="AppImage"
      warn "Linux Desktop builds are nightly (pre-release). Treat as evaluation only." ;;
    *) die "No DeepSeek Harness Desktop build for $OS $ARCH. Windows: use install.ps1. macOS: Apple Silicon or Intel." ;;
  esac
  url="$FEEDS/$target/$feed"
  say "Reading release feed: $url"
  feedfile="$WORK/feed.yml"
  curl -fsSL --max-time 60 "$url" -o "$feedfile" || die "No DeepSeek Harness Desktop build is published for $target yet (feed $feed returned an error). Windows and Apple Silicon Macs have stable builds; for Linux, install Desktop from a nightly AppImage if you have one, or wait for the Linux release, then re-run."
  path="$(python3 - "$feedfile" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
m = re.search(r'^path: >-\n\s+(\S+)', text, re.M) or re.search(r'^path: (\S+)', text, re.M)
sha = re.search(r'^sha512: >-\n\s+(\S+)', text, re.M) or re.search(r'^sha512: (\S+)', text, re.M)
ver = re.search(r'^version: (\S+)', text, re.M)
print(f"{m.group(1) if m else ''} {sha.group(1) if sha else ''} {ver.group(1) if ver else ''}")
PY
)"
  set -- $path
  bin_url="$1"; sha512_expected="$2"; version="$3"
  [ -n "$bin_url" ] || die "Release feed has no installer path."
  bin_file="$WORK/$(basename "$bin_url")"
  say "Downloading DeepSeek Harness Desktop $version ($(basename "$bin_url"))..."
  curl -fL --progress-bar --max-time 1800 "$bin_url" -o "$bin_file" || die "Download failed."
  if [ -n "$sha512_expected" ] && command -v sha512sum >/dev/null 2>&1; then
    sha512_actual="$(sha512sum "$bin_file" | cut -d' ' -f1 | tr 'a-f' 'A-F' | xxd -r -p | base64 | tr -d '\n')"
    [ "$sha512_actual" = "$sha512_expected" ] || die "SHA-512 mismatch on the Desktop installer. Nothing installed."
    say "SHA-512 verified."
  elif [ -n "$sha512_expected" ]; then
    python3 - "$bin_file" "$sha512_expected" <<'PY' || die "SHA-512 mismatch on the Desktop installer. Nothing installed."
import base64, hashlib, sys
digest = base64.b64encode(hashlib.sha512(open(sys.argv[1], 'rb').read()).digest()).decode()
sys.exit(0 if digest == sys.argv[2] else 1)
PY
    say "SHA-512 verified."
  fi
  dest="$HOME_DIR/Downloads"
  mkdir -p "$dest"; mv "$bin_file" "$dest/"
  say ""
  say "Desktop installer saved to: $dest/$(basename "$bin_url")"
  say "NEXT STEP (you do this): open the installer, install DeepSeek Harness, launch it,"
  say "then in the app menu choose 'Manage dsh Command... > Install'. Then re-run this script."
  say "Re-run: curl -fsSL https://ai-harness.startupcontinuity.com/install.sh | sh"
  exit 0
}

if desktop_present; then
  say "[1/4] DeepSeek Harness Desktop: found"
else
  say "[1/4] DeepSeek Harness Desktop: not found"
  desktop_download
fi

# Only the launcher that ships INSIDE DeepSeek Harness Desktop may manage the Desktop
# profile (the plain web CLI is refused: "profile desktop is managed exclusively by the
# Electron application"). The launcher lives at <app>/resources/runtime/cli/bin/dsh and
# works from there even when "Manage dsh Command" has not registered it on PATH.
find_dsh_launcher() {
  case "$OS" in
    Darwin)
      for app in "/Applications/DeepSeek Harness.app" "$HOME_DIR/Applications/DeepSeek Harness.app"; do
        [ -x "$app/Contents/Resources/runtime/cli/bin/dsh" ] && { echo "$app/Contents/Resources/runtime/cli/bin/dsh"; return 0; }
      done ;;
    *)
      for app in "$HOME_DIR/Applications/DeepSeek Harness" "/opt/DeepSeek Harness" "/opt/deepseek-harness" "/usr/lib/deepseek-harness"; do
        [ -x "$app/resources/runtime/cli/bin/dsh" ] && { echo "$app/resources/runtime/cli/bin/dsh"; return 0; }
      done
      # AppImage: mount-free lookup of the bundled launcher is not possible; rely on PATH.
      ;;
  esac
  command -v dsh 2>/dev/null || return 1
}
DSH_LAUNCHER="$(find_dsh_launcher || true)"
if [ -z "$DSH_LAUNCHER" ]; then
  die "DeepSeek Harness Desktop is installed but its 'dsh' launcher was not found. In the app menu choose 'Manage dsh Command... > Install', open a NEW terminal, then re-run this script."
fi
# `add --help` is refused by a non-Desktop launcher at the reservation check, before any
# install work or pnpm run: a probe with no side effects that tells the launchers apart.
# It needs an initialised profile, so the first-launch check comes first.
if [ ! -f "$DSH_HOME_DIR/profiles/desktop/package.json" ]; then
  die "DeepSeek Harness Desktop has not been opened yet. Open it once, wait for it to start, fully quit it (not just close the window), then re-run this script."
fi
if ! "$DSH_LAUNCHER" plugin --profile desktop add --help >/dev/null 2>&1; then
  die "'$DSH_LAUNCHER' cannot manage the Desktop profile. Use the launcher that ships inside DeepSeek Harness Desktop (Manage dsh Command... > Install) and re-run."
fi
dsh() { "$DSH_LAUNCHER" "$@"; }
say "      dsh launcher: $DSH_LAUNCHER ($("$DSH_LAUNCHER" --version 2>/dev/null || echo present))"

# ── 2. COS Kit (signed release) ────────────────────────────────────────────────
if [ -x "$KIT_HOME/bin/cos-kit.py" ] && python3 "$KIT_HOME/bin/cos-kit.py" status >/dev/null 2>&1; then
  say "[2/4] COS Kit: already installed at $KIT_HOME (skipping)"
else
  say "[2/4] COS Kit: downloading signed release $KIT_VERSION"
  curl -fsSL --max-time 300 "$KIT_REPO/releases/download/v${KIT_VERSION}-beta.1/$KIT_ZIP" -o "$WORK/$KIT_ZIP" \
    || die "Could not download $KIT_ZIP from the GitHub release."
  curl -fsSL --max-time 60 "$KIT_REPO/releases/download/v${KIT_VERSION}-beta.1/$KIT_ZIP.sha256" -o "$WORK/$KIT_ZIP.sha256" 2>/dev/null \
    && (cd "$WORK" && grep -q "$(sha256sum "$KIT_ZIP" | cut -d' ' -f1)" "$KIT_ZIP.sha256") \
    && say "      archive SHA-256 verified." || warn "Checksum file unavailable; the installer still verifies every payload hash and the Ed25519 signature."
  (cd "$WORK" && unzip -q "$KIT_ZIP")
  src="$(ls -d "$WORK"/cos-kit-"$KIT_VERSION"* | head -1)"
  [ -n "$src" ] || die "Extracted archive has no kit directory."
  python3 -c "import cryptography" 2>/dev/null || {
    say "      the 'cryptography' package is needed for signature checks; installing for this user"
    python3 -m pip install --user --quiet cryptography 2>/dev/null || die "Install the Python 'cryptography' package (python3 -m pip install --user cryptography) and re-run."
  }
  (cd "$src" && python3 setup.py --harness deepseek --profile light --public-key cos-kit-public.pem) || die "COS Kit setup failed (see output above)."
fi

# ── 3. The DSH bundle: presets + connectors into the Desktop profile ───────────
BUNDLE_SRC="${COS_BUNDLE_SRC:-https://ai-harness.startupcontinuity.com/cos-kit-dsh-bundle.zip}"
bundle_installed() { python3 - "$DSH_HOME_DIR/profiles/desktop/package.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
name = '@startupcontinuity/dsh-cos-kit'
sys.exit(0 if name in d.get('dependencies', {}) and name in (d.get('dsh', {}).get('profile', {}).get('bundles', [])) else 1)
PY
}
if bundle_installed; then
  say "[3/4] COS Kit DSH bundle: already in the Desktop profile (skipping)"
else
  say "[3/4] COS Kit DSH bundle: installing into the Desktop profile"
  if [ -n "${COS_BUNDLE_DIR:-}" ]; then
    bdir="$COS_BUNDLE_DIR"
  else
    curl -fsSL --max-time 120 "$BUNDLE_SRC" -o "$WORK/bundle.zip" || die "Could not download the COS Kit DSH bundle."
    (cd "$WORK" && unzip -q bundle.zip -d bundle)
    bdir="$(find "$WORK/bundle" -maxdepth 2 -name package.json -exec dirname {} \; | head -1)"
  fi
  [ -n "$bdir" ] || die "Downloaded bundle has no package.json."
  install_dir="$HOME_DIR/.dsh/plugins/cos-kit-dsh"
  rm -rf "$install_dir"; mkdir -p "$(dirname "$install_dir")"; cp -R "$bdir" "$install_dir"
  (cd "$install_dir" && dsh plugin --profile desktop add "file:$install_dir") || die "Installing the bundle into the Desktop profile failed. You can also add it by hand in Desktop: Plugins > Add plugin > $install_dir"
fi

# ── 4. Skills into ~/.dsh/skills (discovered on every OS) ──────────────────────
say "[4/4] COS Kit skills: installing into $DSH_HOME_DIR/skills"
skills_src="$KIT_HOME/releases"/*/skills
if [ -d "$DSH_HOME_DIR/skills" ] && ls "$DSH_HOME_DIR"/skills/cos-templates >/dev/null 2>&1; then
  say "      already present (refreshing from the installed release)"
fi
for d in $skills_src/cos-templates $skills_src/cos-consulting $skills_src/cos-brand $skills_src/cos-start $skills_src/cos-ogsm $skills_src/cos-projects $skills_src/cos-context; do
  [ -d "$d" ] || continue
  name="$(basename "$d")"
  rm -rf "$DSH_HOME_DIR/skills/$name"; cp -R "$d" "$DSH_HOME_DIR/skills/$name"
done
# the colleague network lives in the DSH bundle (not the kit release)
[ -d "$install_dir/skills/cos-colleague-network" ] && rm -rf "$DSH_HOME_DIR/skills/cos-colleague-network" && cp -R "$install_dir/skills/cos-colleague-network" "$DSH_HOME_DIR/skills/"

# ── 5. Verify ──────────────────────────────────────────────────────────────────
say ""
say "Verifying"
python3 "$KIT_HOME/bin/cos-kit.py" kit doctor >/dev/null 2>&1 && say "  COS Kit: ok" || warn "COS Kit doctor reported problems; run: python3 $KIT_HOME/bin/cos-kit.py kit doctor"
bundle_installed && say "  Desktop profile: COS Kit bundle present (9 presets)" || warn "Bundle not active in the Desktop profile; add it in Desktop: Plugins > Add plugin > $HOME_DIR/.dsh/plugins/cos-kit-dsh"
ls "$DSH_HOME_DIR"/skills/cos-colleague-network/SKILL.md >/dev/null 2>&1 && say "  Skills: $(ls -d "$DSH_HOME_DIR"/skills/cos-* | wc -l | tr -d ' ') COS skills in ~/.dsh/skills" || warn "Skills not found under ~/.dsh/skills"
say ""
say "Done. Next:"
say "  1. Restart DeepSeek Harness Desktop (if it was open)."
say "  2. Start a new session and pick the 'COS Orchestrator' preset."
say "  3. Open a folder for your business (each folder is a project) and ask:"
say "       Set up this workspace in COS Kit and show me what you can do."
say "  Specialist presets: Project Manager, Marketing, Sales, Finance, Operations,"
say "  Business Analyst, Research Assistant, Strategy Consultant."
say "  Containers (databases, boards, archives) attach as tools when a container"
say "  runtime is available; see https://ai-harness.startupcontinuity.com"
