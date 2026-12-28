using System.Buffers.Binary;
using System.Net;
using static GifRelay.Native;

namespace GifRelay;

// A decoded picture. Animated GIFs keep their compressed bytes and decode one frame at a time.
sealed class Preview : IDisposable
{
    const int Limit = 20 * 1024 * 1024;
    static readonly HttpClient web = new(new SocketsHttpHandler
    {
        UseCookies = false, MaxConnectionsPerServer = 4, AutomaticDecompression = DecompressionMethods.All
    }) { Timeout = TimeSpan.FromSeconds(25), MaxResponseContentBufferSize = Limit };
    static readonly SemaphoreSlim slots = new(8);
    static readonly Guid time = new("6aedbd6d-3fb5-418a-83a6-7f45229dc872");

    public nint Image { get; private set; }
    public readonly int Width, Height, Bytes;
    readonly int[] delays = [];
    int frame;
    long next;

    unsafe Preview(nint image, int bytes)
    {
        Image = image;
        Bytes = bytes;
        GdipGetImageWidth(image, out Width);
        GdipGetImageHeight(image, out Height);
        if (GdipImageGetFrameCount(image, time, out var count) != 0 || count < 2) return;
        delays = new int[count];
        Array.Fill(delays, 100);
        const uint frameDelay = 0x5100;
        if (GdipGetPropertyItemSize(image, frameDelay, out var size) != 0 || size < sizeof(PropertyItem)) return;
        var buffer = new byte[size];
        fixed (byte* start = buffer)
        {
            var item = (PropertyItem*)start;
            if (GdipGetPropertyItem(image, frameDelay, size, item) != 0) return;
            for (int i = 0; i < Math.Min(count, item->Length / 4); i++)
                if (((int*)item->Value)[i] is > 1 and < 6000 and var hundredths) delays[i] = hundredths * 10;
        }
    }

    // Combine very short delays instead of decoding every frame.
    public bool Advance(long now)
    {
        if (delays.Length == 0 || now < next) return false;
        bool started = next != 0;
        if (started)
        {
            frame = (frame + 1) % delays.Length;
            int skipped = delays[frame];
            while (skipped < 60 && frame + 1 < delays.Length) skipped += delays[++frame];
            GdipImageSelectActiveFrame(Image, time, (uint)frame);
            next = now + Math.Max(60, skipped);
        }
        else next = now + Math.Max(60, delays[0]);
        return started;
    }

    public static async Task<Preview?> Load(Favorite favorite, Func<bool> wanted)
    {
        await slots.WaitAsync();
        try
        {
            foreach (var link in Media.Previews(favorite))
            {
                if (!wanted()) return null;
                try
                {
                    using var response = await web.GetAsync(link);
                    var type = response.Content.Headers.ContentType?.MediaType ?? "";
                    if (!response.IsSuccessStatusCode || !(type.StartsWith("image/") || type.StartsWith("video/"))) continue;
                    var data = await response.Content.ReadAsByteArrayAsync();
                    if (await Task.Run(() => Decode(data) ?? Thumbnail(data, type)) is { } preview) return preview;
                }
                catch (Exception e) when (e is HttpRequestException or OperationCanceledException or IOException) { }
            }
            return null;
        }
        finally { slots.Release(); }
    }

    internal static unsafe Preview? Decode(byte[] data)
    {
        // GDI+ also reads metafiles, which are drawing programs rather than pictures.
        if (data.Length < 12 || !(data.AsSpan().StartsWith("GIF8"u8) || data.AsSpan().StartsWith((ReadOnlySpan<byte>)[0xFF, 0xD8]) ||
            BinaryPrimitives.ReadUInt32BigEndian(data) == 0x89504E47)) return null;
        nint stream;
        fixed (byte* start = data) stream = SHCreateMemStream(start, (uint)data.Length);
        if (stream == 0) return null;
        int status = GdipLoadImageFromStream(stream, out var image);
        System.Runtime.InteropServices.Marshal.Release(stream);
        return status == 0 && image != 0 ? new(image, data.Length) : null;
    }

    // Explorer's thumbnailer uses whichever WebP and video codecs Windows has installed.
    static Preview? Thumbnail(byte[] data, string type)
    {
        var extension = type switch { "image/webp" => ".webp", "video/mp4" => ".mp4", "video/webm" => ".webm", "video/quicktime" => ".mov", _ => null };
        if (extension == null) return null;
        var file = Path.Combine(Path.GetTempPath(), $"GifRelay-{Guid.NewGuid():N}{extension}");
        try
        {
            File.WriteAllBytes(file, data);
            var bitmap = ShellThumbnail(file, 320);
            if (bitmap == 0) return null;
            int status = GdipCreateBitmapFromHBITMAP(bitmap, 0, out var image);
            DeleteObject(bitmap);
            return status == 0 && image != 0 ? new(image, 320 * 320 * 4) : null;
        }
        finally { File.Delete(file); }
    }

    public void Dispose()
    {
        if (Image != 0) GdipDisposeImage(Image);
        Image = 0;
    }
}
