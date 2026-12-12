# Pocket Vault — iOS Build Package

## Option 1: Build Locally on macOS (Xcode + Flutter)
1. Extract this ZIP into a folder named `pocket_vault`.
2. Ensure iOS deployment target is set to **iOS 15.5+** in `ios/Podfile` (required by Google ML Kit).
3. Run `chmod +x build_ios_ipa.sh && ./build_ios_ipa.sh` to generate `PocketVault-unsigned.ipa`, or open `ios/Runner.xcworkspace` in Xcode to run directly on your iPhone.

## Option 2: Cloud macOS Build via GitHub Actions (No Mac required)
1. Push this extracted folder to a GitHub repository.
2. Open the **Actions** tab and run **Build iOS IPA (Unsigned)**.
3. Download `PocketVault-unsigned.ipa` and install it on your iPhone using AltStore, Sideloadly, or your Apple Developer certificate.
