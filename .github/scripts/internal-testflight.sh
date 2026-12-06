#!/usr/bin/env bash
set -euo pipefail
umask 077

bundle_id=com.sightem.fladder.internal
work="$(mktemp -d "$RUNNER_TEMP/fladder-testflight.XXXXXX")"
keychain="$work/signing.keychain-db"
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

printf '%s' "$DISTRIBUTION_P12" | /usr/bin/base64 -D > "$work/signing.p12"
printf '%s' "$DISTRIBUTION_PROFILE" | /usr/bin/base64 -D > "$work/profile.mobileprovision"
security cms -D -i "$work/profile.mobileprovision" > "$work/profile.plist"
profile_id=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$work/profile.plist")
team=$(/usr/libexec/PlistBuddy -c 'Print TeamIdentifier:0' "$work/profile.plist")
app_id=$(/usr/libexec/PlistBuddy -c 'Print Entitlements:application-identifier' "$work/profile.plist")
[[ "$app_id" == "$team.$bundle_id" ]]
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
cp "$work/profile.mobileprovision" "$profiles/$profile_id.mobileprovision"

password="$(openssl rand -hex 24)"
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security import "$work/signing.p12" -k "$keychain" -P "$DISTRIBUTION_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
unset DISTRIBUTION_P12 DISTRIBUTION_PASSWORD DISTRIBUTION_PROFILE

cat >> ios/Flutter/Release.xcconfig <<SETTINGS
PRODUCT_BUNDLE_IDENTIFIER = $bundle_id
DEVELOPMENT_TEAM = $team
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY[sdk=iphoneos*] = Apple Distribution
PROVISIONING_PROFILE_SPECIFIER = $profile_id
SETTINGS

python3 - "$work/export.plist" "$team" "$bundle_id" "$profile_id" <<'PY'
import plistlib
import sys

path, team, bundle, profile = sys.argv[1:]
with open(path, 'wb') as output:
    plistlib.dump({
        'method': 'app-store-connect',
        'destination': 'export',
        'teamID': team,
        'signingStyle': 'manual',
        'signingCertificate': 'Apple Distribution',
        'provisioningProfiles': {bundle: profile},
        'testFlightInternalTestingOnly': True,
        'manageAppVersionAndBuildNumber': False,
    }, output)
PY

mkdir -p "$work/private_keys"
printf '%s\n' "$ASC_API_PRIVATE_KEY" > "$work/private_keys/AuthKey_${ASC_KEY_ID}.p8"
unset ASC_API_PRIVATE_KEY
flutter build ipa --release --flavor production --build-number="$GITHUB_RUN_NUMBER" --export-options-plist="$work/export.plist"
ipas=(build/ios/ipa/*.ipa)
[[ ${#ipas[@]} -eq 1 && -f "${ipas[0]}" ]]
unzip -q "${ipas[0]}" -d "$work/exported"
app="$work/exported/Payload/Runner.app"
codesign --verify --deep --strict "$app"
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")" == "$bundle_id" ]]
API_PRIVATE_KEYS_DIR="$work/private_keys" xcrun altool --upload-app --wait --type ios -f "${ipas[0]}" \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
