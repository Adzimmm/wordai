#!/bin/zsh
# Build WordAI.app (WordCraft, the AdzimKraf fork, with the Agent panel) and install it, so it shows in Spotlight and
# Launchpad.
#   adzim/make_app.sh [--skip-build] [--dest /Applications]
# Signed ad hoc: for this Mac only. Low parallelism, for an 8 GB Mac.
set -e
ROOT=${0:A:h:h}
SKIP=0; DEST=/Applications
while (( $# )); do
  case $1 in --skip-build) SKIP=1;; --dest) DEST=$2; shift;; *) echo "unknown argument: $1"; exit 2;; esac; shift
done
cd "$ROOT"
(( SKIP )) || CARGO_BUILD_JOBS=2 cargo build --release -p wordcraft -p wordcraft-cli
VERSION=$(sed -n 's/^version *= *"\(.*\)"/\1/p' Cargo.toml | head -1)
SHA=$(git rev-parse HEAD)
NAME=WordAI; BUNDLE_ID=my.adzim.wordkraf
WORK=$ROOT/target/wordai-app; APP="$WORK/$NAME.app"
rm -rf "$WORK"; mkdir -p "$APP"/Contents/{MacOS,Resources/adzim}

# the launcher (sets up the Agent panel's folders) is the bundle's executable; it execs the engine
cp target/release/wordcraft "$APP/Contents/MacOS/wordai-engine"
cp adzim/app-launcher.zsh "$APP/Contents/MacOS/$NAME"
chmod 755 "$APP/Contents/MacOS/$NAME"
cp target/release/wordcraft-cli "$APP/Contents/MacOS/wordcraft-cli"
cp ../adzim-agent/brain/{kraf_otak.py,agent_jobs.py,agent_login.py,agent_pictures.py} adzim/WORDAI.md "$APP/Contents/Resources/adzim/"   # the brain is shared (adzim-agent, beside this repo)
cp adzim/brand/WordAI.icns "$APP/Contents/Resources/$NAME.icns"
for f in README.md LICENSE-MIT LICENSE-APACHE NOTICE ATTRIBUTION.md; do [[ -f $f ]] && cp $f "$APP/Contents/Resources/"; done
BUILD_JSON="{\"version\": \"$VERSION\", \"commit\": \"$SHA\", \"branch\": \"$(git rev-parse --abbrev-ref HEAD)\", \"repo\": \"$ROOT\", \"built\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\""
print -r -- "$BUILD_JSON}" > "$APP/Contents/Resources/adzim-build.json"
print -r -- "$BUILD_JSON, \"app_name\": \"$NAME\", \"engine\": \"wordai-engine\"}" > "$APP/Contents/Resources/adzim/build.json"
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$APP/Contents/Resources/adzim/build.json"
# What's New (the title bar's button): this branch's own commits, newest first, without the merges of upstream
git log --first-parent --no-merges -40 --date=short --format='%ad%x09%s' | python3 -c '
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
codesign --force --sign - "$APP/Contents/MacOS/wordcraft-cli"
codesign --force --sign - --entitlements packaging/macos/entitlements.plist "$APP/Contents/MacOS/wordai-engine"
codesign --force --sign - --entitlements packaging/macos/entitlements.plist "$APP"
codesign --verify --strict "$APP"

[[ -d "$DEST/$NAME.app" ]] && rm -rf "$DEST/$NAME.app"
ditto "$APP" "$DEST/$NAME.app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/$NAME.app"
echo "Installed $DEST/$NAME.app ($VERSION, ${SHA:0:7})"
