#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAP_REPO="${HOMEBREW_TAP_REPO:-SkyImplied/homebrew-tap}"
VERSION=""
SHA256=""
CASK_FILE=""
DRY_RUN=false

usage() {
  cat <<'EOF'
Usage: ./script/update_homebrew_tap.sh [options]

Updates Casks/quickdoc.rb in SkyImplied/homebrew-tap (or a local cask file)
to match a QuickDoc release DMG version and SHA-256 checksum.

Options:
  --version <x.y.z>    Release version without leading "v" (defaults to MARKETING_VERSION)
  --sha256 <hex>       64-char SHA-256 hex digest (defaults to dist/QuickDoc-<version>.dmg or GitHub release download)
  --cask-file <path>   Update a local Casks/quickdoc.rb file in place instead of cloning/pushing the tap repo
  --dry-run            Show the updated diff without committing or pushing
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="${2#v}"
      shift 2
      ;;
    --sha256)
      SHA256="$2"
      shift 2
      ;;
    --cask-file)
      CASK_FILE="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "$VERSION" ]]; then
  VERSION="$(
    awk -F ' = |;' '/MARKETING_VERSION = / { print $2; exit }' "$ROOT_DIR/QuickDoc.xcodeproj/project.pbxproj"
  )"
fi

if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+)+([+-][0-9A-Za-z.-]+)?$ ]]; then
  echo "Invalid version: $VERSION" >&2
  exit 1
fi

compute_sha256() {
  local file_path="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file_path" | awk '{print $1}'
  else
    sha256sum "$file_path" | awk '{print $1}'
  fi
}

if [[ -z "$SHA256" ]]; then
  LOCAL_DMG="$ROOT_DIR/dist/QuickDoc-$VERSION.dmg"
  if [[ -f "$LOCAL_DMG" ]]; then
    SHA256="$(compute_sha256 "$LOCAL_DMG")"
  else
    TMP_DMG="$(mktemp -t "QuickDoc-$VERSION.XXXXXX.dmg")"
    trap 'rm -f "$TMP_DMG"' EXIT
    DMG_URL="https://github.com/SkyImplied/QuickDoc/releases/download/v$VERSION/QuickDoc-$VERSION.dmg"
    echo "Downloading $DMG_URL to compute SHA-256..."
    curl -fsSL "$DMG_URL" -o "$TMP_DMG"
    SHA256="$(compute_sha256 "$TMP_DMG")"
    rm -f "$TMP_DMG"
    trap - EXIT
  fi
fi

if [[ ! "$SHA256" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "Invalid SHA-256 digest: $SHA256" >&2
  exit 1
fi
SHA256="$(printf '%s' "$SHA256" | tr '[:upper:]' '[:lower:]')"

update_cask_file() {
  local target_file="$1"
  python3 - "$target_file" "$VERSION" "$SHA256" <<'PY'
import pathlib
import re
import sys

cask_path = pathlib.Path(sys.argv[1])
version = sys.argv[2]
sha256 = sys.argv[3]

content = cask_path.read_text(encoding="utf-8")
updated, version_count = re.subn(
    r'^(\s*version\s+)"[^"]+"',
    rf'\1"{version}"',
    content,
    count=1,
    flags=re.MULTILINE,
)
if version_count != 1:
    raise SystemExit(f"Could not locate version stanza in {cask_path}")

updated, sha_count = re.subn(
    r'^(\s*sha256\s+)"[^"]+"',
    rf'\1"{sha256}"',
    updated,
    count=1,
    flags=re.MULTILINE,
)
if sha_count != 1:
    raise SystemExit(f"Could not locate sha256 stanza in {cask_path}")

cask_path.write_text(updated, encoding="utf-8")
PY
}

if [[ -n "$CASK_FILE" ]]; then
  update_cask_file "$CASK_FILE"
  echo "Updated $CASK_FILE to version $VERSION (sha256: $SHA256)"
  exit 0
fi

TMP_TAP_DIR="$(mktemp -d -t quickdoc-homebrew-tap.XXXXXX)"
trap 'rm -rf "$TMP_TAP_DIR"' EXIT

if command -v gh >/dev/null 2>&1; then
  gh repo clone "$TAP_REPO" "$TMP_TAP_DIR" -- --depth 1
else
  git clone --depth 1 "https://github.com/$TAP_REPO.git" "$TMP_TAP_DIR"
fi

TARGET_CASK="$TMP_TAP_DIR/Casks/quickdoc.rb"
update_cask_file "$TARGET_CASK"

cd "$TMP_TAP_DIR"
if git diff --quiet -- Casks/quickdoc.rb; then
  echo "$TAP_REPO is already up to date at version $VERSION."
  exit 0
fi

git diff -- Casks/quickdoc.rb

if [[ "$DRY_RUN" == true ]]; then
  echo "Dry run complete; no changes were committed or pushed."
  exit 0
fi

git add Casks/quickdoc.rb
git commit -m "Update quickdoc to $VERSION"
git push origin HEAD:main
echo "Pushed quickdoc $VERSION to $TAP_REPO."
