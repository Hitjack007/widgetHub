#!/bin/bash
set -euo pipefail

# Usage: ./release.sh <version> "<notes>"
# e.g.   ./release.sh 1.1 "Shortcut Shelf: larger tiles option"
#
# Bumps the version, archives, builds a Developer ID signed and notarized DMG, creates the
# GitHub release and updates the Homebrew cask.
#
# Adapted from CalWidget's release.sh. widgetHub has no Sparkle updater (yet), so there's no
# appcast step; people update through Homebrew or by downloading the new DMG.
#
# Before running: commit your work. Xcode only needs to be closed when the marketing version
# changes, because that's the only time the script edits the project file.
VERSION="${1:?Usage: ./release.sh <version> \"<release notes>\"}"
NOTES="${2:?Please provide release notes as the second argument}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$SCRIPT_DIR/widgetHub.xcodeproj"
PROJECT_FILE="$PROJECT/project.xcproj"
SCHEME="widgetHub"
APP_NAME="widgetHub"
BUNDLE_ID="com.marksstuff.widgetHub"
REPO="Hitjack007/widgetHub"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
ARCHIVE_PATH="/tmp/${APP_NAME}-${VERSION}.xcarchive"
DMG_PATH="/tmp/${DMG_NAME}"
BUILD_NUM=$(date +%Y%m%d%H%M)
TAP_REPO="Hitjack007/homebrew-widgethub"
CASK_NAME="widgethub"

# Paid Developer ID signing + notarization. One-time setup for the notary profile:
#   xcrun notarytool store-credentials dynamicnotch-notary \
#       --apple-id <apple id> --team-id FKAWU8PYZU --password <app-specific password>
# (the same profile Dynamic Notch and CalWidget use, since all three apps ship under the same team)
TEAM_ID="${TEAM_ID:-FKAWU8PYZU}"
NOTARY_PROFILE="${NOTARY_PROFILE:-dynamicnotch-notary}"
# SKIP_NOTARIZE=1 ships a Developer ID signed build without Apple notarization.
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"
EXPORT_PATH="/tmp/${APP_NAME}-${VERSION}-export"
EXPORT_OPTIONS="/tmp/${APP_NAME}-${VERSION}-ExportOptions.plist"

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  ${APP_NAME} release script v${VERSION}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ── Preflight checks ────────────────────────────────────────────────────────

echo "→ Checking dependencies..."

if ! command -v gh &>/dev/null; then
    echo "Error: GitHub CLI (gh) not found. Install with: brew install gh"
    exit 1
fi

if ! command -v create-dmg &>/dev/null; then
    echo "Error: create-dmg not found. Install with: brew install create-dmg"
    exit 1
fi

SIGN_IDENTITY=$(security find-identity -v -p codesigning \
    | grep "Developer ID Application" | grep "(${TEAM_ID})" | head -1 \
    | sed -E 's/.*"(.*)".*/\1/' || true)
if [ -z "$SIGN_IDENTITY" ]; then
    echo "Error: No valid 'Developer ID Application' identity for team ${TEAM_ID} in the keychain."
    echo "Create it in Xcode (Settings > Accounts > Manage Certificates > + > Developer ID Application)."
    exit 1
fi
echo "  signing identity: $SIGN_IDENTITY"

if [ "$SKIP_NOTARIZE" = "1" ]; then
    echo "  notarization: skipped (SKIP_NOTARIZE=1)"
elif ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" &>/dev/null; then
    echo "Error: notarytool keychain profile '${NOTARY_PROFILE}' is missing or invalid."
    echo "Run: xcrun notarytool store-credentials ${NOTARY_PROFILE} --apple-id <id> --team-id ${TEAM_ID} --password <app-specific password>"
    exit 1
fi
[ "$SKIP_NOTARIZE" = "1" ] || echo "  notary profile: $NOTARY_PROFILE"

if [ -n "$(git -C "$SCRIPT_DIR" status --porcelain)" ]; then
    echo "Error: You have uncommitted changes. Commit or stash them before releasing."
    exit 1
