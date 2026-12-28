using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace GifRelay;

record Favorite(string url, string? src, int? order)
{
    public bool Expired()
    {
        var address = src?.StartsWith("//") == true ? "https:" + src : src;
        if (!Uri.TryCreate(address, UriKind.Absolute, out var link) ||
            link.Host is not ("cdn.discordapp.com" or "media.discordapp.net") ||
            !link.AbsolutePath.StartsWith("/attachments/")) return false;
        var expiry = link.Query.TrimStart('?').Split('&').FirstOrDefault(p => p.StartsWith("ex="));
        return expiry != null &&
            long.TryParse(expiry[3..], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var seconds) &&
            seconds <= DateTimeOffset.UtcNow.ToUnixTimeSeconds();
    }
}
record Favorites(string format, Favorite[] favorites)
{
    public const string Format = "gifrelay-discord-v1";
    public const int Limit = 2 * 1024 * 1024;

    public static Favorites Parse(string json) =>
        JsonSerializer.Deserialize(json, FavoritesJson.Default.Favorites)?.Validated() ?? throw new InvalidDataException();

    public Favorites Validated()
    {
        var valid = format == Format && favorites is { Length: <= 2000 }
            ? favorites.Where(f => f != null && IsHttps(f.url)).ToArray() : [];
        if (valid.Length == 0)
            throw new InvalidDataException("Expected a GifRelay export with 1–2,000 HTTPS favorites.");

        return new(Format, valid.OrderByDescending(f => f.order ?? 0).DistinctBy(f => f.url).ToArray());
    }

    static bool IsHttps(string? value) => Uri.TryCreate(value, UriKind.Absolute, out var uri) &&
        uri.Scheme == "https" && uri.UserInfo.Length == 0 && uri.Host.Length > 0;

    public byte[] Encode()
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(this, FavoritesJson.Default.Favorites);
        if (bytes.Length > Limit) throw new InvalidDataException("The list exceeds 2 MiB.");
        return bytes;
    }
}

[JsonSerializable(typeof(Favorites))]
partial class FavoritesJson : JsonSerializerContext;
