using System.Text;
using System.Text.Json;
using Google.Protobuf;

namespace GifRelay;

record DiscordProfile(string Name, string DirectoryPath, string Domain)
{
    static readonly string[] Clients = ["Discord", "DiscordPTB", "DiscordCanary", "DiscordDevelopment",
        "Equibop", "Vesktop", "Legcord", "ArmCord", "Lightcord", "WebCord", "GoofCord", "Dorion"];

    public static IEnumerable<DiscordProfile> Find(string root)
    {
        foreach (var client in Clients)
        {
            foreach (var profile in FromFolder(Path.Combine(root, client))) yield return profile;
        }
    }

    // Microsoft Store apps have their roaming data redirected into their package folder.
    public static IEnumerable<DiscordProfile> FindPackaged(string local)
    {
        var packages = Path.Combine(local, "Packages");
        return Directory.Exists(packages)
            ? Directory.EnumerateDirectories(packages).SelectMany(p => Find(Path.Combine(p, "LocalCache", "Roaming")))
            : [];
    }

    public static IEnumerable<DiscordProfile> FromFolder(string directory)
    {
        string client = Path.GetFileName(directory);
        string domain = client.ToLowerInvariant() switch
        {
            "discordptb" => "ptb.discord.com",
            "discordcanary" => "canary.discord.com",
            _ => "discord.com"
        };
        // Dorion keeps a WebView2 profile in each of its own profiles.
        var profiles = Path.Combine(directory, "profiles");
        var nested = Directory.Exists(profiles)
            ? Directory.EnumerateDirectories(profiles).Select(p => Path.Combine(p, "webdata", "EBWebView", "Default")) : [];
        foreach (string sub in new[] { "sessionData", "", "Default", "userData",
            Path.Combine("webdata", "EBWebView", "Default") }.Concat(nested))
        {
            var path = Path.Combine(directory, sub, "Local Storage", "leveldb");
            if (Directory.Exists(path)) yield return new(client, path, domain);
        }
    }

    public Favorites? Read()
    {
        var data = ReadCache();
        if (data is not { Length: > 1 }) return null;
        var encoding = data[0] == 1 ? Encoding.Latin1 : Encoding.Unicode;
        using var json = JsonDocument.Parse(encoding.GetString(data, 1, data.Length - 1));
        if (!json.RootElement.TryGetProperty("_state", out var state) ||
            !state.TryGetProperty("2", out var settings) || !settings.TryGetProperty("proto", out var proto))
            return null;
        return Decode(proto.GetBytesFromBase64());
    }

    public DateTime LastUsed => new DirectoryInfo(DirectoryPath).EnumerateFiles()
        .Select(f => f.LastWriteTimeUtc).DefaultIfEmpty().Max();

    // Discord can replace database files while they are being read.
    byte[]? ReadCache()
    {
        for (int attempt = 1; ; attempt++)
        {
            try
            {
                return new[] { Domain, "discord.com", "ptb.discord.com", "canary.discord.com" }.Distinct()
                    .Select(domain => DiscordCache.Read(DirectoryPath, domain)).FirstOrDefault(data => data != null);
            }
            catch (Exception e) when (attempt < 4 && e is (IOException or InvalidDataException))
            {
                Thread.Sleep(250);
            }
        }
    }

    static void Fields(byte[] message, Action<uint, CodedInputStream> visit)
    {
        using var input = new CodedInputStream(message);
        while (input.ReadTag() is uint tag && tag != 0) visit(tag, input);
    }

    // FrecencyUserSettings.favorite_gifs (2) contains a URL-keyed map (1).
    internal static Favorites? Decode(byte[] bytes)
    {
        var rows = new List<Favorite>();
        Fields(bytes, (tag, root) =>
        {
            if (tag != 18) { root.SkipLastField(); return; }
            Fields(root.ReadBytes().ToByteArray(), (field, map) =>
            {
                if (field != 10) { map.SkipLastField(); return; }
                string? url = null, source = null;
                int? order = null, format = null;
                Fields(map.ReadBytes().ToByteArray(), (key, entry) =>
                {
                    if (key == 10) url = entry.ReadString();
                    else if (key == 18) Fields(entry.ReadBytes().ToByteArray(), (id, gif) =>
                    {
                        switch (id)
                        {
                            case 8: format = gif.ReadInt32(); break;
                            case 18: source = gif.ReadString(); break;
                            case 40: order = gif.ReadInt32(); break;
                            default: gif.SkipLastField(); break;
                        }
                    });
                    else entry.SkipLastField();
                });
                // Protobuf omits zero values, so a missing format is also a non-GIF favorite.
                if (url != null && format is not (null or 0)) rows.Add(new(url, source, order));
                if (rows.Count > 2000) throw new InvalidDataException();
            });
        });
        return rows.Count == 0 ? null : new Favorites(Favorites.Format, rows.ToArray()).Validated();
    }
}
