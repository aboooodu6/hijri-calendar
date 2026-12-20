#!/bin/bash
set -euo pipefail
# Run this on a Mac with Xcode and XcodeGen installed (brew install xcodegen).
xcodegen generate
xcodebuild -project HijriCalendar.xcodeproj -scheme HijriCalendar \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
rm -rf Payload HijriCalendar-unsigned.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/HijriCalendar.app Payload/
zip -r HijriCalendar-unsigned.ipa Payload
echo "Done: HijriCalendar-unsigned.ipa"
