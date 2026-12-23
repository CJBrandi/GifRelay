# GifRelay

Send your Discord favorites as GIF attachments in iMessage. The Mac app reads your favorites from Discord and sends the links to your iPhone over Bluetooth. Your phone downloads the GIFs and saves them locally, so you can pick one in Messages even when your Mac is off.

GifRelay requires macOS 14 or later and iOS 17 or later. The iPhone app includes the Messages picker.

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

## Download limits

The iPhone accepts up to 2,000 GIFs and 768 MiB of saved media. Each download and converted GIF must fit within 20 MiB. Videos can be up to 30 seconds long. If a link expires, refresh your favorites on the Mac and sync again.
