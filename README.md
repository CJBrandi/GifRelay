# GifRelay

Send your Discord favorites as GIF attachments in iMessage. GifRelay copies the links from your computer over Wi-Fi. Your iPhone downloads the files, so the picker works even when your computer is off.

[Download for Mac or Windows](https://github.com/CJBrandi/GifRelay/releases) · [Set up the iPhone app](DEVELOPMENT.md#install)

## What you need

- **Mac** — macOS 14 or later, Intel or Apple silicon. Unzip GifRelay and move it to Applications.
- **Windows** — Windows 10 version 2004 or later on x64, including Windows 11. Extract the entire ZIP and open `GifRelay.exe`. The Discord window uses Microsoft Edge WebView2.
- **iPhone** — iOS 17 or later. Installing the phone app and its Messages extension requires Xcode on a Mac, even if you sync from Windows.

## Send a GIF

1. Open GifRelay on your computer. On Windows, sign in to Discord inside GifRelay. Click **Refresh from Discord**. If a separate Discord window opens on your Mac, sign in there and refresh again.
2. Connect both devices to the same trusted Wi-Fi network. Click **Wi-Fi Sync** on your computer, then tap **Find My Computer** in GifRelay on your iPhone. Allow local network access if prompted.
3. Choose your computer and approve the request there. Only approve your own device. Device names are self-reported and the transfer has no app-level encryption.
4. Once your phone saves the links, you can turn off the computer. After the GIFs download, open **+ → GifRelay** in Messages. Tap a GIF to attach it, then tap **Send**.

## Managing downloads

If iOS pauses a download, reopen GifRelay to resume. **Retry Downloads** reuses the last list without your computer. If a link expires, refresh on your computer and sync again. Removing a Discord favorite leaves the saved GIF on your phone.

The phone stores up to 2,000 GIFs or 768 MiB. It accepts source files up to 64 MiB, videos up to 30 seconds and converted GIFs up to 20 MiB each. Still images become single-frame GIFs.

## Discord clients and imports

On Mac, GifRelay remembers your selected Discord app. Use **File → Choose Discord App…** to switch clients or **File → Use Running Discord Client** to detect one again. Equibop uses the last saved settings in its default profile. **File → Check Equibop Favorites** shows the cached count without changing your library.

If refresh finds nothing, open **GIFs → Favorites** in the Discord window and refresh again. You can also import a GifRelay v1 JSON export on either desktop. On Mac, **File → Save Library File** packages locally saved GIFs for manual import on iPhone. The file excludes online links.
