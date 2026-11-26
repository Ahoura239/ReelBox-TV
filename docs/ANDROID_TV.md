# Reelbox TV

Reelbox TV installs separately from Reelbox for phones (`org.reelbox.tv`). It uses the same catalog but keeps its own library, history, downloads, and settings. The phone update feed is not used by the TV edition.

## Remote controls

- **Arrows** move the focus outline through navigation, posters, lists, settings, and player controls. **OK** selects. **Back** closes the current screen or returns to the launcher.
- In Search, press **OK** on the search field to open the TV keyboard. Submit with the keyboard’s **Search** action.
- In the VLC player, use the arrows to bring back hidden controls. The on-screen controls cover play/pause, seeking, and playback settings. A dedicated Play/Pause button also works where the remote has one. The phone’s touch lock and picture-in-picture controls are not part of the TV edition.
- External players, browsers, share targets, and system file pickers depend on the software installed on the TV.

## Build and install

```sh
flutter pub get --enforce-lockfile
flutter build apk --release --target-platform=android-arm64 --dart-define=REELBOX_TV=true
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The release build requires the repository’s configured release signer. This APK requires Android 7.0 or newer and `arm64-v8a` in the device’s Android ABI list, even if the device uses a 64-bit processor. Use `adb shell getprop ro.product.cpu.abilist` to check. Copy the APK under a TV-specific filename before building the phone edition again.

For a device smoke test, start from the TV launcher and use only the remote: complete onboarding, switch sections, search, open a film and a series, choose a source, pause and seek, open and close player settings, and navigate back out. Verify that focus remains visible and returns to the control you left. The automated host tests do not replace this check.

<!-- ⌁⟦ᴅ̷ʀ̷ꜱ̷⟧⌁ -->
