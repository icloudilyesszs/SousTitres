#!/bin/bash
# Compile SousTitres.ipa (à installer ensuite avec Sideloadly)
set -e
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null; then
  echo "Installation de XcodeGen..."
  brew install xcodegen
fi

xcodegen generate
rm -rf build SousTitres.ipa

xcodebuild -project SousTitres.xcodeproj -scheme SousTitres \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

APP=build/Build/Products/Release-iphoneos/SousTitres.app
# Signature temporaire pour garder les droits (App Group), Sideloadly re-signe ensuite
codesign -f -s - --entitlements Broadcast/Broadcast.entitlements "$APP/PlugIns/Broadcast.appex"
codesign -f -s - --entitlements App/SousTitres.entitlements "$APP"

mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && zip -qr ../SousTitres.ipa Payload)
echo ""
echo "✅ SousTitres.ipa est prêt. Installe-le avec Sideloadly."
