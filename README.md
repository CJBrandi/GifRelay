# GifRelay

Send your Discord favorites as GIF attachments in iMessage. GifRelay copies the links from your computer over Wi-Fi. Your iPhone downloads the files, so the picker works even when your computer is off.

[Download for Mac or Windows](https://github.com/CJBrandi/GifRelay/releases/latest) · [Get the iPhone app](https://apps.apple.com/app/id6852172353)

## What you need

- **Mac** — macOS 14 or later, Intel or Apple silicon. Unzip GifRelay and move it to Applications.
- **Windows** — Windows 10 version 2004 or later on x64, including Windows 11. Run `GifRelay-Setup-x64.exe` and click **Install**. GifRelay opens automatically.
- **iPhone** — iOS 17 or later. Install GifRelay from the [App Store](https://apps.apple.com/app/id6852172353). It includes the Messages picker.

## Send a GIF

1. Open GifRelay. Windows loads saved favorites automatically. On Mac, click **Refresh from Discord**.
2. Connect both devices to the same trusted Wi-Fi network. Click **Wi-Fi Sync** on your computer, then tap **Find My Computer** in GifRelay on your iPhone. Allow local network access if prompted.
3. Choose your computer and approve the request there. Only approve your own device. Device names are self-reported and the transfer has no app-level encryption.
4. Once your phone saves the links, you can turn off the computer. After the GIFs download, open **+ → GifRelay** in Messages. Tap a GIF to attach it, then tap **Send**.

## Managing downloads

If iOS pauses a download, reopen GifRelay to resume. **Retry Downloads** reuses the last list without your computer. If a link expires, refresh on your computer and sync again. Removing a Discord favorite leaves the saved GIF on your phone.

The phone stores up to 2,000 GIFs or 768 MiB. It accepts source files up to 64 MiB, videos up to 30 seconds and converted GIFs up to 20 MiB each. Still images become single-frame GIFs.

## Discord clients and imports

On Windows, choose your usual Discord app if more than one is available. For a custom installation, select **Choose profile folder…** and choose the client’s data folder. GifRelay can read desktop clients that save Discord’s favorites cache. Browser-only sessions and clients without that cache need a GifRelay JSON export.

On Mac, GifRelay remembers your selected Discord app. Use **File → Choose Discord App…** to switch clients or **File → Use Running Discord Client** to detect one again. Equibop uses the last saved settings in its default profile. **File → Check Equibop Favorites** shows the cached count without changing your library.

If refresh finds nothing, open **GIFs → Favorites** in the Discord window and refresh again. You can also import a GifRelay v1 JSON export on either desktop. On Mac, **File → Save Library File** packages locally saved GIFs for manual import on iPhone. The file excludes online links.
