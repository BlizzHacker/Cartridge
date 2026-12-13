#!/usr/bin/env bash
# Archives Cartridge-iOS and Cartridge-macOS and uploads both builds to App Store Connect (TestFlight).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)

: "${APP_STORE_CONNECT_KEY_ID:?}" "${APP_STORE_CONNECT_ISSUER_ID:?}" "${APP_STORE_CONNECT_KEY_P8:?}" "${APPLE_TEAM_ID:?}"
build=${GITHUB_RUN_NUMBER:?}.${GITHUB_RUN_ATTEMPT:-1}
work=${RUNNER_TEMP:?}/cartridge-apple-release

raw=${RELEASE_TAG:-${INPUT_VERSION:-1.0.0}}
raw=${raw#v}
[[ $raw =~ ^[0-9]+\.[0-9]+(\.[0-9]+)? ]] || { echo "::error::Invalid version: $raw" >&2; exit 1; }
version=${BASH_REMATCH[0]}

rm -rf "$work"
mkdir -p "$work/keys"
chmod 700 "$work/keys"
trap 'rm -rf "$work/keys"' EXIT

key="$work/keys/AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8"
if [[ $APP_STORE_CONNECT_KEY_P8 == *"BEGIN PRIVATE KEY"* ]]; then
  printf '%s\n' "$APP_STORE_CONNECT_KEY_P8" > "$key"
else
  printf '%s' "$APP_STORE_CONNECT_KEY_P8" | base64 --decode > "$key"
fi
chmod 600 "$key"

auth=(-allowProvisioningUpdates
  -authenticationKeyPath "$key"
  -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID"
  -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID")

cat > "$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST

"$here/generate.sh"
cd "$root/apple"
sdks=$(xcodebuild -showsdks)
specs=('Cartridge-iOS|generic/platform=iOS' 'Cartridge-macOS|generic/platform=macOS')
if echo "$sdks" | grep -q 'appletvos'; then
  specs+=('Cartridge-tvOS|generic/platform=tvOS')
fi
if echo "$sdks" | grep -q 'xros'; then
  specs+=('Cartridge-visionOS|generic/platform=visionOS')
fi
for spec in "${specs[@]}"; do
  scheme=${spec%%|*}
  if [[ $scheme == Cartridge-macOS ]]; then
    archive_sign=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- PROVISIONING_PROFILE_SPECIFIER=)
  else
    archive_sign=(CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO)
  fi
  xcodebuild -project Cartridge.xcodeproj -scheme "$scheme" -configuration Release -destination "${spec#*|}" \
    -archivePath "$work/$scheme.xcarchive" -derivedDataPath "$work/derived" \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
    DEVELOPMENT_TEAM="$APPLE_TEAM_ID" "${archive_sign[@]}" archive
  xcodebuild -exportArchive -archivePath "$work/$scheme.xcarchive" \
    -exportOptionsPlist "$work/ExportOptions.plist" -exportPath "$work/export-$scheme" "${auth[@]}"
  echo "Uploaded $scheme $version ($build) to App Store Connect (TestFlight)"
done
