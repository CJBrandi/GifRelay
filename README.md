# GifRelay

Send your Discord favorites as GIF attachments in iMessage. The Mac app reads your favorites from Discord and sends the links to your iPhone over Bluetooth. Your phone downloads the GIFs and saves them locally, so you can pick one in Messages even when your Mac is off.

**Development status** · Build from source with Xcode. The full sync and send flow still needs testing on physical devices.

## Install

Open `GifRelay.xcodeproj` in Xcode and run **GifRelayMac** on a Mac running macOS 14 or later.

1. For both **GifRelayPhone** and **GifRelayMessages**, choose the same Apple development team and enable the same App Group in **Signing & Capabilities**. The default is `group.com.cjbrandi.gifrelay`. If you use a different identifier, update the project-wide `GIFRELAY_APP_GROUP` build setting and both targets’ App Group settings.
2. With your iPhone connected, run the **GifRelayPhone** scheme on iOS 17 or later. Xcode installs the Messages extension with the phone app.

## Send a GIF

1. On your Mac, click **Refresh from Discord**. If a separate Discord window opens, sign in there and refresh again.
2. Choose **Bluetooth Sync** on the Mac. On the iPhone, open GifRelay and select **Find My Mac**. Select the Mac and enter the iPhone’s six-digit code in the Mac window. Grant Bluetooth access when prompted and keep both apps open.
3. Wait for the GIFs to download. In a Messages conversation, open **+ → GifRelay**. Tap a GIF to attach it, then tap **Send**.

The Mac confirms receipt of the links. Keep the phone app open while it downloads missing media and converts supported videos and animated images to GIFs. Use **Retry Downloads** to resume from the last received list without the Mac. Previously saved files remain available even after unfavoriting.

For manual GIFs and older Mac downloads, use **File → Save Library File** on the Mac and open the `.gifrelay` file on the iPhone. Import merges those files into the phone library. The file excludes online links.

## Refresh from Discord

For Equibop, choose **File → Check Equibop Favorites** to count cached favorites without downloading media or changing the library. **Refresh from Discord** uses that same local reader when Equibop is the selected or sole running client, then saves the links locally. It never launches Equibop or asks for a second login. The reader uses the default Equibop profile’s last saved Discord stable settings. These can lag behind changes in the window.

For other clients, click **Refresh from Discord** and confirm the app path. GifRelay remembers the selected app. Use **File → Choose Discord App…** for a custom Electron build, or **File → Use Running Discord Client** to clear the saved choice and detect again after an update. For clients with a separate updater, open the client yourself so GifRelay can find the running Electron app.

For other desktop clients, GifRelay opens a second window with its own profile. Sign into that window once and refresh again.

Automatic detection recognizes Equibop, Vesktop, Legcord, ArmCord and Discord release channels by app name. Outside Equibop, compatibility requires an Electron client that honors the separate profile and debugging pipe and loads Discord’s stable, PTB or Canary website. Browser-only clients and wrappers that block the pipe need **File → Import Discord Export…** with a GifRelay v1 export.

The separate window reads GIF metadata from Equicord’s settings store or the Discord settings module. If settings are unavailable, open **GIFs → Favorites** in the separate window and retry. An empty result leaves the saved links unchanged. Refresh preserves all existing local files.

## Offline Mac checks

With only Equibop running, these checks exercise discovery, the actual local Equibop cache and the secondary JavaScript reader with simulated settings. They do not launch a client or fetch media.

```sh
swiftc Tests/RunningClient.swift MacApp/DiscordDesktop.swift Shared/DiscordExport.swift MacApp/EquibopFavorites.swift Shared/GIFLibrary.swift -o /tmp/gr-client && /tmp/gr-client
sh Tests/OfflineSync.sh  # Uses installed ffmpeg to generate local fixtures
```

Run `xcodegen generate` after changing `project.yml`.
