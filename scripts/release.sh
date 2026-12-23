#!/bin/bash
# Builds one app and publishes it: ./scripts/release.sh mac|phone v1.2.3 <output directory>
# Needs KEY_PATH, KEY_ID, ISSUER_ID (App Store Connect API key), TEAM_ID and BUILD_NUMBER.
# With ARCHIVE_ONLY=1 it stops before signing, so the build can be tried without an account.
set -euo pipefail
cd "$(dirname "$0")/.."

app=$1 tag=$2 out=$3
version=${tag#v}
[[ $version =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Tag must look like v1.2.3" >&2; exit 1; }

case $app in
mac) scheme="mm Mac" platform=macOS method=developer-id destination=export signing=(CODE_SIGN_IDENTITY=-) ;;
phone) scheme="mm Phone" platform=iOS method=app-store-connect destination=upload signing=(CODE_SIGNING_ALLOWED=NO) ;;
*) echo "Unknown app: $app" >&2; exit 1 ;;
esac

mkdir -p "$out"
# The export step signs with certificates that Apple manages, so no certificate is stored anywhere.
xcodebuild archive -quiet -project Apps/mm.xcodeproj -scheme "$scheme" -configuration Release \
    -destination "generic/platform=$platform" -archivePath "$out/$app.xcarchive" \
    "${signing[@]}" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="${BUILD_NUMBER:-1}"
if [[ -n ${ARCHIVE_ONLY:-} ]]; then exit 0; fi

cat > "$out/$app.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>$method</string>
<key>destination</key><string>$destination</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>manageAppVersionAndBuildNumber</key><false/>
$([[ $app == phone ]] && echo "<key>testFlightInternalTestingOnly</key><true/>")
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$out/$app.xcarchive" -exportPath "$out" \
    -exportOptionsPlist "$out/$app.plist" -allowProvisioningUpdates \
    -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER_ID"
if [[ $app == phone ]]; then exit 0; fi

zip="$out/mm-$version.zip"
ditto -c -k --keepParent "$out/mm.app" "$zip"
xcrun notarytool submit "$zip" --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER_ID" --wait
xcrun stapler staple "$out/mm.app"
# Zip again, because the notarization ticket was added to the app.
ditto -c -k --keepParent "$out/mm.app" "$zip"
gh release create "$tag" "$zip" --title "$tag" --generate-notes
