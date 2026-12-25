#!/bin/zsh
# Build WordAI.app (WordCraft, the AdzimKraf fork, with the Agent panel) and install it, so it shows in Spotlight and
# Launchpad.
#   adzim/make_app.sh [--skip-build] [--dest /Applications] [--arch arm64|universal] [--stage DIR]
# --stage only leaves the finished app in DIR, for other Macs (adzim/installer/build-mac.sh): nothing is installed here.
# Signed ad hoc, for this Mac only, unless MACOS_SIGN_IDENTITY is set. Low parallelism, for an 8 GB Mac.
set -e
ROOT=${0:A:h:h}
SKIP=build; DEST=/Applications; ARCH=""; STAGE=""
while (( $# )); do
  case $1 in --skip-build) SKIP=skip;; --dest) DEST=$2; shift;; --arch) ARCH=$2; shift;; --stage) STAGE=$2; shift;; *) echo "unknown argument: $1"; exit 2;; esac; shift
done
cd "$ROOT"
. "$ROOT/adzim/installer/mac-common.sh"
mac_check_brain kraf_otak.py
mac_build_flags "$ROOT"
export CARGO_BUILD_JOBS=${CARGO_BUILD_JOBS:-2}
mac_build "$ARCH" "-p wordcraft -p wordcraft-cli" wordcraft wordcraft-cli $SKIP
VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
SHA=$(git rev-parse HEAD)
NAME=WordAI; BUNDLE_ID=my.adzim.wordkraf
WORK=$ROOT/target/wordai-app; APP="$WORK/$NAME.app"
rm -rf "$WORK"; mkdir -p "$APP"/Contents/{MacOS,Resources/adzim}

# the launcher (sets up the Agent panel's folders) is the bundle's executable; it execs the engine
cp "$MAC_BIN"/wordcraft "$APP/Contents/MacOS/wordai-engine"
cp adzim/app-launcher.zsh "$APP/Contents/MacOS/$NAME"
chmod 755 "$APP/Contents/MacOS/$NAME"
cp "$MAC_BIN"/wordcraft-cli "$APP/Contents/MacOS/wordcraft-cli"
mac_copy_brain "$APP/Contents/Resources/adzim"   # shared by all the apps (adzim-agent, beside this repo)
cp adzim/WORDAI.md "$APP/Contents/Resources/adzim/"
cp adzim/brand/WordAI.icns "$APP/Contents/Resources/$NAME.icns"
for f in README.md LICENSE-MIT LICENSE-APACHE NOTICE ATTRIBUTION.md; do [[ -f $f ]] && cp $f "$APP/Contents/Resources/"; done
BUILD_JSON="{\"version\": \"$VERSION\", \"commit\": \"$SHA\", \"branch\": \"$(git rev-parse --abbrev-ref HEAD)\", \"repo\": \"$(mac_repo_field "$ROOT" "$STAGE")\", \"built\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
print -r -- "$BUILD_JSON}" > "$APP/Contents/Resources/adzim-build.json"
print -r -- "$BUILD_JSON, \"app_name\": \"$NAME\", \"port\": 0, \"engine\": \"wordai-engine\"}" > "$APP/Contents/Resources/adzim/build.json"
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$APP/Contents/Resources/adzim/build.json"
# What's New (the title bar's button): this branch's own commits, newest first, without the merges of upstream
# Not in an app for other Macs: this repo's history stays here (nor does Windows have it)
[[ -n $STAGE ]] || git log --first-parent --no-merges -40 --date=short --format='%ad%x09%s' | python3 -c '
import json, sys
changes = [dict(zip(("date", "subject"), l.rstrip("\n").split("\t", 1))) for l in sys.stdin if "\t" in l]
print(json.dumps({"version": sys.argv[1], "commit": sys.argv[2], "built": sys.argv[3], "changes": changes}, ensure_ascii=False))
' "$VERSION" "$SHA" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$APP/Contents/Resources/adzim/whats-new.json"

# WordCraft's Info.plist, as WordAI
sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHORT_VERSION@/${VERSION%%-*}/g" -e "s/@BUILD_SHA@/$SHA/g" \
    -e "s|<string>ai.storyteller.wordcraft</string>|<string>$BUNDLE_ID</string>|" \
    -e "s|<string>WordCraft</string>|<string>$NAME</string>|g" \
    -e 's|Copyright © the WordCraft authors.|WordAI (AdzimKraf), built on WordCraft © the WordCraft authors.|' \
    -e 's|UTExportedTypeDeclarations|UTImportedTypeDeclarations|' \
    packaging/macos/Info.plist.in > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"
xattr -cr "$APP"
mac_sign "$APP/Contents/MacOS/wordcraft-cli"
mac_build_menubar "$APP/Contents/MacOS" "$ARCH"
mac_sign "$APP/Contents/MacOS/agent-menubar"
mac_sign --entitlements packaging/macos/entitlements.plist "$APP/Contents/MacOS/wordai-engine"
mac_sign --entitlements packaging/macos/entitlements.plist "$APP"
codesign --verify --strict "$APP"
if [[ -n $STAGE ]]; then
  mkdir -p "$STAGE"; rm -rf "$STAGE/WordAI.app"; ditto "$APP" "$STAGE/WordAI.app"
  echo "Made $STAGE/WordAI.app ($VERSION)"; exit 0
fi

[[ -d "$DEST/$NAME.app" ]] && rm -rf "$DEST/$NAME.app"
ditto "$APP" "$DEST/$NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$NAME.app"
echo "Installed $DEST/$NAME.app ($VERSION, ${SHA:0:7})"
