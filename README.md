# ScaleParserDemo (iOS)

iOS Demo App for the pure parsing SDK **IF-Scale Parser SDK v1.0.1** (no Bluetooth inside the SDK).

- The App's own CoreBluetooth layer (`BleScaleLink.swift`) auto-scans `IF_B7O` / `IF_B70`, connects, subscribes to every notify/indicate characteristic, and feeds every notification byte array into `ScaleParser`.
- UI (SwiftUI): kg / lb side by side, live raw serial window with Start/Stop printing, ACK button, protocol V10 3.2.1 four-unit switch (kg / lb / st / jin), parse log, and a Chinese / English toggle (top-right button, persisted in UserDefaults).
- No Mac needed: `.github/workflows/build-ipa.yml` builds an **unsigned IPA** on GitHub Actions (`macos-15` + XcodeGen + `xcodebuild`) and publishes it to GitHub Releases.

## Build locally (Mac)

```bash
brew install xcodegen
xcodegen generate
open ScaleParserDemo.xcodeproj
```

## Sign & install on iPhone without a paid Apple developer account

1. Download `ScaleParserDemo-1.0.0-unsigned.ipa` from the latest GitHub Release.
2. On Windows install **Sideloadly** (sideloadly.io) or **AltStore** (altstore.io).
3. Connect the iPhone, drag the `.ipa` into Sideloadly, enter your Apple ID (free account is fine), click Start.
4. On the iPhone: Settings → General → VPN & Device Management → trust your Apple ID certificate.
5. The free certificate is valid for **7 days**; after that re-sign with Sideloadly / AltStore.
