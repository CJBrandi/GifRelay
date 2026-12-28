namespace GifRelay;

static class Media
{
    // Ordered preview addresses. Windows always decodes GIF, PNG and JPEG, while WebP and WebM need
    // optional codecs, so ask each host for a small GIF before falling back to the original.
    public static IEnumerable<Uri> Previews(Favorite favorite)
    {
        var found = new List<Uri>();
        foreach (var address in new[] { favorite.src, favorite.url })
        {
            if (Parse(address) is not { } link) continue;
            bool external = link.Host.StartsWith("images-ext-") && link.Host.EndsWith(".discordapp.net");
            int nested = external ? link.AbsolutePath.IndexOf("/https/") : -1;
            var origin = nested < 0 ? link : Parse("https://" + link.AbsolutePath[(nested + 7)..]) ?? link;
            var parts = origin.AbsolutePath.Split('/');
            if (origin.Host == "media.tenor.com" && parts.Length == 3 && parts[1].Length > 5)
                found.Add(new($"https://media.tenor.com/{parts[1][..^5]}AAAAM/preview.gif"));
            if (origin.Host.EndsWith(".giphy.com") && parts.Length > 3 && parts[1] == "media")
                found.Add(new($"https://i.giphy.com/media/{parts[^2]}/200w.gif"));
            bool attachment = link.Host is "media.discordapp.net" or "cdn.discordapp.com" && link.AbsolutePath.StartsWith("/attachments/");
            if (external || attachment)
            {
                var type = Path.GetExtension(link.AbsolutePath).ToLowerInvariant();
                if (type is ".gif" or ".webp") found.Add(Resized(link, attachment, "gif"));
                found.Add(Resized(link, attachment, "png"));
            }
            found.Add(link);
        }
        return found.Distinct();
    }

    static Uri? Parse(string? address) =>
        Uri.TryCreate(address?.StartsWith("//") == true ? "https:" + address : address, UriKind.Absolute, out var link) &&
        link.Scheme == "https" && link.UserInfo.Length == 0 ? link : null;

    static Uri Resized(Uri link, bool attachment, string format)
    {
        var query = link.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries)
            .Where(p => p.Split('=')[0] is not ("width" or "height" or "format" or "animated" or "quality"))
            .Concat([$"format={format}", "width=320", "height=240"]);
        return new UriBuilder(link)
        {
            Host = attachment ? "media.discordapp.net" : link.Host, Query = string.Join('&', query)
        }.Uri;
    }

    public static string Title(Favorite favorite)
    {
        var name = Uri.UnescapeDataString(new Uri(favorite.url).AbsolutePath.TrimEnd('/').Split('/')[^1]);
        name = Path.GetFileNameWithoutExtension(name).Replace('-', ' ').Replace('_', ' ').Trim();
        return name.Length == 0 ? "Favorite GIF" : name;
    }
}
