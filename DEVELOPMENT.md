# Building GifRelay

## Install

Open `GifRelay.xcodeproj` in Xcode and run **GifRelayMac** on a Mac running macOS 14 or later.

1. For both **GifRelayPhone** and **GifRelayMessages**, choose the same Apple development team and enable the same App Group in **Signing & Capabilities**. The default is `group.com.cjbrandi.gifrelay`. If you use a different identifier, update the project-wide `GIFRELAY_APP_GROUP` build setting and both targets’ App Group settings.
2. With your iPhone connected, run the **GifRelayPhone** scheme on iOS 17 or later. Xcode installs the Messages extension with the phone app.

## Offline Mac checks

With only Equibop running, these checks exercise discovery, the actual local Equibop cache and the secondary JavaScript reader with simulated settings. They do not launch a client or fetch media.

```sh
swiftc Tests/RunningClient.swift MacApp/DiscordDesktop.swift Shared/DiscordExport.swift MacApp/EquibopFavorites.swift Shared/GIFLibrary.swift -o /tmp/gr-client && /tmp/gr-client
node Tests/Favorites.mjs
sh Tests/OfflineSync.sh  # Uses installed ffmpeg to generate local fixtures
```

Run `xcodegen generate` after changing `project.yml`.
