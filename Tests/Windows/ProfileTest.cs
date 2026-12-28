using GifRelay;
using System.Text;

static class ProfileTest
{
    public static void Run()
    {
        var root = Directory.CreateTempSubdirectory();
        try
        {
            foreach (var (name, sub, domain) in new[] {
                ("Discord", "", "discord.com"), ("DiscordCanary", "", "canary.discord.com"),
                ("DiscordPTB", "", "ptb.discord.com"), ("Equibop", "sessionData", "discord.com"),
                ("Vesktop", "sessionData", "discord.com"),
                ("DiscordDevelopment", "", "canary.discord.com"),
                ("Dorion", "profiles/default/webdata/EBWebView/Default", "discord.com") })
            {
                var path = Directory.CreateDirectory(Path.Combine(root.FullName, name, sub, "Local Storage", "leveldb"));
                var file = Path.Combine(path.FullName, "000001.log");
                var key = Encoding.UTF8.GetBytes($"_https://{domain}\0\u0001UserSettingsProtoStore-Cache");
                var url = "https://example.org/cat.gif"u8.ToArray();
                byte[] entry = [10, (byte)url.Length, .. url, 18, 4, 8, 1, 40, 7];
                byte[] proto = [18, (byte)(entry.Length + 2), 10, (byte)entry.Length, .. entry];
                var value = Encoding.UTF8.GetBytes("\u0001{\"_state\":{\"2\":{\"proto\":\"" + Convert.ToBase64String(proto) + "\"}}}");
                byte[] record = [1, .. new byte[7], 1, 0, 0, 0, 1, (byte)key.Length, .. key, (byte)value.Length, .. value];
                File.WriteAllBytes(file, [0, 0, 0, 0, (byte)record.Length, 0, 1, .. record]);
                var profile = DiscordProfile.Find(root.FullName).Single(p => p.Name == name);
                var chosen = DiscordProfile.FromFolder(Path.Combine(root.FullName, name.ToLowerInvariant())).Single();
                if (chosen.Read() == null) throw new Exception($"Failed to load chosen folder {name}");
                if (profile.Read()?.favorites.Single() is not { order: 7, url: "https://example.org/cat.gif" })
                    throw new Exception($"Failed to load {name}");
                byte[] deletion = [2, .. new byte[7], 1, 0, 0, 0, 0, (byte)key.Length, .. key];
                File.WriteAllBytes(Path.Combine(path.FullName, "000002.log"), [0, 0, 0, 0, (byte)deletion.Length, 0, 1, .. deletion]);
                if (profile.Read() != null) throw new Exception($"Read deleted settings for {name}");
            }
            Directory.CreateDirectory(Path.Combine(root.FullName, "Packages", "Store.Discord_1", "LocalCache", "Roaming",
                "discord", "Local Storage", "leveldb"));
            if (DiscordProfile.FindPackaged(root.FullName).Single().Name != "Discord")
                throw new Exception("Missed the Microsoft Store profile");
            byte[] link = [10, 21, .. "https://example.org/a"u8, 18, 2, 40, 7];
            if (DiscordProfile.Decode([18, (byte)(link.Length + 2), 10, (byte)link.Length, .. link]) != null)
                throw new Exception("Accepted a non-GIF favorite");
            Console.WriteLine("Profile discovery, GIF decoding and settings deletion passed.");
        }
        finally { root.Delete(true); }
    }
}
