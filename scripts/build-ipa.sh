#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../ios"
command -v xcodegen >/dev/null || { echo "Install XcodeGen: brew install xcodegen"; exit 1; }
xcodegen generate
xcodebuild -project WaneFinance.xcodeproj -scheme WaneFinance -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
app=DerivedData/Build/Products/Release-iphoneos/WaneFinance.app
test -d "$app/PlugIns/FinanceWidget.appex"
test -f "$app/WaneFinance"
test -d "$app/Metadata.appintents"
test -n "$(find "$app/Metadata.appintents" -type f -print -quit)"
mkdir -p ../dist
dist="$(cd ../dist && pwd)"
rm -f "$dist/WaneFinance.ipa"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/WaneFinance.app"
(cd "$stage" && zip -qry "$dist/WaneFinance.ipa" Payload)
unzip -tq ../dist/WaneFinance.ipa
shasum -a 256 ../dist/WaneFinance.ipa > ../dist/WaneFinance.ipa.sha256
echo "Unsigned IPA for local SideStore signing: dist/WaneFinance.ipa"
