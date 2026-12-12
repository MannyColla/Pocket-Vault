#!/usr/bin/env bash
set -e
echo "Initializing iOS wrapper..."
flutter create --platforms=ios --org com.ramet .
flutter pub get
cd ios && pod install && cd ..
echo "Building unsigned iOS Runner.app & Payload IPA..."
flutter build ios --release --no-codesign
mkdir -p build/ios/ipa/Payload
cp -r build/ios/iphoneos/Runner.app build/ios/ipa/Payload/
cd build/ios/ipa && zip -r PocketVault-unsigned.ipa Payload
echo "Unsigned IPA ready at: build/ios/ipa/PocketVault-unsigned.ipa (installable via AltStore / Sideloadly or sign in Xcode)"