fi

if git -C "$SCRIPT_DIR" rev-parse "v${VERSION}" &>/dev/null; then
    echo "Error: tag v${VERSION} already exists."
    exit 1
fi

# ── Version ─────────────────────────────────────────────────────────────────
# The archive gets the version and a timestamp build number as xcodebuild overrides, so the
# app, widget extension and ShelfKit always match (an embedded extension must match its host
# app). The marketing version is also written back to the project, but only when it changes:
# that's the one step that needs Xcode closed, since Xcode doesn't notice outside edits to
# the project file and would overwrite them. This project uses Xcode's newer project.xcproj
# format, where build settings are quoted strings.

CURRENT_VERSION=$(grep -m1 -oE '"MARKETING_VERSION": "[^"]+"' "$PROJECT_FILE" | cut -d'"' -f4)
echo ""
if [ "$CURRENT_VERSION" = "$VERSION" ]; then
    echo "→ Project is already at version ${VERSION}"
else
    echo "→ Bumping version ${CURRENT_VERSION} → ${VERSION}..."
    if pgrep -x Xcode >/dev/null; then
        echo "Error: Xcode is running. Quit it first, because this step edits the project file."
        exit 1
    fi
    sed -i '' -E "s/(\"MARKETING_VERSION\": \")[0-9][0-9.]*\"/\1${VERSION}\"/" "$PROJECT_FILE"
    cd "$SCRIPT_DIR"
    git add "$PROJECT_FILE"
    git commit -m "Bump version to ${VERSION}"
fi
echo "  MARKETING_VERSION = ${VERSION}"
echo "  CURRENT_PROJECT_VERSION = ${BUILD_NUM}"

# ── Resolve minimum supported macOS version ─────────────────────────────────

echo ""
echo "→ Resolving minimum macOS version from build settings..."
MIN_OS_VERSION=$(xcodebuild -showBuildSettings \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release 2>/dev/null \
    | awk -F '= ' '$1 ~ /^[[:space:]]*MACOSX_DEPLOYMENT_TARGET[[:space:]]*$/ { print $2; exit }')

if [ -z "$MIN_OS_VERSION" ]; then
    echo "Error: Could not resolve MACOSX_DEPLOYMENT_TARGET from build settings."
    exit 1
fi
echo "  Minimum macOS version: $MIN_OS_VERSION"

# ── Archive ──────────────────────────────────────────────────────────────────

echo ""
echo "→ Archiving (this takes a minute)..."
rm -rf "$ARCHIVE_PATH"
xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -archivePath "$ARCHIVE_PATH" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUM" \
    2>&1 | grep -E "^(error:|\*\* ARCHIVE)" || true

if [ ! -d "$ARCHIVE_PATH" ]; then
    echo "Error: Archive failed. Check Xcode signing settings."
    exit 1
fi

# ── Export with Developer ID ─────────────────────────────────────────────────
# Re-signs the app, widget extension and ShelfKit with the Developer ID identity
# (hardened runtime + secure timestamp), which notarization requires.

echo ""
echo "→ Exporting with Developer ID signing..."
cat > "$EXPORT_OPTIONS" <<EXPORTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>${TEAM_ID}</string>
    <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
EXPORTEOF
rm -rf "$EXPORT_PATH"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    2>&1 | grep -E "^(error:|\*\* EXPORT)" || true

APP_PATH="$EXPORT_PATH/${APP_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
    echo "Error: Export produced no .app. Check Developer ID signing."
    exit 1
fi
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
echo "  App: $APP_PATH"

# ── Signing check ────────────────────────────────────────────────────────────
# The app and widget share icons through a team-prefixed App Group (<TeamID>.<name>), which
# macOS allows without a provisioning profile. A profile, a `group.` App Group, or any other
# restricted entitlement would make macOS refuse to launch the app on other Macs.

