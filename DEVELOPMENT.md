# Building GifRelay

## Install

To use GifRelay without building it, get the iPhone app from the [App Store](https://apps.apple.com/app/id6852172353). To build it, open `GifRelay.xcodeproj` in Xcode on a Mac. You can skip building the desktop app if you downloaded it from Releases.

1. For both **GifRelayPhone** and **GifRelayMessages**, choose the same Apple development team and enable the same App Group in **Signing & Capabilities**. The default is `group.com.cjbrandi.gifrelay`. If you use a different identifier, update the project-wide `GIFRELAY_APP_GROUP` build setting and both targets’ App Group settings.
2. With your iPhone connected, run the **GifRelayPhone** scheme on iOS 17 or later. Xcode installs the Messages extension with the phone app.

## Desktop builds

For macOS 14 or later, run the **GifRelayMac** scheme. Run `xcodegen generate` after changing `project.yml`.

For Windows x64, use the .NET 10 SDK and the Visual Studio C++ build tools. Native AOT compiles the app into a single executable that needs no .NET runtime. To package the installer on Windows, compile `WindowsApp/Setup.iss` with Inno Setup 6 after publishing.

```sh
dotnet publish WindowsApp -c Release -o Builds/windows
dotnet run --project Tests/Windows  # Run on Windows
```

Windows reads the saved GIF settings directly from the selected Discord profile. The tests use synthetic profiles to check discovery, decoding and deletion. The network test registers the sync service, rejects an unapproved transfer and checks the payload and acknowledgment over loopback.

## Release

Set the Mac version in `project.yml`, run `xcodegen generate`, set the Windows version to match and push. Then push a tag with the same version, such as `v1.3.0`. GitHub builds both desktop apps, signs the Mac app, has Apple notarize it and creates a draft release with both files. Do not create the release by hand first.

## Offline Mac checks

With only Equibop running, these checks exercise discovery, the actual local Equibop cache and the secondary JavaScript reader with simulated settings. They do not launch a client or fetch media.

```sh
swiftc Tests/RunningClient.swift MacApp/DiscordDesktop.swift Shared/DiscordExport.swift MacApp/EquibopFavorites.swift Shared/GIFLibrary.swift -o /tmp/gr-client && /tmp/gr-client
node Tests/Favorites.mjs
sh Tests/OfflineSync.sh  # Uses installed ffmpeg to generate local fixtures
```


## Wi-Fi sync check

Run both roles locally using an isolated Bonjour service. Allow Local Network access if prompted.

```sh
swiftc -D SYNC_TEST Tests/WiFiSyncTest.swift Shared/WiFiSync.swift Shared/SyncFrame.swift Shared/GIFLibrary.swift -o /tmp/gr-wifi && /tmp/gr-wifi
```