echo ""
echo "→ Checking the build doesn't need a provisioning profile..."
for BUNDLE in "$APP_PATH" "$APP_PATH"/Contents/PlugIns/*.appex; do
    if [ -e "$BUNDLE/Contents/embedded.provisionprofile" ]; then
        echo "Error: $BUNDLE embeds a provisioning profile, so it won't launch on other Macs."
        exit 1
    fi
    ENTITLEMENTS=$(codesign -d --entitlements - --xml "$BUNDLE" 2>/dev/null || true)
    if echo "$ENTITLEMENTS" | grep -qE "keychain-access-groups|com\.apple\.developer|<string>group\."; then
        echo "Error: $BUNDLE claims an entitlement that needs a provisioning profile."
        exit 1
    fi
    if echo "$ENTITLEMENTS" | grep -q "application-groups" \
        && ! echo "$ENTITLEMENTS" | grep -q "<string>${TEAM_ID}\."; then
        echo "Error: $BUNDLE uses an App Group that isn't prefixed with team ID ${TEAM_ID}."
        exit 1
    fi
done
echo "  No profile or restricted entitlements"

# ── Notarization helper ──────────────────────────────────────────────────────
# notarytool exits 0 even when Apple rejects the upload, so check the status and print
# Apple's reasons instead of failing later at the staple step.

notarize() {
    local FILE="$1"
    local OUTPUT SUBMISSION_ID
    OUTPUT=$(xcrun notarytool submit "$FILE" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1) || true
    echo "$OUTPUT" | grep -E "^[[:space:]]*(id|status):" | sort -u
    if ! echo "$OUTPUT" | grep -q "status: Accepted"; then
        SUBMISSION_ID=$(echo "$OUTPUT" | grep -m1 -oE "id: [0-9a-f-]{36}" | cut -d' ' -f2)
        echo "Error: Notarization of $(basename "$FILE") was not accepted."
        if [ -n "$SUBMISSION_ID" ]; then
            xcrun notarytool log "$SUBMISSION_ID" --keychain-profile "$NOTARY_PROFILE" 2>/dev/null \
                | python3 -c "import json,sys; d=json.load(sys.stdin); [print('  -', i.get('path'), '→', i.get('message')) for i in (d.get('issues') or [])]" || true
        fi
        exit 1
    fi
}

# ── Notarize + staple the app ────────────────────────────────────────────────

echo ""
if [ "$SKIP_NOTARIZE" != "1" ]; then
    echo "→ Notarizing app (waits for Apple, usually under 2 minutes)..."
    NOTARY_ZIP="/tmp/${APP_NAME}-${VERSION}-notarize.zip"
    rm -f "$NOTARY_ZIP"
    ditto -c -k --keepParent "$APP_PATH" "$NOTARY_ZIP"
    notarize "$NOTARY_ZIP"
    rm -f "$NOTARY_ZIP"
    xcrun stapler staple "$APP_PATH"
    xcrun stapler validate "$APP_PATH"
    spctl --assess --type execute --verbose=2 "$APP_PATH"
fi

# ── DMG ──────────────────────────────────────────────────────────────────────

echo ""
echo "→ Creating DMG..."
rm -f "$DMG_PATH"
STAGING="/tmp/${APP_NAME}-staging-$$"
mkdir -p "$STAGING"
cp -R "$APP_PATH" "$STAGING/"

create-dmg \
    --volname "${APP_NAME}" \
    --window-pos 200 120 \
    --window-size 660 400 \
    --icon-size 128 \
    --icon "${APP_NAME}.app" 180 185 \
    --hide-extension "${APP_NAME}.app" \
    --app-drop-link 480 185 \
    --no-internet-enable \
    "$DMG_PATH" \
    "$STAGING/" 2>&1 | grep -v "^$" || true

rm -rf "$STAGING"
if [ ! -f "$DMG_PATH" ]; then
    echo "Error: DMG was not created."
    exit 1
fi
echo "  Created: $DMG_PATH ($(du -sh "$DMG_PATH" | cut -f1))"

echo ""
echo "→ Signing DMG..."
codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"
if [ "$SKIP_NOTARIZE" != "1" ]; then
    echo "→ Notarizing DMG..."
    notarize "$DMG_PATH"
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
fi

# ── Push, then create the GitHub release ─────────────────────────────────────
# The release tags the pushed commit, so push first.

echo ""
echo "→ Pushing..."
cd "$SCRIPT_DIR"
git push -q

echo ""
echo "→ Creating GitHub release v${VERSION}..."
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/v${VERSION}/${DMG_NAME}"
gh release create "v${VERSION}" "$DMG_PATH" \
    --repo "$REPO" \
    --target "$(git rev-parse HEAD)" \
    --title "${APP_NAME} v${VERSION}" \
    --notes "$NOTES"
git fetch --tags -q

# ── Homebrew cask ────────────────────────────────────────────────────────────
# Homebrew's `depends_on macos:` only accepts codename symbols, not raw version
# numbers, so MIN_OS_VERSION is mapped to the matching symbol.

echo ""
echo "→ Resolving Homebrew macOS codename for ${MIN_OS_VERSION}..."
MIN_OS_MAJOR="${MIN_OS_VERSION%%.*}"
case "$MIN_OS_MAJOR" in
    11) MACOS_CODENAME="big_sur" ;;
    12) MACOS_CODENAME="monterey" ;;
    13) MACOS_CODENAME="ventura" ;;
    14) MACOS_CODENAME="sonoma" ;;
    15) MACOS_CODENAME="sequoia" ;;
    26) MACOS_CODENAME="tahoe" ;;
    27) MACOS_CODENAME="golden_gate" ;;
    *)
        echo "Error: No Homebrew codename mapping for macOS major version ${MIN_OS_MAJOR}."
        echo "Add it to the case statement in release.sh before releasing."
        exit 1
        ;;
esac
echo "  depends_on macos: :${MACOS_CODENAME}"

echo ""
echo "→ Publishing Homebrew cask to ${TAP_REPO}..."
if ! gh repo view "$TAP_REPO" &>/dev/null; then
    echo "  Tap repo doesn't exist yet. Creating it..."
    gh repo create "$TAP_REPO" --public \
        --description "Homebrew tap for widgetHub" >/dev/null
fi

CASK_SHA256=$(shasum -a 256 "$DMG_PATH" | cut -d' ' -f1)
TAP_CLONE="/tmp/homebrew-widgethub-$$"
rm -rf "$TAP_CLONE"
gh repo clone "$TAP_REPO" "$TAP_CLONE" -- -q
mkdir -p "$TAP_CLONE/Casks"

cat > "$TAP_CLONE/Casks/${CASK_NAME}.rb" <<CASKEOF
cask "${CASK_NAME}" do
  version "${VERSION}"
  sha256 "${CASK_SHA256}"

  url "${DOWNLOAD_URL}"
  name "widgetHub"
  desc "Compact desktop widget tiles that run your shortcuts in the background"
  homepage "https://github.com/${REPO}"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :${MACOS_CODENAME}

  app "widgetHub.app"

  # Clears the quarantine flag so macOS doesn't show its security warning on first open.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/widgetHub.app"]
  end

  uninstall quit: "${BUNDLE_ID}"

  zap trash: [
    "~/Library/Containers/${BUNDLE_ID}.ShortcutShelf",
    "~/Library/Group Containers/${TEAM_ID}.${BUNDLE_ID}",
    "~/Library/Preferences/${BUNDLE_ID}.plist",
  ]
end
CASKEOF

cd "$TAP_CLONE"
git add "Casks/${CASK_NAME}.rb"
if git diff --cached --quiet; then
    echo "  No cask changes to publish"
else
    git commit -m "Update ${CASK_NAME} to v${VERSION}"
    git push -q
    echo "  Cask updated: v${VERSION}"
fi
cd "$SCRIPT_DIR"
rm -rf "$TAP_CLONE"

# ── Done ─────────────────────────────────────────────────────────────────────

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  v${VERSION} shipped!"
echo "  https://github.com/${REPO}/releases/tag/v${VERSION}"
echo "  Install: brew install --cask Hitjack007/widgethub/${CASK_NAME}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
